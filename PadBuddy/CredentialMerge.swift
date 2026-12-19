//
//  CredentialMerge.swift
//  PadBuddy
//

import CryptoKit
import Foundation

/// Each synchronizable Keychain item holds one account or an explicit removal.
/// A missing, unavailable or undecodable item never means "remove this account".
nonisolated enum CredentialRecord: Codable, Equatable {
    case saved(Account)
    case removed
}

nonisolated enum CredentialSyncError: Error {
    case unavailable
    case invalid
    case conflict
    case pending
}

nonisolated struct CredentialReceipt: Codable, Equatable {
    let localID: UUID
    let digest: Data

    init(_ account: Account) throws {
        localID = account.id
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        digest = try Data(SHA256.hash(data: encoder.encode(account)))
    }
}

private extension Account {
    nonisolated func identified(by key: UUID) -> Account {
        Account(name: name, apiKey: apiKey, id: key, isMock: isMock, userEmail: userEmail,
                baseURL: baseURL, iconSymbol: iconSymbol, tintHex: tintHex,
                screenApiKey: screenApiKey, screenRegion: screenRegion)
    }

    nonisolated func validateForSync() throws {
        guard !isMock, isUsableSyncedCredential, Keychain.hasBoundedSyncedFields(self),
              !apiKey.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              screenApiKey?.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) != true
        else { throw CredentialSyncError.invalid }
    }
}

nonisolated struct CredentialConflict: Error, Hashable {
    let key: UUID
    let name: String
    let local: Data?
    let cloud: Data?

    init(key: UUID, current: Account?, incoming: Account?) throws {
        self.key = key
        name = current?.name ?? incoming?.name ?? key.uuidString
        local = try current.map(CredentialReceipt.init)?.digest
        cloud = try incoming.map(CredentialReceipt.init)?.digest
    }
}

nonisolated enum CredentialChoice: Sendable {
    case device
    case cloud
}

/// A three-way merge. Only a successful local save can advance the local receipt.
/// Conflicting edits on two devices must not silently replace a working credential.
nonisolated struct CredentialMerge: Sendable {
    private let choices: [CredentialConflict: CredentialChoice]
    private(set) var accounts: [Account]
    private(set) var writes: [UUID: CredentialRecord] = [:]
    private(set) var receipts: [UUID: CredentialReceipt]
    private(set) var completedRemovals: Set<UUID> = []

    init(
        local: [Account],
        remote: [UUID: CredentialRecord],
        previous: [UUID: CredentialReceipt],
        removals: Set<UUID>, choices: [CredentialConflict: CredentialChoice] = [:]
    ) throws {
        guard local.count <= 256, remote.count <= 1024,
              Set(local.map(\.id)).count == local.count,
              Set(previous.values.map(\.localID)).count == previous.count
        else { throw CredentialSyncError.invalid }

        self.choices = choices
        accounts = local
        receipts = previous
        var claimed = Set<UUID>()
        for key in remote.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let record = remote[key] else { continue }

            let localID = try resolve(key, record: record, local: local)
            guard claimed.insert(localID).inserted else { throw CredentialSyncError.conflict }

            let current = local.first { $0.id == localID }
            if current?.isMock == true {
                throw CredentialSyncError.conflict
            }
            try reconcile(key, record: record, localID: localID, current: current, removing: removals.contains(localID))
        }
        for account in local where !account.isMock && !claimed.contains(account.id) {
            guard !previous.values.contains(where: { $0.localID == account.id }),
                  remote[account.id] == nil else { throw CredentialSyncError.pending }

            try publish(account, key: account.id)
        }
        for id in removals.subtracting(claimed) {
            guard !previous.values.contains(where: { $0.localID == id }) else { throw CredentialSyncError.pending }

            completedRemovals.insert(id)
        }
        try validateResult()
    }

    private func resolve(_ key: UUID, record: CredentialRecord, local: [Account]) throws -> UUID {
        if case let .saved(account) = record {
            guard account.id == key else { throw CredentialSyncError.invalid }

            try account.validateForSync()
            if let linked = receipts[key] {
                return linked.localID
            }
            if local.contains(where: { $0.id == key }) {
                return key
            }
            // The same account may have been set up independently on both devices.
            if let match = local.first(where: {
                !$0.pointsAtDifferentBackend(than: account)
            }) {
                return match.id
            }
        }
        return receipts[key]?.localID ?? key
    }

    private func useDevice(_ key: UUID, _ current: Account?, _ incoming: Account?) throws -> Bool {
        let conflict = try CredentialConflict(key: key, current: current, incoming: incoming)
        guard let choice = choices[conflict] else { throw conflict }

        return choice == .device
    }

    private mutating func reconcile(
        _ key: UUID, record: CredentialRecord, localID: UUID, current: Account?, removing: Bool
    ) throws {
        let prior = receipts[key]
        switch record {
        case .removed:
            if let current {
                if try CredentialReceipt(current) != prior, try useDevice(key, current, nil) {
                    try publish(current, key: key)
                    return
                }

                accounts.removeAll { $0.id == localID }
            } else {
                receipts[key] = nil
                completedRemovals.insert(localID)
            }

        case let .saved(account):
            let incoming = account.identified(by: localID)
            if let current {
                try mergeExisting(current, incoming: incoming, key: key)
            } else if removing {
                if try CredentialReceipt(incoming) != prior, try !useDevice(key, nil, incoming) {
                    accounts.append(incoming)
                } else {
                    writes[key] = .removed
                    receipts[key] = nil
                }
                completedRemovals.insert(localID)
            } else {
                accounts.append(incoming)
            }
        }
    }

    private mutating func mergeExisting(_ current: Account, incoming: Account, key: UUID) throws {
        let local = try CredentialReceipt(current)
        let cloud = try CredentialReceipt(incoming)
        // Never redirect an existing credential to a different endpoint during sync.
        if (current.overrideServerIdentity != incoming.overrideServerIdentity && current.apiKey == incoming.apiKey)
            || (current.screenRegion != incoming.screenRegion && current.screenApiKey != nil
                && current.screenApiKey == incoming.screenApiKey) {
            throw CredentialSyncError.conflict
        }
        if local == cloud {
            receipts[key] = local
        } else if receipts[key] == cloud {
            try publish(current, key: key)
        } else if try receipts[key] == local || !useDevice(key, current, incoming) {
            guard let index = accounts.firstIndex(where: { $0.id == current.id }) else {
                throw CredentialSyncError.invalid
            }

            accounts[index] = incoming
        } else {
            try publish(current, key: key)
        }
    }

    private mutating func publish(_ account: Account, key: UUID) throws {
        try account.validateForSync()
        writes[key] = .saved(account.identified(by: key))
        receipts[key] = try CredentialReceipt(account)
    }

    private func validateResult() throws {
        guard accounts.count <= 256, Set(accounts.map(\.id)).count == accounts.count else {
            throw CredentialSyncError.invalid
        }

        for (index, account) in accounts.enumerated() where !account.isMock {
            guard !accounts.prefix(index).contains(where: {
                !account.pointsAtDifferentBackend(than: $0)
            }) else { throw CredentialSyncError.conflict }
        }
    }
}
