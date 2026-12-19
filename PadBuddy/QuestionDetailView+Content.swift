//
//  QuestionDetailView+Content.swift
//  coderpad
//

// swiftlint:disable file_length

import SwiftUI

nonisolated enum AIAssistSystemPromptLimit {
    static let maximumWords = 400

    static func wordCount(in prompt: String) -> Int {
        prompt.split(whereSeparator: \.isWhitespace).count
    }

    static func statusText(for prompt: String) -> String {
        let count = wordCount(in: prompt)
        if count > maximumWords {
            return String(localized: "\(count) words — \(count - maximumWords) over the \(maximumWords)-word limit",
                          table: "AIAssistPrompt")
        }
        return String(localized: "\(count) of \(maximumWords) words", table: "AIAssistPrompt")
    }
}

extension QuestionDetailView {
    var detailScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Divider()
                selectedPaneContent
            }
            .padding(.horizontal, detailHorizontalPadding)
            .padding(.top, detailTopPadding)
            .padding(.bottom, detailBottomPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Pinned above the scroll like pad detail's section navigator, so the
        // pane switch stays reachable after scrolling a long prompt instead of
        // scrolling away with the content it used to sit in.
        .safeAreaInset(edge: .top, spacing: 0) {
            paneSwitcher
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isCompactPhone || usesSpatialDetailBottomInset {
                Color.clear.frame(height: detailSafeAreaBottomInsetHeight)
            }
        }
    }

    /// Shares pad detail's pinned chip bar; here the chips bind `selection` and
    /// until explicitly asked for (it shouldn't sit visible during a screen share).
    /// screen until explicitly asked for (the latter shouldn't sit visible during a screen share).
    private var paneSwitcher: some View {
        DetailChipBar(items: QuestionDetailPane.allCases,
                      selection: selectedPane,
                      horizontalPadding: detailHorizontalPadding,
                      accessibilityLabel: "Question detail section") { pane in
            withAnimation(.snappy(duration: 0.18)) {
                selectedPane = pane
            }
        }
    }

    private var detailHorizontalPadding: CGFloat {
        #if os(iOS)
            horizontalSizeClass == .compact ? 16 : Spacing.paneH
        #else
            Spacing.paneH
        #endif
    }

    private var detailTopPadding: CGFloat {
        #if os(iOS)
            horizontalSizeClass == .compact ? 10 : Spacing.paneV
        #else
            Spacing.paneV
        #endif
    }

    private var detailBottomPadding: CGFloat {
        #if os(visionOS)
            Spacing.paneV + 96
        #else
            Spacing.paneV
        #endif
    }

    private var usesSpatialDetailBottomInset: Bool {
        #if os(visionOS)
            true
        #else
            false
        #endif
    }

    private var detailSafeAreaBottomInsetHeight: CGFloat {
        #if os(visionOS)
            96
        #else
            96
        #endif
    }

    @ViewBuilder
    var selectedPaneContent: some View {
        switch selectedPane {
        case .overview:
            overviewCard

        case .description:
            descriptionCard

        case .instructions:
            instructionsCard

        case .aiAssist:
            aiAssistPane

        case .materials:
            materialsPane

        case .variants:
            QuestionVariantsView(client: client, questionID: question.id)
                .id(QuestionVariantsScope(questionID: question.id, accountID: accountID,
                                          clientIdentity: client.taskIdentity))

        case .solution:
            solutionCard
        }
    }

    var aiAssistPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let preview = displayableAIAssistSystemPrompt {
                if preview.isTruncated {
                    QuestionPreviewNotice()
                } else {
                    aiAssistPromptWordLimitStatus(preview.text)
                }
                Text(verbatim: preview.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                aiAssistSystemPromptUnavailableView
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func aiAssistPromptWordLimitStatus(_ prompt: String) -> some View {
        let isOverLimit = AIAssistSystemPromptLimit.wordCount(in: prompt)
            > AIAssistSystemPromptLimit.maximumWords
        return Label {
            Text(verbatim: AIAssistSystemPromptLimit.statusText(for: prompt))
        } icon: {
            Image(systemName: isOverLimit ? "exclamationmark.triangle.fill" : "text.word.spacing")
        }
        .font(.caption.weight(isOverLimit ? .semibold : .regular))
        .foregroundStyle(isOverLimit ? Color.orange : Color.secondary)
        .accessibilityLabel(isOverLimit ? "System prompt exceeds word limit" : "System prompt word count")
        .accessibilityValue(Text(verbatim: AIAssistSystemPromptLimit.statusText(for: prompt)))
    }

    @ViewBuilder
    private var aiAssistSystemPromptUnavailableView: some View {
        #if os(visionOS)
            VStack(spacing: 10) {
                Image(systemName: "text.badge.xmark")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.78))
                Text("No Custom System Prompt")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.92))
                Text("This question does not add custom instructions to AI Assist.")
                    .font(.callout)
                    .foregroundStyle(Color.secondary.opacity(0.95))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 34)
        #else
            ContentUnavailableView(
                "No Custom System Prompt",
                systemImage: "text.badge.xmark",
                description: Text("This question does not add custom instructions to AI Assist.")
            )
            .frame(maxWidth: .infinity)
        #endif
    }

    private var displayableAIAssistSystemPrompt: QuestionContentPreview? {
        QuestionAIAssistPreview.make(question.aiAssistCustomSystemPrompt)
    }

    @ViewBuilder
    var materialsPane: some View {
        if hasMaterials {
            VStack(alignment: .leading, spacing: 18) {
                if !question.testCases.isEmpty {
                    testCasesCard
                    if !question.customFiles.isEmpty || question.customDatabase != nil || hasStarterCode {
                        Divider()
                    }
                }
                if !question.customFiles.isEmpty {
                    filesCard
                    if question.customDatabase != nil || hasStarterCode {
                        Divider()
                    }
                }
                if question.customDatabase != nil {
                    customDatabaseCard
                    if hasStarterCode {
                        Divider()
                    }
                }
                starterCodeCards
            }
        } else {
            starterCodeUnavailableView
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    /// A response without starter code does not establish whether template files
    /// exist in CoderPad. Describe only what this response supplied.
    var starterCodeUnavailableView: some View {
        ContentUnavailableView(
            "Starter code unavailable",
            systemImage: "exclamationmark.triangle",
            description: Text(
                "No starter code was returned for this question. Template files may still exist in CoderPad."
            )
        )
    }

    var hasMaterials: Bool {
        !question.testCases.isEmpty
            || !question.customFiles.isEmpty
            || question.customDatabase != nil
            || hasStarterCode
    }

    var hasStarterCode: Bool {
        hasProjectStarterFiles
            || question.contents?.isEmpty == false
            || (question.contentsForTestCases?.isEmpty == false && question.contentsForTestCases != question.contents)
    }

    var hasProjectStarterFiles: Bool {
        question.fileContents?.isEmpty == false
            || question.language.map { InterviewLanguage.projectIdentifiers.contains($0) } == true
    }

    var overviewCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if question.shared == true || question.testCasesEnabled == true || question.isDraft == true
                || question.publicTakeHomeSettingID != nil {
                headerChips
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) {
                    if hasMeta {
                        summaryGroup(title: "Properties", systemImage: "slider.horizontal.3") {
                            propertiesRows
                        }
                        questionActivity
                    } else {
                        propertiesRows
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    if hasMeta {
                        summaryGroup(title: "Properties", systemImage: "slider.horizontal.3") {
                            propertiesRows
                        }
                        Divider()
                        questionActivity
                    } else {
                        propertiesRows
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            headerIdentity
            QuestionDetailRefreshStatus(state: questionRefresh)
        }
    }

    var headerChips: some View {
        // Match pad detail's wrapping header badges so several question chips
        // reflow cleanly in a narrow detail pane instead of clipping at the edge.
        FlowLayout(spacing: 6, lineSpacing: 6) {
            headerChipContent
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.primary)
    }

    @ViewBuilder
    var headerChipContent: some View {
        if question.shared == true {
            Label("Shared", systemImage: "person.2")
        }
        if question.testCasesEnabled == true {
            Label("Test cases", systemImage: "checkmark.seal")
        }
        if question.isDraft == true {
            Chip(text: String(localized: "Draft"), systemImage: "doc.badge.ellipsis", tint: .orange)
        }
        if question.publicTakeHomeSettingID != nil {
            // The API exposes only the setting's ID, not the candidate-facing
            // public take-home URL (that link is created and copied inside
            // CoderPad's web app and isn't derivable from this ID). So we
            // surface the fact that a public link is configured, rather than
            // fabricating a URL that might not resolve.
            Label("Public link", systemImage: "globe")
                .help("This question has a public take-home link configured in CoderPad. "
                    + "Copy the link from CoderPad's web app to share it.")
                .accessibilityLabel("Public take-home link configured")
        }
    }

    var headerIdentity: some View {
        // The title is edited in place: it reads as the heading until you
        // hover or click in, and commits on Return or when focus leaves. The
        // command-aware editor also lets Question > Edit Question open the
        // same rename affordance without duplicating save logic.
        CommandEditableTitle(
            title: question.title,
            placeholder: "Untitled Question",
            isEditable: !isReadOnly,
            clampsWidth: isCompactPhone,
            font: detailTitleFont,
            scope: titleEditScope,
            editRequest: titleEditRequest
        ) { newTitle in await commitTitle(newTitle) }
    }

    var isCompactPhone: Bool {
        #if os(iOS)
            horizontalSizeClass == .compact
        #else
            false
        #endif
    }

    private var detailTitleFont: Font {
        isCompactPhone ? .title2.bold() : .title.bold()
    }

    /// Whether the question carries any of the facts the Details section shows, so an
    /// empty section (a bare header) is never rendered.
    var hasMeta: Bool {
        question.used != nil
            || question.createdAt != nil
            || question.updatedAt != nil
            || displayableText(question.authorName) != nil
            || displayableText(question.organizationName) != nil
            || !question.testCases.isEmpty
            || !question.customFiles.isEmpty
    }

    private var questionActivity: some View {
        DisclosureGroup {
            metaRows.padding(.top, 6)
        } label: {
            Label("Activity", systemImage: "clock")
                .font(.callout.weight(.medium))
        }
    }

    var metaRows: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
            if let author = displayableText(question.authorName) {
                inspectorRow(label: "Author", value: author)
            }
            if let organization = displayableText(question.organizationName) {
                inspectorRow(label: "Organization", value: organization)
            }
            if let used = question.used {
                inspectorRow(label: "Times used", value: "\(used)")
            }
            if !question.testCases.isEmpty {
                inspectorRow(label: "Test cases", value: "\(question.testCases.count)")
            }
            if !question.customFiles.isEmpty {
                inspectorRow(label: "Custom files", value: "\(question.customFiles.count)")
            }
            // The shared style rather than `formatted(date:time:)`, which builds a new
            // `Date.FormatStyle` for each call, on every render of this section (#2238).
            if let createdAt = question.createdAt {
                inspectorRow(label: "Created", value: createdAt.formatted(SharedDateStyles.longDate))
            }
            if let updatedAt = question.updatedAt {
                inspectorRow(label: "Updated", value: updatedAt.formatted(SharedDateStyles.longDate))
            }
        }
    }

    private func inspectorRow(label: LocalizedStringKey, value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .visionDetailSecondaryLabel()
            Text(value)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func displayableText(_ value: String?) -> String? {
        QuestionMetadataPresentation.label(value)
    }

    func summaryGroup(
        title: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, systemImage: systemImage)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            let instructions = question.candidateInstructions
            let canEdit = QuestionInstructionPreview.canEdit(instructions)
            if !canEdit {
                Text(String(localized: "These instructions exceed the inline editing limits.",
                            table: "QuestionInstructions"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if instructions.isEmpty {
                // #333: keep the section visible when there are no instructions
                // yet, so the first part can be added in place.
                let emptyKey = inlineDraftKey("instructions-0-\(InlineEditDrafts.contentToken(""))")
                InlineEditableText(text: "", placeholder: "Empty",
                                   label: "Candidate instructions",
                                   draftKey: emptyKey) {
                    await commitInstruction(at: 0, original: "", text: $0, basedOn: $1)
                }
            } else {
                // Each part is edited independently (#334): committing one part
                // resends the whole list with only that part's text changed.
                // Indices rather than `Array(enumerated())`, which materializes a
                // fresh array of tuples on every render of the card (#2236).
                ForEach(instructions.indices.prefix(QuestionInstructionPreview.maximumParts), id: \.self) { index in
                    instructionPartRow(index: index, item: instructions[index],
                                       total: instructions.count, canEdit: canEdit)
                }
                if instructions.count > QuestionInstructionPreview.maximumParts {
                    let omitted = instructions.count - QuestionInstructionPreview.maximumParts
                    Text(String(localized: "\(omitted) instruction parts omitted.", table: "QuestionInstructions"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $instructionNameEdit) { edit in
            InstructionNameEditor(edit: edit) { name in
                await commitInstructionName(edit: edit, name: name)
            }
        }
    }

    /// One candidate-instruction part. Extracted from `instructionsCard` so neither
    /// view's getter type-checks the whole nested ForEach at once and trips the
    /// 250ms budget (warnings-as-errors makes an overrun fatal).
    @ViewBuilder
    private func instructionPartRow(index: Int, item: CandidateInstruction,
                                    total: Int, canEdit: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // When a question has several instruction parts, label each so
            // they read as distinct sections rather than one run-on block.
            HStack {
                Text(verbatim: QuestionInstructionNames.title(item, index: index))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    instructionNameEdit = InstructionNameEdit(index: index, instruction: item, questionID: question.id,
                                                              accountID: accountID, clientIdentity: client.taskIdentity)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Rename instruction step")
                .help("Rename instruction step")
                .disabled(isReadOnly || !canEdit)
            }
            // Mirror the test-case "Hidden" badge: an instruction the
            // candidate doesn't see by default is meaningful review context.
            if !item.defaultVisible {
                Chip(text: String(localized: "Hidden by default"),
                     systemImage: "eye.slash", tint: .gray)
            }
            // The key carries a token of the part's mount-time text as well as its
            // index: instruction parts have no server ids, and an index-only key
            // could restore a stashed draft into a different part after a server
            // update inserts or reorders parts while the pane is unmounted (#1798).
            let preview = QuestionContentPreview(item.instructions, limit: QuestionInstructionPreview.maximumScalars)
            if canEdit {
                let token = InlineEditDrafts.contentToken(item.instructions)
                InlineEditableText(
                    text: item.instructions, placeholder: "Empty",
                    label: total > 1 ? "Part \(index + 1)" : "Candidate instructions",
                    draftKey: inlineDraftKey("instructions-\(index)-\(token)")
                ) {
                    await commitInstruction(at: index, original: item.instructions, text: $0, basedOn: $1)
                }
            } else {
                Text(preview.text).textSelection(.enabled)
                if preview.isTruncated {
                    QuestionPreviewNotice()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // A hairline between parts, like the Test Cases card, so multiple
        // instructions are visually separated instead of blurring together.
        if index != total - 1 {
            Divider()
        }
    }
}
