# Android 与 Google Play

平台目录为小写 `android/`，包名 `org.bitlap.assets`。Android 与 iOS 共用资产模型、计算、账户、年度与月度统计、备份格式及响应式布局。历史公共入口 `IcloudStorage` 保留名称，实际传输已通过 [`CloudBackend`](../lib/services/platform/cloud_backend.dart) 分派。

## 平台边界

| 能力 | iOS | Android | 共用层 |
| --- | --- | --- | --- |
| 云同步 | 原有 iCloud Documents | Google Identity + Drive appDataFolder | CRDT、冲突、删除标记、换号确认 |
| Pro | 原有 StoreKit 2 / AppTransaction | Play Billing + 服务端验证 | 免费限制、期限、方案与恢复入口 |
| [AI 投研](ai-explore/architecture.md) | iCloud 钥匙串、BGAppRefreshTask | Keystore 加密、WorkManager | 独立 SQLite 研究库，支持 JSON 备份，iOS 可单独开启投研同步 |
| 交易所凭证 | 可同步 Keychain | 本机 AndroidKeyStore AES-GCM | 只读查询、排除导出 |
| 应用锁 | LocalAuthentication | local_auth_android + FlutterFragmentActivity | 前后台锁定状态与解锁界面 |
| 到期提醒 | UserNotifications | 通知权限、非精确 AlarmManager、开机及时间变化重排 | 日期规则、账户覆盖、最多 60 组 |
| 小组件 | WidgetKit | AppWidgetProvider / RemoteViews | 只传汇总、隐藏金额、导航 |
| 后台收益和总览 | workmanager_apple | workmanager_android，最短 15 分钟 | 按设备本地日期保存完整估值；股票收盘日线以每小时为目标检查缺口，实际执行时机由系统决定 |
| 评分 | StoreKit | Play In-App Review | 频次与空闲时机 |

[`PlatformServices`](../lib/services/platform/platform_services.dart) 提供商店及条款链接。Android 特定文案在 [`android_strings.dart`](../lib/l10n/android_strings.dart)，简中、繁中、英文提供专用文案，其他语言的相关新增段落回退英文，其他原有文案沿用语言注册表。Android 不声称凭证可通过钥匙串同步。Cupertino UI 是跨平台 Flutter 界面库，不是 iOS 原生依赖。

只引入官方 Google 登录和购买的 Android 实现包并显式初始化，不为 iOS 引入另一套购买 SDK。插件中的 iOS／Darwin 实现供 iOS 使用，Android 注册对应 Android 实现。自定义 Swift 通道需要 Kotlin 实现，不能依赖打包器转换。

内测 APK 的下载、免费测试 Pro、独立包名及升级说明见 [Android 内测指南](android-testing.md)。`store` flavor 保留正式商店规则，`internal` flavor 采用 Release 模式按架构分包，供直接安装测试；iOS 不使用这两个 Android flavor。

## Google Drive

Android 默认关闭同步。用户开启开关才显示登录与授权，仅申请 `https://www.googleapis.com/auth/drive.appdata`。后台不弹出登录或授权。账号 ID 与邮箱只在本机用于账号绑定，不存密码或访问令牌。

使用每设备、内容寻址的不可变副本。分页完整下载且摘要通过后才切换镜像；中断不会误认空账本。上传不覆盖其他设备，独立回读后仅清理同设备且被新 CRDT 完整包含的旧副本。并发、删除与冲突保留。账号目录隔离并沿用换号确认流程。凭证、隐私偏好及提醒不进 Drive。

需要在 Google Cloud 启用 Drive API，为包名和调试／正式签名 SHA-1 配置 Android OAuth 客户端、Web OAuth 客户端及同意屏幕／测试用户。通过 `GOOGLE_SERVER_CLIENT_ID` 提供 Web 客户端 ID；它不是密钥。iOS 与 Android 分别使用 iCloud 和 Drive，跨平台使用不含凭证的备份迁移。

## Google Play

Apple 与 Google Play 分别购买和恢复。免费额度和 Pro 功能相同，Android 不赠送 Apple 老用户永久权益。Play 商品使用独立短 ID：

| 商品 | 类型 | 美国区对齐目标 |
| --- | --- | --- |
| `iassets_pro_monthly` | 月付，base plan `monthly` | USD 1.99；符合资格时免费 1 个日历月 |
| `iassets_pro_yearly` | 年付，base plan `yearly` | USD 19.99 |
| `iassets_pro_lifetime` | 非消耗型买断 | USD 39.99 |

只显示 Google 返回的当地价格。试用仅接受 1 个周期 `P1M` 免费阶段加正常续费阶段，不按 30 天推算，不把零元试用价当续费价。其他介绍优惠和分期不显示为标准方案。各地区价格点、税费、发行范围和真实账号资格仍待商店核对，不能声称已全部对齐，也不扩大 iOS 既有发行范围。

