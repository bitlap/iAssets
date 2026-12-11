<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets 图标">
</p>

<h1 align="center">iAssets</h1>
<p align="center"><a href="README.md">English</a> · 简体中文</p>
<p align="center">看清资产，轻松记录。股票、数字币、存款与理财，一个 App 查看。</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">App Store 下载</a> ·
  <a href="changelog/3.0.0.md">更新日志</a> ·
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
- **分析**：持仓与市场分布、年度到账统计、股息日历和股息记录，支持后续日程时间筛选；公开派息日程和实际到账分开展示，详见[数据来源与口径](docs/dividend-analysis.md)。
- **数字币**：只读连接币安，查看现货、合约与带单资产，不提供交易或转账。
- **手动资产**：现金、存款、理财及自定义分类，支持排序、定期转存和操作记录。
- **数据与隐私**：本地存储、可选 iCloud 同步、备份恢复、应用锁、隐藏金额及 iOS 组件。

免费版支持最多 3 只股票、3 个资产分类及每类 3 条资产。Pro 解锁不限数量、数字币、导入导出和自定义股票；订阅、买断及老用户规则见 [Pro 说明](docs/pro.md)。数字币凭证仅保存在本机 Keychain，不参与云同步或导出。

行情与估值仅供记录参考。持仓盈亏仅统计仍有持仓的股票，包含其部分减仓盈亏，并非账户完整历史收益；卖出所得现金需另记资产。计算口径、兼容性及功能限制见[文档索引](docs/README.md)。

## 界面预览

以下为当前六个页面的白色主题原生模拟器截图，使用演示数据；已更新最新文案、金额格式与底部导航。仓库同时保留简体、英文、繁体的手机和 iPad 版本，来源与尺寸见[截图清单](docs/images/manifest.json)。

| 股息日历 | 年度统计 | 持仓分析 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-analysis-calendar.webp" width="220" alt="股息日历">](docs/images/iphone-17-pro/zh-light-analysis-calendar.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-annual.webp" width="220" alt="年度到账统计">](docs/images/iphone-17-pro/zh-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-holdings.webp" width="220" alt="持仓分析：集中度、市场分布与收益构成">](docs/images/iphone-17-pro/zh-light-analysis-holdings.webp) |

| 股票 | 数字币 | 资产 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-stocks.webp" width="220" alt="股票持仓">](docs/images/iphone-17-pro/zh-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/zh-light-crypto.webp" width="220" alt="数字币总览">](docs/images/iphone-17-pro/zh-light-crypto.webp) | [<img src="docs/images/iphone-17-pro/zh-light-assets.webp" width="220" alt="资产分类、数量和资产卡片">](docs/images/iphone-17-pro/zh-light-assets.webp) |

## 本地运行

需要 macOS、Xcode 和兼容的 Flutter SDK（CI 基线为 3.44.4），最低支持 iOS 16。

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
