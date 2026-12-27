import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum PlayerSheet: String, Identifiable {
    case url, shares, channels
    var id: String { rawValue }
}

/// A sheet with its own navigation, for browsing shares and channel lists.
struct BrowserSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            NavigationStack { content }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 580, height: 540)
    }
}

/// Asks where a recording goes. The sandbox lets the app write only where the user says so.
@MainActor
enum RecordingPanel {
    static func start(_ model: PlayerViewModel) {
        guard model.canRecord else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = model.suggestedRecordingName
        panel.allowedContentTypes = [UTType(filenameExtension: "ts") ?? .mpeg2TransportStream]
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.startRecording(to: url)
    }
}
