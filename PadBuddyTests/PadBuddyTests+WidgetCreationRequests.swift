import Foundation
@testable import PadBuddy
import Testing

@Suite("Widget creation requests")
struct WidgetCreationRequestTests {
    @Test func `preserves the account and request identity`() throws {
        let owner = UUID().uuidString, requestID = UUID()
        let request = try #require(WidgetSharedStore.validatedNewPadRequest(
            account: owner, requestID: requestID
        ))
        #expect(request.account == owner)
        #expect(request.id == requestID)
        let blank = try #require(WidgetSharedStore.validatedNewPadRequest(account: nil))
        #expect(blank.account == nil)
    }
}
