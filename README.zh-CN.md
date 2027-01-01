<p align="center"><img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets"></p>
<h1 align="center">iAssets</h1>
<p align="center">简体中文 · <a href="README.md">English</a></p>
<p align="center">看持仓，记股息，汇总多币种资产。</p>
<p align="center">
  <a href="https://bitlap.org/iAssets/zh-hans/">官网</a> ·
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">App Store 下载</a> ·
  <a href="https://testflight.apple.com/join/ZwARcf86">iOS TestFlight</a> ·
  <a href="https://github.com/bitlap/iAssets/releases">Android 内测 APK</a> ·
  <a href="changelog/3.4.0.md">3.4.0 更新日志</a> ·
  <a href="docs/README.md">使用与开发文档</a> ·
  <a href="#反馈与交流">反馈与交流</a>
</p>
<p align="center">
  <a href="pubspec.yaml"><img src="https://img.shields.io/badge/%E6%BA%90%E7%A0%81-3.4.0-007AFF.svg" alt="源码版本 3.4.0"></a>
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=%E6%AD%A3%E5%BC%8F%E7%89%88" alt="GitHub 最新正式版本"></a>
  <a href="#使用与开发"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="最低支持 iOS 16"></a>
  <a href="docs/android-testing.md"><img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84.svg" alt="Android 7.0 及以上"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=%E6%9E%84%E5%BB%BA%E6%A3%80%E6%9F%A5" alt="主分支 CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-BSD--3--Clause-blue.svg" alt="BSD 3-Clause 许可证"></a>
</p>

iAssets 是支持 iPhone、iPad 和 Android 手机／平板的开源资产管理 App，集中查看股票、股息、存款与多币种资产。

TestFlight 和 Android 内测 APK 可免费体验 Pro。Android 尚未上架 Google Play；App Store 正式版在中国大陆以外地区提供。

## 主要功能

轻点底部 **＋** 添加当前页面的记录，长按 **＋** 选择其他操作。

- **[AI 投研](docs/ai-explore/README.md)（Pro）**　跟踪公司公告、行业动态和经济指标。可选 **100+ 智能体模板、700+ 预置资讯源**。用自己的模型生成研究报告，点击引用核对原文。免费示例无需密钥，模型和搜索服务可能另行收费。
- **分析**
  - **资产总览**　在[总览](docs/dividend-analysis.md)查看总资产、今日涨跌和持仓热力图。拖动曲线回看历史余额，按当天记录的汇率换算。
  - **收益日历**　在[日历](docs/dividend-analysis.md)核对股息和定期利息，分账户登记实际到账金额，对比去年同期收入。
  - **资产预测（Pro）**　根据每日记录估算未来 3 个月至 5 年的资产变化。从十种模型中选出最多五种进行比较，用[历史回测](docs/forecast.md)查看预测误差。
