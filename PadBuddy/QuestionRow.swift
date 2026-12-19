//
//  QuestionRow.swift
//  coderpad
//

import SwiftUI

/// Strings and badges the question row renders, precomputed when the list cache changes
/// rather than while `NSTableView` is recycling hosted SwiftUI cells during scroll.
struct QuestionRowPresentation: Hashable {
    let title: String
    let languageDisplayName: String?
    let interviewType: InterviewType
    let isDraft: Bool
    let accessibilityLabel: String

    init(question: Question, account: RowAccount?) {
        let boundedTitle = ExternalText.singleLine(question.title, limit: 200)
        title = boundedTitle.isEmpty ? "#\(question.id)" : boundedTitle
        languageDisplayName = question.language.flatMap { language in
            let bounded = ExternalText.singleLine(language, limit: 64)
            return bounded.isEmpty ? nil : bounded.coderPadLanguageDisplayName
        }
        interviewType = question.interviewType
        isDraft = question.isDraft == true
        var parts = [title]
        if let account {
            parts.append(ExternalText.singleLine(account.name, limit: 80))
        }
        if let languageDisplayName {
            parts.append(languageDisplayName)
        }
        if interviewType == .takeHome {
            parts.append(interviewType.label)
        }
        if isDraft {
            parts.append(String(localized: "Draft"))
        }
        accessibilityLabel = parts.joined(separator: ", ")
    }
}

/// The question row's static title/metadata/date block — the bulk of the row's
/// render cost — memoized via `.equatable()` by ``QuestionRowHostableContent`` (#439). It holds no
/// interaction and no closures, so wrapping it in an `EquatableView` can't affect the
/// row's hit-testing or selection. `==` compares only the fields it renders.
private struct QuestionRowAccent: View, Equatable {
    let presentation: QuestionRowPresentation

    var body: some View {
        Circle()
            .fill(tint.opacity(presentation.isDraft ? 0.24 : 0.18))
            .frame(width: 9, height: 9)
            .overlay {
                Circle().strokeBorder(tint.opacity(0.46), lineWidth: 1)
            }
            .padding(.top, 5)
            .accessibilityHidden(true)
    }

    private var tint: Color {
        if presentation.isDraft {
            return .orange
        }
        if presentation.interviewType == .takeHome {
            return .teal
        }
        return .accentColor
    }
}

private struct QuestionRowInfo: View, Equatable {
    let presentation: QuestionRowPresentation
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
            QuestionRowAccent(presentation: presentation)
            VStack(alignment: .leading, spacing: 5) {
                Text(presentation.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.fastListRowPrimaryLabel)
                    .lineLimit(expandsForDynamicType ? 2 : 1)
                metadata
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
        #if os(macOS) || os(visionOS)
            if let account {
                Text(account.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.fastListRowSecondaryLabel)
                    .lineLimit(1)
            }
            if let languageDisplayName = presentation.languageDisplayName {
                Text(languageDisplayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.fastListRowSecondaryLabel)
                    .lineLimit(1)
            }
            if presentation.interviewType == .takeHome {
                Text(InterviewType.takeHome.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.fastListRowSecondaryLabel)
                    .lineLimit(1)
            }
            if presentation.isDraft {
                Text("Draft")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.fastListRowSecondaryLabel)
                    .lineLimit(1)
            }
        #else
            if let account {
                AccountMetaLabel(account: account)
            }
            if let languageDisplayName = presentation.languageDisplayName {
                MetaLabel(text: languageDisplayName)
            }
            if presentation.interviewType == .takeHome {
                InterviewType.takeHome.chip
            }
            if presentation.isDraft {
                Chip(text: String(localized: "Draft"), systemImage: "doc.badge.ellipsis", tint: .orange)
            }
        #endif
    }
}

struct QuestionRowHostableContent: View {
    let question: Question
    /// Precomputed row strings/badges. The list cache supplies this on macOS hot paths;
    /// falling back keeps previews and incidental call sites correct.
    var presentation: QuestionRowPresentation?
    /// The account this row belongs to, named on the row only in the merged list
    /// (`nil` in the per-account list). (#604)
    var rowAccount: RowAccount?
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    var body: some View {
        let rowPresentation = presentation ?? QuestionRowPresentation(question: question, account: rowAccount)
        HStack(alignment: .center, spacing: 8) {
            if usesInlineAccountTintRail, let rowAccount {
                AccountTintRail(account: rowAccount)
            }
            QuestionRowInfo(presentation: rowPresentation, account: rowAccount)
                .equatable()
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
                .layoutPriority(0)

            if showsTrailingDateSlot {
                trailingDatePlaceholder
            }
        }
        .padding(.vertical, 4)
        .rowTrailingInset(enabled: !usesInlineAccountTintRail)
        .fixedFastListRowHeight()
        .accountTintRailOverlay(rowAccount, enabled: !usesInlineAccountTintRail)
        .fastListRowInsets()
    }

    private var trailingDatePlaceholder: some View {
        Color.clear
            .frame(width: FastListRowMetrics.dateColumnWidth)
            .layoutPriority(1)
            .allowsHitTesting(false)
    }

    private var showsTrailingDateSlot: Bool {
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
