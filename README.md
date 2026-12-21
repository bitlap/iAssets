<p align="center"><img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets"></p>
<h1 align="center">iAssets</h1>
<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>
<p align="center">Track holdings, income and assets across currencies.</p>
<p align="center"><a href="https://bitlap.org/iAssets/">Website</a> · <a href="docs/README.md">Docs</a> · <a href="https://github.com/bitlap/iAssets/releases">Releases</a> · <a href="https://github.com/bitlap/iAssets/issues">Feedback</a></p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause License"></a>
</p>

iAssets is an open-source asset tracker for iPhone, iPad, and Android phones and tablets. See stocks, dividends, deposits and assets across currencies in one place.

| Platform | Store version | Beta |
| --- | --- | --- |
| iOS / iPadOS | [App Store](https://apps.apple.com/app/id6790114856) | [TestFlight](https://testflight.apple.com/join/ZwARcf86) |
| Android | Coming soon | [Get beta](https://github.com/bitlap/iAssets/releases) |

Beta testing requires no purchase. Android is not on Google Play yet; the App Store version is available outside mainland China.

## Features

- **Multiple accounts**: Track stock costs, dividends and closed positions by account.
- **Income analysis**: Plan dividends and interest, compare annual contributions year over year and review monthly income.
- **Multiple currencies**: Manage cash, deposits and custom assets, with allocation views and maturity reminders.
- **Read-only Binance**: View spot, futures and lead trader balances. No trading or transfers.

Data stays on your device, with biometrics, Home Screen widgets, and light and dark themes. iOS offers optional iCloud sync; Android cloud sync is not available yet.

## Screenshots

Beta previews with sample data. Select an image to enlarge it.

### iPhone

| Asset overview | Multiple accounts | Annual income |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-assets.webp" width="220" alt="Asset overview">](docs/images/iphone-17-pro/en-light-assets.webp) | [<img src="docs/images/iphone-17-pro/en-light-stocks.webp" width="220" alt="Multiple accounts">](docs/images/iphone-17-pro/en-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-annual.webp" width="220" alt="Annual income">](docs/images/iphone-17-pro/en-light-analysis-annual.webp) |

[iPad screenshots](docs/images/ipad-air-13/en-light-analysis-annual.webp) · [More iPhone screenshots](docs/images/iphone-17-pro)

### Android · Beta

| Asset overview | Multiple accounts | Annual income |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-assets.png" width="220" alt="Asset overview">](docs/images/android-beta/phone/en-light-assets.png) | [<img src="docs/images/android-beta/phone/en-light-stocks.png" width="220" alt="Multiple accounts">](docs/images/android-beta/phone/en-light-stocks.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-annual.png" width="220" alt="Annual income">](docs/images/android-beta/phone/en-light-analysis-annual.png) |

[Tablet screenshot](docs/images/android-beta/tablet/en-light-analysis-annual.png) · [More Android screenshots](docs/images/android-beta/phone)

## Use and develop

- **Get started**: [Demo guide](docs/first-use.md) · [Free limits and Pro](docs/pro.md) · [Calculations](docs/dividend-analysis.md)
- **Sync and backups**: Update all devices before syncing, restoring or using multiple accounts; see [compatibility requirements](docs/sync-storage.md#旧版与备份).
- **Develop and release**: [iOS](scripts/README.md) · [Android](docs/android.md) · [Release checklist](RELEASE_CHECKLIST.md) · [Android test installation](docs/android-testing.md)

Use Flutter 3.50.3 / Dart 3.14.3. Set up your environment using the platform guide, then choose the relevant run command:

```bash
flutter pub get
flutter run                    # iOS
flutter run --flavor internal  # Android beta
```

UI changes should support narrow screens, large text, RTL and both themes. Documentation and code comments are maintained in Chinese. Issues and PRs are welcome. Licensed under [BSD 3-Clause](LICENSE).
