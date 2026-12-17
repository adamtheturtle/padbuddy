//
//  ContentView+Sidebar.swift
//  coderpad
//

import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @Binding var section: AppSection
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.openAppSettings) var openSettings
    // Native sidebar rows desaturate when their window stops being the active one;
    // the custom unlimited-quota row has to read this state to dim in step (#347).
    #if os(macOS)
        @Environment(\.controlActiveState) private var controlActiveState
    #endif
    @State var accounts = AccountsStore.shared

    @State private var quotaCache = QuotaCacheStore.shared
    /// Pending "this section became unavailable" moves, held so a dip that resolves
    /// within the grace window cancels them (#2247, #2252).
    @State private var leaveQuotaTask: Task<Void, Never>?
    @State private var leaveScreenTask: Task<Void, Never>?
    @State var nav = AppNavigation.shared
    @State var defaultItemsProvider = SidebarDefaultItemsProvider()
    @State var suggestionPreferences = FilterSuggestionPreferences.shared
    /// This window's published navigation state (injected by `ContentView`), read so
    /// the merged "Mine"/"Active" toggles aim at what *this* window's lists show
    /// rather than whichever window published last (#909).
    @Environment(WindowNavigation.self) var windowNav

    var body: some View {
        // Availability is asked for repeatedly across one body pass — the rows, the
        // selection binding, the list identity, and the two "section went away"
        // handlers all want it — and each ask walks the accounts and the quota cache
        // to rebuild the navigable order (#2109). Bind it once here and hand the same
        // values around; the reads still happen inside `body`, so the view keeps
        // invalidating when availability changes.
        let order = sectionOrder
        let unlimitedQuota = quotaIsUnlimited
        let screenAvailable = screenSectionAvailable
        return AnyView(Group {
            if PlatformIdiom.usesVisionInterface {
                visionNavigationRail(order: order)
            } else {
                VStack(spacing: 0) {
                    List(selection: sectionSelection(in: order)) {
                        SidebarRootSection {
                            ForEach(order, id: \.self) { value in
                                sectionRow(value)
                            }
                            // On an unlimited plan the quota page has nothing to count down, so
                            // a non-navigable "Unlimited" indicator stands in for the Quota row
                            // (#306). Untagged, so it never claims the selection.
                            if unlimitedQuota {
                                #if !os(macOS)
                                    unlimitedQuotaRow.sidebarGroupRow()
                                #endif
                            }
                        }

                        defaultsSection
                    }
                    .listStyle(.sidebar)
                    // Let the NavigationSplitView column's source-list material and the dark
                    // scrim below show through, rather than the List painting its own opaque
                    // background over them.
                    .scrollContentBackground(.hidden)
                    #if os(macOS)
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            if unlimitedQuota {
                                unlimitedQuotaRow
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 8)
                            }
                        }
                    #endif
                        .visionSidebarTopInset()
                        .accessibilityLabel("Sections")
                        .id(sidebarListIdentity(order: order,
                                                unlimitedQuota: unlimitedQuota,
                                                screenAvailable: screenAvailable))
                    #if os(macOS)
                        .onMoveCommand(perform: moveSectionSelection)
                    #endif

                    Divider()
                    AccountFooter()
                        .padding(10)
                        .sidebarFooterBackground()
                }
            }
        })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The NavigationSplitView sidebar column already paints the vibrant source
        // list material all the way up behind the titlebar, so the traffic lights
        // sit on the sidebar like Mail without a custom NSVisualEffectView. In dark
        // mode a subtle dark scrim deepens the sidebar so it reads as distinctly
        // darker than the content pane, the way Mail's does. In light mode the App
        // Store (and Mail) keep the sidebar light — so the scrim is omitted there
        // and the native light source-list material shows through, instead of the
        // grey wash a dark scrim would leave over a light background.
        .background {
            if colorScheme == .dark, !PlatformIdiom.usesVisionInterface {
                Color.black.opacity(0.18).ignoresSafeArea()
            }
        }
        // If the plan is revealed as unlimited while the quota page is open (e.g. the
        // restored section was Quota and the warm-up only now confirmed unlimited),
        // step away to Pads so the user isn't left on a page they can no longer reach.
        // Settled first: see `SectionAvailabilitySettling` (#2247).
        .onChange(of: unlimitedQuota) { _, unlimited in
            guard unlimited, section == .quota else {
                leaveQuotaTask?.cancel()
                leaveQuotaTask = nil
                return
            }

            leaveQuotaTask?.cancel()
            leaveQuotaTask = Task { @MainActor in
                try? await Task.sleep(for: SectionAvailabilitySettling.grace)
                guard !Task.isCancelled, quotaIsUnlimited, section == .quota else { return }

                section = .pads
            }
        }
        // If the Screen section becomes unreachable (key removed, or switching to the
        // Settled first, so a transient keychain dip during an account refresh does not
        // destroy the user's Screen context (#2252).
        .onChange(of: screenAvailable) { _, available in
            guard !available, section == .screen else {
                leaveScreenTask?.cancel()
                leaveScreenTask = nil
                return
            }

            leaveScreenTask?.cancel()
            leaveScreenTask = Task { @MainActor in
                try? await Task.sleep(for: SectionAvailabilitySettling.grace)
                guard !Task.isCancelled, !screenSectionAvailable, section == .screen else { return }

                section = .pads
            }
        }
        .onDisappear {
            leaveQuotaTask?.cancel()
            leaveScreenTask?.cancel()
            leaveQuotaTask = nil
            leaveScreenTask = nil
        }
    }

    var accountID: UUID? {
        accounts.currentAccountID
    }

    /// The first native `List` section changes shape when Quota/Screen availability
    /// changes. Rebuilding the source list for those structural changes avoids an
    /// AppKit diff assertion where the section reports the new count without matching
    /// insert/delete bookkeeping.
    private func sidebarListIdentity(order: [AppSection],
                                     unlimitedQuota: Bool,
                                     screenAvailable: Bool) -> String {
        let rootRows = order.map(\.rawValue).joined(separator: "|")
        return [
            rootRows,
            unlimitedQuota ? "quota-unlimited" : "quota-navigable",
            screenAvailable ? "screen" : "no-screen"
        ].joined(separator: ":")
    }

    /// The framework dims native sidebar rows when the window stops being the active
    /// one; the hand-built rows mirror that by reading `controlActiveState`. That env
    /// value is macOS-only, so on iOS (no active/inactive window state) there's no
    /// inactive dimming and the rows stay at full opacity.
    var inactiveDimming: Double {
        #if os(macOS)
            controlActiveState == .inactive ? 0.5 : 1
        #else
            1
        #endif
    }

    /// Whether the current account's plan is unlimited, read synchronously from the
    /// quota cache (warmed on session load). Only in the single-account view — the
    /// combined view spans accounts that may differ, so it keeps the normal Quota row.
    var quotaIsUnlimited: Bool {
        guard !isMergedView, let id = accountID else { return false }

        return quotaCache.get(id)?.unlimited == true
    }

    /// Whether the Screen section should appear, gating it the way `quotaIsUnlimited`
    /// gates Quota. Single-account: the current account has a Screen key. Combined
    /// view: at least one mergeable account has one, so the row aggregates those
    /// accounts' campaigns (#442); accounts without a key are simply absent from it.
    var screenSectionAvailable: Bool {
        if isMergedView {
            return accounts.mergeableAccounts.contains(where: \.hasScreenAccess)
        }
        return accounts.currentAccount?.hasScreenAccess == true
    }

    /// The non-navigable Quota row shown on an unlimited plan: it states the plan is
    /// unlimited rather than linking to a countdown page that has nothing to count.
    private var unlimitedQuotaRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "infinity")
                .imageScale(.large)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            // Dimmed to secondary (matching the icon) so the row reads as an
            // informational indicator rather than a tappable section — there's no
            // quota page to open on an unlimited plan (#343, #306).
            Text("Quota")
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text("Unlimited")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.15), in: Capsule())
        }
        .padding(.vertical, 7)
        // The framework dims native list rows when the window isn't the active one;
        // this hand-built row paints its own `.secondary` colors that wouldn't follow,
        // so it would stay fully prominent while every neighbour greyed out (#347).
        // Matching the native inactive treatment keeps the sidebar reading as one piece.
        .opacity(inactiveDimming)
        .help("Your plan has unlimited pads.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Quota, unlimited plan")
        .accessibilityAddTraits(.isStaticText)
    }

    // MARK: Row chrome

    func sidebarSubRow(label: String, icon: String, iconTint: Color = .secondary,
                       isSelected: Bool = false,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                // A plain, subtle monochrome glyph — the standard source-list look
                // (Mail/Finder) — rather than a tinted icon tile, which read as too
                // jazzy (#398, reverting #352's tile experiment).
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : iconTint)
                    .accessibilityHidden(true)
                    .frame(width: 24)
                Text(label)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                Spacer(minLength: 0)
            }
            .appStoreSidebarRowInsets()
            .background(
                isSelected ? Color.primary.opacity(0.08) : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            // The framework desaturates native sidebar rows when the window stops being
            // the active one, but these custom rows paint their own accent/primary
            // colours that don't follow, so they'd stay fully bright while the section
            // rows above them dimmed — the inconsistency #352 flags. Dim in step with the
            // native treatment, matching the unlimited-quota row's fix (#347).
            .opacity(inactiveDimming)
        }
        .buttonStyle(.plain)
        .visionListRowHoverLift()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension View {
    @ViewBuilder
    func visionSidebarTopInset() -> some View {
        #if os(visionOS)
            padding(.top, 12)
        #elseif os(iOS)
            if PlatformIdiom.usesVisionInterface {
                padding(.top, 12)
            } else {
                self
            }
        #else
            self
        #endif
    }

    @ViewBuilder
    func sidebarFooterBackground() -> some View {
        #if os(visionOS)
            background(.primary.opacity(0.06), in: .rect(cornerRadius: Radius.card))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                        .stroke(.primary.opacity(0.10), lineWidth: 1)
                )
        #elseif os(iOS)
            if PlatformIdiom.usesVisionInterface {
                background(.primary.opacity(0.06), in: .rect(cornerRadius: Radius.card))
                    .overlay(
                        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                            .stroke(.primary.opacity(0.10), lineWidth: 1)
                    )
            } else {
                background(.thinMaterial)
            }
        #else
            background(.thinMaterial)
        #endif
    }

    func sidebarGroupRow() -> some View {
        #if os(macOS)
            listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
        #else
            listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .selectionDisabled()
        #endif
    }
}
