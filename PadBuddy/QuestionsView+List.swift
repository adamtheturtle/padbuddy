//
//  QuestionsView+List.swift
//  coderpad
//

// swiftlint:disable file_length

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif
import FastList
import MacPullToRefresh
import os
import SwiftUI
import UniformTypeIdentifiers

extension QuestionsView {
    @ViewBuilder
    var sidebar: some View {
        #if os(iOS)
            if horizontalSizeClass == .compact {
                decoratedSidebar(compactSidebar)
            } else {
                decoratedSidebar(standardSidebar)
            }
        #else
            decoratedSidebar(standardSidebar)
        #endif
    }

    private var standardSidebar: some View {
        FilterableListView(
            isLoading: isLoading && !questions.isEmpty,
            isEmpty: questions.isEmpty && !isLoading,
            error: error,
            loadingMessage: "Refreshing questions…",
            onReload: { await reload() },
            errorView: { error, retry in APIErrorView(error: error, onRetry: retry, accountID: owningAccountID) },
            savedSearches: { EmptyView() },
            filters: { filterBar },
            list: { questionsList }
        )
    }

    #if os(iOS)
        private var compactSidebar: some View {
            List(selection: $selectedQuestionIDs) {
                compactFilterSection
                compactStateSection
                ForEach(sorted) { question in
                    compactQuestionRow(question)
                }
            }
            .listStyle(.plain)
            .refreshable { await reload(force: true) }
            .focusedSceneValue(\.focusedQuestion, selection)
            .focusedSceneValue(\.focusedQuestionAccountID, owningAccountID)
        }

        @ViewBuilder
        private var compactFilterSection: some View {
            if !questions.isEmpty || hasActiveFilters || !search.isEmpty {
                filterBar
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
            }
        }

