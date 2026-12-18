//
//  PadBuddyTests+CloudTombstones.swift
//  PadBuddyTests
//
//  Tombstone resolution and pruning, split from PadBuddyTests+CloudSync.swift to
//  keep both files under the file-length limit.
//

import Foundation
@testable import PadBuddy
import Testing

@Suite("Tombstone pruning and re-add resolution (#2148, #2149, #2150)")
struct TombstonePruningTests {
    @Test func `a mutation advances beyond observed ordinary clock skew`() {
        let localNow = Date(timeIntervalSince1970: 100)
        let remoteFuture = localNow.addingTimeInterval(60)
        let stamp = CloudTombstones.nextTimestamp(observing: [remoteFuture], now: localNow)

        #expect(stamp > remoteFuture)
    }

    @Test func `a mutation uses wall time when it is already newest`() {
        let localNow = Date(timeIntervalSince1970: 10000)
        let stamp = CloudTombstones.nextTimestamp(
            observing: [Date(timeIntervalSince1970: 100)],
            now: localNow
        )

        #expect(stamp == localNow)
    }

    @Test
    func `a future-dated tombstone is discarded`() {
        // A bad clock could otherwise suppress an item permanently (#2149).
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let pruned = CloudTombstones.pruned(["a": now.addingTimeInterval(60 * 60 * 24)], now: now)
        #expect(pruned.isEmpty)
    }

    @Test
    func `small clock skew is tolerated`() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(CloudTombstones.pruned(["a": now.addingTimeInterval(30)], now: now).count == 1)
    }

    @Test
    func `expired tombstones are dropped and recent ones kept`() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let pruned = CloudTombstones.pruned([
            "old": now.addingTimeInterval(-CloudTombstones.retention - 1),
            "new": now.addingTimeInterval(-60)
        ], now: now)
        #expect(pruned.keys.sorted() == ["new"])
    }

    @Test
    func `tombstones are capped, keeping the newest`() {
        // Churn could otherwise build a KVS payload large enough to fail to sync (#2150).
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let many = Dictionary(uniqueKeysWithValues: (0 ..< (CloudTombstones.maxTombstones + 50)).map {
            ("k\($0)", now.addingTimeInterval(-Double($0)))
        })
        let pruned = CloudTombstones.pruned(many, now: now)
        #expect(pruned.count == CloudTombstones.maxTombstones)
        // Index 0 is the newest, so it must survive; the oldest must not.
        #expect(pruned["k0"] != nil)
        #expect(pruned["k\(CloudTombstones.maxTombstones + 49)"] == nil)
    }
}

@Suite("Preference revision stamps (#2152)")
struct PreferenceRevisionTests {
    @Test
    func `a double stamp reads back unchanged`() {
        #expect(PreferenceCloudSync.revision(1_700_000_000.5) == 1_700_000_000.5)
    }

    @Test
    func `an integer-backed stamp is not lost`() {
        // KVS can hand a whole-numbered stamp back as an integer, which `as? Double`
        // alone rejected — making a genuinely newer cloud write look older than every
        // local one and never be adopted (#2152).
        #expect(PreferenceCloudSync.revision(1_700_000_000) == 1_700_000_000)
        // As KVS actually hands them back: a plist round-trip, which is where the
        // integer-backed representation comes from.
        // swiftlint:disable:next legacy_objc_type
        let bridged = NSNumber(value: 1_700_000_000)
        #expect(PreferenceCloudSync.revision(bridged) == 1_700_000_000)
    }

    @Test
    func `a missing or non-numeric stamp counts as zero`() {
        #expect(PreferenceCloudSync.revision(nil) == 0)
        #expect(PreferenceCloudSync.revision("not a number") == 0)
    }

    @Test
    func `invalid and overflowing numeric stamps are normalized`() {
        #expect(PreferenceCloudSync.revision(Double.nan) == 0)
        #expect(PreferenceCloudSync.revision(Double.infinity) == 0)
        #expect(PreferenceCloudSync.revision(-Double.infinity) == 0)
        #expect(PreferenceCloudSync.revision(-1) == 0)
        #expect(PreferenceCloudSync.revision(Double.greatestFiniteMagnitude)
            == PreferenceCloudSync.maximumRevision)
    }
}
