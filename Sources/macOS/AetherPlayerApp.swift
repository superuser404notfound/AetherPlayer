import SwiftUI
import AppKit
import UniformTypeIdentifiers

@main
struct AetherPlayerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @AppStorage(SubtitleAppearanceKey.size) private var subtitleSize = SubtitleSize.normal
    @AppStorage(AudioShapingSetting.speakersKey) private var speakers = AudioShapingSetting.Speakers.auto
    @AppStorage(AudioShapingSetting.dialogueKey) private var dialogueBoost = AudioShapingSetting.DialogueBoost.off
    @AppStorage(AudioShapingSetting.nightModeKey) private var nightMode = false
    @AppStorage(AudioShapingSetting.loudnessKey) private var loudness = AudioShapingSetting.Loudness.off
    @AppStorage(AudioShapingSetting.lfeInStereoKey) private var lfeInStereo = false
    @Environment(\.openWindow) private var openWindow
#if DIRECT_DISTRIBUTION
    @StateObject private var updater = Updater()
#endif

    private var windows: PlayerWindowRegistry { .shared }
    /// The player the menu bar acts on: the window that was key last (see PlayerWindowRegistry).
    private var model: PlayerViewModel? { windows.active?.model }

    var body: some Scene {
        // One engine per window, so files can play side by side.
        WindowGroup("AetherPlayer", id: PlayerWindowID.value) {
            PlayerWindowView()
        }
        // A relaunch opens one empty window instead of restoring every window of the last session
        // without its media.
        .restorationBehavior(.disabled)
        .windowResizability(.contentMinSize)
        .commands {
            // One Group for the app-menu entries: before Xcode 27 the commands builder takes at most
            // ten children, and the Sparkle entry of the direct-distribution build is the eleventh.
            Group {
                CommandGroup(replacing: .appInfo) {
                    Button("About AetherPlayer") { AboutPanel.show() }
                }
#if DIRECT_DISTRIBUTION
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates\u{2026}") { updater.checkForUpdates() }
                }
#endif
                CommandGroup(after: .appInfo) {
                    Button("Open Source Licenses\u{2026}") { openWindow(id: "licenses") }
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Window") { openWindow(id: PlayerWindowID.value) }
                    .keyboardShortcut("n", modifiers: .command)
                Divider()
                Button("Open\u{2026}") { openFile() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Open URL\u{2026}") {
                    windows.withActiveSession { $0.sheet = .url }
                }
                    .keyboardShortcut("l", modifiers: .command)
                Button("Network Shares\u{2026}") { windows.withActiveSession { $0.sheet = .shares } }
                    .keyboardShortcut("k", modifiers: .command)
                Button("Channel Lists\u{2026}") { windows.withActiveSession { $0.sheet = .channels } }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Open Folder\u{2026}") { openFolderPanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Frame As\u{2026}") {
                    if let model { SnapshotSaver.captureAndSave(model: model) }
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model?.hasMedia != true || model?.backend == .audio)
            }
            // The value first, as in the Audio menu. The video surface also takes [ ] and \ bare (the
            // keys IINA and mpv use); the Command versions here are the ones a text field cannot eat.
            CommandMenu("Playback") {
                if let model {
                    Text("Speed: \(rateLabel(model.rate))")
                    Button("Faster") { model.stepRateFaster() }
                        .keyboardShortcut("]", modifiers: .command)
                        .disabled(!model.hasMedia || PlaybackSpeed.faster(than: model.rate, upTo: model.maximumRate) == nil)
                    Button("Slower") { model.stepRateSlower() }
                        .keyboardShortcut("[", modifiers: .command)
                        .disabled(!model.hasMedia || PlaybackSpeed.slower(than: model.rate) == nil)
                    Button("Normal Speed") { model.resetRate() }
                        .keyboardShortcut("\\", modifiers: .command)
                        .disabled(!model.hasMedia || model.rate == PlaybackSpeed.normal)
                    Divider()
                    ForEach(model.offeredRates, id: \.self) { r in
                        Button(action: { model.setRate(r) }) {
                            Text((model.rate == r ? "\u{2713} " : "") + rateLabel(r))
                        }
                        .disabled(!model.hasMedia)
                    }
                    PlaybackJumpCommands(model: model)
                }
            }
            CommandMenu("Audio") {
                if let model {
                    ForEach(audioMenuRows(model.audioTracks, activeIndex: model.activeAudioTrackIndex)) { row in
                        Button(action: { model.selectAudio(engineIndex: row.engineIndex) }) {
                            Text((row.isSelected ? "\u{2713} " : "") + row.label)
                        }
                    }
                    Divider()
                    // Flat, with the value first: it reads as the heading of the three rows under it, and
                    // this is the one number a viewer nudging by ear wants without opening anything.
                    // The keys J and K do the same two steps on the video surface (KeyCatcherView), which
                    // is where the rest of the single-key transport lives. They are deliberately not menu
                    // key equivalents here: a bare letter as a menu shortcut fires from a text field too,
                    // and this app has one in the Open URL sheet.
                    Text("Audio delay: \(AudioDelay.label(model.audioDelaySeconds))")
                    Button("Delay Audio (+\(Int(AudioDelay.step * 1000)) ms)") {
                        model.adjustAudioDelay(by: AudioDelay.step)
                    }
                    .disabled(!model.canAdjustAudioDelay(by: AudioDelay.step))
                    Button("Advance Audio (-\(Int(AudioDelay.step * 1000)) ms)") {
                        model.adjustAudioDelay(by: -AudioDelay.step)
                    }
                    .disabled(!model.canAdjustAudioDelay(by: -AudioDelay.step))
                    Button("Reset Audio Delay") { model.resetAudioDelay() }
                        .disabled(model.audioDelaySeconds == 0)
                    Divider()
                    // Persisted like the delay, and bound to the same defaults as Settings (AE#923).
                    Picker("Speakers", selection: $speakers) {
                        ForEach(AudioShapingSetting.Speakers.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Dialogue boost", selection: $dialogueBoost) {
                        ForEach(AudioShapingSetting.DialogueBoost.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Night mode", isOn: $nightMode)
                    Picker("Raise quiet sources", selection: $loudness) {
                        ForEach(AudioShapingSetting.Loudness.allCases) { Text($0.label).tag($0) }
                    }
                    if speakers == .stereo {
                        Toggle("LFE in stereo downmix", isOn: $lfeInStereo)
                    }
                }
            }
            CommandMenu("Subtitles") {
                if let model {
                    ForEach(subtitleMenuRows(model.subtitleTracks,
                                             selectedEngineIndex: model.selectedSubtitleIndex,
                                             isActive: model.isSubtitleActive)) { row in
                        Button(action: {
                            switch row.kind {
                            case .off: model.disableSubtitle()
                            case .track(let idx): model.selectSubtitle(engineIndex: idx)
                            }
                        }) {
                            Text((row.isSelected ? "\u{2713} " : "") + row.label)
                        }
                    }
                    SubtitleCommands(model: model)
                }
            }
            // Into the system Window menu, not next to it: a CommandMenu("Window") does not merge
            // with the menu AppKit already provides, it adds a second one under the same name.
            CommandGroup(after: .windowArrangement) {
                Toggle("Always on Top", isOn: Binding(
                    get: { windows.active?.alwaysOnTop ?? false },
                    set: { windows.active?.alwaysOnTop = $0 }
                ))
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(windows.active == nil)
                Menu("Subtitle Size") {
                    ForEach(SubtitleSize.allCases) { size in
                        Button(action: { subtitleSize = size }) {
                            Text((subtitleSize == size ? "\u{2713} " : "") + size.label)
                        }
                    }
                }
            }
            StatsCommands()
            // Under Help because that is where someone goes when something is wrong. Both entries
            // exist so a report costs one drag or one save panel rather than a debugger.
            CommandGroup(after: .help) {
                Divider()
                Button("Reveal Diagnostics Log in Finder") {
                    DiagnosticsLog.shared.revealInFinder()
                }
                Button("Save Diagnostics Log\u{2026}") { saveDiagnosticsLog() }
            }
        }

        Window("Stats for Nerds", id: "stats") {
            Group {
                if let model {
                    // Rebuilt per player: the view binds the engine's diagnostics object in its init.
                    StatsInspectorView(model: model)
                        .id(ObjectIdentifier(model))
                } else {
                    Text("No player.")
                }
            }
            // Sizes the window through .contentMinSize. Applied here rather than inside
            // StatsInspectorView because iOS mounts that same view as a player overlay.
            .frame(minWidth: 320, minHeight: 420)
        }
        .windowResizability(.contentMinSize)
        .defaultPosition(.topTrailing)
        // SwiftUI auto-adds a Window-menu item for every Window scene, using its title. That collided with the
        // explicit StatsCommands button (which carries the Cmd-Shift-I shortcut), showing "Stats for Nerds" twice.
        // commandsRemoved() drops the auto item so only the explicit, shortcut-bearing entry remains.
        .commandsRemoved()

        Window("Open Source Licenses", id: "licenses") {
            LicensesView()
        }
        .defaultSize(width: 860, height: 560)
        // App-menu button above is the entry point; drop the auto Window-menu item.
        .commandsRemoved()

        Settings {
            PlaybackSettingsView()
        }
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .video, .matroska, .audio, .discImage]
        if panel.runModal() == .OK, let url = panel.url {
            windows.withActiveSession { $0.open(url) }
        }
    }

    /// Save panel over a merged copy of the session logs, so the sandboxed build can put the file
    /// somewhere the user can attach it from.
    private func saveDiagnosticsLog() {
        guard let snapshot = DiagnosticsLog.shared.exportSnapshot() else {
            NSSound.beep()
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = snapshot.lastPathComponent
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.copyItem(at: snapshot, to: destination)
    }

    private func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            let bm = BookmarkAccess.bookmark(for: url)
            windows.withActiveSession { session in
                Task { await session.model.openFolder(url, bookmarkData: bm) }
            }
        }
    }
}

