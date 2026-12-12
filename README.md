<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets 图标">
</p>

<h1 align="center">iAssets</h1>
<p align="center">简体中文 · <a href="README.en.md">English</a></p>
<p align="center">股票持仓、股息日历与多币种汇总。集中查看股票、数字币、现金和存款。</p>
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
  <a href="#主要功能"><img src="https://img.shields.io/badge/%E7%95%8C%E9%9D%A2%E8%AF%AD%E8%A8%80-33-2EA44F.svg" alt="支持 33 种界面语言"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=%E6%9E%84%E5%BB%BA%E6%A3%80%E6%9F%A5" alt="主分支 CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-BSD--3--Clause-blue.svg" alt="BSD 3-Clause 许可证"></a>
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
