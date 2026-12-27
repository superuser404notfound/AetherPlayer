import AetherEngine
import SwiftUI

/// Pieces of the transport and the track menus that both platforms draw the same way.

/// Chapter starts and the A-B stretch over a scrub track of `height`.
struct TimelineMarksView: View {
    let marks: TimelineMarks
    let height: CGFloat

    var body: some View {
        Canvas { context, size in
            if let start = marks.loopStart {
                let x = start * size.width
                let end = (marks.loopEnd ?? start) * size.width
                context.fill(Path(CGRect(x: x, y: 0, width: max(2, end - x), height: size.height)),
                             with: .color(.yellow.opacity(0.8)))
            }
            for mark in marks.chapters {
                context.fill(Path(CGRect(x: mark * size.width - 1, y: 0, width: 2, height: size.height)),
                             with: .color(.black.opacity(0.7)))
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

/// LIVE, red at the edge and gray behind it. A press goes back to the edge.
struct LiveEdgeButton: View {
    let model: PlayerViewModel

    var body: some View {
        Button { model.seekToLiveEdge() } label: {
            HStack(spacing: 5) {
                Circle().fill(model.isAtLiveEdge ? Color.red : Color.gray)
                    .frame(width: 7, height: 7)
                Text("LIVE").font(.system(.caption, design: .monospaced)).bold()
            }
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }
}

/// Starts a recording, or shows how long the running one is and ends it.
struct RecordButton: View {
    let model: PlayerViewModel
    let onStart: () -> Void

    var body: some View {
        Button {
            if model.recordingProgress != nil { model.stopRecording() } else { onStart() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: model.recordingProgress == nil ? "record.circle" : "stop.circle.fill")
                    .foregroundStyle(.red)
                if let progress = model.recordingProgress {
                    Text(formatTimecode(progress.durationSeconds))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.white)
                }
            }
            .font(.title3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.recordingProgress == nil ? Text("Record\u{2026}") : Text("Stop Recording"))
    }
}

/// The chapters with the running one marked. A view of its own, because it follows the clock.
struct ChapterRows: View {
    let model: PlayerViewModel
    var onPick: () -> Void = {}

    var body: some View {
        let current = model.currentChapterID
        ForEach(chapterMenuRows(model.chapters)) { row in
            Button {
                model.selectChapter(id: row.id)
                onPick()
            } label: {
                HStack {
                    Image(systemName: row.id == current ? "play.fill" : "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(row.id == current ? AnyShapeStyle(Color.aetherPurple) : AnyShapeStyle(.secondary))
                    Text(row.label)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct ChapterList: View {
    let model: PlayerViewModel
    let onPick: () -> Void

    var body: some View {
        List { ChapterRows(model: model, onPick: onPick) }
            .navigationTitle("Chapters")
    }
}

/// The subtitle offset in tenths and in whole seconds.
struct SubtitleDelayRows: View {
    let model: PlayerViewModel

    var body: some View {
        HStack {
            Text(verbatim: SubtitleDelay.label(model.subtitleDelaySeconds))
                .monospacedDigit()
            Spacer()
            step(-SubtitleDelay.coarseStep, "backward")
            step(-SubtitleDelay.step, "minus")
            step(SubtitleDelay.step, "plus")
            step(SubtitleDelay.coarseStep, "forward")
        }
        // A List row sends a tap to every button in it unless each one claims its own hit area.
        .buttonStyle(.borderless)
        Button("Reset") { model.setSubtitleDelay(0) }
            .disabled(model.subtitleDelaySeconds == 0)
    }

    private func step(_ delta: Double, _ symbol: String) -> some View {
        Button { model.adjustSubtitleDelay(by: delta) } label: { Image(systemName: symbol).frame(minWidth: 20) }
            .accessibilityLabel(Text(verbatim: SubtitleDelay.label(delta)))
    }
}
