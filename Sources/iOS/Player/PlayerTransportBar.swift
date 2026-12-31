import SwiftUI
import AetherEngine

/// Bottom transport bar: touch scrubber (leading/trailing monospaced timecodes)
/// over a controls row (-10s / play-pause / +10s), with the backend badge. The
/// touch analog of macOS `TransportBar` (`Sources/macOS/Views/TransportBar.swift`),
/// dropping the volume slider, prev/next, rate menu, shuffle/repeat and
/// hover (touch has none of those) in favor of skip buttons for the arrow-key skip
/// macOS gets for free.
struct PlayerTransportBar: View {
    let model: PlayerViewModel
    @Binding var scrubbing: Bool
    @Binding var scrubFraction: Double
    let capturingFrame: Bool
    let onSaveFrame: () -> Void

    private var liveRange: ClosedRange<Double>? { model.scrubLiveRange }
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Text(model.leadingTimeLabel(scrubFraction: scrubbing ? scrubFraction : nil))
                    .font(.system(.caption, design: .monospaced)).foregroundStyle(.white)
                PlayerScrubBar(progress: model.playbackFraction, duration: model.scrubSpanSeconds,
                               marks: model.timelineMarks,
                               scrubPreview: model.scrubPreview, scrubbing: $scrubbing,
                               scrubFraction: $scrubFraction,
                               onSeek: { model.seek(to: (liveRange?.lowerBound ?? 0) + $0) })
                if model.isLive {
                    LiveEdgeButton(model: model)
                } else {
                    Text(formatTimecode(model.duration))
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.white)
                }
            }
            // Rate pill + backend badge on their own trailing row, so the centered skip/play group
            // below stays truly centered and never overlaps them on a narrow portrait width. Rate
            // applies to every backend, so the pill is always shown; the backend badge is conditional.
            HStack(spacing: 8) {
                if model.canRecord || model.recordingProgress != nil {
                    RecordButton(model: model) { model.startRecording(to: Self.recordingURL(model)) }
                    Spacer(minLength: 0)
                }
                if model.playlist != nil, !model.playsChannelList {
                    Button { model.toggleShuffle() } label: {
                        Image(systemName: "shuffle")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(model.shuffleEnabled ? Color.aetherPurple : .white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
                if model.backend != .audio {
                    Button(action: onSaveFrame) {
                        Image(systemName: "camera")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.white.opacity(capturingFrame ? 0.35 : 0.8))
                            .padding(8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(capturingFrame || !model.hasMedia)
                    .accessibilityLabel(Text("Save Frame"))
                }
                Menu {
                    ForEach(model.offeredRates, id: \.self) { r in
                        Button { model.setRate(r) } label: {
                            Text((model.rate == r ? "\u{2713} " : "") + rateLabel(r))
                        }
                    }
                } label: {
                    Text(rateLabel(model.rate))
                        .font(.system(.caption2, design: .monospaced))
                        .aetherBadge()
                }
                .menuIndicator(.hidden)

                if !backendBadge.isEmpty {
                    Text(backendBadge).font(.system(.caption2, design: .monospaced)).aetherBadge()
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            HStack(spacing: model.playlist != nil ? 24 : 40) {
                if model.playlist != nil {
                    skipButton(system: "backward.end.fill") { Task { await model.playPrevious() } }
                        .disabled(!model.hasPrevious)
                        .opacity(model.hasPrevious ? 1 : 0.35)
                }
                skipButton(system: "gobackward.10") { model.seek(by: -10) }
                Button(action: { model.primaryAction() }) {
                    Image(systemName: playButtonSymbol).font(.system(size: 34))
                }
                .buttonStyle(.plain).foregroundStyle(.white)
                .shadow(color: .aetherPurple.opacity(0.6), radius: 6)
                skipButton(system: "goforward.10") { model.seek(by: 10) }
                if model.playlist != nil {
                    skipButton(system: "forward.end.fill") { Task { await model.playNext() } }
                        .disabled(!model.hasNext)
                        .opacity(model.hasNext ? 1 : 0.35)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 28)
        .background(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.8)],
                                   startPoint: .top, endPoint: .bottom))
    }

    /// Recordings land in the Library, where they can be played, renamed and shared.
    private static func recordingURL(_ model: PlayerViewModel) -> URL {
        LibraryFiles.availableURL(for: model.suggestedRecordingName, in: LibraryFiles.root)
    }

    private func skipButton(system: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: system).font(.title) }
            .buttonStyle(.plain).foregroundStyle(.white)
    }
    private var playButtonSymbol: String {
        if model.isEnded { return "arrow.counterclockwise" }
        return model.isPlaying ? "pause.fill" : "play.fill"
    }
    private var backendBadge: String {
        switch model.backend {
        case .native: return "native"; case .software: return "sw"
        case .aether: return "aether"; case .audio: return "audio"; case .none: return ""
        }
    }
}
