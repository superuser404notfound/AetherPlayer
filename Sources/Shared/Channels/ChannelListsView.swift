import SwiftUI
import UniformTypeIdentifiers

/// The saved M3U lists.
struct ChannelListsView: View {
    let model: PlayerViewModel
    var onPlay: () -> Void = {}
    @State private var adding = false
    @State private var importing = false
    @State private var opened: ChannelListSource?

    private var sources: SecretList<ChannelListSource> { ChannelLists.sources }

    var body: some View {
        List {
            ForEach(sources.items) { source in
                NavigationLink {
                    ChannelsView(model: model, source: source, onPlay: onPlay)
                } label: {
                    Label { Text(verbatim: source.name) } icon: { Image(systemName: "list.and.film") }
                }
                .contextMenu {
                    Button("Delete", role: .destructive) { sources.remove(id: source.id) }
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { sources.remove(id: source.id) }
                }
            }
            Button { adding = true } label: { Label("Add List\u{2026}", systemImage: "plus") }
            Button { importing = true } label: { Label("Open List File\u{2026}", systemImage: "folder") }
        }
        .overlay {
            if sources.items.isEmpty {
                ContentUnavailableView("No Channel Lists", systemImage: "list.and.film",
                                       description: Text("Add the address of an M3U list from your provider or tuner."))
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle("Channel Lists")
        .navigationDestination(item: $opened) { ChannelsView(model: model, source: $0, onPlay: onPlay) }
        .sheet(isPresented: $adding) { ChannelListForm() }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.m3uPlaylist, UTType(filenameExtension: "m3u8") ?? .m3uPlaylist, .plainText]) { result in
            guard case .success(let url) = result else { return }
            opened = ChannelListSource(name: url.deletingPathExtension().lastPathComponent, url: url)
        }
    }
}

private struct ChannelListForm: View {
    @State private var name = ""
    @State private var address = ""
    @State private var saveFailed = false
    @Environment(\.dismiss) private var dismiss

    private var url: URL? { MediaURLValidation.normalized(address) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address, prompt: Text(verbatim: "http://tuner.local/lineup.m3u")).plainEntry()
                    TextField("Name (optional)", text: $name)
                } footer: {
                    Text("The address is kept in the Keychain, because it often contains your account.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if saveFailed {
                    Text("The Keychain did not save this entry.").foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Channel Lists")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(url == nil)
                }
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 260)
        #endif
    }

    private func save() {
        guard let url else { return }
        let source = ChannelListSource(name: name.isEmpty ? url.host ?? "" : name, url: url)
        if ChannelLists.sources.save(source) { dismiss() } else { saveFailed = true }
    }
}

/// The channels of one list, by group and by name.
struct ChannelsView: View {
    let model: PlayerViewModel
    let source: ChannelListSource
    /// For a list that was typed into Open URL and is not saved yet.
    var offersSaving = false
    var onPlay: () -> Void = {}

    private struct Query: Equatable {
        var group: String?
        var search = ""
        var loaded = 0
    }

    @State private var channels: [Channel] = []
    @State private var groups: [String] = []
    @State private var shown: [Channel] = []
    @State private var query = Query()
    @State private var failure: String?
    @State private var isLoading = true
    @State private var saved = false
    @State private var attempt = 0

    var body: some View {
        List(shown) { channel in
            Button {
                let list = shown
                Task { await model.play(channel, in: list) }
                onPlay()
            } label: {
                HStack(spacing: 12) {
                    ChannelLogo(url: channel.logo)
                    VStack(alignment: .leading) {
                        Text(verbatim: channel.name).lineLimit(1)
                        if query.group == nil, !channel.group.isEmpty {
                            Text(verbatim: channel.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .overlay {
            if isLoading {
                ProgressView()
            } else if let failure {
                ContentUnavailableView {
                    Label("Cannot load the channel list", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(verbatim: failure)
                } actions: {
                    Button("Try Again") { attempt += 1 }
                }
            } else if shown.isEmpty, !query.search.isEmpty {
                ContentUnavailableView.search(text: query.search)
            }
        }
        .searchable(text: $query.search)
        .navigationTitle(Text(verbatim: source.name))
        .toolbar {
            if !groups.isEmpty {
                ToolbarItem {
                    Picker("Group", selection: $query.group) {
                        Text("All Groups").tag(String?.none)
                        ForEach(groups, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                    }
                    .pickerStyle(.menu)
                }
            }
            if offersSaving {
                ToolbarItem {
                    Button { saved = ChannelLists.sources.save(source) } label: { saved ? Text("Saved") : Text("Save List") }
                        .disabled(saved || channels.isEmpty)
                }
            }
        }
        .task(id: attempt) { await load() }
        .task(id: query) {
            // Lists run to six figures of entries, so filtering stays off the main thread.
            let result = await M3U.filtered(channels, group: query.group, search: query.search)
            if !Task.isCancelled { shown = result }
        }
    }

    private func load() async {
        guard channels.isEmpty else { return }
        failure = nil
        isLoading = true
        defer { isLoading = false }
        // Set for a file picked in the importer.
        let scoped = source.url.startAccessingSecurityScopedResource()
        defer { if scoped { source.url.stopAccessingSecurityScopedResource() } }
        do {
            let loaded = try await M3U.load(source.url)
            channels = loaded
            groups = M3U.groups(loaded)
            query.loaded += 1
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }
}

private struct ChannelLogo: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "tv").foregroundStyle(.secondary)
        }
        .frame(width: 44, height: 30)
    }
}
