//
//  FilterChips+Toggle.swift
//  coderpad
//
//  The reset chip, and the chip-row preview.
//

import SwiftUI

/// A compact action chip for clearing the current filter set. The iPhone compact-width
/// form keeps the reset action from wrapping as a mismatched full text button in the
/// chip row while preserving a named VoiceOver target.
struct FilterResetChip: View {
    let action: () -> Void

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif

    private var isCompactWidth: Bool {
        #if os(iOS)
            horizontalSizeClass == .compact
        #else
            false
        #endif
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.caption)
                    .accessibilityHidden(true)
                if !isCompactWidth {
                    Text("Reset")
                        .font(.callout)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: isCompactWidth ? 32 : 0, minHeight: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, isCompactWidth ? 8 : 10)
        .padding(.vertical, 5)
        .foregroundStyle(.secondary)
        .glassCapsule()
        .fixedSize()
        // Compact width dropped the "Reset" text for a
        // bare 32x20 icon, which is the smallest target in the bar.
        .touchTarget()
        .accessibilityLabel("Reset filters")
    }
}

#Preview("Filter chips — idle vs active") {
    VStack(alignment: .leading, spacing: 20) {
        Text("Filter chips (capsule pills)").font(.headline)
        HStack(spacing: 8) {
            // Idle filter chip: neutral pill that reads as a control (#352).
            FilterChipMenu(title: "State", icon: "circle",
                           selected: .constant(String?.none),
                           options: ["Active", "Ended"], formatter: { $0 })
            // Active filter chip: accent glass; label must stay readable, not
            // accent-on-accent (#397).
            FilterChipMenu(title: "Language", icon: "chevron.left.slash.chevron.right",
                           selected: .constant(Optional("Python")),
                           options: ["Python", "Swift"], formatter: { $0 })
        }

        Text("Saved-search tokens (rounded rectangles)").font(.headline)
        HStack(spacing: 8) {
            // Idle and active saved-search tokens — a distinct rounded-rect shape
            // from the filter pills above (#405), accent glass + readable text when
            // applied (#397).
            SavedSearchChip(name: "My Pads", systemImage: "person.fill", isActive: false,
                            maxNameLength: NamedSearch.maxNameLength, onApply: {})
            SavedSearchChip(name: "Active", systemImage: "bolt.fill", isActive: true,
                            maxNameLength: NamedSearch.maxNameLength, onApply: {})
            SavedSearchChip(name: "Frontend", isActive: false,
                            maxNameLength: NamedSearch.maxNameLength, onApply: {}, onDelete: {})
        }
    }
    .padding(40)
    .frame(width: 520, alignment: .leading)
    .background(.background)
}
