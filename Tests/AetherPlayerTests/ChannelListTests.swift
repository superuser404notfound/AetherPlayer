import Foundation
import Testing
@testable import AetherPlayer

struct ChannelListTests {
    private let base = URL(string: "http://tuner.local/lists/all.m3u")!

    @Test func readsNamesGroupsAndLogos() {
        let text = """
        #EXTM3U url-tvg="http://x/epg.xml"
        #EXTINF:-1 tvg-id="1" tvg-logo="http://x/1.png" group-title="News, local",One HD
        http://x/1.ts
        #EXTINF:-1 tvg-name="Two",
        #EXTGRP:Sport
        2.ts
        """
        let channels = M3U.parse(text, base: base)
        #expect(channels.map(\.name) == ["One HD", "Two"])
        #expect(channels.map(\.group) == ["News, local", "Sport"])
        #expect(channels[0].logo?.absoluteString == "http://x/1.png")
        #expect(channels[1].url.absoluteString == "http://tuner.local/lists/2.ts")
        #expect(M3U.groups(channels) == ["News, local", "Sport"])
    }

    @Test func readsRequestHeadersAndKeepsThemWithTheirChannel() {
        let text = """
        #EXTM3U
        #EXTINF:-1,A
        #EXTVLCOPT:http-user-agent=Box/1.0
        http://x/a
        #EXTINF:-1,B
        http://x/b|Referer=http%3A%2F%2Fy%2F&User-Agent=Z
        #EXTINF:-1,C
        http://x/c
        """
        let channels = M3U.parse(text, base: base)
        #expect(channels[0].headers == ["User-Agent": "Box/1.0"])
        #expect(channels[1].headers == ["Referer": "http://y/", "User-Agent": "Z"])
        #expect(channels[1].url.absoluteString == "http://x/b")
        #expect(channels[2].headers.isEmpty)
    }

    /// A list from the network must not open files on this device.
    @Test func aRemoteListCannotNameLocalFiles() {
        let text = "#EXTM3U\n#EXTINF:-1,A\nfile:///etc/hosts\n#EXTINF:-1,B\nudp://1.2.3.4:5\n#EXTINF:-1,C\nhttp://x/c"
        #expect(M3U.parse(text, base: base).map(\.name) == ["C"])
    }

    @Test func survivesBOMAndWindowsLineEnds() {
        let channels = M3U.parse("\u{FEFF}#EXTM3U\r\n#EXTINF:-1,A\r\nhttp://x/a\r\n", base: base)
        #expect(channels.map(\.name) == ["A"])
        #expect(channels.first?.url.absoluteString == "http://x/a")
    }

    @Test func tellsAListFromAStream() {
        #expect(M3U.isHLS("#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\n"))
        #expect(!M3U.isHLS("#EXTM3U\n#EXTINF:-1,A\nhttp://x/a"))
        #expect(M3U.looksLikeList(URL(string: "http://x/list.m3u")!))
        #expect(M3U.looksLikeList(URL(string: "http://x/get.php?username=a&password=b&type=m3u_plus")!))
        #expect(!M3U.looksLikeList(URL(string: "http://x/live.m3u8")!))
    }

    /// Read as live, a film had no length, no resume point and no end.
    @Test func filmsInAListAreNotLive() {
        let text = "#EXTINF:-1,A\nhttp://x/1.ts\n#EXTINF:-1,B\nhttp://x/movie/u/p/2.mkv\n#EXTINF:5400,C\nhttp://x/3\n#EXTINF:-1,D\nhttp://x/4.m3u8"
        #expect(M3U.parse(text, base: base).map(\.isLive) == [true, false, false, true])
    }

    @Test func aPanelsOwnTagDoesNotMakeItAStream() {
        #expect(!M3U.isHLS("#EXTM3U\n#EXT-X-SESSION-DATA:DATA-ID=\"x\"\n#EXTINF:-1,A\nhttp://x/a"))
    }

    @Test func filters() {
        let channels = M3U.parse("#EXTINF:-1 group-title=\"N\",Café\nhttp://x/a\n#EXTINF:-1,Other\nhttp://x/b", base: base)
        #expect(M3U.filter(channels, group: "N", search: "").count == 1)
        #expect(M3U.filter(channels, group: nil, search: "cafe").map(\.name) == ["Café"])
    }

    @Test func aBigListParsesQuickly() {
        let text = (0..<50_000).map { "#EXTINF:-1 tvg-logo=\"http://x/\($0).png\" group-title=\"G\($0 % 90)\",Channel \($0)\nhttp://x/\($0)" }
            .joined(separator: "\n")
        let start = ContinuousClock.now
        #expect(M3U.parse(text, base: base).count == 50_000)
        #expect(ContinuousClock.now - start < .seconds(20))
    }
}
