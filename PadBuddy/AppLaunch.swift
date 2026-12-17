//
//  AppLaunch.swift
//  coderpad
//

import Foundation

/// One-time, app-global launch seeding that has no dependency on `NSApp` having
/// finished launching. Called once from `PadBuddyApp.init()` so it runs at process
/// launch regardless of which scene (if any) opens — unlike a scene `.task`, which
/// never fires in Dock-only / menu-bar-only presence modes where no window appears.
///
/// The genuinely AppKit-coupled, timing-sensitive launch work stays in
/// ``AppDelegate/applicationDidFinishLaunching(_:)`` (Dock activation policy and the
/// macOS Services provider), as does the Dock menu and the windowless keep-alive —
/// none of which have a SwiftUI scene equivalent (#286).
enum AppLaunch {
    /// Held for the app's lifetime: the sync bootstrap re-runs on every iCloud
    /// identity change until quit (#765).
    private static var identityObserver: (any NSObjectProtocol)?
    /// The pending identity-change sync bootstrap: bursts of identity
    /// notifications coalesce onto one restart instead of racing several (#1958).
    private static var cloudSyncRestartTask: Task<Void, Never>?
    /// Guards the launch seeding against re-entrance: a second `run()` (a future
    /// caller or lifecycle change) must not stack duplicate observers, monitors,
    /// and refreshers on top of the live ones (#1957).
    private static var hasRun = false

    /// Runs the launch seeding exactly once. `PadBuddyApp.init()` runs before the
    /// delegate's `applicationDidFinishLaunching(_:)`, so any preference migrations
    /// here are in place before the delegate reads them (e.g. `applyDockVisibility`).
    static func run() {
        // The unit-test host skips all launch side effects: background refreshers,
        // cloud sync, and monitors race test execution against live account and
        // cache loading (a use-after-free there crashed the host mid-suite, #978),
        // and they pollute the persisted state tests run against.
        guard !coderpadIsHostingUnitTests, !hasRun else { return }

        hasRun = true

        // Carry an existing "Hide Dock icon" choice into the new presence preference.
        // The delegate applies the resulting visibility once the app has launched.
        GeneralSettings.migratePresenceIfNeeded()
        // @AppStorage writes related settings independently. Repair invalid values and
        // impossible cross-key combinations before the menu bar, Dock, or MCP server
        // reads them (#1633).
        SettingsPreferenceRecovery.reconcile(.standard)
        // Carry an old on/off Dock-badge choice into the new scope preference (#399),
        // then seed the badge from whatever pads are already cached; it refreshes again
        // as each account's list loads.
        DockBadgeController.migrateScopeIfNeeded()
        #if !os(macOS)
            // iPad multi-file exports stage ZIPs under temporaryDirectory; sweep leftovers
            // from cancelled or crashed exporters so candidate code does not linger (#4665).
            PadExportDocument.sweepStagedArchives()
        #endif
        // The Dock badge only renders for an app granted the `.badge` capability
        // (macOS Monterey+, #317), so re-assert it when the badge is in use. Only
        // an already-answered request is refreshed: a persisted scope must not
        // trigger a first-time permission prompt at launch (#1961).
        if DockBadgeController.scope != .off {
            PadUpdateNotifier.shared.refreshBadgeAuthorizationIfDetermined()
        }
        DockBadgeController.refresh()
        // Warm each account's list caches from disk off the main actor, so the
        // first list render finds memory populated instead of doing a large JSON
        // read/decode inside body (#1769).
        for account in AccountsStore.shared.accounts {
            PadsCacheStore.shared.prewarm(account.id)
            QuestionsCacheStore.shared.prewarm(account.id)
        }
        // Register before the first sync so signing in during startup also triggers a refresh.
        identityObserver = NotificationCenter.default.addObserver(
            forName: .NSUbiquityIdentityDidChange, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in scheduleCloudSyncRestart() }
        }
        startCloudSync()
        // Keep the current account's pads fresh on a timer even when no window is open
        // and the menu is never clicked — the one state where nothing else fetches.
        // Writing to PadsCacheStore cascades to the widget snapshot and Dock badge.
        PadsBackgroundRefresher.shared.start()
        // Clean up caches, Spotlight, and open-history when a pad or
        // question deletion is broadcast — process-wide, so a delete from a
        // standalone detail window works even when no list view is mounted (#721).
        DeletionCleanup.start()
        // Watch network reachability so the app can drop into a read-only mode while
        // CoderPad is unreachable, surfacing an offline banner and disabling edits (#321).
        NetworkMonitor.shared.start()
        NetworkConstraintMonitor.shared.start()
        // Sweep Screen report PDFs a previous run staged for viewing but didn't get to
        // delete (quit before the scheduled removal fired) - they hold candidate data
        // and must not linger in temporary storage (#807).
        ScreenReportFiles.cleanUpLeftovers()
        // Adopt any Focus scope stack from a previous process and unwind it when Focus
        // is no longer active, so relaunch cannot strand an imposed account (#4643).
        ScopeToAccountFocusFilter.reconcileAtLaunch()
        // Become the notification-center delegate so taps on pad-update alerts route
        // back into the app. Posting itself is opt-in (see `PadUpdateNotifier`).
        PadUpdateNotifier.shared.register()
        // Start Sparkle's updater so scheduled background update checks run from
        // launch (#28). App Store builds must not link or embed Sparkle.
        #if !APP_STORE && canImport(BuddySparkleUpdater)
            SoftwareUpdater.shared.start()
        #endif
    }

    private static func scheduleCloudSyncRestart() {
        cloudSyncRestartTask?.cancel()
        cloudSyncRestartTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }
            startCloudSync()
        }
    }

    private static func startCloudSync() {
        #if os(iOS)
            CloudSyncStore.shared.configureUbiquityKeyValueStore(entitled: true)
        #endif
        CloudSyncStore.shared.start()
        PadOpenedStore.shared.syncFromCloud()
        PreferenceCloudSync.shared.start()
    }
}
