<p align="center">
  <img src="docs/images/aetherplayer-logo.png" alt="AetherPlayer" width="160">
</p>

<h1 align="center">AetherPlayer</h1>

<p align="center">
  <b>A native media player built on <a href="https://github.com/superuser404notfound/AetherEngine">AetherEngine</a>, for macOS and iOS/iPadOS.</b><br>
  Open a video or audio file, a disc image or a stream URL and it plays, with Dolby Vision and HDR, lossless height channels from TrueHD and DTS:X, every audio and subtitle track, and live thumbnail previews on the scrub bar.<br>
  macOS: universal binary (Apple Silicon + Intel), macOS 15.0+. iOS/iPadOS: universal app, iOS 18.0+.
</p>

<p align="center">
  <a href="https://github.com/superuser404notfound/AetherPlayer/releases/latest"><img src="https://img.shields.io/github/v/release/superuser404notfound/AetherPlayer?label=release&color=blue"></a>
  <a href="https://github.com/superuser404notfound/AetherPlayer/actions/workflows/release-dmg.yml"><img src="https://github.com/superuser404notfound/AetherPlayer/actions/workflows/release-dmg.yml/badge.svg"></a>
  <a href="https://testflight.apple.com/join/rgrjZ98V"><img src="https://img.shields.io/badge/iOS-TestFlight-0D96F6?logo=apple&logoColor=white"></a>
  <img src="https://img.shields.io/badge/macOS-15%2B-black?logo=apple">
  <img src="https://img.shields.io/badge/iOS%2FiPadOS-18%2B-black?logo=apple">
  <img src="https://img.shields.io/badge/Swift-6.0%2B-F05138?logo=swift&logoColor=white">
  <img src="https://img.shields.io/badge/license-LGPL--3.0-lightgrey">
  <a href="https://discord.gg/P7NvpzNqnG"><img src="https://img.shields.io/badge/Discord-join-5865F2?logo=discord&logoColor=white"></a>
  <a href="https://ko-fi.com/superuser404"><img src="https://img.shields.io/badge/Ko--fi-Support-FF5E5B?logo=kofi&logoColor=white"></a>
</p>

---

## Highlights

- **Plays almost anything, as it is.** MKV, MP4, AVI, WMV, FLV, transport streams and more, with HEVC, H.264, AV1, VP9 and VC-1 video, decoded in hardware where the Mac or iPhone can and in software where it cannot. No conversion step, no transcoding server.
- **HDR and Dolby Vision.** HDR10, HDR10+, HLG and Dolby Vision play in HDR on a display that can show it. An iPhone or iPad with an HDR screen plays Dolby Vision as such; a Mac reports no Dolby Vision display, so there it plays the HDR10 base layer, with an experimental switch for the full composition. A UHD Blu-ray Dolby Vision copy with a full enhancement layer (Profile 7 FEL) keeps the disc's own mapping, and the enhancement layer's brightness is folded in scene by scene, which brings the picture much closer to the disc than a plain single-layer conversion.
- **Lossless height channels from TrueHD and DTS:X.** The heights of a Blu-ray soundtrack are kept in a bed for your speaker layout (9.1.6 by default), handed to the system as lossless PCM and played as spatial audio, on AirPods or on the built-in speakers. Needs macOS or iOS 26.
- **Every track.** Switch audio and subtitle tracks while playing (audio description tracks are marked as such), show two subtitles at once, shift them in time, and draw ASS/SSA subtitles with their own fonts and placement.
- **Disc images.** A decrypted DVD-Video or Blu-ray `.iso` opens with its titles and chapters.
- **Files, folders, shares and URLs.** Open from Finder or the Files app, step through a folder, browse an SMB share, or paste an `http`/`https` URL.
- **Live TV.** Load an M3U channel list, rewind up to 30 minutes, and record a channel to a file.
- **In 26 languages, with no account and no tracking.**

## Install

