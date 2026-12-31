import Foundation
import Combine
import SwiftAssRenderer
#if os(macOS)
import AppKit
#else
import UIKit
import AVFoundation
#endif
import CoreGraphics
import AetherEngine

@Observable
@MainActor
final class PlayerViewModel {
    let engine: AetherEngine

    // Mirrored engine state (kept in sync via Combine).
    private(set) var state: PlaybackState = .idle
    /// Mirrors `engine.isLive`; drives the live transport bar (LIVE badge, DVR scrubbing).
    private(set) var isLive: Bool = false
    private(set) var currentTime: Double = 0
    /// Source-PTS clock for subtitle cue visibility. Differs from currentTime on disc titles,
    /// where currentTime is shifted by the clip-0 STC origin (sourcePresentationOrigin). (#112)
    private(set) var subtitleTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var audioTracks: [TrackInfo] = []
    private(set) var subtitleTracks: [TrackInfo] = []
    private(set) var activeAudioTrackIndex: Int?
    private(set) var backend: PlaybackBackend = .none
    private(set) var subtitleCues: [SubtitleCue] = []
    private(set) var isSubtitleActive: Bool = false
    /// The picture's presented shape (.zero before load): the coded size with the source's pixel
    /// aspect applied, so an anamorphic title (720x576 at 16:9) lays subtitles out at 1024x576
    /// instead of the 5:4 coded grid.
    var videoSize: CGSize {
        CGSize(width: CGFloat(engine.sourceVideoWidth) * videoPixelAspect,
               height: CGFloat(engine.sourceVideoHeight))
    }
    /// Display-width multiplier of the source's pixels (1 on square pixels and before load).
    var videoPixelAspect: CGFloat {
        let ratio = engine.sourceVideoPixelAspectRatio
        return ratio.isFinite && ratio > 0 ? CGFloat(ratio) : 1
    }
    private(set) var metadata: MediaMetadata?
    /// How this session's audio reaches the renderer (AetherEngine AE#462). Read for the Stats row and
    /// for the one value that is a problem rather than a description, `.droppedNoPipeline`: the source
    /// has audio, none of it could be delivered, and before this published fact existed the session
    /// simply played silently with the reason only in the log.
    private(set) var audioDelivery: AudioDelivery = .none
    // Disc titles + chapters (#67); empty for non-disc sources.
    private(set) var discTitles: [TitleInfo] = []
    private(set) var selectedDiscTitleID: Int?
    private(set) var discChapters: [ChapterInfo] = []
    /// Chapters a MKV or MP4 carries itself.
    private(set) var mediaChapters: [ChapterInfo] = []
    /// What the pickers and the timeline show, whichever kind the source has.
    var chapters: [ChapterInfo] { discChapters.isEmpty ? mediaChapters : discChapters }

    // Host-only state.
    private(set) var loadedURL: URL?
    private(set) var loadError: String?
    /// Engine index of the subtitle track the user picked (no published
    /// active-subtitle index exists, so we track it here).
    private(set) var selectedSubtitleIndex: Int?
    private(set) var activeSubtitleCodec: String?
    @ObservationIgnored private lazy var assCoordinator = ASSRenderCoordinator(player: engine)
    private(set) var assRenderer: AssSubtitlesRenderer?
    @ObservationIgnored private var sidecarASSHeaderCancellable: AnyCancellable?
    var assReloadSignal: PassthroughSubject<Void, Never> { assCoordinator.reloadSignal }
    private var assItemID: String { loadedURL?.lastPathComponent ?? "item" }

    private(set) var playlist: Playlist?
    /// Name, headers and kind of the playlist items that are more than a file: channels of a list.
    @ObservationIgnored private var channels: [URL: Channel] = [:]
    var playsChannelList: Bool { !channels.isEmpty }
    private var folderScoped: ScopedResource?
    var hasNext: Bool { playlist?.hasNext ?? false }
    var hasPrevious: Bool { playlist?.hasPrevious ?? false }

    /// Repeat behavior for audio playback (off / repeat-all / repeat-one),
    /// cycled from the transport bar. Persisted across launches.
    private(set) var repeatMode: RepeatMode = .off

    /// Advance the repeat mode through its off -> all -> one -> off cycle.
    func cycleRepeatMode() {
        repeatMode = repeatMode.cycled
        UserDefaults.standard.set(repeatMode.rawValue, forKey: "player.repeatMode")
        stageNextTrack()
    }

    /// Whether folder playback is shuffled. Persisted across launches and
    /// applied to the active folder playlist immediately when toggled.
    private(set) var shuffleEnabled: Bool = false

    func toggleShuffle() {
        shuffleEnabled.toggle()
        UserDefaults.standard.set(shuffleEnabled, forKey: "player.shuffle")
        playlist?.setShuffled(shuffleEnabled)
        stageNextTrack()
    }

    /// Lip-sync offset in seconds, positive presenting audio later than video. Persisted across
    /// launches and applied to every session, because the error it corrects belongs to the viewer's
    /// audio chain rather than to the file (see `AudioDelay`).
    private(set) var audioDelaySeconds: Double = 0

    /// Move the offset by one step and bring it to the running session.
    func adjustAudioDelay(by delta: Double) {
        setAudioDelay(AudioDelay.adjusted(audioDelaySeconds, by: delta))
    }

    func resetAudioDelay() { setAudioDelay(0) }

    /// True while a step in this direction would still change the value, so a control can go dead at
    /// the ceiling rather than accepting presses that do nothing.
    func canAdjustAudioDelay(by delta: Double) -> Bool {
        AudioDelay.adjusted(audioDelaySeconds, by: delta) != audioDelaySeconds
    }

    private func setAudioDelay(_ seconds: Double) {
        let value = AudioDelay.clamp(seconds)
        guard value != audioDelaySeconds else { return }
        audioDelaySeconds = value
        UserDefaults.standard.set(value, forKey: "playback.audioDelaySeconds")
        // The engine keeps the value for the next load even on the routes it cannot move timestamps on
        // (the remote-HLS bypass, an audio-only session), so this is called unconditionally and the
        // notice states what was set rather than what the route did with it.
        engine.setAudioDelay(value)
        showNotice(PlayerNotice(AudioDelay.noticeText(value)))
    }

    /// Subtitle offset of this file, see `SubtitleDelay`.
    var subtitleDelaySeconds: Double = 0
    /// The clock both subtitle overlays draw against.
    var subtitleOverlayTime: Double { subtitleTime - subtitleDelaySeconds }

    // Second subtitle track, drawn at the top of the picture.
    private(set) var secondarySubtitleCues: [SubtitleCue] = []
    private(set) var isSecondarySubtitleActive = false
    private(set) var secondarySubtitleIndex: Int?

    private(set) var recordingState: RecordingState = .idle
    private(set) var videoRoute: VideoRoute = .none

    /// The stretch being repeated (A-B repeat).
    var abLoop = ABLoop()
    @ObservationIgnored var loopSeekInFlight = false
    @ObservationIgnored var frameStepTarget: Double?
    @ObservationIgnored var frameStepTask: Task<Void, Never>?

    /// The next track of an audio playlist, already with the engine so the join has no gap.
    @ObservationIgnored private var stagedNext: (token: String, url: URL)?

    /// A share is being reached. The engine reports `.loading` only once it has the file.
    private(set) var isConnecting = false
    /// A load is under way and nothing plays yet.
    var isOpening: Bool { isConnecting || (!hasMedia && state == .loading) }
    /// Moves with every open, stop and cancel, so an open that waited on a share can tell it is stale.
    @ObservationIgnored private var openGeneration = 0
    /// Playback stands still for a frame capture and goes on by itself. A press on play/pause in that moment
    /// means "pause", so it only clears this.
    @ObservationIgnored private(set) var holdsForCapture = false
    /// Subtitle files copied off a share for this session.
    @ObservationIgnored private var subtitleCopies: URL?
    /// Security scope of subtitle files the user picked by hand, held while the session may read them.
    @ObservationIgnored private var subtitleScopes: [URL] = []
    #if os(macOS)
    @ObservationIgnored private var relatedSubtitles: RelatedSubtitleAccess?
    /// Set by the window's PiP controller, see `MacPictureInPicture`.
    var isPictureInPicturePossible = false
    var isPictureInPictureActive = false
    @ObservationIgnored var togglePictureInPicture: (() -> Void)?
    @ObservationIgnored var onPlaybackFinished: (() -> Void)?
    #endif

