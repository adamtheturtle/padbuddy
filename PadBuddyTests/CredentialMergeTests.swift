//
//  CredentialMergeTests.swift
//  PadBuddyTests
//

import Foundation
@testable import PadBuddy
import Testing

struct CredentialMergeTests {
    private let demo = Account(name: "Demo", apiKey: "example", isMock: true)
    private let account = Account(name: "Work", apiKey: "mock", userEmail: "a@example.org", screenApiKey: "test-scim")

    @Test func `initial sync unions accounts and excludes demo credentials`() throws {
        let second = Account(name: "Second", apiKey: "another-test")
        let merge = try CredentialMerge(local: [account, demo], remote: [second.id: .saved(second)],
                                        previous: [:], removals: [])
        #expect(merge.accounts == [account, demo, second])
        #expect(merge.writes == [account.id: .saved(account)])
        let data = try JSONEncoder().encode(merge.writes)
        #expect(try JSONDecoder().decode([UUID: CredentialRecord].self, from: data) == merge.writes)
        #expect(merge.receipts[second.id] == nil)
    }

    @Test func `token rotation propagates in either direction without changing device IDs`() throws {
        let deviceID = UUID()
        let local = Account(name: account.name, apiKey: account.apiKey, id: deviceID, userEmail: account.userEmail,
                            screenApiKey: account.screenApiKey)
        let linked = try CredentialMerge(local: [local], remote: [account.id: .saved(account)],
                                         previous: [:], removals: [])
        #expect(linked.accounts == [local])
        #expect(linked.writes.isEmpty)
        var newer = account
        newer.apiKey = "rotated"
        let incoming = try CredentialMerge(local: [local], remote: [newer.id: .saved(newer)],
                                           previous: linked.receipts, removals: [])
        #expect(incoming.accounts.first?.id == deviceID)
        #expect(incoming.accounts.first?.apiKey == newer.apiKey)
        let outgoing = try CredentialMerge(local: incoming.accounts, remote: [account.id: .saved(account)],
                                           previous: linked.receipts, removals: [])
        #expect(outgoing.writes == [account.id: .saved(newer)])
    }

