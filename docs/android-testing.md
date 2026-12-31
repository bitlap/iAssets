# Android 内测 APK

内测包按设备处理器架构构建，最低 Android 7.0（API 24）。同一架构的手机和平板使用同一个 APK。GitHub Actions 构建并验证后，附到同版本 Release 草稿，随该版本公开发布，Google Play 付款和注册仍暂停，不需要 Google Play 账号或真实付款。

## 下载与安装

1. 已公开版本：打开 [GitHub Releases](https://github.com/bitlap/iAssets/releases)，查看对应 `v<版本>` 的 **Android 测试版** 章节，选择与设备架构匹配的 APK。
2. 草稿阶段：打开 [Android CI](https://github.com/bitlap/iAssets/actions/workflows/android.yml?query=branch%3Amaster)，在最新成功 master 任务的 Artifacts 下载 ZIP，解压后选择与设备架构匹配的 APK；下载 Actions 产物通常需要登录 GitHub。
3. 按设备提示允许该来源安装应用。核对名称 `iAssets Test Pro` 和界面的「内测 Pro」标识；包名 `org.bitlap.assets.internal` 可与正式包并存。

| APK 后缀 | 适用设备 |
| --- | --- |
| `arm64-v8a` | 大多数 Android 手机和平板 |
| `armeabi-v7a` | 只支持 32 位 ARM 的设备 |
| `x86_64` | 64 位 x86 设备或模拟器 |

**不再为 Android 测试包创建独立 Release 或独立发布标签。** APK 与测试说明只放在同版本的原有草稿／正式 Release。GitHub 草稿仅对仓库发布者可见。草稿及正式 Release 的 Android 章节均按架构列出 APK 大小与独立下载链接；日常测试仍可从 CI 获取 ZIP，再选所需 APK。公开 Assets 仅有 APK 和 GitHub 自动源码 ZIP／tar.gz，校验文件、构建证据及安装说明保留在 Actions 原始产物中（30 天）。

Android 测试 APK 有自己的实际构建号和源码 SHA，章节明确标示来源，不将其冒充正式 iOS 归档或该正式源码 tag 的同源二进制。

**Android 目前在草稿与正式 Release 中均为测试版。** 主版本公开只表示 APK 可以公开下载，不会将 Android 变成正式版，也不代表已上架 Google Play。两种状态共用相同的测试标识和说明，公开下载链接也明确标注「Android 测试版 APK」。

## 测试权益与数据

**内测包直接开放 Pro，无需购买。**可测试不限数量、加密货币只读查询、导入导出和自定义股票等功能；不显示购买和恢复入口。它不是永久买断或真实订阅，不产生商店订单，也不会给 Apple／Google 账户增加权益。备份只迁移账本，不包含 Pro 状态或交易所凭证。

测试权益由 `internal` flavor 和独立包名共同控制。开发调试和 Release 模式的内测包都可以体验 Pro。正式包继续执行原来的商店验证，免费额度和价格规则不变。

当前测试包仅在本机保存账本，Google Drive 登录和同步入口禁用；跨设备可手动导出／导入备份。凭证在 AndroidKeyStore 本机加密保存，不进入备份。APK 可以离开商店安装，不代表行情、汇率或交易所查询无需网络；断网时保留已有数据，使用可用缓存。

建议先从使用指南进入演示组合，再验证添加、编辑、股息登记、年度／月度统计、备份和手机／平板分列。测试包与正式包数据隔离，不会自动读取正式版数据。真实资产或 API 查询仍需自行确认只读权限。

手动生成报告后切到后台，允许通知时可查看当前阶段、数量和进度或取消。点通知打开对应任务，完成后查看该次报告。多个智能体并行时，分别核对跳转和取消。通知使用系统计时器显示已用时间，实际显示由设备决定。Android 16 支持实时更新的设备可在状态栏显示进度，其他设备使用普通通知。系统限制、强制停止或移除最近任务可能中断生成。详见[投研验收清单](ai-explore/review.md)。

[AI 投研](ai-explore/README.md)可先用免费示例验证。真实模型测试和报告可能收费。安装采用新研究库的内测包后，旧研究记录不会自动导入，请重新配置模型、资讯源和智能体。资产备份不包含研究记录或密钥。

## 签名与升级

Release 模式的内测包沿用原内测签名、独立包名及递增构建号，签名一致时可以覆盖升级。CI 核对每种架构的 APK 含对应的 Flutter 引擎和 AOT 代码，确认应用不可调试，并将签名摘要、文件大小及 SHA-256 写入 `evidence.json`。缓存仍可能被清理，签名变化时 Android 将拒绝覆盖升级；**先导出账本备份，再卸载并重装**，凭证需要重新添加。正式发行将单独配置持久签名，不使用此调试证书。不要把测试包当成商店正式版本。

早期构建 100004／100006 的签名缓存路径有误，不能覆盖升级到修复后的包。如果已安装这两个构建，也请先备份、卸载旧内测版，再安装新包；正式版不受影响。

## 开发与 CI

```bash
flutter pub get --enforce-lockfile
flutter run --flavor internal
env 'ORG_GRADLE_PROJECT_force-version-code-ignoring-abi=true' flutter build apk --release --split-per-abi --flavor internal
```

Android CI 对 PR 和相关分支执行商店配置的构建、平台测试及模拟器验证，并验证内测 Pro 的原生边界。CI 构建三个 Release 模式内测 APK，并在模拟器上验证从调试内测包覆盖安装 x86_64 APK；只有 master 构建上传产物，保留 30 天；构建号使用独立递增范围，不改变 iOS 构建号。

[Android Release Assets 工作流](../.github/workflows/android-prerelease.yml)在 master Android 任务成功后，等待同源 Flutter CI 成功，核对 APK、构建证据和签名摘要，再更新同版本草稿中的 APK 与 Android 章节。草稿刷新和 APK 同步共用串行锁，保留已核验的构建信息；旧任务重试不能回退到更老的包，同版本已公开后日常构建不覆盖正式附件。

master 的 Flutter 检查按提交独立运行，连续合并不会取消前一个 Android 包所需的同源验证。若历史任务已被取消，先重跑该提交被取消的 Flutter CI 任务，成功后重试失败的 APK 同步工作流，或以原 Android `run_id` 手动重试。可复用现有 APK；不能用其他提交的 CI 代替同源验证，也不需要重复打包。

[Release Drafter 工作流](../.github/workflows/release-drafter.yml)在 master／手动触发时维护原版本草稿；推送 `v<版本>` tag 或版本发布时自动补齐 Android 章节，不创建或移动 Git tag，也不代替 App Store 上架后的正式发布门槛。历史 tag 的 Flutter CI 完成后也会补查。标签对应的主说明从实际 tag 归档读取，已公开的主说明保留原文。

合并旧独立预发布时，先把原 APK 上传到同版本草稿并验证一致，再撤掉旧 Release，历史 Git tag 保留追溯。遇到重复草稿、未知附件或摘要冲突时停止；请求超时先回读，可输入原 Android `run_id` 重试。

平台结构与 Google Play 后续接入见 [Android 开发说明](android.md)，权益差异见 [Pro 说明](pro.md)。
