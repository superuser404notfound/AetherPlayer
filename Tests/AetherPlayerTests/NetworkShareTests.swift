import Foundation
import Testing
@testable import AetherPlayer

struct SMBAddressTests {
    @Test func readsWhatPeopleType() {
        #expect(SMBServer.parseAddress("nas.local")?.host == "nas.local")
        #expect(SMBServer.parseAddress(" smb://nas/ ")?.host == "nas")
        #expect(SMBServer.parseAddress("10.0.0.5:1445")?.port == 1445)
        #expect(SMBServer.parseAddress("nas:70000") == nil)
        #expect(SMBServer.parseAddress("") == nil)
        #expect(SMBServer.parseAddress("http://nas") == nil)
    }

    /// The address ends up in the recents and in the log, so the password must not be in it.
    @Test func theAddressNamesTheAccountButNotThePassword() throws {
        let server = SMBServer(host: "nas", port: 1445, user: "WORK\\jo", password: "secret")
        let url = try #require(SMBAddress.url(server: server, share: "Movies", path: "Sci Fi/Film #1 100%?.mkv"))
        #expect(!url.absoluteString.contains("secret"))
        let parts = try #require(SMBAddress.parts(url))
        #expect(parts.share == "Movies" && parts.path == "Sci Fi/Film #1 100%?.mkv")
        #expect(SMBAddress.server(for: url, in: [SMBServer(host: "nas"), server])?.id == server.id)
        #expect(SMBAddress.server(for: url, in: [SMBServer(host: "nas")]) == nil)
        let again = try #require(URL(string: url.absoluteString))
        #expect(SMBAddress.parts(again)?.path == parts.path)
    }

    @Test func anIPv6ServerIsFoundAgain() throws {
        let parsed = try #require(SMBServer.parseAddress("[fd00::5]:1445"))
        let server = SMBServer(host: parsed.host, port: parsed.port)
        let url = try #require(SMBAddress.url(server: server, share: "Movies"))
        #expect(parsed.host == "fd00::5")
        #expect(SMBAddress.server(for: url, in: [server])?.id == server.id)
    }

    @Test func appendedNamesSurvive() throws {
        let root = try #require(SMBAddress.url(server: SMBServer(host: "nas"), share: "Movies"))
        let file = root.appending(path: "50% #1?.mkv")
        #expect(SMBAddress.parts(file)?.path == "50% #1?.mkv")
    }

    @Test func foldersComeFirst() {
        func entry(_ name: String, _ folder: Bool) -> SMBEntry {
            SMBEntry(url: URL(string: "smb://n/s")!.appending(path: name), name: name, isFolder: folder, size: nil)
        }
        #expect(SMBShareClient.sorted([entry("10.mkv", false), entry("2.mkv", false), entry("Z", true)]).map(\.name)
                == ["Z", "2.mkv", "10.mkv"])
    }
}

private final class MemoryStore: SecretStore, @unchecked Sendable {
    var data: [String: Data] = [:]
    var refuses = false
    var locked = false
    func data(for account: String) throws -> Data? {
        if locked { throw CocoaError(.fileReadNoPermission) }
        return data[account]
    }
    func set(_ value: Data?, for account: String) -> Bool {
        guard !refuses else { return false }
        data[account] = value
        return true
    }
}

@MainActor
struct SecretListTests {
    @Test func savesReplacesAndRemoves() {
        let store = MemoryStore()
        let list = SecretList<SMBServer>(account: "t", store: store)
        var server = SMBServer(host: "nas", password: "a")
        #expect(list.save(server))
        server.password = "b"
        #expect(list.save(server))
        #expect(SecretList<SMBServer>(account: "t", store: store).items.map(\.password) == ["b"])
        #expect(list.remove(id: server.id))
        #expect(store.data["t"] == nil)
    }

    /// Taken for empty, the next save would have replaced every saved server.
    @Test func anUnreadableListIsNotOverwritten() {
        let store = MemoryStore()
        #expect(SecretList<SMBServer>(account: "t", store: store).save(SMBServer(host: "old")))
        store.locked = true
        let list = SecretList<SMBServer>(account: "t", store: store)
        #expect(!list.save(SMBServer(host: "new")))
        store.locked = false
        #expect(!list.save(SMBServer(host: "new")))
        #expect(list.save(SMBServer(host: "new")))
        #expect(list.items.map(\.host) == ["old", "new"])
    }

    @Test func aRefusedSaveChangesNothing() {
        let store = MemoryStore()
        store.refuses = true
        let list = SecretList<SMBServer>(account: "t", store: store)
        #expect(!list.save(SMBServer(host: "nas")))
        #expect(list.items.isEmpty)
    }
}

@MainActor
struct ShareRecentsTests {
    @Test func aShareKeepsItsAddressAndPosition() throws {
        let store = RecentsStore(defaults: try #require(UserDefaults(suiteName: "ShareRecents-\(UUID().uuidString)")))
        let one = try #require(URL(string: "smb://a/Movies/Film.mkv")), other = try #require(URL(string: "smb://b/Movies/Film.mkv"))
        store.record(share: one, duration: 100)
        store.record(share: other, duration: 100)
        store.updatePosition(40, duration: 100, for: one)
        #expect(store.items.count == 2)
        #expect(store.position(for: one)?.position == 40)
        #expect(store.position(for: other)?.position == 0)
        #expect(store.items.first?.shareURL == other)
    }
}
