//
//  PadRow.swift
//  coderpad
//

import SwiftUI

/// The pad row's static title/metadata/date block — the bulk of the row's render
/// cost — memoized via `.equatable()` by ``PadRowHostableContent`` (#439). It holds no interaction
/// and no closures, so wrapping it in an `EquatableView` can't affect the row's
/// hit-testing or selection. `==` compares only the fields it renders.
private struct PadRowInfo: View, Equatable {
    let presentation: PadRowPresentation
    let account: RowAccount?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var expandsForDynamicType: Bool {
        #if os(iOS)
            dynamicTypeSize.isAccessibilitySize
        #else
            false
        #endif
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.presentation == rhs.presentation && lhs.account == rhs.account
    }

    var body: some View {
        #if DEBUG
            // `let _` is required inside a ViewBuilder (a bare `_ =` isn't a valid
            // builder expression), so silence redundant_discardable_let here.
            // swiftlint:disable:next redundant_discardable_let
            let _ = SelectionProfiler.memoizedTick()
        #endif
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(presentation.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.fastListRowPrimaryLabel)
                    .lineLimit(expandsForDynamicType ? 2 : 1)
                metadata
                Text(presentation.owner)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.fastListRowSecondaryLabel)
                    .lineLimit(expandsForDynamicType ? 2 : 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(presentation.accessibilityLabel)
        #if os(macOS)
            .accessibilityAddTraits(.isStaticText)
        #endif
    }

    @ViewBuilder
    private var metadata: some View {
        if expandsForDynamicType {
            VStack(alignment: .leading, spacing: 4) {
                metadataItems
            }
        } else {
            HStack(spacing: 8) {
                metadataItems
            }
            .lineLimit(1)
            .clipsMetadataOverflow()
        }
    }

    @ViewBuilder
    private var metadataItems: some View {
        #if os(macOS)
            if presentation.state == .active {
                HStack(spacing: 4) {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                    Text(presentation.state.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.fastListRowPrimaryLabel)
                }
                .fixedSize(horizontal: true, vertical: false)
            } else {
                StateBadge(state: presentation.state)
            }
        #else
            StateBadge(state: presentation.state)
        #endif
        if let account {
            AccountMetaLabel(account: account)
        }
        if let language = presentation.language {
            #if os(visionOS) || os(macOS)
                Text(language)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color.fastListRowSecondaryLabel)
            #else
                MetaLabel(text: language)
            #endif
        }
        if presentation.interviewType == .takeHome {
            InterviewType.takeHome.chip
        }
    }
}

private struct PadRowDateLabel: View {
    let updated: Date?

    var body: some View {
        Group {
            if let updated {
                let labels = RelativeDateLabel.labels(for: updated)
                Text(labels.relative)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.fastListRowPrimaryLabel)
                    .lineLimit(1)
                    .fixedSize()
                    .help("Updated \(labels.tooltip)")
                    .frame(minWidth: FastListRowMetrics.dateColumnWidth, alignment: .trailing)
            } else {
                Color.clear
                    .frame(width: FastListRowMetrics.dateColumnWidth)
            }
        }
        .layoutPriority(1)
        .allowsHitTesting(false)
    }
}

extension Pad {
    var displayListTitle: String {
        let title = ExternalText.singleLine(title, limit: 200)
        if !title.isEmpty {
            return title
        }
        let identifier = ExternalText.singleLine(id, limit: 64)
        return identifier.isEmpty ? String(localized: "Untitled pad") : identifier
    }
}

enum FastListRowMetrics {
    static let dateColumnWidth: CGFloat = 78

    /// Fixed hosted-row height for the AppKit `FastList` backend. Pad and question rows
    /// are fixed-format rows; giving AppKit one stable intrinsic height avoids per-row
    /// automatic height discovery as `NSTableView` recycles SwiftUI hosting cells during
    /// fast scrolls (#633).
    static let macHeight: CGFloat = 64
}

struct PadRowHostableContent: View {
    let pad: Pad
    /// The account this row belongs to, named on the row only in the merged list
    /// (`nil` in the per-account list). (#604)
    var rowAccount: RowAccount?
    var ownerDisplay: String
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if usesInlineAccountTintRail, let rowAccount {
                AccountTintRail(account: rowAccount)
            }
            PadRowInfo(
                presentation: PadRowPresentation(pad: pad, account: rowAccount, owner: ownerDisplay),
                account: rowAccount
            )
            .equatable()
            .allowsHitTesting(false)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .layoutPriority(0)

            if showsTrailingDate {
                PadRowDateLabel(updated: pad.informativeUpdatedAt)
            }
        }
        .padding(.vertical, 4)
        .rowTrailingInset(enabled: !usesInlineAccountTintRail)
        .fixedFastListRowHeight()
        .accountTintRailOverlay(rowAccount, enabled: !usesInlineAccountTintRail)
        .fastListRowInsets()
    }

    private var showsTrailingDate: Bool {
        #if os(visionOS)
            false
        #else
            true
        #endif
    }

    private var usesInlineAccountTintRail: Bool {
        #if os(iOS)
            horizontalSizeClass == .compact
        #else
            false
        #endif
    }
}
