# Signalwise permissions

Signalwise asks for one macOS privacy permission, Location, and only when the person chooses to show
network names. Everything below matches `Signalwise/Resources/Signalwise.entitlements` (generated from
`project.yml`) and the usage strings in `Info.plist`.

| Capability | Mechanism | Why | When it is used |
| --- | --- | --- | --- |
| Read Wi-Fi scans and the connection (CoreWLAN) | App Sandbox allows it; no entitlement | The app's whole job | While the window is visible (or with background scanning on), at the chosen interval |
| Network names, access point addresses, beacon details | Location Services (TCC), `com.apple.security.personal-information.location`, `NSLocationUsageDescription`, `NSLocationWhenInUseUsageDescription` | macOS withholds these from apps without Location access | Requested only when the person clicks Show Names / Allow Location; never at launch |
| CSV export | `com.apple.security.files.user-selected.read-write` (save panel) | Writing the file the person picks | File › Export Table as CSV… |
| Updates, Report a Problem, membership sign-in | `com.apple.security.network.client` | MaclovingKit's Sparkle feed and support links | Sparkle's scheduled checks; Signalwise itself makes no network connections |
| Sparkle installer from inside the sandbox | `com.apple.security.temporary-exception.mach-lookup.global-name` for `com.macloving.signalwise-spks` and `-spki`, `SUEnableInstallerLauncherService` | Sparkle 2's sandboxed install path | Only when installing an update |
| Shared Macloving sign-in | `keychain-access-groups` `$(AppIdentifierPrefix)com.airlystudio.macloving` | MaclovingKit's membership token, shared by Macloving apps | Only if Signalwise becomes a membership app |
| Hardened Runtime | Build setting | Required for notarization | Always |

Not used: Full Disk Access, Accessibility, Input Monitoring, Screen Recording, Bluetooth, notifications,
launch at login, administrator rights, helpers.

## Location, precisely

- Signalwise calls `CLLocationManager.requestWhenInUseAuthorization()` once, when asked to, and reads
  `authorizationStatus`. It never calls `startUpdatingLocation`, `requestLocation` or any API that returns a
  position, never stores or sends one, and says so in the onboarding, the banner and Settings.
- Without the permission the app still shows every network's channel, width, band and signal, with names,
  addresses, noise and beacon details hidden, and explains how to grant it.