    /// A short line shown over the picture and withdrawn again by whoever renders it.
    private(set) var notice: PlayerNotice?

    func showNotice(_ notice: PlayerNotice) { self.notice = notice }

    /// Withdraws the notice, unless a newer one replaced it while the timer ran.
    func dismissNotice(id: UUID) {
        if notice?.id == id { notice = nil }
    }

    /// Whether an ASS/SSA track draws with its own styles (libass) or as plain text in the user's
    /// subtitle appearance. Mirrors `SubtitleAppearanceKey.embeddedStyles`, which the settings
    /// screen writes; a change re-routes the track that is already showing.
    private var usesEmbeddedASSStyles: Bool {
        UserDefaults.standard.object(forKey: SubtitleAppearanceKey.embeddedStyles) as? Bool ?? true
    }
    @ObservationIgnored private var appliedEmbeddedASSStyles: Bool?
    /// The sidecar file showing, if any, so the embedded-styles switch can re-route it.
    @ObservationIgnored private var activeSidecarURL: URL?

    #if os(iOS)
    /// AirPlay is carrying the sound but the picture stays on this device, because the title plays on
    /// the engine's software path (AetherEngine#1070). The chrome tells the viewer so.
    private(set) var airPlayPictureStaysLocal = false
    /// The engine can move the picture to the receiver if the viewer says it is a TV.
    private(set) var airPlayPictureCanMoveToReceiver = false

    /// The viewer says the AirPlay device shows video. The engine reloads onto the native route at the
    /// playhead and the receiver gets the picture.
    func showPictureOnAirPlayReceiver() {
        engine.setAirPlayReceiverShowsVideo(true)
    }

