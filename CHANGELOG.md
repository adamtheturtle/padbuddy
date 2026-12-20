# Changelog

All notable changes to the CoderPad macOS app are recorded here.
Versions follow the `v<MARKETING_VERSION>` tags that drive the release pipeline; the build number rises monotonically with every release.

## v0.6.3

- Open pad and question links in the requested account and reject ambiguous account links.
- Discard obsolete clients after changing account credentials.
- Keep long export names within file system limits, including Markdown and ZIP extensions.

## v0.6.2

- Switch saved accounts from the Go menu with Option-Command-1 through Option-Command-9.
- Find questions by ID and match accented names without typing accents.
- Label the question date sort as Last Updated and speed up sorting and large list refreshes.
- Retry failed refreshes without losing sight of cached pads and questions.
- Open the API key page directly from the welcome screen.

## v0.6.1

- Give VoiceOver users names for the pads, questions, campaigns and test sessions lists.
- Improve contrast in pad and question rows and identify source code as text.
- Fit pad controls to the available width and group question settings under Details.
- Keep API key owner information available on demand in Accounts.

## v0.6.0

- Keep common and active filters visible, with a button for the remaining filters.
- Simplify selection prompts and browser settings, and expand activity details on demand.
- Turn on account sync in General settings on each device after upgrading.
- Sync Interview and Screen credentials per account when you return to PadBuddy.
- Choose which copy to keep when two devices change the same account.

## v0.5.0

- Switch everyone in an active pad to a bank question from Pad Review.
- Create Screen campaigns with follow-up questions, domain IDs, product selection, automation, custom messages and a logo.
- Add matching MCP tools and options, including dry runs.
- Improve contrast for pad dates, selection hints and account status text.

## v0.4.4

- Fix a crash when reopening the main window with an existing account.
- Remove favourites from the app and widgets without deleting previously saved data.
- Make the General settings easier to select and improve contrast in MCP Server settings.
- Make pad owners and language names easier to read on visionOS.

## v0.4.3

- Fix a hang when recording or clearing MCP activity and keep existing history.
- Update the embedded server to Swift MCP SDK 1.0.
- Split the organization question list into a separate view to reduce compiler work.

## v0.4.2

- Fix a hang when the MCP server records activity or the app clears recent history.
- Keep the latest 30 events from the past 30 days and preserve existing activity files.
- Update the embedded server to Swift MCP SDK 1.0.

## v0.4.1

- Split the organization browser into smaller views so the release compiler can check each part separately.
- Include the Interview and Screen changes from the unpublished v0.4.0 build.

## v0.4.0

- Review private pad artifacts and load final file contents on demand.
- Add external questions to active pads and choose from live language and project options.
- Browse organization pads, questions, feedback and the question catalogue.
- Look up interviewers by email and check the account behind a Screen token.
- Review campaign insights, edit automation rules and inspect question playback events.

## v0.3.2

- Fix an accessibility inspection crash in selectable code previews.
- Align accessible detail controls with their visible buttons and selected state.
- Preview project-variant starter files and preserve binary-file metadata when editing.
- Restore signed update-feed generation for the resolved Sparkle release.
- Check resolved update tooling before packaging a release.

## v0.3.1

- Split Screen question detail rendering to keep universal release builds within the compiler time limit.
- Record a fresh macOS accessibility audit and accept updated audit records for same-day releases.

## v0.3.0

- Fix a toolbar layout crash when restoring the main window after relaunch.

- Create project environments directly from New Pad, including Python projects, React, and Django.
- Let connected assistants discover available environments and starter code before creating project pads.
- Support custom starter files for projects through the embedded MCP server.

## v0.2.1

- Improve account loading, snapshot isolation, cancellation, caching, and background refresh reliability.
- Render starter code from projects with multiple files.
  Improve editing for questions, pads, and Screen.
