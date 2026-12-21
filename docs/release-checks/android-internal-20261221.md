# Android 独立内测 Pro 与 master 出包

本轮按用户要求补齐仓库 Android 说明，并为 master CI 增加直接安装的测试 APK。内测免购买 Pro，不创建商店交易；Google Play 付款仍暂停。下载入口见 [测试指南](../android-testing.md)。

## 源码与分发

使用独立 `internalDebug` 配置，包名 `org.bitlap.assets.internal`，应用名称 `iAssets Test Pro`，界面标明「内测 Pro」。正式 `store` 配置不授予这份权益，Release 仍需要正式签名。仅 master 的推送／手动工作流在检查后上传 Actions 产物，不上传商店，不发布正式 GitHub Release。

实际 master 完整 SHA、构建号、APK 校验值与任务网址由产物中的 `evidence.json` 和 `SHA256SUMS` 记录；合并和 CI 分发回读结果另行补充，不将本机包当成 CI 产物。调试签名使用 CI 缓存，缓存丢失后的升级限制已写入测试指南。

## 合并前检查

| 项目 | 结果与证据 |
| --- | --- |
| 权益隔离 | 63 项相关 Flutter 测试通过，覆盖原有购买页、免费额度、失败路径及新增测试后端。原生校验拒绝非内测包、Release 或错误包名，不按本地备份、安装时间或真实商店交易伪造权益。见 `output/android-bootstrap/internal-unit-tests.log`。 |
| Android 原生 | 内测包实际启动、无需商店获得测试 Pro、禁止购买及显示 Banner 通过；商店配置的两项原生回归通过，确认不能获得测试 Pro。见 `internal-native-tests-retry.log`、`store-flavor-native-tests.log`。 |
| iOS 回归 | 模拟器 Debug 构建通过，命令不带 Android flavor，iOS 商店验证保持原有入口。见 `internal-ios-regression.log`。 |
| 文档与官网 | README 中英文主介绍、下载入口、平台区别及 docs 索引／同步／数字币／Pro／首次使用／发布测试说明已补齐，三语隐私页说明独立内测权益。官网本地 6 页、24 布局、96 次功能切换通过。见 `internal-website-check.log`。 |
| 仓库简介 | 已在 GitHub 网页保存 iPhone／iPad／Android 手机和平板说明，新增 android 与 android-app 主题，保留官网和原有主题。 |
| 构建问题 | AGP 默认关闭 flavor 的自定义资源生成，首次内测打包失败；显式启用 `resValues` 后重新编译并完成原生测试。保留首轮失败日志。 |
| 首轮 master | PR #204 已合并为 `42c619179e2459594a9dd925843695cd0f027ecb`。[Android CI](https://github.com/bitlap/iAssets/actions/runs/50775370241)通过并生成 `iAssets-Android-internal-Pro-4`；官网通过。全量 Flutter CI 为 1252 项通过、1 项失败：原有翻译键扫描仅检查共享目录，漏计 Android 平台专用键 `internalPro`。 |
| 翻译检查修复 | 导出 Android 平台文案注册表，静态键检查合并共享和平台英文键；新增平台三语键、动态参数及其他语言英文回退检查。保持原有共享 31 种语言的严格校验，未通过跳过断言掩盖缺失。14 项翻译测试本地通过，见 `internal-l10n-fix.log`。 |
| 首轮产物回读 | 实际下载 Actions 产物 #17426304860，ZIP SHA-256 为 `3172f786878f8a32007c6a11bc8ac13d83b91b57849e324ae67fc75d7cd938f3`；APK 为 `3.3.0-internal`（100004），源码 `42c619179e2459594a9dd925843695cd0f027ecb`，APK SHA-256 为 `6c99501cbc037afc780b2e45abe7637b5148984c1f1897206278e66eed5e102b`。校验文件与实际 APK 一致，apksigner 验证通过；专用 API 36 ARM 模拟器直接安装、冷启动成功，显示 Test Pro。见 `output/android-internal-ci-first/`，此为首轮历史包。 |
| 修复后 master | PR #205 合并为 `aabbaf545672ba02252476c17e64366dc2362a9f`。[Flutter CI](https://github.com/bitlap/iAssets/actions/runs/50777953397)全量 1254 项及格式／静态分析通过。[Android 任务](https://github.com/bitlap/iAssets/actions/runs/50777953436)首试商店配置原生测试通过，启动内测用例时 ADB 设备离线，尚未运行内测断言；已仅重跑失败任务，保留首次失败。 |
| 构建 100006 | 上述 Android 任务第二次通过，产物 #17430290074，APK SHA-256 为 `49c5f0676b1c2d6bf94ef8ee180a249d53bb1b2c5acb5817c803c0f4a3a8c07f`。实际下载 ZIP 及 APK 校验一致、签名有效；从 100004 覆盖安装被拒绝。两包证书不同，CI 日志确认 `~/.android/debug.keystore` 不存在、缓存未保存。此问题不能归为正常缓存过期，修复前不将此包作为最终交付。 |
| 签名缓存修复 | Gradle 显式读取 `IASSETS_ANDROID_DEBUG_KEYSTORE`，CI 在确定路径生成或恢复独立调试证书，并在测试前保存缓存。出包先验证 APK 签名，再与所选 keystore 导出的公开证书比较 SHA-256；不一致则停止。仅公开证书摘要进入证据，不导出私钥。原生 Gradle signingReport 本地通过，见 `explicit-debug-signing.log`。 |
| 工作流上下文修复 | PR #206 合并为 `edf5479043b5e236cf16626b5f01154c0d022b5f`；任务 #50782888855 在启动前失败，未生成 APK。此前仅核对 YAML 语法，漏掉 job 级 env 不允许使用 runner 上下文。现改为 github.workspace 下忽略目录的确定路径；actionlint 1.7.12 能重现原错误，修复后的工作流检查通过。见 `actionlint-before-fix.log`。本地显式证书 APK 构建及实际出包通过，签名不匹配的旧 APK 被拒绝且不生成产物。 |
| 仍待接通 | Google Drive 云端配置及真实 Google Play 购买仍待接通，测试 APK 禁用云同步开关。Google Play 付款继续暂停。 |

