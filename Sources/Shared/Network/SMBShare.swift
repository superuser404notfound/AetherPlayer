import AetherEngine
import AetherEngineSMB
import Foundation
import SMBClient

/// A saved SMB server. The password only ever leaves this record for the login itself.
struct SMBServer: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    /// What the list shows. Empty shows the address.
    var name = ""
    var host = ""
    var port: Int?
    /// Empty signs in as guest, then anonymously.
    var user = ""
    var password = ""

    var title: String { name.isEmpty ? host : name }

    /// "nas.local", "10.0.0.5:1445", "smb://nas/": what people type into an address field.
    static func parseAddress(_ text: String) -> (host: String, port: Int?)? {
        var address = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.contains("://") { address = "smb://" + address }
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "smb",
              let host = parts.host?.trimmingCharacters(in: ["[", "]"]), !host.isEmpty,
              // SMBClient traps on a port that is out of range.
              parts.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        return (host, parts.port)
    }
}

/// A file or folder on a share, as the browser lists it.
struct SMBEntry: Identifiable, Hashable, Sendable {
    let url: URL
    let name: String
    let isFolder: Bool
    let size: Int64?
    var id: URL { url }
}

/// `smb://user@host/share/path`, the address a file on a share is known by in the player, the playlist
/// and the recents. It names the account and never the password.
enum SMBAddress {
    static func url(server: SMBServer, share: String, path: String = "") -> URL? {
        var parts = URLComponents()
        parts.scheme = "smb"
        parts.host = urlHost(server)
        parts.port = server.port
        if !server.user.isEmpty { parts.user = server.user }
        let segments = [share] + path.split(separator: "/").map(String.init)
        parts.path = "/" + segments.joined(separator: "/")
        return parts.url
    }

    /// An IPv6 address needs its brackets inside a URL.
    static func urlHost(_ server: SMBServer) -> String {
        server.host.contains(":") ? "[\(server.host)]" : server.host
    }

    static func parts(_ url: URL) -> (share: String, path: String)? {
        let segments = url.pathComponents.filter { $0 != "/" }
        guard let share = segments.first else { return nil }
        return (share, segments.dropFirst().joined(separator: "/"))
    }

    static func isSMB(_ url: URL) -> Bool { url.scheme?.lowercased() == "smb" }

    /// The saved server behind an address. The account decides between two entries for one host.
    static func server(for url: URL, in servers: [SMBServer]) -> SMBServer? {
        servers.first {
            $0.host.caseInsensitiveCompare(url.host ?? "") == .orderedSame
                && $0.port == url.port && $0.user == (url.user(percentEncoded: false) ?? "")
        }
    }
}

enum SMBFailure: LocalizedError {
    case unknownServer(String)

    var errorDescription: String? {
        switch self {
        case .unknownServer(let host): String(localized: "The network share on \(host) is no longer saved.")
        }
    }
}

/// Lists shares and folders and opens files. Every call uses a connection of its own: one client holds
/// one share at a time, and a folder opened while another is still loading would swap it underneath.
enum SMBShareClient {
    /// Subtitle files are read into memory whole.
    private static let maxSubtitleBytes: UInt64 = 20 * 1024 * 1024

    static func shares(on server: SMBServer) async throws -> [String] {
        try await withClient(server) { client in
            try await client.listShares()
                // The low bits are the kind (0 is a disk), the high one marks administrative shares.
                .filter { $0.type.rawValue & 0xFFFF == 0 && !$0.name.hasSuffix("$") }
                .map(\.name)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
    }

    static func entries(at folder: URL, on server: SMBServer) async throws -> [SMBEntry] {
        guard let (share, path) = SMBAddress.parts(folder) else { return [] }
        return try await withClient(server) { client in
            try await client.connectShare(share)
            return sorted(try await client.listDirectory(path: path)
                .filter { $0.name != "." && $0.name != ".." && !$0.name.hasPrefix(".") && !$0.isHidden && !$0.isSystem }
                .map { SMBEntry(url: folder.appending(path: $0.name), name: $0.name, isFolder: $0.isDirectory,
                                size: $0.isDirectory ? nil : Int64(clamping: $0.size)) })
        }
    }

    /// Folders first, each half in Finder order.
    static func sorted(_ entries: [SMBEntry]) -> [SMBEntry] {
        entries.sorted { a, b in
            a.isFolder != b.isFolder ? a.isFolder : a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func openFile(_ url: URL, on server: SMBServer) async throws -> MediaSource {
        guard let (share, path) = SMBAddress.parts(url), !path.isEmpty else { throw URLError(.badURL) }
        var address = URLComponents()
        address.scheme = "smb"
        address.host = SMBAddress.urlHost(server)
        address.port = server.port
        guard let root = address.url else { throw URLError(.badURL) }
        let connection = try await SMBConnection.connect(
            server: root, share: share, path: path, user: server.user, password: server.password)
        return .custom(SMBIOReader(source: connection,
                                   discImageProbeEnabled: url.pathExtension.lowercased() == "iso"))
    }

    /// The subtitle files next to a video, copied into `folder` so the engine can read them as local files.
    static func subtitles(nextTo media: URL, on server: SMBServer, into folder: URL) async throws -> [ExternalSubtitleTrack] {
        guard let (share, path) = SMBAddress.parts(media) else { return [] }
        let parent = (path as NSString).deletingLastPathComponent
        return try await withClient(server) { client in
            try await client.connectShare(share)
            let files = try await client.listDirectory(path: parent).filter { !$0.isDirectory && $0.size <= maxSubtitleBytes }
            let names = SubtitleFiles.matches(for: media.lastPathComponent, in: files.map(\.name))
            guard !names.isEmpty else { return [] }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var tracks: [ExternalSubtitleTrack] = []
            for name in names {
                let data = try await client.download(path: parent.isEmpty ? name : parent + "/" + name)
                // The server names the file, so only its last component may pick the place.
                let target = folder.appendingPathComponent((name as NSString).lastPathComponent)
                try data.write(to: target)
                tracks.append(SubtitleFiles.track(url: target, name: name, mediaName: media.lastPathComponent))
            }
            return tracks
        }
    }

    private static func withClient<T>(_ server: SMBServer, _ work: (SMBClient) async throws -> T) async throws -> T {
        let client = server.port.map { SMBClient(host: server.host, port: $0) } ?? SMBClient(host: server.host)
        defer { client.session.disconnect() }
        if server.user.isEmpty {
            do { try await client.login(username: "guest", password: nil) } catch {
                try await client.login(username: nil, password: nil)
            }
        } else {
            try await client.login(username: server.user, password: server.password)
        }
        let result = try await work(client)
        _ = try? await client.logoff()
        return result
    }
}

@MainActor
enum NetworkShares {
    static let servers = SecretList<SMBServer>(account: "network-shares")
}
