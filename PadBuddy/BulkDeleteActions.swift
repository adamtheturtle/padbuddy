//
//  BulkDeleteActions.swift
//  coderpad
//
//  The pad bulk-delete flows. The question ones live in
//  BulkDeleteActions+Questions.swift, split to keep both files under the
//  file-length limit.
//

import SwiftUI

struct BulkDeleteState<Item> {
    private enum Phase {
        case idle
        case undo(PendingBulkDelete<Item>, Task<Void, Never>)
        case running(UUID, Task<Void, Never>, BulkDeleteProgress?)
        case stopping(UUID)
    }

    var confirmation: [Item]?
    private var phase = Phase.idle

    var canSchedule: Bool {
        switch phase {
        case .idle, .undo: true
        case .running, .stopping: false
        }
    }

    var pending: PendingBulkDelete<Item>? {
        if case let .undo(pending, _) = phase {
            return pending
        }
        return nil
    }

    var progress: BulkDeleteProgress? {
        if case let .running(_, _, progress) = phase {
            return progress
        }
        return nil
    }

    mutating func schedule(_ pending: PendingBulkDelete<Item>, task: Task<Void, Never>) {
        if case let .undo(_, existingTask) = phase {
            existingTask.cancel()
        }
        phase = .undo(pending, task)
    }

    mutating func commit(_ id: UUID) -> Bool {
        guard case let .undo(pending, task) = phase, pending.id == id else { return false }

        phase = .running(id, task, nil)
        return true
    }

    mutating func updateProgress(_ progress: BulkDeleteProgress, id: UUID) {
        guard case let .running(active, task, _) = phase, active == id else { return }

        phase = .running(active, task, progress)
    }

    mutating func finish(_ id: UUID) {
        switch phase {
        case let .undo(pending, _) where pending.id == id:
            phase = .idle
        case let .running(active, _, _) where active == id,
             let .stopping(active) where active == id:
            phase = .idle
        default:
            break
        }
    }

    /// Returns the items to reselect only when undo wins before the runner starts.
    mutating func cancel() -> [Item] {
        switch phase {
        case let .undo(pending, task):
            phase = .idle
            task.cancel()
            return pending.items

        case let .running(id, task, _):
            phase = .stopping(id)
            task.cancel()

        case .idle, .stopping:
            break
        }
        return []
    }
}

extension PadsView {
    var padsPendingBulkDelete: [Pad]? {
        get { bulkDeleteState.confirmation }
        nonmutating set { bulkDeleteState.confirmation = newValue }
    }

    var pendingBulkDeleteUndo: PendingBulkDelete<Pad>? {
        bulkDeleteState.pending
    }

    var bulkDeleteProgress: BulkDeleteProgress? {
        bulkDeleteState.progress
    }

    func scheduleBulkDelete(_ pads: [Pad]) {
        guard !pads.isEmpty, bulkDeleteState.canSchedule else { return }

        padsPendingBulkDelete = nil
        let items = BulkDeleteUndo.mergedItems(existing: pendingBulkDeleteUndo?.items ?? [], adding: pads)
        let summary = BulkDeleteUndo.summary(of: items.map(\.title))
        let pending = PendingBulkDelete(
            items: items,
            message: String(localized: "Deleting ^[\(items.count) pads](inflect: true): \(summary)")
        )
        // The doomed rows leave the list (see `filtered`) and the selection for the
        // grace period, so they can't be opened, edited, or re-selected while the
        // timer runs; Undo brings them straight back (#1262, #2348).
        selectedIDs.subtract(items.map(\.id))
        // The account this batch belongs to, snapshotted now. The grace period can
        // outlive an account change, and a batch scheduled under one account's
        // credentials must not fire through a key the user has since replaced or
        // revoked (#2344) — the merged flow has guarded this since #1258.
        let owningAccount = accounts.account(matching: client)
        let credentialsPreflight: @MainActor @Sendable () -> (any Error)? = {
            BulkDeleteUndo.credentialsError(owningAccount, in: accounts)
        }
        let task = Task { @MainActor in
            defer { bulkDeleteState.finish(pending.id) }
            do {
                try await BulkDeleteUndo.waitForGrace()
            } catch is CancellationError {
                return
            } catch {
                assertionFailure("Pad bulk-delete grace timer failed: \(error)")
                return
            }
            guard bulkDeleteState.commit(pending.id) else { return }
            guard credentialsPreflight() == nil else {
                deleteError = BulkDeleteUndo.credentialsChangedReport
                return
            }

            let outcome = await BulkDeleteRunner.run(
                items,
                title: \.title,
                preflight: credentialsPreflight,
                onProgress: { bulkDeleteState.updateProgress($0, id: pending.id) },
                delete: { await deletePad($0, account: owningAccount, preflight: credentialsPreflight) }
            )
            deleteError = BulkDeleteUndo.report(outcome, total: items.count, kind: .pads)
        }
        bulkDeleteState.schedule(pending, task: task)
    }

