<p align="center"><img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets"></p>
<h1 align="center">iAssets</h1>
<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>
<p align="center">Track holdings, income and assets across currencies.</p>
<p align="center">
  <a href="https://bitlap.org/iAssets/">Website</a> ·
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">Download on the App Store</a> ·
  <a href="https://testflight.apple.com/join/ZwARcf86">iOS TestFlight beta</a> ·
  <a href="https://github.com/bitlap/iAssets/releases">Android test APK</a> ·
  <a href="changelog/3.4.0.md#english">3.4.0 beta notes</a> ·
  <a href="#feedback-and-community">Feedback &amp; community</a>
</p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=Release" alt="Latest GitHub release"></a>
  <a href="#use-and-develop"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="Requires iOS 16 or later"></a>
  <a href="docs/android-testing.md"><img src="https://img.shields.io/badge/Android-7.0%2B_beta-3DDC84.svg" alt="Android 7.0 or later beta"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=CI" alt="Default branch CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause license"></a>
</p>

iAssets is an open-source asset tracker for iPhone, iPad, and Android phones and tablets. See stocks, dividends, deposits and assets across currencies in one place.

Beta testing requires no purchase. Android is not on Google Play yet; the App Store version is available outside mainland China.

## Features

- **Overview** — Check total assets, daily changes and the holdings heatmap. Drag along the [chart](docs/dividend-analysis.md) to see past balances at each day’s saved exchange rates.
- **Asset forecast (3.4 beta · Pro)** — Project balances 3 months to 5 years ahead using daily snapshots. Compare up to five of ten models and [backtest](docs/forecast.md) them against past balances.
- **Earnings calendar** — Check dividends and deposit interest in the [calendar](docs/dividend-analysis.md), record payments by account and compare income year over year.
- **Stocks** — Track costs, gains and dividends separately for each [trading account](docs/trading-accounts.md). Review [corporate actions](docs/corporate-actions.md) and keep your trade history after closing a position.
- **Crypto (Pro)** — View Binance spot, futures and lead trader balances with read-only API access. No trading or transfer permissions are needed. JSON backups exclude credentials.
- **Assets** — Track cash, deposits, investment products and [custom assets](docs/asset-categories.md). Set [maturity reminders](docs/asset-categories.md#到期提醒) and see how exchange rates affect your [balances by currency](docs/asset-categories.md#币种分布).
- **AI Explore (3.4 beta · Pro)** — Tap AI Explore at the top right of the Stocks card. Create agents and refresh feeds without a model. Schedule news, combined and trend reports separately with a tested model. Automatic reports are off by default. Each report keeps its citations and prompts. Try the free demo in the user guide. Model and search fees may apply. [Setup and local storage](docs/ai-explore/README.md)

Portfolio records stay on your device. The app supports biometrics, Home Screen widgets, and light and dark themes. iCloud sync is optional on iOS. Android cloud sync is not available yet.

## Screenshots

Beta previews with sample data. Select an image to enlarge it.

### iPhone

| Overview | Asset forecast · Pro | Earnings calendar |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/showcase/en-light-overview.webp" width="220" alt="Overview">](docs/images/iphone-17-pro/showcase/en-light-overview.webp) | [<img src="docs/images/iphone-17-pro/showcase/en-light-analysis-forecast.webp" width="220" alt="Asset forecast · Pro">](docs/images/iphone-17-pro/showcase/en-light-analysis-forecast.webp) | [<img src="docs/images/iphone-17-pro/showcase/en-light-analysis-calendar.webp" width="220" alt="Earnings calendar">](docs/images/iphone-17-pro/showcase/en-light-analysis-calendar.webp) |

| Stocks | Crypto · Pro | Assets |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/showcase/en-light-stocks.webp" width="220" alt="Stocks">](docs/images/iphone-17-pro/showcase/en-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/showcase/en-light-crypto.webp" width="220" alt="Crypto · Pro">](docs/images/iphone-17-pro/showcase/en-light-crypto.webp) | [<img src="docs/images/iphone-17-pro/showcase/en-light-assets.webp" width="220" alt="Assets">](docs/images/iphone-17-pro/showcase/en-light-assets.webp) |

[iPad screenshots](docs/images/ipad-air-13/showcase/en-light-overview.webp) · [More iPhone screenshots](docs/images/iphone-17-pro)

### Android · Beta

| Overview | Asset forecast · Pro | Earnings calendar |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-overview.png" width="220" alt="Overview">](docs/images/android-beta/phone/en-light-overview.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-forecast.png" width="220" alt="Asset forecast · Pro">](docs/images/android-beta/phone/en-light-analysis-forecast.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-calendar.png" width="220" alt="Earnings calendar">](docs/images/android-beta/phone/en-light-analysis-calendar.png) |

| Stocks | Crypto · Pro | Assets |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-stocks.png" width="220" alt="Stocks">](docs/images/android-beta/phone/en-light-stocks.png) | [<img src="docs/images/android-beta/phone/en-light-crypto.png" width="220" alt="Crypto · Pro">](docs/images/android-beta/phone/en-light-crypto.png) | [<img src="docs/images/android-beta/phone/en-light-assets.png" width="220" alt="Assets">](docs/images/android-beta/phone/en-light-assets.png) |

[Tablet screenshot](docs/images/android-beta/tablet/en-light-overview.png) · [More Android screenshots](docs/images/android-beta/phone)

## Feedback and community

| Channel | Use it for |
| --- | --- |
| [GitHub Issues](https://github.com/bitlap/iAssets/issues) | Bug reports and feature requests |
| [Email](mailto:dreamylost@outlook.com) | Contact the developer at dreamylost@outlook.com |
| [WeChat community (Chinese)](docs/images/community/wechat-admin.jpg) | Scan to add the administrator, mention iAssets, and request a group invitation |

<details>
<summary>WeChat community (Chinese): show the administrator's QR code</summary>

Add the administrator and mention **iAssets** to request a group invitation. Select the image to open the original.

<a href="docs/images/community/wechat-admin.jpg"><img src="docs/images/community/wechat-admin.jpg" width="280" alt="WeChat contact QR code for the iAssets group administrator"></a>

</details>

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
