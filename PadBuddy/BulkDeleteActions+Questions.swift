//
//  BulkDeleteActions+Questions.swift
//  coderpad
//
//  The question bulk-delete flows, split from BulkDeleteActions.swift to keep both
//  files under the file-length limit.
//

import SwiftUI

extension QuestionsView {
    func scheduleBulkDelete(_ questions: [Question]) {
        guard !questions.isEmpty, bulkDeleteState.canSchedule else { return }

        questionsPendingBulkDelete = nil
        let items = BulkDeleteUndo.mergedItems(existing: pendingBulkDeleteUndo?.items ?? [], adding: questions)
        let summary = BulkDeleteUndo.summary(of: items.map(\.displayTitle))
        let pending = PendingBulkDelete(
            items: items,
            message: String(localized: "Deleting ^[\(items.count) questions](inflect: true): \(summary)")
        )
        // Doomed rows leave the list and selection for the grace period (#1262).
        selectedQuestionIDs.subtract(items.map(\.id))
        // Capture the owning account snapshot now: the task can fire after an
        // account switch, and per-org question ids collide across accounts, so
        // both the deletes and the broadcast must stay bound to the account that
        // scheduled them (#1013, #1209, like #757).
        let owningAccount = accounts.account(matching: client)
        let task = Task { @MainActor in
            defer { bulkDeleteState.finish(pending.id) }
            do {
                try await BulkDeleteUndo.waitForGrace()
            } catch is CancellationError {
                return
            } catch {
                assertionFailure("Question bulk-delete grace timer failed: \(error)")
                return
            }
            guard bulkDeleteState.commit(pending.id) else { return }

            await bulkDelete(items, account: owningAccount, batchID: pending.id)
        }
        bulkDeleteState.schedule(pending, task: task)
    }

    func cancelBulkDelete() {
        selectedQuestionIDs.formUnion(bulkDeleteState.cancel().map(\.id))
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

extension MergedQuestionsView {
    func scheduleBulkDelete(_ rows: [MergedQuestionRow]) {
        guard !rows.isEmpty, bulkDeleteState.canSchedule else { return }

        rowsPendingBulkDelete = nil
        let items = BulkDeleteUndo.mergedItems(existing: pendingBulkDeleteUndo?.items ?? [], adding: rows)
        let summary = BulkDeleteUndo.summary(of: items.map(\.item.displayTitle))
        let pending = PendingBulkDelete(
            items: items,
            message: String(localized: "Deleting ^[\(items.count) questions](inflect: true): \(summary)")
        )
        // Doomed rows leave the list and selection for the grace period (#1262).
        selectedRowIDs.subtract(items.map(\.id))
        let task = Task { @MainActor in
            defer { bulkDeleteState.finish(pending.id) }
            do {
                try await BulkDeleteUndo.waitForGrace()
            } catch is CancellationError {
                return
            } catch {
                assertionFailure("Merged question bulk-delete grace timer failed: \(error)")
                return
            }
            guard bulkDeleteState.commit(pending.id) else { return }

            await bulkDelete(items, batchID: pending.id)
        }
        bulkDeleteState.schedule(pending, task: task)
    }

    func cancelBulkDelete() {
        selectedRowIDs.formUnion(bulkDeleteState.cancel().map(\.id))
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
