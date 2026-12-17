import SwiftUI

struct ScreenOwner: View {
    let client: ScreenClient

    var body: some View {
        ReviewLoad {
            try await client.getMe()
        } content: { owner in
            VStack(alignment: .leading) {
                LabeledContent("Screen recruiter", value: owner.recruiterID)
                LabeledContent("Organization", value: owner.organizationID)
                ForEach(owner.teams, id: \.id) { team in Text(team.name) }
            }.textSelection(.enabled)
        }.id(client.taskIdentity)
    }
}

struct AssessmentReview: View {
    let client: ScreenClient
    let campaignID: Int
    @Environment(\.isReadOnly) private var isReadOnly

    var body: some View {
        Section("Campaign Insights") {
            ReviewLoad {
                try await client.campaignInsights(id: campaignID)
            } content: { insights in
                MetricBlock(title: "Candidates", value: insights.candidates)
                MetricBlock(title: "Invitations", value: insights.invitations)
                MetricBlock(title: "Scores", value: insights.scores)
                MetricBlock(title: "Time spent (seconds)", value: insights.timeSpentSeconds)
                MetricBlock(title: "Feedback ratings", value: insights.candidateFeedbackRatings)
            }
        }
        Section("Automation") {
            ReviewLoad {
                try await client.campaignAutomation(id: campaignID)
            } content: { automation in
                AutomationEditor(client: client, campaignID: campaignID, initial: automation)
                    .disabled(isReadOnly)
            }
        }
    }
}

private struct MetricBlock: View {
    let title: LocalizedStringKey
    let value: JSONValue?

    var body: some View {
        if case let .object(fields) = value, !fields.isEmpty {
            DisclosureGroup(title) {
                ForEach(fields.keys.sorted(), id: \.self) { key in
                    if let metric = fields[key] {
                        LabeledContent(key.replacingOccurrences(of: "_", with: " "),
                                       value: ReviewJSON.display(metric)).textSelection(.enabled)
                    }
                }
            }
        } else {
            LabeledContent(title) { Text("Unavailable").foregroundStyle(.secondary) }
        }
    }
}

private struct AutomationEditor: View {
    let client: ScreenClient
    let campaignID: Int
    @State private var enabled: Bool
    @State private var rules: String
    @State private var confirmation = false
    @State private var saving = false
    @State private var message: String?
    @Environment(\.isReadOnly) private var isReadOnly

    init(client: ScreenClient, campaignID: Int, initial: CampaignAutomation) {
        self.client = client
        self.campaignID = campaignID
        _enabled = State(initialValue: initial.enabled)
        _rules = State(initialValue: ReviewJSON.display(initial.rules ?? []))
    }

    var body: some View {
        Toggle("Enable automation", isOn: $enabled)
        DisclosureGroup("Review and edit all rules (JSON)") {
            TextEditor(text: $rules).font(.body.monospaced()).frame(minHeight: 170)
        }
        if let message {
            Text(message)
        }
        Button("Save Automation") { confirmation = true }
            .disabled(isReadOnly || saving)
            .confirmationDialog("Replace campaign automation?", isPresented: $confirmation) {
                Button(enabled ? "Replace All Rules" : "Remove All Rules", role: .destructive) {
                    Task { await save() }
                }
            } message: {
                Text(enabled ? rules : String(localized: "All automation rules will be removed."))
            }
    }

    private func save() async {
        guard !saving, !isReadOnly else { return }

        saving = true
        defer { saving = false }
        do {
            let updated = try AutomationDraft.configuration(enabled: enabled, rules: rules)
            _ = try await client.setCampaignAutomation(id: campaignID, automation: updated)
            message = String(localized: "Saved. Reloading settings…")
            let saved = try await client.campaignAutomation(id: campaignID)
            enabled = saved.enabled
            rules = ReviewJSON.display(saved.rules ?? [])
            message = String(localized: "Automation saved.")
        } catch {
            message = error.localizedDescription
        }
    }
}

enum AutomationDraft {
    static func configuration(enabled: Bool, rules: String) throws -> CampaignAutomation {
        guard enabled else { return CampaignAutomation(enabled: false) }

        let values = try JSONDecoder().decode([[String: JSONValue]].self, from: Data(rules.utf8))
        guard !values.isEmpty, values.allSatisfy({ rule in
            guard case let .array(actions)? = rule["actions"],
                  case let .array(conditions)? = rule["conditions"] else { return false }

            return !actions.isEmpty && !conditions.isEmpty
        }) else { throw CoderPadError.decode("Each rule requires actions and conditions.") }

        return CampaignAutomation(enabled: true, rules: values)
    }
}

struct AssessmentPlayback: View {
    let client: ScreenClient
    let session: ScreenTestSession

    var body: some View {
        if !session.detailedQuestions.isEmpty {
            ReviewSheet(title: "Question Playback", icon: "play.circle") {
                List(session.detailedQuestions, id: \.id) { question in
                    NavigationLink(question.title ?? question.id.uuidString) {
                        PlaybackEventsView(client: client, testID: session.id, questionID: question.id)
                    }
                }
            }
        }
    }
}

private struct PlaybackEventsView: View {
    let client: ScreenClient
    let testID: Int
    let questionID: UUID
    @State private var verbose = false

    var body: some View {
        VStack {
            Toggle("Include verbose events", isOn: $verbose).padding()
            ReviewLoad {
                try await client.playbackEvents(testID: testID, questionID: questionID, verbose: verbose)
            } content: { playback in
                if playback.events.isEmpty {
                    Text("No playback events available.")
                } else {
                    List(playback.events.indices, id: \.self) { index in
                        let event = playback.events[index]
                        DisclosureGroup {
                            if let data = event.data {
                                Text(verbatim: ReviewJSON.display(data))
                                    .font(.body.monospaced()).textSelection(.enabled)
                            }
                        } label: {
                            HStack {
                                if let time = event.relativeTimeMs {
                                    Text("\(time) ms").monospacedDigit()
                                }
                                Text(event.type.replacingOccurrences(of: "_", with: " ").capitalized)
                            }
                        }
                    }
                }
            }.id(verbose)
        }.navigationTitle("Playback Events")
    }
}
