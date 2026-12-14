<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets icon">
</p>

<h1 align="center">iAssets</h1>
<p align="center">English · <a href="README.md">简体中文</a></p>
<p align="center">Track holdings. Record dividends. Bring your assets together.</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">Download on the App Store</a> ·
  <a href="changelog/3.1.0.md#english">Changelog</a> ·
  <a href="docs/README.md">Documentation (Chinese)</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">Feedback</a>
</p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=Release" alt="Latest GitHub release"></a>
  <a href="#run-locally"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="Requires iOS 16 or later"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=CI" alt="Default branch CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause license"></a>
</p>

iAssets is an open-source personal asset tracker for iPhone and iPad. Bring stocks, funds, Binance assets, cash and deposits together, see your allocation, and view totals in your chosen currency.

## Features

- **Track stock holdings**: Search stocks and funds across markets, record trades, adjust share counts and costs, swipe through [stock splits, reverse splits and dividends](docs/corporate-actions.md), and view market values, holdings P&L and return charts.
- **Plan for dividends and record payments**: Filter the dividend calendar by date, review annual and monthly after-tax receipts, and explore holdings and market allocation. Public announcements stay separate from payments you record.
- **View Binance assets with read-only access**: Connect an API to view spot, futures and lead trader assets. Credentials stay in the device Keychain, excluded from sync and exports. The app does not execute trades or transfers.
- **Manage cash and deposits**: Record cash, demand and time deposits, investment products and custom assets. View multi-currency totals, sort categories, renew deposits, and review activity with change comparisons and notes.

Data is stored locally, with optional iCloud sync for stocks (including custom images), profit/loss history, manual assets and settings. See [sync retry and data recovery](docs/sync-storage.md). Backup and restore, Face ID / Touch ID, hidden amounts, Home Screen and Lock Screen widgets, and light and dark themes are also available.

The free plan supports 3 stocks, 3 categories containing assets, and 3 assets per category. Pro unlocks unlimited entries, crypto, import/export and custom stocks. See [Pro details](docs/pro.md). The app is available outside mainland China.

Quotes, exchange rates and company action announcements may be delayed or missing. Review and confirm split adjustments; register dividend receipts manually. Announcements do not create entries automatically. Closed positions retain trades and dividends. Reopening starts a new position. Holdings P&L excludes dividends and fully closed stocks; record sale proceeds separately as cash. See [analysis and data sources](docs/dividend-analysis.md).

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
