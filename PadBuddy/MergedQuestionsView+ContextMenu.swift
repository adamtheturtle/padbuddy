//
//  MergedQuestionsView+ContextMenu.swift
//  coderpad
//
//  The per-row right-click menu and drag payload for the combined questions list's
//  `NSTableView`-backed `FastList`. Split out of MergedQuestionsView+List.swift to
//  keep it under the line cap.
//

#if os(macOS)
    import AppKit
#endif
import FastList
import SwiftUI

extension MergedQuestionsView {
    /// The right-click menu for a combined-questions row, built as AppKit
    /// `MenuItem`s (the hosted content is hit-transparent, so a SwiftUI
    /// selection, Finder-style; otherwise it's the single-row menu. Actions needing the
    /// selection, Finder-style; otherwise it is the single-row menu. Actions needing the
    /// detail pane select the row first, then route through `AppNavigation`. (Share is
    /// reachable from the detail pane.)
    func questionTableMenuItems(_ row: MergedQuestionRow) -> [MenuItem] {
        if selectedRowIDs.count > 1, selectedRowIDs.contains(row.id) {
            let rows = selectedRowsInOrder
            return [
                .button(title: String(localized: "Copy \(rows.count) Question Links")) {
                    Clipboard.copy(rows
                        .map { $0.item.webURL(baseURL: $0.account.resolvedBaseURL).absoluteString }
                        .joined(separator: "\n"))
                },
                .separator,
                .button(title: String(localized: "Delete \(rows.count) Questions…"),
                        isEnabled: !isReadOnly,
                        role: .destructive) {
                    rowsPendingBulkDelete = rows
                }
            ]
        }
        return [
            .button(title: String(localized: "New Pad from Question"), isEnabled: !isReadOnly) {
                select(row)
                nav.createPadForQuestionID = .init(id: row.item.id, account: row.account.id)
            },
            .separator,
            .button(title: String(localized: "Copy Title")) { Clipboard.copy(row.item.displayTitle) },
            .button(title: String(localized: "Copy Question URL")) {
                Clipboard.copy(row.item.webURL(baseURL: row.account.resolvedBaseURL).absoluteString)
            },
            .button(title: String(localized: "Show Only \(row.account.name)")) {
                accountFilter = row.account.id
            },
            .separator,
            .button(title: String(localized: "Delete Question…"), isEnabled: !isReadOnly, role: .destructive) {
                select(row)
                nav.deleteQuestionID = .init(id: row.item.id, account: row.account.id)
            }
        ]
    }

    #if os(macOS)
        func questionPasteboardItem(_ row: MergedQuestionRow) -> NSPasteboardItem? {
            if selectedRowIDs.count > 1, selectedRowIDs.contains(row.id) {
                return multiLinkPasteboardItem(selectedRowsInOrder.map {
                    $0.item.webURL(baseURL: $0.account.resolvedBaseURL).absoluteString
                })
            }

            let url = row.item.webURL(baseURL: row.account.resolvedBaseURL)
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .URL)
            item.setString(url.absoluteString, forType: .string)
            return item
        }
    #endif
}
