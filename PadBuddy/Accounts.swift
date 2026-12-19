//
//  Accounts.swift
//  coderpad
//
//  Multi-account key storage backed by the macOS Keychain.
//

import Foundation
import os

nonisolated let persistenceLogger = Logger(subsystem: "com.adamdangoor.padbuddy", category: "persistence")

/// True under the app's UI-testing launch (`-uiTesting`): the store seeds a single
/// in-memory demo account and skips all persistence. Read in a couple of places besides
/// the store (e.g. window sizing), so it's a shared global.
nonisolated let coderpadIsUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")

/// True when this process is the unit-test host (XCTest injected a test bundle into
/// the app). The app then renders a placeholder instead of the full UI and skips
/// launch side effects, so live account/cache loading can't race test execution -
/// a use-after-free in that race crashed the host a few seconds into every full
/// suite run, failing all in-flight tests (#978). UI tests are unaffected: the
/// tested app is a separate process with no XCTest configuration in its environment.
nonisolated let coderpadIsHostingUnitTests: Bool = {
    let environment = ProcessInfo.processInfo.environment
    return environment["XCTestConfigurationFilePath"] != nil
        || environment["XCTestBundlePath"] != nil
        || environment["XCTestSessionIdentifier"] != nil
}()

/// Both test hosts use ephemeral accounts and must never access real credentials.
nonisolated let padBuddyUsesInMemoryAccounts = coderpadIsUITesting || coderpadIsHostingUnitTests

/// The app's account store is the generic ``KeychainAccountStore`` (BuddyAppKit, #513)
/// specialised to ``Account``; the typealias + a `shared` accessor keep every call site
/// unchanged while the storage mechanics live in the shared package.
typealias AccountsStore = KeychainAccountStore<Account>

/// The single shared store, configured with the coderpad-specific keys and side-effects.
private let coderpadAccountStore = makeCoderpadStore()
typealias CoderPadAccount = Account

extension Account {
    var canSwitchTo: Bool {
        isMock || (!apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasMalformedBaseURLOverride)
    }
}

extension KeychainAccountStore where Account == CoderPadAccount {
    func switchToSavedAccount(_ id: UUID) {
        guard let account = accounts.first(where: { $0.id == id }), account.canSwitchTo else { return }

        showAllAccounts = false
        currentAccountID = id
    }

    static var shared: KeychainAccountStore<Account> {
        coderpadAccountStore
    }

    /// Preserved for the few non-store call sites (e.g. the UI-testing window sizing).
    static var isUITesting: Bool {
        coderpadIsUITesting
    }

    /// Atomically adds or updates an account only when no other saved account owns
    /// the same canonical key/server pair. Main-actor isolation prevents two editors
    /// from both passing the check before either publishes its write.
    @discardableResult
    func saveIfCredentialsUnique(_ account: Account) -> Bool {
        guard !accounts.contains(where: {
            $0.id != account.id && $0.hasSameBackendCredentials(as: account)
        }) else { return false }

        if accounts.contains(where: { $0.id == account.id }) {
            update(account)
        } else {
            add(account)
        }
        return true
    }

    /// Adds the demo account if it isn't present, then selects it. Demo accounts are
    /// app-specific sentinels, so this stays out of the generic store.
    func addDemoIfMissing() {
        if !accounts.contains(where: { $0.isMock && !$0.isBadKeyDemo }) {
            add(.demo())
        }
        if let demo = accounts.first(where: { $0.isMock && !$0.isBadKeyDemo }) {
            currentAccountID = demo.id
        }
    }

    /// The stored account whose credentials `client` was built from. Views handed a
    /// client directly (standalone pad windows, merged rows) can belong to a
    /// non-current account, so account-scoped reads and writes must resolve the
    /// owner from the client identity rather than assume the globally current
    /// account (#873, #986). Nil when no stored account matches byte-for-byte
    /// (e.g. mock clients).
    func account(matching client: CoderPadClient) -> Account? {
        accounts.first {
            $0.apiKey.trimmingCharacters(in: .whitespacesAndNewlines) == client.apiKey
                && $0.resolvedBaseURL == client.baseURL
        }
    }

    /// True when `client`'s credentials are still exactly what account `accountID`
    /// resolves to. Cache setters use this to reject results from loads that
    /// outlived an account removal or re-key (#754): a loader's client embeds the
    /// credentials it fetched with, so a removed account (no id) or a re-keyed one
    /// (different key/server) fails the comparison and the late result is dropped
    /// instead of resurrecting purged data.
    func isCurrentClient(_ client: CoderPadClient, for accountID: UUID) -> Bool {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return false }

