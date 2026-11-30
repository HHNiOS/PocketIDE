import SwiftUI

struct MainIDEView: View {
    @StateObject private var store = WorkspaceStore()
    @State private var showSidebar = false
    @State private var showSSHSheet = false
    @State private var showTerminal = true
    @State private var bottomTab = 0
    @State private var terminalHeight: CGFloat = 220
    @State private var showNewFileAlert = false
    @State private var newFileName = ""

    var body: some View {
        ZStack(alignment: .leading) {
            Color(red: 0.09, green: 0.09, blue: 0.11).ignoresSafeArea()

            VStack(spacing: 0) {
                topToolbar
                tabBar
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
                    .frame(width: 280)
                    .transition(.move(edge: .leading))
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSSHSheet) {
            SSHConnectionSheet(store: store)
        }
        .alert("New File", isPresented: $showNewFileAlert) {
            TextField("Tweak.xm", text: $newFileName)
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
        HStack(spacing: 12) {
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

            Menu {
                ForEach(TheosCommand.allCases, id: \.self) { cmd in
                    Button(cmd.rawValue) {
                        showTerminal = true
                        bottomTab = 0
                        Task { await store.runTheos(cmd) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.theosRunner.isBuilding ? "hourglass" : "hammer.fill")
                    Text("Theos")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.blue.opacity(0.8))
                .foregroundColor(.white)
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
                onSave: {
                    Task { await store.saveActiveTab() }
                }
            )
        } else {
            VStack(spacing: 12) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 36))
                    .foregroundColor(.secondary)
                Text("Open a file or connect SSH")
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundColor(.secondary)
                HStack(spacing: 12) {
                    Button("Explorer") { withAnimation { showSidebar = true } }
                        .buttonStyle(.bordered)
                    Button("Connect SSH") { showSSHSheet = true }
                        .buttonStyle(.borderedProminent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var bottomDrawer: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $bottomTab) {
                    Text("Terminal").tag(0)
                    Text("Problems (\(store.theosRunner.diagnostics.count))").tag(1)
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
                List(store.theosRunner.diagnostics) { diag in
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
                .padding(.bottom, 8)

            if let err = store.lastError {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(.red)
                    .padding(.horizontal, 12)
            }

            List(store.files) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.isDirectory ? "folder.fill" : "doc.text")
                        .foregroundColor(item.isDirectory ? .yellow : .blue)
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
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
        }
        .background(Color(red: 0.11, green: 0.11, blue: 0.14))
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
                    TextField("THEOS Path", text: $theosPath)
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
            .navigationTitle("SSH & Theos Host")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
