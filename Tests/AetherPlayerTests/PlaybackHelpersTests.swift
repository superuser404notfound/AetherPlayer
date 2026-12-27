import AetherEngine
import Foundation
import Testing
@testable import AetherPlayer

struct SubtitleDelayTests {
    @Test func aRoundTripReturnsToZero() {
        var value = 0.0
        for _ in 0..<13 { value = SubtitleDelay.adjusted(value, by: SubtitleDelay.step) }
        #expect(value == 1.3)
        for _ in 0..<13 { value = SubtitleDelay.adjusted(value, by: -SubtitleDelay.step) }
        #expect(value == 0)
    }

    @Test func staysInsideItsLimits() {
        #expect(SubtitleDelay.adjusted(60, by: 1) == 60)
        #expect(SubtitleDelay.adjusted(-60, by: -1) == -60)
        #expect(SubtitleDelay.clamp(.nan) == 0)
    }

    /// Only an earlier offset makes the engine read ahead (AetherEngine#1015).
    @Test func onlyAnAdvanceReachesTheEngine() {
        #expect(SubtitleDelay.engineAdvance(3) == 0)
        #expect(SubtitleDelay.engineAdvance(-3) == 3)
    }

    @Test func labels() {
        #expect(SubtitleDelay.label(0) == "0 s")
        #expect(SubtitleDelay.label(0.5) == "+0.5 s")
        #expect(SubtitleDelay.label(-2) == "-2.0 s")
    }
}

struct ABLoopTests {
    @Test func threePressesSetAndClear() {
        let a = ABLoop().pressed(at: 10)
        #expect(a.start == 10 && a.range == nil)
        let ab = a.pressed(at: 20)
        #expect(ab.range == 10...20)
        #expect(!ab.pressed(at: 15).isSet)
    }

    @Test func anEndBeforeTheStartSwaps() {
        #expect(ABLoop().pressed(at: 20).pressed(at: 10).range == 10...20)
    }

    @Test func aDoublePressIsNotALoop() {
        #expect(ABLoop().pressed(at: 10).pressed(at: 10.2).range == nil)
    }

    @Test func wrapsOnlyWhenPlaybackRunsOverTheEnd() {
        let loop = ABLoop(start: 10, end: 20)
        #expect(loop.wraps(from: 19.9, to: 20.05))
        #expect(!loop.wraps(from: 15, to: 15.1))
        #expect(!loop.wraps(from: 15, to: 40))
        #expect(!loop.wraps(from: 25, to: 25.1))
    }
}

struct TransportMathTests {
    private let chapters = [
        ChapterInfo(id: 0, name: "One", startSeconds: 0, durationSeconds: 60),
        ChapterInfo(id: 1, name: "Two", startSeconds: 60, durationSeconds: 60),
        ChapterInfo(id: 2, name: "Three", startSeconds: 120, durationSeconds: 60),
    ]

    /// Live has no duration, and clamping to it sent every jump to the start of the window.
    @Test func aJumpStaysInsideTheLiveWindow() {
        #expect(TransportMath.seekTarget(from: 500, by: -10, duration: 0, liveRange: 100...600) == 490)
        #expect(TransportMath.seekTarget(from: 595, by: 10, duration: 0, liveRange: 100...600) == 600)
        #expect(TransportMath.seekTarget(from: 5, by: -10, duration: 90, liveRange: nil) == 0)
        #expect(TransportMath.seekTarget(from: 85, by: 10, duration: 90, liveRange: nil) == 90)
    }

    @Test func frameLength() {
        #expect(TransportMath.frameSeconds(rate: 25) == 0.04)
        #expect(TransportMath.frameSeconds(rate: nil) == 1.0 / 24)
        #expect(TransportMath.frameSeconds(rate: 0) == 1.0 / 24)
    }

    @Test func chapterSteps() {
        #expect(TransportMath.chapter(chapters, stepping: true, from: 30)?.id == 1)
        #expect(TransportMath.chapter(chapters, stepping: true, from: 130) == nil)
        #expect(TransportMath.chapter(chapters, stepping: false, from: 90)?.id == 1)
        #expect(TransportMath.chapter(chapters, stepping: false, from: 61)?.id == 0)
        #expect(TransportMath.chapter(chapters, stepping: false, from: 1)?.id == 0)
        #expect(TransportMath.currentChapter(chapters, at: 59.9)?.id == 1)
        #expect(TransportMath.currentChapter(chapters, at: 59)?.id == 0)
    }

    @Test func marksLeaveOutTheStart() {
        #expect(TransportMath.chapterMarks(chapters, duration: 180) == [60.0 / 180, 120.0 / 180])
        #expect(TransportMath.chapterMarks(chapters, duration: 0).isEmpty)
    }
}

