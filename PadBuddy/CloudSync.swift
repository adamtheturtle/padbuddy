import Foundation

// MARK: - Stable cross-device identity

extension AccountsStore {
    /// A `[UUID: String]` index of every account's cross-device sync id.
    ///
    /// The mirror closures resolved each account by scanning `accounts` for a
    /// matching id, once per account being mirrored — O(accounts²) on the save path,
    /// which several stores hit on every mutation (#2439). Empty sync ids (a draft
    /// with no key or owner yet) are omitted, so a lookup still yields nil for them.
    @MainActor
    var syncIDsByAccountID: [UUID: String] {
        syncIdentityIndex.syncIDsByAccountID
    }

    @MainActor
    var syncIdentityIndex: AccountSyncIdentityIndex {
        AccountSyncIdentityIndex(accounts: accounts)
    }
}

struct AccountSyncIdentityIndex {
    let syncIDsByAccountID: [UUID: String]
    let accountIDsBySyncID: [String: UUID]

    init(accounts: [Account]) {
        var forward: [UUID: String] = [:]
        var reverse: [String: UUID] = [:]
        for account in accounts {
            let identity = account.syncID
            guard !identity.isEmpty else { continue }
            guard reverse[identity] == nil else { continue }

            reverse[identity] = account.id
            forward[account.id] = identity
        }
        syncIDsByAccountID = forward
        accountIDsBySyncID = reverse
    }
}

extension Account {
    /// A stable identity that is identical across a user's devices, for keying
    /// iCloud-synced data (#536). The local ``id`` is a per-device random `UUID`, so
    /// it can't line up between Macs; the normalized endpoint and owner email do.
    /// The API key is deliberately only an eligibility check, not identity: rotating
    /// credentials must not strand the account's cloud state under the old key (#2141).
    /// Case-folded so trivial email differences don't fork the key.
    /// Empty for an in-progress draft with no owner email or key yet, which the sync
    /// layer skips.
    var syncID: String {
        let email = userEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !email.isEmpty else { return "" }

        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "" }

        // `syncEndpointID` reads `resolvedBaseURL`, which falls back to the hosted
        // default whenever the override is nil — including when it is present but
        // unparseable. `hasMalformedBaseURLOverride` exists to stop exactly that
        // substitution on the request path; without it here, a self-hosted account
        // whose Server URL is momentarily unparseable took on the hosted identity and
        // merged its cloud state with the user's genuine hosted account under the same
        // email (#4801).
        guard !hasMalformedBaseURLOverride else { return "" }

        return "\(syncEndpointID)|\(email)"
    }

    private var syncEndpointID: String {
        let url = resolvedBaseURL
        let scheme = url.scheme?.lowercased() ?? "https"
        let host = url.host?.lowercased() ?? ""
        let isDefaultPort = (scheme == "https" && url.port == 443)
            || (scheme == "http" && url.port == 80)
        let port = isDefaultPort ? "" : url.port.map { ":\($0)" } ?? ""
        let path = normalizedSyncPath(url.path)
        return "\(scheme)://\(host)\(port)\(path)"
    }

    /// Collapses a base-URL path to one canonical spelling. Repeated slashes are
    /// dropped, and `.`/`..` segments are resolved (#2142): `/api/../api` and `/api`
    /// address the same server, so leaving them distinct forked the account's cloud
    /// state into two identities that never converged. A `..` that would climb above
    /// the root is discarded, matching how a server resolves it.
    private func normalizedSyncPath(_ rawPath: String) -> String {
        var segments: [Substring] = []
        for segment in rawPath.split(separator: "/", omittingEmptySubsequences: true) {
            switch segment {
            case ".": continue

            case "..": if !segments.isEmpty {
                    segments.removeLast()
                }

            default: segments.append(segment)
            }
        }
        guard !segments.isEmpty else { return "" }

        return "/\(segments.joined(separator: "/"))"
    }
}

// MARK: - Deletion tombstones (#738, #723)

nonisolated enum CloudTombstones {
    /// How long a tombstone is kept before it's pruned. Any device that syncs
    /// within this window converges; after it, the entry is long gone from every
    /// mirror, so the tombstone no longer earns its storage.
    static let retention: TimeInterval = 60 * 60 * 24 * 60

    /// Produces a causally monotonic stamp after every value this device has
    /// observed. Once a remote mutation is merged, a later local undo/re-add always
    /// wins even when this device's wall clock is behind (#1081).
    static func nextTimestamp(observing timestamps: some Sequence<Date>, now: Date = Date()) -> Date {
        let bounded = timestamps.lazy.map { FutureTimestampPolicy.clamped($0, now: now) }
        guard let latest = bounded.max(), latest >= now else { return now }

        return latest.addingTimeInterval(0.001)
    }

    /// Each pad's most recent open date determines whether to keep it.
    /// An entry older than its tombstone is dropped; a newer one (the pad was
    /// opened again after the deletion) retires the tombstone.
    static func resolveTimestamps(
        entries: [String: Date],
        tombstones: [String: Date]
    ) -> (entries: [String: Date], tombstones: [String: Date]) {
        var liveTombstones = tombstones
        let kept = entries.filter { key, opened in
            guard let removedAt = tombstones[key] else { return true }

            // Prefer a reopen when coarse device clocks give both events the same timestamp.
            if opened >= removedAt {
                liveTombstones[key] = nil
                return true
            }
            return false
        }
        return (kept, liveTombstones)
    }

    static let maxTombstones = 500

    /// Tombstones worth keeping: recent enough to still matter, and bounded in number.
    ///
    /// A future-dated tombstone has a negative age, so an `age < retention` test kept
    /// it forever and a device with a bad clock could suppress an item permanently
    /// (#2149). Anything dated beyond a small tolerance into the future is treated as
    /// unusable and dropped. When still over the cap, the newest are kept: an old
    /// tombstone is the one most likely to have already converged everywhere.
    static func pruned(_ tombstones: [String: Date], now: Date = Date()) -> [String: Date] {
        let live = tombstones.filter { _, removedAt in
            let age = now.timeIntervalSince(removedAt)
            return age < retention && age > -futureTolerance
        }
        guard live.count > maxTombstones else { return live }

        return Dictionary(uniqueKeysWithValues: live
            .sorted { $0.value > $1.value }
            .prefix(maxTombstones)
            .map { ($0.key, $0.value) })
    }

    /// How far ahead of this device's clock a tombstone may be dated and still count.
    /// Devices disagree by seconds routinely; a tombstone dated further ahead than
    /// this came from a misconfigured clock (#2149).
    private static let futureTolerance: TimeInterval = 60 * 60
}