- Fix deep-link, widget, browser, navigation, persistence, and validation edge cases.
- Restore Vision Pro pad and question selection, rail accessibility, and account settings interactions.
- Add deterministic first-account loading coverage with a 100-pad performance budget.
- Repair isolated core UI verification and expand larger-text Vision simulator coverage.
- Harden release versioning, signing validation, packaging, update-feed integrity, and source provenance.

## v0.2.0

- Manage language and project-template variants from a question’s Variants pane, including starter files, hidden files, and reference solutions.
- Create Screen campaigns from selected or randomly ordered bank questions.
- Browse bank questions, inspect evaluations and insights, and create or edit supported question types with native forms.
- Upload gzip project archives for new project questions.
- Inspect typed Screen results and AI conversations, and export result archives.
- View Interview analytics, transcripts, and reviews.
- Configure Interview participants, candidate controls, question names, sharing, and database associations.
- Duplicate pads with explicit webhook delivery control.
- Update the Interview and Screen SDK and embedded MCP tools.
- Correct printing pagination, background cancellation and timeout scheduling, and persistence test isolation.

## v0.1.17

- Restored private package access in release builds with the package deploy key.

## v0.1.16

- Added authenticated package access to the release workflow.

## v0.1.15

- Fixed private Swift package resolution during direct releases.

## v0.1.14

- Added Spanish localization coverage and an accessibility release gate.
- Added Apple Watch support and hardened Foundation Models architecture guards.
- Stabilized archive, compiler, highlighted-code layout, and version validation paths.

## v0.1.13

- Simplified the product by retiring Saved Search, Smart Filter, Pad Evaluation, and interview templates.
- Improved macOS list/edit affordances, keyboard shortcuts, Screen workflows, browser routing, and iPad widget actions.

## v0.1.12

- Added App Store submission materials, Xcode Cloud archive support, and screenshot capture.
- Adopted remote PaginatedRESTClient and WhatsNewKit packages.
- Updated localization catalogs and reduced several Swift type-checking hot spots.

## v0.1.11

- Renamed the product to PadBuddy and added the unofficial-client disclaimer.
- Expanded widget creation support and fixed the encryption metadata for the App Store.
- Improved appearance controls, pad detail performance, previews, and design-system reuse.

## v0.1.10

- Added the Sparkle-free App Store target and source membership.
- Fixed widget backgrounds and removed a duplicate Info.plist.
- Moved linting to Linux and expensive release builds to nightly/manual CI.

## v0.1.9

- Fixed the widget New Pad action and small-widget rendering.

## v0.1.8

- Improved sidebar presentation and keyboard navigation.
- Refined Screen selection, New Pad routing, and launch seeding.
- Adopted the Liquid Glass app icon and tightened notarization and dead-code checks.

## v0.1.7

- Added pad Favorite context actions and broader section keyboard navigation.
- Fixed UI-test compatibility and stale DerivedData restoration.

## v0.1.6

- Stabilized CI build/test settings and Swift type-checking.
- Added Screen demo-data tests and adopted shared design-system packages.

## v0.1.5

- Removed the explicit Keychain access group from the Developer ID build.

## v0.1.4

- Fixed entitlement expansion so Developer ID builds launch correctly.

## v0.1.3

- Added another end-to-end Sparkle update-path release.

## v0.1.2

- Moved Sparkle update artifacts to the public releases repository while keeping source private.

## v0.1.1

Maintenance release.
Functionality matches v0.1.0.
This release adds the changelog and tests that a signed, notarized v0.1.0 install can detect, download, and install v0.1.1 via Sparkle.

## v0.1.0

First distributable release, shared directly (outside the Mac App Store).

- Developer ID signed, notarized, and stapled `.dmg` — opens Gatekeeper-clean on other Macs.
- In-app updates via Sparkle, with a signed `appcast.xml` published alongside each GitHub Release (the app checks `…/releases/latest/download/appcast.xml`).
