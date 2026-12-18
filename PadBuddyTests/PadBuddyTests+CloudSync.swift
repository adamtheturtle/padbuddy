//
//  PadBuddyTests+CloudSync.swift
//  PadBuddyTests
//
//  Tests for the iCloud-sync foundation (#536): the stable cross-device account
//  identity and the pure merge helpers that move per-account collections between
//  their local (UUID-keyed) and cloud (sync-id-keyed) forms. The iCloud I/O itself
//  (`CloudSyncStore`) needs the entitlement + a second device, so it's verified
//  separately; the logic that decides what syncs is exercised here.
//

import Foundation
@testable import PadBuddy
import Testing

@Suite("iCloud sync foundation")
struct CloudSyncTests {
    @Test
    func `timestamp merge keeps the most recent open per pad across devices`() {
        let local = UUID()
        let identity = "host|jane@acme.com"
        let earlier = Date(timeIntervalSince1970: 1000)
        let later = Date(timeIntervalSince1970: 2000)

        let merged = CloudSyncMerge.mergeTimestamps(
            cloud: [identity: ["pad-1": later, "pad-2": earlier, "pad-3": later]],
            into: [local: ["pad-1": earlier, "pad-2": later]]
        ) { $0 == identity ? local : nil }

        // pad-1 advances to the newer cloud time, pad-2 keeps the newer local time, and
        // the cloud-only pad-3 is adopted — never an older time winning.
        #expect(merged[local] == ["pad-1": later, "pad-2": later, "pad-3": later])
    }

    @Test
    func `timestamp merge adopts cloud history for an account empty locally and ignores unknown accounts`() {
        let local = UUID()
        let identity = "host|jane@acme.com"
        let opened = Date(timeIntervalSince1970: 5000)

        let adopted = CloudSyncMerge.mergeTimestamps(
            cloud: [identity: ["pad-9": opened]],
            into: [:]
        ) { $0 == identity ? local : nil }
        #expect(adopted[local] == ["pad-9": opened])

        let unchanged = CloudSyncMerge.mergeTimestamps(
            cloud: ["host|other@acme.com": ["pad-7": opened]],
            into: [local: ["pad-1": opened]]
        ) { _ in nil }
        #expect(unchanged == [local: ["pad-1": opened]])
    }

    // MARK: app-global preference sync

    @Test
    func `preference value comparison drives convergence and treats absent as equal`() {
        // Equal values stop a push/pull, which is what makes the sync converge.
        #expect(PreferenceCloudSync.plistValuesEqual("dark", "dark"))
        #expect(PreferenceCloudSync.plistValuesEqual(30, 30))
        #expect(PreferenceCloudSync.plistValuesEqual(true, true))
        #expect(PreferenceCloudSync.plistValuesEqual(nil, nil))
        // Differences trigger a sync.
        #expect(!PreferenceCloudSync.plistValuesEqual("dark", "light"))
        #expect(!PreferenceCloudSync.plistValuesEqual(30, 60))
        #expect(!PreferenceCloudSync.plistValuesEqual("dark", nil))
        #expect(!PreferenceCloudSync.plistValuesEqual(nil, "dark"))
    }

    @Test
    func `sensitive preferences are excluded from sync`() {
        // A representative legacy credential preference must never sync; a representative
        // continuity preference must.
        #expect(!PreferenceCloudSync.syncedKeys.contains("coderPadAPIKey"))
        #expect(PreferenceCloudSync.syncedKeys.contains("general.appearance"))
    }

    @Test
    func `badge denial only disables the unchanged pulled scope`() {
        #expect(PreferenceCloudSync.shouldDisableBadgeScope(
            pulled: .allAccounts, current: .allAccounts, authorizationIsAvailable: false
        ))
        #expect(!PreferenceCloudSync.shouldDisableBadgeScope(
            pulled: .allAccounts, current: .currentAccount, authorizationIsAvailable: false
        ))
        #expect(!PreferenceCloudSync.shouldDisableBadgeScope(
            pulled: .allAccounts, current: .allAccounts, authorizationIsAvailable: true
        ))
    }

    @Test
    func `notification denial only disables the current request`() {
        #expect(PreferenceCloudSync.shouldDisableNotifications(
            requestedGeneration: 4, currentGeneration: 4,
            notificationsAreEnabled: true, authorizationIsAvailable: false
        ))
        #expect(!PreferenceCloudSync.shouldDisableNotifications(
            requestedGeneration: 4, currentGeneration: 5,
            notificationsAreEnabled: true, authorizationIsAvailable: false
        ))
        #expect(!PreferenceCloudSync.shouldDisableNotifications(
            requestedGeneration: 4, currentGeneration: 4,
            notificationsAreEnabled: false, authorizationIsAvailable: false
        ))
    }
}
