//
//  PadsView+FilterBar.swift
//  coderpad
//

import SwiftUI

extension PadsView {
    var availableStates: [PadState] {
        chipOptionsCache.states
    }

    var availableLanguages: [String] {
        chipOptionsCache.languages
    }

    var availableOwners: [String] {
        chipOptionsCache.owners
    }

    var availableTeams: [String] {
        chipOptionsCache.teams
    }

    /// Recompute the four filter-chip option lists once per pad-collection change.
    /// `body` re-runs several times per click as the selection settles, and only the
    /// selection differs across those passes — rebuilding each Set+sort over the whole
    /// org every time is what this avoids (#416). Called at the top of `body` alongside
    /// `refreshFiltered()`, so every `available*` read in that pass is O(1) and current.
    func refreshChipOptions() {
        // Keyed on the directory too. Owners are listed in the order their *display
        // names* read, so a directory that finishes loading — or a member renamed —
        // changes the right order without changing the pads at all, and keying on
        // `padsRevision` alone left the list sorted by the previous names (#2487).
        let key = PadChipOptionsCache.Key(padsRevision: padsRevision, directoryRevision: directory.revision)
        guard chipOptionsCache.key != key else { return }

        chipOptionsCache.states = Array(Set(pads.map(\.status))).sorted { $0.label < $1.label }
        // Normalized before de-duplication and sorted locale-aware, so case variants
        // don't become separate chips for the same filter and the order follows the
        // user's locale rather than Unicode scalar values.
        chipOptionsCache.languages = FilterOptionValues.boundedLanguages(pads.lazy.map(\.language))
        // Whitespace-only owner/team values would render blank-looking, hard to
        // deselect options (#1661, mirroring the question owners fix in #1662).
        chipOptionsCache.owners = FilterOptionValues.boundedOwners(pads.lazy.map(\.ownerEmail))
            .sorted { ownerFilterLabel($0).localizedCaseInsensitiveCompare(ownerFilterLabel($1)) == .orderedAscending }
        chipOptionsCache.teams = FilterOptionValues.boundedTeams(pads.lazy.map { $0.team?.name })
        chipOptionsCache.teamCounts = PadTeamCounts.counts(in: pads, teams: chipOptionsCache.teams)
        chipOptionsCache.key = key
    }

    var filterBar: some View {
        // A wrapping flow layout rather than a horizontal scroll, so the chips
        // reflow onto extra lines as the pane narrows instead of forcing a wide
        // minimum column width. Each chip reports its own width; because
        // `FilterBarWidthKey` reduces by `max`, the column floor becomes the
        // widest single chip, letting the pane be dragged much thinner.
        FilterStrip(more: Text("More filters"), fewer: Text("Fewer filters")) { expanded in
            if let discardedFilterNotice {
                Label(discardedFilterNotice, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            FilterChipMenu(
                title: String(localized: "State"),
                icon: "circle.fill",
                selected: $stateFilter,
                options: availableStates,
                formatter: { $0.label }
            )
            .measuresFilterBarWidth()
            FilterChipMenu(
                title: String(localized: "Language"),
                icon: "chevron.left.slash.chevron.right",
                selected: $languageFilter,
                options: availableLanguages,
                formatter: { $0.coderPadLanguageDisplayName }
            )
            .measuresFilterBarWidth()
            if expanded || ownerFilter != nil {
                SearchableFilterChip(
                    title: String(localized: "Owner"),
                    icon: "person",
                    selected: $ownerFilter,
                    options: availableOwners,
                    formatter: ownerFilterLabel,
                    meEmail: accounts.currentAccount?.userEmail
                )
                .measuresFilterBarWidth()
            }
            if expanded || teamFilter != nil {
                FilterChipMenu(
                    title: String(localized: "Team"),
                    icon: "person.3",
                    selected: $teamFilter,
                    options: availableTeams,
                    formatter: teamFilterLabel
                )
                .measuresFilterBarWidth()
            }
            if expanded || typeFilter != nil {
                FilterChipMenu(
                    title: String(localized: "Type"),
                    icon: "tag",
                    selected: $typeFilter,
                    options: InterviewType.allCases.map(\.rawValue),
                    formatter: padTypeLabel
                )
                .measuresFilterBarWidth()
            }
            if expanded || updatedWindow.isActive {
                DateRangeFilterChip(
                    title: String(localized: "Updated"),
                    window: $updatedWindow,
                    options: Self.dateRangeOptions
                )
                .measuresFilterBarWidth()
            }
            if expanded || createdWindow.isActive {
                DateRangeFilterChip(
                    title: String(localized: "Created"),
                    window: $createdWindow,
                    options: Self.dateRangeOptions
                )
                .measuresFilterBarWidth()
            }
            if hasActiveFilters || !search.isEmpty {
                FilterResetChip {
                    search = ""
                    clearAllFilters()
                }
                .help("Reset filters to account defaults (⇧⌘K)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(padFilterAccessibilitySummary)
    }

    private func ownerFilterLabel(_ email: String) -> String {
        guard let identity = FilterOptionValues.boundedOwners([email]).first else { return String(localized: "Owner") }

        let label = ExternalText.singleLine(directory.display(identity), limit: 128)
        return label.isEmpty ? identity : label
    }

    private func teamFilterLabel(_ team: String) -> String {
        guard let name = FilterOptionValues.boundedTeam(team) else { return String(localized: "Team") }

        let count = PadTeamCounts.count(for: name, in: chipOptionsCache.teamCounts)
        return "\(name) (\(count))"
    }

    private var padFilterAccessibilitySummary: String {
        var active: [String] = []
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            active.append("Search")
        }
        if let stateFilter {
            active.append("State: \(stateFilter.label)")
        }
        if let languageFilter {
            active.append("Language: \(languageFilter.coderPadLanguageDisplayName)")
        }
        if ownerFilter != nil {
            active.append("Owner")
        }
        if let teamFilter {
            active.append("Team: \(teamFilter)")
        }
        if let typeFilter {
            active.append("Type: \(padTypeLabel(typeFilter))")
        }
        if updatedWindow.isActive {
            active.append("Updated date")
        }
        if createdWindow.isActive {
            active.append("Created date")
        }
        return active.isEmpty ? String(localized: "Filters, none active")
            : String(localized: "Active filters: \(active.formatted())")
    }
}
