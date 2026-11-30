# FocusShield

A native iOS app with two modes, built on Apple's Screen Time APIs:

- **Personal Focus Mode** (adult): adds friction between you and the apps you open on autopilot.
- **Parental Guardian Mode**: schedules and unlocks on a child's device, protected by a parent passcode.

SwiftUI, iOS 16.0+, Swift 5.9+ (Swift 5 language mode), no third-party dependencies.

> **Status:** this source was written without access to a Mac or Xcode. It has **not yet been
> compiled or run**. Expect to fix some build errors on the first build, then follow the
> [device test checklist](#7-device-test-checklist).

## Project layout

```
App/          FocusShieldApp, AppState (all rule changes go through it)
Core/         Managers and services
Models/       Data types and the pure shield decision logic
Views/        Onboarding, Dashboard, Schedules, Settings, Friction, Components
Extensions/   DeviceActivityMonitor, ShieldConfiguration, ShieldAction
Resources/    Entitlements and privacy manifest
Tests/        XCTest unit tests
project.yml   XcodeGen specification
```

| Target | Bundle ID | Principal class |
|---|---|---|
| `FocusShield` | `com.focusshield.app` | |
| `FocusShieldMonitor` | `com.focusshield.app.monitor` | `DeviceActivityMonitorExtension` |
| `FocusShieldConfig` | `com.focusshield.app.shieldconfig` | `ShieldConfigurationExtension` |
| `FocusShieldAction` | `com.focusshield.app.shieldaction` | `ShieldActionExtension` |

### How the pieces fit

The app and the extensions share state in the App Group `group.com.focusshield.app`.
Nothing applies or removes a shield directly from a single event. Instead `ShieldEngine`
re-evaluates all sources (manual lock, schedules, emergency lock, daily limit, unlock passes)
with `ShieldPolicy` and writes the result to the `FocusShieldStore` managed settings store.
That way one schedule ending cannot remove a shield that another still requires.

## Requirements

- A Mac with a current version of Xcode.
- A paid Apple Developer Program membership (Family Controls is not available to free teams).
- A physical iPhone or iPad on iOS 16 or later. Shields do not work in the Simulator.

## 1. Quick start with XcodeGen (recommended)

```sh
brew install xcodegen
cd FocusShield
xcodegen generate
open FocusShield.xcodeproj
```

Set `DEVELOPMENT_TEAM` in `project.yml` (or choose your team under **Signing & Capabilities**
for all four targets), then do sections 3 and 4. Re-run `xcodegen generate` after adding files.

If the identifiers are already taken, replace `com.focusshield` everywhere, including
`AppGroupStorage.appGroupID`, the entitlements file and the product IDs in `SubscriptionManager`.

## 2. Manual setup in Xcode

Skip this if you used XcodeGen.

1. **File > New > Project > iOS App.** Name `FocusShield`, interface SwiftUI, bundle ID
   `com.focusshield.app`. Set **Minimum Deployments** to iOS 16.0. Delete the generated
   `ContentView.swift` and app file.
2. Add the three extensions with **File > New > Target**, choosing these templates and names:

   | Template | Product name |
   |---|---|
   | Device Activity Monitor Extension | `FocusShieldMonitor` |
   | Shield Configuration Extension | `FocusShieldConfig` |
   | Shield Action Extension | `FocusShieldAction` |

   Set each bundle ID as in the table above and each deployment target to iOS 16.0.
3. Replace each template's Swift file with the file from the matching folder in `Extensions/`.
   Check that `NSExtensionPrincipalClass` in each extension's `Info.plist` is
   `$(PRODUCT_MODULE_NAME).<principal class from the table>`, and that
   `NSExtensionPointIdentifier` is:
   - Monitor: `com.apple.deviceactivity.monitor-extension`
   - Config: `com.apple.ManagedSettingsUI.shield-configuration-service`
   - Action: `com.apple.ManagedSettings.shield-action-service`
4. Drag `App`, `Core`, `Models`, `Views` and `Resources/PrivacyInfo.xcprivacy` into the project.
5. Set **Target Membership** (File inspector):

   | Files | App | Monitor | Config | Action |
   |---|:-:|:-:|:-:|:-:|
   | `Models/*` | ✓ | ✓ | ✓ | ✓ |
   | `Core/AppGroupStorage`, `ShieldManager`, `ScheduleManager`, `ShieldEngine`, `NotificationHelper` | ✓ | ✓ | ✓ | ✓ |
   | `Resources/PrivacyInfo.xcprivacy` | ✓ | ✓ | ✓ | ✓ |
   | `Core/AuthorizationService`, `BiometricManager`, `KeychainStore`, `SubscriptionManager`, `PreviewMocks` | ✓ | | | |
   | `App/*`, `Views/*` | ✓ | | | |

6. Add `NSFaceIDUsageDescription` to the app's `Info.plist`.
7. In Build Settings use **Swift Language Version 5**. If your Xcode offers **Default Actor
   Isolation**, set it to `nonisolated` for every target.
8. Optionally add a **Unit Testing Bundle** target named `FocusShieldTests` and add `Tests/*`.

## 3. Configure the App Group

1. In [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list),
   under **Identifiers**, switch the filter to **App Groups** and register `group.com.focusshield.app`.
2. For **all four targets** in Xcode: **Signing & Capabilities > + Capability > App Groups**,
   and tick `group.com.focusshield.app`.

If one target is missing the group, its shields or buttons silently see empty data.

## 4. Enable Family Controls

### Development

For **all four targets**: **Signing & Capabilities > + Capability > Family Controls**.
This adds `com.apple.developer.family-controls`. All targets can share
`Resources/FocusShield.entitlements` (set **Code Signing Entitlements** to that path).

### Distribution (TestFlight and App Store)

Distribution needs Apple's approval, which can take weeks, so request it early.

1. The Account Holder submits the
   [Family Controls distribution request](https://developer.apple.com/contact/request/family-controls-distribution)
   **for each of the four bundle IDs**.
2. After approval, open each App ID in the Developer Portal and enable
   **Family Controls (Distribution)**.
3. Regenerate the distribution provisioning profiles.

## 5. Subscriptions

In App Store Connect create one subscription group with two auto-renewable subscriptions:

| Product ID | Price | Introductory offer |
|---|---|---|
| `com.focusshield.app.pro.annual` | $49.99 per year | 14-day free trial |
| `com.focusshield.app.pro.weekly` | $4.99 per week | none |

For local testing, create a **StoreKit Configuration File** in Xcode with the same IDs and select
it under **Scheme > Run > Options**. The Simulator uses a mock store.

The **7-day reverse trial** is separate and handled by the app: full access from onboarding with
no payment details. The start date is kept in the keychain, so reinstalling does not reset it.

| | Free plan | Trial or Pro |
|---|---|---|
| Active schedules | 1 | 12 |
| Strict Mode, Prevent App Removal | no | yes |
| Friction levels 2 and 3 | no | yes |
| Breathing shield, emergency lock, daily limit | yes | yes |

## 6. Previews, Simulator and tests

Previews and the Simulator use the mocks in `Core/PreviewMocks.swift`, so screens are designed to
render without entitlements. The preview parent passcode is `1234`. Run tests with **⌘U** on a
Simulator.

## 7. Device test checklist

The mocks cannot prove any Screen Time behaviour. Verify on real hardware:

- [ ] Authorization succeeds and the picker lists apps.
- [ ] The manual shield appears over a selected app, a selected category and a website.
- [ ] A 15-minute schedule applies and clears with FocusShield force-quit.
- [ ] An overnight schedule, on a day it should run and a day it should not.
- [ ] Breathe > Continue > Unlock, and the shield returns after 5 minutes.
- [ ] Levels 2 and 3: the notification arrives and opens the challenge.
- [ ] Parental mode on a child account: PIN approval for 5, 15 and 60 minutes.
- [ ] The daily limit locks at the threshold and clears the next day.
- [ ] Emergency lock ends on its own.
- [ ] Prevent App Removal hides the delete option and is restored when turned off.

## Platform limits that shape the design

These come from Apple's APIs. Some differ from what you might first expect.

| Limit | What FocusShield does |
|---|---|
| A shield is a fixed template: no custom views, animation or live timer. | The breathing ring is a still image that redraws when a button is tapped (`.defer`). The animated version is in the app. |
| Shield extensions cannot open the app, show a PIN pad or run Face ID. | **Enter Parent PIN** and harder challenges post a local notification. The user taps it, or opens FocusShield. With notifications off, they must open the app themselves. |
| Schedules must be at least 15 minutes long. | The editor enforces it. Five-minute passes are registered as an interval that started in the past. |
| Background callbacks can be late, early or occasionally missed. | Evaluation tolerates early calls, and the app re-applies the correct state whenever it opens. |
| At most 20 monitored activities. | 12 schedules, the rest reserved for passes and limits. |
| At most 50 individual apps and 50 websites can be shielded. | The picker blocks larger selections and suggests categories. |
| **Prevent App Removal** blocks deleting *every* app, not only FocusShield. | The toggle says so. |
| In individual mode the user can still revoke access in iOS Settings, which removes all restrictions. | Strict Mode and emergency locks add friction. They are not tamper-proof for adults. |
| `.child` authorization only works on a device signed in to a child account in Family Sharing. | Parental mode is configured **on the child's device**. There is no remote control from a parent's phone. |
| Biometrics identify whoever is enrolled on the device. | Face ID fallback is off by default, with a warning, and disables itself if enrolment changes. |
| Usage thresholds before iOS 17.4 ignore time used before monitoring started. | Changing the limit on those versions restarts the count. |

## Before you submit

- Replace the placeholder Terms and Privacy URLs in `LegalLinks` (`Core/SubscriptionManager.swift`).
- Add an app icon asset catalog.
- Substantiate or reword the onboarding claim "Reclaim 2.5 hours every day". App Review and
  advertising rules can require evidence for it.
- Review App Review Guideline 5.5 and the Family Controls terms for parental-control apps.
