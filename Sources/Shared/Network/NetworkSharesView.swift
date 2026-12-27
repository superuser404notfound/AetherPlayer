import SwiftUI

/// The saved SMB servers, and the way into their shares.
struct NetworkSharesView: View {
    let model: PlayerViewModel
    var onPlay: () -> Void = {}
    @State private var editing: SMBServer?

    private var servers: SecretList<SMBServer> { NetworkShares.servers }

    var body: some View {
        List {
            ForEach(servers.items) { server in
                NavigationLink {
                    SMBFolderView(model: model, server: server, folder: nil, onPlay: onPlay)
                } label: {
                    Label { Text(verbatim: server.title) } icon: { Image(systemName: "externaldrive.connected.to.line.below") }
                }
                .contextMenu {
                    Button("Edit\u{2026}") { editing = server }
                    Button("Delete", role: .destructive) { servers.remove(id: server.id) }
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { servers.remove(id: server.id) }
                    Button("Edit\u{2026}") { editing = server }
                }
            }
            Button { editing = SMBServer() } label: {
                Label("Add Server\u{2026}", systemImage: "plus")
            }
        }
        .overlay {
            if servers.items.isEmpty {
                ContentUnavailableView("No Network Shares", systemImage: "externaldrive.connected.to.line.below",
                                       description: Text("Add a NAS or a computer that shares files over SMB."))
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle("Network Shares")
        .sheet(item: $editing) { SMBServerForm(server: $0) }
    }
}

private struct SMBServerForm: View {
    @State private var server: SMBServer
    @State private var address: String
    @State private var saveFailed = false
    @Environment(\.dismiss) private var dismiss

    init(server: SMBServer) {
        _server = State(initialValue: server)
        _address = State(initialValue: server.port.map { "\(SMBAddress.urlHost(server)):\($0)" } ?? SMBAddress.urlHost(server))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address, prompt: Text(verbatim: "nas.local"))
                        .plainEntry()
                    TextField("Name (optional)", text: $server.name)
                    TextField("User", text: $server.user).plainEntry()
                    SecureField("Password", text: $server.password)
                } footer: {
                    Text("Leave the user empty to connect as a guest. The password is kept in the Keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if saveFailed {
                    Text("The Keychain did not save this entry.").foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text(verbatim: "SMB"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(SMBServer.parseAddress(address) == nil)
                }
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 340)
        #endif
    }

    private func save() {
        guard let parsed = SMBServer.parseAddress(address) else { return }
        server.host = parsed.host
        server.port = parsed.port
        if NetworkShares.servers.save(server) { dismiss() } else { saveFailed = true }
    }
}

/// The shares of a server (`folder` nil), or one folder on it.
private struct SMBFolderView: View {
    let model: PlayerViewModel
    let server: SMBServer
    let folder: URL?
    let onPlay: () -> Void

    @State private var entries: [SMBEntry]?
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        List(entries ?? []) { entry in
            if entry.isFolder {
                NavigationLink {
                    SMBFolderView(model: model, server: server, folder: entry.url, onPlay: onPlay)
                } label: {
                    Label { Text(verbatim: entry.name) } icon: { Image(systemName: "folder") }
                }
            } else {
                let playable = LibraryFiles.libraryPlayableExtensions.contains(entry.url.pathExtension.lowercased())
                Button {
                    let list = entries ?? []
                    Task { await model.play(entry, in: list) }
                    onPlay()
                } label: {
                    HStack {
                        Label { Text(verbatim: entry.name) } icon: {
                            Image(systemName: isAudioExtension(entry.url) ? "music.note" : playable ? "film" : "doc")
                        }
                        Spacer()
                        if let size = entry.size {
                            Text(size, format: .byteCount(style: .file)).foregroundStyle(.secondary).font(.caption)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!playable)
            }
        }
        .overlay {
            if let failure {
                ContentUnavailableView {
                    Label("Cannot open the network share", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: failure)
                } actions: {
                    Button("Try Again") { attempt += 1 }
                }
            } else if entries == nil {
                ProgressView()
            } else if entries?.isEmpty == true {
                ContentUnavailableView("Empty Folder", systemImage: "folder")
            }
        }
        .navigationTitle(Text(verbatim: folder?.lastPathComponent ?? server.title))
        .task(id: attempt) { await load() }
    }

    private func load() async {
        // Coming back from a subfolder keeps the list instead of asking the server again.
        guard entries == nil || failure != nil else { return }
        failure = nil
        do {
            if let folder {
                entries = try await SMBShareClient.entries(at: folder, on: server)
            } else {
                entries = try await SMBShareClient.shares(on: server).compactMap { share in
                    SMBAddress.url(server: server, share: share).map { SMBEntry(url: $0, name: share, isFolder: true, size: nil) }
                }
            }
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

extension View {
    /// An address or an account name: no capitals, no corrections.
    @ViewBuilder func plainEntry() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }
}
