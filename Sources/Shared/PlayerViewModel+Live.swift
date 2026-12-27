import AetherEngine
import Foundation

/// The live timeline and the recorder.
extension PlayerViewModel {
    /// DVR window of a live session; nil on VOD (and on live before the first window publish).
    var scrubLiveRange: ClosedRange<Double>? {
        guard isLive, let range = seekableLiveRange, range.upperBound > range.lowerBound else { return nil }
        return range
    }
    /// Seconds the scrubber spans: the DVR window on live, the duration on VOD.
    var scrubSpanSeconds: Double {
        scrubLiveRange.map { $0.upperBound - $0.lowerBound } ?? duration
    }
    var playbackFraction: Double {
        if let range = scrubLiveRange {
            return min(max((currentTime - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
        }
        return duration > 0 ? currentTime / duration : 0
    }
    func seek(toScrubFraction fraction: Double) {
        seek(to: (scrubLiveRange?.lowerBound ?? 0) + fraction * scrubSpanSeconds)
    }

    /// The label left of the timeline. Live: the distance behind the edge ("-1:23"), empty at the edge.
    /// A file: the position. `scrubFraction` is set while the knob is being moved.
    func leadingTimeLabel(scrubFraction: Double?) -> String {
        guard isLive else { return formatTimecode(scrubFraction.map { $0 * duration } ?? currentTime) }
        let behind = scrubFraction.map { (1 - $0) * scrubSpanSeconds } ?? behindLiveSeconds
        return behind > 1 ? "-" + formatTimecode(behind) : ""
    }

    /// Chapter starts and the A-B stretch for the timeline, as 0...1 positions.
    var timelineMarks: TimelineMarks {
        guard !isLive, duration > 0 else { return TimelineMarks() }
        return TimelineMarks(chapters: TransportMath.chapterMarks(chapters, duration: duration),
                             loopStart: abLoop.start.map { $0 / duration }, loopEnd: abLoop.end.map { $0 / duration })
    }

    // MARK: Recording

    /// Only the routes on which the engine holds the connection can record, see its docs.
    var canRecord: Bool { isLive && hasMedia && (videoRoute == .loopback || videoRoute == .software) }

    var recordingProgress: RecordingProgress? {
        if case .recording(let progress) = recordingState { return progress }
        return nil
    }

    func startRecording(to url: URL) {
        Task {
            do {
                try await engine.startRecording(to: url)
            } catch is CancellationError {
                // Another open or a stop came first.
            } catch let failure as RecordingFailure {
                showNotice(PlayerNotice(RecordingText.failure(failure), kind: .warning))
            } catch {
                showNotice(PlayerNotice(error.localizedDescription, kind: .warning))
            }
        }
    }

    func stopRecording() {
        Task { await engine.stopRecording() }
    }

    var suggestedRecordingName: String {
        RecordingText.fileName(title: metadata?.title ?? playingName ?? "", date: Date())
    }
}

extension RecordingState {
    var isRecording: Bool {
        if case .recording = self { return true }
        return false
    }
}

struct TimelineMarks: Equatable {
    var chapters: [Double] = []
    var loopStart: Double?
    var loopEnd: Double?
}

enum RecordingText {
    /// "Channel 2026-12-27 21.04.05.ts". The recorder writes MPEG-TS.
    static func fileName(title: String, date: Date) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let name = title.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespaces))
        return (name.isEmpty ? "Live" : String(name.prefix(80))) + " " + stamp.string(from: date) + ".ts"
    }

    /// A line for a recording that ended, nil while nothing did.
    static func notice(from previous: RecordingState, to state: RecordingState) -> PlayerNotice? {
        switch state {
        case .idle, .recording:
            return nil
        case .failed(let failure):
            guard case .recording = previous else { return nil }
            return PlayerNotice(Self.failure(failure), kind: .warning)
        case .ended(let reason):
            guard case .recording(let progress) = previous else { return nil }
            if reason == .sourceReset {
                return PlayerNotice(String(localized: "The stream restarted, so the recording ended. What came before is saved."), kind: .warning)
            }
            return PlayerNotice(String(localized: "Recording saved as \(progress.url.lastPathComponent)"))
        }
    }

    static func failure(_ failure: RecordingFailure) -> String {
        switch failure {
        case .diskFull: String(localized: "The recording stopped because the disk is full.")
        case .unsupportedRoute, .notLive, .noStreamsToCopy: String(localized: "This stream cannot be recorded.")
        default: String(localized: "The recording could not be written.")
        }
    }
}
