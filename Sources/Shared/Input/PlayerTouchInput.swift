import CoreGraphics
import Foundation

/// Pure gesture-to-intent mappers for the iOS touch player, shared by the SwiftUI gesture catcher
/// and unit tests. The actual gestures live in SwiftUI (PlayerGestureCatcher) so they sit in the
/// overlay's z-order below the controls and above the video.
/// A two-finger trackpad swipe as both apps see it: each horizontal step (the first carries the
/// travel so far) with the speed of the fingers in points per second, then its end. Positive is to
/// the right. Vertical swipes never arrive here.
enum TrackpadScrubEvent { case moved(deltaX: CGFloat, speed: CGFloat), ended, cancelled }

enum PlayerTouchInput {
    /// Left third -> -interval, right third -> +interval, middle -> nil (handled as play/pause).
    static func skipSeconds(forTapX x: CGFloat, width: CGFloat, interval: Double) -> Double? {
        guard width > 0 else { return nil }
        if x < width / 3 { return -interval }
        if x > width * 2 / 3 { return interval }
        return nil
    }

    /// Upward drag raises the level. Returns a signed fraction of the drag height (unclamped; callers clamp).
    static func levelDelta(translationY: CGFloat, height: CGFloat) -> Double {
        guard height > 0 else { return 0 }
        return Double(-translationY / height)
    }

    /// Which edge strip a vertical drag starts in. Left strip = brightness, right strip = volume;
    /// the wide center is a dead zone so a minimize / other swipe there never changes a level.
    enum PanZone { case brightness, volume, none }

    /// Classify a drag's start X. The strip is `edgeFraction` of the width at each edge.
    static func zone(forStartX x: CGFloat, width: CGFloat, edgeFraction: CGFloat = 0.18) -> PanZone {
        guard width > 0 else { return .none }
        let edge = width * edgeFraction
        if x < edge { return .brightness }
        if x > width - edge { return .volume }
        return .none
    }

    /// Horizontal travel, in points, in which a fast trackpad swipe crosses the full timeline. Fixed
    /// rather than the view's width: how far fingers move has nothing to do with the window's size.
    static let trackpadScrubPointsPerTimeline: CGFloat = 4_000

    /// Seconds of video per point of a slow swipe, about one frame every two points. At the fast rate
    /// a two-hour film moved almost two seconds per point, which jumped from picture to picture
    /// instead of running like slow motion (AetherPlayer#21).
    static let trackpadScrubSlowSecondsPerPoint = 0.02

    /// Finger speed, in points per second, up to which a swipe counts as slow, and from which as fast.
    static let trackpadScrubSlowSpeed: CGFloat = 200
    static let trackpadScrubFastSpeed: CGFloat = 2_000

    /// Travel, in points along either axis, before a trackpad swipe commits to a direction: its
    /// first events are a fraction of a point and lean either way.
    static let trackpadScrubAxisLockDistance: CGFloat = 6

    /// Whether a trackpad swipe that has travelled this far scrubs: nil while too short to tell.
    static func trackpadScrubIsHorizontal(travelX: CGFloat, travelY: CGFloat) -> Bool? {
        guard max(abs(travelX), abs(travelY)) >= trackpadScrubAxisLockDistance else { return nil }
        return abs(travelX) > abs(travelY)
    }

    /// The swipe's travel with the fingers: right is positive whatever "Natural scrolling" is set to.
    /// macOS flips the sign when that is off, and the picture then ran against the fingers.
    static func fingerDeltaX(scrollingDeltaX: CGFloat, followsFingers: Bool) -> CGFloat {
        followsFingers ? scrollingDeltaX : -scrollingDeltaX
    }

    /// Seconds of video one point of travel is worth. Rises evenly in ratio between the slow and the
    /// fast speed, so there is no step to feel. A short clip never gets coarser than its fast rate.
    static func trackpadScrubSecondsPerPoint(speed: CGFloat, spanSeconds: Double) -> Double {
        let fast = spanSeconds / Double(trackpadScrubPointsPerTimeline)
        guard fast > trackpadScrubSlowSecondsPerPoint else { return fast }
        let position = (abs(speed) - trackpadScrubSlowSpeed) / (trackpadScrubFastSpeed - trackpadScrubSlowSpeed)
        let share = Double(min(max(position, 0), 1))
        return trackpadScrubSlowSecondsPerPoint * pow(fast / trackpadScrubSlowSecondsPerPoint, share)
    }

    /// Two-finger trackpad scrub: one step of the swipe moves the scrub on from where it already is.
    /// Clamped to 0...1 at every step, so travel past either end is dropped.
    static func scrubFraction(from current: Double, deltaX: CGFloat, speed: CGFloat, spanSeconds: Double) -> Double {
        guard spanSeconds > 0 else { return current }
        let seconds = Double(deltaX) * trackpadScrubSecondsPerPoint(speed: speed, spanSeconds: spanSeconds)
        return min(max(current + seconds / spanSeconds, 0), 1)
    }
}