/// The second half of the Playback menu. Its keys work bare on the picture (PlayerContainerView).
private struct PlaybackJumpCommands: View {
    let model: PlayerViewModel

    var body: some View {
        Divider()
        Button("Previous Chapter") { model.stepChapter(forward: false) }
            .disabled(model.chapters.isEmpty)
        Button("Next Chapter") { model.stepChapter(forward: true) }
            .disabled(model.chapters.isEmpty)
        Divider()
        Button("Previous Frame") { model.stepFrame(forward: false) }
            .disabled(!model.canStepFrames)
        Button("Next Frame") { model.stepFrame(forward: true) }
            .disabled(!model.canStepFrames)
        Button(model.abLoop.actionTitle) { model.pressABLoop() }
            .disabled(!model.canLoop)
        Divider()
        Button("Picture in Picture") { model.togglePictureInPicture?() }
            .disabled(!model.isPictureInPicturePossible && !model.isPictureInPictureActive)
        if model.recordingState.isRecording {
            Button("Stop Recording") { model.stopRecording() }
        } else {
            Button("Record\u{2026}") { RecordingPanel.start(model) }
                .disabled(!model.canRecord)
        }
    }
}

private struct SubtitleCommands: View {
    let model: PlayerViewModel

    private var shown: Bool { model.isSubtitleActive || model.isSecondarySubtitleActive }

