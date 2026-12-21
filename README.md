<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets icon">
</p>

<h1 align="center">iAssets</h1>
<p align="center">English · <a href="README.zh-CN.md">简体中文</a></p>
<p align="center">Track holdings. Record dividends. Bring your assets together.</p>
<p align="center">
  <a href="https://bitlap.org/iAssets/">Website</a> ·
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">Download on the App Store</a> ·
  <a href="https://testflight.apple.com/join/ZwARcf86">iOS TestFlight beta</a> ·
  <a href="docs/android-testing.md">Android test APK</a> ·
  <a href="changelog/3.3.0.md#english">3.3.0 beta notes</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">Feedback</a>
</p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=Release" alt="Latest GitHub release"></a>
  <a href="#run-locally"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="Requires iOS 16 or later"></a>
  <a href="docs/android-testing.md"><img src="https://img.shields.io/badge/Android-7.0%2B_beta-3DDC84.svg" alt="Android 7.0 or later beta"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=CI" alt="Default branch CI status"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause license"></a>
</p>

iAssets is an open-source personal asset tracker for iPhone, iPad, Android phones and tablets. Bring stocks, funds, Binance assets, cash and deposits together, see your allocation, and view totals in your chosen currency. iOS is available on the App Store; Android has a separate test APK and is not on Google Play yet.

## Android test download