- **股票**　按[交易账户](docs/trading-accounts.md)分别记录同一只股票的成本、盈亏和股息，查看[公司行动](docs/corporate-actions.md)。平仓后仍可查阅交易历史。
- **[钱包](docs/asset-categories.md)**　切换卡片或列表，查看余额和最近变动。筛选账户时，顶部仍显示全部账户总额。同一银行的多张卡可用别名或尾号区分。查看定期预计利息，设置[到期提醒](docs/asset-categories.md#到期提醒)。
  - **加密货币（Pro）**　通过币安只读 API 查看现货、合约和带单资产，无需交易或转账权限。API 凭证不包含在 JSON 备份中。

货币符号位置和数字分隔符跟随手动选择的 App 语言。选择「跟随系统」时，按设备地区显示。

手动记账无需注册或连接券商，无广告、无跟踪。iOS 版 Pro 支持订阅或一次买断。资产记录保存在本机，支持生物识别、桌面组件和深浅主题。Pro 可备份全部数据，也可单独导入导出资产或 AI 投研。iOS 可选 iCloud 同步，投研同步默认关闭，Android 暂不支持云同步。

## 界面预览

截图使用演示数据，点击可查看大图。

### iPhone

| 股票 | 资产总览 | 收益日历 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/showcase/zh-light-stocks.webp" width="220" alt="股票">](docs/images/iphone-17-pro/showcase/zh-light-stocks.webp) | [<img src="docs/images/iphone-17-pro/showcase/zh-light-overview.webp" width="220" alt="资产总览">](docs/images/iphone-17-pro/showcase/zh-light-overview.webp) | [<img src="docs/images/iphone-17-pro/showcase/zh-light-analysis-calendar.webp" width="220" alt="收益日历">](docs/images/iphone-17-pro/showcase/zh-light-analysis-calendar.webp) |

| 资产预测 · Pro | 加密货币 · Pro | AI 投研 · Pro |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/showcase/zh-light-analysis-forecast.webp" width="220" alt="资产预测 · Pro">](docs/images/iphone-17-pro/showcase/zh-light-analysis-forecast.webp) | [<img src="docs/images/iphone-17-pro/showcase/zh-light-crypto.webp" width="220" alt="加密货币 · Pro">](docs/images/iphone-17-pro/showcase/zh-light-crypto.webp) | [<img src="docs/images/iphone-17-pro/showcase/zh-light-explore.webp" width="220" alt="AI 投研 · Pro">](docs/images/iphone-17-pro/showcase/zh-light-explore.webp) |

[iPad 展示图](docs/images/ipad-air-13/showcase/zh-light-stocks.webp) · [更多 iPhone 截图](docs/images/iphone-17-pro)

### Android

| 股票 | 资产总览 | 收益日历 |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-stocks.png" width="220" alt="股票">](docs/images/android-beta/phone/zh-light-stocks.png) | [<img src="docs/images/android-beta/phone/zh-light-overview.png" width="220" alt="资产总览">](docs/images/android-beta/phone/zh-light-overview.png) | [<img src="docs/images/android-beta/phone/zh-light-analysis-calendar.png" width="220" alt="收益日历">](docs/images/android-beta/phone/zh-light-analysis-calendar.png) |

| 资产预测 · Pro | 加密货币 · Pro | AI 投研 · Pro |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-analysis-forecast.png" width="220" alt="资产预测 · Pro">](docs/images/android-beta/phone/zh-light-analysis-forecast.png) | [<img src="docs/images/android-beta/phone/zh-light-crypto.png" width="220" alt="加密货币 · Pro">](docs/images/android-beta/phone/zh-light-crypto.png) | [<img src="docs/images/android-beta/phone/zh-light-explore.png" width="220" alt="AI 投研 · Pro">](docs/images/android-beta/phone/zh-light-explore.png) |

[平板展示图](docs/images/android-beta/tablet/zh-light-stocks.png) · [更多 Android 截图](docs/images/android-beta/phone)

## 反馈与交流

| 渠道 | 用途 |
| --- | --- |
| [GitHub Issues](https://github.com/bitlap/iAssets/issues) | 问题反馈与功能请求 |
| [邮箱](mailto:dreamylost@outlook.com) | dreamylost@outlook.com，直接联系开发者 |
| [微信交流（中文）](docs/images/community/wechat-admin.jpg) | 扫码添加管理员，备注 iAssets，由管理员邀请入群 |

<details>
<summary>微信交流（中文）：展开管理员二维码</summary>

扫码添加管理员，备注 **iAssets**，由管理员邀请入群。点击图片可查看原图。

<a href="docs/images/community/wechat-admin.jpg"><img src="docs/images/community/wechat-admin.jpg" width="280" alt="iAssets 微信群管理员的微信联系二维码"></a>

</details>

## 使用与开发

- **开始使用**：[演示指南](docs/first-use.md) · [免费额度与 Pro](docs/pro.md) · [计算口径](docs/dividend-analysis.md)
- **同步与备份**：同步、恢复或启用多账户前，请先升级所有设备；[兼容要求](docs/sync-storage.md#旧版与备份)见文档。
- **开发与发布**：[iOS](scripts/README.md) · [Android](docs/android.md) · [发布清单](RELEASE_CHECKLIST.md) · [Android 测试安装](docs/android-testing.md)

使用 Flutter 3.50.3 / Dart 3.14.3，先按平台指南配置环境，再选择对应命令运行：

```bash
flutter pub get
flutter run                    # iOS
flutter run --flavor internal  # Android 内测构建
```

界面修改需兼顾窄屏、大字体、RTL 和深浅主题；文档与注释使用中文。欢迎提交 Issue 或 PR，项目采用 [BSD 3-Clause](LICENSE) 许可证。
