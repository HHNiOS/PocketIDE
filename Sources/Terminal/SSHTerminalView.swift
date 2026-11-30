import SwiftUI
import SwiftTerm
import Citadel
import NIOCore
import NIOSSH

@MainActor
final class SSHTerminalController: ObservableObject {
    weak var terminalView: TerminalView?
    private var ptyTask: Task<Void, Never>?
    private var stdinContinuation: AsyncStream<ByteBuffer>.Continuation?
    private var isSSHAttached = false

    // Offline local sandbox shell state
    private var localLineBuffer = ""
    var localCurrentDirectory: String = ""
    var onLocalDirectoryChanged: ((String) -> Void)?

    func attachShell(using client: SSHClient) {
        detach()
        isSSHAttached = true
        terminalView?.feed(text: "\u{1B}[32m[SSH] Connected — Interactive PTY ready\u{1B}[0m\r\n")

        let (stream, continuation) = AsyncStream<ByteBuffer>.makeStream()
        self.stdinContinuation = continuation

        ptyTask = Task { [weak self] in
            do {
                let ptyRequest = SSHChannelRequestEvent.PseudoTerminalRequest(
                    wantReply: true,
                    term: "xterm-256color",
                    terminalCharacterWidth: 80,
                    terminalRowHeight: 24,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0,
                    terminalModes: .init([:])
                )

                try await client.withPTY(ptyRequest) { inbound, outbound in
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        group.addTask {
                            for try await chunk in inbound {
                                let bytes: [UInt8]
                                switch chunk {
                                case .stdout(let buffer):
                                    bytes = Array(buffer.readableBytesView)
                                case .stderr(let buffer):
                                    bytes = Array(buffer.readableBytesView)
                                }
                                await MainActor.run {
                                    self?.terminalView?.feed(byteArray: bytes[...])
                                }
                            }
                        }

                        group.addTask {
                            for await buffer in stream {
                                try await outbound.write(buffer)
                            }
                        }

                        try await group.waitForAll()
                    }
                }
            } catch {
                await MainActor.run {
                    self?.isSSHAttached = false
                    self?.terminalView?.feed(text: "\r\n\u{1B}[31m[SSH Closed] \(error.localizedDescription)\u{1B}[0m\r\n")
                    self?.printLocalPrompt()
                }
            }
        }
    }

    func sendInput(_ data: [UInt8]) {
        if isSSHAttached, let stdinContinuation {
            var buffer = ByteBufferAllocator().buffer(capacity: data.count)
            buffer.writeBytes(data)
            stdinContinuation.yield(buffer)
            return
        }
        handleLocalShellInput(data)
    }

    func feedLog(_ text: String) {
        let normalized = text.replacingOccurrences(of: "\n", with: "\r\n")
        terminalView?.feed(text: normalized)
    }

    func detach() {
        stdinContinuation?.finish()
        stdinContinuation = nil
        ptyTask?.cancel()
        ptyTask = nil
        isSSHAttached = false
    }

    func printLocalPrompt() {
        let folder = (localCurrentDirectory as NSString).lastPathComponent
        terminalView?.feed(text: "\u{1B}[36mpocket\u{1B}[0m:\u{1B}[33m\(folder.isEmpty ? "~" : folder)\u{1B}[0m$ ")
    }

    private func handleLocalShellInput(_ data: [UInt8]) {
        guard let str = String(bytes: data, encoding: .utf8) else { return }
        for ch in str {
            if ch == "\r" || ch == "\n" {
                terminalView?.feed(text: "\r\n")
                let cmd = localLineBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                localLineBuffer = ""
                executeLocalCommand(cmd)
                printLocalPrompt()
            } else if ch == "\u{7F}" || ch == "\u{08}" {
                if !localLineBuffer.isEmpty {
                    localLineBuffer.removeLast()
                    terminalView?.feed(text: "\u{08} \u{08}")
                }
            } else {
                localLineBuffer.append(ch)
                terminalView?.feed(text: String(ch))
            }
        }
    }

    private func executeLocalCommand(_ raw: String) {
        guard !raw.isEmpty else { return }
        let parts = raw.split(separator: " ", maxSplits: 1).map(String.init)
        let cmd = parts[0].lowercased()
        let arg = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        let fm = FileManager.default

        switch cmd {
        case "help":
            feedLog("Local sandbox commands:\n  ls, pwd, cd <dir>, cat <file>, mkdir <dir>, touch <file>, rm <file>, js <file>, clear\nConnect SSH for full Linux/macOS shell (python3, swift, clang, theos, git).\n")
        case "clear":
            terminalView?.feed(text: "\u{1B}[2J\u{1B}[H")
        case "pwd":
            feedLog("\(localCurrentDirectory)\n")
        case "ls":
            let target = arg.isEmpty ? localCurrentDirectory : (localCurrentDirectory as NSString).appendingPathComponent(arg)
            if let items = try? fm.contentsOfDirectory(atPath: target) {
                feedLog(items.sorted().joined(separator: "  ") + "\n")
            } else {
                feedLog("ls: cannot access '\(arg)'\n")
            }
        case "cd":
            let next: String
            if arg == ".." {
                next = (localCurrentDirectory as NSString).deletingLastPathComponent
            } else if arg.hasPrefix("/") {
                next = arg
            } else {
                next = (localCurrentDirectory as NSString).appendingPathComponent(arg)
            }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: next, isDirectory: &isDir), isDir.boolValue {
                localCurrentDirectory = next
                onLocalDirectoryChanged?(next)
            } else {
                feedLog("cd: no such directory: \(arg)\n")
            }
        case "cat":
            let target = (localCurrentDirectory as NSString).appendingPathComponent(arg)
            if let text = try? String(contentsOfFile: target, encoding: .utf8) {
                feedLog(text + (text.hasSuffix("\n") ? "" : "\n"))
            } else {
                feedLog("cat: cannot read '\(arg)'\n")
            }
        case "mkdir":
            let target = (localCurrentDirectory as NSString).appendingPathComponent(arg)
            try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
        case "touch":
            let target = (localCurrentDirectory as NSString).appendingPathComponent(arg)
            if !fm.fileExists(atPath: target) {
                fm.createFile(atPath: target, contents: Data())
            }
        case "rm":
            let target = (localCurrentDirectory as NSString).appendingPathComponent(arg)
            try? fm.removeItem(atPath: target)
        case "js":
            let target = (localCurrentDirectory as NSString).appendingPathComponent(arg)
            if let code = try? String(contentsOfFile: target, encoding: .utf8) {
                for line in LocalJSRunner.run(code: code) {
                    feedLog("\(line)\n")
                }
            } else {
                feedLog("js: cannot read '\(arg)'\n")
            }
        default:
            feedLog("\(cmd): not available offline. Type 'help' or connect SSH.\n")
        }
    }
}

