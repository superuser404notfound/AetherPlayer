import SwiftUI

/// Writes the frame on screen to a temporary file for the share sheet, which offers Photos, Files and the rest.
@MainActor
enum FrameShare {
    static func capture(_ model: PlayerViewModel) async -> DiagnosticsSnapshot? {
        let movieName = model.loadedURL?.lastPathComponent ?? ""
        guard let captured = await model.captureStill() else { return nil }
        let still = captured.still
        let format = still.formats[0]
        let name = snapshotFilename(movieName: movieName, at: captured.seconds, type: format.type)
        let url = await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let data = still.data(as: format) else { return nil }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Frames", isDirectory: true)
            // Only the frame being shared stays on disk.
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(name)
            return (try? data.write(to: url)) == nil ? nil : url
        }.value
        if url == nil { model.showNotice(.frameNotSaved) }
        return url.map(DiagnosticsSnapshot.init)
    }
}
