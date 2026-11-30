import Foundation
import Citadel
import NIOCore

@MainActor
final class SSHManager: ObservableObject {
    @Published var isConnected = false
    @Published var activeProfile: SSHProfile?
    @Published var connectionError: String?

    private(set) var client: SSHClient?
    private(set) var sftpClient: SFTPClient?

    func connect(profile: SSHProfile, password: String) async throws {
        await disconnect()
        connectionError = nil

        let settings = SSHClientSettings(
            host: profile.host,
            port: profile.port,
            authenticationMethod: {
                .passwordBased(username: profile.username, password: password)
            },
            hostKeyValidator: .acceptAnything()
        )

        do {
            let ssh = try await SSHClient.connect(to: settings)
            let sftp = try await ssh.openSFTP()
            self.client = ssh
            self.sftpClient = sftp
            self.activeProfile = profile
            self.isConnected = true
        } catch {
            self.connectionError = error.localizedDescription
            throw error
        }
    }

    func disconnect() async {
        try? await sftpClient?.close()
        try? await client?.close()
        sftpClient = nil
        client = nil
        activeProfile = nil
        isConnected = false
    }

    func executeCommand(_ command: String, onOutput: @escaping @Sendable (String) -> Void) async throws -> Int32 {
        guard let client else {
            throw NSError(domain: "SSHManager", code: -1, userInfo: [NSLocalizedDescriptionKey: "Not connected to SSH host"])
        }

        let streams = try await client.executeCommandStream(command, inShell: true)
        let exitCode: Int32 = 0

        for try await event in streams {
            switch event {
            case .stdout(let buffer):
                onOutput(String(buffer: buffer))
            case .stderr(let buffer):
                onOutput(String(buffer: buffer))
            }
        }
        return exitCode
    }
}
