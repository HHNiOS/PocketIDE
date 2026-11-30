import SwiftUI
import UniformTypeIdentifiers

struct MainIDEView: View {
    @StateObject private var store = WorkspaceStore()
    @State private var showSidebar = false
    @State private var showSSHSheet = false
    @State private var showCommandPalette = false
    @State private var showFileImporter = false
    @State private var showTemplateSheet = false
    @State private var showTerminal = true
    @State private var bottomTab = 0
    @State private var terminalHeight: CGFloat = 220
    @State private var showNewFileAlert = false
    @State private var newFileName = ""
    @State private var searchQuery = ""

    var body: some View {
        ZStack(alignment: .leading) {
            Color(red: 0.09, green: 0.09, blue: 0.11).ignoresSafeArea()

            VStack(spacing: 0) {
                topToolbar
                if !store.openTabs.isEmpty {
                    tabBar
                }
                editorArea
                if showTerminal {
                    bottomDrawer
                }
            }

            if showSidebar {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { showSidebar = false } }

                fileExplorerDrawer
                    .frame(width: 285)
                    .transition(.move(edge: .leading))
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSSHSheet) {
            SSHConnectionSheet(store: store)
        }
        .sheet(isPresented: $showCommandPalette) {
            CommandPaletteSheet(
                store: store,
                onNewFile: { showNewFileAlert = true },
                onNewProject: { showTemplateSheet = true },
                onOpenFilesApp: { showFileImporter = true },
                onOpenSSH: { showSSHSheet = true },
                onToggleTerminal: { showTerminal.toggle() }
            )
        }
        .sheet(isPresented: $showTemplateSheet) {
            NewProjectTemplateSheet(store: store)
        }
        .sheet(isPresented: $store.showWebPreview) {
            WebPreviewSheet(
                title: store.activeTab?.name ?? "Preview",
                htmlContent: store.webPreviewHTML ?? "",
                baseDirectory: store.sshManager.isConnected ? nil : URL(fileURLWithPath: store.currentDirectory)
            )
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.sourceCode, .plainText, .text, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await store.importExternalFile(url: url) }
            }
        }
        .alert("New File", isPresented: $showNewFileAlert) {
            TextField("main.py / index.html / Tweak.xm", text: $newFileName)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Create") {
                let name = newFileName
                newFileName = ""
                Task { await store.createNewFile(name: name) }
            }
            Button("Cancel", role: .cancel) { newFileName = "" }
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { showSidebar.toggle() }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 16, weight: .medium))
            }

            Button {
                showSSHSheet = true
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(store.sshManager.isConnected ? Color.green : Color.gray)
                        .frame(width: 7, height: 7)
                    Text(store.statusMessage)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08))
                .cornerRadius(6)
            }

            Spacer()

            if store.activeTab != nil {
                Button {
                    showTerminal = true
                    bottomTab = 0
                    Task { await store.runActiveFile() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.codeRunner.isRunning ? "hourglass" : "play.fill")
                        Text("Run")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.8))
                    .foregroundColor(.white)
                    .cornerRadius(6)
                }
            }

            Button {
                showCommandPalette = true
            } label: {
                Image(systemName: "command")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(6)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(6)
            }

            Button {
                withAnimation(.easeOut(duration: 0.2)) { showTerminal.toggle() }
            } label: {
                Image(systemName: "terminal")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(showTerminal ? .blue : .secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(red: 0.12, green: 0.12, blue: 0.15))
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(store.openTabs) { tab in
                    let isActive = tab.id == store.activeTabID
                    HStack(spacing: 6) {
                        Image(systemName: LanguageRegistry.iconName(for: tab.name, isDirectory: false))
                            .font(.system(size: 11))
                            .foregroundColor(iconColor(for: tab.name, isDirectory: false))
                        Text(tab.isDirty ? "• \(tab.name)" : tab.name)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(isActive ? .white : .secondary)
                        Button {
                            store.closeTab(tab.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(isActive ? Color(red: 0.16, green: 0.16, blue: 0.20) : Color.clear)
                    .onTapGesture { store.activeTabID = tab.id }
                }
            }
        }
        .frame(height: 34)
        .background(Color(red: 0.10, green: 0.10, blue: 0.13))
    }

    @ViewBuilder
    private var editorArea: some View {
        if let idx = store.activeTabIndex {
            CodeEditorView(
                text: Binding(
                    get: { store.openTabs[idx].content },
                    set: { newValue in
                        store.openTabs[idx].content = newValue
                        store.openTabs[idx].isDirty = true
                    }
                ),
                filename: store.openTabs[idx].name,
                onSave: {
                    Task { await store.saveActiveTab() }
                },
                onRun: {
                    showTerminal = true
                    bottomTab = 0
                    Task { await store.runActiveFile() }
                }
            )
        } else {
            welcomeView
        }
    }

    private var welcomeView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("PocketIDE")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("Code, preview & run locally or over SSH/SFTP")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("QUICK START")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)

                    HStack(spacing: 10) {
                        quickActionCard(title: "New Project", subtitle: "Python, Web, C++, Swift, Theos", icon: "plus.square.on.square", color: .blue) {
                            showTemplateSheet = true
                        }
                        quickActionCard(title: "Open File", subtitle: "Import from iOS Files", icon: "folder.badge.plus", color: .orange) {
                            showFileImporter = true
                        }
                    }

                    HStack(spacing: 10) {
                        quickActionCard(title: "Connect SSH", subtitle: "Remote SFTP & Linux/Mac Shell", icon: "server.rack", color: .green) {
                            showSSHSheet = true
                        }
                        quickActionCard(title: "Commands", subtitle: "All IDE actions & tools", icon: "command", color: .purple) {
                            showCommandPalette = true
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("WHAT YOU CAN DO")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)

                    capabilityRow(icon: "globe", color: .red, text: "HTML/CSS/JS Live Preview directly on iPhone")
                    capabilityRow(icon: "curlybraces", color: .yellow, text: "Run JavaScript offline via built-in JS engine & local shell")
                    capabilityRow(icon: "paintbrush", color: .cyan, text: "Syntax highlighting for Swift, Python, C/C++, JS, HTML, Go, Rust")
                    capabilityRow(icon: "terminal", color: .green, text: "SSH Terminal + SFTP to run Python, Swift, Clang, or Theos remotely")
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func quickActionCard(title: String, subtitle: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundColor(color)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
            .padding(12)
            .background(Color.white.opacity(0.05))
            .cornerRadius(12)
        }
    }

    private func capabilityRow(icon: String, color: Color, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(color)
                .frame(width: 20)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundColor(.secondary)
        }
    }

    private var bottomDrawer: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $bottomTab) {
                    Text("Terminal").tag(0)
                    Text("Problems (\(store.allDiagnostics.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)

                Spacer()

                Button {
                    terminalHeight = terminalHeight > 260 ? 180 : 320
                } label: {
                    Image(systemName: terminalHeight > 260 ? "chevron.down" : "chevron.up")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(red: 0.12, green: 0.12, blue: 0.15))

            if bottomTab == 0 {
                SSHTerminalView(controller: store.terminalController)
            } else {
                List(store.allDiagnostics) { diag in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(diag.file):\(diag.line):\(diag.column)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(diag.severity.contains("error") ? .red : .yellow)
                        Text(diag.message)
                            .font(.system(size: 12, design: .monospaced))
                    }
                    .listRowBackground(Color.clear)
                }
                .listStyle(.plain)
            }
        }
        .frame(height: terminalHeight)
    }

    private var fileExplorerDrawer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("EXPLORER")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.secondary)
                Spacer()
                Button { showTemplateSheet = true } label: {
                    Image(systemName: "folder.badge.plus")
                }
                Button { showNewFileAlert = true } label: {
                    Image(systemName: "doc.badge.plus")
                }
                Button { Task { await store.navigateUp() } } label: {
                    Image(systemName: "arrow.up.to.line")
                }
                Button { Task { await store.refreshDirectory() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .padding(12)

            Text(store.currentDirectory)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)

            TextField("Filter files...", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if let err = store.lastError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .padding(.horizontal, 12)
            }

            let filtered = searchQuery.isEmpty
                ? store.files
                : store.files.filter { $0.name.localizedCaseInsensitiveContains(searchQuery) }

            List(filtered) { item in
                HStack(spacing: 8) {
                    Image(systemName: LanguageRegistry.iconName(for: item.name, isDirectory: item.isDirectory))
                        .foregroundColor(iconColor(for: item.name, isDirectory: item.isDirectory))
                        .font(.system(size: 13))
                    Text(item.name)
                        .font(.system(size: 13, design: .monospaced))
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    Task {
                        await store.openItem(item)
                        if !item.isDirectory {
                            withAnimation { showSidebar = false }
                        }
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        Task { await store.deleteItem(item) }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
        }
        .background(Color(red: 0.11, green: 0.11, blue: 0.14))
    }

    private func iconColor(for filename: String, isDirectory: Bool) -> Color {
        switch LanguageRegistry.iconColorName(for: filename, isDirectory: isDirectory) {
        case "yellow": return .yellow
        case "orange": return .orange
        case "blue": return .blue
        case "red": return .red
        case "cyan": return .cyan
        case "purple": return .purple
        case "green": return .green
        default: return .secondary
        }
    }
}

struct NewProjectTemplateSheet: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var folderName = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Project Folder Name") {
                    TextField("MyProject (optional)", text: $folderName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section("Choose Template") {
                    ForEach(ProjectTemplate.allCases) { template in
                        Button {
                            let name = folderName
                            Task {
                                await store.createProject(from: template, folderName: name)
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: template.icon)
                                    .frame(width: 24)
                                    .foregroundColor(.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(template.rawValue)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    Text(template.subtitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Project")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct CommandPaletteSheet: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    let onNewFile: () -> Void
    let onNewProject: () -> Void
    let onOpenFilesApp: () -> Void
    let onOpenSSH: () -> Void
    let onToggleTerminal: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section("File & Workspace") {
                    Button("New Project from Template") { dismiss(); onNewProject() }
                    Button("New Empty File") { dismiss(); onNewFile() }
                    Button("Import File from Files App") { dismiss(); onOpenFilesApp() }
                    if store.activeTab != nil {
                        Button("Save Active File") {
                            dismiss()
                            Task { await store.saveActiveTab() }
                        }
                    }
                }

                Section("Run & Preview") {
                    if store.activeTab != nil {
                        Button("Run Active File (Auto-detect)") {
                            dismiss()
                            Task { await store.runActiveFile() }
                        }
                    }
                    Button("Toggle Terminal / Problems") { dismiss(); onToggleTerminal() }
                }

                Section("SSH & Remote Build") {
                    Button("SSH Hosts & SFTP Connection") { dismiss(); onOpenSSH() }
                    if store.sshManager.isConnected {
                        ForEach(TheosCommand.allCases, id: \.self) { cmd in
                            Button("Run Remote: \(cmd.rawValue)") {
                                dismiss()
                                Task { await store.runTheos(cmd) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Command Palette")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

struct SSHConnectionSheet: View {
    @ObservedObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = "Mac / VPS"
    @State private var host = ""
    @State private var port = "22"
    @State private var username = ""
    @State private var password = ""
    @State private var remotePath = "~"
    @State private var theosPath = "~/theos"

    var body: some View {
        NavigationStack {
            Form {
                if store.sshManager.isConnected {
                    Section("Active Connection") {
                        Text(store.statusMessage)
                            .font(.system(.body, design: .monospaced))
                        Button("Disconnect", role: .destructive) {
                            Task {
                                await store.disconnectSSH()
                                dismiss()
                            }
                        }
                    }
                }

                if !store.savedProfiles.isEmpty {
                    Section("Saved Hosts") {
                        ForEach(store.savedProfiles) { profile in
                            Button {
                                let savedPass = KeychainHelper.loadPassword(for: profile.id) ?? ""
                                Task {
                                    await store.connectSSH(profile: profile, password: savedPass)
                                    if store.sshManager.isConnected { dismiss() }
                                }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(profile.name).font(.headline)
                                    Text(profile.displayAddress)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for idx in indexSet {
                                store.deleteProfile(store.savedProfiles[idx])
                            }
                        }
                    }
                }

                Section("New SSH Host") {
                    TextField("Name", text: $name)
                    TextField("Host / IP", text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Port", text: $port)
                        .keyboardType(.numberPad)
                    TextField("Username", text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                    TextField("Remote Path", text: $remotePath)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("THEOS Path (optional)", text: $theosPath)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("Save & Connect") {
                        let profile = SSHProfile(
                            name: name,
                            host: host,
                            port: Int(port) ?? 22,
                            username: username,
                            defaultRemotePath: remotePath,
                            theosPath: theosPath
                        )
                        store.addProfile(profile, password: password)
                        Task {
                            await store.connectSSH(profile: profile, password: password)
                            if store.sshManager.isConnected { dismiss() }
                        }
                    }
                    .disabled(host.isEmpty || username.isEmpty)
                }
            }
            .navigationTitle("SSH & SFTP Host")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
