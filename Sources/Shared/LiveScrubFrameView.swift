import SwiftUI

/// The full-size frame a trackpad swipe shows over the video (AetherPlayer#21), laid on the same
/// picture plane the subtitles use, so it lines up with the video under Fill too. Nothing while no
/// swipe frame is up.
struct LiveScrubFrameView: View {
    let model: PlayerViewModel

    var body: some View {
        GeometryReader { geo in
            if let image = model.scrubPreview.liveFrame {
                let videoSize = model.videoSize.width > 0
                    ? model.videoSize : CGSize(width: image.width, height: image.height)
                let rect = SubtitleOverlayView.pictureRect(videoSize: videoSize, in: geo.size,
                                                           fillArea: model.effectivePictureArea)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }
}
