//
//  MacQuestionTable+Views.swift
//  coderpad
//
//  Split from MacQuestionTable.swift to keep it within the lint length limit:
//  the AppKit table/cell views and their helpers moved here.
//

#if os(macOS)
    import AppKit
    import FastList
    import SwiftUI

    final class MacQuestionTableView: NSTableView {
        var onReturn: (() -> Bool)?

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 36 || event.keyCode == 76, onReturn?() == true {
                return
            }

            super.keyDown(with: event)
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let point = convert(event.locationInWindow, from: nil)
            guard row(at: point) >= 0 else { return nil }

            return super.menu(for: event)
        }
    }

    final class MacQuestionCellView: NSTableCellView {
        private let railView = NSView()
        private let leadingGutterView = NSView()
        private let titleField = NSTextField(labelWithString: "")
        private let metadataField = NSTextField(labelWithString: "")
        private var railWidthConstraint: NSLayoutConstraint?
        private var textLeadingConstraint: NSLayoutConstraint?

        init(identifier: NSUserInterfaceItemIdentifier) {
            super.init(frame: .zero)
            self.identifier = identifier
            buildView()
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            nil
        }

        func configure(
            presentation: QuestionRowPresentation,
            account: RowAccount?

        ) {
            titleField.stringValue = presentation.title
            metadataField.stringValue = metadataText(presentation: presentation, account: account)

            let showsAccountRail = account != nil
            railView.isHidden = !showsAccountRail
            railWidthConstraint?.constant = showsAccountRail ? 4 : 0
            textLeadingConstraint?.constant = 10
            railView.layer?.backgroundColor = account.map { NSColor($0.tint).withAlphaComponent(0.75).cgColor }
            setAccessibilityLabel(presentation.accessibilityLabel)
        }

        private func buildView() {
            wantsLayer = true
            railView.wantsLayer = true
            railView.layer?.cornerRadius = 2
            railView.translatesAutoresizingMaskIntoConstraints = false
            leadingGutterView.translatesAutoresizingMaskIntoConstraints = false

            titleField.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            titleField.textColor = .labelColor
            metadataField.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            metadataField.textColor = .secondaryLabelColor
            for field in [titleField, metadataField] {
                field.lineBreakMode = .byTruncatingTail
                field.maximumNumberOfLines = 1
                field.translatesAutoresizingMaskIntoConstraints = false
                field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            }

            let textStack = NSStackView(views: [titleField, metadataField])
            textStack.orientation = .vertical
            textStack.alignment = .leading
            textStack.spacing = 2
            textStack.translatesAutoresizingMaskIntoConstraints = false
            textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
            textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            for view in [railView, leadingGutterView, textStack] {
                addSubview(view)
            }

            let trailingInset = FastListRowMetrics.dateColumnWidth + 32
            let railWidth = railView.widthAnchor.constraint(equalToConstant: 0)
            let textLeading = textStack.leadingAnchor
                .constraint(equalTo: leadingGutterView.trailingAnchor, constant: 10)
            railWidthConstraint = railWidth
            textLeadingConstraint = textLeading

            NSLayoutConstraint.activate([
                railView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
                railView.centerYAnchor.constraint(equalTo: centerYAnchor),
                railWidth,
                railView.heightAnchor.constraint(equalToConstant: 36),

                leadingGutterView.leadingAnchor.constraint(equalTo: railView.trailingAnchor),
                leadingGutterView.centerYAnchor.constraint(equalTo: centerYAnchor),
                leadingGutterView.widthAnchor.constraint(equalToConstant: 8),
                leadingGutterView.heightAnchor.constraint(equalToConstant: 8),

                textLeading,
                textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
                textStack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 10),
                textStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -10),
                textStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -trailingInset)

            ])
        }

        /// Resolved once rather than per cell: `metadataText` runs on every AppKit cell
        /// configuration, so a `String(localized:)` inside it meant a string-catalog
        /// lookup for every row that scrolled past (#2451).
        private static let draftLabel = String(localized: "Draft")

        private func metadataText(presentation: QuestionRowPresentation, account: RowAccount?) -> String {
            var parts: [String] = []
            if let account {
                parts.append(account.name)
            }
            if let language = presentation.languageDisplayName {
                parts.append(language)
            }
            if presentation.interviewType == .takeHome {
                parts.append(InterviewType.takeHome.label)
            }
            if presentation.isDraft {
                parts.append(Self.draftLabel)
            }
            return parts.joined(separator: " · ")
        }
    }

    final class MacQuestionMenuAction {
        let action: () -> Void

        init(_ action: @escaping () -> Void) {
            self.action = action
        }
    }

    extension NSUserInterfaceItemIdentifier {
        static let macQuestionCell = NSUserInterfaceItemIdentifier("MacQuestionCell")
        static let macQuestionColumn = NSUserInterfaceItemIdentifier("MacQuestionColumn")
    }
#endif