struct SSHTerminalView: UIViewRepresentable {
    @ObservedObject var controller: SSHTerminalController

    func makeUIView(context: Context) -> TerminalView {
        let tv = TerminalView(frame: .zero)
        tv.font = UIFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        tv.nativeBackgroundColor = UIColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1.0)
        tv.nativeForegroundColor = UIColor(white: 0.92, alpha: 1.0)
        tv.terminalDelegate = context.coordinator
        controller.terminalView = tv
        tv.feed(text: "\u{1B}[90mPocketIDE Shell — type 'help' or connect SSH\u{1B}[0m\r\n")
        controller.printLocalPrompt()
        return tv
    }

    func updateUIView(_ uiView: TerminalView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    final class Coordinator: NSObject, TerminalViewDelegate {
        let controller: SSHTerminalController

        init(controller: SSHTerminalController) {
            self.controller = controller
        }

        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            let bytes = Array(data)
            Task { @MainActor in
                controller.sendInput(bytes)
            }
        }

        func scrolled(source: TerminalView, position: Double) {}
        func setTerminalTitle(source: TerminalView, title: String) {}
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {}
        func clipboardCopy(source: TerminalView, content: Data) {
            if let str = String(data: content, encoding: .utf8) {
                UIPasteboard.general.string = str
            }
        }
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String : String]) {}
        func bell(source: TerminalView) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    }
}
