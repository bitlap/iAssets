# Android 内测 APK

Android 手机和平板使用同一个 APK，最低 Android 7.0（API 24）。GitHub Actions 构建并验证后，通过公开 GitHub Pre-release 提供直接安装包，Google Play 付款和注册仍暂停，不需要 Google Play 账号或真实付款。

## 下载与安装

1. 打开 [GitHub Releases](https://github.com/bitlap/iAssets/releases)，选择最新的 **Android Test Pro** 预发布版。
2. 点击 Release note 顶部的 **下载 APK**，或在 **Assets** 选择 `.apk` 文件，无需登录 Actions。
3. 直接安装 APK，按设备提示允许该来源安装应用。
4. 核对应用名称 `iAssets Test Pro` 和界面的「内测 Pro」标识。包名为 `org.bitlap.assets.internal`，不会覆盖未来的正式包 `org.bitlap.assets`。

公开下载区仅提供 **APK 和 GitHub 自动生成的源码 ZIP／tar.gz**。测试版使用独立标签 `android-test-<版本>-<构建>`，标记 Pre-release，不改变正式 Latest，也不上传 App Store 或 Google Play。`SHA256SUMS`、`evidence.json` 和安装说明保留在 Actions 原始产物中，记录源码完整 SHA、版本、构建号及签名摘要；原始 ZIP 保留 30 天。

## 测试权益与数据

**内测包直接开放 Pro，无需购买。**可测试不限数量、数字币只读查询、导入导出和自定义股票等功能；不显示购买和恢复入口。它不是永久买断或真实订阅，不产生商店订单，也不会给 Apple／Google 账户增加权益。备份只迁移账本，不包含 Pro 状态或交易所凭证。

测试权益只在 `internalDebug` 生效。Dart 选择内测后端后，原生层还核对实际包名、flavor 和 Debug 标记；`store` 或 Release 包不能启用这份测试权益。正式包继续执行原来的商店验证，免费额度和价格规则不变。

当前测试包仅在本机保存账本，Google Drive 登录和同步入口禁用；跨设备可手动导出／导入备份。凭证在 AndroidKeyStore 本机加密保存，不进入备份。APK 可以离开商店安装，不代表行情、汇率或交易所查询无需网络；断网时保留已有数据，使用可用缓存。

建议先从使用指南进入演示组合，再验证添加、编辑、股息登记、年度／月度统计、备份和手机／平板分列。测试包与正式包数据隔离，不会自动读取正式版数据。真实资产或 API 查询仍需自行确认只读权限。

## 签名与升级

测试 APK 使用调试签名，CI 显式指定证书文件，并在运行模拟器前保存 master 缓存；出包时核对实际 APK 证书与该文件一致，公开证书摘要写入 `evidence.json`。缓存仍可能被清理，签名变化时 Android 将拒绝覆盖升级；**先导出账本备份，再卸载并重装**，凭证需要重新添加。正式发行将单独配置持久签名，不使用此调试证书。不要把测试包当成商店正式版本。

早期构建 100004／100006 的签名缓存路径有误，不能覆盖升级到修复后的包。如果已安装这两个构建，也请先备份、卸载旧内测版，再安装新包；正式版不受影响。

## 开发与 CI

```bash
flutter pub get --enforce-lockfile
flutter run --flavor internal
flutter build apk --debug --flavor internal --no-pub
```

Android CI 对 PR 和相关分支执行商店配置的构建、平台测试及模拟器验证，并验证内测 Pro 的原生边界。只有 `master` 推送或在 master 手动运行工作流，才在检查通过后生成普通应用入口的内测 APK 并上传产物，保留 30 天；构建号使用独立递增范围，不改变 iOS 构建号。

[Android Test Release 工作流](../.github/workflows/android-prerelease.yml)在 master Android 任务成功后执行，还会等待同一源码的 master Flutter CI 成功，再验证构建来源、独立包名、测试权益与 APK 校验值。仅将 APK 上传到独立草稿，摘要一致后才公开；标签、正文或附件冲突时停止，不覆盖。旧流程公开的三份校验／安装材料，经确认与原 CI 产物一致后移除，正文同步精简下载链接。超时或部分成功可在 Actions 手动输入原 Android `run_id` 重试。正式 iOS Release 草稿继续沿用 App Store 上架流程。

平台结构与 Google Play 后续接入见 [Android 开发说明](android.md)，权益差异见 [Pro 说明](pro.md)。
