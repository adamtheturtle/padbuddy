//
//  DetailSelectionPlaceholder.swift
//  coderpad
//

import SwiftUI

struct DetailSelectionPlaceholder: View {
    let kind: Kind

    enum Kind {
        case pad
        case question
        case campaign

        var title: LocalizedStringKey {
            switch self {
            case .pad: "Select a pad"
            case .question: "Select a question"
            case .campaign: "Select a campaign"
            }
        }

        var systemImage: String {
            switch self {
            case .pad: "doc.text"
            case .question: "questionmark.bubble"
            case .campaign: "person.crop.rectangle.stack"
            }
        }

        var accent: Color {
            switch self {
            case .pad: .blue
            case .question: .purple
            case .campaign: .indigo
            }
        }
    }

    var body: some View {
        SelectionPrompt(title: Text(kind.title), symbol: kind.systemImage, hint: hint, accent: kind.accent)
            .accessibilityIdentifier("detail-selection-placeholder")
    }

    private var hint: Text {
        #if os(macOS)
            Text("Use the arrow keys to choose from the list")
        #else
            Text("Tap a row in the list to continue")
        #endif
    }
}

#Preview("Pad selection") {
    DetailSelectionPlaceholder(kind: .pad)
        .frame(width: 720, height: 620)
}
