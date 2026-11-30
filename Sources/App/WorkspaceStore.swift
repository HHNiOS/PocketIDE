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
    @Published var webPreviewHTML: String?
    @Published var showWebPreview = false

    let sshManager = SSHManager()
    let terminalController = SSHTerminalController()
    let theosRunner = TheosRunner()
    let codeRunner = CodeRunner()

    private let localProvider = LocalFileProvider()
    private var sftpProvider: SFTPFileProvider?
    private let profilesKey = "pocketide.ssh.profiles"

    var activeProvider: FileProvider {
        sftpProvider ?? localProvider
    }

    var activeTabIndex: Int? {
        openTabs.firstIndex { $0.id == activeTabID }
    }

    var activeTab: OpenTab? {
        guard let idx = activeTabIndex else { return nil }
        return openTabs[idx]
    }

    var allDiagnostics: [BuildDiagnostic] {
        codeRunner.diagnostics + theosRunner.diagnostics
    }

    init() {
        self.currentDirectory = localProvider.rootPath
        terminalController.localCurrentDirectory = localProvider.rootPath
        terminalController.onLocalDirectoryChanged = { [weak self] newDir in
            Task { @MainActor in
                self?.currentDirectory = newDir
                await self?.refreshDirectory()
            }
        }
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
            if !sshManager.isConnected {
                terminalController.localCurrentDirectory = item.path
            }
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
        if !sshManager.isConnected {
            terminalController.localCurrentDirectory = parent
        }
        await refreshDirectory()
    }

    func saveActiveTab() async {
        guard let idx = activeTabIndex else { return }
        let tab = openTabs[idx]
        do {
            try await activeProvider.writeFile(at: tab.path, content: tab.content)
            openTabs[idx].isDirty = false
            statusMessage = sshManager.isConnected ? (sshManager.activeProfile?.displayAddress ?? "SSH") : "Local • Saved"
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

    func createProject(from template: ProjectTemplate, folderName: String) async {
        let cleanName = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetDirName = cleanName.isEmpty ? template.rawValue.replacingOccurrences(of: " ", with: "") : cleanName
        let projectPath = (currentDirectory as NSString).appendingPathComponent(targetDirName)

        do {
            try await activeProvider.createDirectory(at: projectPath)
            currentDirectory = projectPath
            if !sshManager.isConnected {
                terminalController.localCurrentDirectory = projectPath
            }
            for file in template.files {
                let filePath = (projectPath as NSString).appendingPathComponent(file.name)
                try await activeProvider.writeFile(at: filePath, content: file.content)
            }
            await refreshDirectory()
            if let first = template.files.first {
                let firstPath = (projectPath as NSString).appendingPathComponent(first.name)
                await openItem(FileItem(id: firstPath, name: first.name, path: firstPath, isDirectory: false, size: 0))
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func deleteItem(_ item: FileItem) async {
        do {
            try await activeProvider.deleteItem(at: item.path, isDirectory: item.isDirectory)
            openTabs.removeAll { $0.id == item.path }
            if activeTabID == item.path {
                activeTabID = openTabs.last?.id
            }
            await refreshDirectory()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func importExternalFile(url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let destPath = (currentDirectory as NSString).appendingPathComponent(url.lastPathComponent)
            try await activeProvider.writeFile(at: destPath, content: content)
            await refreshDirectory()
            await openItem(FileItem(id: destPath, name: url.lastPathComponent, path: destPath, isDirectory: false, size: 0))
        } catch {
            lastError = error.localizedDescription
        }
    }

    func runActiveFile() async {
        guard let tab = activeTab else { return }
        await saveActiveTab()
        let theosPath = sshManager.activeProfile?.theosPath ?? "~/theos"
        await codeRunner.runActiveFile(
            tab: tab,
            directory: currentDirectory,
            ssh: sshManager,
            theosPath: theosPath,
            terminal: terminalController
        ) { [weak self] html in
            self?.webPreviewHTML = html
            self?.showWebPreview = true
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
        terminalController.localCurrentDirectory = localProvider.rootPath
        statusMessage = "Local"
        await refreshDirectory()
        terminalController.printLocalPrompt()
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
