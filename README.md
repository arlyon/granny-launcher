# Granny Launcher

An Android home screen for people who want to call family, read messages and find their favourite apps without hunting through menus. A trusted helper can set it up, then leave the everyday controls in familiar places.

**[Try the interactive guide](https://arlyon.github.io/granny-launcher/)** · [Download the Android APK](https://github.com/arlyon/granny-launcher/releases/download/latest/app-release.apk) · [Releases](https://github.com/arlyon/granny-launcher/releases)

[![The interactive guide beside Granny Launcher’s home screen with quick dial, favourite apps and a red Hold for SOS button](docs/tour.png)](https://arlyon.github.io/granny-launcher/)

Choose a heading in the guide to open that part of the phone, or use the phone and watch the guide follow along. The Flutter preview uses fictional data. It can’t place calls, send texts or change your device settings.

## Everyday use

- **Home** keeps the time, weather, battery level, up to six favourite contacts and pinned apps together. Choose from five text sizes.
- **Messages** brings conversations and missed calls together. Other notifications go to **Updates**.
- **[Emergency help](https://arlyon.github.io/granny-launcher/#sos)** takes a two-second hold. Release early to cancel. On a configured phone, the launcher attempts to call your chosen contact and text them your location if available. Delivery depends on permissions and connectivity. This is not a replacement for emergency services.
- **Church mode** can quiet the phone at selected locations.

## Installation

1. [Download the APK](https://github.com/arlyon/granny-launcher/releases/download/latest/app-release.apk) on the Android phone and open it. Android may ask you to allow installation from your browser.
2. In Android Settings, choose **Apps → Default apps → Home app → Granny Launcher**. Menu names vary by phone.
3. Tap **Home ten times within five seconds**. Enter `1996` to open **Admin Settings**. [Try the lock in the browser](https://arlyon.github.io/granny-launcher/#lock).
4. Pin contacts and apps, choose a readable text size and add an SOS number with the contact’s agreement. Check **Setup and permissions** for the features you want to use.

The current PIN is fixed and public. It helps prevent accidental edits, not unauthorised access. It doesn’t replace Android’s screen lock.

## Permissions and data

Notification access lets the launcher read messages and alerts. Contacts, phone and SMS permissions support quick dial and emergency help. Location can be used for SOS, local weather and Church mode. Weather requests send approximate coordinates to [Open-Meteo](https://open-meteo.com/). The launcher checks GitHub for updates.

### Optional managed-device setup

Kiosk controls and silent installation require Android Device Owner privileges. **You don’t need these for ordinary use.** Only provision a dedicated device you administer. Android may require a fresh device without accounts, and removing management can require a reset.

```sh
adb shell dpm set-device-owner com.example.granny_launcher/.DeviceAdminReceiver
```

## Development

```sh
flutter pub get
flutter analyze
flutter test
flutter run                       # Android device
flutter run -d chrome -t lib/tour.dart  # Interactive web guide
```

The [Pages workflow](.github/workflows/pages.yml) builds the guide from `web/` and `lib/tour.dart`. It publishes to GitHub Pages separately from the Android release workflow.
