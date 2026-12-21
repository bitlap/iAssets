<p align="center"><img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets"></p>
<h1 align="center">iAssets</h1>
<p align="center">简体中文 · <a href="README.md">English</a></p>
<p align="center">看持仓，记股息，汇总多币种资产。</p>
<p align="center"><a href="https://bitlap.org/iAssets/zh-hans/">官网</a> · <a href="docs/README.md">文档</a> · <a href="https://github.com/bitlap/iAssets/releases">版本说明</a> · <a href="https://github.com/bitlap/iAssets/issues">反馈</a></p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=CI" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-BSD--3--Clause-blue.svg" alt="BSD 3-Clause License"></a>
</p>

iAssets 是支持 iPhone、iPad 和 Android 手机／平板的开源资产管理 App，集中查看股票、股息、存款与多币种资产。

| 平台 | 正式版 | 测试版 |
| --- | --- | --- |
| iOS / iPadOS | [App Store](https://apps.apple.com/app/id6790114856) | [TestFlight](https://testflight.apple.com/join/ZwARcf86) |
| Android | 准备中 | [获取测试版](https://github.com/bitlap/iAssets/releases) |

测试版无需购买。Android 尚未上架 Google Play；App Store 正式版在中国大陆以外地区提供。

## 核心功能

- **多账户持仓**：按账户记录股票成本、股息与平仓历史。
- **收入分析**：股息与利息日历、年度贡献、同比和月度复盘。
- **多币种资产**：管理现金、存款与自定义资产，查看分布和到期提醒。
- **币安只读**：查看现货、合约与带单资产，不执行交易或转账。

数据保存在本地，支持生物识别、桌面组件和深浅主题。iOS 可选 iCloud 同步；Android 云同步暂未开放。

## 界面预览

以下为测试版演示界面，点击查看大图。

### iPhone

| 资产总览 | 多账户持仓 | 年度收入 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-assets.webp" width="220" alt="资产总览">](docs/images/iphone-17-pro/zh-light-assets.webp) | [<img src="docs/images/iphone-17-pro/zh-light-stocks.webp" width="220" alt="多账户持仓">](docs/images/iphone-17-pro/zh-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-annual.webp" width="220" alt="年度收入">](docs/images/iphone-17-pro/zh-light-analysis-annual.webp) |

[iPad 展示图](docs/images/ipad-air-13/zh-light-analysis-annual.webp) · [更多 iPhone 截图](docs/images/iphone-17-pro)

### Android（测试版）

| 资产总览 | 多账户持仓 | 年度收入 |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-assets.png" width="220" alt="资产总览">](docs/images/android-beta/phone/zh-light-assets.png) | [<img src="docs/images/android-beta/phone/zh-light-stocks.png" width="220" alt="多账户持仓">](docs/images/android-beta/phone/zh-light-stocks.png) | [<img src="docs/images/android-beta/phone/zh-light-analysis-annual.png" width="220" alt="年度收入">](docs/images/android-beta/phone/zh-light-analysis-annual.png) |

[平板展示图](docs/images/android-beta/tablet/zh-light-analysis-annual.png) · [更多 Android 截图](docs/images/android-beta/phone)

## 使用与开发

- **开始使用**：[演示指南](docs/first-use.md) · [免费额度与 Pro](docs/pro.md) · [计算口径](docs/dividend-analysis.md)
- **同步与备份**：同步、恢复或启用多账户前，请先升级所有设备；[兼容要求](docs/sync-storage.md#旧版与备份)见文档。
- **开发与发布**：[iOS](scripts/README.md) · [Android](docs/android.md) · [发布清单](RELEASE_CHECKLIST.md) · [Android 测试安装](docs/android-testing.md)

使用 Flutter 3.50.3 / Dart 3.14.3，先按平台指南配置环境，再选择对应命令运行：

```bash
flutter pub get
flutter run                    # iOS
flutter run --flavor internal  # Android 测试版
```

界面修改需兼顾窄屏、大字体、RTL 和深浅主题；文档与注释使用中文。欢迎提交 Issue 或 PR，项目采用 [BSD 3-Clause](LICENSE) 许可证。
