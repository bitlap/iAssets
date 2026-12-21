# Android 内测 APK

Android 手机和平板使用同一个 APK，最低 Android 7.0（API 24）。此阶段通过 GitHub Actions 提供直接安装包，Google Play 付款和注册仍暂停，不需要 Google Play 账号或真实付款。

## 下载与安装

1. 打开 [Android 工作流](https://github.com/bitlap/iAssets/actions/workflows/android.yml?query=branch%3Amaster)，选择最新成功的 `master` 任务。
2. 在 **Artifacts** 下载 `iAssets-Android-internal-Pro-<编号>`；GitHub 下载产物通常需要登录。
3. 解压 ZIP，安装其中唯一的 APK；按设备提示允许该来源安装应用。
4. 核对应用名称 `iAssets Test Pro` 和界面的「内测 Pro」标识。包名为 `org.bitlap.assets.internal`，不会覆盖未来的正式包 `org.bitlap.assets`。

产物同时提供 `SHA256SUMS`、`evidence.json` 和安装说明，记录实际源码完整 SHA、版本、构建号和校验值。这里只通过 Actions 分发测试 APK，不附加到正式源码 Release，不上传 App Store 或 Google Play。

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

平台结构与 Google Play 后续接入见 [Android 开发说明](android.md)，权益差异见 [Pro 说明](pro.md)。