        @ViewBuilder
        private var compactStateSection: some View {
            if questions.isEmpty, isLoading {
                ProgressView("Refreshing questions…")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowSeparator(.hidden)
            } else if let error, questions.isEmpty {
                APIErrorView(error: error, onRetry: { Task { await reload() } }, accountID: owningAccountID)
                    .listRowSeparator(.hidden)
            } else if questions.isEmpty {
                ContentUnavailableView {
                    Label("No Questions", systemImage: "questionmark.bubble")
                } description: {
                    Text("Questions in this account's bank will appear here.")
                }
                .listRowSeparator(.hidden)
            } else if sorted.isEmpty {
                ContentUnavailableView {
                    Label("No Matching Questions", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Try a different search or remove one or more filters.")
                } actions: {
                    Button("Clear Filters") { clearAllFilters() }
                }
                .listRowSeparator(.hidden)
            }
        }

        // swiftlint:disable:next function_body_length
        private func compactQuestionRow(_ question: Question) -> some View {
            QuestionRowHostableContent(
                question: question,
                presentation: listCache.rowPresentations[question.id],
                isFavorite: favoriteIDSet.contains(question.id),
                onToggleFavorite: { toggleFavorite(question) }
            )
            .accessibilityIdentifier("question-row-\(question.id)")
            .tag(question.id)
            .contentShape(Rectangle())
            .onTapGesture { selectedQuestionIDs = [question.id] }
            .swipeActions(edge: .leading) {
                Button {
                    toggleFavorite(question)
                } label: {
                    Label(favoriteIDSet.contains(question.id)
                        ? String(localized: "Unfavorite")
                        : String(localized: "Favorite"),
                        systemImage: favoriteIDSet.contains(question.id) ? "star.slash" : "star.fill")
                }
                .tint(.yellow)
            }
            .swipeActions(edge: .trailing) {
                if !isReadOnly {
                    Button(role: .destructive) {
                        selectedQuestionIDs = [question.id]
                        nav.deleteQuestionID = .init(id: question.id, account: owningAccountID)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }

                    Button {
                        selectedQuestionIDs = [question.id]
                        nav.createPadForQuestionID = .init(id: question.id, account: owningAccountID)
                    } label: {
                        Label("New Pad", systemImage: "plus.rectangle.on.rectangle")
                    }
                    .tint(newPadSwipeTint)
                }
            }
            .contextMenu {
                Button("New Pad from Question") {
                    selectedQuestionIDs = [question.id]
                    nav.createPadForQuestionID = .init(id: question.id, account: owningAccountID)
                }
                .disabled(isReadOnly)
                Button(favoriteIDSet.contains(question.id)
                    ? String(localized: "Remove from Favorites")
                    : String(localized: "Add to Favorites")) {
                        toggleFavorite(question)
                    }
                Divider()
                Button("Copy Title") { Clipboard.copy(question.displayTitle) }
                Button("Copy Question URL") {
                    Clipboard.copy(question.webURL(baseURL: client.baseURL).absoluteString)
                }
                Button("Show Questions from \(directory.display(question.ownerEmail))") {
                    ownerFilter = question.ownerEmail
                }
                if let lang = question.language, !lang.isEmpty {
                    Button("Show \(lang.coderPadLanguageDisplayName) Questions") {
                        languageFilter = lang.lowercased()
                    }
                }
                Divider()
                Button("Delete Question…", role: .destructive) {
                    selectedQuestionIDs = [question.id]
                    nav.deleteQuestionID = .init(id: question.id, account: owningAccountID)
                }
                .disabled(isReadOnly)
            }
        }
    #endif

    // swiftlint:disable:next function_body_length
    private func decoratedSidebar(_ content: some View) -> some View {
        content
            // Bubble the count up to the window toolbar (shown beneath the "Questions"
            // title) so the list length is legible at a glance.
            .reportsSectionCount(countSubtitle)
            // The search field itself lives on the `NavigationSplitView` in `MainSplit`
            // (trailing window toolbar, Finder-style); this column only owns the section
            // actions below.
            .safeAreaInset(edge: .bottom) {
                ReviewSheet(title: "Question Catalogue", icon: "books.vertical") {
                    CatalogueBrowser(client: client)
                }
                .id(client.taskIdentity)
                .padding(.vertical, 6)
            }
            .toolbar(id: "questions") {
                #if os(iOS)
                    ToolbarItem(id: "questions-actions", placement: .topBarTrailing) {
                        HStack(spacing: 8) {
                            Button { showCreate = true } label: {
                                Label("New Question", systemImage: "plus")
                            }
                            .help("Create a new question (⇧⌘N)")
                            .accessibilityLabel("New Question")
                            .disabled(client.apiKey.isEmpty || isReadOnly)

                            Menu {
                                Button {
                                    clearAllFilters()
                                } label: {
                                    Label("All Questions", systemImage: hasActiveFilters ? "tray" : "checkmark")
                                }

                                let defaults = DefaultSearch.questionDefaults(me: accounts.currentAccount?.userEmail)
                                ForEach(defaults) { item in
                                    Button {
                                        apply(item.search)
                                    } label: {
                                        Label(item.search.name,
                                              systemImage: isActiveSearch(item.search) ? "checkmark" : item.icon)
                                    }
                                }

                                Button {
                                    favoritesOnly = true
                                } label: {
                                    Label("Favorite Questions", systemImage: favoritesOnly ? "checkmark" : "star.fill")
                                }
                            } label: {
                                Label("Suggestions", systemImage: "line.3.horizontal.decrease.circle")
                            }
                            .help("Apply a suggested question filter")
                            .accessibilityLabel("Suggested question filters")

                            Menu {
                                QuestionSortMenuContent(sort: $sort)
                            } label: {
                                Label("Sort", systemImage: "arrow.up.arrow.down")
                            }
                            .help("Sort questions")
                            .accessibilityLabel("Sort questions")
                            .accessibilityValue(sort.accessibilityValue)
                        }
                    }
                #else
                    ToolbarItem(id: "reload", placement: .automatic) {
                        ReloadToolbarButton(isLoading: isLoading) { Task { await reload() } }
                    }
                    .defaultCustomization(.hidden)
                    // Grouped beside Reload at the list column's leading edge rather
                    // than floating at the trailing edge: a `.primaryAction` here shares the
                    // window's trailing region with the detail pane's actions, so selecting
                    // a question would shove this button leftward. Anchoring it left keeps it put.
                    // (#337 tried `.navigation` to reclaim the collapsed-sidebar inset, but
                    // that anchors the cluster left of the title — reverted.)
                    ToolbarItem(id: "new-question", placement: .automatic) {
                        Button { showCreate = true } label: {
                            Label("New Question", systemImage: "plus")
                        }
                        .help("Create a new question (⇧⌘N)")
                        .accessibilityLabel("New Question")
                        .disabled(client.apiKey.isEmpty || isReadOnly)
                    }
                    ToolbarItem(id: "sort", placement: .automatic) {
                        Menu {
                            QuestionSortMenuContent(sort: $sort)
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }
                        .help("Sort questions")
                        .accessibilityLabel("Sort questions")
                        .accessibilityValue(sort.accessibilityValue)
                    }
                #endif
            }
    }

    /// The "New Pad" swipe action's tint. macOS uses the AppKit control-accent colour
    /// (unchanged from before); iOS, which has no `controlAccentColor`, uses SwiftUI's
    /// accent colour, which resolves to the same system accent.
    private var newPadSwipeTint: Color {
        #if os(macOS)
            Color.platformAccent
        #else
            Color.accentColor
        #endif
    }

    private var questionsList: some View {
        #if os(macOS)
            MacQuestionTable(
                items: sorted,
                selection: $selectedQuestionIDs,
                reloadID: questionListReloadID,
                scrollToID: pendingScrollToID,
                onScrolledToID: { pendingScrollToID = nil },
                presentation: { question in
                    listCache.rowPresentations[question.id] ?? QuestionRowPresentation(question: question, account: nil)
                },
                rowAccount: { _ in nil },
                isFavorite: { favoriteIDSet.contains($0.id) },
                toggleFavorite: { toggleFavorite($0) },
                onDoubleClick: { openQuestionWindow($0) },
                onReturn: { openQuestionWindow($0) },
                leadingActions: { question in
                    let starred = favoriteIDSet.contains(question.id)
                    return [SwipeAction(
                        title: starred ? String(localized: "Unfavorite") : String(localized: "Favorite"),
                        tint: Color(platformColor: .systemYellow),
                        systemImage: starred ? "star.slash" : "star.fill"
                    ) { toggleFavorite(question) }]
                },
                trailingActions: { question in
                    guard !isReadOnly else { return [] }

                    return [
                        SwipeAction(title: String(localized: "Delete"), role: .destructive,
                                    systemImage: "trash") {
                            selectedQuestionIDs = [question.id]
                            nav.deleteQuestionID = .init(id: question.id, account: owningAccountID)
                        },
                        SwipeAction(title: String(localized: "New Pad"), tint: newPadSwipeTint,
                                    systemImage: "plus.rectangle.on.rectangle") {
                            selectedQuestionIDs = [question.id]
                            nav.createPadForQuestionID = .init(id: question.id, account: owningAccountID)
                        }
                    ]
                },
                pasteboardItem: { questionPasteboardItem($0) },
                menuItems: { questionTableMenuItems($0) },
                onTopRowChange: { scheduleTopRowPersistence($0) },
                onDragSessionBegan: FavoriteDragLifecycle.onBegan(in: windowScope),
                onDragSessionEnded: FavoriteDragLifecycle.onEnded(in: windowScope)
            )
            .overlay {
                if sorted.isEmpty, !questions.isEmpty {
                    ContentUnavailableView {
                        Label("No Matching Questions", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Try a different search or remove one or more filters.")
                    } actions: {
                        Button("Clear Filters") { clearAllFilters() }
                    }
                }
            }
            .focusedSceneValue(\.focusedQuestion, selection)
            .focusedSceneValue(\.focusedQuestionAccountID, owningAccountID)
            .onCopyCommand(perform: copyLinkCommand(hasSelection: !selectedQuestionIDs.isEmpty) {
                selectedQuestionURLsInOrder.joined(separator: "\n")
            })
            .macPullToRefresh { await reload(force: true) }
        #else
            FastList(sorted, selection: $selectedQuestionIDs) { question in
                QuestionRowHostableContent(
                    question: question,
                    presentation: listCache.rowPresentations[question.id],
                    isFavorite: favoriteIDSet.contains(question.id),
                    onToggleFavorite: { toggleFavorite(question) }
                )
                .accessibilityIdentifier("question-row-\(question.id)")
                .fastListRowManualSelection(id: question.id, selection: $selectedQuestionIDs)
                .favoriteDraggable(questionFavoritePayload(question), title: question.displayTitle)
                .favoriteRowContextMenu(questionTableMenuItems(question), title: question.displayTitle)
            }
            .rowContentID(questionListReloadID)
            .onDoubleClick { openQuestionWindow($0) }
            .onReturnKey { openQuestionWindow($0) }
            .swipeActions(edge: .leading) { question in
                let starred = favoriteIDSet.contains(question.id)
                return [SwipeAction(
                    title: starred ? String(localized: "Unfavorite") : String(localized: "Favorite"),
                    tint: Color(platformColor: .systemYellow),
                    systemImage: starred ? "star.slash" : "star.fill"
                ) { toggleFavorite(question) }]
            }
            .swipeActions(edge: .trailing) { question in
                guard !isReadOnly else { return [] }

                return [
                    SwipeAction(title: String(localized: "Delete"), role: .destructive,
                                systemImage: "trash") {
                        selectedQuestionIDs = [question.id]
                        nav.deleteQuestionID = .init(id: question.id, account: owningAccountID)
                    },
                    SwipeAction(title: String(localized: "New Pad"), tint: newPadSwipeTint,
                                systemImage: "plus.rectangle.on.rectangle") {
                        selectedQuestionIDs = [question.id]
                        nav.createPadForQuestionID = .init(id: question.id, account: owningAccountID)
                    }
                ]
            }
            .onTopRowChange { scheduleTopRowPersistence($0) }
            .scrollToRow(id: pendingScrollToID) { pendingScrollToID = nil }
            .overlay {
                if sorted.isEmpty, !questions.isEmpty {
                    ContentUnavailableView {
                        Label("No Matching Questions", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Try a different search or remove one or more filters.")
                    } actions: {
                        Button("Clear Filters") { clearAllFilters() }
                    }
                }
            }
            .focusedSceneValue(\.focusedQuestion, selection)
            .focusedSceneValue(\.focusedQuestionAccountID, owningAccountID)
            .macPullToRefresh { await reload(force: true) }
        #endif
    }

    /// Read on every body pass, so it stays an Int-and-uuid interpolation: sorting the
    /// favorite ids and joining them into a string cost a sort plus N allocations per
    /// render just to derive this key (#2083). The store's revision moves on every
    /// favourites change, and the account is folded in because a swap changes which
    /// favourites apply without touching the revision.
    private var questionListReloadID: String {
        // Fold the content revision in so an in-place edit (rename, language, type)
        // redraws the visible row: the id list alone can't see it (#1003).
        "\(favorites.revision)#\(questionsRevision)#\(owningAccountID?.uuidString ?? "")"
    }

    /// Opens a question in its own window (double-click / Return), the first click
    /// having selected it.
    private func openQuestionWindow(_ question: Question) {
        openWindow(id: "question", value: QuestionWindowID(account: accounts.currentAccountID, id: question.id))
    }

    // The drag payload for a question row: its web URL (external link drops) plus the
    // internal `FavoriteDrop` JSON (so it drops onto the sidebar Favorites, #297).
    #if os(macOS)
        private func questionPasteboardItem(_ question: Question) -> NSPasteboardItem? {
            if selectedQuestionIDs.count > 1, selectedQuestionIDs.contains(question.id) {
                return multiLinkPasteboardItem(selectedQuestionURLsInOrder)
            }

            let url = question.webURL(baseURL: client.baseURL)
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .URL)
            item.setString(url.absoluteString, forType: .string)
            if let account = accounts.currentAccountID {
                do {
                    let data = try encodedFavoriteDrop(
                        .question(account: account, id: question.id, title: question.displayTitle)
                    )
                    item.setData(data, forType: NSPasteboard.PasteboardType(UTType.coderpadFavorite.identifier))
                } catch {
                    persistenceLogger.error("\(error.localizedDescription, privacy: .public)")
                }
            }
            return item
        }
    #endif

    /// The selected questions' web URLs in the order they appear in the list (not
    /// the selection set's arbitrary order), so a multi-row Copy reads top to bottom.
    private var selectedQuestionURLsInOrder: [String] {
        selectedQuestionsInOrder.map { $0.webURL(baseURL: client.baseURL).absoluteString }
    }

    /// The selected questions in list order, for a multi-row Copy or Delete.
    private var selectedQuestionsInOrder: [Question] {
        sorted.filter { selectedQuestionIDs.contains($0.id) }
    }

    /// The right-click menu for a question row in the `NSTableView`-backed list, built
    /// as AppKit `MenuItem`s (the hosted content is hit-transparent, so a SwiftUI
    /// `.contextMenu` can't be used). A multi-row selection copies/deletes the whole
    /// selection, Finder-style; a single row keeps its full menu. Actions needing the
    /// detail pane's machinery select the question first, then route through
    /// `AppNavigation`. (Share is reachable from the detail pane.)
    func questionTableMenuItems(_ question: Question) -> [MenuItem] {
        if selectedQuestionIDs.count > 1, selectedQuestionIDs.contains(question.id) {
            let questions = selectedQuestionsInOrder
            return [
                .button(title: String(localized: "Copy \(questions.count) Question Links")) {
                    Clipboard.copy(questions.map { $0.webURL(baseURL: client.baseURL).absoluteString }
                        .joined(separator: "\n"))
                },
                .separator,
                .button(title: String(localized: "Delete \(questions.count) Questions…"),
                        isEnabled: !isReadOnly,
                        role: .destructive) {
                    questionsPendingBulkDelete = questions
                }
            ]
        }
        let starred = favoriteIDSet.contains(question.id)
        var items: [MenuItem] = [
            .button(title: String(localized: "New Pad from Question"), isEnabled: !isReadOnly) {
                selectedQuestionIDs = [question.id]
                nav.createPadForQuestionID = .init(id: question.id, account: owningAccountID)
            },
            .button(title: starred ? String(localized: "Remove from Favorites")
                : String(localized: "Add to Favorites")) {
                    toggleFavorite(question)
                },
            .separator,
            .button(title: String(localized: "Copy Title")) { Clipboard.copy(question.displayTitle) },
            .button(title: String(localized: "Copy Question URL")) {
                Clipboard.copy(question.webURL(baseURL: client.baseURL).absoluteString)
            },
            .button(title: String(localized: "Show Questions from \(directory.display(question.ownerEmail))")) {
                ownerFilter = question.ownerEmail
            }
        ]
        if let lang = question.language, !lang.isEmpty {
            items.append(.button(title: String(localized: "Show \(lang.coderPadLanguageDisplayName) Questions")) {
                languageFilter = lang.lowercased()
            })
        }
        items.append(.separator)
        items.append(.button(title: String(localized: "Delete Question…"),
                             isEnabled: !isReadOnly,
                             role: .destructive) {
                selectedQuestionIDs = [question.id]
                nav.deleteQuestionID = .init(id: question.id, account: owningAccountID)
            })
        return items
    }
}
