import AetherEngine

struct AudioMenuRow: Identifiable, Equatable {
    let id: Int            // engine track index
    var engineIndex: Int { id }
    let label: String
    let isSelected: Bool
}

struct SubtitleMenuRow: Identifiable, Equatable {
    enum Kind: Equatable { case off, track(engineIndex: Int) }
    let id: Int            // -1 for Off, else engine index
    let kind: Kind
    let label: String
    let isSelected: Bool
}

private func channelLabel(_ channels: Int) -> String? {
    switch channels {
    case 0: return nil
    case 1: return String(localized: "Mono")
    case 2: return String(localized: "Stereo")
    case 6: return "5.1"
    case 8: return "7.1"
    default: return "\(channels)ch"
    }
}

/// `TrackInfo.isAtmos` answers for E-AC-3 JOC only; TrueHD Atmos shows in the codec profile.
func isTrueHDAtmos(_ t: TrackInfo) -> Bool {
    t.codec.lowercased() == "truehd" && (t.profile?.localizedCaseInsensitiveContains("Dolby Atmos") ?? false)
}

private func audioLabel(_ t: TrackInfo) -> String {
    var parts = [t.name.isEmpty ? String(localized: "Track \(t.id)") : t.name]
    if let lang = t.language, !lang.isEmpty { parts.append(lang.uppercased()) }
    if t.isAtmos || isTrueHDAtmos(t) { parts.append("Atmos") }
    else if t.isDTSX { parts.append("DTS:X") }
    else if let ch = channelLabel(t.channels) { parts.append(ch) }
    if t.isVisualImpaired { parts.append(String(localized: "Audio Description")) }
    return parts.joined(separator: " \u{00B7} ")
}

private func subtitleLabel(_ t: TrackInfo) -> String {
    var parts = [t.name.isEmpty ? String(localized: "Track \(t.id)") : t.name]
    if let lang = t.language, !lang.isEmpty { parts.append(lang.uppercased()) }
    return parts.joined(separator: " \u{00B7} ")
}

func audioMenuRows(_ tracks: [TrackInfo], activeIndex: Int?) -> [AudioMenuRow] {
    tracks.map { t in
        AudioMenuRow(id: t.id, label: audioLabel(t), isSelected: t.id == activeIndex)
    }
}

func subtitleMenuRows(_ tracks: [TrackInfo], selectedEngineIndex: Int?, isActive: Bool) -> [SubtitleMenuRow] {
    var rows: [SubtitleMenuRow] = [
        SubtitleMenuRow(id: -1, kind: .off, label: String(localized: "Off"), isSelected: !isActive)
    ]
    rows += tracks.map { t in
        SubtitleMenuRow(
            id: t.id,
            kind: .track(engineIndex: t.id),
            label: subtitleLabel(t),
            isSelected: isActive && t.id == selectedEngineIndex
        )
    }
    return rows
}

// MARK: - Disc titles + chapters (#67)

struct TitleMenuRow: Identifiable, Equatable {
    let id: Int            // engine title id
    let label: String
    let isSelected: Bool
}

struct ChapterMenuRow: Identifiable, Equatable {
    let id: Int            // engine chapter id
    let label: String
}

func discTimecode(_ seconds: Double) -> String {
    let t = Int(seconds.rounded())
    return String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
}

private func titleLabel(_ t: TitleInfo) -> String {
    var parts = [t.name.isEmpty ? String(localized: "Title \(t.id + 1)") : t.name]
    if t.durationSeconds > 0 { parts.append(discTimecode(t.durationSeconds)) }
    if t.chapterCount > 0 { parts.append(String(localized: "\(t.chapterCount) ch", comment: "Chapter count of a disc title")) }
    // AE#1034: the playlist file tells apart two cuts of the same length, which is how a Blu-ray
    // with several versions usually looks in this menu.
    if let playlist = t.playlist, !playlist.isEmpty { parts.append(playlist) }
    return parts.joined(separator: " \u{00B7} ")
}

func titleMenuRows(_ titles: [TitleInfo], selectedID: Int?) -> [TitleMenuRow] {
    titles.map { t in
        TitleMenuRow(id: t.id, label: titleLabel(t), isSelected: t.id == selectedID)
    }
}

func chapterName(_ chapter: ChapterInfo) -> String {
    chapter.name.isEmpty ? String(localized: "Chapter \(chapter.id + 1)") : chapter.name
}

/// Bitmap tracks sit where they were authored, which is where the first track already draws, so only
/// text tracks can be the second one.
func isBitmapSubtitle(codec: String) -> Bool {
    let codec = codec.lowercased()
    return ["pgs", "dvb", "dvd", "vobsub", "xsub", "sup"].contains { codec.contains($0) }
}

func secondarySubtitleRows(_ tracks: [TrackInfo], selectedEngineIndex: Int?, isActive: Bool) -> [SubtitleMenuRow] {
    subtitleMenuRows(tracks.filter { !isBitmapSubtitle(codec: $0.codec) || $0.id == selectedEngineIndex },
                     selectedEngineIndex: selectedEngineIndex, isActive: isActive)
}

func chapterMenuRows(_ chapters: [ChapterInfo]) -> [ChapterMenuRow] {
    chapters.map { c in
        ChapterMenuRow(id: c.id, label: "\(chapterName(c)) \u{00B7} \(discTimecode(c.startSeconds))")
    }
}
