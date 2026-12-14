//
//  check-dmg-launch.swift
//  PadBuddy
//

import AppKit

let url = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let configuration = NSWorkspace.OpenConfiguration()
configuration.createsNewApplicationInstance = true
configuration.activates = false
configuration.arguments = ["-uiTesting", "-ApplePersistenceIgnoreState", "YES"]

// Launch through the GUI session and only terminate the instance we started.
let deadline = Date().addingTimeInterval(30)
let existing = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
do {
    let app: NSRunningApplication = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    guard !existing.contains(app.processIdentifier), app.bundleURL?.resolvingSymlinksInPath() == url else {
        print("Launch Services returned a different application or an existing process.")
        exit(1)
    }

    while !app.isTerminated, !app.isFinishedLaunching, Date() < deadline {
        try await Task.sleep(for: .milliseconds(100))
    }
    let launched = app.isFinishedLaunching && !app.isTerminated && Date() < deadline
    if !app.isTerminated {
        app.terminate()
        let stop = Date().addingTimeInterval(5)
        while !app.isTerminated, Date() < stop {
            try await Task.sleep(for: .milliseconds(100))
        }
        if !app.isTerminated {
            app.forceTerminate()
        }
    }
    guard launched else {
        print("PadBuddy exited early or did not finish launching within 30 seconds.")
        exit(1)
    }

    print("PadBuddy finished launching from the mounted image.")
} catch {
    print("PadBuddy launch failed: \(error as NSError)")
    exit(1)
}