[`server/google_play`](../server/google_play/verification.py) 提供 `/verify`。客户端把精确购买请求摘要绑定到 Standard Play Integrity 令牌；服务端向 Google 解码，核对包名、Play 签名证书、安装许可、请求摘要和时效，使用 Google 的标准重放防护，再查询 Publisher API。Google 返回的期限和状态决定权益，支持有效期内的已取消订阅和宽限期，拒绝待付款、过期、暂停、欠款保留及撤销。买断不消耗，验证后服务端确认购买；确认超时后下次先 GET 再补确认。

没有额外 App 账户；恢复时重新查询 Play 账户的购买令牌，Apple 不参与。购买令牌是敏感凭据，不写日志、备份或返回其他客户端。服务不保存购买令牌、账本、邮箱或交易所凭证。不能凭本机布尔值、安装时间或导入文件解锁；未配置验证服务时禁用购买，保留已有资产。

本地验证：`python3 -m unittest server.google_play.test_verification`。部署建议使用 Python 3.13（见服务端 Dockerfile），安装 [`requirements.txt`](../server/google_play/requirements.txt)，使用 Application Default Credentials／工作负载身份，为目标 App 配置购买查询与确认权限，启用 Publisher 和 Play Integrity API。设置 `PLAY_CERTIFICATE_DIGESTS` 为 Play App Signing 证书 SHA-256 Base64URL 摘要（可逗号分隔），不是上传证书。使用 HTTPS、代理限流、请求体大小限制，关闭访问日志及采集请求正文的错误监控：

```bash
uvicorn server.google_play.app:app --host 127.0.0.1 --port 8080 --no-access-log
```

App 构建参数为 `GOOGLE_PLAY_VERIFY_URL=https://<实际服务>/verify` 和 `GOOGLE_CLOUD_PROJECT_NUMBER=<已关联项目编号>`。创建资源、分配安全权限或发生费用前按具体资源确认，客户端绝不包含服务账号密钥。

## 构建与验收

Flutter 3.50.3 / Dart 3.14.3、完整 JDK 21、SDK 36、NDK 28.2.13676358；最低 Android 7.0（API 24），Java 时间 API 使用 core-library desugaring。两代备份规则及 `allowBackup=false` 同时排除系统云备份和设备转移。隐私开关隐藏小组件金额，应用锁启用时设置 FLAG_SECURE 保护后台预览和截屏。

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --flavor store --no-pub
flutter drive --flavor store --driver=test_driver/android_platform_driver.dart \
  --target=integration_test/android_platform_test.dart --no-pub --no-dds -d emulator-5580
python3 scripts/capture_android.py --device emulator-5580 --output output/android-review/phone --language all --flavor internal
python3 scripts/capture_android.py --device emulator-5582 --output output/android-review/tablet --language all --flavor internal
```

使用专用模拟器及同一演示种子采集真实 PNG，不使用用户资产或凭证。当前 Flutter 的原生 test 入口在本机出现 DDS／golden-stream 协议错误，使用同一 integration_test 的官方 drive 入口，不绕过功能断言。workmanager_android 暂使用旧 KGP，当前可构建，Flutter 已提示未来版本将移除兼容，升级时复查。

签名读取 `IASSETS_ANDROID_KEY_PROPERTIES` 指向的仓库外文件，或忽略文件 `android/key.properties`，字段为 `storeFile`（建议绝对路径）、`storePassword`、`keyAlias`、`keyPassword`。缺失时 Gradle 拒绝 Release，绝不使用调试签名替代。

Google Play 付款暂停；尚未创建商品、正式上传密钥、OAuth 客户端或部署验证服务。内测 APK 使用独立包名和调试签名，测试 Pro 不读取真实商店交易，经 Actions 构建后附到同版本 Release 草稿，公开发布后随该版本分发。本轮不付款、不上传商店、不部署收费服务。真实登录、两设备同步、撤权换号、购买恢复／续订／退款、地区价格及 Play 审核仍未验证，模拟测试不能代替商店验收。三语隐私政策的 Android 及独立内测说明已随 master 官网流程部署，见[本轮记录](release-checks/android-internal-20261221.md)。证据保存在忽略的 `output/android-bootstrap/` 与 `output/android-review/`，区分工作区截图和干净提交。

依据：[Flutter 插件](https://docs.flutter.dev/packages-and-plugins/developing-packages)、[Drive 应用数据](https://developers.google.com/workspace/drive/api/guides/appdata)、[购买验证](https://developer.android.com/google/play/billing/security)、[Play Integrity](https://developer.android.com/google/play/integrity/setup)、[提醒](https://developer.android.com/develop/background-work/services/alarms)、[通知权限](https://developer.android.com/develop/ui/compose/notifications/notification-permission)。
