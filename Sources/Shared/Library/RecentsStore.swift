import Foundation
import Observation

/// Persists the recents list (and per-file resume position) as Codable JSON
/// in UserDefaults, newest first, capped at `limit`.
@Observable
@MainActor
final class RecentsStore {
    static let limit = 30
    /// The app's list. Every player window reads this one, so a file opened in one window shows up in
    /// the empty state of the others.
    static let shared = RecentsStore()
    private let defaults: UserDefaults
    private let key = "recents.v1"

    private(set) var items: [RecentItem] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    /// Insert or refresh an entry, moving it to the front and capping the list.
    func record(url: URL, bookmarkData: Data, duration: Double) {
        guard PlaybackHistory.isEnabled(defaults) else { return }
        let id = RecentItem.id(for: url)
        var existing = items.first { $0.id == id }
        items.removeAll { $0.id == id }
        if existing != nil {
            existing!.name = url.lastPathComponent
            existing!.bookmarkData = bookmarkData
            if duration > 0 { existing!.duration = duration }
            existing!.lastPlayed = Date()
            items.insert(existing!, at: 0)
        } else {
            items.insert(RecentItem(id: id, name: url.lastPathComponent,
                                    bookmarkData: bookmarkData,
                                    lastPositionSeconds: 0, duration: duration,
                                    lastPlayed: Date()), at: 0)
        }
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    func record(share url: URL, duration: Double) {
        record(url: url, bookmarkData: Data(), duration: duration)
    }

    func updatePosition(_ position: Double, duration: Double, for url: URL) {
        guard PlaybackHistory.isEnabled(defaults) else { return }
        let id = RecentItem.id(for: url)
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].lastPositionSeconds = position
        if duration > 0 { items[i].duration = duration }
        save()
    }

    func position(for url: URL) -> (position: Double, duration: Double)? {
        let id = RecentItem.id(for: url)
        guard let item = items.first(where: { $0.id == id }) else { return nil }
        return (item.lastPositionSeconds, item.duration)
    }

    func markFinished(_ url: URL) {
        let id = RecentItem.id(for: url)
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].lastPositionSeconds = 0
        save()
    }

    func remove(_ item: RecentItem) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Drops every entry at `url` or inside it, after the Library deleted that file or folder.
    func removeEntries(at url: URL) {
        let before = items.count
        items.removeAll { LibraryFiles.isSameOrInside(URL(fileURLWithPath: $0.id), url) }
        if items.count != before { save() }
    }

    /// Follows a rename or move in the Library, so the entry keeps its resume point instead of
    /// turning into a second one under the new path the next time the file is opened.
    func relocate(from old: URL, to new: URL) {
        let oldBase = LibraryFiles.canonicalPath(old)
        var changed = false
        items = items.map { item in
            let path = LibraryFiles.canonicalPath(URL(fileURLWithPath: item.id))
            guard LibraryFiles.isSameOrInside(URL(fileURLWithPath: path), old) else { return item }
            let moved = URL(fileURLWithPath: new.standardizedFileURL.path + path.dropFirst(oldBase.count))
            changed = true
            return RecentItem(id: moved.standardizedFileURL.path, name: moved.lastPathComponent,
                              bookmarkData: BookmarkAccess.bookmark(for: moved) ?? item.bookmarkData,
                              lastPositionSeconds: item.lastPositionSeconds, duration: item.duration,
                              lastPlayed: item.lastPlayed)
        }
        if changed { save() }
    }

    func clearAll() {
        items.removeAll()
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([RecentItem].self, from: data) else { return }
        items = decoded
        #if os(iOS)
        dropWebAddresses()
        #endif
    }

    #if os(iOS)
    /// Earlier builds recorded streams too, with whatever account sat in their address. Runs once.
    private func dropWebAddresses() {
        let done = "recents.webAddressesDropped"
        guard !defaults.bool(forKey: done) else { return }
        items.removeAll { item in
            var stale = false
            let url = try? URL(resolvingBookmarkData: item.bookmarkData, options: [.withoutUI, .withoutMounting],
                               relativeTo: nil, bookmarkDataIsStale: &stale)
            return url.map { !$0.isFileURL } ?? false
        }
        save()
        defaults.set(true, forKey: done)
    }
    #endif

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: key)
    }
}
