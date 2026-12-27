import Foundation

/// A stretch of the file that repeats. The first press sets A, the second B, the third ends it.
struct ABLoop: Equatable {
    private(set) var start: Double?
    private(set) var end: Double?

    /// Shorter than this a loop is a stutter, and more likely a double press.
    static let minimumLength: Double = 0.5
    /// A playhead further past B than this was moved there by hand.
    static let overshoot: Double = 2

    var isSet: Bool { start != nil }
    var range: ClosedRange<Double>? {
        guard let start, let end else { return nil }
        return start...end
    }

    /// The loop after a press at `position`. A B before A swaps the two.
    func pressed(at position: Double) -> ABLoop {
        guard let start else { return ABLoop(start: position, end: nil) }
        guard end == nil else { return ABLoop() }
        guard abs(position - start) >= Self.minimumLength else { return self }
        return ABLoop(start: min(start, position), end: max(start, position))
    }

    init(start: Double? = nil, end: Double? = nil) {
        self.start = start
        self.end = end
    }

    /// Whether playback just ran over B. A seek past B is left alone, so the rest of the file stays reachable.
    func wraps(from previous: Double, to current: Double) -> Bool {
        guard let range else { return false }
        return previous < range.upperBound && current >= range.upperBound
            && current - range.upperBound <= Self.overshoot
    }

    /// What the next press does.
    var actionTitle: String {
        if range != nil { return String(localized: "End A-B Repeat") }
        return start == nil ? String(localized: "Set Repeat Start (A)") : String(localized: "Set Repeat End (B)")
    }

    var noticeText: String {
        if let range {
            return String(localized: "Repeating \(formatTimecode(range.lowerBound)) to \(formatTimecode(range.upperBound))")
        }
        if let start { return String(localized: "Repeat from \(formatTimecode(start)), press again at the end") }
        return String(localized: "A-B repeat off")
    }
}
