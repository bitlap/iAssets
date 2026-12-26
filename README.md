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

- **Asset forecasts (3.4 beta · Pro)** — Open **Analysis → Asset Forecast** to project balances 3 months to 5 years ahead from saved daily snapshots. Choose from ten models, compare up to five and [backtest](docs/forecast.md) against past balances. Each model shows how much history it needs.
- **Track stock holdings** — Record the same stock in different trading accounts. Compare costs, dividends and closed positions by account, and review P&L charts and [corporate actions](docs/corporate-actions.md). Closed positions keep their trade, dividend and P&L history. Buying again starts a new position.
- **Plan income** — Filter pending dividends and deposit interest by date and type in the [earnings calendar](docs/dividend-analysis.md). Record dividends separately for each account. Estimate cash available at maturity and see how changes in share counts, dividends per share and interest affect income year over year.
- **View Binance balances** — Connect a read-only API to view spot, futures and lead trader assets. iOS credentials can sync through system iCloud Keychain; Android credentials are encrypted on this device. Credentials remain excluded from JSON exports. The app does not execute trades or transfers.
- **Manage cash and deposits** — Track cash, deposits, investment products and custom categories. Optionally label each asset with a bank, wallet or securities firm. Review [monthly and maturity interest](docs/asset-categories.md#定期收益) and set [maturity reminders](docs/asset-categories.md#到期提醒). With notifications enabled, the default is 9 am three days before maturity. Auto-renewing deposits are excluded by default.
- **Review daily balances** — See daily changes by asset type and zoom in on the holdings heatmap. Drag along the [overview chart](docs/dividend-analysis.md) to see historical asset totals using each day's saved exchange rates. Daily snapshots support iCloud sync and backup restoration.
- **Explore currency exposure** — See [assets by currency](docs/asset-categories.md#币种分布) and estimate how an exchange rate change would affect the total. This estimate does not count as investment income.

Data stays on your device, with biometrics, Home Screen widgets, and light and dark themes. iOS offers optional iCloud sync; Android cloud sync is not available yet.

## Screenshots

Beta previews with sample data. Select an image to enlarge it.

### iPhone

| All assets in one currency | Plan dividends and interest | Track trades and returns |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-assets.webp" width="220" alt="Assets by bank, wallet and securities firm, totaled in one currency">](docs/images/iphone-17-pro/en-light-assets.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-calendar.webp" width="220" alt="Plan dividends and interest">](docs/images/iphone-17-pro/en-light-analysis-calendar.webp) | [<img src="docs/images/iphone-17-pro/en-light-stocks.webp" width="220" alt="Track trades and returns">](docs/images/iphone-17-pro/en-light-stocks.webp) |

| Compare income contributions | Forecast your assets · Pro | Read-only Binance balances |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-analysis-annual.webp" width="220" alt="Compare income contributions">](docs/images/iphone-17-pro/en-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/en-light-analysis-forecast.webp" width="220" alt="Forecast your assets · Pro">](docs/images/iphone-17-pro/en-light-analysis-forecast.webp) | [<img src="docs/images/iphone-17-pro/en-light-crypto.webp" width="220" alt="Read-only Binance balances">](docs/images/iphone-17-pro/en-light-crypto.webp) |

[iPad screenshots](docs/images/ipad-air-13/en-light-analysis-forecast.webp) · [More iPhone screenshots](docs/images/iphone-17-pro)

### Android · Beta

| All assets in one currency | Plan dividends and interest | Track trades and returns |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-assets.png" width="220" alt="Assets by bank, wallet and securities firm, totaled in one currency">](docs/images/android-beta/phone/en-light-assets.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-calendar.png" width="220" alt="Plan dividends and interest">](docs/images/android-beta/phone/en-light-analysis-calendar.png) | [<img src="docs/images/android-beta/phone/en-light-stocks.png" width="220" alt="Track trades and returns">](docs/images/android-beta/phone/en-light-stocks.png) |

| Compare income contributions | Forecast your assets · Pro | Read-only Binance balances |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/en-light-analysis-annual.png" width="220" alt="Compare income contributions">](docs/images/android-beta/phone/en-light-analysis-annual.png) | [<img src="docs/images/android-beta/phone/en-light-analysis-forecast.png" width="220" alt="Forecast your assets · Pro">](docs/images/android-beta/phone/en-light-analysis-forecast.png) | [<img src="docs/images/android-beta/phone/en-light-crypto.png" width="220" alt="Read-only Binance balances">](docs/images/android-beta/phone/en-light-crypto.png) |

[Tablet screenshot](docs/images/android-beta/tablet/en-light-analysis-forecast.png) · [More Android screenshots](docs/images/android-beta/phone)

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
