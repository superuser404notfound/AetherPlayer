import SwiftUI
import AetherEngine

/// The app's playback settings, shared by the macOS Preferences window (Cmd-,) and the iOS Settings
/// tab, which appends its own sections as `footer`. One view rather than two, because every setting
/// here is read in `PlayerViewModel.load` on both platforms: a settings screen that existed on one of
/// them left the other's values reachable only by editing defaults by hand.
///
/// The playback settings apply to the next file opened, not to what is playing. That is a property of
/// where they are read (`LoadOptions`, once per session) rather than a simplification, so each one
/// says so. The subtitle appearance is the exception: the overlay reads it on every frame.
struct PlaybackSettingsView<Footer: View>: View {

    private let footer: Footer

    init(@ViewBuilder footer: () -> Footer) {
        self.footer = footer()
    }

    // The mode's raw value; see AudioBridgeSetting for why the stored form is the engine's spelling.
    @AppStorage(AudioBridgeSetting.defaultsKey) private var audioBridgeMode = AudioBridgeSetting.defaultMode.rawValue
    // 0 == Auto (engine default); otherwise a forward-buffer segment count
    // (AetherEngine #102, engine clamps to 4...150).
    @AppStorage("playback.forwardBufferSegments") private var forwardBufferSegments = 0
    // AetherEngine#846 and #1039, off by default; see UpscalingSetting.
    @AppStorage(UpscalingSetting.enabledKey) private var enhancedUpscaling = false
    @AppStorage(UpscalingSetting.lineArtKey) private var lineArtUpscaling = false
    #if os(macOS)
    @AppStorage(StartFullScreenSetting.defaultsKey) private var startsInFullScreen = false
    #endif
    // Sodalite#118, Original by default; see PictureSizeSetting.
    @AppStorage(PictureSizeSetting.defaultsKey) private var pictureSize = PictureSizeSetting.original
    // AetherEngine#731, on by default; see TrueHDAtmosSetting.
    @AppStorage(TrueHDAtmosSetting.defaultsKey) private var trueHDAtmosHeights = true
    @AppStorage(TrueHDAtmosSetting.layoutKey) private var objectAudioLayout = TrueHDAtmosSetting.defaultLayout.rawValue
    // AetherEngine#923; see AudioShapingSetting.
    @AppStorage(AudioShapingSetting.speakersKey) private var speakers = AudioShapingSetting.Speakers.auto
    @AppStorage(AudioShapingSetting.dialogueKey) private var dialogueBoost = AudioShapingSetting.DialogueBoost.off
    @AppStorage(AudioShapingSetting.nightModeKey) private var nightMode = false
    @AppStorage(AudioShapingSetting.loudnessKey) private var loudness = AudioShapingSetting.Loudness.off
    @AppStorage(AudioShapingSetting.lfeInStereoKey) private var lfeInStereo = false
    // AetherEngine AE#455. macOS only, see where it is shown below.
    #if os(macOS)
    @AppStorage("playback.forceDolbyVisionOnNonDVDisplay") private var forceDolbyVision = false
    #endif

    @AppStorage(SubtitleAppearanceKey.size) private var subtitleSize = SubtitleSize.normal
    @AppStorage(SubtitleAppearanceKey.font) private var subtitleFont = SubtitleFont.system
    @AppStorage(SubtitleAppearanceKey.weight) private var subtitleWeight = SubtitleWeight.regular
    @AppStorage(SubtitleAppearanceKey.color) private var subtitleColor = SubtitleTextColor.white
    @AppStorage(SubtitleAppearanceKey.background) private var subtitleBackground = SubtitleBackground.box
    @AppStorage(SubtitleAppearanceKey.position) private var subtitlePosition = SubtitlePosition.standard
    @AppStorage(SubtitleAppearanceKey.embeddedStyles) private var embeddedASSStyles = true

    @AppStorage(LanguageSetting.audioKey) private var audioLanguage = LanguageSetting.none
    @AppStorage(LanguageSetting.subtitleKey) private var subtitleLanguage = LanguageSetting.none
    @AppStorage(SubtitleFiles.showsAutomaticallyKey) private var showsSubtitleFiles = true

    @AppStorage(PlaybackHistory.enabledKey) private var historyEnabled = true
    @State private var confirmingClearHistory = false

    private var selectedMode: AudioBridgeMode { AudioBridgeSetting.resolve(stored: audioBridgeMode) }

