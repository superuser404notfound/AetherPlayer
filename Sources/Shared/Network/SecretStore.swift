import Foundation
import Security

/// Small records that hold credentials: the saved network shares with their passwords, and the channel
/// lists, whose addresses usually carry an account. They live in the Keychain and nowhere else.
protocol SecretStore: Sendable {
    /// Nil when there is no such item. Throws when there may be one that could not be read.
    func data(for account: String) throws -> Data?
    @discardableResult func set(_ data: Data?, for account: String) -> Bool
}

struct KeychainStore: SecretStore {
    private let service = "de.superuser404.AetherPlayer"

    private func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    func data(for account: String) throws -> Data? {
        var query = query(account)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return result as? Data
    }

    func set(_ data: Data?, for account: String) -> Bool {
        guard let data else {
            let status = SecItemDelete(query(account) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = query(account)
        item[kSecValueData] = data
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// A list of records kept as one JSON item in a `SecretStore`. Read on first use, not at launch: the
/// Mac may ask for permission before it hands a Keychain item out.
@Observable
@MainActor
final class SecretList<Item: Codable & Identifiable & Sendable> {
    @ObservationIgnored private let store: any SecretStore
    @ObservationIgnored private let account: String
    @ObservationIgnored private var loaded = false
    /// The stored list is there and could not be read, so writing would replace it.
    @ObservationIgnored private var unreadable = false
    private var stored: [Item] = []

    init(account: String, store: any SecretStore = KeychainStore()) {
        self.account = account
        self.store = store
    }

    var items: [Item] {
        loadIfNeeded()
        return stored
    }

    /// Adds the item, or replaces the one with its id. False when the Keychain refused it.
    @discardableResult
    func save(_ item: Item) -> Bool {
        loadIfNeeded()
        var next = stored
        if let index = next.firstIndex(where: { $0.id == item.id }) { next[index] = item } else { next.append(item) }
        return write(next)
    }

    @discardableResult
    func remove(id: Item.ID) -> Bool {
        loadIfNeeded()
        return write(stored.filter { $0.id != id })
    }

    private func write(_ items: [Item]) -> Bool {
        if unreadable {
            // Access may have been granted since.
            loaded = false
            loadIfNeeded()
            return false
        }
        let data = items.isEmpty ? nil : try? JSONEncoder().encode(items)
        guard store.set(data, for: account) else { return false }
        stored = items
        return true
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        do {
            if let data = try store.data(for: account) { stored = try JSONDecoder().decode([Item].self, from: data) }
            unreadable = false
        } catch {
            unreadable = true
        }
    }
}
