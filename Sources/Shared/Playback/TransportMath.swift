import AetherEngine
import Foundation

/// The transport's arithmetic, kept free of the engine so it can be tested.
enum TransportMath {
    /// Where a jump by `delta` lands: inside the DVR window on live, inside the file otherwise.
    static func seekTarget(from current: Double, by delta: Double, duration: Double,
                           liveRange: ClosedRange<Double>?) -> Double {
        let target = current + delta
        if let liveRange { return min(max(target, liveRange.lowerBound), liveRange.upperBound) }
        return max(0, min(duration, target))
    }

    /// One frame's length. 24 fps when the source states no rate.
    static func frameSeconds(rate: Double?) -> Double {
        guard let rate, rate.isFinite, rate > 1 else { return 1.0 / 24 }
        return 1 / rate
    }

    static func currentChapter(_ chapters: [ChapterInfo], at seconds: Double) -> ChapterInfo? {
        // A seek onto a chapter can land a frame short of it.
        chapters.last { $0.startSeconds <= seconds + 0.25 }
    }

    /// The chapter a step leads to. Back goes to the start of the running chapter first, once it has
    /// played for three seconds, the way a CD player does it.
    static func chapter(_ chapters: [ChapterInfo], stepping forward: Bool, from seconds: Double) -> ChapterInfo? {
        if forward { return chapters.first { $0.startSeconds > seconds + 0.25 } }
        return chapters.last { $0.startSeconds <= seconds - 3 } ?? chapters.first
    }

    /// Chapter starts as 0...1 positions on the timeline, without the one at its very start.
    static func chapterMarks(_ chapters: [ChapterInfo], duration: Double) -> [Double] {
        guard duration > 0 else { return [] }
        return chapters.map { $0.startSeconds / duration }.filter { $0 > 0.001 && $0 < 1 }
    }
}
