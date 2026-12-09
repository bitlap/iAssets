<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="96" height="96" alt="iAssets 图标">
</p>

<h1 align="center">iAssets</h1>

<p align="center">
  看清资产，轻松记录<br>
  在一个 App 中查看股票、数字币、存款与理财。
</p>

<p align="center">
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets" alt="最新 Release"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml/badge.svg" alt="Flutter CI"></a>
  <a href="https://flutter.dev"><img src="https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white" alt="Built with Flutter"></a>
  <img src="https://img.shields.io/badge/Platform-iOS-000000?logo=apple&logoColor=white" alt="Platform: iOS">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="License: BSD 3-Clause"></a>
</p>

<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856"><img src="https://tools.applemediaservices.com/api/badges/download-on-the-app-store/black/en?size=250x83" height="40" alt="在 App Store 下载"></a>
</p>

<p align="center">
  <a href="changelog/2.3.0.md">更新日志</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">反馈问题</a>
</p>

## 简介

iAssets 是一款使用 Flutter 构建的开源 iOS 个人资产管理应用。记录投资、追踪收益、查看资产分布，帮助你了解自己的财务状况。

App 只在中国大陆以外的地区上架。

无广告、无社区。免费版支持最多 3 只股票、3 个资产分类及每个分类 3 条记录；Pro 解锁不限数量、数字币、导入导出和自定义股票，提供月付、年付和一次性买断，老用户经验证后获赠永久 Pro。商店商品与发布配置见 [Pro 发布配置](scripts/README.md#pro-发布配置)。支持包括简体中文、繁體中文、English 在内的 33 种界面语言，以及浅色、深色和跟随系统主题。

2.0.0 正式版已于北京时间 2026 年 11 月 5 日提前发布，App Store 展示可能需要一段时间同步。App 已改为免费下载。老用户永久 Pro 的固定分界时间仍为北京时间 2026 年 11 月 10 日 00:00（UTC 2026-11-09T16:00:00Z）；分界前获取 App 的用户经 Apple 验证后获得永久 Pro。

Pro 权益、老用户升级规则及验证说明见 [Pro 使用与开发说明](docs/pro.md)。

当前源码为 **2.3.0+32**，新增全局 UI/UX 一致性、大字体和 iPad 全宽弹窗修复，正按[构建 32 发布记录](docs/release-checks/2.3.0-32-testflight.md)执行测试发布。**2.3.0（31）已通过 Apple 处理，可供 TestFlight 内部测试**，包含统一交易表单、独立派息股数、资产操作记录，以及参考价、记录空状态和资产菜单修复。[更新日志](changelog/2.3.0.md) 覆盖全部 33 种语言，32 个平台语言条目的测试说明已保存并回读；内测结果及待测项目见[构建 31 发布记录](docs/release-checks/2.3.0-31-testflight.md)。本轮未送审或正式上架，App Store 正式版仍为 2.2.0。各阶段状态见 [发布记录索引](docs/release-checks/README.md)。

资产支持退休金、房产、其他资产及地区模板，也可以自定义分类。分类名称与估值方式分开保存，重命名或同模板移动资产不会改变原有金额；本轮内测支持到期定期本息转存，可核对银行实际金额后调整新本金、利率和期限。可开启自动转存，按原利率和期限将估算本息续存，未运行期间在下次打开时补算。详见 [资产分类说明](docs/asset-categories.md)。

iOS 桌面组件提供小号、中号资产摘要，锁屏组件提供行内及矩形摘要。组件显示 App 最近一次整理的总资产、股票、数字币、其他资产及更新时间；点击可打开资产页。数据由 App 前台刷新后写入系统共享容器；组件自身不联网，不通过后台任务同步数字币或生成组件快照。超过 30 分钟会标记为过期。开启隐藏金额或生物识别锁后，共享快照会删除金额并显示隐藏状态。详见 [iOS 资产组件说明](docs/widgets.md)。

## 界面预览

以下截图来自 iPhone 17 Pro Max、iPhone 17 Pro 和 iPad Air 13 英寸（M4）模拟器，使用 iOS 系统字体和演示数据，展示截图生成时的界面；部分卡片布局早于构建 27，最新行为见 [资产分类说明](docs/asset-categories.md)。点击图片可查看原图。

### iPhone 17 Pro Max

<details open>
<summary>简体中文 · 浅色</summary>

| 股票持仓 | 股票搜索 | 股息概览 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/zh-light-stocks.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 股票持仓">](docs/images/iphone-17-pro-max/zh-light-stocks.png) | [<img src="docs/images/iphone-17-pro-max/zh-light-search.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 股票搜索">](docs/images/iphone-17-pro-max/zh-light-search.png) | [<img src="docs/images/iphone-17-pro-max/zh-light-dividends.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 股息概览">](docs/images/iphone-17-pro-max/zh-light-dividends.png) |

| 数字币总览 | 现货余额 | 合约持仓 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/zh-light-crypto.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 数字币总览">](docs/images/iphone-17-pro-max/zh-light-crypto.png) | [<img src="docs/images/iphone-17-pro-max/zh-light-crypto-spot.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 现货余额">](docs/images/iphone-17-pro-max/zh-light-crypto-spot.png) | [<img src="docs/images/iphone-17-pro-max/zh-light-crypto-futures.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 合约持仓">](docs/images/iphone-17-pro-max/zh-light-crypto-futures.png) |

| 资产总览 | 自定义股票 |
| --- | --- |
| [<img src="docs/images/iphone-17-pro-max/zh-light-assets.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 资产总览">](docs/images/iphone-17-pro-max/zh-light-assets.png) | [<img src="docs/images/iphone-17-pro-max/zh-light-custom-stock.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 浅色 · 自定义股票">](docs/images/iphone-17-pro-max/zh-light-custom-stock.png) |

</details>

<details>
<summary>简体中文 · 深色</summary>

| 股票持仓 | 股票搜索 | 股息概览 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/zh-dark-stocks.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 股票持仓">](docs/images/iphone-17-pro-max/zh-dark-stocks.png) | [<img src="docs/images/iphone-17-pro-max/zh-dark-search.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 股票搜索">](docs/images/iphone-17-pro-max/zh-dark-search.png) | [<img src="docs/images/iphone-17-pro-max/zh-dark-dividends.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 股息概览">](docs/images/iphone-17-pro-max/zh-dark-dividends.png) |

| 数字币总览 | 现货余额 | 合约持仓 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/zh-dark-crypto.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 数字币总览">](docs/images/iphone-17-pro-max/zh-dark-crypto.png) | [<img src="docs/images/iphone-17-pro-max/zh-dark-crypto-spot.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 现货余额">](docs/images/iphone-17-pro-max/zh-dark-crypto-spot.png) | [<img src="docs/images/iphone-17-pro-max/zh-dark-crypto-futures.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 合约持仓">](docs/images/iphone-17-pro-max/zh-dark-crypto-futures.png) |

| 资产总览 | 自定义股票 |
| --- | --- |
| [<img src="docs/images/iphone-17-pro-max/zh-dark-assets.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 资产总览">](docs/images/iphone-17-pro-max/zh-dark-assets.png) | [<img src="docs/images/iphone-17-pro-max/zh-dark-custom-stock.png" width="220" alt="iPhone 17 Pro Max · 简体中文 · 深色 · 自定义股票">](docs/images/iphone-17-pro-max/zh-dark-custom-stock.png) |

</details>

<details>
<summary>English · Light</summary>

| Holdings | Stock Search | Dividends |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-light-stocks.png" width="220" alt="iPhone 17 Pro Max · English · Light · Holdings">](docs/images/iphone-17-pro-max/en-light-stocks.png) | [<img src="docs/images/iphone-17-pro-max/en-light-search.png" width="220" alt="iPhone 17 Pro Max · English · Light · Stock Search">](docs/images/iphone-17-pro-max/en-light-search.png) | [<img src="docs/images/iphone-17-pro-max/en-light-dividends.png" width="220" alt="iPhone 17 Pro Max · English · Light · Dividends">](docs/images/iphone-17-pro-max/en-light-dividends.png) |

| Crypto Overview | Spot Balances | Futures Positions |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-light-crypto.png" width="220" alt="iPhone 17 Pro Max · English · Light · Crypto Overview">](docs/images/iphone-17-pro-max/en-light-crypto.png) | [<img src="docs/images/iphone-17-pro-max/en-light-crypto-spot.png" width="220" alt="iPhone 17 Pro Max · English · Light · Spot Balances">](docs/images/iphone-17-pro-max/en-light-crypto-spot.png) | [<img src="docs/images/iphone-17-pro-max/en-light-crypto-futures.png" width="220" alt="iPhone 17 Pro Max · English · Light · Futures Positions">](docs/images/iphone-17-pro-max/en-light-crypto-futures.png) |

| Asset Overview | Custom Stocks |
| --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-light-assets.png" width="220" alt="iPhone 17 Pro Max · English · Light · Asset Overview">](docs/images/iphone-17-pro-max/en-light-assets.png) | [<img src="docs/images/iphone-17-pro-max/en-light-custom-stock.png" width="220" alt="iPhone 17 Pro Max · English · Light · Custom Stocks">](docs/images/iphone-17-pro-max/en-light-custom-stock.png) |

</details>

<details>
<summary>English · Dark</summary>

| Holdings | Stock Search | Dividends |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-dark-stocks.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Holdings">](docs/images/iphone-17-pro-max/en-dark-stocks.png) | [<img src="docs/images/iphone-17-pro-max/en-dark-search.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Stock Search">](docs/images/iphone-17-pro-max/en-dark-search.png) | [<img src="docs/images/iphone-17-pro-max/en-dark-dividends.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Dividends">](docs/images/iphone-17-pro-max/en-dark-dividends.png) |

| Crypto Overview | Spot Balances | Futures Positions |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-dark-crypto.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Crypto Overview">](docs/images/iphone-17-pro-max/en-dark-crypto.png) | [<img src="docs/images/iphone-17-pro-max/en-dark-crypto-spot.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Spot Balances">](docs/images/iphone-17-pro-max/en-dark-crypto-spot.png) | [<img src="docs/images/iphone-17-pro-max/en-dark-crypto-futures.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Futures Positions">](docs/images/iphone-17-pro-max/en-dark-crypto-futures.png) |

| Asset Overview | Custom Stocks |
| --- | --- |
| [<img src="docs/images/iphone-17-pro-max/en-dark-assets.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Asset Overview">](docs/images/iphone-17-pro-max/en-dark-assets.png) | [<img src="docs/images/iphone-17-pro-max/en-dark-custom-stock.png" width="220" alt="iPhone 17 Pro Max · English · Dark · Custom Stocks">](docs/images/iphone-17-pro-max/en-dark-custom-stock.png) |

</details>

### iPhone 17 Pro

<details open>
<summary>简体中文 · 浅色</summary>

| 股票持仓 | 股票搜索 | 股息概览 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-stocks.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 股票持仓">](docs/images/iphone-17-pro/zh-light-stocks.png) | [<img src="docs/images/iphone-17-pro/zh-light-search.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 股票搜索">](docs/images/iphone-17-pro/zh-light-search.png) | [<img src="docs/images/iphone-17-pro/zh-light-dividends.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 股息概览">](docs/images/iphone-17-pro/zh-light-dividends.png) |

| 数字币总览 | 现货余额 | 合约持仓 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-crypto.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 数字币总览">](docs/images/iphone-17-pro/zh-light-crypto.png) | [<img src="docs/images/iphone-17-pro/zh-light-crypto-spot.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 现货余额">](docs/images/iphone-17-pro/zh-light-crypto-spot.png) | [<img src="docs/images/iphone-17-pro/zh-light-crypto-futures.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 合约持仓">](docs/images/iphone-17-pro/zh-light-crypto-futures.png) |

| 资产总览 | 自定义股票 |
| --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-assets.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 资产总览">](docs/images/iphone-17-pro/zh-light-assets.png) | [<img src="docs/images/iphone-17-pro/zh-light-custom-stock.png" width="220" alt="iPhone 17 Pro · 简体中文 · 浅色 · 自定义股票">](docs/images/iphone-17-pro/zh-light-custom-stock.png) |

</details>

<details>
<summary>简体中文 · 深色</summary>

| 股票持仓 | 股票搜索 | 股息概览 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-dark-stocks.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 股票持仓">](docs/images/iphone-17-pro/zh-dark-stocks.png) | [<img src="docs/images/iphone-17-pro/zh-dark-search.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 股票搜索">](docs/images/iphone-17-pro/zh-dark-search.png) | [<img src="docs/images/iphone-17-pro/zh-dark-dividends.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 股息概览">](docs/images/iphone-17-pro/zh-dark-dividends.png) |

| 数字币总览 | 现货余额 | 合约持仓 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-dark-crypto.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 数字币总览">](docs/images/iphone-17-pro/zh-dark-crypto.png) | [<img src="docs/images/iphone-17-pro/zh-dark-crypto-spot.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 现货余额">](docs/images/iphone-17-pro/zh-dark-crypto-spot.png) | [<img src="docs/images/iphone-17-pro/zh-dark-crypto-futures.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 合约持仓">](docs/images/iphone-17-pro/zh-dark-crypto-futures.png) |

| 资产总览 | 自定义股票 |
| --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-dark-assets.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 资产总览">](docs/images/iphone-17-pro/zh-dark-assets.png) | [<img src="docs/images/iphone-17-pro/zh-dark-custom-stock.png" width="220" alt="iPhone 17 Pro · 简体中文 · 深色 · 自定义股票">](docs/images/iphone-17-pro/zh-dark-custom-stock.png) |

</details>

<details>
<summary>English · Light</summary>

| Holdings | Stock Search | Dividends |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-stocks.png" width="220" alt="iPhone 17 Pro · English · Light · Holdings">](docs/images/iphone-17-pro/en-light-stocks.png) | [<img src="docs/images/iphone-17-pro/en-light-search.png" width="220" alt="iPhone 17 Pro · English · Light · Stock Search">](docs/images/iphone-17-pro/en-light-search.png) | [<img src="docs/images/iphone-17-pro/en-light-dividends.png" width="220" alt="iPhone 17 Pro · English · Light · Dividends">](docs/images/iphone-17-pro/en-light-dividends.png) |

| Crypto Overview | Spot Balances | Futures Positions |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-crypto.png" width="220" alt="iPhone 17 Pro · English · Light · Crypto Overview">](docs/images/iphone-17-pro/en-light-crypto.png) | [<img src="docs/images/iphone-17-pro/en-light-crypto-spot.png" width="220" alt="iPhone 17 Pro · English · Light · Spot Balances">](docs/images/iphone-17-pro/en-light-crypto-spot.png) | [<img src="docs/images/iphone-17-pro/en-light-crypto-futures.png" width="220" alt="iPhone 17 Pro · English · Light · Futures Positions">](docs/images/iphone-17-pro/en-light-crypto-futures.png) |

| Asset Overview | Custom Stocks |
| --- | --- |
| [<img src="docs/images/iphone-17-pro/en-light-assets.png" width="220" alt="iPhone 17 Pro · English · Light · Asset Overview">](docs/images/iphone-17-pro/en-light-assets.png) | [<img src="docs/images/iphone-17-pro/en-light-custom-stock.png" width="220" alt="iPhone 17 Pro · English · Light · Custom Stocks">](docs/images/iphone-17-pro/en-light-custom-stock.png) |

</details>

<details>
<summary>English · Dark</summary>

| Holdings | Stock Search | Dividends |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-dark-stocks.png" width="220" alt="iPhone 17 Pro · English · Dark · Holdings">](docs/images/iphone-17-pro/en-dark-stocks.png) | [<img src="docs/images/iphone-17-pro/en-dark-search.png" width="220" alt="iPhone 17 Pro · English · Dark · Stock Search">](docs/images/iphone-17-pro/en-dark-search.png) | [<img src="docs/images/iphone-17-pro/en-dark-dividends.png" width="220" alt="iPhone 17 Pro · English · Dark · Dividends">](docs/images/iphone-17-pro/en-dark-dividends.png) |

| Crypto Overview | Spot Balances | Futures Positions |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/en-dark-crypto.png" width="220" alt="iPhone 17 Pro · English · Dark · Crypto Overview">](docs/images/iphone-17-pro/en-dark-crypto.png) | [<img src="docs/images/iphone-17-pro/en-dark-crypto-spot.png" width="220" alt="iPhone 17 Pro · English · Dark · Spot Balances">](docs/images/iphone-17-pro/en-dark-crypto-spot.png) | [<img src="docs/images/iphone-17-pro/en-dark-crypto-futures.png" width="220" alt="iPhone 17 Pro · English · Dark · Futures Positions">](docs/images/iphone-17-pro/en-dark-crypto-futures.png) |

| Asset Overview | Custom Stocks |
| --- | --- |
| [<img src="docs/images/iphone-17-pro/en-dark-assets.png" width="220" alt="iPhone 17 Pro · English · Dark · Asset Overview">](docs/images/iphone-17-pro/en-dark-assets.png) | [<img src="docs/images/iphone-17-pro/en-dark-custom-stock.png" width="220" alt="iPhone 17 Pro · English · Dark · Custom Stocks">](docs/images/iphone-17-pro/en-dark-custom-stock.png) |

</details>

### iPad Air 13 英寸

<details>
<summary>简体中文 · 浅色</summary>

| 股票持仓 | 股票搜索 | 股息概览 |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/zh-light-stocks.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 股票持仓">](docs/images/ipad-air-13/zh-light-stocks.png) | [<img src="docs/images/ipad-air-13/zh-light-search.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 股票搜索">](docs/images/ipad-air-13/zh-light-search.png) | [<img src="docs/images/ipad-air-13/zh-light-dividends.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 股息概览">](docs/images/ipad-air-13/zh-light-dividends.png) |

| 数字币总览 | 现货余额 | 合约持仓 |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/zh-light-crypto.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 数字币总览">](docs/images/ipad-air-13/zh-light-crypto.png) | [<img src="docs/images/ipad-air-13/zh-light-crypto-spot.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 现货余额">](docs/images/ipad-air-13/zh-light-crypto-spot.png) | [<img src="docs/images/ipad-air-13/zh-light-crypto-futures.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 合约持仓">](docs/images/ipad-air-13/zh-light-crypto-futures.png) |

| 资产总览 | 自定义股票 |
| --- | --- |
| [<img src="docs/images/ipad-air-13/zh-light-assets.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 资产总览">](docs/images/ipad-air-13/zh-light-assets.png) | [<img src="docs/images/ipad-air-13/zh-light-custom-stock.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 浅色 · 自定义股票">](docs/images/ipad-air-13/zh-light-custom-stock.png) |

</details>

<details>
<summary>简体中文 · 深色</summary>

| 股票持仓 | 股票搜索 | 股息概览 |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/zh-dark-stocks.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 股票持仓">](docs/images/ipad-air-13/zh-dark-stocks.png) | [<img src="docs/images/ipad-air-13/zh-dark-search.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 股票搜索">](docs/images/ipad-air-13/zh-dark-search.png) | [<img src="docs/images/ipad-air-13/zh-dark-dividends.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 股息概览">](docs/images/ipad-air-13/zh-dark-dividends.png) |

| 数字币总览 | 现货余额 | 合约持仓 |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/zh-dark-crypto.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 数字币总览">](docs/images/ipad-air-13/zh-dark-crypto.png) | [<img src="docs/images/ipad-air-13/zh-dark-crypto-spot.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 现货余额">](docs/images/ipad-air-13/zh-dark-crypto-spot.png) | [<img src="docs/images/ipad-air-13/zh-dark-crypto-futures.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 合约持仓">](docs/images/ipad-air-13/zh-dark-crypto-futures.png) |

| 资产总览 | 自定义股票 |
| --- | --- |
| [<img src="docs/images/ipad-air-13/zh-dark-assets.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 资产总览">](docs/images/ipad-air-13/zh-dark-assets.png) | [<img src="docs/images/ipad-air-13/zh-dark-custom-stock.png" width="220" alt="iPad Air 13 英寸 · 简体中文 · 深色 · 自定义股票">](docs/images/ipad-air-13/zh-dark-custom-stock.png) |

</details>

<details>
<summary>English · Light</summary>

| Holdings | Stock Search | Dividends |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/en-light-stocks.png" width="220" alt="iPad Air 13-inch · English · Light · Holdings">](docs/images/ipad-air-13/en-light-stocks.png) | [<img src="docs/images/ipad-air-13/en-light-search.png" width="220" alt="iPad Air 13-inch · English · Light · Stock Search">](docs/images/ipad-air-13/en-light-search.png) | [<img src="docs/images/ipad-air-13/en-light-dividends.png" width="220" alt="iPad Air 13-inch · English · Light · Dividends">](docs/images/ipad-air-13/en-light-dividends.png) |

| Crypto Overview | Spot Balances | Futures Positions |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/en-light-crypto.png" width="220" alt="iPad Air 13-inch · English · Light · Crypto Overview">](docs/images/ipad-air-13/en-light-crypto.png) | [<img src="docs/images/ipad-air-13/en-light-crypto-spot.png" width="220" alt="iPad Air 13-inch · English · Light · Spot Balances">](docs/images/ipad-air-13/en-light-crypto-spot.png) | [<img src="docs/images/ipad-air-13/en-light-crypto-futures.png" width="220" alt="iPad Air 13-inch · English · Light · Futures Positions">](docs/images/ipad-air-13/en-light-crypto-futures.png) |

| Asset Overview | Custom Stocks |
| --- | --- |
| [<img src="docs/images/ipad-air-13/en-light-assets.png" width="220" alt="iPad Air 13-inch · English · Light · Asset Overview">](docs/images/ipad-air-13/en-light-assets.png) | [<img src="docs/images/ipad-air-13/en-light-custom-stock.png" width="220" alt="iPad Air 13-inch · English · Light · Custom Stocks">](docs/images/ipad-air-13/en-light-custom-stock.png) |

</details>

<details>
<summary>English · Dark</summary>

| Holdings | Stock Search | Dividends |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/en-dark-stocks.png" width="220" alt="iPad Air 13-inch · English · Dark · Holdings">](docs/images/ipad-air-13/en-dark-stocks.png) | [<img src="docs/images/ipad-air-13/en-dark-search.png" width="220" alt="iPad Air 13-inch · English · Dark · Stock Search">](docs/images/ipad-air-13/en-dark-search.png) | [<img src="docs/images/ipad-air-13/en-dark-dividends.png" width="220" alt="iPad Air 13-inch · English · Dark · Dividends">](docs/images/ipad-air-13/en-dark-dividends.png) |

| Crypto Overview | Spot Balances | Futures Positions |
| --- | --- | --- |
| [<img src="docs/images/ipad-air-13/en-dark-crypto.png" width="220" alt="iPad Air 13-inch · English · Dark · Crypto Overview">](docs/images/ipad-air-13/en-dark-crypto.png) | [<img src="docs/images/ipad-air-13/en-dark-crypto-spot.png" width="220" alt="iPad Air 13-inch · English · Dark · Spot Balances">](docs/images/ipad-air-13/en-dark-crypto-spot.png) | [<img src="docs/images/ipad-air-13/en-dark-crypto-futures.png" width="220" alt="iPad Air 13-inch · English · Dark · Futures Positions">](docs/images/ipad-air-13/en-dark-crypto-futures.png) |

| Asset Overview | Custom Stocks |
| --- | --- |
| [<img src="docs/images/ipad-air-13/en-dark-assets.png" width="220" alt="iPad Air 13-inch · English · Dark · Asset Overview">](docs/images/ipad-air-13/en-dark-assets.png) | [<img src="docs/images/ipad-air-13/en-dark-custom-stock.png" width="220" alt="iPad Air 13-inch · English · Dark · Custom Stocks">](docs/images/ipad-air-13/en-dark-custom-stock.png) |

</details>

## 核心功能

| 功能 | 你可以做什么 |
| --- | --- |
| 股票持仓 | 搜索并添加股票，记录买卖、手续费和派息，查看成本、盈亏与持仓详情 |
| 股息与收益 | 汇总税后股息，按市场筛选，查看今日盈亏与不同时间范围的收益曲线 |
| 数字币资产（Pro） | 连接币安账户，查看现货、合约及带单资产，并计入总资产 |
| 资产总览 | 以彩色卡片分类管理现金、存款和理财；按设备地区提供 401(k) / IRA、强积金或公积金模板，另有房产与其他资产通用模板；支持资产分布、折叠与拖拽排序 |
| 多币种换算 | 切换显示币种，查看不同市场和账户的资产估值及汇率状态；缺失汇率时标记无法估值 |
| 数据同步 | 通过 iCloud 同步股票、手动资产、记录和设置 |

股票全部卖出时会提示确认；确认平仓后，从持仓列表移除该股票及其买卖、派息记录。升级前已保存的平仓记录不会自动删除。部分卖出的记录仍随持仓保留。

股票页和资产总览中的股票估值只计算当前持仓市值（每股现价 × 持股数，再按显示币种换算）。累计卖出净额属于历史交易流水，不再计入股票资产；卖出所得现金若仍持有，可在资产页单独记录。这样部分卖出、再投资或记录现金时不会重复计入卖出金额。

股票页优先显示总资产、累计与今日盈亏；展开股票卡片可查看交易统计并进入记录或更多操作。新交易记录保存与语言无关的操作标识；切换语言后显示完整的开仓、加仓、减仓或平仓名称，并兼容旧版多语言记录。股息率、净投入与盈亏的中英文名称和计算口径见[股票财务术语对照](docs/financial-terms.md)。

例如（不计手续费）以每股 10 美元买入 10 股，再以每股 15 美元卖出 4 股，余下 6 股的现价仍为 15 美元：股票资产为 90 美元，累计卖出净额为 60 美元。若这 60 美元现金仍在手中并单独记入资产页，资产总额为 150 美元；若已用来再投资，则不应重复记作现金。

股票搜索覆盖美股、港股、沪深京、日本、韩国、英国及场外市场，也支持基金、债券、指数和三板。搜索、持仓与股息可按具体交易所或市场筛选，使用一致的名称和颜色标识；也可手动添加自定义股票，价格旁可直接选择货币，底部按钮完成添加。

资产卡片按名称保持固定配色，适配深浅主题；创建时间靠左、更新时间靠右，查看记录更清晰。

开仓、加仓、减仓和平仓共用交易表单，派息沿用相同的填写方式；底部固定显示总额及操作后股数。派息可单独填写本次实际派息股数，后续持仓变化不会修改历史派息。资产页可查看新增、编辑、分类移动、转存与删除的操作记录，并添加备注。使用入口及说明见[交易表单与资产操作记录](docs/trade-forms-asset-activity.md)。

数字币目前仅支持币安普通账户及现货、合约带单账户，跟单组合暂不支持。仅提供资产查看，不提供交易或转账。详细范围见[数字币说明](docs/crypto-sync.md)。

## 数据与隐私

- 可在设置中启用 Face ID / Touch ID 锁定；冷启动和返回应用时需验证，系统设备密码可用于恢复。开启应用锁后，切到后台时预览会显示隐私遮罩；未开启时保留原始预览。首页盾牌按钮可一键隐藏或显示资产、持仓与收益金额。锁定与隐藏偏好仅保存在本机，不参与应用内 iCloud 同步或导出备份。
- 股票与手动资产保存在本地，支持离线查看和记录，并可通过 iCloud 同步。
- 数字币连接信息仅保存在本机 Keychain；余额与持仓仅在当前会话中保留，不参与 iCloud 同步。
- 股票搜索来自东方财富，行情来自腾讯、东方财富及 Yahoo Finance（雅虎财经）。伦敦行情来自雅虎财经；日股、韩股及场外市场在原行情不可用时使用雅虎备用报价，可能存在延迟。
- 股票搜索显示报价及货币代码；伦敦市场按实际报价币种记录，英便士 GBp/GBX 报价统一换算为英镑 GBP 显示。资产汇总时再按所选货币换算。
- 汇率及数字币估值使用公开数据和交易所查询结果。
- 法币汇率区分实时、缓存、过期和缺失，并显示数据日期。缺少目标币种汇率时不按 1:1 估算，相关总额标记为不完整；离线仍可查看资产的原币金额。
- 支持 33 种界面语言：简体中文、繁体中文、英语、日语、韩语、法语、德语、西班牙语、葡萄牙语（巴西／葡萄牙）、意大利语、俄语、阿拉伯语、印地语、印度尼西亚语、越南语、泰语、土耳其语、荷兰语、波兰语、乌克兰语、马来语、菲律宾语、孟加拉语、波斯语、希伯来语、瑞典语、丹麦语、挪威语（书面挪威语）、芬兰语、捷克语、罗马尼亚语和希腊语。
- 可手动选择语言或跟随系统；未支持的系统语言回退英文。阿拉伯语、波斯语和希伯来语使用从右向左布局。新增语言使用对应地区的日期及数字格式；原有中英文显示格式保留。
- 数字输入支持当前语言的小数分隔符，以及阿拉伯、波斯、印地、孟加拉、泰文和全角数字。输入框回填及保存使用不带分组的标准数字；拒绝千位分隔符或有歧义的分组粘贴，避免误改金额数量级。
- iOS 权限说明和桌面／锁屏小组件也支持上述语言。修改 `lib/l10n/strings_*.dart` 后，运行 `python3 scripts/sync_native_l10n.py` 同步原生资源。
- 新增的 30 种语言以英文表为源进行机器翻译，动态参数和产品名称保留；发布前建议由母语使用者校对金融、交易与订阅术语。
- 首次使用时，涨跌颜色根据设备地区初始化，之后可在设置中自行调整。
- 股票公司图标来自 Financial Modeling Prep 和 Stocktwits。无法获取图标或已知图片不是 Logo 时显示文字占位，也可为自定义股票选择本地图标。
- 行情与估值可能存在延迟，仅供个人资产记录与参考。

## 本地运行

最低支持 iOS 16。开发需要 macOS、Xcode、CocoaPods，以及 Flutter 3.44.4（与 CI 一致，Dart SDK 要求见 [pubspec.yaml](pubspec.yaml)）。

```bash
git clone https://github.com/bitlap/iAssets.git
cd iAssets
flutter pub get

# 复制签名配置，填入自己的 Apple Developer Team ID
cp ios/Config.example.xcconfig ios/Config.xcconfig

# 启动 iOS 模拟器并运行
open -a Simulator
flutter run
```

在 `ios/Config.xcconfig` 中填写 `DEVELOPMENT_TEAM`。如需使用自己的应用标识与 iCloud 配置，请打开 `ios/Runner.xcworkspace`，同步调整签名、Bundle Identifier 和 iCloud 容器。

构建与上传说明见 [iOS 发布指南](scripts/README.md)；每次发布前执行 [发布前检查清单](RELEASE_CHECKLIST.md)。功能与多语言说明见 [文档索引](docs/README.md)。

## 参与贡献

欢迎通过 [Issues](https://github.com/bitlap/iAssets/issues) 报告问题、提出建议，或提交 Pull Request。

应用内的「设置 → 意见反馈」提供开源说明及 [GitHub 仓库链接](https://github.com/bitlap/iAssets)，也可从这里进入仓库提交建议或问题。

提交前请运行以下检查，在 PR 中说明改动和验证结果；界面调整请附截图。

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

涉及界面的改动请沿用现有样式，并兼顾已支持的 33 种语言、从右向左布局及深浅主题；检查长文案在窄屏上的显示。

## 许可证

本项目采用 [BSD 3-Clause License](LICENSE)。