    /// Off or a layout, written back as the switch plus the layout so turning heights off keeps it.
    private var heightChannels: Binding<String> {
        Binding(
            get: { TrueHDAtmosSetting.choice(enabled: trueHDAtmosHeights, layout: objectAudioLayout) },
            set: { choice in
                trueHDAtmosHeights = choice != TrueHDAtmosSetting.offChoice
                if trueHDAtmosHeights { objectAudioLayout = choice }
            })
    }

    private var upscaling: Binding<UpscalingSetting> {
        Binding(
            get: { UpscalingSetting(enabled: enhancedUpscaling, lineArt: lineArtUpscaling) },
            set: { choice in
                enhancedUpscaling = choice.upscales
                if choice.upscales { lineArtUpscaling = choice == .lineArt }
            })
    }

    var body: some View {
        #if os(macOS)
        ScrollView {
            // Fixes the Form's width; the ScrollView and the window take theirs from it.
            Form { sections }
                .frame(width: 420)
                .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        // As tall as the Form, up to what the screen has room for; scrolls past that. Read from
        // the key window's screen when the view renders, as the tracks popover does.
        .frame(maxHeight: settingsWindowMaxHeight(
            visibleHeight: NSScreen.main?.visibleFrame.height ?? 800))
        .fixedSize(horizontal: false, vertical: true)
        #else
        Form {
            sections
            footer
        }
        #endif
    }

    @ViewBuilder
    private var sections: some View {
        languageSection

        divider()

        Picker("Multichannel audio", selection: $audioBridgeMode) {
            ForEach(AudioBridgeMode.allCases, id: \.rawValue) { mode in
                Text(AudioBridgeSetting.label(mode)).tag(mode.rawValue)
            }
        }
        caption(
            AudioBridgeSetting.explanation(selectedMode) + " "
            + String(localized: "Applies to formats that have to be re-encoded, such as TrueHD and DTS, and to the next file you open.")
        )

        Picker("Height channels from TrueHD and DTS:X", selection: heightChannels) {
            Text("Off").tag(TrueHDAtmosSetting.offChoice)
            ForEach(SpatialSpeakerLayout.allCases, id: \.rawValue) { Text(verbatim: $0.rawValue).tag($0.rawValue) }
        }
        caption(String(localized: "Keeps the height channels of TrueHD and DTS:X tracks and plays them as spatial audio, and picks such a track in your language. Lossless, except over AirPlay. When off, they play through the setting above. Applies to the next file you open.")
                + " " + String(localized: "Pick the layout your receiver drives. 9.1.6 suits headphones, built-in speakers and AirPlay."))

        divider()

        Picker("Speakers", selection: $speakers) {
            ForEach(AudioShapingSetting.Speakers.allCases) { Text($0.label).tag($0) }
        }
        Picker("Dialogue boost", selection: $dialogueBoost) {
            ForEach(AudioShapingSetting.DialogueBoost.allCases) { Text($0.label).tag($0) }
        }
        if speakers == .headphones {
            caption(AudioShapingSetting.headphonesExplanation)
        }
        Toggle("Night mode", isOn: $nightMode)
        caption(AudioShapingSetting.explanation)
        Picker("Raise quiet sources", selection: $loudness) {
            ForEach(AudioShapingSetting.Loudness.allCases) { Text($0.label).tag($0) }
        }
        caption(AudioShapingSetting.loudnessExplanation)
        if speakers == .stereo {
            Toggle("LFE in stereo downmix", isOn: $lfeInStereo)
            caption(AudioShapingSetting.lfeExplanation)
        }

        divider()

        Picker("Forward buffer", selection: $forwardBufferSegments) {
            Text("Auto").tag(0)
            Text("Small (8 segments)").tag(8)
            Text("Default (30 segments)").tag(30)
            Text("Large (60 segments)").tag(60)
            Text("Maximum (120 segments)").tag(120)
        }
        caption(String(localized: "How far ahead to buffer. Higher values help slow or unstable sources at the cost of memory, and apply to the next file you open."))

        divider()

        Picker("Picture size", selection: $pictureSize) {
            ForEach(PictureSizeSetting.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        caption(String(localized: "Fill zooms until the picture covers the window, past black bars painted into the file, and keeps the full picture on films that switch to IMAX. The player's track menu can pick the ratio by hand. Applies to the next file you open."))

        divider()

        Picker("Enhanced upscaling", selection: upscaling) {
            ForEach(UpscalingSetting.allCases) { Text($0.label).tag($0) }
        }
        caption(String(localized: "Sharpens SD and 720p video with on-device machine learning before it reaches the screen. 1080p, HDR and Dolby Vision play as before. Requires macOS 26 or iOS 26. Applies to the next file you open.")
                + " " + String(localized: "Animation (line art) uses a network trained on drawn lines, for anime and cartoons up to 1080p. Live action looks painted with it, so switch back for films."))

        // macOS only, and not for tidiness: the switch exists because no Mac reports a Dolby Vision
        // display, so the engine serves a Profile 8.1 source as its HDR10 base layer and the RPU is
        // dropped. Every iPhone and iPad this app runs on does report one, so there is nothing for
        // the override to take over; offering it there would be a control that cannot do anything.
        #if os(macOS)
        divider()

        Toggle("Compose Dolby Vision on this display", isOn: $forceDolbyVision)
        caption(String(localized: "Experimental. No Mac reports a Dolby Vision display, so a Profile 8.1 source plays as its HDR10 base layer and the per-frame metadata is discarded. This hands the composition to AVPlayer instead. On a display without the headroom for it, expect a shifted or washed-out picture; turn it back off and reopen the file. Applies to the next file you open."))
        #endif

        #if os(macOS)
        divider()

        Toggle("Open player windows in full screen", isOn: $startsInFullScreen)
        #endif

        divider()

        subtitleSection

        divider()

        historySection
    }

    @ViewBuilder
    private var languageSection: some View {
        Section("Languages") {
            Picker("Preferred audio language", selection: $audioLanguage) {
                Text("File default").tag(LanguageSetting.none)
                languageChoices
            }
            Picker("Preferred subtitle language", selection: $subtitleLanguage) {
                Text("Off").tag(LanguageSetting.none)
                languageChoices
            }
            Toggle("Show a subtitle file next to the video", isOn: $showsSubtitleFiles)
            caption(String(localized: "Picks the matching track when a file opens. A file named like the video, such as Film.srt next to Film.mkv, is found by itself. Applies to the next file you open."))
        }
    }

    @ViewBuilder
    private var languageChoices: some View {
        Text("System language").tag(LanguageSetting.system)
        ForEach(LanguageSetting.sortedCodes(), id: \.self) { Text(verbatim: LanguageSetting.name($0)).tag($0) }
    }

    @ViewBuilder
    private var historySection: some View {
        Section("History") {
            Toggle("Remember played files", isOn: $historyEnabled)
            caption(String(localized: "Keeps the recent files with their resume points and the streams that turned out to be live. When off, nothing new is added; what is already there stays until you clear it."))

            Button("Clear History\u{2026}", role: .destructive) { confirmingClearHistory = true }
                .confirmationDialog("Clear the playback history?", isPresented: $confirmingClearHistory) {
                    Button("Clear History", role: .destructive) { PlaybackHistory.clear() }
                } message: {
                    Text("Removes the recent files, their resume points and thumbnails. The files themselves are not touched.")
                }
        }
    }

    @ViewBuilder
    private var subtitleSection: some View {
        Section("Subtitles") {
            Picker("Size", selection: $subtitleSize) {
                ForEach(SubtitleSize.allCases) { Text($0.label).tag($0) }
            }
            Picker("Font", selection: $subtitleFont) {
                ForEach(SubtitleFont.allCases) { Text($0.label).tag($0) }
            }
            Picker("Weight", selection: $subtitleWeight) {
                ForEach(SubtitleWeight.allCases) { Text($0.label).tag($0) }
            }
            Picker("Color", selection: $subtitleColor) {
                ForEach(SubtitleTextColor.allCases) { Text($0.label).tag($0) }
            }
            Picker("Background", selection: $subtitleBackground) {
                ForEach(SubtitleBackground.allCases) { Text($0.label).tag($0) }
            }
            Picker("Position", selection: $subtitlePosition) {
                ForEach(SubtitlePosition.allCases) { Text($0.label).tag($0) }
            }
            caption(String(localized: "Applies to text subtitles such as SRT right away. High Legibility uses the Atkinson Hyperlegible typeface. Position also moves bitmap subtitles (PGS, DVB)."))

            Toggle("Use styles embedded in ASS/SSA subtitles", isOn: $embeddedASSStyles)
            caption(String(localized: "Draws ASS/SSA tracks with the fonts, colors and placement they ship with. Turn it off to show them as plain text in the style above."))
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A rule between groups on macOS, where the Form is one flat column. iOS groups them itself.
    @ViewBuilder
    private func divider() -> some View {
        #if os(macOS)
        Divider()
        #endif
    }
}

extension PlaybackSettingsView where Footer == EmptyView {
    init() {
        self.init { EmptyView() }
    }
}
