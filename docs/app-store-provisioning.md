# Validate App Store distribution configuration

Xcode Cloud owns App Store Connect uploads.
The GitHub App Store workflow deliberately disables signing and only validates archive contents; its success does not verify paid-team certificates, provisioning or upload permission.

When Xcode Cloud supplies `CI_APP_STORE_SIGNED_APP_PATH`, the post-build script checks the signed export for the paid team and the PadBuddy bundle identifier.
An archive without that export leaves distribution signing unverified.
To check a downloaded signed app, archive, IPA, installer package or export directory, run the validator locally.

```sh
python3 scripts/check-appstore-provisioning.py /path/to/PadBuddy.pkg --team 6L9H6Q8CUF --bundle com.adamdangoor.padbuddy
```

The check verifies the code signature, distribution certificate type, embedded profile expiration, team and exact application identifier (including legacy prefixes), debugger restrictions, and Mac App Store sandbox entitlement.
It rejects development, ad hoc and enterprise profiles.
With `--bundle`, it also checks the widget on both platforms and the Watch companion on iOS.
Run it separately for each platform's signed export.
An unsigned archive, a development build or a simulator build cannot satisfy this gate.

Record the source commit, Xcode Cloud build URL, archive platform, team ID and successful command output in the release record before assigning the build to a TestFlight group.
Then verify App Store Connect has accepted that build and completed processing.
Do not copy signing keys or profile contents into the release record.

This offline check does not establish that App Store Connect agreements are current or that the operator has upload and TestFlight permissions; verify those in App Store Connect.
If the signed archive is unavailable, leave distribution verification pending.
Fixture validation is available with `python3 scripts/test-appstore-provisioning.py`.

Apple documents why an [App ID prefix can differ from the team ID](https://developer.apple.com/library/archive/technotes/tn2311/).
The validator checks both independently.

## If macOS export fails after a successful archive

Check that Xcode has an active account for the paid team.
The App Store profile for `com.adamdangoor.padbuddy` must include iCloud key-value storage and the `group.com.adamdangoor.padbuddy` app group.
The widget needs its own App Store profile for `com.adamdangoor.padbuddy.RecentPadsWidget` with access to that group.
If the profiles predate those capabilities, refresh them before exporting again.
Keep the app and widget entitlements intact.

## If the iOS archive has no App Store export method

Check that `Products/Applications` contains only the iOS app.
The Watch target must use `SKIP_INSTALL = YES` so its app appears only inside the iOS app's `Watch` directory.
The companion needs an App Store profile for `com.adamdangoor.padbuddy.watchkitapp` in addition to the app and widget profiles.
