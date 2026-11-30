import Foundation

@MainActor
final class CodeRunner: ObservableObject {
    @Published var isRunning = false
    @Published var diagnostics: [BuildDiagnostic] = []

    func runActiveFile(
        tab: OpenTab,
        directory: String,
        ssh: SSHManager,
        theosPath: String,
        terminal: SSHTerminalController,
        onOpenWebPreview: (String) -> Void
    ) async {
        let ext = (tab.name as NSString).pathExtension.lowercased()

        // Local Web Preview for HTML
        if ext == "html" || ext == "htm" {
            onOpenWebPreview(tab.content)
            return
        }

        // Offline JS execution when not connected to SSH
        if ext == "js" && !ssh.isConnected {
            terminal.feedLog("\r\n\u{1B}[36m$ js \(tab.name) (local)\u{1B}[0m\r\n")
            let outputs = LocalJSRunner.run(code: tab.content)
            for line in outputs {
                terminal.feedLog("\(line)\r\n")
            }
            return
        }

        // Everything else requires SSH
        guard ssh.isConnected else {
            terminal.feedLog("\r\n\u{1B}[33m[Offline] Connect SSH to run .\(ext) files (HTML & JS run locally without SSH).\u{1B}[0m\r\n")
            return
        }

        guard !isRunning else { return }
        isRunning = true
        diagnostics.removeAll()
        defer { isRunning = false }

        let cmd = remoteCommand(for: tab, directory: directory, theosPath: theosPath)
        terminal.feedLog("\r\n\u{1B}[36m$ \(cmd)\u{1B}[0m\r\n")

        do {
            _ = try await ssh.executeCommand(cmd) { chunk in
                Task { @MainActor in
                    terminal.feedLog(chunk)
                    self.parseDiagnostics(from: chunk)
                }
            }
            terminal.feedLog("\r\n\u{1B}[32m[Done]\u{1B}[0m\r\n")
        } catch {
            terminal.feedLog("\r\n\u{1B}[31m[Run Error] \(error.localizedDescription)\u{1B}[0m\r\n")
        }
    }

    private func remoteCommand(for tab: OpenTab, directory: String, theosPath: String) -> String {
        let ext = (tab.name as NSString).pathExtension.lowercased()
        let dir = shellEscape(directory)
        let file = shellEscape(tab.name)

        switch ext {
        case "py":
            return "cd \(dir) && python3 \(file)"
        case "js", "mjs":
            return "cd \(dir) && node \(file)"
        case "ts":
            return "cd \(dir) && npx ts-node \(file)"
        case "swift":
            return "cd \(dir) && swift \(file)"
        case "c":
            return "cd \(dir) && clang \(file) -o /tmp/pocket_out && /tmp/pocket_out"
        case "cpp", "cc", "cxx":
            return "cd \(dir) && clang++ -std=c++20 \(file) -o /tmp/pocket_out && /tmp/pocket_out"
        case "go":
            return "cd \(dir) && go run \(file)"
        case "rs":
            return "cd \(dir) && rustc \(file) -o /tmp/pocket_out && /tmp/pocket_out"
        case "sh", "bash", "zsh":
            return "cd \(dir) && bash \(file)"
        case "lua":
            return "cd \(dir) && lua \(file)"
        case "xm", "x":
            return "cd \(dir) && export THEOS=\(shellEscape(theosPath)) && make package"
        default:
            if tab.name.lowercased() == "makefile" {
                return "cd \(dir) && export THEOS=\(shellEscape(theosPath)) && make"
            }
            return "cd \(dir) && ls -la"
        }
    }

    private func parseDiagnostics(from output: String) {
        let pattern = #"^(.+?):(\d+):(\d+):\s+(error|warning|fatal error):\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return }
        let range = NSRange(output.startIndex..., in: output)

        for match in regex.matches(in: output, range: range) {
            guard match.numberOfRanges == 6,
                  let r1 = Range(match.range(at: 1), in: output),
                  let r2 = Range(match.range(at: 2), in: output),
                  let r3 = Range(match.range(at: 3), in: output),
                  let r4 = Range(match.range(at: 4), in: output),
                  let r5 = Range(match.range(at: 5), in: output) else { continue }

            diagnostics.append(BuildDiagnostic(
                file: String(output[r1]),
                line: Int(output[r2]) ?? 1,
                column: Int(match.range(at: 3).location != NSNotFound ? output[r3] : "") ?? 1,
                severity: String(output[r4]),
                message: String(output[r5])
            ))
        }
    }

    private func shellEscape(_ value: String) -> String {
        if value == "~" || value.hasPrefix("~/") { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
