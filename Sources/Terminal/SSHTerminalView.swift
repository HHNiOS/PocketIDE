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

    func attachShell(using client: SSHClient) {
        detach()
        terminalView?.feed(text: "\u{1B}[32m[PocketIDE] Opening SSH PTY...\u{1B}[0m\r\n")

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
                    self?.terminalView?.feed(text: "\r\n\u{1B}[31m[SSH Closed] \(error.localizedDescription)\u{1B}[0m\r\n")
                }
            }
        }
    }

    func sendInput(_ data: [UInt8]) {
        guard let stdinContinuation else { return }
        var buffer = ByteBufferAllocator().buffer(capacity: data.count)
        buffer.writeBytes(data)
        stdinContinuation.yield(buffer)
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
        tv.feed(text: "\u{1B}[90mPocketIDE Terminal — Connect SSH to start shell\u{1B}[0m\r\n")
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
