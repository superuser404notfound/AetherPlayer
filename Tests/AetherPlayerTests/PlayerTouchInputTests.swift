import Testing
import CoreGraphics
@testable import AetherPlayer

struct PlayerTouchInputTests {
    @Test func leftThirdSkipsBack() {
        #expect(PlayerTouchInput.skipSeconds(forTapX: 10, width: 300, interval: 10) == -10)
    }
    @Test func rightThirdSkipsForward() {
        #expect(PlayerTouchInput.skipSeconds(forTapX: 290, width: 300, interval: 10) == 10)
    }
    @Test func centerIsNil() {
        #expect(PlayerTouchInput.skipSeconds(forTapX: 150, width: 300, interval: 10) == nil)
    }
    @Test func zeroWidthIsNil() {
        #expect(PlayerTouchInput.skipSeconds(forTapX: 10, width: 0, interval: 10) == nil)
    }
    @Test func levelDeltaUpwardRaises() {
        #expect(PlayerTouchInput.levelDelta(translationY: -50, height: 100) == 0.5)
    }
    @Test func levelDeltaDownwardLowers() {
        #expect(PlayerTouchInput.levelDelta(translationY: 25, height: 100) == -0.25)
    }
    @Test func levelDeltaZeroHeightIsZero() {
        #expect(PlayerTouchInput.levelDelta(translationY: -50, height: 0) == 0)
    }
    @Test func zoneLeftStripIsBrightness() {
        #expect(PlayerTouchInput.zone(forStartX: 10, width: 300) == .brightness)
    }
    @Test func zoneRightStripIsVolume() {
        #expect(PlayerTouchInput.zone(forStartX: 290, width: 300) == .volume)
    }
    @Test func zoneCenterIsNone() {
        #expect(PlayerTouchInput.zone(forStartX: 150, width: 300) == .none)
    }
    @Test func zoneBoundaryJustInsideLeftEdge() {
        // edge = 300 * 0.18 = 54; x = 53 is inside the brightness strip.
        #expect(PlayerTouchInput.zone(forStartX: 53, width: 300) == .brightness)
    }
    @Test func zoneRightBoundaryJustInsideEdge() {
        #expect(PlayerTouchInput.zone(forStartX: 247, width: 300) == .volume)
    }
    @Test func zoneRightBoundaryAtEdgeIsNone() {
        #expect(PlayerTouchInput.zone(forStartX: 246, width: 300) == .none)
    }
    @Test func zoneZeroWidthIsNone() {
        #expect(PlayerTouchInput.zone(forStartX: 10, width: 0) == .none)
    }
    private let film = 7_200.0
    private func scrub(from current: Double, deltaX: CGFloat, speed: CGFloat, span: Double) -> Double {
        PlayerTouchInput.scrubFraction(from: current, deltaX: deltaX, speed: speed, spanSeconds: span)
    }
    @Test func fastTrackpadSwipeCrossesTheTimelineInFixedTravel() {
        let quarter = PlayerTouchInput.trackpadScrubPointsPerTimeline / 4
        let fast = PlayerTouchInput.trackpadScrubFastSpeed
        #expect(abs(scrub(from: 0.5, deltaX: quarter, speed: fast, span: film) - 0.75) < 1e-9)
        #expect(abs(scrub(from: 0.5, deltaX: -quarter, speed: fast, span: film) - 0.25) < 1e-9)
    }
    @Test func slowTrackpadSwipeMovesAFrameEveryTwoPoints() {
        let moved = (scrub(from: 0.5, deltaX: 2, speed: 50, span: film) - 0.5) * film
        #expect(abs(moved - 0.04) < 1e-6)
    }
    @Test func trackpadScrubRateOnlyRisesWithSpeed() {
        let rates = stride(from: CGFloat(0), through: 3_000, by: 100).map {
            PlayerTouchInput.trackpadScrubSecondsPerPoint(speed: $0, spanSeconds: film)
        }
        #expect(zip(rates, rates.dropFirst()).allSatisfy { $0 <= $1 })
    }
    @Test func shortClipKeepsOneRate() {
        let slow = PlayerTouchInput.trackpadScrubSecondsPerPoint(speed: 0, spanSeconds: 40)
        let fast = PlayerTouchInput.trackpadScrubSecondsPerPoint(speed: 5_000, spanSeconds: 40)
        #expect(slow == 0.01 && fast == 0.01)
    }
    @Test func swipeFollowsTheFingersWithNaturalScrollingOff() {
        #expect(PlayerTouchInput.fingerDeltaX(scrollingDeltaX: 5, followsFingers: true) == 5)
        #expect(PlayerTouchInput.fingerDeltaX(scrollingDeltaX: -5, followsFingers: false) == 5)
    }
    @Test func trackpadScrubClampsToTimeline() {
        let full = PlayerTouchInput.trackpadScrubPointsPerTimeline
        #expect(scrub(from: 0.9, deltaX: full, speed: 5_000, span: film) == 1)
        #expect(scrub(from: 0.1, deltaX: -full, speed: 5_000, span: film) == 0)
    }
    @Test func trackpadScrubPicksDirectionAfterLockDistance() {
        let lock = PlayerTouchInput.trackpadScrubAxisLockDistance
        #expect(PlayerTouchInput.trackpadScrubIsHorizontal(travelX: lock - 0.1, travelY: 0) == nil)
        #expect(PlayerTouchInput.trackpadScrubIsHorizontal(travelX: -lock, travelY: 1) == true)
        #expect(PlayerTouchInput.trackpadScrubIsHorizontal(travelX: 1, travelY: lock) == false)
        #expect(PlayerTouchInput.trackpadScrubIsHorizontal(travelX: lock, travelY: -lock) == false)
    }
}
