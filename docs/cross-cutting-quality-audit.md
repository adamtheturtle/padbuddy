# Cross-Cutting Quality Audit

Tracking issues:

- [#688](https://github.com/adamtheturtle/padbuddy/issues/688): diagnostics and recovery paths
- [#689](https://github.com/adamtheturtle/padbuddy/issues/689): localization and internationalization
- [#690](https://github.com/adamtheturtle/padbuddy/issues/690): VoiceOver and Dynamic Type

This checklist is scoped to the parts of the app identified in the platform parity audit.
It gives each broad issue a concrete definition of done and separates source inspection from device verification.

## Accessibility — completed 2026-12-20

The [macOS 0.6.3 audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50617645588) used an in-memory demo account on a hosted Mac.
All 13 checkpoints completed.
The automated audit recorded 285 reports, including repeated elements, matching the category counts for 0.6.2.
These included 161 description or role reports, 102 contrast reports, 13 action reports and 9 parent and child mismatches.
Of the contrast reports, 83 failed and 19 nearly passed.
The compact dark window checks covered empty search results and clearing the search with the keyboard.
[Issue #5619](https://github.com/adamtheturtle/padbuddy/issues/5619) tracks the remaining reports and manual VoiceOver checks.

### Previous macOS audit for 0.6.2 — 2026-12-19

The [macOS 0.6.2 audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50527271414) ran on a hosted Mac using the in-memory demo account.
The automated audit recorded 285 reports across 13 checkpoints, including repeat reports on elements that stayed on screen.

| Category | 0.6.1 | 0.6.2 |
| --- | ---: | ---: |
| Description or role | 148 | 161 |
| Contrast | 105 | 102 |
| Actions | 12 | 13 |
| Parent and child relationships | 8 | 9 |

Contrast reports include 83 failures and 19 near misses.
The compact dark window check covered a search with no results and the return to populated rows.
[Issue #5619](https://github.com/adamtheturtle/padbuddy/issues/5619) tracks the remaining reports and manual VoiceOver checks.

### Previous macOS audit for 0.6.1 — 2026-12-19

The [macOS 0.6.1 audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50499215935) used the same 13 checkpoints as the [previous layout](https://github.com/adamtheturtle/padbuddy/actions/runs/50491985998).
XCTest recorded 273 reports across the demo screens, down from 307.
The counts include repeated reports on elements that remained visible during navigation.

| Category | Previous layout | 0.6.1 |
| --- | ---: | ---: |
| Description or role | 169 | 148 |
| Contrast | 116 | 105 |
| Actions | 12 | 12 |
| Parent and child relationships | 10 | 8 |

All 13 reports about unnamed tables and outlines cleared.
Contrast reports on the question detail screen fell from 18 to nine.
The 105 contrast reports include 85 failures and 20 near misses.
XCTest still flagged five buttons in Review and the code preview container for unknown roles.
[Issue #5619](https://github.com/adamtheturtle/padbuddy/issues/5619) tracks the remaining findings and the manual VoiceOver checks.

### Previous macOS audit for 0.6.0 — 2026-12-19

The [macOS 0.6.0 audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50483889182) used the isolated demo account on a hosted Mac.
XCTest checked 13 views, including the expanded and collapsed filters and two visits to Settings.
It recorded 343 reports, including repeated elements across views.
The route changed since 0.5.0, so the totals are not directly comparable.

| Category | Reports |
| --- | ---: |
| Description or role | 224 |
| Contrast | 98 |
| Actions | 12 |
| Parent and child relationships | 9 |

Navigation passed, and XCTest reported contrast problems with the Pads window title and count.
XCTest flagged nine visible pad rows with readable labels but an unknown role.
Accounts produced 25 contrast reports, including form labels and the selected account.
[Issue #5619](https://github.com/adamtheturtle/padbuddy/issues/5619) tracks the automated findings.
Verifying what VoiceOver reads aloud requires a separate listening test.

### Previous macOS audit for 0.5.0 — 2026-12-18

The [macOS 0.5.0 audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50393434040) ran on a hosted Mac with Xcode 27 and the isolated demo account.
Across 12 checkpoints, including two visits to Settings, XCTest recorded 311 reports compared with 331 on the same route in 0.4.4.
These counts include repeat reports.

| Category | Reports |
| --- | ---: |
| Description or role | 174 |
| Contrast | 115 |
| Parent and child relationships | 12 |
| Actions | 10 |

On Pads, contrast reports fell from 11 to four.
All seven date warnings cleared.
The review tabs, keyboard hint and toolbar still drew contrast warnings.
In Accounts, XCTest now identifies the selected account as selected static text.
The unknown account role and unnamed outline warnings cleared, but XCTest flagged the selected row for contrast.

The navigation and window reopening tests passed.
The audit recorded findings without failing the tests.
Issue #5619 tracks the remaining findings, including pad row roles and the sort action.
Spoken VoiceOver output still needs a manual check.

### Previous macOS audit for 0.4.4 — 2026-12-18

The [macOS 0.4.4 Settings audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50302897085) tested the layout in #5692 with the isolated demo account on a hosted Mac.
Xcode 27 checked General after the switch to segmented controls and MCP Server after the warning moved into the form.

| Surface | Action | Contrast | Element Description |
|---|---:|---:|---:|
| General | 0 | 0 | 2 |
| MCP Server | 0 | 0 | 2 |

Each pane reported a disabled group and a disabled Touch Bar.
The initial screen also reported a disabled Touch Bar.
Track VoiceOver verification and coverage beyond Settings in [#5619](https://github.com/adamtheturtle/padbuddy/issues/5619).

### Previous macOS audit for 0.4.3 — 2026-12-18

The [macOS 0.4.3 audit](https://github.com/adamtheturtle/padbuddy/actions/runs/50244689721) focused on Settings, where the app reports MCP activity.
Xcode 27 ran `XCUIApplication.performAccessibilityAudit` on a GitHub-hosted Mac with the isolated demo account.
The runner opened General and selected MCP Server.

| Surface | Action | Contrast | Element Description |
|---|---:|---:|---:|
| General | 2 | 0 | 2 |
| MCP Server | 0 | 2 | 2 |

Both MCP contrast checks reported failures.
The audit also reported one missing description before Settings opened.
These warnings remain part of the [accessibility investigation](https://github.com/adamtheturtle/padbuddy/issues/5619).
The runner did not reach the pad or question lists.
The organization question list keeps its navigation label, destination and empty state in a separate view builder.
VoiceOver and physical device checks remain outstanding.

### Previous macOS audit — 2026-12-17

Xcode 27 ran all six macOS accessibility checks through `XCUIApplication.performAccessibilityAudit` on the isolated 0.4.0 demo build.
Xcode flagged 293 warnings across eight screens, including repeat findings.
The contrast column includes 49 failures and 51 near passes across all screens.
Hit Region and Element Detection each returned zero warnings.

| Surface | Action | Contrast | Element Description | Parent/Child |
|---|---:|---:|---:|---:|
| Pad list | 1 | 5 | 28 | 1 |
| Pad detail | 2 | 12 | 31 | 3 |
| Pad Review | 2 | 14 | 40 | 0 |
| Pad Code | 1 | 4 | 34 | 5 |
| Question list | 1 | 12 | 6 | 1 |
| Question detail | 3 | 22 | 8 | 6 |
| Screen campaign list | 0 | 9 | 6 | 0 |
| Settings | 0 | 22 | 14 | 0 |

Switching from a selected question to Screen crashed during AppKit toolbar layout in the first run.
After moving the catalogue button below the list, the same interaction completed and the campaign search field appeared.
The audit also opened and dismissed Pad Review and navigated to Code.
No further blocking issues were observed in that run.
The warnings include repeated descriptions, unknown roles and parent relationships across screens.
See [#5619](https://github.com/adamtheturtle/padbuddy/issues/5619) for the ongoing accessibility investigation.
VoiceOver and physical device checks remain outstanding.

### Version 0.4.1 source review — 2026-12-17

The release compiler stopped before publishing 0.4.0.
For 0.4.1, the organization browser extracts the pad link, question link and user lookup into computed views.
Inlining those views and ignoring whitespace reproduced the original source, including control order, labels and actions.
The MCP version points to the same commit as the 0.4.0 release project.
The hosted navigation test under Thread Sanitizer later reproduced the toolbar crash when switching from a selected question to Screen.
AppKit reported an invalid toolbar item size during layout.
The macOS campaign list now waits a main queue turn before it installs the incoming toolbar.
The measurements above come from the 0.4.0 demo session.
The organization browser was outside that session's eight screens.

### Previous macOS audit — 2026-11-12

Xcode 27 Accessibility Inspector ran against the isolated macOS 0.3.2 release candidate, including the SDK 0.7.2 starter-file changes.
Element Description, Hit Region, Contrast, Element Detection, Parent/Child, and Action checks were enabled.

Inspector reported 298 warnings and 96 duplicates, across ten completed runs; [#5619](https://github.com/adamtheturtle/padbuddy/issues/5619) records their counts and remaining investigation.

| Surface | Action | Contrast | Element Description | Parent/Child |
|---|---:|---:|---:|---:|
| Question list and overview | 0 | 0 | 0 | 6 |
| Question Materials | 0 | 0 | 0 | 0 |
| Variant editor and project-file row | 2 | 21 | 7 | 1 |
| Expanded React variant starter files | 1 | 9 | 9 | 2 |
| Pad list | 1 | 13 | 30 | 0 |
| Pad overview | 2 | 20 | 33 | 2 |
| Pad Code | 0 | 2 | 6 | 2 |
| New Pad with Python Project selected | 8 | 17 | 37 | 1 |
| General settings | 3 | 15 | 37 | 0 |
| Accounts settings | 0 | 4 | 7 | 0 |

The focused review found and fixed a crash when accessibility clients inspected expanded selectable source code.
The shared code view now exposes one explicit source element rather than recursively deriving labels from selectable text.
Repeated expansion, collapse, and accessibility-tree reads of a React variant succeeded after the fix, with numbered source text available.
Pad code previews also exposed their numbered source without crashing.
File disclosure controls expose their paths as explicit labels.

The UI smoke flow also exposed incorrect activation coordinates in the simulated segmented detail control.
The detail bars now expose their actual labeled buttons and selected traits, so accessibility activation matches the visible layout.
The extended navigation smoke test passed, asserting that Code becomes selected and its numbered source is accessible.
Inspector checked the same screens again after both fixes.
Counts depend on scan order, duplicate detection, and background-window inclusion.

Manual checks covered the variant environment, starter-code choices, reference solution, file path/content, hidden/deletion switches, and Save/Cancel controls.
An empty file path disabled Save and exposed its validation message.
Python Project could be selected in New Pad, and Escape cancelled without creating a pad.
Question, pad, and settings navigation remained usable, including the explicit template-files-unavailable state.
All data used for these interactions belonged to the in-memory demo account; no live CoderPad writes were performed.

No P0/P1 findings remained in this focused review after the crash fix.
Inspector warnings about contrast, container descriptions, roles, parent relationships, and actions remain tracked in #5619.
The New Pad and variant-sheet audits can include their disabled background windows; a full VoiceOver walkthrough and iPhone, iPad, and spatial-device verification remain outstanding.

### Previous macOS audit — 2026-11-11

Xcode 27 Accessibility Inspector ran against an isolated macOS demo build with Element Description, Hit Region, Contrast, Element Detection, Parent/Child, and Action checks enabled.

Run Audit covered the pad list, New Pad with Python Project selected, pad detail, question list and detail, General settings, and Accounts settings.
The runs reported 210 warnings, including 92 duplicates; [#5619](https://github.com/adamtheturtle/padbuddy/issues/5619) records the per-surface counts and follow-up work.
The findings include secondary-text contrast, SwiftUI container descriptions and parent relationships, custom row roles, and menu action checks.
The sort menu remained operable despite its action warning; the New Pad scan also included the disabled background window.

Manual accessibility-tree and interaction checks confirmed labeled Title, Language, Owner, Team, Create, and Cancel controls.
Python Project could be selected, Escape cancelled the sheet, pad rows supported arrow-key selection, and question and settings navigation remained usable.
No P0/P1 findings were identified in this focused review.
The Inspector warnings remain recorded for further investigation; this review does not claim a completed VoiceOver walkthrough or device coverage.

### Previous macOS audit — 2026-09-30

The macOS release audit used Xcode 27 Accessibility Inspector against an isolated demo build.
Element Description, Hit Region, Contrast, Element Detection, Parent/Child, and Action checks were enabled.
Run Audit was invoked on the question list, question detail, Variants pane, variant form and project-file row, pad list and detail, General settings, and Accounts settings.
Inspector's warning list remained empty.

Manual accessibility-tree and visual review confirmed the variant environment, starter-code picker, reference solution, file path, file contents, hidden/deletion switches, remove-file action, and Save/Cancel controls have readable labels.
An invalid file path disables Save and exposes its validation message.
Cancelling the form preserves the Questions window title.
No P0/P1 findings were identified in these inspected macOS surfaces. iPhone/iPad VoiceOver and spatial-window checks remain tracked by the interactive verification issues below.

The release-gate refresh reran the focused accessibility render and layout suites on macOS 26 with Xcode 27 beta.
Accessibility-size pad/question rows, pad detail, compact Spanish and right-to-left question detail, detail-chip semantics, and FastList accessibility-width policies all passed.

Source review also confirmed the new multi-file/ZIP controls expose text labels, progress, validation, cancellation, and error states.

Platform VoiceOver and spatial-window checks remain explicitly tracked by the repository's interactive/visual-verification issues; they are not silently treated as automated coverage.

### Accessibility Source-Level Checks

| Surface | VoiceOver | Dynamic Type | Notes |
|---|---|---|---|
| No-account, account editor, settings | Complete | Native | Native buttons/forms expose labels and traits; key visibility and tab controls have explicit labels. |
| Sidebar and account footer | Complete | Native | Selection stays native; decorative symbols are hidden and status text remains readable. |
| Pad and question lists | Complete | Guarded | Custom rows expose meaningful text/actions; accessibility-size render tests cover dense pad rows and question materials. |
| Filters and search | Complete | Wrapping | Chips provide labels, values, hints, and clear actions; `FlowLayout` wraps at larger sizes. |
| Pad and question detail | Complete | Guarded | Editors and icon-only actions are labelled; compact, RTL, and accessibility-size render tests cover custom detail content. |
| Screen campaigns/tests | Complete | Native | Lists retain native selection traits and report actions have text labels. |
| Command palette/title editing | Complete | Guarded | Search/results use native controls; narrow-title render coverage prevents zero-width editing. |
| Widgets | Complete | System | Widget text and links use WidgetKit semantics and scalable SwiftUI text. |

### Manual Regression Matrix

Run these on macOS, iPad, and iPhone where available:

- VoiceOver reads every interactive control with a useful label and role.
- Selection state is announced for selected account, selected row, active filter, and selected Screen campaign.
- Destructive actions announce destructive intent and require confirmation where appropriate.
- Dynamic Type at accessibility sizes does not overlap, truncate critical labels, or hide primary actions.
- Reduce Motion avoids nonessential animation where the app already branches on `accessibilityReduceMotion`.
- High contrast and increased contrast preserve the selection, chips, badges, and toolbar controls.

## Localization

### Localization Source-Level Checks

| Area | Status | Notes |
|---|---|---|
| SwiftUI app strings | Automated gate passing | `swift scripts/check-localization.swift` verifies required Spanish translations for extracted app strings. |
| Menu commands | Automated gate passing | Extracted command titles are covered by `PadBuddy/Localizable.xcstrings`; manual review is still useful for terminology. |
| App Intents and Shortcuts | Automated gate passing | `AppShortcuts.xcstrings` is included in the catalog completeness gate. |
| Widget strings | Automated gate passing | `RecentPadsWidget/Localizable.xcstrings` and `InfoPlist.xcstrings` are included in the catalog completeness gate. |
| Error messages | Partial | `CoderPadKit+Presentation` uses localized strings; API-specific messages need translator context. |
| Pluralization | Needs audit | Count strings for pads/questions/campaigns should use catalog plural variants where appropriate. |
| Interpolation comments | Needs audit | Translator comments are needed for labels that include account names, dates, or states. |
| Right-to-left layout | Needs device verification | Especially sidebar, filter chips, row metadata, widgets, and command palette. |
| App Store metadata | Needs audit | Existing app-store docs should match current feature names and terminology. |

### Automated Localization Check

- Run `swift scripts/check-localization.swift` to check Spanish translations in every discovered string catalog outside generated and vendored directories.
  Use the gate's output for the current catalog count.
- The authoritative shipping-catalog list is `requiredCatalogPaths` in [`scripts/check-localization.swift`](../scripts/check-localization.swift).
  It includes app, widget, Shortcuts, InfoPlist, and feature catalogs, and prevents deleting a required catalog from silently reducing coverage.
  Newly discovered catalogs are checked too.
- This does not replace manual RTL and long-label layout checks on compact iPhone, iPad split layouts, widgets, menus, and settings forms.

### Acceptance Checklist

- The catalog includes a Spanish translation for each extracted string.
- Count strings use plural-aware localization instead of English-only conditional text where practical.
- Interpolated strings include comments when variable meaning is not obvious.
- Long translations fit compact iPhone navigation bars, toolbar menus, widgets, and settings forms.
- Right-to-left smoke testing is documented with screenshots or follow-up issues.

## Diagnostics and Recovery — completed 2026-07-20

### Error Handling

| Surface | Needed Recovery Behavior |
|---|---|
| Account validation | Explain invalid key, missing scopes, unreachable server, and rate limits without exposing secrets. |
| Merged accounts | Identify which account failed while preserving healthy account data. |
| Disk caches | Show stale data timestamps and retry affordances when refresh fails. |
| iCloud Keychain sync | Log privacy-safe status and recover from unavailable or conflicting data. |
| Preference sync | Preserve local data and explain sync unavailability without blocking app use. |
| Widget snapshots | Make stale widget data understandable and refresh when app caches update. |
| App Intents/deep links | Preserve route requests across cold launch and report unrecoverable invalid input clearly. |
| Spotlight indexing | Avoid stale deleted items and log indexing failures without pad/question contents. |
| Screen API | Include account and region context in errors, never API keys or candidate payloads. |
| MCP server/tools | Distinguish disabled server, read-only permissions, invalid arguments, API failures, and write restrictions. |

The audited paths now provide those behaviors: merged loads retain healthy cached data and identify failed accounts.
Standalone and Screen views offer a retry when data is stale.
Account authorization opens Settings.
Widgets and App Intents validate account identifiers and work at cold launch.
Spotlight writes in sequence, times out stalled operations, and logs errors privately.
MCP logs the tool, permission, account or region, and result without payloads.
Background failures use bounded exponential retry and stable local account identifiers.

### Privacy Rules

Diagnostics must not include:

- API keys or Screen keys
- pad code contents
- candidate names, emails, resumes, or report payloads
- full question prompts or solutions
- raw keychain payloads

Diagnostics may include:

- account display name or stable local account id
- section name
- HTTP status category or safe CoderPad error description
- cache age and refresh result
- widget/App Intent route type
- MCP tool name and success/failure state

## Freshness — completed 2026-07-20

- Merged pad and question lists show `Refreshing`, `Updated just now`, or elapsed freshness and preserve healthy-account results when another account fails.
- Standalone pad, question, Screen test, quota, and organization views show cached content with a retryable stale-data banner on refresh failure.
- Every persisted pad-cache mutation refreshes the widget snapshot, Dock badge inputs, and Spotlight.
  WidgetKit ultimately controls display scheduling, so exact delivery time is not promised.
- Background pad monitoring records privacy-safe failure categories, applies bounded exponential backoff, and drives explicit, configurable pad-update notifications.
  Notification bodies omit pad contents and candidate data.
- Platform limits remain explicit: foreground refresh and user retries are immediate; background execution, WidgetKit timelines, notification delivery, and Spotlight ingestion are scheduled by the operating system.

## Ongoing Regression Order

1. Run the manual accessibility matrix after adding a custom control or new widget family.
2. Catalog-audit literals and plurals before adding translated strings.
3. Document new views that refresh data in the freshness and diagnostics tables above.
