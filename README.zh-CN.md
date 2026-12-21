<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets 图标">
</p>

<h1 align="center">iAssets</h1>
<p align="center">简体中文 · <a href="README.md">English</a></p>
<p align="center">看持仓，记股息，汇总每一类资产。</p>
<p align="center">
  <a href="https://bitlap.org/iAssets/zh-hans/">官网</a> ·
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">App Store 下载</a> ·
  <a href="https://testflight.apple.com/join/ZwARcf86">iOS TestFlight 测试版</a> ·
  <a href="docs/android-testing.md">Android 内测 APK</a> ·
  <a href="changelog/3.3.0.md">3.3.0 内测更新日志</a> ·
  <a href="docs/README.md">使用与开发文档</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">反馈</a>
</p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC" alt="GitHub 最新正式版本"></a>
  <a href="#本地运行"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="最低支持 iOS 16"></a>
  <a href="docs/android-testing.md"><img src="https://img.shields.io/badge/Android-7.0%2B_%E5%86%85%E6%B5%8B-3DDC84.svg" alt="Android 7.0 及以上内测"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=%E6%9E%84%E5%BB%BA%E6%A3%80%E6%9F%A5" alt="主分支 CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-BSD--3--Clause-blue.svg" alt="BSD 3-Clause 许可证"></a>
</p>

iAssets 是支持 iPhone、iPad 和 Android 手机／平板的开源个人资产管理 App。把股票与基金、币安资产、现金和存款放在一起查看，按选定货币汇总，了解资产分布。iOS 已上架 App Store，Android 提供独立 APK 内测，Google Play 尚未开放。

## Android 内测下载

