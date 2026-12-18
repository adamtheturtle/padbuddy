import SwiftUI
import UniformTypeIdentifiers

struct ScreenCampaignLogo: Equatable {
    let bytes: Data
    let filename: String
    let type: ScreenUploadType

    nonisolated init(bytes: Data, filename: String) throws {
        self.bytes = bytes
        self.filename = filename
        if bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
            type = .png
        } else if bytes.starts(with: [255, 216, 255]) {
            type = .jpeg
        } else if bytes.starts(with: "GIF87a".utf8) || bytes.starts(with: "GIF89a".utf8) {
            type = .gif
        } else {
            throw CoderPadError.decode(String(localized: "Choose a PNG, JPEG or GIF logo."))
        }
    }
}

struct ScreenCampaignOptions: Equatable {
    var automationEnabled: Bool?
    var rules = ""
    var customCommunication = false
    var messages = ""
    var logo: ScreenCampaignLogo?
    var uploadedLogo: String?
    var reading = false
    var fileError: String?

    private var parsedRules: [[String: JSONValue]]? {
        try? JSONDecoder().decode([[String: JSONValue]].self, from: Data(rules.utf8))
    }

    var automation: CampaignAutomation? {
        guard let automationEnabled else { return nil }

        return CampaignAutomation(enabled: automationEnabled, rules: automationEnabled ? parsedRules : nil)
    }

    private var messageFields: [String: JSONValue]? {
        try? JSONDecoder().decode([String: JSONValue].self, from: Data(messages.utf8))
    }

    var communication: [String: JSONValue]? {
        guard customCommunication else { return nil }

        var fields = messageFields ?? [:]
        fields["origin"] = .string("CUSTOM")
        if let uploadedLogo {
            fields["logo"] = .string(uploadedLogo)
        }
        return fields
    }

    var validationMessage: String? {
        if automationEnabled == true, parsedRules?.isEmpty != false {
            return String(localized: "Enter automation rules as a nonempty JSON array of objects.")
        }
        guard customCommunication else { return nil }

        if reading {
            return String(localized: "Reading logo…")
        }
        if let fileError {
            return fileError
        }
        if ScreenCampaignDraft.optional(messages) != nil {
            let allowed = ["welcome_page", "end_page", "invitation_email", "reminder_emails"]
            guard let messageFields, Set(messageFields.keys).isSubset(of: allowed) else {
                return String(localized: "Enter a JSON object containing only the listed communication fields.")
            }
        }
        return nil
    }
}

struct ScreenCampaignOptionFields: View {
    @Binding var options: ScreenCampaignOptions
    @State private var importing = false

    var body: some View {
        Section("Automation and Communication") {
            Picker("Automation", selection: $options.automationEnabled) {
                Text("Default").tag(Bool?.none)
                Text("Enabled").tag(Bool?.some(true))
                Text("Disabled").tag(Bool?.some(false))
            }
            if options.automationEnabled == true {
                TextField("Automation rules (JSON array)", text: $options.rules, axis: .vertical)
                    .font(.body.monospaced())
            }
            Toggle("Customize candidate communication", isOn: $options.customCommunication)
            if options.customCommunication {
                Text("Optional fields: welcome_page, end_page, invitation_email, reminder_emails.")
                    .font(.caption)
                TextField("Communication (JSON object)", text: $options.messages, axis: .vertical)
                    .font(.body.monospaced())
                Button("Choose Logo…", systemImage: "photo") { importing = true }
                if let logo = options.logo {
                    LabeledContent("Logo", value: logo.filename)
                    Text("Creating the campaign uploads this logo first.").font(.caption)
                }
                if options.logo != nil || options.fileError != nil {
                    Button("Remove Logo") {
                        options.logo = nil
                        options.fileError = nil
                    }
                }
            }
        }
        .disabled(options.reading)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.png, .jpeg, .gif]) { result in
            Task { await readLogo(result) }
        }
    }

    private func readLogo(_ result: Result<URL, any Error>) async {
        options.reading = true
        defer { options.reading = false }
        do {
            let url = try result.get()
            options.logo = try await Task.detached {
                try ScreenCampaignLogo(bytes: ScreenProjectArchiveInput.readUpload(url),
                                       filename: url.lastPathComponent)
            }.value
            options.fileError = nil
        } catch {
            options.fileError = error.localizedDescription
        }
    }
}
