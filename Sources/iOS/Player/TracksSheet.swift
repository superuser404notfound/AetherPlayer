import SwiftUI
import UniformTypeIdentifiers

struct TracksSheet: View {
    let model: PlayerViewModel
    @Binding var showStats: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var showSRTImporter = false
    @AppStorage(SubtitleAppearanceKey.size) private var subtitleSize = SubtitleSize.normal
    @AppStorage(AudioShapingSetting.speakersKey) private var speakers = AudioShapingSetting.Speakers.auto
    @AppStorage(AudioShapingSetting.dialogueKey) private var dialogueBoost = AudioShapingSetting.DialogueBoost.off
    @AppStorage(AudioShapingSetting.nightModeKey) private var nightMode = false
    @AppStorage(AudioShapingSetting.loudnessKey) private var loudness = AudioShapingSetting.Loudness.off
    @AppStorage(AudioShapingSetting.lfeInStereoKey) private var lfeInStereo = false

    var body: some View {
        NavigationStack {
            List {
                let titles = titleMenuRows(model.discTitles, selectedID: model.selectedDiscTitleID)
                if !titles.isEmpty {
                    Section("Titles") {
                        ForEach(titles) { row in
                            Button { model.selectTitle(id: row.id) } label: {
                                trackRow(row.label, isSelected: row.isSelected)
                            }
                        }
                    }
                }
                if !model.chapters.isEmpty {
                    Section {
                        NavigationLink("Chapters") {
                            ChapterList(model: model) { dismiss() }
                        }
                    }
                }
                Section("Audio") {
                    ForEach(audioMenuRows(model.audioTracks, activeIndex: model.activeAudioTrackIndex)) { row in
                        Button {
                            model.selectAudio(engineIndex: row.engineIndex)
                        } label: {
                            trackRow(row.label, isSelected: row.isSelected)
                        }
                    }
                }
                Section("Subtitles") {
                    ForEach(subtitleMenuRows(model.subtitleTracks,
                                             selectedEngineIndex: model.selectedSubtitleIndex,
                                             isActive: model.isSubtitleActive)) { row in
                        Button {
                            switch row.kind {
                            case .off:
                                model.disableSubtitle()
                            case .track(let idx):
                                model.selectSubtitle(engineIndex: idx)
                            }
                        } label: {
                            trackRow(row.label, isSelected: row.isSelected)
                        }
                    }
                    Button("Load subtitle file...") {
                        showSRTImporter = true
                    }
                    let second = secondarySubtitleRows(model.subtitleTracks,
                                                       selectedEngineIndex: model.secondarySubtitleIndex,
                                                       isActive: model.isSecondarySubtitleActive)
                    if second.count > 1 {
                        Picker("Second Subtitle", selection: Binding(
                            get: { model.isSecondarySubtitleActive ? model.secondarySubtitleIndex ?? -1 : -1 },
                            set: { model.selectSecondarySubtitle(engineIndex: $0 == -1 ? nil : $0) }
                        )) {
                            ForEach(second) { Text($0.label).tag($0.id) }
                        }
                    }
                }
                if model.isSubtitleActive || model.isSecondarySubtitleActive {
                    Section {
                        SubtitleDelayRows(model: model)
                    } header: {
                        Text("Subtitle Delay")
                    } footer: {
                        Text("Moves the subtitles of this file. Plus shows them later.")
                    }
                }
                if model.canLoop {
                    Section("Repeat") {
                        Button(model.abLoop.actionTitle) { model.pressABLoop() }
                    }
                }
                if model.canStepFrames {
                    Section("Frame by Frame") {
                        HStack {
                            Button { model.stepFrame(forward: false) } label: {
                                Label("Previous Frame", systemImage: "backward.frame")
                            }
                            Spacer()
                            Button { model.stepFrame(forward: true) } label: {
                                Label("Next Frame", systemImage: "forward.frame")
                            }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                    }
                }
                if !model.isAudioOnly {
                    Section("Picture") {
                        ForEach(PictureChoice.all.filter { model.isPictureChoiceEnabled($0) || $0 == model.activePictureChoice },
                                id: \.self) { choice in
                            Button {
                                model.selectPictureChoice(choice)
                            } label: {
                                trackRow(model.pictureChoiceTitle(choice), isSelected: choice == model.activePictureChoice)
                            }
                        }
                    }
                }
                // Lip-sync correction belongs next to the audio track it corrects. It is a property of the
                // listener's chain (Bluetooth headphones add tens of milliseconds of audio latency on their
                // own), so the value is kept across sessions rather than reset per file.
                Section("Audio Delay") {
                    HStack {
                        Text(AudioDelay.label(model.audioDelaySeconds))
                            .font(.body.monospacedDigit())
                        Spacer()
                        Button {
                            model.adjustAudioDelay(by: -AudioDelay.step)
                        } label: {
                            Image(systemName: "minus")
                        }
                        .disabled(!model.canAdjustAudioDelay(by: -AudioDelay.step))
                        Button {
                            model.adjustAudioDelay(by: AudioDelay.step)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .disabled(!model.canAdjustAudioDelay(by: AudioDelay.step))
                    }
                    // A List row sends a tap to every button in it unless each one claims its own hit
                    // area, so without this either stepper fires whichever button SwiftUI picked.
                    .buttonStyle(.borderless)
                    Button("Reset") { model.resetAudioDelay() }
                        .disabled(model.audioDelaySeconds == 0)
                }
                // The same values as the settings sheet; the running session follows a change.
                Section {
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
                } header: {
                    Text("Sound")
                } footer: {
                    Text(AudioShapingSetting.explanation)
                }
                Section("Subtitle Size") {
                    Picker("Size", selection: $subtitleSize) {
                        ForEach(SubtitleSize.allCases) { size in
                            Text(size.label).tag(size)
                        }
                    }
                }
                Section {
                    Toggle("Stats for Nerds", isOn: $showStats)
                }
            }
            .navigationTitle("Tracks")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showSRTImporter,
                          allowedContentTypes: SubtitleFiles.contentTypes,
                          allowsMultipleSelection: false) { result in
                if case let .success(urls) = result, let url = urls.first {
                    model.loadSidecarSubtitle(url: url)
                }
            }
        }
    }

    @ViewBuilder
    private func trackRow(_ label: String, isSelected: Bool) -> some View {
        HStack {
            Text(label)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
            }
        }
    }
}
