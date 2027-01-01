# iOS Release 编译与上传

本页仅说明 iOS。Android 的平台分层、Google Drive／Play 配置、签名和截图步骤见 [Android 接入说明](../docs/android.md)。

按[发布清单](../RELEASE_CHECKLIST.md)选择阶段和记录证据。本指南提供工具和命令，仅在需要新构建且获准上传时使用上传命令。

使用 App Store Connect **团队 API Key**，从 App Store Connect 获取 Key ID、Issuer ID 和 `.p8` 私钥；账号/API Key 需要具有该 App 的上传权限。私钥保存在仓库外，本机需安装 Flutter、完整 Xcode、CocoaPods，并准备签名证书或启用 Xcode 自动签名。

以下命令均在项目根目录执行。

独立工作区需要恢复被忽略的 `ios/Config.xcconfig`，其中配置实际团队，例如 `DEVELOPMENT_TEAM = RJRN9XZY88`。Flutter 配置阶段从 Xcode 工程读取团队；`release_ios.env` 中的 `APPLE_TEAM_ID` 不会自动写入该文件。发布前同时核对这两处团队与 App、Widget 描述文件，避免配置阶段误报缺少开发证书。

```bash
cp -n scripts/release_ios.env.example scripts/release_ios.env
# 编辑 scripts/release_ios.env，填写密钥、老用户分界时间和隐私政策 URL

# 检查配置、查看命令，不编译或上传
./scripts/release_ios.sh --dry-run

# 一键编译、签名、导出 IPA 并上传 App Store Connect
./scripts/release_ios.sh

# 仅上传 TestFlight 内部测试构建，不能用于外部测试或 App Store 正式发布
./scripts/release_ios.sh --internal-testflight
```

脚本自动读取同目录的 `release_ios.env`，无需手动 `source`。外部环境变量优先于文件配置，例如：

```bash
BUILD_NUMBER=2 ./scripts/release_ios.sh
```

版本默认读取 `pubspec.yaml`，构建号读取 `+` 后缀（缺省为 `1`），可通过 `BUILD_NAME`、`BUILD_NUMBER` 覆盖。团队默认读取 `ios/Config.xcconfig`，也可指定 `APPLE_TEAM_ID`。本地和 CI 默认固定构建号。先对照后台和正在运行的任务选取未占用且递增的编号。第一段为 1 至 4 位正整数，其余最多两段，各为 0 至 99，不补零。仅本地明确需要 Xcode 上传时改号才设置 `IOS_MANAGE_BUILD_NUMBER=true`，此时本地导出编号可能与 Apple 不同，按后台实际值登记。

本地自动签名和 CI 手动签名都在上传前检查锁文件、归档、dSYM 和 IPA。自动签名的中间归档可以使用开发权限，导出的 IPA 必须具有生产签名、有效描述文件和精确的 iCloud 与推送权限。脚本将本地校验信息和上传命令结果写入 `evidence.json`，另存 `SHA256SUMS`。归档、IPA、导出配置及各阶段日志默认保存在 `output/ios-releases/` 的独立目录；可用 `RELEASE_OUTPUT_DIR` 指定一个尚不存在的目录。指定该目录做预演时也会生成本地配置；实际归档须另用一个尚不存在的目录，保留预演结果。任何阶段失败立即停止，上传成功后仍需等待 Apple 处理，不会自动提交审核或发布。

清理构建缓存时保留发布归档、IPA、dSYM 和验证日志。新发布默认与 `build/` 分开保存，避免 `flutter clean` 同时删除发布证据。历史版本仍可能位于 `build/ios/releases/`，清理前必须迁移并核对其归档、IPA、dSYM 和日志；也可用 `RELEASE_OUTPUT_DIR` 指定独立保存位置。编译缓存可重新生成，已上传包对应的签名归档与符号文件应单独保留。

`pubspec.lock` 与 `ios/Podfile.lock` 均提交到仓库。构建后锁文件出现差异时，先核对实际依赖和包管理器迁移，再提交对应变更；不能仅因它由工具生成就还原。已迁移到 Swift Package Manager 的插件不再列入 CocoaPods 锁文件，仍由 Dart 依赖锁定版本。

