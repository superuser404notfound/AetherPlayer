import Foundation

/// The subtitle offset in seconds, positive showing the lines later.
///
/// Kept per file, unlike `AudioDelay`: late subtitles are a property of the subtitle file (cut for
/// another release, another frame rate), not of the viewer's setup, so the next file starts at zero.
enum SubtitleDelay {
    static let maxAbsSeconds: Double = 60

    /// One key press.
    static let step: Double = 0.1
    /// For a file that is off by seconds.
    static let coarseStep: Double = 1

    static func clamp(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return min(max(seconds, -maxAbsSeconds), maxAbsSeconds)
    }

    /// Snapped to tenths, so a long run of presses never drifts off them.
    static func adjusted(_ current: Double, by delta: Double) -> Double {
        clamp(((clamp(current) + delta) * 10).rounded() / 10)
    }

    /// How far ahead the engine has to have cues decoded. Only an earlier offset reads ahead. A later one
    /// is served from the history the engine keeps, and asking for a reach anyway makes it download a
    /// remote file a second time (AetherEngine#1015).
    static func engineAdvance(_ seconds: Double) -> Double { max(0, -clamp(seconds)) }

    static func label(_ seconds: Double) -> String {
        let value = clamp(seconds)
        if value == 0 { return "0 s" }
        return (value > 0 ? "+" : "-") + String(format: "%.1f s", abs(value))
    }

    static func noticeText(_ seconds: Double) -> String {
        String(localized: "Subtitle delay \(label(seconds))")
    }
}
