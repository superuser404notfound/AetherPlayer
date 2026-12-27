import Foundation

struct Channel: Identifiable, Hashable, Sendable {
    /// Its place in the list. Two channels may share an address.
    let id: Int
    let name: String
    let group: String
    let logo: URL?
    let url: URL
    let headers: [String: String]
    /// False for a film, which providers list next to their channels.
    var isLive = true
}

/// A saved M3U list. Its address often holds an account name and a password, so it is kept in the Keychain.
struct ChannelListSource: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var url: URL
}

/// Reads M3U channel lists, the format IPTV providers and tuners hand out.
enum M3U {
    enum Failure: LocalizedError {
        case notAList, empty, http(Int)

        var errorDescription: String? {
            switch self {
            case .notAList: String(localized: "This is not an M3U channel list.")
            case .empty: String(localized: "The list has no channels.")
            case .http(let status): String(localized: "The server answered with status \(status).")
            }
        }
    }

    static let extensions: Set<String> = ["m3u", "m3u8"]
    /// Providers with every film they own in one list come close to this.
    static let maxBytes = 200 * 1024 * 1024

    /// An HLS stream uses the same extension and the same first line. Its own tags tell it apart.
    /// Not by any `#EXT-X-` tag: some panels put one of those into their channel lists.
    static func isHLS(_ text: String) -> Bool {
        ["#EXT-X-TARGETDURATION", "#EXT-X-STREAM-INF", "#EXT-X-MEDIA-SEQUENCE"].contains { text.contains($0) }
    }

    /// A stated length or a film's file extension means there is an end to play to.
    static func isLive(_ url: URL, seconds: Double) -> Bool {
        !url.isFileURL && seconds <= 0 && !filmExtensions.contains(url.pathExtension.lowercased())
    }

    private static let filmExtensions = videoExtensions.union(["mp3", "flac", "m4a"]).subtracting(["ts", "m2ts", "mts", "flv"])

    /// Whether an address the user typed is a channel list and not a stream. `.m3u8` is left to the
    /// player, since nearly all of those are HLS.
    static func looksLikeList(_ url: URL) -> Bool {
        if url.pathExtension.lowercased() == "m3u" { return true }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return query.contains { $0.name.lowercased() == "type" && ($0.value ?? "").lowercased().hasPrefix("m3u") }
    }

    static func parse(_ text: String, base: URL?) -> [Channel] {
        var channels: [Channel] = []
        var name = "", group = "", logo: URL?, headers: [String: String] = [:], seconds = 0.0
        func reset() { name = ""; group = ""; logo = nil; headers = [:]; seconds = 0 }

        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return }
            if let info = line.dropping("#EXTINF:") {
                let (attributes, title) = splitInfo(info)
                seconds = Double(info.prefix { $0.isNumber || $0 == "-" || $0 == "." }) ?? 0
                name = title.isEmpty ? attributes["tvg-name"] ?? "" : title
                group = attributes["group-title"] ?? ""
                logo = attributes["tvg-logo"].flatMap { URL(string: $0) }.flatMap { isHTTP($0) ? $0 : nil }
                return
            }
            if let value = line.dropping("#EXTGRP:") {
                if group.isEmpty { group = value.trimmingCharacters(in: .whitespaces) }
                return
            }
            if let option = line.dropping("#EXTVLCOPT:") {
                let pair = option.split(separator: "=", maxSplits: 1).map(String.init)
                guard pair.count == 2 else { return }
                switch pair[0].lowercased() {
                case "http-user-agent": headers["User-Agent"] = pair[1]
                case "http-referrer", "http-referer": headers["Referer"] = pair[1]
                default: break
                }
                return
            }
            if line.hasPrefix("#") || line.hasPrefix("\u{FEFF}#") { return }

            // Kodi's way of writing request headers: http://host/stream|User-Agent=x&Referer=y
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                for pair in parts[1].split(separator: "&") {
                    let field = pair.split(separator: "=", maxSplits: 1).map(String.init)
                    if field.count == 2 { headers[field[0]] = field[1].removingPercentEncoding ?? field[1] }
                }
            }
            defer { reset() }
            guard let url = URL(string: parts[0], relativeTo: base)?.absoluteURL,
                  isHTTP(url) || (url.isFileURL && base?.isFileURL == true) else { return }
            channels.append(Channel(id: channels.count, name: name.isEmpty ? url.deletingPathExtension().lastPathComponent : name,
                                    group: group, logo: logo, url: url, headers: headers,
                                    isLive: isLive(url, seconds: seconds)))
        }
        return channels
    }

    private static func isHTTP(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host?.isEmpty == false
    }

    /// `-1 tvg-logo="..." group-title="News, local",Channel` into its attributes and the name. The name
    /// starts at the first comma outside quotes.
    static func splitInfo(_ info: String) -> (attributes: [String: String], title: String) {
        var quoted = false
        var comma: String.Index?
        for index in info.indices {
            if info[index] == "\"" { quoted.toggle() }
            if info[index] == ",", !quoted { comma = index; break }
        }
        let head = comma.map { String(info[..<$0]) } ?? info
        let title = comma.map { String(info[info.index(after: $0)...]).trimmingCharacters(in: .whitespaces) } ?? ""
        var attributes: [String: String] = [:]
        for match in head.matches(of: /([A-Za-z0-9_-]+)="([^"]*)"/) {
            attributes[match.1.lowercased()] = String(match.2)
        }
        return (attributes, title)
    }

    static func decode(_ data: Data) -> String {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    @concurrent
    static func load(_ url: URL) async throws -> [Channel] {
        let data: Data
        if url.isFileURL {
            data = try Data(contentsOf: url)
        } else {
            var request = URLRequest(url: url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            // Ephemeral, so neither the list nor its address with the account lands in a cache on disk.
            let session = URLSession(configuration: .ephemeral)
            defer { session.finishTasksAndInvalidate() }
            let (body, response) = try await session.data(for: request)
            if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
                throw Failure.http(status)
            }
            data = body
        }
        guard data.count <= maxBytes else { throw Failure.notAList }
        let text = decode(data)
        guard !isHLS(text) else { throw Failure.notAList }
        let channels = parse(text, base: url)
        guard !channels.isEmpty else { throw text.contains("#EXTM3U") ? Failure.empty : Failure.notAList }
        return channels
    }

    /// The groups in the order the list names them.
    static func groups(_ channels: [Channel]) -> [String] {
        var seen = Set<String>()
        return channels.map(\.group).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    @concurrent
    static func filtered(_ channels: [Channel], group: String?, search: String) async -> [Channel] {
        filter(channels, group: group, search: search)
    }

    static func filter(_ channels: [Channel], group: String?, search: String) -> [Channel] {
        let query = search.trimmingCharacters(in: .whitespaces)
        return channels.filter { channel in
            (group == nil || channel.group == group)
                && (query.isEmpty || channel.name.localizedStandardContains(query))
        }
    }
}

private extension String {
    func dropping(_ prefix: String) -> String? {
        let text = hasPrefix("\u{FEFF}") ? dropFirst() : self[...]
        return text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : nil
    }
}

@MainActor
enum ChannelLists {
    static let sources = SecretList<ChannelListSource>(account: "channel-lists")
}
