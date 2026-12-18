import SwiftUI

struct ReviewSheet<Content: View>: View {
    let title: LocalizedStringKey
    let icon: String
    @ViewBuilder var content: () -> Content
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { Label(title, systemImage: icon) }
            .sheet(isPresented: $showing) {
                NavigationStack {
                    content()
                        .navigationTitle(title)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showing = false }
                            }
                        }
                }
                #if os(macOS)
                .frame(minWidth: 560, idealWidth: 700, minHeight: 440, idealHeight: 620)
                #endif
            }
    }
}

struct ReviewLoad<Value: Sendable, Content: View>: View {
    let load: () async throws -> Value
    @ViewBuilder var content: (Value) -> Content
    @State private var value: Value?
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if let failure {
                VStack {
                    Text(failure)
                    Button("Retry") { attempt += 1 }
                }
            } else {
                ProgressView()
            }
        }
        .task(id: attempt) {
            failure = nil
            do {
                let response = try await load()
                try Task.checkCancellation()
                value = response
            } catch {
                if !Task.isCancelled {
                    failure = error.localizedDescription
                }
            }
        }
    }
}

enum ReviewJSON {
    static func display(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "" }

        return String(data: data, encoding: .utf8) ?? ""
    }
}

struct EnvironmentChoice: Hashable {
    let slug: String
    let project: Bool

    static func choices(_ response: JSONValue) -> [Self] {
        guard case let .object(root) = response,
              case let .array(items)? = root["languages"] ?? root["environments"] else { return [] }

        var seen = Set<String>()
        return items.compactMap { item in
            guard case let .object(fields) = item, case let .string(slug)? = fields["slug"],
                  !slug.isEmpty, slug.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_-".contains($0)) }),
                  seen.insert(slug).inserted else { return nil }

            return Self(slug: slug, project: fields["type"] == .string("project_template"))
        }
    }
}

extension NewPadSheet {
    var languageOptions: [String] {
        liveLanguages.isEmpty ? CoderPadLanguages.pickerOptions : liveLanguages.map(\.slug)
    }

    var liveLanguagePicker: some View {
        Picker("Language", selection: languageSelection) {
            ForEach(languageOptions, id: \.self) { slug in
                let project = liveLanguages.contains { $0.slug == slug && $0.project }
                Text(project ? "\(slug.coderPadLanguageDisplayName) (Project)" : slug.coderPadLanguageDisplayName)
                    .tag(slug)
            }
            if !languageOptions.contains(language) {
                Text(language.coderPadLanguageDisplayName).tag(language)
            }
        }
        .task(id: client.taskIdentity) {
            liveLanguages = []
            if let result = try? await client.listLanguages(), !Task.isCancelled {
                liveLanguages = EnvironmentChoice.choices(result)
            }
        }
    }
}
