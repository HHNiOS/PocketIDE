import Foundation
import SwiftUI

struct OpenTab: Identifiable, Hashable {
    let id: String
    let name: String
    let path: String
    var content: String
    var isDirty: Bool = false
}

@MainActor
final class WorkspaceStore: ObservableObject {
    @Published var currentDirectory: String
    @Published var files: [FileItem] = []
    @Published var openTabs: [OpenTab] = []
    @Published var activeTabID: String?
    @Published var savedProfiles: [SSHProfile] = []
    @Published var statusMessage: String = "Local"
    @Published var lastError: String?

    let sshManager = SSHManager()
    let terminalController = SSHTerminalController()
    let theosRunner = TheosRunner()

    private let localProvider = LocalFileProvider()
    private var sftpProvider: SFTPFileProvider?
    private let profilesKey = "pocketide.ssh.profiles"

    var activeProvider: FileProvider {
        sftpProvider ?? localProvider
    }

    var activeTabIndex: Int? {
        openTabs.firstIndex { $0.id == activeTabID }
    }

    init() {
        self.currentDirectory = localProvider.rootPath
        loadProfiles()
        Task { await refreshDirectory() }
    }

    func refreshDirectory() async {
        do {
            files = try await activeProvider.listDirectory(at: currentDirectory)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func openItem(_ item: FileItem) async {
        if item.isDirectory {
            currentDirectory = item.path
            await refreshDirectory()
            return
        }

        if let existing = openTabs.first(where: { $0.id == item.path }) {
            activeTabID = existing.id
            return
        }

        do {
            let text = try await activeProvider.readFile(at: item.path)
            let tab = OpenTab(id: item.path, name: item.name, path: item.path, content: text)
            openTabs.append(tab)
            activeTabID = tab.id
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func navigateUp() async {
        let parent = (currentDirectory as NSString).deletingLastPathComponent
        guard !parent.isEmpty else { return }
        currentDirectory = parent
        await refreshDirectory()
    }

    func saveActiveTab() async {
        guard let idx = activeTabIndex else { return }
        let tab = openTabs[idx]
        do {
            try await activeProvider.writeFile(at: tab.path, content: tab.content)
            openTabs[idx].isDirty = false
            statusMessage = "Saved \(tab.name)"
        } catch {
            lastError = error.localizedDescription
        }
    }

    func closeTab(_ id: String) {
        openTabs.removeAll { $0.id == id }
        if activeTabID == id {
            activeTabID = openTabs.last?.id
        }
    }

    func createNewFile(name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let fullPath = (currentDirectory as NSString).appendingPathComponent(trimmed)
        do {
            try await activeProvider.writeFile(at: fullPath, content: "")
            await refreshDirectory()
            await openItem(FileItem(id: fullPath, name: trimmed, path: fullPath, isDirectory: false, size: 0))
        } catch {
            lastError = error.localizedDescription
        }
    }

    func connectSSH(profile: SSHProfile, password: String) async {
        do {
            try await sshManager.connect(profile: profile, password: password)
            if let sftp = sshManager.sftpClient {
                sftpProvider = SFTPFileProvider(sftp: sftp, rootPath: profile.defaultRemotePath)
                currentDirectory = profile.defaultRemotePath
                statusMessage = profile.displayAddress
                await refreshDirectory()
            }
            if let client = sshManager.client {
                terminalController.attachShell(using: client)
            }
            KeychainHelper.savePassword(password, for: profile.id)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func disconnectSSH() async {
        terminalController.detach()
        await sshManager.disconnect()
        sftpProvider = nil
        currentDirectory = localProvider.rootPath
        statusMessage = "Local"
        await refreshDirectory()
    }

    func runTheos(_ command: TheosCommand) async {
        guard let profile = sshManager.activeProfile else {
            lastError = "Connect to SSH host to run Theos"
            return
        }
        await saveActiveTab()
        await theosRunner.run(
            command,
            in: currentDirectory,
            theosPath: profile.theosPath,
            ssh: sshManager,
            terminal: terminalController
        )
    }

    func addProfile(_ profile: SSHProfile, password: String) {
        savedProfiles.append(profile)
        KeychainHelper.savePassword(password, for: profile.id)
        saveProfiles()
    }

    func deleteProfile(_ profile: SSHProfile) {
        savedProfiles.removeAll { $0.id == profile.id }
        KeychainHelper.deletePassword(for: profile.id)
        saveProfiles()
    }

    private func loadProfiles() {
        guard let data = UserDefaults.standard.data(forKey: profilesKey),
              let decoded = try? JSONDecoder().decode([SSHProfile].self, from: data) else { return }
        savedProfiles = decoded
    }

    private func saveProfiles() {
        if let data = try? JSONEncoder().encode(savedProfiles) {
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
    }
}