struct LanguageSettingTests {
    @Test func storedChoices() {
        #expect(LanguageSetting.preference(nil).isEmpty)
        #expect(LanguageSetting.preference("").isEmpty)
        #expect(LanguageSetting.preference("de") == ["de"])
        #expect(LanguageSetting.preference("system", systemLanguages: ["de-DE", "en-US", "en-GB"]) == ["de", "en"])
    }

    @Test func norwegianCoversBothTags() {
        #expect(LanguageSetting.preference("nb") == ["nb", "no"])
        #expect(LanguageSetting.preference("system", systemLanguages: ["nb-NO", "en"]) == ["nb", "no", "en"])
    }

    @Test func everyCodeHasAName() {
        let locale = Locale(identifier: "en_US")
        for code in LanguageSetting.codes { #expect(LanguageSetting.name(code, locale: locale) != code.uppercased(), "\(code)") }
    }
}

struct SubtitleFilesTests {
    @Test func findsFilesNamedAfterTheVideo() {
        let names = ["Film.srt", "Film.de.srt", "Film.en.forced.ass", "Film 2.srt", "Filmmusik.srt", "Film.nfo", "film.SUP"]
        #expect(SubtitleFiles.matches(for: "Film.mkv", in: names).sorted()
                == ["Film.de.srt", "Film.en.forced.ass", "Film.srt", "film.SUP"].sorted())
        #expect(SubtitleFiles.matches(for: "Film.mkv", in: ["Film.de.srt", "Film.srt"]).first == "Film.srt")
    }

    @Test func aVobSubPairOpensByItsIndex() {
        let names = ["Film.sub", "Film.idx"]
        #expect(SubtitleFiles.matches(for: "Film.mkv", in: names, pairs: true) == ["Film.idx"])
        #expect(SubtitleFiles.matches(for: "Film.mkv", in: names).isEmpty)
        #expect(SubtitleFiles.matches(for: "Film.mkv", in: ["Film.sub"]) == ["Film.sub"])
    }

    private func track(_ name: String) -> ExternalSubtitleTrack {
        SubtitleFiles.track(url: URL(fileURLWithPath: "/m/" + name), name: name, mediaName: "Film.mkv")
    }

    @Test func readsLanguageAndFlags() {
        #expect(track("Film.srt").language == nil)
        #expect(track("Film.de.srt").language == "de")
        #expect(track("Film.pt-BR.srt").language == "pt-br")
        #expect(track("Film.en.forced.ass").isForced)
        #expect(track("Film.en.sdh.srt").isHearingImpaired)
        #expect(track("Film.hi.srt").language == "hi")
        let both = track("Film.en.hi.srt")
        #expect(both.language == "en" && both.isHearingImpaired)
    }

    @Test func thePlainFileShowsByItself() {
        let tracks = [track("Film.de.srt"), track("Film.srt")]
        #expect(SubtitleFiles.automaticIndex(tracks, preferred: ["fr"]) == 1)
        #expect(SubtitleFiles.automaticIndex([track("Film.de.srt")], preferred: ["fr"]) == nil)
        #expect(SubtitleFiles.automaticIndex([track("Film.de.srt")], preferred: []) == 0)
        #expect(SubtitleFiles.automaticIndex([track("Film.de.forced.srt")], preferred: []) == nil)
    }
}

struct RecordingTextTests {
    @Test func theFileNameIsSafe() {
        let date = Date(timeIntervalSince1970: 0)
        let name = RecordingText.fileName(title: "../News: 24/7", date: date)
        #expect(!name.contains("/") && !name.contains(":") && !name.hasPrefix("."))
        #expect(name.hasSuffix(".ts"))
        #expect(RecordingText.fileName(title: " . ", date: date).hasPrefix("Live "))
    }

    @Test func aRefusedStartIsNotAnnouncedTwice() {
        #expect(RecordingText.notice(from: .idle, to: .failed(.notLive)) == nil)
        #expect(RecordingText.notice(from: .idle, to: .idle) == nil)
    }
}

struct SecondarySubtitleTests {
    private func info(_ id: Int, _ codec: String) -> TrackInfo {
        TrackInfo(id: id, name: "T\(id)", codec: codec, language: nil, isDefault: false)
    }

    @Test func onlyTextTracksCanBeTheSecondOne() {
        let tracks = [info(1, "subrip"), info(2, "hdmv_pgs_subtitle"), info(3, "ass"), info(4, "dvb_subtitle")]
        #expect(secondarySubtitleRows(tracks, selectedEngineIndex: nil, isActive: false).map(\.id) == [-1, 1, 3])
    }
}
