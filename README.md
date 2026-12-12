<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets 图标">
</p>

<h1 align="center">iAssets</h1>
<p align="center">简体中文 · <a href="README.en.md">English</a></p>
<p align="center">看持仓，记股息，汇总每一类资产。</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">App Store 下载</a> ·
  <a href="changelog/3.0.0.md">更新日志</a> ·
  <a href="docs/README.md">使用与开发文档</a> ·
  <a href="https://github.com/bitlap/iAssets/issues">反馈</a>
</p>
<p align="center">
  <a href="https://apps.apple.com/us/app/iassets/id6790114856"><img src="https://img.shields.io/badge/App%20Store-%E4%B8%8B%E8%BD%BD-0D96F6.svg?logo=apple&amp;logoColor=white" alt="App Store 下载"></a>
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC" alt="GitHub 最新正式版本"></a>
  <a href="#本地运行"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="最低支持 iOS 16"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=%E6%9E%84%E5%BB%BA%E6%A3%80%E6%9F%A5" alt="主分支 CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-BSD--3--Clause-blue.svg" alt="BSD 3-Clause 许可证"></a>
</p>

iAssets 是面向 iPhone 和 iPad 的开源个人资产管理 App。把股票与基金、币安资产、现金和存款放在一起查看，按选定货币汇总，了解资产分布。

## 主要功能

- **记录股票持仓**：搜索多市场股票与基金，记录买卖，按股数和成本校正持仓，查看市值、持仓盈亏与收益曲线。
- **看派息日程，记实际到账**：股息日历支持日期筛选；按年、按月查看税后到账，分析持仓与市场分布。公开派息公告与手动登记的到账记录分开展示。
- **只读查看币安资产**：连接 API，查看现货、合约和带单资产；凭证仅存本机 Keychain，不参与同步与导出，不执行交易或转账。
- **管理现金与存款**：记录现金、活期、定期、理财及自定义资产，支持多币种汇总、分类排序、定期转存，以及操作记录的变更对照与备注。

数据保存在本地，可选用 iCloud 同步股票、手动资产和设置。另支持备份恢复、Face ID / Touch ID、隐藏金额、桌面与锁屏组件，以及深浅主题。

免费版可记录 3 只股票、3 个有资产的分类及每类 3 条资产；Pro 解锁不限数量、数字币、导入导出和自定义股票。详见 [Pro 说明](docs/pro.md)。App 仅在中国大陆以外地区上架。

行情、汇率和派息公告可能延迟或缺失，公告不会自动记账。持仓盈亏不含股息与已全部平仓的股票，卖出现金需另记。计算口径与数据来源见[分析说明](docs/dividend-analysis.md)。

## 界面预览

展示图使用真实模拟器界面和演示数据，配有功能标题；包含简体、英文、繁体的手机和 iPad 版本。原始采集与排版来源见[图片清单](docs/images/manifest.json)。

| 股票持仓 | 现金与存款 | 股息日历 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-stocks.webp" width="220" alt="股票持仓">](docs/images/iphone-17-pro/zh-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/zh-light-assets.webp" width="220" alt="现金与存款">](docs/images/iphone-17-pro/zh-light-assets.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-calendar.webp" width="220" alt="股息日历">](docs/images/iphone-17-pro/zh-light-analysis-calendar.webp) |

| 年度股息 | 持仓分布 | 数字币只读查看 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-analysis-annual.webp" width="220" alt="年度股息">](docs/images/iphone-17-pro/zh-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-holdings.webp" width="220" alt="持仓分布">](docs/images/iphone-17-pro/zh-light-analysis-holdings.webp) | [<img src="docs/images/iphone-17-pro/zh-light-crypto.webp" width="220" alt="数字币只读查看">](docs/images/iphone-17-pro/zh-light-crypto.webp) |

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