## 最终 CI 分发核验

2026-12-21，PR #207 合并后的 master 源码为 `96930f5aee7592d195ca2e8f2b919017f0622f8d`。本次 APK 仅对应此提交，后续文档提交不改变已构建源码。

| 项目 | 实际结果 |
| --- | --- |
| 版本与实际构建 | `3.3.0-internal`（100010），包名 `org.bitlap.assets.internal`，Debug、普通应用入口，不是 testOnly 包。 |
| Android CI | [任务 #10](https://github.com/bitlap/iAssets/actions/runs/50783404525)成功；商店配置 2 项、内测配置 1 项原生测试通过，包含测试 Pro 与购买隔离。 |
| 签名缓存 | CI 日志于 10:46:33 UTC 确认保存 `iassets-internal-debug-keystore-v2`，早于模拟器测试；出包核对实际签名与明确指定的 keystore 一致。缓存未来仍可能过期，不承诺永久升级签名。 |
| 全量检查 | [Flutter CI](https://github.com/bitlap/iAssets/actions/runs/50783404173)1254 项测试、格式／静态分析和文档范围检查通过；本轮不运行 iOS 标签专用原生任务。此前 iOS 模拟器构建结果见上表。 |
| 下载产物 | [iAssets-Android-internal-Pro-10](https://github.com/bitlap/iAssets/actions/runs/50783404525/artifacts/17429798713)，保留 30 天。实际下载 ZIP SHA-256：`05322872699282bde3f788beb8ae268d17f36e2ec5dd17a93f107c3a8f69781d`，与 GitHub 记录一致。 |
| APK 校验 | `iAssets-3.3.0-internal-100010-96930f5aee75.apk`；SHA-256：`4b3b72edf4b86420bb0cf66534007c47896581e8cbd79fd49db10e721b7a0071`，实际文件、`SHA256SUMS`、`evidence.json` 一致。 |
| 独立签名验证 | 本机 apksigner 验证通过，公开证书 SHA-256：`749564d360e6f1f890e5eecd94b68f880585a8176005809a0b465106f628232d`，与 CI 证据一致。仅存公开摘要，未下载签名私钥。 |
| 安装 | 实际 CI APK 在专用 API 36 ARM 模拟器安装并冷启动通过；早期构建签名不同，测试指南明确要求先备份再卸载重装。真机与 Google Play 验收未执行。 |
| 官网 | master 官网部署 #50775370654 检查、部署、线上验证均通过；另回读三语隐私政策为 HTTP 200，包含 Android 与免购买测试 Pro 说明。 |

本地复核文件位于忽略目录 `output/android-internal-ci-100010/`，原始 CI 日志与下载核验结果保留。没有上传商店或新 iOS 构建，没有付款或发布正式 GitHub Release。
