# visionOS UI smoke

The opt-in smoke covers a narrow first-run welcome window, the default seeded three-column window, and Settings → Accounts.
Each state is attached to the result bundle as a retained screenshot.

Run it from the Actions tab with **CI → Run workflow**.
The `visionOS UI smoke` job discovers an available Apple Vision Pro simulator and uploads `VisionSmoke.xcresult`.

To run the same targeted suite locally, substitute an available simulator name:

```sh
scripts/run-xcodebuild.sh VisionSmoke.log test \
  -quiet \
  -showBuildTimingSummary \
  -project PadBuddy.xcodeproj \
  -scheme PadBuddy \
  -testPlan VisionSmoke \
  -destination 'platform=visionOS Simulator,name=Apple Vision Pro' \
  -resultBundlePath VisionSmoke.xcresult \
  -only-testing:PadBuddyUITests/CoderpadVisionUITests
```

## PadBuddy 0.6.2 simulator review

On 19 December 2026 all five tests passed on the dedicated Apple Vision Pro simulator with visionOS 27.0 and Xcode 27.3.
A separate diagnostic run confirmed Reduce Transparency was enabled and captured 11 full scenes with Increase Contrast enabled.
The narrow window showed the list, and the two wider windows also showed the detail pane.
The review covered welcome, pad overview, question detail, Accounts and the account editor.
The large-text checks requested both appearances at 640×520, 1040×720 and 1440×900.

Both appearances produced similar gray panels in a bright room.
Dark spatial surroundings, headset interaction and spoken feedback still need verification in [#3323](https://github.com/adamtheturtle/padbuddy/issues/3323).
The [hosted large-text run](https://github.com/adamtheturtle/padbuddy/actions/runs/50524017532) could not match its simulator destination.
The passing results came from the dedicated simulator.

## Hosted simulator selection

Each hosted test job creates a fresh Apple Vision Pro simulator using a headset profile supported by the selected Xcode SDK runtime.
The job waits for boot and the application registry, then gives Xcode up to four minutes to discover that exact device.
It removes the temporary device after collecting the test bundle.