    private func deletePad(
        _ pad: Pad,
        account: Account?,
        preflight: @MainActor @Sendable () -> (any Error)?
    ) async -> (any Error)? {
        if let error = preflight() {
            return error
        }

        do {
            try await client.deletePad(id: pad.id)
            AppRouter.padDeleted(id: pad.id, account: account?.id, via: client)
            return nil
        } catch {
            return error
        }
    }

    func cancelBulkDelete() {
        selectedIDs.formUnion(bulkDeleteState.cancel().map(\.id))
    }

    @ViewBuilder
    var bulkDeleteUndoBanner: some View {
        if let pendingBulkDeleteUndo {
            BulkDeleteUndoBanner(message: pendingBulkDeleteUndo.message) { cancelBulkDelete() }
        } else if let bulkDeleteProgress {
            BulkDeleteProgressBanner(progress: bulkDeleteProgress) { cancelBulkDelete() }
        }
    }
}

extension MergedPadsView {
    /// Takes account-scoped rows rather than bare `Pad`s so each delete routes to
    /// its own row's account client, never a slug-matched guess (#758).
    func scheduleBulkDelete(_ rows: [AccountScoped<Account, Pad>]) {
        guard !rows.isEmpty, bulkDeleteState.canSchedule else { return }

        padsPendingBulkDelete = nil
        let items = BulkDeleteUndo.mergedItems(existing: pendingBulkDeleteUndo?.items ?? [], adding: rows)
        let summary = BulkDeleteUndo.summary(of: items.map(\.item.title))
        let pending = PendingBulkDelete(
            items: items,
            message: String(localized: "Deleting ^[\(items.count) pads](inflect: true): \(summary)")
        )
        // Doomed rows leave the list and selection for the grace period (#1262).
        selectedIDs.subtract(items.map(\.id))
        let task = Task { @MainActor in
            defer { bulkDeleteState.finish(pending.id) }
            do {
                try await BulkDeleteUndo.waitForGrace()
            } catch is CancellationError {
                return
            } catch {
                assertionFailure("Merged pad bulk-delete grace timer failed: \(error)")
                return
            }
            guard bulkDeleteState.commit(pending.id) else { return }

            let live = accounts
            let outcome = await BulkDeleteRunner.run(
                items,
                title: \.item.title,
                onProgress: { bulkDeleteState.updateProgress($0, id: pending.id) },
                delete: { row in
                    // The grace period can outlive an account change: a row whose
                    // account was removed or re-keyed meanwhile must not fire a
                    // destructive delete through credentials the user just revoked
                    // or replaced (#1258).
                    guard let current = live.accounts.first(where: { $0.id == row.account.id }),
                          !current.pointsAtDifferentBackend(than: row.account) else {
                        return BulkDeleteUndo.CredentialsChangedError.accountRemovedOrRekeyed
                    }

                    do {
                        let client = current.makeClient()
                        try await client.deletePad(id: row.item.id)
                        AppRouter.padDeleted(id: row.item.id, account: row.account.id, via: client)
                        return nil
                    } catch {
                        return error
                    }
                }
            )
            deleteError = BulkDeleteUndo.report(outcome, total: items.count, kind: .pads)
        }
        bulkDeleteState.schedule(pending, task: task)
    }

    func cancelBulkDelete() {
        selectedIDs.formUnion(bulkDeleteState.cancel().map(\.id))
    }

    @ViewBuilder
    var bulkDeleteUndoBanner: some View {
        if let pendingBulkDeleteUndo {
            BulkDeleteUndoBanner(message: pendingBulkDeleteUndo.message) { cancelBulkDelete() }
        } else if let bulkDeleteProgress {
            BulkDeleteProgressBanner(progress: bulkDeleteProgress) { cancelBulkDelete() }
        }
    }
}
