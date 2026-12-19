//
//  CredentialSync.swift
//  PadBuddy
//

import BuddyAppKit
import Foundation
import SwiftUI

/// One controller attached to the GUI store. MCP, previews and demo stores never attach.
@MainActor
@Observable
final class CredentialSync {
    static let shared = CredentialSync()
    private static let enrollmentKey = "accountSync.enrollment"
    private static let removalKey = "accountSync.pendingRemovalIDs"

    private weak var store: AccountsStore?
    private var enrollment = UserDefaults.standard.string(forKey: enrollmentKey)
    private var task: Task<CredentialMerge, any Error>?
    private var retry = false
    private var applying = false
    private var choices: [CredentialConflict: CredentialChoice] = [:]
    private(set) var conflict: CredentialConflict?
    private(set) var message = ""
    private var removals: Set<UUID> {
        get {
            Set((UserDefaults.standard.stringArray(forKey: Self.removalKey) ?? []).compactMap(UUID.init(uuidString:)))
        }
        set { UserDefaults.standard.set(newValue.map(\.uuidString), forKey: Self.removalKey) }
    }

    var enabled: Bool {
        enrollment != nil
    }

    var busy: Bool {
        task != nil
    }

    var attached: Bool {
        store != nil
    }

    func start(_ store: AccountsStore) {
        self.store = store
        sync()
    }

    func removed(_ account: Account) {
        guard attached, enabled, !applying, !account.isMock else { return }

        removals.insert(account.id)
    }

    func setEnabled(_ value: Bool) {
        guard !busy, attached else { return }

        if value {
            sync(enrolling: true)
        } else {
            choices = [:]
            conflict = nil
            enrollment = nil
            UserDefaults.standard.removeObject(forKey: Self.enrollmentKey)
            removals = []
            message = ""
        }
    }

    func resolve(_ issue: CredentialConflict, using choice: CredentialChoice) {
        guard issue == conflict, !busy else { return }

        choices[issue] = choice
        sync()
    }

    func sync(enrolling: Bool = false) {
        guard let store, enrolling || enabled else { return }
        guard !busy else { retry = true; return }
        guard store.readFailureStatus == nil, !store.persistenceFailed else {
            message = String(localized: "Resolve the local account storage error before syncing.")
            return
        }
        guard FileManager.default.ubiquityIdentityToken != nil else {
            message = String(localized: "Sign in to iCloud and enable Passwords & Keychain, then try again.")
            return
        }

        let registration = enrollment ?? UUID().uuidString
        let decisions = choices
        let snapshot = store.accounts
        let pending = removals
        message = String(localized: "Checking iCloud Keychain…")
        let work = Task.detached(priority: .userInitiated) {
            try CredentialVault.verifyEnrollment(registration, create: enrolling)
            return try CredentialVault.reconcile(accounts: snapshot, removals: pending, choices: decisions)
        }
        task = work
        Task {
            defer {
                task = nil
                if retry {
                    retry = false
                    sync()
                }
            }
            do {
                let result = try await work.value
                register(registration)
                conflict = nil
                choices = [:]
                guard store.accounts == snapshot else { retry = true; return }

                removals.subtract(result.completedRemovals)
                apply(result.accounts, to: store)
                message = String(localized: "Checked iCloud Keychain. Changes may take time to reach other devices.")
            } catch let issue as CredentialConflict {
                register(registration)
                conflict = issue
                message = String(localized: "Choose which version to keep on all devices.")
            } catch CredentialSyncError.conflict {
                message = String(localized: "Check for duplicate accounts on both devices and retry.")
            } catch CredentialSyncError.invalid {
                message = String(localized: "An account could not be verified. Check its name, server and credentials.")
            } catch {
                message = String(localized: "Sync failed. Check iCloud Keychain and local storage, then retry.")
            }
        }
    }

    private func register(_ registration: String) {
        guard enrollment == nil else { return }

        enrollment = registration
        UserDefaults.standard.set(registration, forKey: Self.enrollmentKey)
    }

    private func apply(_ accounts: [Account], to store: AccountsStore) {
        applying = true
        defer { applying = false }
        for old in store.accounts where !accounts.contains(where: { $0.id == old.id }) {
            store.remove(id: old.id)
        }
        for account in accounts {
            if let existing = store.accounts.first(where: { $0.id == account.id }) {
                if existing != account {
                    store.update(account)
                }
            } else {
                store.add(account)
            }
        }
    }
}

struct CredentialSyncSettings: View {
    private let sync = CredentialSync.shared
    @State private var confirming = false
    @State private var resolving: CredentialConflict?

    var body: some View {
        if sync.attached {
            Section {
                Toggle("Sync accounts with iCloud Keychain", isOn: Binding(
                    get: { sync.enabled },
                    set: {
                        if $0 {
                            confirming = true
                        } else {
                            sync.setEnabled(false)
                        }
                    }
                ))
                .confirmationDialog("Sync PadBuddy accounts?", isPresented: $confirming) {
                    Button("Enable Account Sync") { sync.setEnabled(true) }
                } message: {
                    Text("""
                    Share all saved accounts, Interview keys and Screen keys through iCloud Keychain.
                    Only enable this if your organization allows it. Deletions sync too.
                    """)
                }
                if sync.enabled {
                    Button("Sync Now") { sync.sync() }
                }
                if let issue = sync.conflict {
                    Text(verbatim: issue.name)
                    Button("Resolve Conflict") { resolving = issue }
                        .confirmationDialog("Apply this choice on all devices?", isPresented: Binding(
                            get: { resolving != nil }, set: {
                                if !$0 {
                                    resolving = nil
                                }
                            }
                        ), presenting: resolving) { pending in
                            if pending.local == nil {
                                Button("Delete Everywhere", role: .destructive) {
                                    sync.resolve(pending, using: .device)
                                }
                            } else {
                                Button("Keep This Device’s Copy") { sync.resolve(pending, using: .device) }
                            }
                            if pending.cloud == nil {
                                Button("Delete Everywhere", role: .destructive) { sync.resolve(pending, using: .cloud) }
                            } else {
                                Button("Keep iCloud Copy") { sync.resolve(pending, using: .cloud) }
                            }
                        } message: { pending in
                            Text(verbatim: pending.name)
                        }
                }
                if !sync.message.isEmpty {
                    Text(sync.message).foregroundStyle(.secondary)
                }
            } footer: {
                Text("""
                Enable on each device to sync on launch, on return and after account changes.
                Turning this off keeps existing copies on this device and in iCloud Keychain.
                """)
            }
            .disabled(sync.busy)
        }
    }
}
