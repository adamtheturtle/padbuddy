import SwiftUI

struct PadReview: View {
    let client: CoderPadClient
    let pad: Pad
    let environments: [PadEnvironment]
    let reload: () async -> Void
    @State private var attempt = 0
    @Environment(\.isReadOnly) private var isReadOnly

    var body: some View {
        List {
            if !isReadOnly, pad.status == .active {
                NavigationLink("Switch to Bank Question") {
                    BankQuestionEditor(client: client, padID: pad.id, reload: reload)
                }
                NavigationLink("Add External Question") {
                    ExternalQuestionEditor(client: client, padID: pad.id, reload: reload)
                }
            }
            Section("Private Artifacts") {
                ReviewLoad {
                    try await client.padArtifacts(padID: pad.id)
                } content: { result in
                    switch result {
                    case .preparing:
                        Button("Preparing artifacts. Check again") { attempt += 1 }
                    case let .ready(index):
                        if index.artifacts.isEmpty {
                            Text("No artifacts available.")
                        }
                        ForEach(index.artifacts, id: \.name) { artifact in
                            if let url = artifact.signedURL, url.scheme == "https", url.host != nil {
                                Link(artifact.name, destination: url)
                            } else {
                                Text(artifact.name)
                            }
                        }
                    }
                }.id(attempt)
            }
            ForEach(environments) { environment in
                Section(environment.language ?? String(environment.id)) {
                    ForEach(environment.fileContents, id: \.self) { file in
                        if let path = file.path, file.binary != true {
                            NavigationLink(path) {
                                FinalFileView(client: client, environmentID: environment.id, path: path,
                                              inline: file.contents)
                            }
                        }
                    }
                }
            }
        }
        .accessibilityLabel("Pad Review")
    }
}

private struct FinalFileView: View {
    let client: CoderPadClient
    let environmentID: Int
    let path: String
    let inline: String?
    @State private var attempt = 0

    var body: some View {
        ReviewLoad(load: read) { result in
            switch result {
            case .preparing:
                Button("Preparing file. Check again") { attempt += 1 }
            case let .ready(text):
                ScrollView([.horizontal, .vertical]) {
                    Text(verbatim: text.isEmpty ? String(localized: "Empty file") : text)
                        .font(.body.monospaced()).textSelection(.enabled).padding()
                }
            }
        }.id(attempt).navigationTitle(path)
    }

    private func read() async throws -> ReviewResult<String> {
        if let inline {
            return .ready(inline)
        }
        return try await client.environmentFile(id: environmentID, fileID: Data(path.utf8).base64EncodedString())
    }
}

struct ExternalDraft {
    var identifier = ""
    var language = "python3"
    var project = false
    var source = ""

    func question() throws -> ExternalQuestion {
        var value = ExternalQuestion(id: identifier.trimmingCharacters(in: .whitespacesAndNewlines), language: language)
        guard !value.questionID.isEmpty, !language.isEmpty, source.utf8.count <= 4 * 1024 * 1024 else {
            throw CoderPadError.decode("Supply an identifier, language and up to 4 MiB of text.")
        }

        if project {
            let files = try JSONDecoder().decode([[String: JSONValue]].self, from: Data(source.utf8))
            guard files.count <= 400, files.allSatisfy(Self.validFile) else {
                throw CoderPadError.decode("Supply up to 400 files with paths and contents, URLs or deletions.")
            }

            value.fileContents = files
        } else {
            value.contents = source
        }
        return value
    }

    private static func validFile(_ file: [String: JSONValue]) -> Bool {
        guard case let .string(path)? = file["path"], !path.isEmpty else { return false }

        if case .string? = file["contents"] {
            return true
        }
        if case .string? = file["url"] {
            return true
        }
        return file["delete"] == .bool(true)
    }
}

private struct ExternalQuestionEditor: View {
    let client: CoderPadClient
    let padID: String
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var draft = ExternalDraft()
    @State private var confirm = false
    @State private var submitting = false
    @State private var failure: String?

    var body: some View {
        Form {
            TextField("External question ID", text: $draft.identifier)
            TextField("Language or template slug", text: $draft.language)
            Toggle("Project template", isOn: $draft.project)
            Text(draft.project ? "Project files (JSON array of path and contents)" : "Starter code")
            TextEditor(text: $draft.source).font(.body.monospaced()).frame(minHeight: 150)
            if let failure {
                Text(failure).foregroundStyle(.red)
            }
            Button("Add and Switch Environment") { confirm = true }
                .confirmationDialog("Create and activate a new environment on \(padID)?", isPresented: $confirm) {
                    Button("Add Question") { Task { await submit() } }
                }
        }
        .formStyle(.grouped).disabled(isReadOnly || submitting)
    }

    private func submit() async {
        guard !isReadOnly, !submitting else { return }

        submitting = true
        defer { submitting = false }
        do {
            try await client.addExternalQuestion(padID: padID, question: draft.question())
            await reload()
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct BankQuestionEditor: View {
    let client: CoderPadClient
    let padID: String
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isReadOnly) private var isReadOnly
    @State private var identifier = ""
    @State private var confirming = false
    @State private var saving = false
    @State private var failure: String?

    private var questionID: Int? {
        guard let value = Int(identifier.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else { return nil }

        return value
    }

    var body: some View {
        Form {
            TextField("Bank question ID", text: $identifier)
            Text("Switching changes the active question for everyone in this pad. The pad must support environments.")
            if let failure {
                Text(failure).foregroundStyle(.red)
            }
            Button("Switch Question") { confirming = true }
                .disabled(questionID == nil)
                .confirmationDialog("Switch questions for everyone in \(padID)?", isPresented: $confirming) {
                    Button("Switch Question") { Task { await submit() } }
                }
        }
        .formStyle(.grouped).disabled(isReadOnly || saving)
    }

    private func submit() async {
        guard !isReadOnly, !saving, let questionID else { return }

        saving = true
        defer { saving = false }
        do {
            try await client.updatePadWithoutRefetch(PadUpdate(id: padID, questionID: questionID))
            await reload()
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
