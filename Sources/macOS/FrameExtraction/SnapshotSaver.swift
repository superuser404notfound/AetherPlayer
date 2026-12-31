import AppKit

/// Captures the frame on screen and writes it where the save panel says. The panel grants write access,
/// so no read-write entitlement is needed.
@MainActor
enum SnapshotSaver {
    private static let hdrFormatKey = "frameCaptureHDRFormat"

    static func captureAndSave(model: PlayerViewModel) {
        let movieName = model.loadedURL?.lastPathComponent ?? ""
        Task {
            guard let captured = await model.captureStill() else { return }
            present(captured.still, movieName: movieName, seconds: captured.seconds, model: model)
        }
    }

    private static func present(_ still: FrameStill, movieName: String, seconds: Double, model: PlayerViewModel) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        let choice = FormatChoice(formats: still.formats, panel: panel,
                                  selected: UserDefaults.standard.string(forKey: hdrFormatKey))
        panel.nameFieldStringValue = snapshotFilename(movieName: movieName, at: seconds, type: choice.format.type)
        // begin(completionHandler:) rather than runModal(): we are inside a Task continuation here, and
        // begin() presents on the main run loop without spinning a nested modal loop.
        panel.begin { response in
            // Also keeps the menu's target alive while the panel is up.
            let format = choice.format
            guard response == .OK, let url = panel.url else { return }
            if still.formats.count > 1 { UserDefaults.standard.set(format.rawValue, forKey: hdrFormatKey) }
            Task {
                let saved = await Task.detached(priority: .userInitiated) {
                    guard let data = still.data(as: format) else { return false }
                    return (try? data.write(to: url, options: .atomic)) != nil
                }.value
                if !saved { model.showNotice(.frameNotSaved) }
            }
        }
    }

    /// The format menu under the panel, only for a frame that has more than one.
    @MainActor
    private final class FormatChoice: NSObject {
        private let formats: [FrameStill.Format]
        private weak var panel: NSSavePanel?
        private(set) var format: FrameStill.Format

        init(formats: [FrameStill.Format], panel: NSSavePanel, selected: String?) {
            self.formats = formats
            self.panel = panel
            format = formats.first { $0.rawValue == selected } ?? formats[0]
            super.init()
            panel.allowedContentTypes = [format.type]
            guard formats.count > 1 else { return }
            let menu = NSPopUpButton()
            menu.addItems(withTitles: formats.map(\.label))
            menu.selectItem(at: formats.firstIndex(of: format) ?? 0)
            menu.target = self
            menu.action = #selector(pick(_:))
            let label = NSTextField(labelWithString: String(localized: "Format:"))
            let row = NSStackView(views: [label, menu])
            row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
            panel.accessoryView = row
        }

        @objc private func pick(_ sender: NSPopUpButton) {
            guard formats.indices.contains(sender.indexOfSelectedItem) else { return }
            format = formats[sender.indexOfSelectedItem]
            // The panel swaps the file name's extension along with it.
            panel?.allowedContentTypes = [format.type]
        }
    }
}
