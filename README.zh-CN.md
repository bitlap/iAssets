<p align="center"><img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_1024.png" width="80" alt="iAssets"></p>
<h1 align="center">iAssets</h1>
<p align="center">简体中文 · <a href="README.md">English</a></p>
<p align="center">看持仓，记股息，汇总多币种资产。</p>
<p align="center">
  <a href="https://bitlap.org/iAssets/zh-hans/">官网</a> ·
  <a href="https://apps.apple.com/us/app/iassets/id6790114856">App Store 下载</a> ·
  <a href="https://testflight.apple.com/join/ZwARcf86">iOS TestFlight 测试版</a> ·
  <a href="https://github.com/bitlap/iAssets/releases">Android 内测 APK</a> ·
  <a href="changelog/3.4.0.md">3.4.0 测试版更新日志</a> ·
  <a href="docs/README.md">使用与开发文档</a> ·
  <a href="#反馈与交流">反馈与交流</a>
</p>
<p align="center">
  <a href="https://github.com/bitlap/iAssets/releases/latest"><img src="https://img.shields.io/github/v/release/bitlap/iAssets?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC" alt="GitHub 最新正式版本"></a>
  <a href="#使用与开发"><img src="https://img.shields.io/badge/iOS-16%2B-000000.svg" alt="最低支持 iOS 16"></a>
  <a href="docs/android-testing.md"><img src="https://img.shields.io/badge/Android-7.0%2B_%E5%86%85%E6%B5%8B-3DDC84.svg" alt="Android 7.0 及以上内测"></a>
  <a href="https://github.com/bitlap/iAssets/actions/workflows/flutter-ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/bitlap/iAssets/flutter-ci.yml?branch=master&amp;label=%E6%9E%84%E5%BB%BA%E6%A3%80%E6%9F%A5" alt="主分支 CI 状态"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-BSD--3--Clause-blue.svg" alt="BSD 3-Clause 许可证"></a>
</p>

iAssets 是支持 iPhone、iPad 和 Android 手机／平板的开源资产管理 App，集中查看股票、股息、存款与多币种资产。

测试版无需购买。Android 尚未上架 Google Play；App Store 正式版在中国大陆以外地区提供。

## 主要功能

- **资产预测（3.4 测试版 · Pro）**　在**分析 → 资产预测**用每日资产快照估算未来 3 个月至 5 年的变化。十种模型可选，最多同时比较五种，并用实际余额做[历史回测](docs/forecast.md)。每种模型都显示所需记录。
- **追踪股票持仓**　同一只股票可分[交易账户](docs/trading-accounts.md)记录成本、股息和平仓历史。可校正股数与成本，查看盈亏曲线和[公司行动](docs/corporate-actions.md)。平仓后仍可回看交易、股息和盈亏，重新开仓单独记账。
- **查看收入日历**　在[收入日历](docs/dividend-analysis.md)按时间和收入类型筛选待核对项，分账户登记股息，试算存款到期可用资金。查看持股数量、每股派息和定期利息变化对同比收入的影响。
- **只读查看币安资产**　查看现货、合约和带单资产。iOS 可通过系统 iCloud 钥匙串同步凭证；Android 凭证在本机加密保存，JSON 导出均不包含凭证。App 不执行交易或转账。
- **管理现金与存款**　记录现金、存款、理财和自定义资产，可选填[银行、钱包或证券标识](docs/asset-categories.md#银行钱包或证券)。查看[定期月均收益与到期利息](docs/asset-categories.md#定期收益)。允许通知后，[到期提醒](docs/asset-categories.md#到期提醒)默认在到期前 3 天上午 9 点发送，自动转存的存款默认不提醒。
- **查看资产总览**　在[总览](docs/dividend-analysis.md)查看各类资产的今日涨跌，缩放持仓热力图。拖动曲线回看历史总资产，切换币种按当天记录的汇率换算。每日记录支持 iCloud 同步和备份恢复。
- **查看币种分布**　按[币种](docs/asset-categories.md#币种分布)查看资产明细，试算汇率变动对总额的影响。试算结果不计入收益。

数据保存在本地，支持生物识别、桌面组件和深浅主题。iOS 可选 iCloud 同步；Android 云同步暂未开放。

## 界面预览

以下为测试版演示界面，点击查看大图。

### iPhone

| 汇总多币种资产 | 查看股息和利息日程 | 记录股票买卖与盈亏 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-assets.webp" width="220" alt="多币种资产汇总及每笔资产的银行、钱包或证券标识">](docs/images/iphone-17-pro/zh-light-assets.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-calendar.webp" width="220" alt="查看股息和利息日程">](docs/images/iphone-17-pro/zh-light-analysis-calendar.webp) | [<img src="docs/images/iphone-17-pro/zh-light-stocks.webp" width="220" alt="记录股票买卖与盈亏">](docs/images/iphone-17-pro/zh-light-stocks.webp) |

| 查看年度收入贡献 | 预测资产变化 · Pro | 只读查看币安资产 |
| --- | --- | --- |
| [<img src="docs/images/iphone-17-pro/zh-light-analysis-annual.webp" width="220" alt="查看年度收入贡献">](docs/images/iphone-17-pro/zh-light-analysis-annual.webp) | [<img src="docs/images/iphone-17-pro/zh-light-analysis-forecast.webp" width="220" alt="预测资产变化 · Pro">](docs/images/iphone-17-pro/zh-light-analysis-forecast.webp) | [<img src="docs/images/iphone-17-pro/zh-light-crypto.webp" width="220" alt="只读查看币安资产">](docs/images/iphone-17-pro/zh-light-crypto.webp) |

[iPad 展示图](docs/images/ipad-air-13/zh-light-analysis-forecast.webp) · [更多 iPhone 截图](docs/images/iphone-17-pro)

### Android（测试版）

| 汇总多币种资产 | 查看股息和利息日程 | 记录股票买卖与盈亏 |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-assets.png" width="220" alt="多币种资产汇总及每笔资产的银行、钱包或证券标识">](docs/images/android-beta/phone/zh-light-assets.png) | [<img src="docs/images/android-beta/phone/zh-light-analysis-calendar.png" width="220" alt="查看股息和利息日程">](docs/images/android-beta/phone/zh-light-analysis-calendar.png) | [<img src="docs/images/android-beta/phone/zh-light-stocks.png" width="220" alt="记录股票买卖与盈亏">](docs/images/android-beta/phone/zh-light-stocks.png) |

| 查看年度收入贡献 | 预测资产变化 · Pro | 只读查看币安资产 |
| --- | --- | --- |
| [<img src="docs/images/android-beta/phone/zh-light-analysis-annual.png" width="220" alt="查看年度收入贡献">](docs/images/android-beta/phone/zh-light-analysis-annual.png) | [<img src="docs/images/android-beta/phone/zh-light-analysis-forecast.png" width="220" alt="预测资产变化 · Pro">](docs/images/android-beta/phone/zh-light-analysis-forecast.png) | [<img src="docs/images/android-beta/phone/zh-light-crypto.png" width="220" alt="只读查看币安资产">](docs/images/android-beta/phone/zh-light-crypto.png) |

[平板展示图](docs/images/android-beta/tablet/zh-light-analysis-forecast.png) · [更多 Android 截图](docs/images/android-beta/phone)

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
flutter run --flavor internal  # Android 测试版
```

界面修改需兼顾窄屏、大字体、RTL 和深浅主题；文档与注释使用中文。欢迎提交 Issue 或 PR，项目采用 [BSD 3-Clause](LICENSE) 许可证。