    /// The viewer's word holds for this AirPlay device only. Once the route has no AirPlay output left,
    /// the next one (maybe a HomePod) starts as unknown again.
    private func bindAirPlayRoute() {
        engine.$airPlayPictureStaysLocal.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.airPlayPictureStaysLocal = $0
        }.store(in: &cancellables)
        engine.$airPlayPictureCanMoveToReceiver.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.airPlayPictureCanMoveToReceiver = $0
        }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
                if !outputs.contains(where: { $0.portType == .airPlay }) {
                    self?.engine.setAirPlayReceiverShowsVideo(false)
                }
            }.store(in: &cancellables)
    }

    /// Player rotation lock (lock-to-current). Persisted; default off (free rotation).
    private(set) var playerRotationLocked: Bool = UserDefaults.standard.bool(forKey: "player.rotationLocked")

    func setPlayerRotationLocked(_ locked: Bool) {
        playerRotationLocked = locked
        UserDefaults.standard.set(locked, forKey: "player.rotationLocked")
    }
    #endif

    let recents = RecentsStore.shared
    private let nowPlaying = NowPlayingController()
    /// One frame extractor per playback session, built from the playing file
    /// and shared by scrub preview and snapshot. Released (and shut down) on
    /// the next load and on stop().
    @ObservationIgnored private var frameExtractor: FrameExtractor?
    /// The disc title the current `frameExtractor` was built for. A disc still is pinned to the title
    /// its extractor opened, so switching titles must rebuild the extractor or snapshots keep showing
    /// the previous title (AetherEngine #105). nil for non-disc sources.
    @ObservationIgnored private var frameExtractorTitleID: Int?

    // MARK: Picture (Sodalite#118)
    /// Fill on or off for this file, seeded from Playback settings at every open.
    var pictureIsFill = PictureSizeSetting.stored == .fill
    /// The ratio Fill zooms to; `auto` follows `detectedPictureArea`.
    var fillRatio: FillRatio = .auto
    /// Where the picture sits inside the frame, once a scan or the cache said so.
    var detectedPictureArea: PictureArea?
    /// Opens still loading. A disc title the new file publishes meanwhile is not a switch. A count,
    /// because an open superseded by another unwinds while the newer one still loads.
    @ObservationIgnored var pictureOpensInFlight = 0
    var pictureOpenInFlight: Bool { pictureOpensInFlight > 0 }
    var pictureAreaScanState: PictureAreaScanState = .idle
    /// The size the picture is shown in, set by the view on layout; `.zero` until then.
    var pictureSurfaceSize: CGSize = .zero
    /// Set by the host while the picture is shown somewhere this window's zoom does not belong.
    var pictureZoomSuppressed = false {
        didSet { if oldValue != pictureZoomSuppressed { applyPicture() } }
    }
    @ObservationIgnored var pictureAreaCache: PictureAreaCache = .shared
    @ObservationIgnored var pictureAreaTask: Task<Void, Never>?
    @ObservationIgnored var pictureAreaExtractor: FrameExtractor?
    /// Moves at every open, title switch and stop, so a late scan result drops itself.
    @ObservationIgnored var pictureGeneration = 0
    /// Lets the iOS host zoom AVKit's own layer, which the engine never reaches.
    @ObservationIgnored var onPictureGeometryChanged: ((CGRect?, Bool) -> Void)?
    /// Scrub-preview source, reconfigured on each load.
    let scrubPreview = ScrubPreviewProvider()
    /// Decode + disk-cached thumbnails for the recents list, shared by every window.
    var recentsThumbnails: RecentsThumbnailProvider { .shared }
    private var scoped: ScopedResource?
    /// Set briefly after a resume so the UI can offer "Start over".
    private(set) var resumeMessage: String?
    private var lastPersist: Date = .distantPast

    var volume: Float {
        get { engine.volume }
        set {
            let clamped = max(0, min(1, newValue))
            engine.volume = clamped
            UserDefaults.standard.set(clamped, forKey: "player.volume")
        }
    }

    /// Playback speed. The engine has no published rate, so we mirror it
    /// locally; reset to 1x on each new load.
    private(set) var rate: Float = 1.0

    /// Volume captured before muting, so unmute restores it.
    private var preMuteVolume: Float?
    var isMuted: Bool { volume == 0 }

    /// Held while playing to keep the display and system awake during
    /// playback; released as soon as playback is not active. macOS only;
    /// iOS uses UIApplication.shared.isIdleTimerDisabled instead.
    #if os(macOS)
    private var sleepAssertion: NSObjectProtocol?
    #endif

    var isPlaying: Bool { state == .playing }
    var hasMedia: Bool { loadedURL != nil }
    /// A loaded file that has played to its natural end. The engine parks at
    /// `.ended` on end-of-stream (both backends); `.idle` is reserved for
    /// `stop()`/teardown but is included too since `loadedURL` only clears on
    /// `stop()`, so "loaded but idle" also reads as ended.
    var isEnded: Bool { Self.isEndedPlayback(state: state, hasMedia: hasMedia) }
    /// Natural end-of-playback: the engine parks at `.ended` on end-of-stream (and `.idle` is
    /// reserved for stop()/teardown). Kept as a static pure function so it is unit-testable.
    /// `nonisolated`: it touches no actor state, and the class's `@MainActor` default would
    /// otherwise force every call site (including plain synchronous unit tests) through await.
    nonisolated static func isEndedPlayback(state: PlaybackState, hasMedia: Bool) -> Bool {
        hasMedia && (state == .ended || state == .idle)
    }
    /// True when the session is presenting as audio-only (see isAudioPlayback).
    var isAudioOnly: Bool { isAudioPlayback(backend: backend, url: loadedURL) }

    private var cancellables = Set<AnyCancellable>()

    /// The x-callback-url session in flight. `armed` turns true once its media is playing, so only that
    /// session's end reaches x-success, never a state change left over from the one it replaced.
    private struct XCallbackSession {
        let id = UUID()
        let targets: XCallbackTargets
        var armed = false
    }
    private var xCallback: XCallbackSession?

    init() {
        self.engine = AetherEngine()
        // AE#929: without an offset the engine keeps only the minimum of decoded bitmap history around
        // the playhead instead of 60 s. `setSubtitleDelay` raises it for an earlier offset.
        engine.maximumSubtitleOffsetSeconds = 0
        // System Now Playing is the engine's on every route nothing else publishes for (AetherEngine#1041):
        // the software host and both audio hosts everywhere, and native video on macOS, where there is no
        // AVKit. Native video on iOS plays in an AVPlayerViewController, and AVKit owns its card.
        engine.ownsSoftwareNowPlaying = true
        engine.ownsAudioNowPlaying = true
        #if os(macOS)
        engine.ownsVideoNowPlayingSession = true
        engine.ownsVideoNowPlayingCommands = true
        #endif
        // Installs the engine's diagnostic sink for every configuration, not just DEBUG, and mirrors
        // it to a file the user can hand over. Shipped builds used to produce no diagnostics at all,
        // which is why playback reports could never be answered from a log (AetherPlayer#2).
        // stdout is kept in DEBUG so `devicectl process launch --console` still captures on device.
        DiagnosticsLog.shared.start()
        bind()
        if UserDefaults.standard.object(forKey: "player.volume") != nil {
            engine.volume = UserDefaults.standard.float(forKey: "player.volume")
        }
        if let raw = UserDefaults.standard.string(forKey: "player.repeatMode"),
           let mode = RepeatMode(rawValue: raw) {
            repeatMode = mode
        }
        shuffleEnabled = UserDefaults.standard.bool(forKey: "player.shuffle")
        appliedEmbeddedASSStyles = usesEmbeddedASSStyles
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.embeddedASSStylesSettingMayHaveChanged()
                self?.audioShapingSettingMayHaveChanged()
            }
            .store(in: &cancellables)
        // Read through the clamp rather than trusted: this is a plain Double in the defaults, which a
        // downgrade or a hand-edited plist can leave out of range.
        audioDelaySeconds = AudioDelay.clamp(UserDefaults.standard.double(forKey: "playback.audioDelaySeconds"))
        nowPlaying.configure(engine: engine, actions: .init(
            next: { [weak self] in Task { await self?.playNext() } },
            previous: { [weak self] in Task { await self?.playPrevious() } }
        ))
        // After the end the engine's session is over, but the player's own buttons start it over or
        // reopen it at the scrubbed position; the remote does the same.
        engine.nowPlayingCommandInterceptor = { [weak self] command in
            guard let self, self.isEnded else { return false }
            switch command {
            case .play, .togglePlayPause:
                self.restart()
            case .changePosition(let seconds):
                self.seek(to: seconds)
            case .skip(let seconds):
                self.seek(by: seconds)
            default:
                return false
            }
            return true
        }
    }

    private func bind() {
        engine.$mediaChapters.receive(on: DispatchQueue.main).sink { [weak self] in self?.mediaChapters = $0 }.store(in: &cancellables)
        engine.$secondarySubtitleCues.receive(on: DispatchQueue.main).sink { [weak self] in self?.secondarySubtitleCues = $0 }.store(in: &cancellables)
        engine.$isSecondarySubtitleActive.receive(on: DispatchQueue.main).sink { [weak self] in self?.isSecondarySubtitleActive = $0 }.store(in: &cancellables)
        engine.$activeSecondarySubtitleTrackIndex.receive(on: DispatchQueue.main).sink { [weak self] in self?.secondarySubtitleIndex = $0 }.store(in: &cancellables)
        engine.$videoRoute.receive(on: DispatchQueue.main).sink { [weak self] in self?.videoRoute = $0 }.store(in: &cancellables)
        engine.$recordingState.receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self else { return }
            let previous = self.recordingState
            self.recordingState = state
            if let notice = RecordingText.notice(from: previous, to: state) { self.showNotice(notice) }
        }.store(in: &cancellables)
        // A track the engine turned on by itself, for the preferred language.
        engine.$activeSubtitleTrackIndex.receive(on: DispatchQueue.main).sink { [weak self] index in
            if index != nil { self?.adoptEngineSubtitle() }
        }.store(in: &cancellables)
        engine.didAdvanceToPreloaded.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.didAdvance(token: $0)
        }.store(in: &cancellables)
        engine.didFailAdvanceToPreloaded.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.didFailAdvance(token: $0)
        }.store(in: &cancellables)
        engine.$isLive.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.isLive = $0
        }.store(in: &cancellables)
        engine.$state.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.state = $0
            self?.updateSleepAssertion()
            if $0 == .playing { self?.nowPlaying.claim() }
            if $0 == .playing { self?.startPictureAreaScanIfNeeded() }
            if $0 == .ended { self?.finishXCallback() }
            // Delivered a run loop turn late, so an idle from before a fast load can arrive once the new
            // file already plays. Taken for its end, it skipped to the next one.
            if ($0 == .idle || $0 == .ended), self?.hasMedia == true, self?.engine.state == $0 {
                self?.handleTrackEnded()
            }
            self?.pushNowPlaying()
            #if os(iOS)
            // Take over the native volume overlay once playback is up so hardware volume presses show
            // our HUD. activate() is idempotent. During load the host is not parked (see startVolumeObservation).
            if $0 == .playing { PlayerSystemVolume.activate() }
            #endif
        }.store(in: &cancellables)
        // The playback clock lives on engine.clock (a separate
        // ObservableObject since AetherEngine#29) so its ~10 Hz ticks
        // only reach views that explicitly observe the clock.
        engine.clock.$currentTime.receive(on: DispatchQueue.main).sink { [weak self] in
            guard let self else { return }
            let previous = self.currentTime
            self.currentTime = $0
            self.persistPositionThrottled()
            self.repeatLoopIfDue(from: previous, to: $0)
        }.store(in: &cancellables)
        // Subtitle cue startTime/endTime are absolute source PTS (engine.sourceTime axis). On a
        // Blu-ray/disc title currentTime is source PTS minus the clip-0 STC origin, so comparing cues
        // against currentTime offsets them by that origin (11.6s / ~600s observed on #112 discs).
        // Drive the overlay off sourceTime so cues line up on discs and normal files alike.
        engine.clock.$sourceTime.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.subtitleTime = $0
        }.store(in: &cancellables)
        engine.$duration.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.duration = $0
            self?.pushNowPlaying()
            // The engine can publish its duration after the first `.playing`.
            if $0 > 0 { self?.startPictureAreaScanIfNeeded() }
        }.store(in: &cancellables)
        engine.$audioTracks.receive(on: DispatchQueue.main).sink { [weak self] in self?.audioTracks = $0 }.store(in: &cancellables)
        engine.$subtitleTracks.receive(on: DispatchQueue.main).sink { [weak self] in self?.subtitleTracks = $0 }.store(in: &cancellables)
        engine.$activeAudioTrackIndex.receive(on: DispatchQueue.main).sink { [weak self] in self?.activeAudioTrackIndex = $0 }.store(in: &cancellables)
        engine.$discTitles.receive(on: DispatchQueue.main).sink { [weak self] in self?.discTitles = $0 }.store(in: &cancellables)
        engine.$selectedDiscTitle.receive(on: DispatchQueue.main).sink { [weak self] title in
            guard let self else { return }
            let switched = Self.discTitleChangeResetsPicture(previousID: self.selectedDiscTitleID, newID: title?.id,
                                                             hasMedia: self.hasMedia,
                                                             openInFlight: self.pictureOpenInFlight)
            self.selectedDiscTitleID = title?.id
            if switched { self.discTitleDidChange() }
        }.store(in: &cancellables)
        engine.$discChapters.receive(on: DispatchQueue.main).sink { [weak self] in self?.discChapters = $0 }.store(in: &cancellables)
        engine.$playbackBackend.receive(on: DispatchQueue.main).sink { [weak self] backend in
            guard let self else { return }
            self.backend = backend
            // A session that moved onto AVPlayer cannot keep 2.5x or 3x.
            if backend == .native, self.rate > self.engine.maxSupportedRate { self.setRate(self.engine.maxSupportedRate) }
        }.store(in: &cancellables)
        engine.$subtitleCues.receive(on: DispatchQueue.main).sink { [weak self] in self?.subtitleCues = $0 }.store(in: &cancellables)
        engine.$isSubtitleActive.receive(on: DispatchQueue.main).sink { [weak self] in self?.isSubtitleActive = $0 }.store(in: &cancellables)
        engine.$metadata.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.metadata = $0
            self?.pushNowPlaying()
        }.store(in: &cancellables)
        engine.$audioDelivery.receive(on: DispatchQueue.main).sink { [weak self] delivery in
            self?.audioDelivery = delivery
            // A drop is announced once, when the session lands on it. The Stats row carries it for the
            // rest of the session, so a viewer who looked away is not left without an explanation.
            if let notice = PlayerNotice.forAudioDelivery(delivery) { self?.showNotice(notice) }
        }.store(in: &cancellables)
        #if os(iOS)
        bindAirPlayRoute()
        #endif
    }

    func open(url: URL, forceLive: Bool = false) async {
        leavePlaylist()
        await openInternal(url: url, recordPlaylistRelative: true, forceLive: forceLive)
    }

    /// Opened by another app through `aetherplayer://x-callback-url/play`. The caller hears back at most
    /// once: x-success at the natural end, x-cancel (or x-success) when the player closes first, x-error
    /// when the media does not load. Opening something else in the same player drops the callback
    /// silently, since sending it would pull the user out of the app they just chose to stay in.
    func open(xCallback request: XCallbackRequest) async {
        leavePlaylist()
        await openInternal(url: request.mediaURL, recordPlaylistRelative: true,
                           forceLive: request.live, xCallbackTargets: request.targets)
    }

    /// A file opened on its own has nothing queued behind it.
    private func leavePlaylist() {
        channels = [:]
        playlist = nil
        folderScoped?.stop()
        folderScoped = nil
    }

    private func finishXCallback() {
        guard let session = xCallback, session.armed else { return }
        xCallback = nil
        XCallbackURL.send(session.targets.success)
    }

    private func cancelXCallback() {
        guard let session = xCallback else { return }
        xCallback = nil
        XCallbackURL.send(session.targets.cancelURL)
    }

    /// DVR rewind window for live sessions (seconds).
    static let liveDVRWindowSeconds: Double = 1800

    /// Shared open path. Fresh opens make a new bookmark; reopening from a recent
    /// resolves a ScopedResource first (see openRecent). `startOverride` forces the
    /// start position (used by `restart()` to reload-to-replay at end-of-stream)
    /// instead of resolving a recents resume point. `forceLive` (Open URL toggle)
    /// loads straight on the engine's live path, skipping the VOD probe pass.
    private func openInternal(url: URL, recordPlaylistRelative: Bool, startOverride: Double? = nil, forceLive: Bool = false,
                              carriesPicture: Bool = false,
                              xCallbackTargets: XCallbackTargets? = nil) async {
        loadError = nil
        // Any other open replaces the caller's media; its callback is dropped, not sent (see open(xCallback:)).
        xCallback = xCallbackTargets.map { XCallbackSession(targets: $0) }
        let xCallbackID = xCallback?.id
        // A notice describes the session that is going away, above all an audio drop, so it does not
        // survive into the next one.
        notice = nil
        // Name the source in the log without publishing it: a file contributes its name and not the
        // library layout around it, a remote source its scheme, host and name and not the query
        // string, which is where a session token would sit.
        DiagnosticsLog.shared.note(
            "open \(DiagnosticsLog.describe(url)) forceLive=\(forceLive)")
        openGeneration += 1
        holdsForCapture = false
        isConnecting = false
        let generation = openGeneration
        let previousURL = loadedURL
        let channel = channels[url]
        // A replay keeps the subtitles the viewer had, switched off included.
        let replays = url == previousURL
        let replayedSubtitle = replays ? selectedSubtitleIndex : nil
        releaseSubtitleFiles()
        stagedNext = nil
        frameStepTarget = nil
        if url != previousURL {
            abLoop = ABLoop()
            setSubtitleDelay(0, announce: false)
        }
        // Known-live sources (user toggle or a previous session that resolved live) load
        // directly on the live path: one tune-in, and the reader skips its size-probe
        // ladder entirely. Everything else keeps the probe-then-reload fallback below.
        let openAsLive = forceLive || channel?.isLive == true || (!url.isFileURL && LiveStreamMemory.isKnownLive(url))
        let resume = openAsLive ? nil
            : startOverride ?? recents.position(for: url).flatMap { resumeTarget(lastPosition: $0.position, duration: $0.duration) }
        // Tear down the previous session's extractor up front so a failed
        // re-open does not strand it (it would otherwise linger until the
        // engine's 10 s idle-close).
        let previousExtractor = frameExtractor
        frameExtractor = nil
        scrubPreview.reset()
        if let previousExtractor { Task { await previousExtractor.shutdown() } }
        // An open the user starts takes the Picture size setting; a replay or a playlist step keeps the
        // pick made in the player, the way Sodalite keeps it across the episodes of one session.
        // A replay or a seek from the end reopens the same file. With History off nothing is cached,
        // so its area is kept or the bars came back until a new scan. Not on a disc, where the reopen
        // can land on another title.
        let reopensSameFile = carriesPicture && url == loadedURL && discTitles.isEmpty
        resetPicture(seedFromSettings: !carriesPicture, keepsArea: reopensSameFile)
        pictureOpensInFlight += 1
        defer { pictureOpensInFlight -= 1 }
        do {
            var options = LoadOptions(audioOnly: isAudioExtension(url))
            let bufferSegments = UserDefaults.standard.integer(forKey: "playback.forwardBufferSegments")
            if bufferSegments > 0 { options.forwardBufferSegments = bufferSegments }
            options.preserveASSMarkup = true
            // No container reliably declares E-AC-3 JOC, so the Stats inspector's channel row and the
            // track menu's Atmos label only mean anything if the session confirms it by decoding.
            options.confirmAtmos = true
            // The lip-sync offset is a property of the viewer's audio chain, so every session starts
            // with the one in force rather than at zero (AE#464).
            options.audioDelaySeconds = audioDelaySeconds
            // AE#455, off by default. The engine reports `supportsDolbyVision: false` for every Mac, so
            // a Profile 8.1 source is served here as its HDR10 base layer and the per-frame RPU never
            // reaches the panel. This is the switch that hands the composition to AVPlayer instead;
            // experimental, hence opt-in and read fresh on each open.
            options.forceDolbyVisionOnNonDVDisplay =
                UserDefaults.standard.bool(forKey: "playback.forceDolbyVisionOnNonDVDisplay")
            // AE#846, off by default: SD and 720p SDR video through the ML upscaler on the software
            // path. The engine keeps the usual route where the OS, the GPU or the source rules it out.
            // AE#1039: the line-art scaler only when the viewer asked for it, see UpscalingSetting.
            let upscaling = UpscalingSetting.current()
            options.upscalesLowResolutionVideo = upscaling.upscales
            options.upscaleScaler = upscaling.scaler
            // Which encoder a non-fMP4-legal track is re-encoded on. Read fresh per open like the two
            // above, because the right answer depends on what is plugged in rather than on the file.
            options.audioBridgeMode = AudioBridgeSetting.current()
            options.objectAudioRendering = TrueHDAtmosSetting.current()
            // Like the lip-sync offset, a property of the room rather than the file (AE#923).
            options.audioShaping = AudioShapingSetting.current()
            // AE#1095: a stop keeps this session's segments, so reopening the same URL (Recents, Open
            // Recent) serves what was already fetched or remuxed instead of doing it again. The engine
            // ignores it for live and custom sources and drops it on any other load. Off with history
            // off, since the parked segments are a record of what was played.
            options.retainsSessionCacheAfterStop = PlaybackHistory.isEnabled()
            if openAsLive {
                options.isLive = true
                options.dvrWindowSeconds = Self.liveDVRWindowSeconds
            }
            options.preferredAudioLanguages = LanguageSetting.audio()
            options.preferredSubtitleLanguages = replays ? [] : LanguageSetting.subtitles()
            if let channel { options.httpHeaders = channel.headers }
            // One download per byte: an embedded subtitle or a scrub preview fetched parts of a network
            // file a second time without it. The engine ignores it on live and on local files.
            options.sharesSourceBytes = !url.isFileURL
            guard let (source, subtitleFiles) = try await prepareSource(url, generation: generation) else {
                throw CancellationError()
            }
            options.externalSubtitles = subtitleFiles
            let probe = try await engine.load(source: source, startPosition: resume, options: options)
            // Raw live source (e.g. a tuner MPEG-TS over HTTP): the probe flags no-duration
            // network streams; reload on the engine's live path so the clock, DVR ring, and
            // subtitles run with live semantics. Costs one extra tune-in only for live sources
            // that were not already known live.
            if let probe, probe.isLive, !engine.isLive, !SMBAddress.isSMB(url) {
                var liveOptions = options
                liveOptions.isLive = true
                liveOptions.dvrWindowSeconds = Self.liveDVRWindowSeconds
                try await engine.load(url: url, options: liveOptions)
            }
            // Remember resolved liveness so the next open of this URL skips the probe pass.
            if engine.isLive, !url.isFileURL, channel == nil {
                LiveStreamMemory.remember(url)
            }
            engine.play()
            loadedURL = url
            if xCallbackID != nil, xCallback?.id == xCallbackID { xCallback?.armed = true }
            frameExtractor = engine.makeFrameExtractor()
            frameExtractorTitleID = engine.selectedDiscTitle?.id
            scrubPreview.configure(extractor: frameExtractor, enabled: frameExtractor != nil)
            preparePicture()
            selectedSubtitleIndex = nil
            activeSubtitleCodec = nil
            activeSidecarURL = nil
            deactivateASSRendering()
            adoptEngineSubtitle()
            if let replayedSubtitle, engine.subtitleTracks.contains(where: { $0.id == replayedSubtitle }) {
                selectSubtitle(engineIndex: replayedSubtitle)
            } else if !replays {
                showSubtitleFileIfNoneIsUp(subtitleFiles, preferred: options.preferredSubtitleLanguages)
            }
            rate = 1.0
            engine.setRate(1.0)
            recordRecent(url)
            #if os(macOS)
            // Open Recent reopens files and plain streams. A channel's address carries the account, and a
            // share needs its login, which only this app's own recents know about.
            if PlaybackHistory.isEnabled(), channel == nil, !SMBAddress.isSMB(url) {
                NSDocumentController.shared.noteNewRecentDocumentURL(url)
            }
            #endif
            stageNextTrack()
            if startOverride == nil, let resume { resumeMessage = String(localized: "Resuming from \(formatTimecode(resume))") }
            else { resumeMessage = nil }
        } catch is CancellationError {
            // Superseded by a newer load or a deliberate cancel; not an error to surface.
            if xCallbackID != nil, xCallback?.id == xCallbackID { cancelXCallback() }
            guard generation == openGeneration else { return }
            loadedURL = nil
            activeSubtitleCodec = nil
            deactivateASSRendering()
        } catch {
            // A share that gave up after something else was opened says nothing about what plays now.
            guard generation == openGeneration else { return }
            loadError = String(localized: "Could not play \(channel?.name ?? url.lastPathComponent): \(error.localizedDescription)")
            if xCallbackID != nil, let session = xCallback, session.id == xCallbackID {
                xCallback = nil
                XCallbackURL.send(session.targets.errorURL(code: .playbackFailed, message: error.localizedDescription))
            }
            loadedURL = nil
            activeSubtitleCodec = nil
            deactivateASSRendering()
        }
    }

    /// Abort an in-flight open (Home's loading indicator). The engine load unwinds
    /// with CancellationError, which openInternal swallows.
    func cancelLoading() {
        openGeneration += 1
        holdsForCapture = false
        isConnecting = false
        engine.stop()
        releaseSubtitleFiles()
        loadedURL = nil
    }

    /// Finds the bytes and the subtitle files that lie next to them. Nil when another open took over
    /// while a share was being reached.
    private func prepareSource(_ url: URL, generation: Int) async throws -> (MediaSource, [ExternalSubtitleTrack])? {
        let wantsSubtitles = !isAudioExtension(url) && url.pathExtension.lowercased() != "iso"
        guard SMBAddress.isSMB(url) else {
            guard url.isFileURL, wantsSubtitles else { return (.url(url), []) }
            var files = SubtitleFiles.tracks(nextTo: url)
            #if os(macOS)
            // The sandbox lets a single opened file in, not its folder.
            if files.isEmpty {
                let related = RelatedSubtitleAccess(media: url)
                files = related.tracks
                relatedSubtitles = related
            }
            #endif
            return (.url(url), files)
        }
        guard let server = SMBAddress.server(for: url, in: NetworkShares.servers.items) else {
            throw SMBFailure.unknownServer(url.host ?? "")
        }
        // Paused, not stopped: without media the iOS player cover closes, and closing it cancels this open.
        engine.pause()
        isConnecting = true
        defer { if generation == openGeneration { isConnecting = false } }
        let copies = FileManager.default.temporaryDirectory
            .appendingPathComponent("subtitles-" + UUID().uuidString, isDirectory: true)
        async let nearby = wantsSubtitles
            ? try? SMBShareClient.subtitles(nextTo: url, on: server, into: copies) : nil
        let source: MediaSource
        do {
            source = try await SMBShareClient.openFile(url, on: server)
        } catch {
            _ = await nearby
            try? FileManager.default.removeItem(at: copies)
            if generation == openGeneration {
                loadedURL = nil
                engine.stop()
            }
            throw error
        }
        let files = await nearby ?? []
        guard generation == openGeneration else {
            if case .custom(let reader, _) = source { reader.close() }
            try? FileManager.default.removeItem(at: copies)
            return nil
        }
        subtitleCopies = copies
        return (source, files)
    }

    private func releaseSubtitleFiles() {
        if let subtitleCopies { try? FileManager.default.removeItem(at: subtitleCopies) }
        subtitleCopies = nil
        subtitleScopes.forEach { $0.stopAccessingSecurityScopedResource() }
        subtitleScopes = []
        #if os(macOS)
        relatedSubtitles = nil
        #endif
    }

    /// Files only. iOS makes a bookmark of a web address too, which kept a channel's account in the
    /// defaults and could not be opened again anyway.
    private func recordRecent(_ url: URL) {
        guard channels[url] == nil else { return }
        if SMBAddress.isSMB(url) {
            recents.record(share: url, duration: duration)
        } else if url.isFileURL, let bookmark = BookmarkAccess.bookmark(for: url) {
            recents.record(url: url, bookmarkData: bookmark, duration: duration)
        }
    }

    /// Reopen a recents entry: resolve its bookmark, hold scope, then load.
    func openRecent(_ item: RecentItem) async {
        if let share = item.shareURL {
            leavePlaylist()
            scoped?.stop()
            scoped = nil
            await openInternal(url: share, recordPlaylistRelative: true)
            return
        }
        guard let resource = ScopedResource(bookmark: item.bookmarkData) else {
            loadError = String(localized: "Could not open \(item.name): the file may have moved or been deleted.")
            return
        }
        leavePlaylist()
        scoped?.stop()
        scoped = resource
        await openInternal(url: resource.url, recordPlaylistRelative: true)
    }

    func startOver() {
        resumeMessage = nil
        seek(to: 0)
    }

    func dismissResumeMessage() { resumeMessage = nil }

    func togglePlayPause() {
        if holdsForCapture {
            holdsForCapture = false
            flushPosition()
            return
        }
        switch state {
        case .playing:
            flushPosition()
            engine.pause()
        case .paused: engine.play()
        default: break
        }
    }

    /// Replay from the beginning after the video has ended.
    func restart() { reopen(at: 0) }

    /// The engine ignores seek()/play() from a parked `.ended` session (its contract is
    /// reload-to-replay), so a replay or a seek from there re-opens the file at the target.
    private func reopen(at seconds: Double) {
        guard let url = loadedURL else { return }
        Task {
            await openInternal(url: url, recordPlaylistRelative: false, startOverride: seconds, carriesPicture: true)
            setRate(1.0)
        }
    }

    /// The transport's primary action: replay if the video has ended,
    /// otherwise toggle play/pause. Backs the play button, the video tap,
    /// and the Space key so all three stay consistent at end-of-stream.
    func primaryAction() {
        if isEnded { restart() } else { togglePlayPause() }
    }

    func stop() {
        cancelXCallback()
        flushPosition()
        openGeneration += 1
        holdsForCapture = false
        isConnecting = false
        engine.stop()
        releaseSubtitleFiles()
        channels = [:]
        stagedNext = nil
        abLoop = ABLoop()
        setSubtitleDelay(0, announce: false)
        let extractorToClose = frameExtractor
        frameExtractor = nil
        frameExtractorTitleID = nil
        scrubPreview.reset()
        if let extractorToClose { Task { await extractorToClose.shutdown() } }
        resetPicture(seedFromSettings: false)
        scoped?.stop(); scoped = nil
        folderScoped?.stop(); folderScoped = nil
        playlist = nil
        loadedURL = nil
        loadError = nil
        resumeMessage = nil
        nowPlaying.clear()
        #if os(macOS)
        // Released here, not only from the state observer: a closed window's model can be gone before
        // the engine's idle state reaches that observer, and a leaked activity keeps the display awake.
        if let token = sleepAssertion {
            ProcessInfo.processInfo.endActivity(token)
            sleepAssertion = nil
        }
        #endif
        activeSubtitleCodec = nil
        deactivateASSRendering()
        #if os(iOS)
        hudKind = nil
        hudHideTask?.cancel()
        #endif
    }

    // MARK: - Live surfaces (session axis; the UI redraws on currentTime ticks)

    var seekableLiveRange: ClosedRange<Double>? { engine.seekableLiveRange }
    var isAtLiveEdge: Bool { engine.isAtLiveEdge }
    var behindLiveSeconds: Double { engine.behindLiveSeconds }

    func seekToLiveEdge() {
        Task { await engine.seekToLiveEdge() }
    }

    func seek(by delta: Double) {
        seek(to: TransportMath.seekTarget(from: currentTime, by: delta, duration: duration, liveRange: scrubLiveRange))
    }

    func seek(to seconds: Double, exact: Bool = false) {
        if isEnded { reopen(at: seconds); return }
        Task { await engine.seek(to: seconds, exact: exact) }
    }

    /// Ends a trackpad swipe that showed full-size frames (AetherPlayer#21). The last frame stays up
    /// until the seek has landed, so the picture never jumps back to where the swipe started.
    func seekAfterLiveScrub(to seconds: Double) {
        let hold = scrubPreview.endLive()
        if isEnded {
            reopen(at: seconds)
            scrubPreview.clearLive(ifStill: hold)
            return
        }
        Task {
            await engine.seek(to: seconds)
            scrubPreview.clearLive(ifStill: hold)
        }
    }

    /// Takes the full-size swipe frame down without seeking (a cancelled swipe).
    func cancelLiveScrub() {
        scrubPreview.clearLive(ifStill: scrubPreview.endLive())
    }

    /// Width the full-size swipe frames decode at: the surface in pixels, capped at 1920. Above that a
    /// frame costs more to scale and draw than the swipe gains from it.
    var liveScrubFrameWidth: Int { Self.liveScrubFrameWidth(surfaceWidth: pictureSurfaceSize.width) }

    nonisolated static func liveScrubFrameWidth(surfaceWidth: CGFloat) -> Int {
        let points = surfaceWidth > 0 ? surfaceWidth : 960
        return Int(min(1920, max(640, points * 2)))
    }

    func selectAudio(engineIndex: Int) {
        engine.selectAudioTrack(index: engineIndex)
    }

    func selectTitle(id: Int) {
        engine.selectTitle(id: id)
    }

    func selectChapter(id: Int) {
        if !discChapters.isEmpty {
            engine.selectChapter(id: id)
        } else if let chapter = mediaChapters.first(where: { $0.id == id }) {
            seek(to: chapter.startSeconds, exact: true)
        }
    }

    func selectSubtitle(engineIndex: Int) {
        engine.selectSubtitleTrack(index: engineIndex)
        selectedSubtitleIndex = engineIndex
        activeSidecarURL = nil
        activateEmbeddedASSIfWanted(engineIndex: engineIndex)
    }

    private func activateEmbeddedASSIfWanted(engineIndex: Int) {
        let track = engine.subtitleTracks.first { $0.id == engineIndex }
        activeSubtitleCodec = track?.codec.lowercased()
        let isASS = activeSubtitleCodec == "ass" || activeSubtitleCodec == "ssa"
        if usesEmbeddedASSStyles, isASS, track?.isExternal == true {
            // A file next to the video. Its header arrives with the decode, as for a dropped one.
            activateSidecarASSWhenHeaderArrives()
        } else if usesEmbeddedASSStyles, isASS, let header = track?.assHeader, !header.isEmpty {
            assCoordinator.onRendererChanged = { [weak self] renderer in self?.assRenderer = renderer }
            assCoordinator.activate(header: header, itemID: assItemID)
            assRenderer = assCoordinator.renderer
        } else {
            deactivateASSRendering()
        }
    }

    /// Follows a track the engine picked for the preferred language.
    private func adoptEngineSubtitle() {
        guard let index = engine.activeSubtitleTrackIndex, index != selectedSubtitleIndex, loadedURL != nil else { return }
        selectedSubtitleIndex = index
        activeSidecarURL = nil
        activateEmbeddedASSIfWanted(engineIndex: index)
    }

    /// The language preference comes first. Without a match, a subtitle file named after the video shows.
    private func showSubtitleFileIfNoneIsUp(_ files: [ExternalSubtitleTrack], preferred: [String]) {
        guard SubtitleFiles.showsAutomatically(), engine.activeSubtitleTrackIndex == nil, !engine.isSubtitleActive,
              let position = SubtitleFiles.automaticIndex(files, preferred: preferred) else { return }
        let external = engine.subtitleTracks.filter(\.isExternal)
        guard external.indices.contains(position) else { return }
        selectSubtitle(engineIndex: external[position].id)
    }

    func selectSecondarySubtitle(engineIndex: Int?) {
        if let engineIndex {
            engine.selectSecondarySubtitleTrack(index: engineIndex)
        } else {
            engine.clearSecondarySubtitle()
        }
    }

    func setSubtitleDelay(_ seconds: Double, announce: Bool = true) {
        let value = SubtitleDelay.clamp(seconds)
        guard value != subtitleDelaySeconds else { return }
        subtitleDelaySeconds = value
        assCoordinator.delaySeconds = value
        engine.maximumSubtitleOffsetSeconds = SubtitleDelay.engineAdvance(value)
        engine.setSoftwareSubtitleDelay(value)
        if announce { showNotice(PlayerNotice(SubtitleDelay.noticeText(value))) }
    }

    func disableSubtitle() {
        engine.clearSubtitle()
        selectedSubtitleIndex = nil
        activeSubtitleCodec = nil
        activeSidecarURL = nil
        deactivateASSRendering()
    }

    func loadSidecarSubtitle(url: URL) {
        // The engine reads the file after this returns, and rereads it on an audio switch.
        if url.startAccessingSecurityScopedResource() { subtitleScopes.append(url) }
        selectedSubtitleIndex = nil
        engine.selectSidecarSubtitle(url: url)
        activeSubtitleCodec = url.pathExtension.lowercased()
        activeSidecarURL = url
        if usesEmbeddedASSStyles, activeSubtitleCodec == "ass" || activeSubtitleCodec == "ssa" {
            activateSidecarASSWhenHeaderArrives()
        } else {
            deactivateASSRendering()
        }
    }

    /// Activate styled ASS for a sidecar once the engine publishes its async header; strip fallback else.
    private func activateSidecarASSWhenHeaderArrives() {
        sidecarASSHeaderCancellable?.cancel()
        assCoordinator.onRendererChanged = { [weak self] renderer in self?.assRenderer = renderer }
        sidecarASSHeaderCancellable = engine.$sidecarASSHeader
            .receive(on: DispatchQueue.main)
            .compactMap { $0 }
            .first()
            .sink { [weak self] header in
                guard let self else { return }
                self.assCoordinator.activate(header: header, itemID: self.assItemID)
                self.assRenderer = self.assCoordinator.renderer
            }
    }

    /// A shaping setting changed in any of the three places that bind it: the running session follows.
    /// Compared against what the engine holds, so the unrelated defaults writes this sink also sees
    /// never cost a rebuild.
    private func audioShapingSettingMayHaveChanged() {
        let next = AudioShapingSetting.current()
        guard next != engine.audioShaping else { return }
        engine.setAudioShaping(next)
    }

    /// Re-route a showing ASS/SSA track when the embedded-styles switch flips. Every defaults write
    /// lands here, so it acts only on a real change of that one value.
    private func embeddedASSStylesSettingMayHaveChanged() {
        let current = usesEmbeddedASSStyles
        guard current != appliedEmbeddedASSStyles else { return }
        appliedEmbeddedASSStyles = current
        guard activeSubtitleCodec == "ass" || activeSubtitleCodec == "ssa" else { return }
        if activeSidecarURL != nil {
            if current { activateSidecarASSWhenHeaderArrives() } else { deactivateASSRendering() }
        } else if let index = selectedSubtitleIndex {
            activateEmbeddedASSIfWanted(engineIndex: index)
        }
    }

    func deactivateASSRendering() {
        sidecarASSHeaderCancellable?.cancel()
        sidecarASSHeaderCancellable = nil
        assCoordinator.deactivate()
        assRenderer = nil
    }

    // MARK: - Snapshot

    /// The frame on screen, and the time it is from. Nil when there is none to be had, which shows a notice.
    ///
    /// Playback stops for the read: a running software session hands out only a frame decoded again, in
    /// 8-bit sRGB, and a running live one none at all. A readback takes well under a second. AirPlay and the
    /// upscaler make the engine decode again anyway, which can take ten, so playback goes on after one second
    /// whether the frame is there or not. Dolby Vision always decodes and never stops.
    func captureStill() async -> (still: FrameStill, seconds: Double)? {
        guard hasMedia else { return nil }
        let generation = openGeneration
        let seconds = currentTime
        // play() in the last half second of a file starts it over, so there it keeps running.
        let nearEnd = !isLive && duration > 0 && seconds >= duration - 1
        var resume: Task<Void, Never>?
        if isPlaying, !nearEnd, engine.sourceVideoFormat != .dolbyVision {
            holdsForCapture = true
            engine.pause()
            resume = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { self?.endCaptureHold(generation) }
            }
        }
        let frame = await engine.captureDisplayedFrame()
        if let resume {
            resume.cancel()
            endCaptureHold(generation)
        }
        guard generation == openGeneration else { return nil }
        if let frame { return (FrameStill(frame), seconds) }
        rebuildFrameExtractorIfDiscTitleChanged()
        if let image = await frameExtractor?.snapshot(at: seconds) {
            return (FrameStill(image: image, buffer: nil), seconds)
        }
        if generation == openGeneration { showNotice(.frameNotSaved) }
        return nil
    }

    private func endCaptureHold(_ generation: Int) {
        guard generation == openGeneration, holdsForCapture else { return }
        holdsForCapture = false
        engine.play()
    }

    /// A disc title switch reloads the engine but keeps the session extractor, which is pinned to the
    /// title it opened, so its stills would keep showing the previous title (AetherEngine #105). Rebuild
    /// the extractor when the active disc title changed. Lazily invoked from the snapshot path, which the
    /// user triggers after the switch has settled, so `selectedDiscTitle` is already current.
    private func rebuildFrameExtractorIfDiscTitleChanged() {
        let currentTitleID = engine.selectedDiscTitle?.id
        guard currentTitleID != frameExtractorTitleID else { return }
        let previous = frameExtractor
        frameExtractor = engine.makeFrameExtractor()
        frameExtractorTitleID = currentTitleID
        scrubPreview.configure(extractor: frameExtractor, enabled: frameExtractor != nil)
        if let previous { Task { await previous.shutdown() } }
    }

    // MARK: - Folder / Playlist

    /// Open a folder: list playable files, sort, and play the first.
    func openFolder(_ folderURL: URL, bookmarkData: Data? = nil) async {
        let access = bookmarkData.flatMap { ScopedResource(bookmark: $0) }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folderURL, includingPropertiesForKeys: nil)) ?? []
        let files = playableFiles(in: contents)
        guard !files.isEmpty else {
            loadError = String(localized: "No playable files in \(folderURL.lastPathComponent).")
            return
        }
        leavePlaylist()
        folderScoped = access
        let pl = Playlist(items: files, currentIndex: 0, isShuffled: shuffleEnabled)
        playlist = pl
        await openInternal(url: pl.current ?? files[0], recordPlaylistRelative: false)
    }

    /// Build a folder playlist around an already-open single file, given access
    /// to its parent folder (from a one-time prompt). Keeps the current file playing.
    func adoptFolderPlaylist(folderURL: URL, around currentURL: URL, bookmarkData: Data?) {
        folderScoped?.stop(); folderScoped = nil
        if let data = bookmarkData, let res = ScopedResource(bookmark: data) { folderScoped = res }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: folderURL, includingPropertiesForKeys: nil)) ?? []
        let files = playableFiles(in: contents)
        let index = files.firstIndex { $0.standardizedFileURL == currentURL.standardizedFileURL } ?? 0
        playlist = files.isEmpty ? nil
            : Playlist(items: files, currentIndex: index, isShuffled: shuffleEnabled)
        stageNextTrack()
    }

    /// Plays one channel, with the ones listed around it behind Previous and Next.
    func play(_ channel: Channel, in list: [Channel]) async {
        folderScoped?.stop(); folderScoped = nil
        channels = Dictionary(list.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        channels[channel.url] = channel
        playlist = Playlist(items: list.map(\.url), currentIndex: list.firstIndex(of: channel) ?? 0)
        await openInternal(url: channel.url, recordPlaylistRelative: false)
    }

    /// Plays a file on a share with the rest of its folder queued behind it.
    func play(_ entry: SMBEntry, in folder: [SMBEntry]) async {
        channels = [:]
        folderScoped?.stop(); folderScoped = nil
        let files = playableFiles(in: folder.filter { !$0.isFolder }.map(\.url))
        playlist = files.firstIndex(of: entry.url).map {
            Playlist(items: files, currentIndex: $0, isShuffled: shuffleEnabled)
        }
        await openInternal(url: entry.url, recordPlaylistRelative: false)
    }

    /// What plays: a channel's name, otherwise the file's.
    var playingName: String? { loadedURL.map { channels[$0]?.name ?? $0.lastPathComponent } }

    // MARK: - Gapless audio

    /// The track that follows by itself, or nil when playback ends here.
    private var followingTrack: URL? {
        // The engine's own value: the mirrored one arrives a run loop turn after the load returned.
        // A repeated stretch may end with the file, and a prepared track would play over its return.
        guard engine.playbackBackend == .audio, !engine.isLive, !playsChannelList, abLoop.range == nil else { return nil }
        switch repeatMode {
        case .one: return loadedURL
        case .all: return playlist?.peekNext ?? playlist?.items.first ?? loadedURL
        case .off: return playlist?.peekNext
        }
    }

    /// Hands the engine the track that follows, so it joins without a gap. Whatever the engine will not
    /// take (a video, a file on a share) still plays through `handleTrackEnded`.
    func stageNextTrack() {
        guard hasMedia else { return }
        guard let next = followingTrack, isAudioExtension(next), !SMBAddress.isSMB(next) else {
            if stagedNext != nil, engine.cancelPreloadedNext() { stagedNext = nil }
            return
        }
        guard stagedNext?.url != next else { return }
        let token = UUID().uuidString
        if engine.preloadNext(PreloadItem(url: next, token: token)) {
            stagedNext = (token, next)
        } else if case .failed = engine.preloadedNext {
            stagedNext = nil
        }
    }

    /// The engine already plays the staged track. Only the bookkeeping is left.
    private func didAdvance(token: String) {
        guard let staged = stagedNext, staged.token == token else { return }
        stagedNext = nil
        finishXCallback()
        if let finished = loadedURL { recents.markFinished(finished) }
        _ = playlist?.move(to: staged.url)
        loadedURL = staged.url
        resumeMessage = nil
        abLoop = ABLoop()
        recordRecent(staged.url)
        // A join over a fresh load comes back at 1x, one on the same renderer keeps the speed.
        engine.setRate(rate)
        pushNowPlaying()
        stageNextTrack()
    }

    /// The staged track did not open. Loading it the ordinary way tells the viewer why.
    private func didFailAdvance(token: String) {
        guard let staged = stagedNext, staged.token == token else { return }
        stagedNext = nil
        _ = playlist?.move(to: staged.url)
        Task { await openInternal(url: staged.url, recordPlaylistRelative: false) }
    }

    func playNext() async {
        flushPosition()
        guard var pl = playlist, let url = pl.next() else { return }
        playlist = pl
        await openInternal(url: url, recordPlaylistRelative: false, carriesPicture: true)
    }

    func playPrevious() async {
        flushPosition()
        guard var pl = playlist, let url = pl.previous() else { return }
        playlist = pl
        await openInternal(url: url, recordPlaylistRelative: false, carriesPicture: true)
    }

    /// Restart the folder playlist from its first track (repeat-all wrap).
    private func playPlaylistFirst() async {
        flushPosition()
        guard var pl = playlist, let url = pl.rewindToStart() else { return }
        playlist = pl
        await openInternal(url: url, recordPlaylistRelative: false, carriesPicture: true)
    }

    /// Decide what happens when the current item reaches its natural end.
    /// Repeat behavior applies to audio only; video keeps the plain
    /// auto-advance-within-a-folder behavior.
    private func handleTrackEnded() {
        guard let url = loadedURL, !isConnecting else { return }
        // B sits in the last second: the file ends before the clock passes it.
        if let range = abLoop.range, duration - range.upperBound < 1 { reopen(at: range.lowerBound); return }
        recents.markFinished(url)
        #if os(macOS)
        if playlist?.hasNext != true || playsChannelList { onPlaybackFinished?() }
        #endif

        // A channel that ends is a dropped stream, not a reason to zap to the next one.
        guard !playsChannelList, !isLive else { return }
        guard backend == .audio else {
            if playlist?.hasNext == true { Task { await playNext() } }
            return
        }

        switch repeatMode {
        case .one:
            restart()                                   // loop this track
        case .all:
            if playlist?.hasNext == true { Task { await playNext() } }
            else if playlist != nil { Task { await playPlaylistFirst() } }  // wrap
            else { restart() }                          // single file: loop it
        case .off:
            if playlist?.hasNext == true { Task { await playNext() } }
        }
    }

    // MARK: - Speed

    /// The speeds this session can play at. Reads `backend` so the menus follow a change of route.
    var offeredRates: [Float] { PlaybackSpeed.offered(upTo: maximumRate) }
    var maximumRate: Float {
        backend == .none ? 2 : engine.maxSupportedRate
    }

    func setRate(_ newRate: Float) {
        engine.setRate(newRate)
        rate = newRate
        pushNowPlaying()
    }

    /// The keyboard and menu steps. Unlike the picker they announce the new value, because a key press
    /// leaves the transport bar hidden and the badge with it.
    func stepRateFaster() {
        guard hasMedia, let next = PlaybackSpeed.faster(than: rate, upTo: maximumRate) else { return }
        announceRate(next)
    }

    func stepRateSlower() {
        guard hasMedia, let next = PlaybackSpeed.slower(than: rate) else { return }
        announceRate(next)
    }

    func resetRate() {
        guard hasMedia, rate != PlaybackSpeed.normal else { return }
        announceRate(PlaybackSpeed.normal)
    }

    private func announceRate(_ newRate: Float) {
        setRate(newRate)
        showNotice(PlayerNotice(PlaybackSpeed.noticeText(newRate)))
    }

    // MARK: - Volume

    func adjustVolume(by delta: Float) {
        if isMuted { preMuteVolume = nil }   // an explicit change cancels mute memory
        volume = volume + delta
    }

    func toggleMute() {
        if isMuted {
            volume = preMuteVolume ?? 1.0
            preMuteVolume = nil
        } else {
            preMuteVolume = volume
            volume = 0
        }
    }

    // MARK: - Errors

    func clearLoadError() {
        loadError = nil
    }

    // MARK: - Position persistence

    private func persistPositionThrottled() {
        guard let url = loadedURL, state == .playing else { return }
        let now = Date()
        guard now.timeIntervalSince(lastPersist) >= 5 else { return }
        lastPersist = now
        recents.updatePosition(currentTime, duration: duration, for: url)
    }

    // MARK: - Now Playing

    /// Hands the system Now Playing surface and the media keys to this player (its window became key).
    func claimNowPlaying() {
        guard hasMedia else { return }
        nowPlaying.claim()
        pushNowPlaying()
    }

    /// The card's identity and the playlist's next/previous. Both are deduplicated in the controller,
    /// so pushing on every state change costs nothing; the clock is the engine's.
    private func pushNowPlaying() {
        guard hasMedia else { nowPlaying.clear(); return }
        nowPlaying.update(
            source: loadedURL,
            metadata: metadata,
            fallbackTitle: loadedURL.map { channels[$0]?.name ?? $0.deletingPathExtension().lastPathComponent } ?? "AetherPlayer")
        nowPlaying.updateAvailability(hasNext: hasNext, hasPrevious: hasPrevious)
    }

    /// Force-save the current position (call on pause, stop, window close).
    func flushPosition() {
        guard let url = loadedURL, currentTime > 0,
              !isEffectivelyFinished(position: currentTime, duration: duration) else { return }
        recents.updatePosition(currentTime, duration: duration, for: url)
    }

    // MARK: - Sleep prevention

    /// Disables idle display/system sleep while playing so the screen does
    /// not dim mid-video; releases the assertion the moment playback stops.
    private func updateSleepAssertion() {
        #if os(macOS)
        if state == .playing {
            if sleepAssertion == nil {
                // Video keeps the display awake; audio only blocks system
                // sleep so the screen may dim while music plays.
                let options: ProcessInfo.ActivityOptions = backend == .audio
                    ? [.idleSystemSleepDisabled]
                    : [.idleDisplaySleepDisabled, .idleSystemSleepDisabled]
                sleepAssertion = ProcessInfo.processInfo.beginActivity(
                    options: options, reason: "Media playback")
            }
        } else if let token = sleepAssertion {
            ProcessInfo.processInfo.endActivity(token)
            sleepAssertion = nil
        }
        #else
        // iOS: ProcessInfo.idleDisplaySleepDisabled has no effect; use the idle timer.
        // Audio-only playback lets the screen dim, so only video holds the timer.
        UIApplication.shared.isIdleTimerDisabled = (state == .playing && backend != .audio)
        #endif
    }

    #if os(iOS)
    enum PlayerHUDKind: Equatable { case brightness, volume, skipForward, skipBackward }

    /// Transient touch HUD (brightness/volume swipe, skip ripple); the overlay observes hudKind.
    var hudKind: PlayerHUDKind?
    var hudLevel: Double = 0
    /// The last shown kind, kept while the HUD is hidden. The overlay is permanently mounted and falls
    /// back to this when hudKind is nil, so it fades out on the same glyph it showed and never reveals
    /// an unrelated icon (the skip symbol) on the way in or out.
    var lastHudKind: PlayerHUDKind = .volume
    @ObservationIgnored private var hudHideTask: Task<Void, Never>?

    func flashHUD(_ kind: PlayerHUDKind, level: Double = 0) {
        hudKind = kind
        lastHudKind = kind
        hudLevel = level
        hudHideTask?.cancel()
        hudHideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.hudKind = nil
        }
    }

    func setBrightness(_ value: CGFloat) {
        let clamped = min(max(value, 0), 1)
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }.first?.screen.brightness = clamped
        flashHUD(.brightness, level: Double(clamped))
    }

    func setVolume(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        PlayerSystemVolume.set(clamped)
        flashHUD(.volume, level: Double(clamped))
    }

    @ObservationIgnored private var volumeObservation: NSKeyValueObservation?

    /// Mirror the system volume overlay with our own HUD on hardware volume-button presses, but only once
    /// we have taken over the native overlay (PlayerSystemVolume.isActive, i.e. the hidden MPVolumeView is
    /// parked, which happens at first `.playing` or on a volume swipe). While the video is still loading
    /// the host is not parked, so the native iOS overlay shows and this stays silent. Gating on isActive
    /// also swallows the activation-time settle callback without a timer.
    func startVolumeObservation() {
        volumeObservation?.invalidate()
        // @Sendable so the KVO callback is nonisolated (KVO fires off the main actor); it hops back via Task.
        let handler: @Sendable (AVAudioSession, NSKeyValueObservedChange<Float>) -> Void = { [weak self] _, change in
            guard let newValue = change.newValue else { return }
            Task { @MainActor in
                guard let self, PlayerSystemVolume.isActive else { return }
                self.flashHUD(.volume, level: Double(newValue))
            }
        }
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new], changeHandler: handler)
    }

    func stopVolumeObservation() {
        volumeObservation?.invalidate()
        volumeObservation = nil
        // Restore the native volume overlay for the rest of the app now that the player is gone.
        PlayerSystemVolume.deactivate()
    }
    #endif
}