    @Test func `a missing snapshot cannot delete credentials but an explicit removal can`() throws {
        let baseline = try [account.id: CredentialReceipt(account)]
        #expect(throws: CredentialSyncError.pending) {
            try CredentialMerge(local: [account], remote: [:], previous: baseline, removals: [])
        }
        let missing = try CredentialMerge(local: [], remote: [account.id: .saved(account)],
                                          previous: baseline, removals: [])
        #expect(missing.accounts == [account])
        let removed = try CredentialMerge(local: [], remote: [account.id: .saved(account)],
                                          previous: baseline, removals: [account.id])
        #expect(removed.writes == [account.id: .removed])
        let peer = try CredentialMerge(local: [account], remote: removed.writes, previous: baseline, removals: [])
        #expect(peer.accounts.isEmpty)
        #expect(peer.writes.isEmpty)
    }

    @Test func `concurrent edits and stale deletes fail closed`() throws {
        let baseline = try [account.id: CredentialReceipt(account)]
        var changed = account
        changed.apiKey = "local"
        var remote = account
        remote.apiKey = "remote"
        #expect(throws: CredentialConflict.self) {
            try CredentialMerge(local: [changed], remote: [remote.id: .saved(remote)],
                                previous: baseline, removals: [])
        }
        #expect(throws: CredentialConflict.self) {
            try CredentialMerge(local: [changed], remote: [account.id: .removed], previous: baseline, removals: [])
        }
        #expect(throws: CredentialConflict.self) {
            try CredentialMerge(local: [], remote: [remote.id: .saved(remote)],
                                previous: baseline, removals: [remote.id])
        }
    }

    @Test func `malformed remote accounts are never imported`() {
        let unsafe = Account(name: "Test", apiKey: "test", baseURL: "%%%")
        for bad in [unsafe, demo, Account(name: "Empty", apiKey: "")] {
            #expect(throws: CredentialSyncError.invalid) {
                try CredentialMerge(local: [], remote: [bad.id: .saved(bad)], previous: [:], removals: [])
            }
        }
    }

    @Test func `a server change cannot redirect Interview or Screen keys`() throws {
        let baseline = try [account.id: CredentialReceipt(account)]
        var altered = account
        altered.baseURL = "https://elsewhere.example"
        #expect(throws: CredentialSyncError.conflict) {
            try CredentialMerge(local: [account], remote: [altered.id: .saved(altered)],
                                previous: baseline, removals: [])
        }
        altered.apiKey = "different"
        altered.screenRegion = .europe
        #expect(throws: CredentialSyncError.conflict) {
            try CredentialMerge(local: [account], remote: [altered.id: .saved(altered)],
                                previous: baseline, removals: [])
        }
    }

    @Test func `offline edits require a choice bound to both versions`() throws {
        var mine = account
        var theirs = account
        mine.apiKey = "first"
        theirs.apiKey = "second"
        let baseline = try [account.id: CredentialReceipt(account)]
        let issue = try CredentialConflict(key: account.id, current: mine, incoming: theirs)
        let remote = [account.id: CredentialRecord.saved(theirs)]
        let localWins = try CredentialMerge(local: [mine], remote: remote, previous: baseline,
                                            removals: [], choices: [issue: .device])
        #expect(localWins.writes == [account.id: .saved(mine)])
        let remoteWins = try CredentialMerge(local: [mine], remote: remote, previous: baseline,
                                             removals: [], choices: [issue: .cloud])
        #expect(remoteWins.accounts == [theirs])
        #expect(remoteWins.receipts == baseline)
        #expect(remoteWins.writes.isEmpty)
        var newer = theirs
        newer.apiKey = "third"
        #expect(throws: CredentialConflict.self) {
            try CredentialMerge(local: [mine], remote: [account.id: .saved(newer)], previous: baseline,
                                removals: [], choices: [issue: .device])
        }
    }

    @Test func `deletion versus rotation can be resolved on either device`() throws {
        let baseline = try [account.id: CredentialReceipt(account)]
        var newer = account
        newer.apiKey = "updated"
        let restore = try CredentialConflict(key: account.id, current: nil, incoming: newer)
        let restored = try CredentialMerge(local: [], remote: [account.id: .saved(newer)], previous: baseline,
                                           removals: [account.id], choices: [restore: .cloud])
        #expect(restored.accounts == [newer])
        #expect(restored.completedRemovals == [account.id])
        let remove = try CredentialConflict(key: account.id, current: newer, incoming: nil)
        let removed = try CredentialMerge(local: [newer], remote: [account.id: .removed], previous: baseline,
                                          removals: [], choices: [remove: .cloud])
        #expect(removed.accounts.isEmpty)
        let kept = try CredentialMerge(local: [newer], remote: [account.id: .removed], previous: baseline,
                                       removals: [], choices: [remove: .device])
        #expect(kept.writes == [account.id: .saved(newer)])
    }

    @Test func `interrupted uploads replay only missing records and interrupted downloads retry`() throws {
        let second = Account(name: "Personal", apiKey: "another")
        let initial = try CredentialMerge(local: [account, second], remote: [:], previous: [:], removals: [])
        var cloud = try [account.id: #require(initial.writes[account.id])]
        let resumed = try CredentialMerge(local: [account, second], remote: cloud, previous: [:], removals: [])
        #expect(resumed.writes == [second.id: .saved(second)])
        cloud[second.id] = resumed.writes[second.id]
        let receiver = try CredentialMerge(local: [], remote: cloud, previous: [:], removals: [])
        #expect(receiver.receipts.isEmpty)
        let restarted = try CredentialMerge(local: [second], remote: cloud, previous: receiver.receipts, removals: [])
        #expect(restarted.accounts == [second, account])
        #expect(restarted.writes.isEmpty)
        #expect(restarted.receipts.count == 1)
    }

    @Test func `a second device must enroll and a missing marker blocks sync`() throws {
        var markers = [UUID: Data]()
        let first = UUID().uuidString
        let second = UUID().uuidString
        func verify(_ id: String, create: Bool) throws {
            try CredentialVault.verifyEnrollment(id, create: create) { key, enroll in
                if enroll {
                    markers[key] = Data([1])
                }
                return markers[key] ?? Data()
            }
        }
        try verify(first, create: true)
        try verify(first, create: false)
        #expect(throws: CredentialSyncError.unavailable) { try verify(second, create: false) }
        try verify(second, create: true)
        #expect(markers.count == 2)
        markers.removeAll()
        #expect(throws: CredentialSyncError.unavailable) { try verify(first, create: false) }
        #expect(throws: CredentialSyncError.invalid) { try verify("invalid", create: true) }
    }

    @Test func `migration preserves Screen credentials without undoing removals or newer edits`() throws {
        var older = account
        older.screenRegion = .europe
        let missing = Account(name: "Other", apiKey: "other")
        let removed = Account(name: "Removed", apiKey: "deleted")
        let snapshot = try Keychain.SyncedAccountsSnapshot(
            accounts: JSONEncoder().encode([older, missing, removed]), revision: Data("1".utf8)
        )
        let records: [UUID: CredentialRecord] = [removed.id: .removed, account.id: .saved(account)]
        let recovered = try CredentialVault.importing(snapshot, into: records, previous: [:])
        #expect(recovered[account.id] == .saved(account))
        #expect(recovered[removed.id] == .removed)
        #expect(recovered[missing.id] == .saved(missing))
        let previous = try [missing.id: CredentialReceipt(missing)]
        let delayed = try CredentialVault.importing(snapshot, into: [:], previous: previous)
        #expect(delayed[missing.id] == nil)
        #expect(delayed[older.id] == .saved(older))
        let bad = Keychain.SyncedAccountsSnapshot(accounts: Data("invalid".utf8), revision: Data("2".utf8))
        #expect(throws: CredentialSyncError.invalid) {
            try CredentialVault.importing(bad, into: records, previous: previous)
        }
    }
}