        // A mock/demo client's identity is derived rather than stored, so it is still
        // validated by building the client it would produce — which the memo makes
        // cheap (#2111).
        guard !account.isMock else {
            let current = account.makeClient()
            return current.baseURL == client.baseURL && current.apiKey == client.apiKey
        }

        // A real account's client identity is exactly its trimmed key and resolved
        // server — the same comparison `account(matching:)` above makes. Going through
        // `makeClient()` to reach it meant building a memo recipe and hashing the key
        // and URL on every cache set, once per page of a paged streaming load (#2079).
        return client.baseURL == account.resolvedBaseURL
            && client.apiKey == account.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func addDemoBadKeyIfMissing() {
        if !accounts.contains(where: \.isBadKeyDemo) {
            add(.demoBadKey())
        }
        if let demo = accounts.first(where: \.isBadKeyDemo) {
            currentAccountID = demo.id
        }
    }
}

extension Account: StorableAccount {
    nonisolated var accountID: UUID {
        id
    }

    /// A changed API key or server points at a potentially different backend (even a
    /// different org), so the store invalidates this account's caches on update.
    /// Servers compare by canonical identity, not raw URL strings: a cosmetic edit
    /// (letter case, a trailing slash, an explicit default port) is the same
    /// backend and must not purge caches, widget data, and per-account
    /// UI state (#1156).
    nonisolated func pointsAtDifferentBackend(than other: Account) -> Bool {
        apiKey != other.apiKey || overrideServerIdentity != other.overrideServerIdentity
    }
}

/// Builds the PadBuddy store configuration: the `com.adamdangoor.padbuddy` Keychain
/// service and cache keys, the UI-testing seed, the legacy migration, and the
/// widget/cache side-effects the generic store fires.
@MainActor private func makeCoderpadStore() -> AccountsStore {
    var config = KeychainAccountStore<Account>.Config(
        keychain: KeychainStore(service: Keychain.service, logger: persistenceLogger),
        accountsKey: Keychain.accountsAccount,
        currentIDDefaultsKey: "currentAccountID",
        showAllAccountsDefaultsKey: "showAllAccounts",
        encode: { try? Keychain.accountEncoder.encode($0) },
        // Decode element-by-element so a single corrupt account is dropped rather
        // than failing the whole store.
        decode: {
            (try? Keychain.accountDecoder.decode([LenientElement<Account>].self, from: $0))?.compactMap(\.value) ?? []
        },
        inMemoryAccounts: padBuddyUsesInMemoryAccounts ? demoAccounts() : nil
    )
    config.migrateIfEmpty = {
        // Migrate only when the accounts snapshot is *definitively absent*: a
        // locked or denied Keychain also reads as "no accounts", and running
        // legacy migration then would seed empty/legacy state over the user's
        // real, temporarily unreadable snapshot (#1157).
        guard Keychain.accountsSnapshotIsDefinitivelyAbsent() else { return nil }

        return migrateLegacyAccounts()
    }
    config.onPersistenceResult = { succeeded in
        if succeeded {
            CredentialSync.shared.sync()
        }
    }
    config.onAccountsChanged = { accounts in
        // Keep the widget's configuration picker in step with adds, removes, and
        // renames. Takes the array directly — the Observation macro fires this during
        // the store's init, where reaching back into the singleton would deadlock.
        WidgetSync.syncAccounts(accounts)
        // Purge the client-keyed caches of any account that just vanished or
        // changed credentials (#718, #883, #884).
        ClientCacheTeardown.reconcile(accounts)
    }
    config.onCurrentChanged = { account in
        // Repaint the unconfigured Recent Pads widget for the newly selected account
        // from whatever pads are already cached.
        if let account {
            WidgetSync.refresh(pads: PadsCacheStore.shared.get(account.id),
                               account: account.id, isCurrent: true)
        } else {
            WidgetSync.clearCurrent()
        }
    }
    // Re-keying keeps the account alive, so only removal tombstones the widget snapshot.
    config.onRemoved = {
        CredentialSync.shared.removed($0)
        tearDownAccountData($0.id, syncID: $0.syncID, isRekey: false)
    }
    config.onRekeyed = { tearDownAccountData($0.id, syncID: $0.syncID, isRekey: true) }
    return AccountsStore(config: config)
}

