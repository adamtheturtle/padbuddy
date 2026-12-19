import Foundation
@testable import PadBuddy
import Testing

@Suite("Bounded question title sort keys")
struct QuestionTitleSortBoundsTests {
    @Test func `both question lists match IDs and accented titles`() throws {
        let data = Data(#"{"id":8742,"title":"Résumé"}"#.utf8)
        let question = try CoderPadClient.decoder.decode(Question.self, from: data)
        #expect(question.matchesListSearch("8742"))
        #expect(question.matchesListSearch("resume"))
        #expect(question.matchesListSearch(""))
        #expect(!question.matchesListSearch("9999"))
    }

    @Test func `distinct sort keys do not compute account identity tie breakers`() throws {
        let records = (1 ... 1000).map { ["id": $0, "used": 1001 - $0] }
        let questions = try CoderPadClient.decoder.decode(
            [Question].self, from: JSONSerialization.data(withJSONObject: records)
        )
        var reads = 0
        let sorted = QuestionSort.usedAsc.sorted(questions, question: { $0 }, tieBreaker: { question in
            reads += 1
            return question.id
        })
        #expect(sorted.first?.id == 1000)
        #expect(sorted.last?.id == 1)
        #expect(reads == 0)
    }

    @Test func `oversized equal title prefixes use stable question identity ties`() throws {
        let prefix = String(repeating: "x", count: 500)
        let records: [[String: Any]] = [["id": 1, "title": prefix + "z"], ["id": 2, "title": prefix + "a"]]
        let questions = try CoderPadClient.decoder.decode(
            [Question].self, from: JSONSerialization.data(withJSONObject: records)
        )
        #expect(QuestionSort.titleAsc.sorted(questions).map(\.id) == [1, 2])
        #expect(QuestionSort.titleDesc.sorted(questions).map(\.id) == [1, 2])
    }
}
