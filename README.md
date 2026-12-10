<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets 图标">
</p>

<h1 align="center">iAssets</h1>
<p align="center">看清资产，轻松记录。股票、数字币、存款与理财，一个 App 查看。</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">App Store 下载</a> ·
  <a href="changelog/2.3.0.md">更新日志</a> ·
  <a href="docs/README.md">使用与开发文档</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">反馈</a>
</p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml/badge.svg" alt="Flutter CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause"></a>
</p>

iAssets 是开源 iOS 个人资产记录工具，支持 33 种界面语言、黑白主题和 iPad。App 仅在中国大陆以外地区上架。

## 主要功能

- **股票与基金**：搜索、买卖和派息记录，持仓校正、股息汇总与收益曲线。
- **数字币**：只读连接币安，查看现货、合约与带单资产，不提供交易或转账。
- **手动资产**：现金、存款、理财及自定义分类，支持排序、定期转存和操作记录。
- **数据与隐私**：本地存储、可选 iCloud 同步、备份恢复、应用锁、隐藏金额及 iOS 组件。

免费版支持最多 3 只股票、3 个资产分类及每类 3 条资产。Pro 解锁不限数量、数字币、导入导出和自定义股票；订阅、买断及老用户规则见 [Pro 说明](docs/pro.md)。数字币凭证仅保存在本机 Keychain，不参与云同步或导出。

行情与估值仅供记录参考，卖出所得现金需另记资产。计算口径、兼容性及功能限制见[文档索引](docs/README.md)。最近内测为 [2.3.0（40）](docs/release-checks/2.3.0-40-testflight.md)；本轮组件间距、按钮译文和刷新提示修订属于后续源码。

## 界面预览

以下为专用 iOS 模拟器中采集的真实页面，使用演示数据。点击查看原图；三种设备的中英文、黑白主题图片均已按同一源码刷新，原图来源与尺寸见[截图清单](docs/images/manifest.json)。

| 股票 · 浅色 | 数字币 · 浅色 | 资产 · 浅色 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-stocks.webp" width="220" alt="股票持仓，浅色主题">](docs/images/iphone-17-pro/zh-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/zh-light-crypto.webp" width="220" alt="数字币总览，浅色主题">](docs/images/iphone-17-pro/zh-light-crypto.webp) | [<img src="docs/images/iphone-17-pro/zh-light-assets.webp" width="220" alt="资产分类，浅色主题">](docs/images/iphone-17-pro/zh-light-assets.webp) |

| 股票 · 深色 | 数字币 · 深色 | 资产 · 深色 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-dark-stocks.webp" width="220" alt="股票持仓，深色主题">](docs/images/iphone-17-pro/zh-dark-stocks.webp) | [<img src="docs/images/iphone-17-pro/zh-dark-crypto.webp" width="220" alt="数字币总览，深色主题">](docs/images/iphone-17-pro/zh-dark-crypto.webp) | [<img src="docs/images/iphone-17-pro/zh-dark-assets.webp" width="220" alt="资产分类，深色主题">](docs/images/iphone-17-pro/zh-dark-assets.webp) |

<details>
<summary>更多功能 · English</summary>

| Stock search | Dividends | Custom stock |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-light-search.webp" width="220" alt="Stock search">](docs/images/iphone-17-pro-max/en-light-search.webp) | [<img src="docs/images/iphone-17-pro-max/en-light-dividends.webp" width="220" alt="Dividend overview">](docs/images/iphone-17-pro-max/en-light-dividends.webp) | [<img src="docs/images/iphone-17-pro-max/en-light-custom-stock.webp" width="220" alt="Custom stock form">](docs/images/iphone-17-pro-max/en-light-custom-stock.webp) |

</details>

<details>
<summary>iPad</summary>

| 股票 | 现货 | 合约 |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/zh-light-stocks.webp" width="220" alt="iPad 股票持仓">](docs/images/ipad-air-13/zh-light-stocks.webp) | [<img src="docs/images/ipad-air-13/zh-light-crypto-spot.webp" width="220" alt="iPad 数字币现货">](docs/images/ipad-air-13/zh-light-crypto-spot.webp) | [<img src="docs/images/ipad-air-13/zh-light-crypto-futures.webp" width="220" alt="iPad 数字币合约">](docs/images/ipad-air-13/zh-light-crypto-futures.webp) |

</details>

## 本地运行

需要 macOS、Xcode 和 Flutter 3.44.4（与 CI 一致），最低支持 iOS 16。

```bash
git clone https://github.com/bitlap/iAssets.git
cd iAssets
flutter pub get
cp ios/Config.example.xcconfig ios/Config.xcconfig
# 在配置中填写自己的 DEVELOPMENT_TEAM
flutter run
```

签名、发布及检查命令见 [iOS 发布指南](scripts/README.md) 和[发布清单](RELEASE_CHECKLIST.md)。界面贡献请兼顾窄屏、大字体、RTL 和黑白主题；文档与注释使用中文。

项目采用 [BSD 3-Clause License](LICENSE)。欢迎提交 Issue 或 Pull Request。