@MainActor private func demoAccounts() -> [Account] {
    guard coderpadIsUITesting, !ProcessInfo.processInfo.arguments.contains("-uiTestingNoAccounts") else { return [] }

    return [.demo()]
}

/// One-time migration from the app's older single-key storage (a lone Keychain key,
/// then before that a UserDefaults key) into the multi-account store. Returns the
/// migrated account and clears the legacy storage, or nil when there's nothing to do.
@MainActor private func migrateLegacyAccounts() -> [Account]? {
    if let data = Keychain.readData(account: Keychain.legacySingleKeyAccount),
       let key = String(data: data, encoding: .utf8),
       !key.isEmpty {
        Keychain.delete(account: Keychain.legacySingleKeyAccount)
        return [Account(name: "Default", apiKey: key)]
    }
    if let legacy = UserDefaults.standard.string(forKey: "coderPadAPIKey"), !legacy.isEmpty {
        UserDefaults.standard.removeObject(forKey: "coderPadAPIKey")
        return [Account(name: "Default", apiKey: legacy)]
    }
    return nil
}

@MainActor private func tearDownAccountData(_ id: UUID, syncID: String?, isRekey: Bool) {
    clearAccountCaches(id, isRekey: isRekey)
    clearAccountPreferencesAndDrafts(id, syncID: syncID)
}

@MainActor private func clearAccountCaches(_ id: UUID, isRekey: Bool) {
    // ClientCacheTeardown retires reads by their old credential identity. A
    // delayed UUID-wide purge here could cancel replacement-credential reads.
    PadsCacheStore.shared.remove(id, isRekey: isRekey)
    QuestionsCacheStore.shared.remove(id)
    OrganizationCacheStore.shared.remove(id)
    // The on-disk org roster: every member's email address mapped to their display name.
    // `OrganizationCacheStore.remove` clears a different, in-memory cache, so the most
    // identity-heavy artefact the app writes used to survive account removal indefinitely
    // in Application Support (#4739).
    DirectoryCache.remove(account: id)
    QuotaCacheStore.shared.remove(id)
    SpotlightIndexer.removeAccount(id)
    CacheLoadDiagnostics.clear(account: id)
    AppRouter.forgetPadUpdates(account: id)
}

@MainActor private func clearAccountPreferencesAndDrafts(_ id: UUID, syncID: String?) {
    ScreenCampaignSelectionStore.removeSelection(for: id)
    FilterSuggestionPreferences.shared.removeDismissals(account: id)
    AccountHealthMonitor.shared.clearUnauthorized(id)
    PadOpenedStore.shared.remove(account: id, syncID: syncID)
    LiveFilterPersistence.shared.cancel(account: id)
    AccountScopedDefaults.purge(account: id)
    InlineEditDrafts.shared.removeAll(account: id)
    AccountEditDrafts.shared.clear(account: id)
}

/// Purges the client-keyed caches — cached organization members (and the API key
/// embedded in the cache key), any in-flight organization fetch, and every cached
/// pad detail, candidate code included — when an account disappears or changes
/// credentials. Those caches are keyed by server + API key, but the store's
/// remove/rekey hooks deliver only the account id, after the old value is already
/// gone. So this watches the accounts array itself, diffing each change against
/// the previous snapshot to recover the vanished credentials (#718, #883, #884, #719).
@MainActor
enum ClientCacheTeardown {
    struct Identity: Hashable {
        let baseURL: URL
        let apiKey: String
    }

    private static var lastKnown: [UUID: Identity] = [:]

    static func reconcile(_ accounts: [Account]) {
        var current: [UUID: Identity] = [:]
        for account in accounts {
            let client = account.makeClient()
            current[account.id] = Identity(baseURL: client.baseURL, apiKey: client.apiKey)
        }
        // The first call (during the store's init) sees an empty snapshot, so a
        // fresh launch purges nothing.
        for previous in identitiesToRetire(previous: lastKnown, current: current) {
            OrganizationCacheStore.shared.remove(baseURL: previous.baseURL, apiKey: previous.apiKey)
            PadDetailCacheStore.shared.remove(baseURL: previous.baseURL, apiKey: previous.apiKey)
            // A retired identity can never be claimed again, so its pad-mutation
            // revisions are dead weight from here on (#4546).
            AppRouter.forgetPadUpdates(
                clientIdentity: ClientTaskIdentity(apiKey: previous.apiKey, baseURL: previous.baseURL)
            )
            Task {
                await APIReadCoordinator.shared.remove(
                    baseURL: previous.baseURL, apiKey: previous.apiKey
                )
            }
        }
        // A live identity is cacheable even if it was retired earlier (the same
        // account re-added), so late-load protection can't block it forever (#1765).
        for identity in current.values {
            PadDetailCacheStore.shared.reinstate(baseURL: identity.baseURL, apiKey: identity.apiKey)
        }
        ClientMemo.retainOnly(Set(current.values))
        lastKnown = current
    }

