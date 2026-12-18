//
//  MarkdownText.swift
//  PadBuddy
//

import SwiftUI
import Textual

extension EnvironmentValues {
    /// When `true`, selectable design-system text renders without its text-selection
    /// overlay. Set this on a view tree that gets rasterized (print / PDF export via
    /// `ImageRenderer`): the private `AppKitTextInteractionOverlay` that backs
    /// `.textSelection(.enabled)` cannot be flattened into a bitmap, so leaving it on
    /// spams a SwiftUICore "Unable to render flattened version" fault per block, and
    /// text selection is meaningless in a static rasterized page anyway. (coderpad #582)
    @Entry var isRasterizedForPrint: Bool = false
}

/// Renders GitHub-flavored Markdown via Textual, themed to match the app's
/// typography. Call sites are unchanged: `MarkdownText(raw)`.
///
/// Textual's default block styles (sized/bold headings, monospaced inline and
/// fenced code with a subtle fill, tables) already approximate the app's look,
/// and `StructuredText` honors the ambient SwiftUI `.font`/`.foregroundStyle`,
/// so we lean on the defaults rather than carrying a hand-rolled theme.
struct MarkdownText: View {
    let raw: String
    @Environment(\.isRasterizedForPrint) private var isRasterizedForPrint

    init(_ raw: String) {
        self.raw = raw
    }

    var body: some View {
        #if os(tvOS)
            if raw.isEmpty {
                Text("(empty)").foregroundStyle(.secondary)
            } else {
                structured
            }
        #else
            if raw.isEmpty {
                Text("(empty)").foregroundStyle(.secondary)
            } else if isRasterizedForPrint {
                // Skip the selection overlay when rasterizing for print (#582); it can't be
                // flattened into a bitmap and has no meaning on a static page. `.disabled` and
                // `.enabled` are distinct TextSelectability types, so this branches rather
                // than passing a value.
                structured.textual.textSelection(.disabled)
            } else {
                structured.textual.textSelection(.enabled)
            }
        #endif
    }

    private var structured: some View {
        StructuredText(markdown: raw)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("MarkdownText") {
    ScrollView {
        MarkdownText(
            """
            # Reverse a Linked List
            Implement a function that reverses a singly linked list **in place**.

            ## Requirements
            - Run in `O(n)` time and `O(1)` extra space
            - Handle the *empty list* and single-node cases
            - Return the new head

            ### Example
            Given `1 -> 2 -> 3`, return `3 -> 2 -> 1`.

            1. Walk the list
            2. Re-point each `next`
            3. Track the previous node

            ```swift
            func reverse(_ head: Node?) -> Node? {
                var prev: Node? = nil
                var node = head
                while let current = node {
                    node = current.next
                    current.next = prev
                    prev = current
                }
                return prev
            }
            ```

            | Case | Input | Output |
            | --- | --- | --- |
            | Empty | `nil` | `nil` |
            | Single | `1` | `1` |
            """
        )
        .padding()
    }
    .frame(width: 460, height: 640)
}