Android 测试说明放在各版本 Release note 的 **Android 测试版** 章节。已公开版本可在 [GitHub Releases](https://github.com/bitlap/iAssets/releases) 下载 APK；**草稿阶段从 [Android CI](https://github.com/bitlap/iAssets/actions/workflows/android.yml?query=branch%3Amaster) 的 Artifacts 下载并解压安装**。内测包**无需购买即可使用 Pro**，名称为 `iAssets Test Pro`，独立包名，可以与正式版并存。

测试包无需 Google Play 账号；“离线 APK”指可直接安装，行情、汇率与交易所查询仍需联网。当前仅在本机保存，Google 云同步尚未接通。源码、校验值、签名及升级说明见 [Android 测试指南](docs/android-testing.md)。

## 主要功能

- **追踪股票持仓**　同一只股票可分[交易账户](docs/trading-accounts.md)记录成本、股息和平仓历史。可校正股数与成本，查看盈亏曲线和[公司行动](docs/corporate-actions.md)。平仓后仍可回看交易、股息和盈亏，重新开仓单独记账。
- **查看收入日历**　在[收入日历](docs/dividend-analysis.md)按时间和收入类型筛选待核对项，分账户登记股息，试算存款到期可用资金。查看持股数量、每股派息和定期利息变化对同比收入的影响。
- **只读查看币安资产**　查看现货、合约和带单资产。iOS 可通过系统 iCloud 钥匙串同步凭证；Android 凭证在本机加密保存，JSON 导出均不包含凭证。App 不执行交易或转账。
- **管理现金与存款**　记录现金、存款、理财和自定义资产，可选填[银行、钱包或证券标识](docs/asset-categories.md#银行钱包或证券)。查看[定期月均收益与到期利息](docs/asset-categories.md#定期收益)。允许通知后，[到期提醒](docs/asset-categories.md#到期提醒)默认在到期前 3 天上午 9 点发送，自动转存的存款默认不提醒。
- **查看币种分布**　按[币种](docs/asset-categories.md#币种分布)查看资产明细，试算汇率变动对总额的影响。试算结果不计入收益。

数据保存在本地。iOS 可选用 iCloud 同步，支持 Face ID / Touch ID 与桌面／锁屏组件；Android 支持系统生物识别、本机凭证加密和桌面组件，Google Drive 同步仍待云端配置。两端共用隐藏金额、深浅主题和手机／平板响应式布局。

[同步与恢复](docs/sync-storage.md)前请先更新所有设备。导入[含平仓记录的备份](docs/sync-storage.md#旧版与备份)需要 3.1.0 或更高版本。

启用交易账户前请先升级所有同步设备。旧版无法导入含交易账户信息的格式 4 备份。

商店版免费额度为 3 张股票持仓卡片（全部账户合计）、3 个有资产的分类及每类 3 条资产。Pro 解锁不限数量、数字币、导入导出和自定义股票。符合 Apple 资格的账户可免费试用月付方案 1 个月，之后按当地月费自动续订；Android 独立内测包已开放测试 Pro。详见 [Pro 说明](docs/pro.md)。App Store 版本仅在中国大陆以外地区上架。

行情、汇率和公司行动公告可能延迟或缺失。拆合股须核对确认，派息须手动登记，公告不会自动记账。持仓盈亏不含股息与已平仓股票，卖出现金需另记。计算口径与数据来源见[分析说明](docs/dividend-analysis.md)。

首次使用可通过[使用指南](docs/first-use.md)体验演示组合，练习股票、派息与资产操作，退出并清除后保留真实记录。以后可从系统设置重新打开。

## 界面预览

### iPhone

以下为 3.3.0 内测版的 iPhone 模拟器截图，使用浅色主题和演示数据。年度统计展示收入占比、同比和账户合计，股息记录保留逐笔到账；滑动切换分析标签，可查看收入和持仓占比。资产页按所选币种汇总，编辑净值时会保留原始精度。点击图片查看大图，或浏览 [iPad 展示图](docs/images/ipad-air-13)。

| 汇总多币种资产 | 查看股息和利息日程 | 记录股票买卖与盈亏 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-assets.webp" width="220" alt="多币种资产汇总及每笔资产的银行、钱包或证券标识">](docs/images/iphone-17-pro/zh-light-assets.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-calendar.webp" width="220" alt="查看股息和利息日程">](docs/images/iphone-17-pro/zh-light-analysis-calendar.webp) | [<img src="docs/images/iphone-17-pro/zh-light-stocks.webp" width="220" alt="记录股票买卖与盈亏">](docs/images/iphone-17-pro/zh-light-stocks.webp) |

| 查看年度收入贡献 | 看清持仓集中度 | 只读查看币安资产 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-analysis-annual.webp" width="220" alt="查看年度收入贡献">](docs/images/iphone-17-pro/zh-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-holdings.webp" width="220" alt="看清持仓集中度">](docs/images/iphone-17-pro/zh-light-analysis-holdings.webp) | [<img src="docs/images/iphone-17-pro/zh-light-crypto.webp" width="220" alt="只读查看币安资产">](docs/images/iphone-17-pro/zh-light-crypto.webp) |

### Android（内测版）

**Android 内测版界面**，使用简体中文演示数据。[下载 Android 内测版](docs/android-testing.md)，查看[平板分列截图](docs/images/android-beta/tablet/zh-light-analysis-annual.png)。

| 汇总多币种资产 | 查看股息和利息日程 | 记录股票买卖与盈亏 |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-assets.png" width="220" alt="多币种资产汇总及每笔资产的银行、钱包或证券标识">](docs/images/android-beta/phone/zh-light-assets.png) | [<img src="docs/images/android-beta/phone/zh-light-analysis-calendar.png" width="220" alt="查看股息和利息日程">](docs/images/android-beta/phone/zh-light-analysis-calendar.png) | [<img src="docs/images/android-beta/phone/zh-light-stocks.png" width="220" alt="记录股票买卖与盈亏">](docs/images/android-beta/phone/zh-light-stocks.png) |

| 查看年度收入贡献 | 看清持仓集中度 | 只读查看币安资产 |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-analysis-annual.png" width="220" alt="查看年度收入贡献">](docs/images/android-beta/phone/zh-light-analysis-annual.png) | [<img src="docs/images/android-beta/phone/zh-light-analysis-holdings.png" width="220" alt="看清持仓集中度">](docs/images/android-beta/phone/zh-light-analysis-holdings.png) | [<img src="docs/images/android-beta/phone/zh-light-crypto.png" width="220" alt="只读查看币安资产">](docs/images/android-beta/phone/zh-light-crypto.png) |

## 本地运行

两端共用 Flutter 3.50.3 和其自带的 Dart 3.14.3。iOS 构建另需 macOS、Xcode 27.3 / iOS 27.3 SDK，最低支持 iOS 16；Android 构建不需要 Xcode。

Android 使用 JDK 21 与 Android SDK 36，最低 API 24。运行商店配置使用 `flutter run --flavor store`，本地免购买 Pro 内测使用 `flutter run --flavor internal`。iOS 运行命令保持不变。平台拆分、Google Drive／购买服务及正式签名见 [Android 开发说明](docs/android.md)。

```bash
git clone https://github.com/bitlap/iAssets.git
cd iAssets
flutter pub get
cp ios/Config.example.xcconfig ios/Config.xcconfig
# 在配置中填写自己的 DEVELOPMENT_TEAM
flutter run
```

签名、发布及检查命令见 [iOS 发布指南](scripts/README.md) 和[发布清单](RELEASE_CHECKLIST.md)。界面贡献请兼顾窄屏、大字体、RTL 和黑白主题。文档与注释使用中文。

项目采用 [BSD 3-Clause License](LICENSE)。欢迎提交 Issue 或 Pull Request。
