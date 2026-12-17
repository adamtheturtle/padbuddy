import Foundation
@testable import PadBuddy
import Testing

@MainActor
@Suite("CoderPad review workflows")
struct ReviewWorkflowTests {
    @Test func `live environment options`() {
        let template: JSONValue = .object(["type": .string("project_template"), "slug": .string("new-template")])
        let options = EnvironmentChoice.choices(.object(["languages": .array([
            template, template, .object(["slug": .string("../invalid")]),
            .object(["slug": .string("python3"), "type": .string("language")])
        ])]))
        #expect(options == [EnvironmentChoice(slug: "new-template", project: true),
                            EnvironmentChoice(slug: "python3", project: false)])
        #expect(EnvironmentChoice.choices(.null).isEmpty)
    }

    @Test func `external question sources`() throws {
        var draft = ExternalDraft(identifier: "demo", language: "python3", source: "")
        #expect(try draft.question().contents?.isEmpty == true)
        draft.project = true
        draft.source = #"[{"path":"a","delete":true}]"#
        let question = try draft.question()
        #expect(question.contents == nil)
        #expect(question.fileContents?.first?["delete"] == .bool(true))
        draft.source = #"[{"path":"missing"}]"#
        #expect(throws: CoderPadError.self) { try draft.question() }
    }

    @Test func `automation retains unknown rule keys`() throws {
        let rules = #"[{"actions":[{"type":"ADD_TAGS"}],"conditions":[{"value":5}],"future":true}]"#
        let config = try AutomationDraft.configuration(enabled: true, rules: rules)
        #expect(config.rules?.first?["future"] == .bool(true))
        #expect(try AutomationDraft.configuration(enabled: false, rules: rules).rules == nil)
        #expect(throws: CoderPadError.self) { try AutomationDraft.configuration(enabled: true, rules: "[]") }
    }
}

extension ReviewWorkflowTests {
    @Test func `lookup only changes explicit replacements`() {
        var draft = PadAccessDraft()
        draft.appendInterviewer("person@example.com")
        #expect(draft.emails.isEmpty)
        draft.replaceEmails = true
        draft.appendInterviewer("person@example.com")
        draft.appendInterviewer("person@EXAMPLE.COM")
        #expect(draft.replacementEmails == ["person@example.com"])
    }
}
