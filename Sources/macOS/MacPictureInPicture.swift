import AetherEngine
import AppKit
import Combine

/// Picture in Picture for one player window, on the engine's PiP session. While the small window floats
/// the player window steps aside, and it comes back when the small one closes.
@MainActor
final class MacPictureInPicture {
    private var session: PictureInPictureSession?
    private var subscriptions = Set<AnyCancellable>()
    private weak var model: PlayerViewModel?
    private var window: () -> NSWindow? = { nil }

    func attach(to model: PlayerViewModel, window: @escaping () -> NSWindow?) {
        guard session == nil, PictureInPictureSession.isSupported else { return }
        self.model = model
        self.window = window
        let session = PictureInPictureSession(engine: model.engine)
        self.session = session
        model.togglePictureInPicture = { [weak session] in
            guard let session else { return }
            if session.isActive { session.stop() } else if session.isPossible { session.start() }
        }
        model.onPlaybackFinished = { [weak session] in
            if session?.isActive == true { session?.stop() }
        }
        session.onRestoreUserInterface = { [weak self] completion in
            self?.showWindow()
            completion(true)
        }
        session.$isPossible.sink { [weak model] in model?.isPictureInPicturePossible = $0 }.store(in: &subscriptions)
        session.$isActive.sink { [weak model] in model?.isPictureInPictureActive = $0 }.store(in: &subscriptions)
        session.events.sink { [weak self] in self?.handle($0) }.store(in: &subscriptions)
    }

    /// The window is closing for good, so nothing may bring it back.
    func detach() {
        subscriptions.removeAll()
        session?.onRestoreUserInterface = nil
        if session?.isActive == true { session?.stop() }
        session = nil
        model?.togglePictureInPicture = nil
        model?.onPlaybackFinished = nil
    }

    private func handle(_ event: PictureInPictureSession.Event) {
        switch event {
        case .willStart:
            // A full-screen window leaves an empty space behind when it is ordered out.
            if let window = window(), !window.styleMask.contains(.fullScreen) { window.orderOut(nil) }
        case .failedToStart, .didStop:
            showWindow()
        case .didStart, .willStop, .replacementStarted, .replaced, .replacementFailed:
            break
        }
    }

    private func showWindow() { window()?.makeKeyAndOrderFront(nil) }
}
