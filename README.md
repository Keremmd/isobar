# Isobar

Isobar is an iPhone barometer that alerts you to fast pressure drops ahead. It reads the hourly sea-level
pressure forecast from Apple Weather for your approximate location. It shows the current reading, its trend and a
24-hour chart (48 hours with Pro), and it rates the next 12 hours Low, Moderate or High for a fast pressure drop. A
pressure change alert arrives before a risky window, so you can plan ahead. Log your headaches to track your
triggers: with Isobar Pro it learns the drop that matters to you after about 5 logged headaches. Home and lock
screen widgets and a Control Center control show the same reading and let you log a headache in one tap.

Everything stays on the device. There is no server, no account, no analytics and no ads. The location is rounded
to about 1 km before it is used.

> Isobar is not a medical device and does not provide medical advice. Talk to a doctor about your headaches.

## Requirements

- Xcode 27.2 (Swift 6, strict concurrency), iOS 18.0 or later, iPhone only.
- No third-party dependencies. `Packages/IsobarCore` is a local Swift package holding the pure logic (risk, alert
  planning, threshold learning, units, the WeatherKit call budget).

## Open or generate the project

The committed `Isobar.xcodeproj` works as is: open it and run the `Isobar` scheme.

The project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0.
Regenerate it after adding or removing files:

```sh
brew install xcodegen          # or download the 2.49.0 release and put the binary at tools/xcodegen/bin/xcodegen
xcodegen generate              # or: tools/xcodegen/bin/xcodegen generate
```

`tools/xcodegen/` is gitignored, so the binary isn't in the repository.

## Signing (Team ID)

`DEVELOPMENT_TEAM` is left empty in `project.yml`. Either set it there (under `settings.base`) and regenerate, or
pick your team under Signing & Capabilities for the `Isobar` and `IsobarWidgets` targets. Signing is automatic.

| Target | Bundle ID |
|---|---|
| Isobar (app) | `com.isobar.app` |
| IsobarWidgets (widgets and the Control Center control) | `com.isobar.app.widgets` |
| App Group shared by both | `group.com.isobar.app` |

If you use other bundle IDs, change them in `project.yml`, both `.entitlements` files, `Shared/AppGroup.swift`
and the product IDs in `Isobar/Isobar.storekit` and `Isobar/Services/Store.swift`.

## WeatherKit and the App Group

In the Apple Developer portal, under Certificates, Identifiers & Profiles → Identifiers:

1. Register both App IDs, `com.isobar.app` and `com.isobar.app.widgets`.
2. Give both of them the **App Groups** capability with `group.com.isobar.app`.
3. Turn on **WeatherKit** for `com.isobar.app` only, on both the Capabilities tab and the App Services tab.
   Only the app calls WeatherKit (`Isobar/Isobar.entitlements`). The widget extension (`com.isobar.app.widgets`)
   reads the App Group cache and never calls the network, so it needs the App Group but not WeatherKit.
4. Wait up to 30 minutes after enabling WeatherKit before the first request succeeds.

Without a team or the WeatherKit capability, a DEBUG simulator build falls back to sample data. Today then shows
"Sample data" where the Apple Weather attribution would be.

## StoreKit testing

`Isobar/Isobar.storekit` defines the subscription group **Isobar Pro** with `com.isobar.app.pro.monthly` ($2.99 per
month) and `com.isobar.app.pro.yearly` ($19.99 per year), each with a 1-week free trial. The `Isobar` scheme's Run
action uses it, so purchases in the simulator go to the local StoreKit test environment. Use Debug → StoreKit →
Manage Transactions to refund, expire or clear purchases. Unit tests and the paywall UI tests start their own
`SKTestSession` from the same file.

## DEBUG launch arguments

DEBUG builds read these launch arguments (`Isobar/DebugLaunch.swift`, `Isobar/Services/WeatherSource.swift`). None of
them are compiled into Release, which always uses WeatherKit.

| Argument | Effect |
|---|---|
| `-mockWeather` | Uses the built-in sample weather instead of WeatherKit. |
| `-mockScenario calm\|moderate\|high` | With `-mockWeather`, picks the shape: no drop (Low), a 4 hPa drop that began 3 h ago (Moderate), or a 7 hPa drop that began 2 h ago (High). Without it, a 7 hPa drop starts tomorrow at noon. |
| `-debugNow <ISO 8601 date>` | Stops the clock at that instant for the refresh, the sample weather and Today, e.g. `-debugNow 2026-12-09T08:00:00+03:00`. It starts from a clean slate: the cached forecast, pressure history, call budget, planned alerts and headache log are dropped, and the location and settings are kept. Use a past date; alerts are scheduled only for the future. |
| `-seedLocation Austin` | Stores Austin, TX as a manual location. |
| `-seedHeadaches N` | Replaces the headache log with N entries spread over the past 20 days. |
| `-debugPro` | Treats the user as subscribed. |
| `-openSheet log\|history\|settings\|paywall` | Opens that sheet on Today at launch, after onboarding. |
| `-resetOnboarding` | Shows onboarding again. |
| `-skipOnboarding` | Marks onboarding as done. |
| `-disableAnimations` | Turns UIKit and SwiftUI animations off, so UI tests see settled screens. |
| `-noStoreKit` | Leaves StoreKit alone at launch (also automatic when the app hosts IsobarTests). |
| `-widgetGallery free\|pro\|empty-stale` | Shows every widget view at its real size instead of Today. |
| `-mockSensor` | Shows a fixed barometer reading on devices without a sensor (the simulator). |

