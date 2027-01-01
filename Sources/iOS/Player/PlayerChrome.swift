import SwiftUI

struct PlayerChrome: View {
    let model: PlayerViewModel
    @State private var controlsVisible = true
    @State private var lastActivity = Date()
    @State private var scrubbing = false
    @State private var scrubFraction: Double = 0
    @State private var trackpadScrubbing = false
    /// Decided once per swipe, so a source that turns live mid-swipe still takes the frame down.
    @State private var trackpadLiveFrames = false
    @State private var showTracks = false
    @State private var showStats = false
    /// Held here, not in the transport bar: the bar leaves when the controls hide and would take the sheet along.
    @State private var savedFrame: DiagnosticsSnapshot?
    @State private var capturingFrame = false

    private let hideInterval: TimeInterval = 3.5

    var body: some View {
        ZStack {
            // Full-size frames of a trackpad swipe (AetherPlayer#21): over the video, under the subtitles.
            // Same bounds as the video, which ignores the safe area; inset, the frame sat smaller and shifted.
            LiveScrubFrameView(model: model)
                .ignoresSafeArea()
            PlayerGestureCatcher(
                onToggleControls: { toggleControls() },
                onSkip: { model.flashHUD($0 >= 0 ? .skipForward : .skipBackward); model.seek(by: $0); bumpActivity() },
                onTogglePlayPause: { model.togglePlayPause(); bumpActivity() },
                onSetBrightness: { model.setBrightness($0) },
                onSetVolume: { model.setVolume($0) }
            )
            // On-frame subtitles: above the video/catcher, below the controls and HUD. Non-hittable so
            // it never intercepts taps; the transport bar sits above it when controls are shown.
            SubtitleOverlay(model: model)
                .allowsHitTesting(false)
            // Stats for Nerds: a top-leading translucent panel over the video, toggled from the Tracks
            // sheet. Mounted below the controls so the transport bar and HUD stay on top. Stays visible
            // while toggled on (independent of controlsVisible). Scrolls internally if content overflows.
            if showStats {
                StatsInspectorView(model: model)
                    .frame(maxWidth: 340, maxHeight: .infinity, alignment: .top)
                    .background(Color.black.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.top, 60)
                    .padding([.leading, .bottom], 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if controlsVisible {
                VStack {
                    PlayerTopBar(model: model, onTracks: { showTracks = true; bumpActivity() })
                    Spacer()
                    PlayerTransportBar(model: model, scrubbing: $scrubbing, scrubFraction: $scrubFraction,
                                       capturingFrame: capturingFrame, onSaveFrame: saveFrame)
                }
                .transition(.opacity)
            }
            // Edge affordances hinting the vertical brightness/volume swipes. Shown with the controls,
            // hidden while scrubbing so they do not clutter the scrub preview.
            if controlsVisible && !scrubbing {
                PlayerSwipeHints()
                    .transition(.opacity)
            }
            // AetherEngine#1070: AirPlay plays the sound, but this title's picture stays here. Shown whether
            // the chrome is up or not, because the viewer is looking at the TV and wondering why it is black.
            if model.airPlayPictureStaysLocal {
                VStack {
                    Spacer()
                    AirPlayPictureBanner(canMove: model.airPlayPictureCanMoveToReceiver) {
                        model.showPictureOnAirPlayReceiver()
                    }
                    .padding(.bottom, controlsVisible ? 120 : 24)
                }
                .transition(.opacity)
            }
            // Touch/volume HUD: mounted above the chrome so it shows while controls are hidden (volume is
            // usually changed with the chrome down). Non-hittable so its 0-opacity frame never eats gestures.
            PlayerHUD(kind: model.hudKind ?? model.lastHudKind, level: model.hudLevel)
                .opacity(model.hudKind == nil ? 0 : 1)
                .animation(.easeInOut(duration: 0.2), value: model.hudKind)
                .allowsHitTesting(false)
            // Notices (the lip-sync value, the audio-drop warning) sit under where the top bar draws and
            // are shown whether the chrome is up or not: the delay is adjusted from the Tracks sheet, and
            // the drop warning is not something the viewer asked for at all.
            if let notice = model.notice {
                VStack {
                    HStack(spacing: 8) {
                        if let symbol = notice.symbol {
                            Image(systemName: symbol)
                        }
                        Text(notice.text)
                    }
                    .font(.callout)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 70)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
                .task(id: notice.id) {
                    try? await Task.sleep(for: .seconds(notice.seconds))
                    model.dismissNotice(id: notice.id)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.notice)
        .animation(.easeInOut(duration: 0.2), value: model.airPlayPictureStaysLocal)
        .gesture(TrackpadScrubGesture { trackpadScrub($0) })
        .sheet(isPresented: $showTracks) { TracksSheet(model: model, showStats: $showStats) }
        .sheet(item: $savedFrame) { DiagnosticsShareSheet(url: $0.url) }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
            guard controlsVisible else { return }          // hidden: leave hidden
            if scrubbing || showTracks || savedFrame != nil {                   // keep up while scrubbing / sheet open
                lastActivity = Date(); return
            }
            if shouldHideControls(now: Date().timeIntervalSinceReferenceDate,
                                  lastActivity: lastActivity.timeIntervalSinceReferenceDate,
                                  interval: hideInterval) {
                withAnimation { controlsVisible = false }
            }
        }
    }

    /// Single tap: toggle. Hiding must NOT go through bumpActivity (which forces visible).
    private func toggleControls() {
        if controlsVisible {
            withAnimation { controlsVisible = false }
        } else {
            lastActivity = Date()
            withAnimation { controlsVisible = true }
        }
    }
    /// Two-finger trackpad swipe: brings the chrome up and drives the same scrub state as a drag on
    /// the bar (knob, timecode), seeking once on release. On a file the picture itself follows the
    /// fingers (AetherPlayer#21); live keeps the thumbnail above the bar.
    private func trackpadScrub(_ event: TrackpadScrubEvent) {
        switch event {
        case .moved(let deltaX, let speed):
            guard model.scrubSpanSeconds > 0 else { return }
            let current = trackpadScrubbing ? scrubFraction : model.playbackFraction
            if !trackpadScrubbing {
                trackpadScrubbing = true
                trackpadLiveFrames = !model.isLive
                scrubbing = true
                bumpActivity()
            }
            scrubFraction = PlayerTouchInput.scrubFraction(from: current, deltaX: deltaX, speed: speed,
                                                          spanSeconds: model.scrubSpanSeconds)
            if !trackpadLiveFrames {
                model.scrubPreview.update(fraction: scrubFraction, durationSeconds: model.scrubSpanSeconds)
            } else {
                model.scrubPreview.updateLive(seconds: scrubFraction * model.duration,
                                              maxWidth: model.liveScrubFrameWidth)
            }
        case .ended, .cancelled:
            guard trackpadScrubbing else { return }
            if case .ended = event {
                trackpadLiveFrames ? model.seekAfterLiveScrub(to: scrubFraction * model.duration)
                    : model.seek(toScrubFraction: scrubFraction)
            } else {
                model.cancelLiveScrub()
            }
            trackpadScrubbing = false
            scrubbing = false
            model.scrubPreview.clear()
            lastActivity = Date()
        }
    }
    private func saveFrame() {
        guard !capturingFrame else { return }
        capturingFrame = true
        bumpActivity()
        Task {
            savedFrame = await FrameShare.capture(model)
            capturingFrame = false
        }
    }
    /// A user action (skip / play / open tracks): reset the timer and ensure controls are up.
    private func bumpActivity() {
        lastActivity = Date()
        if !controlsVisible { withAnimation { controlsVisible = true } }
    }
}

/// The picture of this title cannot follow AirPlay. With `canMove` the engine can switch the title to
/// a route the receiver plays itself, once the viewer says the device is a TV.
struct AirPlayPictureBanner: View {
    let canMove: Bool
    let onShowOnTV: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "airplayvideo")
            Text("AirPlay plays the sound only. The picture stays on this device.")
                .fixedSize(horizontal: false, vertical: true)
            if canMove {
                Button("Show on TV", action: onShowOnTV)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .font(.callout)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }
}