本地原生 XCTest 与 Release 归档配置顺序执行，不并发运行。依赖解析会重建临时插件包；若原生测试提示插件最低系统为 iOS 13，先执行 `flutter build ios --simulator --debug --config-only --no-codesign --no-pub` 恢复配置，再运行 XCTest，中间不再执行 `flutter pub get`。应用最低 iOS 版本维持 16，不手工提交生成的插件配置。

### 本机隔离签名

本机默认读取仓库外的 `~/.config/iassets/signing.json`，也可用 `IOS_SIGNING_CONFIG` 指定其他文件。配置引用现有 Apple Distribution 证书、对应未加密 PKCS#8 PEM 私钥及可选的中间证书；私钥须属于当前用户，权限为 `0600` 或更严格。示例：

```json
{
  "certificate": "/absolute/private/distribution.cer",
  "private_key": "/absolute/private/distribution-key.pem",
  "intermediates": ["/absolute/private/wwdr.cer"]
}
```

配置 `IOS_APP_PROFILE_NAME` 和 `IOS_WIDGET_PROFILE_NAME` 后，正常运行 `release_ios.sh` 即会启用隔离签名，自动选择这张证书进行手动分发签名。每次使用随机密码创建临时钥匙串，先完成真实签名、签名验证及团队核对，再启动 Flutter 配置和归档；单次签名操作最多等待 30 秒，失败立即停止。临时密码仅保存在进程内，不写入发布日志、环境变量或归档。登录钥匙串及原证书保持原状。

可先单独验证，不构建或上传：

```bash
python3 scripts/ios_local_signing.py --config ~/.config/iassets/signing.json --team <团队ID> --check
```

构建成功、失败、Ctrl-C 或 SIGTERM 后均清理本次临时钥匙串，并保留其他应用对搜索列表的改动；中断时先停止本次构建进程组。多个工作区共用本机锁，重复发布立即提示等待。`--dry-run` 不导入凭据、不创建钥匙串；本机未配置此 JSON 时沿用既有签名方式。GitHub CI 继续使用原有 Secrets 和临时 runner 钥匙串，不读取本机配置。SIGKILL、断电等无法执行退出清理的情况需另行清理本次临时目录。

`--internal-testflight` 使用 Xcode 的内部测试专用标记。此类构建不能转为外部测试或正式上架；只有内部专用构建可以临时覆盖 `PRO_LEGACY_CUTOFF`。普通分发包必须使用生产分界时间，符合清单条件时可直接复用。

包含桌面和锁屏组件的版本需要主 App 与 Widget 扩展分别使用含 App Groups 权限的 App Store 描述文件。在 `release_ios.env` 中配置 `IOS_APP_PROFILE_NAME` 和 `IOS_WIDGET_PROFILE_NAME` 两个名称；脚本在导出和上传时会显式选用它们。
TestFlight 使用 Apple 沙盒：可以测试订阅、买断及其恢复，但沙盒中的 App 首次获取日期不能证明旧版付费下载，旧用户永久 Pro 必须在正式版通过生产环境 AppTransaction 验证。

## CI 触发范围

master 的 Flutter CI 按提交 SHA 使用独立并发组，保留每个提交的验证结果，供同源 Android 测试包同步核对。PR 和 develop 仍可取消被新提交替代的旧检查，tag 验证保持不取消。只关闭取消但共用同一并发组仍可能丢失排队任务，因此 master 同时隔离并发组，参见 [GitHub 并发规则](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency)。

`master`、`develop` 推送及目标为这两个分支的 PR 按以下范围检查。普通分支和 PR 不运行 macOS 原生测试。相同分支或 PR 的旧检查可被新提交取代。

| 变更 | 自动任务 |
| --- | --- |
| 仅 `site/**` 或官网工作流 | [官网检查](../.github/workflows/website.yml)，不运行 Flutter CI 或 Release Drafter。PR 和 `develop` 只检查，`master` 按内容差异自动部署并回读 |
| 已知文档、截图、商店文案 | 轻量检查。涉及官网引用的 iPhone 图或清单时另走官网流程 |
| 应用、依赖、脚本或未知路径 | 轻量检查、Flutter 格式、分析与测试。混合官网变更或修改共用 App 图标时另走官网流程 |
| 当前工作流下的 tag 推送 | 完整 Flutter 检查和 macOS 原生测试，含预发布标签。不会上传 TestFlight |

