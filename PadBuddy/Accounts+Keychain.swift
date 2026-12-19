//
//  Accounts+Keychain.swift
//  coderpad
//
//  Keychain access for multi-account key storage.
//

import Foundation
import os
import Security

/// PadBuddy's credential store and optional iCloud mirror.
nonisolated enum Keychain {
    /// Shared coders for the accounts snapshot.
    ///
    /// The store's config closures allocated a fresh `JSONEncoder`/`JSONDecoder` on
    /// every save and load, and the iCloud mirror allocated another — all of which run
    /// again on each add, remove, rename, and current-account switch (#2446).
    /// `JSONEncoder`/`JSONDecoder` are value-semantic and stateless once configured,
    /// so one of each is safe to share.
    static let accountEncoder = JSONEncoder()
    static let accountDecoder = JSONDecoder()

    static let maximumSyncedAccountBytes = 1_048_576
    static let maximumSyncedAccounts = 256
    static let maximumSyncedRevisionBytes = 128

    private nonisolated enum SyncedAccountLimit: ArrayDecodingLimit {
        static let maximumElements = Keychain.maximumSyncedAccounts
    }

    static let service = "com.adamdangoor.padbuddy"
    static let accountsAccount = "accounts"
    // Read-only keys from versions through 0.5.0.
    static let accountsRevisionAccount = "accountsRevision"
    static let syncedAccountsSnapshotAccount = "accountsSnapshotV2"
    static let legacySingleKeyAccount = "apiKey"

    private static let store = KeychainStore(service: service, logger: persistenceLogger)

    static func readData(account: String) -> Data? {
        guard !padBuddyUsesInMemoryAccounts else { return nil }

        return store.readData(account: account)
    }

    static func write(_ data: Data, account: String) {
        guard !padBuddyUsesInMemoryAccounts else { return }

        store.write(data, account: account)
    }

    static func delete(account: String) {
        guard !padBuddyUsesInMemoryAccounts else { return }

        store.delete(account: account)
    }

    /// Whether the local accounts snapshot is *definitively absent*: the probe
    /// completed and reported `errSecItemNotFound`. Any other failure (locked,
    /// denied, interaction not allowed) means secure storage is unavailable —
    /// which must not be mistaken for "no accounts", or legacy migration and
    /// empty UI state would run over the user's real snapshot (#1157).
    static func accountsSnapshotIsDefinitivelyAbsent() -> Bool {
        guard !padBuddyUsesInMemoryAccounts else { return false }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountsAccount,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        if status != errSecSuccess, status != errSecItemNotFound {
            persistenceLogger.error(
                "Keychain accounts probe failed (OSStatus \(status)); treating storage as unavailable."
            )
        }
        return status == errSecItemNotFound
    }

    /// Whether `data` decodes to at least one usable account or a genuinely empty
    /// list. Malformed JSON, or a future schema whose every element fails the lenient
    /// per-element decode, is not usable (#769).
    static func decodesToUsableAccounts(_ data: Data) -> Bool {
        guard data.count <= maximumSyncedAccountBytes,
              let snapshot = try? JSONDecoder().decode(
                  BoundedDecodedArray<LenientElement<Account>, SyncedAccountLimit>.self, from: data
              ) else {
            return false
        }

        let accounts = snapshot.values.compactMap(\.value)
        guard accounts.count == snapshot.values.count,
              accounts.allSatisfy({ hasBoundedSyncedFields($0) && $0.isUsableSyncedCredential }) else { return false }

        return Set(accounts.map(\.id)).count == accounts.count
    }

    static func hasBoundedSyncedFields(_ account: Account) -> Bool {
        account.name.utf8.count <= 512 && account.apiKey.utf8.count <= 16384
            && account.userEmail.utf8.count <= 512 && (account.baseURL?.utf8.count ?? 0) <= 2048
            && (account.iconSymbol?.utf8.count ?? 0) <= 128 && (account.tintHex?.utf8.count ?? 0) <= 64
            && (account.screenApiKey?.utf8.count ?? 0) <= 16384
    }

    /// Advances a Lamport-style revision beyond every replica observed for this write.
    /// Existing timestamp revisions are ordinary numeric baselines, so upgrading never
    /// makes a new logical stamp look older than a previously shipped wall-clock stamp.
    static func nextRevisionData(_ candidates: [Data?]) -> Data {
        let baseline = candidates.map { revision(from: $0) }.max() ?? 0
        return Data(String(min(baseline + 1, maximumRevision)).utf8)
    }

    /// Revisions remain exact integers below this ceiling when stored as doubles.
    /// Saturating a corrupt or exhausted counter keeps comparisons deterministic, as
    /// `PreferenceCloudSync.maximumRevision` does for the preference replica.
    static let maximumRevision = 9_000_000_000_000_000.0

    /// Parses a revision stamp, treating a missing or unreadable one as 0 (older than
    /// any stamped snapshot) so pre-revision installs upgrade cleanly.
    ///
    /// `TimeInterval("inf")` and `TimeInterval("nan")` both parse, and neither was
    /// rejected here. An `inf` — or any value past the ceiling, where `$0 + 1 == $0`
    /// in a `Double` — made every later local write produce the same stamp, so
    /// `shouldAdoptCloud` could never rank a local edit above the poisoned cloud copy
    /// again. A `nan` was worse: `max()` and every comparison against it are false, so
    /// the ordering collapsed entirely (#4805).
    static func revision(from data: Data?) -> TimeInterval {
        guard let data, data.count <= maximumSyncedRevisionBytes,
              let text = String(bytes: data, encoding: .utf8),
              let value = TimeInterval(text), value.isFinite, value > 0 else { return 0 }

        return min(value, maximumRevision)
    }

    static func normalizedRevisionData(_ data: Data?) -> Data? {
        let value = revision(from: data)
        guard value > 0 else { return nil }

        return Data(String(value).utf8)
    }

    private static func synchronizableQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: true
        ]
    }

    static func readSynchronizableData(account: String) -> Data? {
        guard !padBuddyUsesInMemoryAccounts else { return nil }

        var query = synchronizableQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }

        return data
    }
}