    static func identitiesToRetire(
        previous: [UUID: Identity],
        current: [UUID: Identity]
    ) -> Set<Identity> {
        let live = Set(current.values)
        return Set(previous.compactMap { id, identity in
            current[id] != identity && !live.contains(identity) ? identity : nil
        })
    }
}

/// Purges every per-account UserDefaults key on account removal or re-key: live
/// filters, selected rows, scroll positions, and the last-open section all persist
/// under registered keys embedding the account UUID, and they carry org-specific
/// emails, team names, search text, and per-org item ids. Left behind, a re-keyed
/// UUID pointing at a different org re-applies the old org's state (#914).
nonisolated enum AccountScopedDefaults {
    private static let legacyGlobalSweepCompletedKey = "accountScopedDefaults.legacySweepCompleted"
    private static let legacySweepCompletedPrefix = "accountScopedDefaults.legacySweepCompleted."

    /// Which accounts this process has already swept.
    ///
    /// Held in memory rather than in UserDefaults. The marker exists to skip a repeat of
    /// the expensive full-dictionary scan, and a removed account is not purged again in a
    /// later launch — but as a defaults key it named the account UUID, so the function
    /// whose whole point is that nothing identifying the account survives removal left one
    /// permanent boolean per account ever configured (#4742).
    private static let sweptAccounts = OSAllocatedUnfairLock(initialState: Set<UUID>())

    static func purge(account: UUID, defaults: UserDefaults = .standard) {
        // One migration sweep per account catches keys written by older builds that
        // are absent from the registry below. A single global "completed" flag used
        // to skip the scan for every later account, so B's legacy keys survived after
        // A was removed (#4651).
        let sweepKey = legacySweepCompletedPrefix + account.uuidString
        let alreadySwept = sweptAccounts.withLock { $0.contains(account) }
            || defaults.bool(forKey: sweepKey)
        if !alreadySwept {
            for key in defaults.dictionaryRepresentation().keys where key.contains(account.uuidString) {
                defaults.removeObject(forKey: key)
            }
            sweptAccounts.withLock { _ = $0.insert(account) }
            defaults.removeObject(forKey: legacyGlobalSweepCompletedKey)
        }
        for key in keys(account: account) {
            defaults.removeObject(forKey: key)
        }
        // Merged Screen selection is one shared string (`accountUUID:campaignID`), so
        // it cannot live in the per-account key list (#4648).
        if let merged = defaults.string(forKey: "screen.selectedMergedCampaign.v1"),
           merged.hasPrefix("\(account.uuidString):") {
            defaults.removeObject(forKey: "screen.selectedMergedCampaign.v1")
        }
        // Removes a marker an older build persisted, so existing residue is cleaned up
        // too (#4742).
        defaults.removeObject(forKey: sweepKey)
    }

    private static func keys(account: UUID) -> [String] {
        let id = account.uuidString
        return [
            "pads.liveFilter.\(id)", "pads.selectedPad.\(id)", "pads.topRow.\(id)",
            "questions.liveFilter.\(id)", "questions.selectedQuestion.\(id)", "questions.topRow.\(id)",
            "selection.\(id).pad", "selection.\(id).question", "section.\(id)",
            // Creation drafts retain owner/team IDs and confidential prompt text (#4647).
            "creationDraft.v1.pad.\(id)", "creationDraft.v1.question.\(id)",
            // Screen campaign selection can collide across orgs after a re-key (#4648).
            "screen.selectedCampaign.v1.\(id)",
            // Organization custom date ranges are account-scoped analytics state (#4649).
            "organization.customRange.account.\(id).start",
            "organization.customRange.account.\(id).end",
            // Dismissed filter suggestions permanently hide chips after a re-key (#4650).
            "dismissedFilterSuggestions.v1.pads.\(id)",
            "dismissedFilterSuggestions.v1.questions.\(id)"
        ]
    }
}
