<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets icon">
</p>

<h1 align="center">iAssets</h1>
<p align="center">English · <a href="README.md">简体中文</a></p>
<p align="center">Track stocks, dividends and crypto. See your portfolio and other assets in one app.</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">Download on the App Store</a> ·
  <a href="changelog/3.0.0.md#english">Changelog</a> ·
  <a href="docs/README.md">Documentation (Chinese)</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">Feedback</a>
</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856"><img src="https://img.shields.io/badge/App%20Store-Download-0D96F6.svg?logo=apple&amp;logoColor=white" alt="Download on the App Store"></a>
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=Release" alt="Latest GitHub release"></a>
  <a href="#run-locally"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="Requires iOS 16 or later"></a>
  <a href="#features"><img src="https://img.shields.io/badge/Languages-33-2EA44F.svg" alt="33 interface languages"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=CI" alt="Default branch CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause license"></a>
</p>

iAssets is an open-source personal asset tracker for iOS, with 33 interface languages, light and dark themes, and iPad support. The app is available outside mainland China.

## Features

- **Stocks and funds**: Search, trade and dividend records, position adjustments, dividend summaries and return charts.
- **Analysis**: Holdings and market allocation, annual dividend receipts, a dividend calendar and dividend history. Filter upcoming schedules by date range; public announcements and actual receipts are kept separate. See [data sources and calculations](docs/dividend-analysis.md).
- **Crypto**: Connect to Binance with read-only access to view spot, futures and lead-trading assets. No trading or transfers.
- **Other assets**: Cash, deposits, investment products and custom categories, with sorting, deposit renewals and activity history.
- **Data and privacy**: Local storage, optional iCloud sync, backup and restore, app lock, hidden amounts and iOS widgets.

The free plan supports up to 3 stocks, 3 asset categories and 3 assets per category. Pro unlocks unlimited entries, crypto, import/export and custom stocks. See [Pro details](docs/pro.md) for subscriptions, lifetime purchases and legacy-user eligibility. Crypto credentials stay in the device Keychain and are excluded from sync and exports.

Quotes and valuations are for record-keeping reference. Holdings P&L covers stocks you still hold, including their partial sales; it is not a complete account return history. Record cash from sales separately. See the [documentation index](docs/README.md) for calculations, compatibility and limitations.

## Screenshots

Product images combine real simulator screenshots, demo data and feature headings. English, Simplified Chinese and Traditional Chinese versions cover iPhone and iPad. See the [image manifest](docs/images/manifest.json) for capture and rendering provenance.

| Stock holdings | Cash and deposits | Dividend calendar |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-stocks.webp" width="220" alt="Stock holdings">](docs/images/iphone-17-pro/en-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/en-light-assets.webp" width="220" alt="Cash and deposits">](docs/images/iphone-17-pro/en-light-assets.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-calendar.webp" width="220" alt="Dividend calendar">](docs/images/iphone-17-pro/en-light-analysis-calendar.webp) |

| Annual dividends | Holdings allocation | Read-only crypto |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-analysis-annual.webp" width="220" alt="Annual dividends">](docs/images/iphone-17-pro/en-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-holdings.webp" width="220" alt="Holdings allocation">](docs/images/iphone-17-pro/en-light-analysis-holdings.webp) | [<img src="docs/images/iphone-17-pro/en-light-crypto.webp" width="220" alt="Read-only crypto">](docs/images/iphone-17-pro/en-light-crypto.webp) |

## Run locally

Requires macOS, Xcode and a compatible Flutter SDK (CI baseline: 3.44.4). Minimum deployment target: iOS 16.

```bash
git clone https://github.com/bitlap/iAssets.git
cd iAssets
flutter pub get
cp ios/Config.example.xcconfig ios/Config.xcconfig
# Set your DEVELOPMENT_TEAM in the configuration.
flutter run
```

See the [iOS release guide](scripts/README.md) and [release checklist](RELEASE_CHECKLIST.md) for signing, builds and validation. UI contributions should support narrow screens, large text, RTL layouts and both themes. Project documentation and code comments are maintained in Chinese.

Licensed under the [BSD 3-Clause License](LICENSE). Issues and pull requests are welcome.