补发历史版本时，先运行 `git show <目标SHA>:.github/workflows/ios-testflight.yml` 核对触发条件。例如 [3.1.0 的工作流](https://github.com/bitlap/iAssets/blob/v3.1.0/.github/workflows/ios-testflight.yml)会在推送 `v*` 标签后自动启动校验，校验通过后上传。

进入 Flutter CI 后，[范围规则](ci_scope.cjs)核对 PR 整体差异及重命名前的路径，空列表、截断和强制推送按完整检查处理。轻量检查命令为 `bash scripts/check_release_tools.sh`，覆盖 Markdown 本地引用、截图摘要、发布文案、脚本、工具链规则、CI 范围和原生语言声明。Swift 语言解析仅在 macOS 验证。Release Drafter 仅随非纯官网的 `master` 推送或手动触发。

## iOS SDK 与 Xcode

本地和 CI 统一使用 **Xcode 27.3 / iOS 27.3 SDK、Flutter 3.50.3 / Dart 3.14.3**。Dart 使用 Flutter 自带版本；不要让独立安装的 Dart 替代 Flutter 工具链。CI 的原生测试及 TestFlight 归档使用 GitHub 的 `xcode-27` Apple Silicon 镜像，通过 `DEVELOPER_DIR=/Applications/Xcode_27.3.app/Contents/Developer` 固定工具链。本机可使用 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` 选择完整 Xcode。签名和构建前执行 `bash scripts/check_ios_toolchain.sh`，同时核对 Xcode、真机 SDK 及模拟器 SDK；不匹配或为 beta 时立即失败。每次保存实际工具版本并运行本地检查。规则回归：`python3 scripts/test_ios_toolchain.py`。

新 Mac 的全局开发者目录应指向完整 Xcode：`sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer`，用 `xcode-select -p` 回读。Dart 原生构建钩子会过滤部分环境变量，仅在外层设置 `DEVELOPER_DIR` 不能替代这个首次设置；仍指向 Command Line Tools 时，`objective_c` 等包无法找到 iOS SDK。管理员密码由本机用户输入。

Flutter 3.50 的界面库按[官方迁移指南](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui)使用 `material_ui` 与 `cupertino_ui`，本地化委托来自对应界面库。当前固定两包的 1.0.0，沿用原设计库的初始行为，避免工具链迁移同时引入后续设计变动；后续升级两包需单独检查主题、交互及布局。依赖锁文件、Dart 格式与 CI 使用同一 SDK。

工程 `SDKROOT=iphoneos` 自动使用所选 Xcode 的 SDK，无需写死SDK版本；主 App 和 Widget 最低支持仍为 iOS 16。SDK 版本与最低支持系统是不同配置。

发布前核对 Apple 最新 SDK 要求和上传警告。Xcode 27 使用 Apple Silicon 构建环境；当前本机与 CI 均使用 arm64。升级工具链时同步更新工作流和版本检查。

依据：[Apple Xcode版本和SDK要求](https://developer.apple.com/xcode/system-requirements/)、[Apple Xcode 27硬件要求](https://developer.apple.com/documentation/xcode-release-notes/xcode-27-release-notes)、[GitHub Xcode 27预装版本](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)。

## TestFlight 构建上传 CI

`.github/workflows/ios-testflight.yml` 参考 Motion 的 iOS 分发流程，复用本仓库的 `release_ios.sh`：

- 仅手动启动。选择 tag 时必须为与源码匹配的 `v<pubspec.yaml 版本>`。预发布标签只做校验，需要上传测试包时选择对应分支并核对完整 SHA。
- Actions → **iOS TestFlight** → **Run workflow** 可选择分支/tag 手动执行。`internal_only` 默认开启，生成内部测试专用构建；明确需要后续外测或正式送审时才关闭。首次手动运行前工作流需已进入默认分支。
- 先在 Ubuntu 完成源码、版本、发布文案和 Flutter 检查，再在 macOS 创建临时钥匙串、安装双描述文件、归档、导出、核验并上传。同一 App 的上传串行执行，不取消进行中的任务；现有 tag 原生测试仍异步运行。
- 使用 `1000.x.y` 起始的独立构建号，把 `github.run_number` 编码到三段数字；App 与 Widget 使用相同值，禁止 Xcode 自动改号。同一次任务重跑保持原号，Apple 已接受上传后重跑可能因重复构建被拒绝；需要新构建时重新手动启动任务，不改营销版本或移动 tag。测试说明生成器支持该三段编号。
- Pro 老用户分界固定为 `2026-11-09T16:00:00Z`，CI 不开放测试分界输入。

在仓库的 `ios-release` Environment 配置以下 Secrets（仓库级同名 Secrets 也可使用）：

| Secret | 内容 |
| --- | --- |
| `IOS_DISTRIBUTION_CERTIFICATE_BASE64` | 含私钥的 Apple Distribution `.p12` 的 Base64 |
| `IOS_CERTIFICATE_PASSWORD` | 该 `.p12` 的导出密码 |
| `IOS_APP_PROFILE_BASE64` | `org.bitlap.assets` 的 App Store 描述文件 Base64 |
| `IOS_WIDGET_PROFILE_BASE64` | `org.bitlap.assets.AssetsWidget` 的 App Store 描述文件 Base64 |
| `ASC_KEY_ID` / `ASC_ISSUER_ID` | 有上传权限的团队 API Key 标识与 Issuer UUID |
| `ASC_PRIVATE_KEY` | `.p8` 原始 PEM 正文，保留换行 |

两份描述文件必须同团队、未过期、允许同一分发证书且包含 `group.org.bitlap.assets`。主 App 还需生产 iCloud / CloudDocuments / CloudKit、推送和键值存储权限。脚本校验分发类型与证书匹配，拒绝开发、Ad Hoc、企业或通配描述文件。临时凭据放在 runner 临时目录，结束时恢复钥匙串列表并清理；不读取开发者机器的发布密钥，也不把密钥写入产物。

归档、IPA、dSYM、阶段日志、`evidence.json`（完整 SHA、实际版本/构建、上传状态）与 `SHA256SUMS` 打包为 Actions artifact，保留 7 天；正式留档须及时下载并保存到发布证据目录。上传命令成功仅表示传输被接受，**不代表 TestFlight 已可用**：Apple 处理、合规、测试组、各语言 What to Test 仍按 [发布清单](../RELEASE_CHECKLIST.md#4-testflight) 回读并记录。此流程不自动改商店描述、创建 GitHub Release 或推送 tag。

相关依据：[GitHub Environment 与 Secrets](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)、[Apple 构建号格式](https://developer.apple.com/documentation/bundleresources/information-property-list/cfbundleversion)。本地无凭据检查见 [CI 触发范围](#ci-触发范围)。

## GitHub Release 草稿

Release Drafter 工作流使用 `scripts/release_notes_sync.py` 维护一个 `v<版本>` 草稿。草稿读取 `changelog/<版本>.md` 的简体中文，中文未变时保留草稿已有的繁中和英文；Android 测试说明作为其中一个章节，不创建独立 Android Release。master／手动触发刷新草稿时保留已核验 APK 状态；同版本已公开后不将普通 master 改动写回正式主说明。

推送正式 `v<版本>` tag 或 Release 发布时自动更新 Android 章节。tag 对应的主说明从该 tag 解析到的实际归档读取，不用当前 HEAD 代替；历史 tag 的 Flutter CI 成功后也会补查。该流程不创建或移动 tag，不公开草稿，不上传 TestFlight，不改变 Latest。

Android 构建成功后，[APK 同步工作流](../.github/workflows/android-prerelease.yml)将验证过的三个架构 APK 附到同版本草稿，和草稿刷新共用串行锁。下载文件名采用 `iAssets-<版本>-beta-<架构>.apk`，例如 `iAssets-3.3.0-beta-arm64-v8a.apk`。应用 ID 和签名沿用原内测配置。同版本草稿更新时，先将旧包改为带构建信息的临时名称，新包验证通过后再清理。APK 来源、构建号、文件大小和各包摘要保留在托管章节内，校验文件继续留在 CI。日常构建仅更新草稿，不覆盖已公开版本的测试附件；旧任务不能回退更高构建号。草稿内 APK 未公开时，日常测试使用 Actions 产物。

重要功能和关键提醒继续在中文源稿和译文中加粗；Apple 文案生成器不包含 GitHub 的 Android 章节。`python3 scripts/github_release_notes.py --version <版本> --translations-dir <译文目录> --base-only` 输出三语主说明，译文须先完成[逐语言审校](../docs/localization.md#版本日志译文审校)。将 `--base-only` 换成 `--android-state <JSON> --published` 用已核验状态生成正式版本的公开 APK 章节。`release_notes_sync.py --version <版本> --tag v<版本>` 可安全重跑，仅更新该版本章节。

## App Store 上架后同步 GitHub Release

从 3.2.0 起，每次正式上架后同步发布对应的 GitHub 源码 Release。送审时记录版本、构建号、构建 ID 和归档完整 SHA，并确认跟进任务有效。

2026-12-21 已恢复本机每小时任务「iAssets 上架与 GitHub Release 检查」（ID：`71e81b42-d1a9-42e7-b500-e9a5672d50f2`），关联当前发布会话。创建后回读为启用状态，当时尚无运行记录，详见[恢复记录](../docs/release-checks/2026-12-21-release-monitor.md)。任务持续检查后续版本，已正确同步的版本自动跳过。每次送审从 Codex Scheduled 实时核对启用状态、下一次计划和最近结果，不以文档描述代替核实。

此任务在本机运行，依赖设备联网及 Codex 运行；休眠、离线或暂停期间不保证按时触发，恢复后按[发布清单第 5、6 节](../RELEASE_CHECKLIST.md#5-app-store-正式发布)补查。

1. 确认 App Store Connect 正式在售及实际绑定构建。自动和手动上架均分别查询[美区](https://itunes.apple.com/lookup?id=6790114856&country=us)与[港区](https://itunes.apple.com/lookup?id=6790114856&country=hk)。**任一区确认当前版本即可继续**，另一区超时或仍在更新不阻塞。仅上传、送审、审核通过但尚未在售或两区均未确认时保留草稿。
   - 每次查询附加 `&_=` 和当前毫秒时间戳，避免固定网址的旧缓存。核对 `trackId` 为 `6790114856`、`bundleId` 为 `org.bitlap.assets`、`trackViewUrl` 地区与请求一致，且 `version` 与后台在售版本完全一致。
   - 查询失败、无结果或版本落后时，直接核对[美区页面](https://apps.apple.com/us/app/id6790114856)或[港区页面](https://apps.apple.com/hk/app/id6790114856)。确认最终网址的地区与 App ID 后，可用页面当前版本作为公开证据。排除历史版本、搜索摘要及更新说明中的版本号。
   - 记录两区结果、查询时间、确认地区和缓存差异。任一区达标后仍须核验以下归档、标签、草稿和附件，另一地区随后更新时跳过已同步的版本。
2. 从相应构建的归档记录确认源码，核对该提交的 `pubspec.yaml`、中文版本日志和 tag 触发的工作流。即使 `master` 已推进，附注标签 `v<版本>` 仍指向归档提交。
3. 用户已授权该任务在满足上述条件后自动同步，无需逐版本再次确认。核对并复用同版本草稿，用实际 Apple 归档的中文日志和本轮审校过的译文生成三语主说明，核验并保留草稿的 Android 章节及同版本测试 APK，生成公开 APK 链接后随主版本发布并设为 Latest，保留其他版本草稿。Android APK 的实际 SHA 独立记录，不冒充正式 iOS 归档；只允许源码与已核验 APK 附件。回读标签指向、正文、源码与比较链接、公开状态和 Latest，单独记录上架与源码发布结果。已有正确的公开版本时跳过，出现冲突或归档来源缺失时保留现场并报告；超时先回读再补缺失步骤，不猜测或移动标签。

## App Store 与 TestFlight 文案

App Store 产品描述和 TestFlight Beta 产品描述使用 `release-copy/app_store/<App 语言代码>.txt`。产品描述先列总览、收益日历、股票与基金、存款与理财、隐私与同步、设备支持，再列资产预测、加密货币和 AI 投研。标题只保留功能名和适用的 Pro 标记。TestFlight 以推广文本开场，仅在总览正文与推广文本相同时省略重复段落，并去掉商店购买方案。名称、副标题与推广文本使用同目录 `metadata.json`，其中 31 种 App 语言对应 32 个商店地区，英美共用描述，推广文本按地区单独维护。使用前运行发布文案检查。重要功能变更同时维护全部语言的产品描述与 `keywords.json`，不得仅更新版本日志或测试重点；每次发布比较本地来源与后台现状，按授权更新并回读共享产品描述。版本更新说明只维护 `changelog/<版本>.md` 的简体中文。其他语言按需生成并[逐语言审校](../docs/localization.md#版本日志译文审校)，译文及回读结果保存在本次发布证据目录，不要求写回版本日志。

TestFlight 的 What to Test 保留两条测试重点与必要限制，可按构建选择省略重复的版本日志。生成方式、历史构建保护和翻译规则见 [测试说明维护](../release-copy/testflight/README.md)。

```bash
python3 scripts/testflight_release_notes.py --version <版本> --build <构建号> --language en
python3 scripts/test_testflight_release_notes.py
```

按后台实际可用的 locale 保存并回读，不能用本地文件代表线上成功。Beta 产品描述为 App 级共享字段，测试说明绑定构建；发布前后核对旧构建说明及共享字段未被覆盖。逐次构建、平台拒绝、签名、处理状态及待验证项统一记录于 [发布记录](../docs/release-checks/index.md)。

## Pro 发布配置

免费版最多 5 张股票持仓卡片（[所有账户合计](../docs/trading-accounts.md)）、5 个有记录的分类，每类最多 5 条记录；加密货币、导入导出（含备份回滚）、自定义股票、资产预测及模型对比与回测需要 Pro。Pro 订阅到期不会删除或截断已有数据，超额股票和手动资产仍可查看并按各自入口操作；股票交易及校正记录只读，派息记录可编辑删除。已有自定义股票保留展示，相关操作需要恢复 Pro。

在 App Store Connect 为现有 App 创建以下商品，首次内购与新版本一起提交审核。代码只读取 Apple 返回的当地价格，不会创建商品或设置商店价格：

| Product ID | 类型 | 美国区参考价格（USD） |
| --- | --- | --- |
| `org.bitlap.assets.pro.subscription.monthly` | 自动续期，一个月 | $1.99 |
| `org.bitlap.assets.pro.subscription.yearly` | 自动续期，一年 | $19.99 |
| `org.bitlap.assets.pro.lifetime` | 非消耗型，一次性买断 | $39.99 |

月付和年付放在同一个订阅组、同一等级，权益相同。商品类型、订阅周期、可选价格点和发行地区需在商店中确认。上表为定价意向，各地区实际价格以 App Store Connect 可选价格点及 Apple 返回的本地价格为准。App 只在中国大陆以外的地区上架；加入内购不会解除中国区的法律下架限制，也不能假定中国区老用户可以更新或购买。

月付的免费试用在 App Store Connect 配置为 `FREE_TRIAL`、`ONE_MONTH`、1 个周期，试用后按原有当地月费自动续订。仅对已有可售地区设置，不扩大 App 发行范围；年付与买断保持正常定价。App 同时核对 Apple 返回的试用周期及账户资格，已有永久权益不再展示购买。实际试用结束与续费时间使用验证后的交易，不能按固定 30 天或本机安装时间赠送权益。规则与验收边界见 [Pro 试用说明](../docs/pro.md#月付试用与续费说明)和[内购测试指南](../docs/pro-testing.md)。

2.0.0 的权益规则、实现入口与验证清单见 [Pro 使用与开发说明](../docs/pro.md)，对外更新说明见 [2.0.0 更新日志](../changelog/2.0.0.md)。

2.0.0 正式版于北京时间 2026 年 11 月 5 日提前发布，App 同时改为免费。老用户永久 Pro 的固定分界时间仍为北京时间 11 月 10 日 00:00，正式构建使用 `PRO_LEGACY_CUTOFF="2026-11-09T16:00:00Z"`，以后版本不得调整。Apple 验证通过的 AppTransaction 中，生产环境 `originalPurchaseDate` 早于该时间的账户自动获得永久 Pro，无需购买；换机或重装后使用同一个 Apple 账户恢复验证。沙盒获取日期是模拟数据，不用于赠送老用户权益。不要用本地资产文件、设置或导入备份判断老用户身份。由于提前发布，分界前免费获取 App 的用户也获得永久 Pro；App Store 改价展示尚未同步时按旧价购买的用户同样获得永久 Pro。

`PRO_PRIVACY_URL` 默认使用 `https://bitlap.org/iAssets/privacy/`，可覆盖为其他已发布的 HTTPS 隐私政策，购买页同时提供 Apple 标准 EULA、恢复购买与管理订阅。分界时间缺失或隐私政策链接无效时购买按钮不可用，发布脚本会停止。

自动续期订阅的 App Store 产品页也必须显示使用条款链接。提交审核前，核对 `release-copy/app_store/<App 语言代码>.txt` 中对应平台支持语言的每份产品描述均包含 Apple 标准 EULA 链接：`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`。应用内购买页的链接不能替代商店描述中的链接。

首次使用新地址前，先按[官网隐私政策迁移说明](../site/README.md#隐私政策)核对线上正文与链接。

iOS 模拟器的 Debug 构建默认解锁 Pro，不写入购买记录。需要测试内购时，在 Xcode 的 Run 环境变量中设置 `IASSETS_STOREKIT=1`，或运行 `SIMCTL_CHILD_IASSETS_STOREKIT=1 xcrun simctl launch --terminate-running-process booted org.bitlap.assets`。真机和发布构建始终走 StoreKit。

本机调试可通过 `flutter run --dart-define=PRO_LEGACY_CUTOFF=<UTC时间> --dart-define=PRO_PRIVACY_URL=<HTTPS地址>` 传入同样配置。请勿把示例时间当成正式分界时间。

StoreKit 2 交易在设备端验证，应用启动、回到前台、收到交易更新及订阅到期时刷新权益；账单宽限期按 StoreKit 返回的状态和截止时间处理。买断不会自动取消已存在的订阅，购买前和购买后均提示用户管理原订阅。权益不写入用户可导入的备份，也不使用本地布尔值永久解锁。

最低支持 iOS 16，AppTransaction 用于验证老用户身份。首次获取信息暂时无法验证时保留已有数据并禁用购买，提示联网恢复验证，避免误向老用户收费。

真机/沙盒验证建议覆盖：首次购买、取消、待批准购买、恢复、跨设备恢复、订阅到期、续订、退款撤销、宽限期、订阅转买断，以及网络断开/恢复；生产环境老用户凭据单独记录验证状态。未完成的项目如实标记，不要求用户先提供人工验收证明才能继续已授权送审。Flutter 单元测试中的模拟权益不代表真实付款链路已验证。

正式送审及上架核对时运行 `bash scripts/check_release_tools.sh --official`，检查 Android 内测截图是否与最新界面及 iOS 展示图一同复核。日常 CI 继续校验完整性，官网部署另由 `site/check.sh` 强制检查时效。见[Android 截图复核](../site/README.md#android-截图复核)。

## 展示图维护

单独重拍简体中文时，给两台设备的 `capture_readme.py`、原图校验 `prepare_readme_images.py` 和安装 `install_app_store_images.py` 都加上 `--language zh`。渲染命令保持不变。此模式使用中文示例账户名，只替换两台设备的 12 张简体图。也可指定 `en` 或 `zh-hant`。单语言排版记录写入本地渲染目录的 `manifest-<语言>.json`。

原始界面仍使用 `python3 scripts/capture_readme.py --device <专用模拟器 UUID> --output output/readme-refresh/<设备>` 采集，只允许专用 UI／README 模拟器；每台设备采集三语六场景共18张，使用演示数据，不使用真实凭证。原始采集顺序不代表展示顺序。

首次使用演示、主页展示图和深浅色表单截图共用 `DemoPortfolio`。默认每次运行生成新的组合。主页截图同一批次的各语言使用同一个随机种子。要对照两台设备，在第二台设备的采集命令加 `--seed <第一台 captures.json 的 demoSeed>`。交易和日程日期相对采集当天生成，跨天复用种子会平移日期。

只复查股票时使用 `--stock-pages`，保持所有股票卡片收起。复查更多页面时使用 `--review`，额外截取现货余额、合约仓位和股息记录。窄屏再单独截平仓和资产变更记录，宽屏在主页右侧展示。两种复查模式互斥，请单独指定输出目录，正式排版仍用标准六场景。

展示图统一按股票、资产总览、收益日历、资产预测、加密货币、AI 投研排序。`scripts/app_store/screenshots.json` 维护三语标题与说明，`screenshot.html` 负责手机/iPad版式。使用完整真实界面等比例排版，不重绘行情或功能。仓库只保留官网和根目录 README 共用的 36 张 iOS 原图 WebP 与 36 张 Android 原图 PNG；除项目根目录的 README 及其译版外，其他 Markdown 不嵌入截图或链接截图文件。验收截图放在本地忽略目录 `output/`。

将手机和 iPad 的采集结果分别保存到 `output/readme-refresh/iphone-17-pro` 和 `output/readme-refresh/ipad-air-13`。两台设备使用同一干净提交，保留各自的 `captures.json`。原图校验需要 Python 3.9+ 和 Pillow。以下命令只更新本地素材，使用原始截图避免重复加标题。

```bash
python3 scripts/prepare_readme_images.py --captures output/readme-refresh --source output/aso-source
npm install --prefix output/aso-renderer playwright --no-audit --no-fund
node scripts/render_app_store_screenshots.mjs output/aso-source output/aso-rendered output/aso-renderer
python3 scripts/install_app_store_images.py --source output/aso-source --rendered output/aso-rendered
```

渲染默认调用本机 Google Chrome，可用 `CHROME_PATH` 指定可执行文件。仓库中的 `docs/images/manifest.json` 只记录 iOS 展示原图的路径、采集来源、尺寸和哈希。商店排版 PNG、无损 WebP 和排版清单保存在 `output/aso-rendered/`。发布到苹果使用渲染 PNG，按 [ASO 维护说明](../docs/app-store-optimization.md) 核对语言与顺序。

App Store截图设备组必须与平台必需规格一致，不能只核对像素：当前手机使用 `APP_IPHONE_61`，13英寸iPad使用 `APP_IPAD_PRO_3GEN_129`，不能误用旧 `APP_IPAD_PRO_129`。上传后分别回读设备组类型、六张顺序和COMPLETE，再执行送审校验；平台规格变化时以Apple当时要求为准。

年度统计与股息记录的股票分组预览使用独立的 `iAssets Group Card Preview` 模拟器，避免与其他 UI 任务复用设备。命令 `python3 scripts/capture_dividend_groups.py --device <UUID> --output output/dividend-group-review` 采集两页的折叠、展开、筛选和年度统计共十张原图。示例数据固定种子，当前年每个账户保留一笔已登记记录，历史年度保留用于展示同比；此配置仅用于截图测试，不用于发布包。原生 XCTest 可能留下系统通知弹窗，布局采集前冷启动该专用模拟器；截图用例隔离通知通道，不代表系统授权流程已验证。

月度复盘截图复用同类专用设备，运行 `python3 scripts/capture_monthly_review.py --device <UUID> --output output/monthly-review`。采集全年入口、完整月份复盘、当月截至今日、返回全年、股息筛选和定期利息筛选六个状态；手机和 iPad 分别运行，禁止使用用户调试中的设备。

股息和定期利息的月度／年度复盘对照使用 `python3 scripts/capture_income_reviews.py --device <UUID> --output output/income-review-matrix`。两类收入各采集年度概览、年度同比分析和月度复盘，共六张；手机与 iPad 分别运行。月度选用演示数据中本年及上年均有实收利息的同一月份，不补造记录，采集清单保存实际年份、月份与源码。