Android testing notes appear in the **Android test build** section of each version’s release notes. Download the APK from a published [GitHub Release](https://github.com/bitlap/iAssets/releases). **While the version is a draft, download its ZIP from [Android CI Artifacts](https://github.com/bitlap/iAssets/actions/workflows/android.yml?query=branch%3Amaster), extract it and install the APK.** The test app, named `iAssets Test Pro`, includes **Pro without purchasing** and uses a separate package so it can coexist with the store app.

No Google Play account is required. The APK installs directly; quotes, exchange rates and exchange queries still require a connection. Data stays on this device while Google cloud setup is pending. See the [Android testing guide](docs/android-testing.md) for source information, checksums, signing and upgrades.

## Features

- **Track stock holdings** — Record the same stock in different trading accounts. Compare costs, dividends and closed positions by account, and review P&L charts and [corporate actions](docs/corporate-actions.md). Closed positions keep their trade, dividend and P&L history. Buying again starts a new position.
- **Plan income** — Filter pending dividends and deposit interest by date and type in the [income calendar](docs/dividend-analysis.md). Record dividends separately for each account. Estimate cash available at maturity and see how changes in share counts, dividends per share and interest affect income year over year.
- **View Binance balances** — Connect a read-only API to view spot, futures and lead trader assets. iOS credentials can sync through system iCloud Keychain; Android credentials are encrypted on this device. Credentials remain excluded from JSON exports. The app does not execute trades or transfers.
- **Manage cash and deposits** — Track cash, deposits, investment products and custom categories. Optionally label each asset with a bank, wallet or securities firm. Review [monthly and maturity interest](docs/asset-categories.md#定期收益) and set [maturity reminders](docs/asset-categories.md#到期提醒). With notifications enabled, the default is 9 am three days before maturity. Auto-renewing deposits are excluded by default.
- **Explore currency exposure** — See [assets by currency](docs/asset-categories.md#币种分布) and estimate how an exchange rate change would affect the total. This estimate does not count as investment income.

Data is stored locally. iOS offers optional iCloud sync, Face ID / Touch ID and Home Screen / Lock Screen widgets. Android supports system biometrics, local credential encryption and Home Screen widgets; Google Drive sync is awaiting cloud configuration. Both share amount hiding, light and dark themes, and responsive phone/tablet layouts.

Update all devices before [syncing](docs/sync-storage.md). Restoring [backups with closed positions](docs/sync-storage.md#旧版与备份) requires version 3.1.0 or later.

Update all synced devices before assigning trading accounts. Older builds cannot import format 4 backups.

The store app's free plan supports 3 open stock positions across accounts, 3 categories containing assets, and 3 assets per category. Pro unlocks unlimited entries, crypto, import/export and custom stocks. Eligible Apple accounts can try the monthly plan free for 1 month, then renew automatically at the local monthly price. The separate Android test APK includes test Pro. See [Pro details](docs/pro.md). The App Store version is available outside mainland China.

Quotes, exchange rates and corporate action announcements may be delayed or missing. Confirm stock splits and reverse splits before applying them. Record dividend payments manually. Holdings P&L excludes dividends and fully closed positions. If you keep the proceeds of a sale, add them as a separate cash asset. See [analysis and data sources](docs/dividend-analysis.md).

Try the [demo portfolio](docs/first-use.md) to practice recording trades, dividends and deposits. You can clear the demo without affecting your own records and reopen the guide from Settings.

## Screenshots

### iPhone

These screenshots show the 3.3.0 beta on an iPhone simulator in light mode with sample data. Annual statistics show income shares and year-over-year changes; dividend records retain individual receipts. Swipe between analysis tabs to explore income and portfolio weights. Assets shows totals in the selected currency and keeps the original NAV precision when you edit. Select an image to enlarge it or browse the [iPad screenshots](docs/images/ipad-air-13).

| All assets in one currency | Plan dividends and interest | Track trades and returns |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-assets.webp" width="220" alt="Assets by bank, wallet and securities firm, totaled in one currency">](docs/images/iphone-17-pro/en-light-assets.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-calendar.webp" width="220" alt="Plan dividends and interest">](docs/images/iphone-17-pro/en-light-analysis-calendar.webp) | [<img src="docs/images/iphone-17-pro/en-light-stocks.webp" width="220" alt="Track trades and returns">](docs/images/iphone-17-pro/en-light-stocks.webp) |

| Compare income contributions | See your largest holdings | Read-only Binance balances |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-analysis-annual.webp" width="220" alt="Compare income contributions">](docs/images/iphone-17-pro/en-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-holdings.webp" width="220" alt="See your largest holdings">](docs/images/iphone-17-pro/en-light-analysis-holdings.webp) | [<img src="docs/images/iphone-17-pro/en-light-crypto.webp" width="220" alt="Read-only Binance balances">](docs/images/iphone-17-pro/en-light-crypto.webp) |

### Android · Beta

**Android beta preview** with English demo data. [Download the Android beta](docs/android-testing.md). View the [tablet split layout](docs/images/android-beta/tablet/en-light-analysis-annual.png).

| All assets in one currency | Plan dividends and interest | Track trades and returns |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-assets.png" width="220" alt="Assets by bank, wallet and securities firm, totaled in one currency">](docs/images/android-beta/phone/en-light-assets.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-calendar.png" width="220" alt="Plan dividends and interest">](docs/images/android-beta/phone/en-light-analysis-calendar.png) | [<img src="docs/images/android-beta/phone/en-light-stocks.png" width="220" alt="Track trades and returns">](docs/images/android-beta/phone/en-light-stocks.png) |

| Compare income contributions | See your largest holdings | Read-only Binance balances |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-analysis-annual.png" width="220" alt="Compare income contributions">](docs/images/android-beta/phone/en-light-analysis-annual.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-holdings.png" width="220" alt="See your largest holdings">](docs/images/android-beta/phone/en-light-analysis-holdings.png) | [<img src="docs/images/android-beta/phone/en-light-crypto.png" width="220" alt="Read-only Binance balances">](docs/images/android-beta/phone/en-light-crypto.png) |

## Run locally

Both platforms use Flutter 3.50.3 with its bundled Dart 3.14.3. iOS builds additionally require macOS and Xcode 27.3 with the iOS 27.3 SDK, supporting iOS 16 or later. Android builds do not require Xcode.

Android uses JDK 21 and Android SDK 36 (minimum API 24). Use `flutter run --flavor store` for the store configuration or `flutter run --flavor internal` for test Pro without purchasing. iOS commands are unchanged. See the [Android development guide](docs/android.md) for platform boundaries, Google Drive, billing and production signing.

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
