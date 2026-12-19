//
//  PadBuddyTests+ScreenCampaignSelectionScope.swift
//  PadBuddyTests
//

import Foundation
@testable import PadBuddy
import Testing

@Suite("Screen campaign selection scope")
struct ScreenCampaignSelectionScopeTests {
    @Test
    func `campaign selection restores only for its owning account`() throws {
        let navigation = WindowNavigation()
        let owner = UUID()
        let other = UUID()
        let campaign = try ScreenCampaign(id: 7, name: "Backend")

        navigation.publishScreenCampaign(campaign, accountID: owner)

        #expect(navigation.screenCampaign(for: owner) == campaign)
        #expect(navigation.screenCampaign(for: other) == nil)
        navigation.publishScreenCampaign(nil, accountID: nil)
        #expect(navigation.screenCampaignAccountID == nil)
    }
}

@Suite("List selection prompts")
struct ListSelectionPromptTests {
    @Test func `prompt follows visible rows in this window and section`() {
        let navigation = WindowNavigation()
        navigation.section = .pads
        navigation.publishSectionCount("", hasRows: false)
        #expect(!navigation.canPromptForSelection(in: .pads))
        navigation.publishSectionCount("", hasRows: true)
        #expect(navigation.canPromptForSelection(in: .pads))
        #expect(!navigation.canPromptForSelection(in: .questions))
        navigation.publishSectionCount("0 pads", hasRows: false)
        #expect(!navigation.canPromptForSelection(in: .pads))
    }
}
