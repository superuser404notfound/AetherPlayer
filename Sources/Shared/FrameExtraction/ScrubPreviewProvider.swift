import Foundation
import CoreGraphics
import AetherEngine

/// Session-scoped scrub-preview source. Configured once per playback session
/// with the session's `FrameExtractor`, then driven by
/// `update(fraction:durationSeconds:)` as the user scrubs. Publishes a
/// ready-to-draw `CGImage` so the transport bar stays free of extraction
/// detail. The extractor (owned by `PlayerViewModel`) handles decode, caching,
/// and cancel-on-supersede internally.
@Observable
@MainActor
final class ScrubPreviewProvider {

    /// The frame to draw above the playhead. Nil means "no image".
    private(set) var previewImage: CGImage?

    /// The full-size frame a trackpad swipe shows in place of the video (AetherPlayer#21). Nil means
    /// the video shows through.
    private(set) var liveFrame: CGImage?

    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var extractor: FrameExtractor?

    // Debounce + staleness control.
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var prewarmTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    @ObservationIgnored private var liveTarget: (seconds: Double, maxWidth: Int)?
    @ObservationIgnored private var liveTask: Task<Void, Never>?
    @ObservationIgnored private var liveGeneration = 0
    @ObservationIgnored private var liveActive = false

    init() {}

    /// Set up for a new playback session. `extractor` is the session extractor
    /// (nil if it could not be built); `enabled` mirrors that availability.
    func configure(extractor: FrameExtractor?, enabled: Bool) {
        reset()
        self.extractor = extractor
        self.enabled = enabled
    }

    /// Open the decode context ahead of the first scrub frame to hide
    /// cold-start latency. Safe to call repeatedly.
    func prewarm() {
        guard enabled, let extractor else { return }
        prewarmTask?.cancel()
        prewarmTask = Task { await extractor.prewarm() }
    }

    /// Drive the preview to a scrub position. `fraction` is 0...1 of the
    /// runtime. Debounced 60 ms so a fast swipe doesn't fire a decode per
    /// frame; the `generation` guard drops stale async results.
    func update(fraction: Double, durationSeconds: Double) {
        guard enabled, let extractor, durationSeconds > 0 else { return }
        let seconds = min(max(fraction, 0), 1) * durationSeconds

        generation += 1
        let gen = generation
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            if Task.isCancelled { return }
            let image = await extractor.thumbnail(at: seconds, maxWidth: 320)
            guard let self else { return }
            if gen == self.generation { self.previewImage = image }
        }
    }

    /// Drive the full-size frame to `seconds`. No debounce: one decode runs at a time and the next one
    /// takes the newest target, so the picture follows the fingers as fast as frames come out. The
    /// engine keeps decoding forward from the last frame, so a slow swipe costs a few frames per step.
    func updateLive(seconds: Double, maxWidth: Int) {
        guard enabled, let extractor, seconds.isFinite, maxWidth > 0 else { return }
        liveActive = true
        liveTarget = (max(seconds, 0), maxWidth)
        guard liveTask == nil else { return }
        let gen = liveGeneration
        liveTask = Task { [weak self] in
            guard let self else { return }
            while gen == self.liveGeneration, let target = self.liveTarget {
                self.liveTarget = nil
                let image = await extractor.preview(at: target.seconds, maxWidth: target.maxWidth)
                guard gen == self.liveGeneration else { return }
                if let image { self.liveFrame = image }
            }
            // A task that never ran past a newer endLive must not drop the newer swipe's handle.
            if gen == self.liveGeneration { self.liveTask = nil }
        }
    }

    /// The swipe ended: stop asking for frames but keep the last one up, so the old position does not
    /// flash before the seek lands. Returns the token `clearLive(ifStill:)` takes.
    func endLive() -> Int {
        liveGeneration += 1
        liveTask?.cancel()
        liveTask = nil
        liveTarget = nil
        liveActive = false
        return liveGeneration
    }

    /// Takes the frame down, unless another swipe started since `endLive()` handed out `token`.
    func clearLive(ifStill token: Int) {
        guard Self.liveFrameComesDown(token: token, current: liveGeneration, swipeActive: liveActive) else { return }
        liveFrame = nil
    }

    /// A seek that lands after the next swipe began must not take that swipe's frame down.
    nonisolated static func liveFrameComesDown(token: Int, current: Int, swipeActive: Bool) -> Bool {
        token == current && !swipeActive
    }

    /// Clear the visible image but keep the extractor (cheap re-show on the
    /// next scrub). Call on commit / cancel / hide.
    func clear() {
        loadTask?.cancel()
        loadTask = nil
        previewImage = nil
    }

    /// Full teardown for end of session. Drops the extractor reference;
    /// `PlayerViewModel` owns the extractor's `shutdown()`.
    func reset() {
        _ = endLive()
        liveFrame = nil
        loadTask?.cancel()
        loadTask = nil
        prewarmTask?.cancel()
        prewarmTask = nil
        previewImage = nil
        extractor = nil
        enabled = false
    }
}
