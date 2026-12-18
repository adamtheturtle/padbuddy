import FastList
import SwiftUI

extension View {
    @ViewBuilder
    func rowDraggable(_ payload: URL?, title: String) -> some View {
        #if os(iOS)
            if let payload {
                // An explicit compact preview so the lift is a small chip rather than a
                // full-width snapshot of the row (matching FastList's URL-drag chip).
                draggable(payload) { RowLinkPreview(title: title) }
            } else {
                self
            }
        #else
            self
        #endif
    }

    @ViewBuilder
    func rowContextMenuPreview(_ items: [MenuItem], title: String) -> some View {
        #if os(iOS)
            contextMenu {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    switch item {
                    case let .button(buttonTitle, isEnabled, role, action):
                        Button(role: role == .destructive ? .destructive : nil, action: action) {
                            Text(buttonTitle)
                        }
                        .disabled(!isEnabled)

                    case .separator:
                        Divider()
                    }
                }
            } preview: {
                RowLinkPreview(title: title)
            }
        #else
            self
        #endif
    }
}

#if os(iOS)
    private struct RowLinkPreview: View {
        let title: String

        var body: some View {
            Label(title, systemImage: "link")
                .lineLimit(1)
                .font(.body)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: .rect(cornerRadius: 8))
                .fixedSize()
        }
    }
#endif
