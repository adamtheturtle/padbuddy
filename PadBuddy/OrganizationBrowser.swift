import SwiftUI

struct OrganizationBrowser: View {
    let client: CoderPadClient
    let accountID: UUID?
    @State private var email = ""
    @State private var lookup = ""
    @State private var organizationScope = true

    var body: some View {
        List {
            Section("Browse") {
                Picker("Scope", selection: $organizationScope) {
                    Text("Organization").tag(true)
                    Text("Personal").tag(false)
                }.pickerStyle(.segmented)
                NavigationLink("Pads") {
                    ReviewLoad(load: pads) { items in
                        List(items) { item in
                            NavigationLink(item.title.isEmpty ? item.id : item.title) {
                                PadDetailView(client: client, pad: item)
                            }
                        }
                        .overlay {
                            if items.isEmpty {
                                Text("No pads.")
                            }
                        }
                    }
                }
                NavigationLink("Questions") {
                    ReviewLoad(load: questions) { items in
                        List(items) { item in
                            NavigationLink(item.title) {
                                QuestionDetailView(client: client, question: item, accountID: accountID)
                            }
                        }
                        .overlay {
                            if items.isEmpty {
                                Text("No questions.")
                            }
                        }
                    }
                }
            }
            Section("Organization") {
                NavigationLink("Pad Feedback") { FeedbackBrowser(client: client) }
                NavigationLink("Question Catalogue") { CatalogueBrowser(client: client) }
            }
            Section("Find Organization Users") {
                TextField("Email address", text: $email).onSubmit { search() }
                Button("Look Up") { search() }
                ReviewLoad {
                    try await client.organizationUsers(email: lookup.isEmpty ? nil : lookup)
                } content: { users in
                    if users.isEmpty {
                        Text("No matching users.")
                    }
                    ForEach(users, id: \.email) { user in
                        LabeledContent(user.name ?? user.email, value: user.email)
                    }
                }.id(lookup)
            }
        }
    }

    private func search() {
        lookup = email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func pads() async throws -> [Pad] {
        if organizationScope {
            return try await client.listOrganizationPads()
        }
        return try await client.listPads()
    }

    private func questions() async throws -> [Question] {
        if organizationScope {
            return try await client.listOrganizationQuestions()
        }
        return try await client.listQuestions()
    }
}

private struct FeedbackBrowser: View {
    let client: CoderPadClient
    @State private var page = 1

    var body: some View {
        ReviewLoad {
            try await client.organizationFeedback(page: page)
        } content: { result in
            List {
                if result.padFeedbacks.isEmpty {
                    Text("No feedback collected.")
                }
                ForEach(result.padFeedbacks, id: \.id) { report in
                    VStack(alignment: .leading) {
                        Text(report.category).bold()
                        Text(report.createdAt).font(.caption)
                        if let option = report.option {
                            Text(option)
                        }
                        if let text = report.text {
                            Text(verbatim: text).textSelection(.enabled)
                        }
                        if let slug = report.padID {
                            NavigationLink("View Pad") {
                                ReviewLoad {
                                    try await client.getPad(id: slug)
                                } content: { pad in
                                    PadDetailView(client: client, pad: pad)
                                }
                            }
                        }
                    }
                }
                if page > 1 {
                    Button("Previous Page") { page -= 1 }
                }
                if result.nextPage != nil {
                    Button("Next Page") { page += 1 }
                }
            }
        }
        .id(page)
        .navigationTitle("Pad Feedback")
        .safeAreaInset(edge: .bottom) {
            Text("Feedback requires an opted-in organization and administrator access.")
                .font(.caption).padding()
        }
    }
}

struct CatalogueBrowser: View {
    let client: CoderPadClient
    @State private var library = "org"
    @State private var query = ""
    @State private var selectedTag = ""
    @State private var level: Int?
    @State private var cursors: [String] = []
    @State private var vocabulary: ContentVocabulary?

    var body: some View {
        VStack {
            Picker("Library", selection: $library) {
                Text("Organization").tag("org")
                Text("Examples").tag("coderpad")
            }.pickerStyle(.segmented).padding(.horizontal)
            HStack {
                Picker("Tag", selection: $selectedTag) {
                    Text("All").tag("")
                    ForEach(tags, id: \.self) { Text($0).tag($0) }
                }
                Picker("Difficulty", selection: $level) {
                    Text("All").tag(Int?.none)
                    ForEach(levels, id: \.self) { Text(String($0)).tag(Optional($0)) }
                }
            }.padding(.horizontal)
            ReviewLoad {
                try await client.contentItems(library: library, cursor: cursors.last)
            } content: { page in
                List {
                    let matches = page.items.filter(matchesFilters)
                    if matches.isEmpty {
                        Text("No matching questions on this page.")
                    }
                    ForEach(matches, id: \.externalID) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).bold()
                            Text([item.language, item.visibility, item.status]
                                .compactMap(\.self).joined(separator: " · "))
                            if let difficulty = item.difficultyLevel {
                                Text("Difficulty \(difficulty)")
                            }
                            if item.hasPrivateContent {
                                Label("Evaluator material available", systemImage: "lock")
                            }
                        }
                    }
                    if let next = page.nextCursor, !cursors.contains(next) {
                        Button("Next Page") { cursors.append(next) }
                    }
                }
            }.id(library + ":" + (cursors.last ?? ""))
            if !cursors.isEmpty {
                Button("Previous Page") { _ = cursors.popLast() }
            }
        }
        .searchable(text: $query, prompt: "Filter this page")
        .onChange(of: library) { cursors = [] }
        .task { vocabulary = try? await client.contentVocabulary() }
    }

    private var tags: [String] {
        (vocabulary?.tags ?? []).compactMap {
            guard case let .object(fields) = $0, case let .string(name)? = fields["name"] else { return nil }

            return name
        }
    }

    private var levels: [Int] {
        (vocabulary?.difficulties ?? []).compactMap {
            guard case let .object(fields) = $0,
                  case let .number(value)? = fields["difficulty_level"] else { return nil }

            return Int(String(describing: value))
        }
    }

    private func matchesFilters(_ item: ContentPage.Item) -> Bool {
        (query.isEmpty || item.title.localizedCaseInsensitiveContains(query))
            && (selectedTag.isEmpty || item.tags.contains(.string(selectedTag)))
            && (level == nil || item.difficultyLevel == level)
    }
}
