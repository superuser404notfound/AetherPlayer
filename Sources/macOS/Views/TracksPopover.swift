import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AetherEngine

struct TracksPopover: View {
    let model: PlayerViewModel

    private var audioRows: [AudioMenuRow] {
        audioMenuRows(model.audioTracks, activeIndex: model.activeAudioTrackIndex)
    }
    private var subtitleRows: [SubtitleMenuRow] {
        subtitleMenuRows(model.subtitleTracks,
                         selectedEngineIndex: model.selectedSubtitleIndex,
                         isActive: model.isSubtitleActive)
    }
    private var titleRows: [TitleMenuRow] {
        titleMenuRows(model.discTitles, selectedID: model.selectedDiscTitleID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !titleRows.isEmpty {
                    Text("Titles").font(.headline)
                    ForEach(titleRows) { row in
                        rowButton(row.label, selected: row.isSelected) {
                            model.selectTitle(id: row.id)
                        }
                    }
                    Divider()
                }
                if !model.chapters.isEmpty {
                    Text("Chapters").font(.headline)
                    ChapterRows(model: model)
                    Divider()
                }
                if !audioRows.isEmpty {
                    Text("Audio").font(.headline)
                    ForEach(audioRows) { row in
                        rowButton(row.label, selected: row.isSelected) {
                            model.selectAudio(engineIndex: row.engineIndex)
                        }
                    }
                    Divider()
                }
                Text("Subtitles").font(.headline)
                ForEach(subtitleRows) { row in
                    rowButton(row.label, selected: row.isSelected) {
                        switch row.kind {
                        case .off: model.disableSubtitle()
                        case .track(let idx): model.selectSubtitle(engineIndex: idx)
                        }
                    }
                }
                Button("Load Subtitle File\u{2026}", action: loadSidecar)
                    .padding(.top, 4)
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
                if model.isSubtitleActive || model.isSecondarySubtitleActive {
                    Text("Subtitle Delay").font(.subheadline)
                    SubtitleDelayRows(model: model)
                }
                if !model.isAudioOnly {
                    Divider()
                    Text("Picture").font(.headline)
                    ForEach(PictureChoice.all, id: \.self) { choice in
                        rowButton(model.pictureChoiceTitle(choice), selected: choice == model.activePictureChoice) {
                            model.selectPictureChoice(choice)
                        }
                        .disabled(!model.isPictureChoiceEnabled(choice))
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 280)
        .frame(maxHeight: tracksPopoverMaxHeight(
            screenHeight: NSScreen.main?.visibleFrame.height ?? 800))
    }

    @ViewBuilder
    private func rowButton(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? AnyShapeStyle(Color.aetherPurple) : AnyShapeStyle(.secondary))
                Text(label)
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    private func loadSidecar() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = SubtitleFiles.contentTypes
        if panel.runModal() == .OK, let url = panel.url {
            model.loadSidecarSubtitle(url: url)
        }
    }
}
