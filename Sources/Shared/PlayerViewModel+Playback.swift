import AetherEngine
import Foundation

/// Chapters, frame steps and A-B repeat.
extension PlayerViewModel {
    // MARK: Chapters

    var currentChapterID: Int? { TransportMath.currentChapter(chapters, at: currentTime)?.id }

    func stepChapter(forward: Bool) {
        guard let chapter = TransportMath.chapter(chapters, stepping: forward, from: currentTime) else { return }
        selectChapter(id: chapter.id)
        showNotice(PlayerNotice(chapterName(chapter)))
    }

    // MARK: Subtitle delay

    func adjustSubtitleDelay(by delta: Double) {
        guard isSubtitleActive || isSecondarySubtitleActive else { return }
        setSubtitleDelay(SubtitleDelay.adjusted(subtitleDelaySeconds, by: delta))
    }

    // MARK: Frame steps

    var canStepFrames: Bool { hasMedia && !isAudioOnly && !isLive && !isEnded }

    /// Moves the paused picture by one frame. While playing, the first press pauses.
    func stepFrame(forward: Bool) {
        guard canStepFrames else { return }
        if state == .playing || holdsForCapture { togglePlayPause(); return }
        let frame = TransportMath.frameSeconds(rate: engine.sourceVideoFrameRate)
        let target = (frameStepTarget ?? currentTime) + (forward ? frame : -frame)
        frameStepTarget = max(0, min(target, max(0, duration - frame)))
        guard frameStepTask == nil else { return }
        // One seek at a time. A held key moves the target, and the next seek takes the newest.
        frameStepTask = Task { [weak self] in
            var landed: Double?
            while let self, let target = self.frameStepTarget, target != landed {
                landed = target
                await self.engine.seek(to: target, exact: true)
            }
            self?.frameStepTask = nil
            self?.frameStepTarget = nil
        }
    }

    // MARK: A-B repeat

    var canLoop: Bool { hasMedia && !isLive && duration > 0 }

    func pressABLoop() {
        guard canLoop, !isEnded else { return }
        abLoop = abLoop.pressed(at: currentTime)
        stageNextTrack()
        showNotice(PlayerNotice(abLoop.noticeText))
    }

    func repeatLoopIfDue(from previous: Double, to current: Double) {
        guard !loopSeekInFlight, state == .playing, abLoop.wraps(from: previous, to: current),
              let start = abLoop.range?.lowerBound else { return }
        loopSeekInFlight = true
        Task {
            await engine.seek(to: start, exact: true)
            loopSeekInFlight = false
        }
    }
}
