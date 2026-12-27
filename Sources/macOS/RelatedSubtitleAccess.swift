import AetherEngine
import Foundation

/// Reads `Film.srt` next to a `Film.mkv` the user opened on its own.
///
/// The sandbox opens that one file and not its folder. A "related item" (same name, other extension,
/// declared with NSIsRelatedItemType in the Info.plist) may be read through a file presenter that names
/// the video as its primary item. Access lasts as long as the presenter is registered, so this object
/// lives with the session. Files with a language in the name (`Film.de.srt`) are not related items to
/// macOS and need the folder to be opened.
final class RelatedSubtitleAccess {
    let tracks: [ExternalSubtitleTrack]
    private let presenters: [Presenter]

    init(media: URL) {
        let base = media.deletingPathExtension()
        var tracks: [ExternalSubtitleTrack] = []
        var presenters: [Presenter] = []
        for ext in ["srt", "ass", "ssa", "vtt"] {
            let url = base.appendingPathExtension(ext)
            let presenter = Presenter(primary: media, related: url)
            NSFileCoordinator.addFilePresenter(presenter)
            var readable = false
            var failure: NSError?
            NSFileCoordinator(filePresenter: presenter)
                .coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) {
                    readable = FileManager.default.isReadableFile(atPath: $0.path)
                }
            if readable {
                presenters.append(presenter)
                tracks.append(SubtitleFiles.track(url: url, name: url.lastPathComponent, mediaName: media.lastPathComponent))
            } else {
                NSFileCoordinator.removeFilePresenter(presenter)
            }
        }
        self.tracks = tracks
        self.presenters = presenters
    }

    deinit { presenters.forEach(NSFileCoordinator.removeFilePresenter) }

    private final class Presenter: NSObject, NSFilePresenter {
        let primaryPresentedItemURL: URL?
        let presentedItemURL: URL?
        let presentedItemOperationQueue = OperationQueue()

        init(primary: URL, related: URL) {
            primaryPresentedItemURL = primary
            presentedItemURL = related
        }
    }
}