For example, a High-risk Today screen at a fixed time:

```
-mockWeather -mockScenario high -seedLocation Austin -mockSensor -skipOnboarding -debugNow 2026-12-09T08:00:00+03:00
```

The app also handles the URL `isobar://pro`, which the locked widgets open to show the paywall.

## Tests

```sh
# Pure logic
swift test --package-path Packages/IsobarCore

# App unit tests and UI tests (accessibility audits, onboarding journey) on a simulator
xcodebuild test -project Isobar.xcodeproj -scheme Isobar -destination 'platform=iOS Simulator,name=iPhone 17'

# One suite at a time
xcodebuild test … -only-testing:IsobarTests
xcodebuild test … -only-testing:IsobarUITests/AccessibilityAuditTests
```

- The UI accessibility audits are slow (about 1 to 2 minutes per test).
- `OnboardingJourneyTests` expects a first launch: uninstall the app, run `xcrun simctl privacy <device> reset all`,
  and set a simulated location (`xcrun simctl location <device> set 30.27,-97.74`) before running it.
- The first StoreKit purchase test after a fresh install can fail fast while the simulator's StoreKit daemon binds
  to the test environment. Run it again.

## App icon

`tools/icon/make-icon.swift` draws the icon with CoreGraphics: a brass aneroid dial over a face of isobars, with the
needle swung toward low pressure. Regenerate it with:

```sh
swift tools/icon/make-icon.swift Isobar/Resources/Assets.xcassets/AppIcon.appiconset
```

It writes the opaque 1024×1024 icon plus the dark and tinted variants.

## App Store Connect checklist

- [ ] Sign the **Paid Apps** agreement and fill in banking and tax details.
- [ ] Apply for the **App Store Small Business Program** (15% commission).
- [ ] Create the app record with bundle ID `com.isobar.app`.
- [ ] Create the subscription group **Isobar Pro** with two auto-renewable subscriptions:
  - `com.isobar.app.pro.monthly`: $2.99 per month, with a 1-week free trial introductory offer.
  - `com.isobar.app.pro.yearly`: $19.99 per year, with a 1-week free trial introductory offer.
- [ ] Host `docs/legal/privacy.md` and `docs/legal/terms.md` at a public URL (for example GitHub Pages). Enter the
  privacy policy URL in App Store Connect, and the terms URL as the EULA or in the description. The app also shows
  both documents in-app, from the bundled copies.
- [ ] App Privacy: no data collected. Location is used on device, and an approximate (about 1 km) coordinate goes
  to Apple Weather and Apple Maps.
- [ ] Privacy manifests: `Isobar/PrivacyInfo.xcprivacy` (no tracking, no data collected, `UserDefaults` for
  `CA92.1`, the onboarding flag) and `IsobarWidgets/PrivacyInfo.xcprivacy` (no tracking, no data collected, no
  required-reason APIs). Update them before adding any other required-reason API (file timestamps, boot time, disk
  space, App Group `UserDefaults`).
- [ ] Upload screenshots, then submit the subscriptions together with the first build.

### Store metadata

| Field | Value |
|---|---|
| Name | Barometer: Pressure Headache |
| Subtitle | Migraine & Sinus Weather Alert |
| Keywords | barometric,forecast,tracker,altimeter,weather,diary,trigger,relief,storm,app |

## On-device checks before release

The simulator can't cover these. Check each one on a real iPhone with a signed build:

- [ ] **Background refresh.** Pause in the debugger after launch and run
  `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.isobar.app.refresh"]`,
  then continue. The log shows "Background refresh started/finished", and the widgets update.
- [ ] **Real WeatherKit data.** Today shows the Apple Weather logo and legal link, not "Sample data".
- [ ] **Widget "Log headache" button.** Tap it in the medium widget, then open the app: History shows the new entry.
- [ ] **Control Center control.** Add "Log Headache" to Control Center, tap it, and check History.
- [ ] **Location follows you.** With "Current location" chosen (not a searched city), travel more than 25 km (or
  set a simulated location in Xcode), then bring Isobar to the foreground. Today shows the new place name and a fresh
  forecast, and the alerts are planned again. A searched city never changes.
- [ ] **Notifications off.** Deny notifications (or tap "Not now" in onboarding). Settings shows the alerts switch
  off with "Open Settings" (or "Turn on alerts"), never on.
- [ ] **Notifications.** Allow alerts and wait for a forecast with a Moderate or High window. Check that one alert
  arrives per window, no more than two a day, and none during quiet hours (22:00–07:00 by default).
- [ ] **StoreKit sandbox.** With a sandbox Apple Account, buy a subscription (trial), check that Pro unlocks the 48 h
  chart and the widgets, then delete and reinstall the app and use Restore Purchases.
- [ ] **Barometer sensor card.** On an iPhone with a barometer, Today shows "iPhone barometer" with a live reading.

## Medical disclaimer

Isobar is not a medical device and does not provide medical advice. Talk to a doctor about your headaches.
