import SwiftUI

struct PadAccessFields: View {
    @Binding var draft: PadAccessDraft
    var creation = false
    var client: CoderPadClient?

    var body: some View {
        Section("Interviewer Access and Coaching") {
            OptionalBooleanPicker(title: "Restrict interviewer access", selection: $draft.restricted)
            Toggle("Replace allowed interviewer emails", isOn: $draft.replaceEmails)
            if draft.replaceEmails {
                TextField("Allowed interviewer emails", text: $draft.emails, axis: .vertical)
                    .lineLimit(2 ... 6)
                if let client {
                    InterviewerLookup(client: client, draft: $draft).id(client.taskIdentity)
                }
                Text("An empty list removes all explicitly allowed interviewers. The owner keeps access.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            OptionalBooleanPicker(title: "Disable coaching tips", selection: $draft.coachingDisabled)
        }
        if creation {
            Section("Interview Creation Options") {
                OptionalBooleanPicker(title: "Take-home interview", selection: $draft.takeHome)
                TextField("Time limit in minutes", text: $draft.timeLimit)
                OptionalBooleanPicker(title: "AI Assist", selection: $draft.aiEnabled)
                Text("Default preserves question or organization settings. Leave the time limit empty to inherit it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct OptionalBooleanPicker: View {
    let title: LocalizedStringKey
    @Binding var selection: OptionalBooleanChoice

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Default").tag(OptionalBooleanChoice.inherited)
            Text("Enabled").tag(OptionalBooleanChoice.enabled)
            Text("Disabled").tag(OptionalBooleanChoice.disabled)
        }
    }
}

struct PadAccessEditor: View {
    let client: CoderPadClient
    let pad: Pad
    let isCurrent: () -> Bool
    let onSaved: (Pad) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var draft = PadAccessDraft()
    @State private var model = PadAccessModel()

    var body: some View {
        NavigationStack {
            Form {
                Section("Current Interviewer Access") {
                    if let restricted = pad.restrictInterviewerAccess {
                        LabeledContent("Interviewer access") { Text(restricted ? "Restricted" : "Standard") }
                    }
                    if let emails = pad.allowedInterviewerEmails {
                        Text(verbatim: emails.joined(separator: ", "))
                    } else {
                        Text("The service did not provide the allowed interviewer list.")
                    }
                }
                PadAccessFields(draft: $draft, client: client)
                if let error = model.error ?? draft.validationMessage {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            }
            .formStyle(.grouped)
            .disabled(model.saving || isReadOnly)
            .navigationTitle("Interviewer Access and Coaching")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(model.saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            if let saved = await model.save(draft, padID: pad.id, client: client,
                                                            isCurrent: { !isReadOnly && isCurrent() }) {
                                onSaved(saved)
                                dismiss()
                            }
                        }
                    }
                    .disabled(model.saving || isReadOnly || !draft.hasUpdate || draft.validationMessage != nil)
                }
            }
        }
        .interactiveDismissDisabled(model.saving)
        #if os(macOS)
            .frame(minWidth: 500, minHeight: 420)
        #endif
    }
}

private struct InterviewerLookup: View {
    let client: CoderPadClient
    @Binding var draft: PadAccessDraft
    @State private var email = ""
    @State private var requested = ""

    var body: some View {
        DisclosureGroup("Find Organization Users") {
            TextField("Email address", text: $email)
                .onChange(of: email) { requested = "" }
            Button("Look Up") { requested = EmailValidation.normalized(email) }
                .disabled(!EmailValidation.isPlausibleAddress(EmailValidation.normalized(email)))
            if !requested.isEmpty {
                ReviewLoad {
                    try await client.organizationUsers(email: requested)
                } content: { users in
                    if users.isEmpty {
                        Text("No matching users.")
                    }
                    ForEach(users, id: \.email) { user in
                        Button {
                            draft.appendInterviewer(user.email)
                        } label: {
                            Label(user.email, systemImage: "person.badge.plus")
                        }
                    }
                }.id(requested)
            }
        }
    }
}

extension PadAccessDraft {
    mutating func appendInterviewer(_ email: String) {
        let address = EmailValidation.normalized(email)
        guard let existing = replacementEmails, !existing.contains(address),
              EmailValidation.isPlausibleAddress(address) else { return }

        emails = (existing + [address]).joined(separator: ", ")
    }
}