**macOS:** grab the latest notarized `.dmg` from the [Releases page](https://github.com/superuser404notfound/AetherPlayer/releases), drag AetherPlayer to your Applications folder, and launch it. The `.dmg` keeps itself current through built-in auto-updates (Sparkle), so you only have to download it once. The Mac App Store version is on its way; until then, [TestFlight](https://testflight.apple.com/join/rgrjZ98V) carries the same build.

**iOS/iPadOS:** join the public [TestFlight beta](https://testflight.apple.com/join/rgrjZ98V) (the App Store release is on its way), or build and run it from source (see [Build](#build) below).

## macOS features

- **Wide-format playback.** FFmpeg-backed decoding through AetherEngine, with an on-screen `native`/`sw` badge so you can see which rendering path a file took.
- **Audio too, with system Now Playing.** Open a music or audio file and AetherPlayer shows a dedicated Now Playing view (embedded cover art over a blurred backdrop, or a generated gradient when there is none). Playback wires into Control Center, the lock screen, and the keyboard media keys via `MPNowPlayingInfoCenter`.
- **Lip-sync correction.** J and K nudge the audio 50 ms earlier or later against the picture, for a soundbar or an AVR that adds video-processing latency. The value is shown on screen as you change it, and it is kept across sessions, because the error belongs to your audio chain and not to the file. Also in the Audio menu, with a reset.
- **Speakers, dialogue boost and night mode.** Cap the output at stereo or 5.1, lift the dialogue by 3, 6 or 9 dB (the centre channel of a surround track, or the dialogue FFmpeg finds in a stereo mix), and compress loud scenes for late-night listening. In the Audio menu and in Settings, kept across sessions, and applied to what is playing within a fraction of a second. While any of them is on, Atmos plays without its height channels.
- **Raise quiet sources.** A file mastered too quietly is lifted to a steady level, *Gentle* (-24 LUFS, broadcast loudness) or *Strong* (-16 LUFS). The engine measures what has played and adjusts over a few seconds, never per scene, and it never turns anything down. Next to the other sound settings, and like them it costs Atmos its heights while on.
- **Binaural for headphones.** Speakers has a fourth choice, Headphones. It turns 5.1, 7.1 and the height channels of TrueHD and DTS:X into stereo that sounds around you instead of inside your head, using Apple's spatial mixer with a head-related transfer function (HRTF) and no head tracking. The result is plain stereo, so it works on any headphones, Bluetooth included. With the height channel setting on, the heights stay in. Not meant for speakers.
- **LFE in stereo downmix.** With Speakers on Stereo, this switch mixes the .1 bass channel into left and right instead of dropping it, for a 2.1 system whose subwoofer hangs off a stereo amp. It appears once Stereo is picked.
- **Audio and subtitle track switching** from the menu bar or the tracks popover, with an "Off" option for subtitles. Drop an `.srt` onto a playing video to attach it as a sidecar track, and pick the subtitle size from the Window menu.
- **Preferred languages.** Settings picks the audio and the subtitle language a file starts in, or follows the system language. A file without a match starts with its own default.
- **Subtitle files next to the video.** `Film.srt` next to `Film.mkv` shows by itself, unless your subtitle language picked another track (switch in Settings). Names with a language such as `Film.de.srt` are read too when you open the folder or a network share. The Mac's sandbox does not let the app see those next to a file opened on its own.
- **Two subtitles at once.** *Second Subtitle* in the tracks popover and the Subtitles menu shows another text track at the top of the picture. Bitmap subtitles (PGS, DVB) can only be the first one.
- **Subtitle delay.** G and H show the subtitles a tenth of a second earlier or later, up to a minute. The tracks popover also moves them by whole seconds. The value belongs to the file and starts at zero with the next one.
- **Subtitle appearance.** Settings (Cmd-,) sets size, font (System or the bundled Atkinson Hyperlegible), weight, color, background (box, outline, shadow or none) and vertical position for text subtitles, applied to the line on screen. ASS/SSA tracks draw with the fonts, colors and placement they ship with, on the picture rather than the window; a switch shows them as plain text in your own style instead.
- **Chapters in MKV and MP4.** The tracks popover lists them, the timeline marks where they start, and Shift+Left / Shift+Right steps through them.
- **Network shares (SMB).** File ▸ Network Shares (Cmd+K) saves a NAS or computer, lists its shares and plays from them, with the rest of the folder queued behind the file. The password is kept in the Keychain. The app speaks SMB 2, so a server that accepts nothing below SMB 3 cannot be reached.
- **Channel lists (M3U).** File ▸ Channel Lists (Cmd+Shift+L) saves lists by address, kept in the Keychain because they often contain an account, or opens a list file once. Channels can be searched and filtered by group, and Previous / Next zaps through what the list showed. Films in a list play as films, with a length and scrubbing.
- **Live timeline.** A live stream shows how far you are behind it, rewinds up to 30 minutes, and LIVE goes back to the edge.
- **Recording.** The record button saves a live channel as a `.ts` file without re-encoding it. Streams that AVPlayer plays by itself cannot be recorded, and there the button is missing.
- **Picture in Picture.** P or the button in the transport bar floats the video above other apps. The player window hides meanwhile and comes back when the small one closes.
- **Frame steps and A-B repeat.** Comma and period move the picture by one frame. L sets the start of a repeat, then its end, then ends it.
- **Speeds up to 3x.** 2.5x and 3x are offered for music and wherever the engine decodes the picture itself. AVPlayer stops at 2x.
- **Gapless music.** The next track of a folder is prepared ahead and joins without a pause. Files on a network share still load one after the other.
- **Disc titles and chapters.** Open a decrypted DVD-Video or Blu-ray `.iso` (from the Open dialog, a drop onto the window, or Finder's *Open With*) and the tracks popover lists its titles (pick one to switch) and the playing title's chapters (click to jump). A Blu-ray title also shows its playlist file (for example `00800.mpls`), which tells apart two cuts of the same length.
- **Several windows side by side.** File ▸ New Window (Cmd+N) opens another player with its own engine, so two files play next to each other. The menu bar and Stats for Nerds act on the window you used last, a file opened from Finder plays in the front window while it is empty and in a new window of its own otherwise, the media keys follow the window that started playing or was used last, and closing a window ends its playback.
- **Starts in full screen if you want.** *Open player windows in full screen* in Preferences does it for every new player window, for a Mac in the living room. Off by default; Escape or F takes you back to a window.
- **Full screen that keeps playing.** Going in and out of full screen grows and shrinks the window itself, the way QuickTime does, so the video never stops for the length of the animation. With Reduce Motion on, macOS's own crossfade is used instead.
- **Scrub bar with live preview.** Hover the timeline for a thumbnail, click to seek, or drag to scrub.
- **Swipe to scrub, like QuickTime.** Swipe two fingers left or right on the trackpad, or one finger on a Magic Mouse, anywhere over the picture. On a file the picture itself follows the swipe frame by frame, and the seek lands when your fingers lift. A slow swipe moves frame by frame like slow motion, a fast one crosses the whole film. The picture goes the way your fingers go, with Natural scrolling on or off. A slow swipe stays smooth on files with long keyframe intervals too, because the engine keeps decoding forward instead of starting over from the keyframe for every frame. Live streams show the thumbnail above the bar instead. HDR titles show a tone-mapped SDR frame while you swipe.
- **Frame capture.** Save the frame on screen at the video's own resolution (Cmd+Shift+S, or the camera button). SDR frames are PNG files in the video's own color space. HDR10, HDR10+, HLG and Dolby Vision frames stay HDR, and the save panel offers a 10-bit HEIC, a lossless 16-bit PNG, or a tone-mapped SDR PNG.
- **Dolby Vision frames are saved as HDR10 or HLG.** HEIC and PNG have no Dolby Vision, so the file holds the HDR picture without Dolby Vision's per-scene adjustments. It can look a little different from the screen. The engine decodes the frame a second time for this, which can take a few seconds.
- **Recents with thumbnails.** Recently opened files show disk-cached keyframe thumbnails for quick visual recognition.
- **Resume where you left off.** Reopen a file and pick up at your last position.
- **Quick reopen.** Close a video and open it again while the app is still running, and it starts from what was already loaded or converted instead of doing that work again. Opening anything else in between drops what was kept.
- **History you control.** Settings has a switch that stops the app from remembering played files (recents, resume points, File ▸ Open Recent, known live streams, the loaded part of the last closed video, the picture size Fill found per file) and a Clear History button that wipes all of it; the Clear All in the empty window does the same.
- **Folder playlists.** Open a folder and step through its videos with Cmd+Left / Cmd+Right.
- **Tunable buffering.** Preferences (Cmd+,) set how far ahead to buffer, for slow or unstable network sources. On iOS and iPadOS the same settings live in the Settings tab.
- **Pick how multichannel audio is delivered.** Formats that cannot be carried in fMP4 (TrueHD, DTS and DTS-HD MA, MP2, WMA, raw PCM) are re-encoded on the way to the player, and Preferences chooses on what. *Surround compatibility* (the default) uses Dolby Digital Plus, which an AV receiver or a soundbar decodes itself, works on nearly any setup, and folds 7.1 to 5.1. *Lossless* uses FLAC, which stays bit-perfect and keeps 7.1 whole, and suits headphones and built-in speakers; a sink that only accepts a Dolby bitstream falls back to stereo. Atmos objects survive neither, and an Atmos source that plays untouched never reaches this choice.
- **Lossless height channels from TrueHD and DTS:X.** A TrueHD or DTS:X track with object audio keeps its heights: the engine builds a 9.1.6 bed out of the track's own lossless 7.1, steered by its objects or height channels, and hands it to the system as 24-bit PCM, played as spatial audio (over AirPlay the bed goes out as Apple Positional Audio). The automatic track pick prefers such a track over the others in the same language, and the track menu labels it Atmos or DTS:X. On by default; turned off in Preferences, both play through the multichannel choice above. Needs macOS or iOS 26.
- **Pick the speaker layout for the heights.** The height channel setting in Preferences is Off, 5.1.2, 5.1.4, 7.1.2, 7.1.4 or 9.1.6 (the default). On headphones, built-in speakers and AirPlay 9.1.6 is right, because the system folds it onto what is there. A receiver should get the layout it actually drives: a 7.1.4 receiver fed 9.1.6 has been seen playing its side surrounds along with the heights.
- **Dolby Vision composition (experimental).** No Mac reports a Dolby Vision display, so a Profile 8.1 source plays as its HDR10 base layer and the per-frame metadata is discarded. A Preferences switch hands the composition to AVPlayer instead. Off by default; on a display without the headroom for it, expect a shifted picture.
- **Fill that zooms past black bars.** Many wide films arrive as a 16:9 file with the bars painted into the picture, so a plain fill has nothing to crop. Picture size in Preferences (Original or Fill) and the Picture section of the tracks popover zoom until the picture covers the window. Fill (Auto) finds the real picture from the file's keyframes and keeps the full picture on films that switch to IMAX; 4:3, 1.85, 2.00 and 2.39 can also be picked by hand. Subtitles follow the zoomed picture. The result is remembered per file, so reopening it zooms at once.
- **Enhanced upscaling.** An opt-in setting in Preferences sharpens SD and 720p video with on-device machine learning (VideoToolbox super resolution, then MetalFX) before it reaches the screen. 1080p, HDR and Dolby Vision play as before, and so does any file played over AirPlay. Needs macOS 26.
- **Line-art upscaling for animation.** The third choice of Enhanced upscaling, *Animation (line art)*, runs a network trained on drawn lines instead, for anime and cartoons up to 1080p. A local file says nothing about being animated, so this is your call: live action looks painted with it, so switch back to *On* for films.
- **Stats for Nerds.** A live inspector window (Cmd+Shift+I) showing the active backend and decoder, resolution, frame rate, dynamic range, pixel format, bit depth and colour description, display mode, video and audio bitrate, audio codec profile (DTS:X, TrueHD Atmos), channels, sample rate and format, how the audio reaches the renderer, the lip-sync offset, A/V sync, dropped frames, and buffer state.
- **A silent file says why it is silent.** When a source carries audio that nothing in the chain can decode, playback used to continue silently with the reason only in the log. It now says so on screen, and the Stats inspector keeps the answer for the rest of the session.
- **In your language.** The interface is translated into 26 languages: English, Czech, Danish, Dutch, Finnish, French, German, Greek, Croatian, Hungarian, Italian, Japanese, Korean, Norwegian, Polish, Portuguese (Brazil and Portugal), Romanian, Russian, Slovak, Spanish, Swedish, Turkish, Ukrainian and Chinese (Simplified and Traditional). It follows the system language, or the per-app language in System Settings.
- **Stays out of the way.** Controls auto-hide during video playback and reappear on mouse movement.
- **A diagnostics log you can hand over.** Every build writes the engine's diagnostics to a file; Help ▸ Reveal Diagnostics Log in Finder or Save Diagnostics Log picks it up. See [Reporting a playback problem](#reporting-a-playback-problem).

## Controls

| Action | Effect |
| --- | --- |
| Space / click | Play / pause |
| Double-click / F | Toggle fullscreen |
| Left / Right | Seek -/+ 10s |
| Cmd+Left / Cmd+Right | Previous / next in folder |
| Up / Down | Volume +/- 5% |
| M | Mute / unmute |
| [ / ] / \ | Slower / faster / normal speed |
| J / K | Audio 50 ms earlier / later (lip-sync) |
| G / H | Subtitles 0.1 s earlier / later |
| Shift+Left / Shift+Right | Previous / next chapter |
| , / . | Previous / next frame |
| L | A-B repeat: start, end, off |
| P | Picture in Picture |
| Escape | Exit fullscreen, else stop |
| Cmd+N | New player window |
| Cmd+O | Open file |
| Cmd+L | Open URL |
| Cmd+K | Network shares |
| Cmd+Shift+L | Channel lists |
| Cmd+Shift+O | Open folder |
| Cmd+Shift+S | Save current frame |
| Cmd+, | Preferences |
| Cmd+Shift+T | Toggle always on top |
| Cmd+Shift+I | Stats for Nerds |

The system media keys and Control Center transport also drive play / pause and track stepping, handy for audio.

## iOS/iPadOS features

A universal iPhone + iPad app (same source tree, sharing the playback core with the macOS app):

- **Four tabs: Recents, Library, Open, Settings.** A tab bar along the bottom (on iPad, the system's tab bar at the top).
- **Open local files or a URL.** The Open tab picks a video or audio file or a whole folder from the Files app, or takes an `http`/`https` URL. While a remote open is in flight (a live tuner can take a few seconds to tune), an "Opening stream" pill with a cancel button shows above the tab bar.
- **Network shares and channel lists.** The Open tab browses SMB shares and M3U channel lists, the same way as on the Mac.
- **Recording.** The record button of a live channel saves it into the Library.
- **A Library on the device.** The Library tab is AetherPlayer's own folder, the same one the Files app shows under On My iPhone / On My iPad and Finder shows in the device's Files pane. Import files into it, make folders, rename, move and delete, and play a folder as a playlist. A file played from the Library queues the rest of its folder behind it.
- **Live streams (tuner / IPTV).** A "Live stream" toggle in Open URL loads straight on the engine's live path with a 30-minute DVR window, one tune-in, no size probing; URLs that resolved live once are remembered and open live automatically from then on. Sources that turn out live without the toggle are detected and reloaded. Live playback gets a live-aware transport bar: a behind-live offset instead of a duration, scrubbing across the DVR window, and a LIVE badge (red dot at the edge, gray while behind) that jumps back to the live edge. Teletext captions on live broadcasts render like any other subtitle track.
- **Custom playback chrome, matching the macOS design.** A transport bar with a scrubber (monospaced leading/trailing timecodes), a floating scrub-thumbnail preview while dragging, play/pause, and -/+10s skip. A top bar with Close, AirPlay, and Tracks. Controls tap to show/hide and auto-hide during playback, and a replay button appears when playback reaches the end.
- **Picture in Picture, AirPlay, and lock-screen Now Playing.** Playback is still hosted in an `AVPlayerViewController` under the hood, so PiP, AirPlay routing, and Control Center / lock-screen Now Playing for video come for free. Only AVKit's own visible chrome is hidden; its backend stays in place. Audio has no AVKit behind it, so music publishes its own lock-screen and Control Center card with play / pause, track stepping and scrubbing.
- **Picture in Picture for software-decoded video too.** Interlaced H.264, VP9 and the other formats the engine decodes in software have no AVPlayer behind them, so AVKit's PiP does not cover them. AetherPlayer gives them a PiP controller on the engine's own display layer. It starts the same way, by swiping home while the video plays.
- **AirPlay says when the picture cannot follow.** Software-decoded video draws on the iPhone or iPad itself, so an AirPlay device gets only the sound. A banner over the video says so. For interlaced H.264 it also offers Show on TV: the engine switches the title to a route the Apple TV plays itself, at the same position, and the TV gets the picture (without the iPhone's deinterlacing, so some combing is possible). Screen Mirroring carries the picture anyway, so the banner stays away while the screen is mirrored.
- **Fill that zooms past black bars.** It works as on the Mac, with Picture size in Settings and a Picture section in the tracks sheet. In Picture in Picture and over AirPlay the picture shows unzoomed.
- **Chapters, titles, frame steps and A-B repeat.** The tracks sheet lists disc titles and the chapters of discs, MKV and MP4 files, and holds the frame steps, the A-B repeat, the second subtitle and the subtitle delay.
- **Preferred languages, gapless music and speeds up to 3x.** They work as on the Mac.
- **Frame capture.** The camera button in the transport bar hands the frame on screen to the share sheet, for Photos, Files or another app. SDR is a PNG and HDR a 10-bit HEIC, Dolby Vision included (see the Mac section for what it saves).
- **Track switching and lip-sync.** A tracks sheet lists audio and subtitle tracks, with an "Off" option for subtitles and support for attaching a sidecar `.srt`, plus a 50 ms audio-delay stepper for the latency Bluetooth headphones add. A Sound section sets speakers (Headphones included), dialogue boost and night mode, the same values as on the Mac. The settings sheet carries the same subtitle appearance options as the Mac.
- **The same audio as on the Mac.** Lossless height channels from TrueHD and DTS:X as spatial audio (iOS 26), the multichannel choice between Dolby Digital Plus and lossless FLAC, tunable buffering and enhanced upscaling of SD and 720p video (iOS 26), in the Settings tab.
- **Edge-swipe gestures.** A vertical swipe on the left edge adjusts brightness, on the right edge volume; the wide center stays a dead zone so a tap or a minimize swipe never nudges a level.
- **Trackpad scrubbing on iPad.** With a Magic Keyboard or any trackpad, a two-finger swipe left or right scrubs anywhere on the video, the way Quick Look does in Files. On a file the picture follows the swipe frame by frame, on a live stream the thumbnail shows above the bar. Swipe slowly for single frames, fast to cross the film. It seeks on release.
- **Recents.** Recently opened files show up in the Recents tab with cached thumbnails for quick re-open. Clear empties it, and a switch in Settings stops the app from remembering played files at all.
- **In your language.** The same 26 languages as on the Mac, following the system language or the per-app language in Settings.
- **A diagnostics log you can hand over.** Share Diagnostics Log in the Settings tab shares the same log the macOS app writes. See [Reporting a playback problem](#reporting-a-playback-problem).

## Opening from other apps (x-callback-url)

On the Mac and on iPhone / iPad, other apps, Shortcuts and browser extensions can hand AetherPlayer a stream and get the user back afterwards:

```
aetherplayer://x-callback-url/play?url=<media>&x-success=<url>&x-error=<url>&x-cancel=<url>
```

| Parameter | |
| --- | --- |
| `url` | Required. The `http`/`https` media URL, percent-encoded. |
| `live` | Optional, `1`/`true`. Loads straight on the live path, like the Live stream toggle in Open URL. |
| `x-success` | Opened when playback reaches the end. Also used when the player is closed early and no `x-cancel` is given. |
| `x-cancel` | Opened when the player is closed before the end. |
| `x-error` | Opened when the request is invalid or the media does not load, with `errorCode` (1 invalid request, 2 unsupported action, 3 playback failed) and `errorMessage` appended. |

`aetherplayer://play?url=...` works too. A callback can point at any app, but not at a file or back at AetherPlayer. Something already playing is never replaced: on the Mac the stream opens in an empty or new window.

## Reporting a playback problem

A file that will not play, freezes, stalls or picks the wrong decoder is almost always answerable
from the log, and almost never from a description. Every build (not just debug ones) writes the
engine's own diagnostics to a file:

- **macOS:** Help ▸ *Reveal Diagnostics Log in Finder*, or Help ▸ *Save Diagnostics Log…* to put a
  copy somewhere you can attach it from.
- **iOS/iPadOS:** Share Diagnostics Log in the Settings tab.

Open the file that misbehaves, let it fail, then export. The log opens with the app version, the
engine release behind it, the OS, the hardware and the display's HDR eligibility, and carries the load decisions, the served playlist
and any error code the player raised. It names the media files you opened, and no path around them.

Attach it to an issue at
[github.com/superuser404notfound/AetherPlayer/issues](https://github.com/superuser404notfound/AetherPlayer/issues).

## Build

Generated by XcodeGen:

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project AetherPlayer.xcodeproj -scheme AetherPlayer -destination 'platform=macOS' build
xcodebuild -project AetherPlayer.xcodeproj -scheme AetherPlayer-iOS -destination 'generic/platform=iOS' build
```

## Translations

All strings live in one String Catalog, `Sources/Shared/Resources/Localizable.xcstrings`, shared by the macOS and iOS apps. The local network prompt has its own, `InfoPlist.xcstrings` next to it. Xcode writes its keys in sorted order on every extraction, so a key added anywhere else turns the next build into a whole-file diff: after editing the catalog by hand, run `swift Scripts/xcstrings-sort.swift Sources/Shared/Resources/Localizable.xcstrings`. `LocalizationCatalogTests` fails on a key that is out of order, misses a locale, or loses a format specifier.

## Release build

```bash
DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="NOTARY_PROFILE" \
./Scripts/build-dmg.sh
```

Produces a notarized, stapled universal `.dmg`. Set `DEVELOPER_ID` for a signed local build; add `NOTARY_PROFILE` to notarize for distribution.

## Built with

Vibe-coded and maintained by [Vincent Herbst](https://github.com/superuser404notfound) in close pair-programming with **Claude** (Anthropic). The heavy lifting (demux, decode, HDR, audio) lives in [AetherEngine](https://github.com/superuser404notfound/AetherEngine); this repo is the macOS and iOS/iPadOS shell around it.

## License

[LGPL-3.0](LICENSE), matching AetherEngine. FFmpeg reaches the app through FFmpegBuild as dynamically linked frameworks under LGPL-2.1-or-later (no GPL components).
