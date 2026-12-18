//
//  MergedPadsView+ContextMenu.swift
//  coderpad
//
//  The per-row right-click menu and drag payload for the combined pads list's
//  `NSTableView`-backed `FastList`. Split out of MergedPadsView+List.swift to keep
//  that file under the line-length cap.
//

#if os(macOS)
    import AppKit
#else
    import Foundation
#endif
import FastList

extension MergedPadsView {
    /// The right-click menu for a combined-pads row, built as AppKit `MenuItem`s
    /// (the hosted content is hit-transparent, so a SwiftUI `.contextMenu` can't be
    /// used). A multi-row selection acts on the whole selection, Finder-style;
    /// otherwise it's the single-row menu. (Share is reachable from the detail pane.)
    func padTableMenuItems(_ row: AccountScoped<Account, Pad>) -> [MenuItem] {
        if selectedIDs.count > 1, selectedIDs.contains(row.id) {
            let rows = selectedRowsInOrder
            return [
                .button(title: String(localized: "Copy \(rows.count) Pad Links")) {
                    let links = padCopyURLs(rows)
                    guard !links.isEmpty else { return }

                    Clipboard.copy(links.joined(separator: "\n"))
                },
                .separator,
                .button(title: String(localized: "Delete \(rows.count) Pads…"),
                        isEnabled: !isReadOnly,
                        role: .destructive) {
                    padsPendingBulkDelete = rows
                }
            ]
        }
        let copyURL = row.item.webURL(fallbackBase: row.account.resolvedBaseURL)
        return [
            .button(title: String(localized: "Open Pad")) {
                selectedIDs = [row.id]
                openPad(row)
            },
            .separator,
            .button(title: String(localized: "Copy Pad ID")) { Clipboard.copy(row.item.id) },
            .button(title: String(localized: "Copy Pad URL"), isEnabled: copyURL != nil) {
                guard let copyURL else { return }

                Clipboard.copy(copyURL.absoluteString)
            },
            .separator,
            .button(title: String(localized: "Show Only \(row.account.name)")) {
                accountFilter = row.account.id
            },
            .button(title: String(localized: "Show Pads from \(directory.display(row.item.ownerEmail))")) {
                ownerFilter = row.item.ownerEmail
            },
            .separator,
            .button(title: String(localized: "Delete…"), isEnabled: !isReadOnly, role: .destructive) {
                padPendingDelete = row
            }
        ]
    }

    func padCopyURLs(_ rows: [AccountScoped<Account, Pad>]) -> [String] {
        rows.compactMap { $0.item.webURL(fallbackBase: $0.account.resolvedBaseURL)?.absoluteString }
    }

    #if os(macOS)
        func padPasteboardItem(_ row: AccountScoped<Account, Pad>) -> NSPasteboardItem? {
            if selectedIDs.count > 1, selectedIDs.contains(row.id) {
                return multiLinkPasteboardItem(padCopyURLs(selectedRowsInOrder))
            }

            guard let url = row.item.webURL(fallbackBase: row.account.resolvedBaseURL) else { return nil }

            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .URL)
            item.setString(url.absoluteString, forType: .string)
            return item
        }
    #endif
}
