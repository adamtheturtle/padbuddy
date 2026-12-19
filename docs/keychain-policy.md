# Credential Keychain policy

PadBuddy stores account snapshots as generic-password items under the service `com.adamdangoor.padbuddy`.

The app deliberately does not set `kSecAttrAccessGroup` and none of its app or widget entitlements declares `keychain-access-groups`.
Credentials therefore remain in the app’s implicit signing-identity group and are not available to either Recent Pads widget.
Widget handoff uses the App Group’s non-secret snapshot files instead.

Local credentials use the legacy macOS Keychain through `BuddyAppKit.KeychainStore`, with the platform default for item accessibility.
The signed direct download embeds a Developer ID profile that authorizes the app identifier for synchronizable items.
The release script checks the team, certificate, identifier, distribution type, requested entitlements and expiration before signing.
A stable signed release can read its items after the user grants Keychain access; debug rebuilds may prompt again when their signature changes.

Enable account sync in General settings on each device, including after upgrading from 0.5.0.
PadBuddy reads older snapshots during migration and preserves local credentials.
Each account or removal has a separate synchronizable item under `com.adamdangoor.padbuddy.account-sync.v1`.
These items and enrollment markers use `kSecAttrAccessibleWhenUnlocked` without an explicit access group.
If the signing profile lacks access, sync reports an error and local storage remains available.
Use **Resolve Conflict** to choose between concurrent changes.
Disabling sync leaves copies in place.

`scripts/check-keychain-policy.swift` is run before Xcode Cloud archives.
It fails if any app or widget entitlement gains a Keychain sharing group, or if the app begins setting an explicit access group without an intentional policy and provisioning update.

Unit-test hosts and launches with `-uiTesting` use in-memory accounts and skip credential persistence and iCloud mirroring.
