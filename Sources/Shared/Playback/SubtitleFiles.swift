import AetherEngine
import Foundation
import UniformTypeIdentifiers

/// Subtitle files lying next to a video: `Film.srt`, `Film.de.srt`, `Film.en.forced.ass` for `Film.mkv`.
enum SubtitleFiles {
    static let showsAutomaticallyKey = "playback.showsSubtitleFiles"

    /// Extensions the engine reads as a subtitle file of its own.
    static let extensions: Set<String> = ["srt", "ass", "ssa", "vtt", "sub", "sup"]

    static let contentTypes: [UTType] = extensions.sorted().compactMap { UTType(filenameExtension: $0) } + [.plainText]

    static func showsAutomatically(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: showsAutomaticallyKey) as? Bool ?? true
    }

    /// The names among `names` that belong to `mediaName`, the plain one first.
    /// VobSub is a pair, opened by its `.idx`, which finds the `.sub` beside it. That needs both on
    /// disk (`pairs`), and without them its `.sub` is left out, since it cannot be read alone.
    static func matches(for mediaName: String, in names: [String], pairs: Bool = false) -> [String] {
        let lowercased = Set(names.map { $0.lowercased() })
        let base = (mediaName as NSString).deletingPathExtension.lowercased()
        guard !base.isEmpty else { return [] }
        return names.filter { name in
            let ext = (name as NSString).pathExtension.lowercased()
            let other = (name as NSString).deletingPathExtension.lowercased()
            if ext == "idx" {
                guard pairs, lowercased.contains(other + ".sub") else { return false }
            } else {
                guard extensions.contains(ext), ext != "sub" || !lowercased.contains(other + ".idx") else { return false }
            }
            let stem = (name as NSString).deletingPathExtension.lowercased()
            return stem == base || stem.hasPrefix(base + ".")
        }
        .sorted { a, b in
            let (la, lb) = ((a as NSString).deletingPathExtension.count, (b as NSString).deletingPathExtension.count)
            return la == lb ? a.localizedStandardCompare(b) == .orderedAscending : la < lb
        }
    }

    /// The track for one file, its language and flags read from the dotted parts between the two names.
    static func track(url: URL, name: String, mediaName: String) -> ExternalSubtitleTrack {
        let base = (mediaName as NSString).deletingPathExtension
        let stem = (name as NSString).deletingPathExtension
        let tags = stem.dropFirst(base.count).split(separator: ".").map { $0.lowercased() }
        let flags = Set(tags)
        // "hi" is Hindi, and on many releases "hearing impaired". It counts as the language only when no
        // other part names one.
        let language = tags.first { tag in
            let code = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? tag
            return (2...3).contains(code.count) && !["sdh", "cc", "hi"].contains(tag)
                && Locale(identifier: "en").localizedString(forLanguageCode: code) != nil
        } ?? (flags.contains("hi") ? "hi" : nil)
        return ExternalSubtitleTrack(
            url: url, name: name, language: language,
            isForced: flags.contains("forced"),
            isHearingImpaired: !flags.isDisjoint(with: ["sdh", "cc"]) || (flags.contains("hi") && language != "hi"),
            isDefault: flags.contains("default"))
    }

    /// Which of the files shows when no language preference picked a track: the one named exactly like
    /// the video, else the first full one. Files that are only in named languages stay off when the
    /// viewer asked for a different language.
    static func automaticIndex(_ tracks: [ExternalSubtitleTrack], preferred: [String]) -> Int? {
        if let plain = tracks.firstIndex(where: { $0.language == nil && !$0.isForced }) { return plain }
        return preferred.isEmpty ? tracks.firstIndex { !$0.isForced } : nil
    }

    /// The files next to a local video the app may read.
    static func tracks(nextTo media: URL, fileManager: FileManager = .default) -> [ExternalSubtitleTrack] {
        let folder = media.deletingLastPathComponent()
        let names = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []
        return matches(for: media.lastPathComponent, in: names, pairs: true).map {
            track(url: folder.appendingPathComponent($0), name: $0, mediaName: media.lastPathComponent)
        }
    }
}
