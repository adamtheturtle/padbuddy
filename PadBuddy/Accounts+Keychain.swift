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
    static let accountSyncKey = "accountSync.enabled"

    /// Device-only preference. Preserve the historical default for existing installations.
    static func accountSyncEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: accountSyncKey) as? Bool ?? true
    }

    /// A wall-clock revision stamp written alongside each accounts snapshot (locally
    /// and in iCloud Keychain), so reconciliation can tell which side is newer instead
    /// of letting a stale cloud copy unconditionally win (#768).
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

    /// Reconciles the existing local account blob with the user's iCloud Keychain copy
    /// before `AccountsStore` loads. A fresh device adopts the synced snapshot and a
    /// local-only install seeds iCloud Keychain once - but the cloud copy only replaces
    /// a differing local one when it actually decodes to usable accounts (#769) AND its
    /// revision stamp is newer (#768); otherwise the local snapshot wins and is pushed
    /// back up, so a malformed or stale synced blob can't wipe or revert local accounts.
    @MainActor
    static func reconcileSyncedAccounts() {
        guard !padBuddyUsesInMemoryAccounts, accountSyncEnabled() else { return }

        let local: Data?
        switch store.read(account: accountsAccount) {
        case let .value(data):
            guard decodesToUsableAccounts(data) else { return }

            local = data

        case .notFound:
            local = nil

        case .failure:
            return
        }
        reconcileSyncedAccounts(local: local)
    }

    @MainActor
    private static func reconcileSyncedAccounts(local: Data?) {
        let syncedSnapshot = readSyncedAccountsSnapshot()
        let synced = syncedSnapshot?.accounts
        guard synced.map({ $0.count <= maximumSyncedAccountBytes }) ?? true else {
            persistenceLogger.error("Ignoring oversized iCloud Keychain accounts snapshot.")
            return
        }

        switch (local, synced) {
        case (nil, nil):
            return

        case let (local?, nil):
            // A local-only install seeds iCloud Keychain once.
            mirrorAccountsToiCloudKeychain(local)

        case let (nil, synced?):
            // A fresh device adopts the synced snapshot - when it decodes (#769).
            guard decodesToUsableAccounts(synced) else {
                persistenceLogger.error("iCloud Keychain accounts blob does not decode; not adopting it.")
                return
            }

            write(synced, account: accountsAccount)
            // Normalize both copies after adoption. Preserve a valid cloud revision;
            // generate one when it is missing/corrupt so future conflict ordering is
            // never left ambiguous (#2853).
            mirrorAccountsToiCloudKeychain(
                synced,
                preservingRevision: syncedSnapshot?.revision
            )

        case let (local?, synced?):
            guard local != synced else { return }
            guard decodesToUsableAccounts(synced) else {
                // Malformed or schema-incompatible cloud bytes must never replace a
                // local snapshot: decoding them later yields [] and every local
                // account would disappear (#769). Keep local; leave the cloud item
                // for an app version that understands it.
                persistenceLogger.error("iCloud Keychain accounts blob does not decode; keeping the local snapshot.")
                return
            }

            let localRevision = revision(from: readData(account: accountsRevisionAccount))
            let cloudRevision = revision(from: syncedSnapshot?.revision)
            if shouldAdoptCloud(local: local, cloud: synced,
                                localRevision: localRevision, cloudRevision: cloudRevision) {
                write(synced, account: accountsAccount)
                if let cloudRevisionData = syncedSnapshot?.revision {
                    write(cloudRevisionData, account: accountsRevisionAccount)
                }
            } else {
                // The local snapshot wins by revision or deterministic tie-break and
                // refreshes the cloud copy instead of allowing replicas to diverge.
                mirrorAccountsToiCloudKeychain(local)
            }
        }
    }

    static func mirrorAccountsToiCloudKeychain(_ data: Data?, preservingRevision suppliedRevision: Data? = nil) {
        guard (data?.count ?? 0) <= maximumSyncedAccountBytes else { return }
        guard !padBuddyUsesInMemoryAccounts, accountSyncEnabled() else { return }
        guard let data else {
            deleteSynchronizable(account: syncedAccountsSnapshotAccount)
            deleteSynchronizable(account: accountsAccount)
            deleteSynchronizable(account: accountsRevisionAccount)
            delete(account: accountsRevisionAccount)
            return
        }

        // Stamp the snapshot's revision locally FIRST: if the iCloud writes below then
        // fail or lag, the local revision is newer than the stale cloud one and wins
        // the next launch's reconciliation (#768).
        let atomicRevision = readSynchronizableData(account: syncedAccountsSnapshotAccount)
            .flatMap(decodeSyncedAccountsSnapshot)?.revision
        let revision = normalizedRevisionData(suppliedRevision) ?? nextRevisionData([
            readData(account: accountsRevisionAccount),
            atomicRevision,
            readSynchronizableData(account: accountsRevisionAccount)
        ])
        write(revision, account: accountsRevisionAccount)
        if let snapshot = encodeSyncedAccountsSnapshot(accounts: data, revision: revision) {
            // This versioned item is authoritative for new app versions: payload and
            // ordering stamp land in one SecItem operation, so interruption cannot pair
            // new account bytes with an old revision (#2854). The legacy items below
            // remain as a compatibility mirror for older installed versions.
            writeSynchronizable(snapshot, account: syncedAccountsSnapshotAccount)
        }
        writeSynchronizable(data, account: accountsAccount)
        writeSynchronizable(revision, account: accountsRevisionAccount)
    }

    /// Whether `data` decodes to at least one usable account or a genuinely empty
    /// list. Malformed JSON, or a future schema whose every element fails the lenient
    /// per-element decode, is not usable (#769).
    @MainActor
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

    @MainActor
    private static func hasBoundedSyncedFields(_ account: Account) -> Bool {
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

    /// Newer revision wins. When equal revisions carry different bytes, choose the
    /// lexicographically larger blob so every device selects the same snapshot no
    /// matter which side happens to be called "local" (#2851).
    static func shouldAdoptCloud(local: Data, cloud: Data,
                                 localRevision: TimeInterval, cloudRevision: TimeInterval) -> Bool {
        if cloudRevision != localRevision {
            return cloudRevision > localRevision
        }
        return local.lexicographicallyPrecedes(cloud)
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

    private static func writeSynchronizable(_ data: Data, account: String) {
        guard !padBuddyUsesInMemoryAccounts else { return }

        let query = synchronizableQuery(account: account)
        let attrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            let addStatus = SecItemAdd(insert as CFDictionary, nil)
            // Through the same predicate as the update and delete branches:
            // `errSecMissingEntitlement` is legitimate on a Developer ID or ad-hoc build
            // that cannot carry the synchronizable-item entitlement, and this branch was
            // logging it as an error on every save (#2894, #4759).
            if synchronizableFailureRequiresLogging(addStatus) {
                persistenceLogger.error(
                    """
                    iCloud Keychain SecItemAdd failed for account \
                    '\(account, privacy: .public)' (OSStatus \(addStatus))
                    """
                )
            }
        } else if synchronizableFailureRequiresLogging(status) {
            persistenceLogger.error(
                "iCloud Keychain SecItemUpdate failed for account '\(account, privacy: .public)' (OSStatus \(status))"
            )
        }
    }

    private static func deleteSynchronizable(account: String) {
        guard !padBuddyUsesInMemoryAccounts else { return }

        let status = SecItemDelete(synchronizableQuery(account: account) as CFDictionary)
        guard synchronizableFailureRequiresLogging(status, permitsMissingItem: true) else { return }

        persistenceLogger.error(
            "iCloud Keychain SecItemDelete failed for account '\(account, privacy: .public)' (OSStatus \(status))"
        )
    }

    /// A Developer-ID or ad-hoc build can legitimately lack the entitlement needed
    /// for synchronizable items (`errSecMissingEntitlement`, -34018). The local
    /// Keychain write remains authoritative in that configuration, and reads already
    /// treat the cloud copy as unavailable, so emitting an error for every save is
    /// misleading (#2894). Other statuses still surface as genuine failures.
    static func synchronizableFailureRequiresLogging(
        _ status: OSStatus, permitsMissingItem: Bool = false
    ) -> Bool {
        if status == errSecSuccess || status == errSecMissingEntitlement {
            return false
        }
        if permitsMissingItem, status == errSecItemNotFound {
            return false
        }
        return true
    }
}
