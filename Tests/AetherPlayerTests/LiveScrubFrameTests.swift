import Testing
import CoreGraphics
@testable import AetherPlayer

/// AetherPlayer#21: a trackpad or Magic Mouse swipe shows full-size frames over the video.
struct LiveScrubFrameTests {
    @Test("frame width follows the surface in pixels, between 640 and 1920")
    func frameWidth() {
        #expect(PlayerViewModel.liveScrubFrameWidth(surfaceWidth: 800) == 1600)
        #expect(PlayerViewModel.liveScrubFrameWidth(surfaceWidth: 1512) == 1920)
        #expect(PlayerViewModel.liveScrubFrameWidth(surfaceWidth: 200) == 640)
        #expect(PlayerViewModel.liveScrubFrameWidth(surfaceWidth: 0) == 1920)
    }

    @Test("the frame comes down only for the swipe that ended, and not while a new one runs")
    func frameComesDown() {
        #expect(ScrubPreviewProvider.liveFrameComesDown(token: 3, current: 3, swipeActive: false))
        #expect(!ScrubPreviewProvider.liveFrameComesDown(token: 3, current: 3, swipeActive: true))
        #expect(!ScrubPreviewProvider.liveFrameComesDown(token: 2, current: 3, swipeActive: false))
    }
}
