import Foundation

struct BuildDiagnostic: Identifiable, Hashable {
    let id = UUID()
    let file: String
    let line: Int
    let column: Int
    let severity: String
    let message: String
}

enum TheosCommand: String, CaseIterable {
    case make = "make"
    case makePackage = "make package"
    case makeDo = "make do"
    case makeClean = "make clean"
}

@MainActor
final class TheosRunner: ObservableObject {
    @Published var isBuilding = false
    @Published var diagnostics: [BuildDiagnostic] = []

    func run(_ command: TheosCommand, in remoteDir: String, theosPath: String, ssh: SSHManager, terminal: SSHTerminalController) async {
        guard !isBuilding else { return }
        isBuilding = true
        diagnostics.removeAll()
        defer { isBuilding = false }

        let fullCmd = "cd \(shellEscape(remoteDir)) && export THEOS=\(shellEscape(theosPath)) && \(command.rawValue)"
        terminal.feedLog("\r\n\u{1B}[36m$ \(fullCmd)\u{1B}[0m\r\n")

        do {
            _ = try await ssh.executeCommand(fullCmd) { chunk in
                Task { @MainActor in
                    terminal.feedLog(chunk)
                    self.parseDiagnostics(from: chunk)
                }
            }
            terminal.feedLog("\r\n\u{1B}[32m[Build Finished]\u{1B}[0m\r\n")
        } catch {
            terminal.feedLog("\r\n\u{1B}[31m[Build Error] \(error.localizedDescription)\u{1B}[0m\r\n")
        }
    }

    private func parseDiagnostics(from output: String) {
        // Matches clang / logos format: path/file.xm:42:10: error: message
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

            let item = BuildDiagnostic(
                file: String(output[r1]),
                line: Int(output[r2]) ?? 1,
                column: Int(output[r3]) ?? 1,
                severity: String(output[r4]),
                message: String(output[r5])
            )
            diagnostics.append(item)
        }
    }

    private func shellEscape(_ value: String) -> String {
        if value == "~" || value.hasPrefix("~/") {
            return value
        }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