    var body: some View {
        let second = secondarySubtitleRows(model.subtitleTracks, selectedEngineIndex: model.secondarySubtitleIndex,
                                           isActive: model.isSecondarySubtitleActive)
        if second.count > 1 {
            Menu("Second Subtitle") {
                ForEach(second) { row in
                    Button(action: { model.selectSecondarySubtitle(engineIndex: row.id == -1 ? nil : row.id) }) {
                        Text((row.isSelected ? "\u{2713} " : "") + row.label)
                    }
                }
            }
        }
        Divider()
        Text("Subtitle delay: \(SubtitleDelay.label(model.subtitleDelaySeconds))")
        Button("Show Subtitles Later") { model.adjustSubtitleDelay(by: SubtitleDelay.step) }
            .disabled(!shown)
        Button("Show Subtitles Earlier") { model.adjustSubtitleDelay(by: -SubtitleDelay.step) }
            .disabled(!shown)
        Button("Reset") { model.setSubtitleDelay(0) }
            .disabled(model.subtitleDelaySeconds == 0)
    }
}

private struct StatsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("Stats for Nerds") { openWindow(id: "stats") }
                .keyboardShortcut("i", modifiers: [.command, .shift])
        }
    }
}

extension UTType {
    /// ISO 9660 / UDF disc image (DVD / Blu-ray). Falls back to the `.iso` extension when the
    /// system UTI is unavailable, so the open panel and Finder association still work.
    static let discImage = UTType("public.iso-image") ?? UTType(filenameExtension: "iso") ?? .data
    /// Matroska video. The system does not reliably conform .mkv to public.movie in the open panel,
    /// so list it explicitly (paired with the UTImportedTypeDeclarations in the Info.plist) to
    /// un-gray .mkv files and let Finder associate the app.
    static let matroska = UTType("org.matroska.mkv") ?? UTType(filenameExtension: "mkv") ?? .movie
}
