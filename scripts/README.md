# iOS Release 编译与上传

发布顺序为本地检查通过、本地提交、执行已授权发布，最后检查文档和注释、创建或更新中文 PR；CI 异步核对，不作为上传前置条件。每次发布前先执行 [发布前检查清单](../RELEASE_CHECKLIST.md)，记录检查证据、问题和修复结果；上传、送审和正式发布分别核验。

使用 App Store Connect **团队 API Key**，从 App Store Connect 获取 Key ID、Issuer ID 和 `.p8` 私钥；账号/API Key 需要具有该 App 的上传权限。私钥保存在仓库外，本机需安装 Flutter、完整 Xcode、CocoaPods，并准备签名证书或启用 Xcode 自动签名。

以下命令均在项目根目录执行。

```bash
cp scripts/release_ios.env.example scripts/release_ios.env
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

版本默认读取 `pubspec.yaml`，构建号读取 `+` 后缀（缺省为 `1`），可通过 `BUILD_NAME`、`BUILD_NUMBER` 覆盖。团队默认读取 `ios/Config.xcconfig`，也可指定 `APPLE_TEAM_ID`。Xcode 在上传时管理构建号以避免重复，因此上传后的构建号可能与本地导出的 IPA 不同。

归档、IPA、导出配置及各阶段日志默认保存在 `output/ios-releases/` 的独立目录；可用 `RELEASE_OUTPUT_DIR` 指定一个尚不存在的目录。任何阶段失败立即停止，上传成功后仍需等待 Apple 处理，不会自动提交审核或发布。

清理构建缓存时保留发布归档、IPA、dSYM 和验证日志。新发布默认与 `build/` 分开保存，避免 `flutter clean` 同时删除发布证据。历史版本仍可能位于 `build/ios/releases/`，清理前必须迁移并核对其归档、IPA、dSYM 和日志；也可用 `RELEASE_OUTPUT_DIR` 指定独立保存位置。编译缓存可重新生成，已上传包对应的签名归档与符号文件应单独保留。

`pubspec.lock` 与 `ios/Podfile.lock` 均提交到仓库。构建后锁文件出现差异时，先核对实际依赖和包管理器迁移，再提交对应变更；不能仅因它由工具生成就还原。已迁移到 Swift Package Manager 的插件不再列入 CocoaPods 锁文件，仍由 Dart 依赖锁定版本。

本地原生 XCTest 与 Release 归档配置顺序执行，不并发运行。依赖解析会重建临时插件包；若原生测试提示插件最低系统为 iOS 13，先执行 `flutter build ios --simulator --debug --config-only --no-codesign --no-pub` 恢复配置，再运行 XCTest，中间不再执行 `flutter pub get`。应用最低 iOS 版本维持 16，不手工提交生成的插件配置。

CI 的格式、静态分析、发布文案、语言声明及 Flutter 测试在 Ubuntu 运行，保留 `master`／`develop` 推送及 PR 检查；推送任意 tag 时也运行。只有 tag 推送会启动 macOS 原生作业，执行 Swift 组件语言解析和 iOS XCTest；普通分支与 PR 跳过该作业。该调整不替代发布前的本地原生检查，也不会自动创建或推送 tag。

`--internal-testflight` 使用 Xcode 的内部测试专用标记。此类构建不能转为外部测试或正式上架；正式版必须以最终固定的 `PRO_LEGACY_CUTOFF` 重新构建并上传。内测时可通过环境变量临时覆盖该值，不要把测试分界时间写入正式发布配置。

包含桌面和锁屏组件的版本需要主 App 与 Widget 扩展分别使用含 App Groups 权限的 App Store 描述文件。在 `release_ios.env` 中配置 `IOS_APP_PROFILE_NAME` 和 `IOS_WIDGET_PROFILE_NAME` 两个名称；脚本在导出和上传时会显式选用它们。
TestFlight 使用 Apple 沙盒：可以测试订阅、买断及其恢复，但沙盒中的 App 首次获取日期不能证明旧版付费下载，旧用户永久 Pro 必须在正式版通过生产环境 AppTransaction 验证。

## GitHub Release 草稿

`master` 更新后，Release Drafter 工作流按 `pubspec.yaml` 的版本创建或更新草稿，再用 `scripts/github_release_notes.py` 从 `changelog/<版本>.md` 提取简体中文、繁体中文和英文作为正文，包含直接提交的改动。版本 changelog 仅保留简体中文、繁体中文和英文；App Store 产品描述继续覆盖全部项目语言。运行 `python3 scripts/check_release_notes.py` 核对语言、条目数量及产品描述文件；缺少任一三语日志、产品描述语言或草稿版本不匹配时工作流失败，不将空说明视为成功。语言与平台文案映射见 [多语言维护说明](../docs/localization.md)。

该流程只维护草稿，不自动发布、创建正式 tag 或改变 Latest。已公开的同版本会在草稿动作前跳过；仅清理旧工作流遗留、正文完全一致且无附件的同版本机器人重复草稿。正式发布前仍需按检查清单核对正文、源码版本及实际 App Store/TestFlight 状态。

## App Store 与 TestFlight 文案

App Store 产品描述和 TestFlight Beta 产品描述使用 `changelog/app_store/<App 语言代码>.txt`。版本更新说明只维护 `changelog/<版本>.md` 的中简、中繁、英文三段；App Store/TestFlight 发布时按平台需要另行翻译其他语言，译文及回读结果保存在本次发布证据目录，不要求写回版本日志。

TestFlight 的 What to Test 在对应语言更新说明后追加测试重点与已知限制。源文件位于 `changelog/testflight/<版本>/<App 语言代码>.txt`，按实际构建号生成，例如：

```bash
python3 scripts/testflight_release_notes.py --version 2.3.0 --build 44 --language en

# 其他语言需先准备带版本标题和对应语言段的 <语言代码>.md
python3 scripts/testflight_release_notes.py --version 2.3.0 --build 44 --language ja --translations-dir output/ios-releases/本轮目录/localized-changelog
python3 scripts/test_testflight_release_notes.py
```

同版本后续内测可在 `changelog/testflight/<版本>/builds.json` 显式指定本构建的更新条目范围；构建 32 使用第 18—22 条，构建 33 使用第 23 条，构建 34 使用第 24—29 条，构建 35 使用第 30—34 条，构建 36 使用第 35—36 条，构建 37 使用第 37 条，构建 38 使用第 38—44 条，构建 39 使用第 45—48 条，构建 40 使用第 49—51 条，构建 41 使用第 52 条，构建 42 使用第 52—53 条，构建 43 使用第 54 条，构建 44 使用第 55—57 条，构建 45 使用第 55—60 条，构建 46 原计划第 61 条（仅预留、未上传），构建 47 使用第 61—63 条；完整 63 条仍保存在版本 changelog，第 58—60 条已进入构建 45；第 61—63 条股票搜索筛选与确认弹窗取消按钮边框修复、设置计算公式入口移除已进入[构建 47 内测](../docs/release-checks/2.3.0-47-testflight.md)。未配置范围的构建继续使用完整日志；历史构建必须从其对应源码生成，不能用当前文案覆盖。

按后台实际可用的 locale 保存并回读每个字段，不能用本地翻译代表线上成功。[构建 44 内测](../docs/release-checks/2.3.0-44-testflight.md) 已发布第 55—57 条修订，32 个平台 locale 已保存并回读；逐语言状态、告警和真机待测项见发布记录。

[内部测试包构建 42](../docs/release-checks/2.3.0-42-testflight.md) 对应 2.3.0+42，已通过 Apple 处理并在既有内部组可用；32 个平台语言说明保存并回读，33 种项目语言来源独立保留，fil/fa 无独立平台条目。归档、IPA、符号和完整日志保存在 `output/ios-releases/`，逐项结果见本次发布记录。

[内部测试包构建 40](../docs/release-checks/2.3.0-40-testflight.md) 对应 2.3.0+40，已通过 Apple 处理并在既有内部组可用；32 个平台语言条目已保存并回读，fil/fa 无独立平台条目。本次归档、IPA、符号和完整日志独立保留于本地 `output/ios-releases/`。[内部测试包构建 39](../docs/release-checks/2.3.0-39-testflight.md) 对应 2.3.0+39，已通过 Apple 处理，32 个平台语言条目已保存并回读；33 种项目语言的本地来源按本次发布证据保留，fil/fa 无独立平台条目。Beta 产品描述是 App 级共享字段；测试说明绑定构建，更新旧构建前先核对其实际源码，不能把后续修复写成旧构建已有功能。2.3.0（28）、（29）、（30）、（31）、（32）、（33）、（34）、（35）、（36）、（37）、（38）及 2.2.0（10）、（22）、（23）、（24）、（26）及（27）的历史说明按各自源码保留；构建（27）对应自动转存、开关配色、卡片详情顺序及紧凑操作菜单的测试重点。重新生成旧构建说明时必须使用其对应提交的源文件；不能使用包含后续功能的当前文案。构建 9 保留原测试说明。平台未接受的语言需记录实际错误与回退，不伪造语言支持。

## Pro 发布配置

免费版最多 3 只股票、3 种资产类型，每种类型最多 3 条记录；数字币、导入导出（含备份回滚）和自定义股票需要 Pro。Pro 订阅到期不会删除或截断已有数据，超额记录仍可查看、编辑和删除；已有自定义股票保留展示，相关操作需要恢复 Pro。

在 App Store Connect 为现有 App 创建以下商品，首次内购与新版本一起提交审核。代码只读取 Apple 返回的当地价格，不会创建商品或设置商店价格：

| Product ID | 类型 | 美国区参考价格（USD） |
| --- | --- | --- |
| `org.bitlap.assets.pro.subscription.monthly` | 自动续期，一个月 | $1.99 |
| `org.bitlap.assets.pro.subscription.yearly` | 自动续期，一年 | $19.99 |
| `org.bitlap.assets.pro.lifetime` | 非消耗型，一次性买断 | $39.99 |

月付和年付放在同一个订阅组、同一等级，权益相同。商品类型、订阅周期、可选价格点和发行地区需在商店中确认。上表为定价意向，各地区实际价格以 App Store Connect 可选价格点及 Apple 返回的本地价格为准。App 只在中国大陆以外的地区上架；加入内购不会解除中国区的法律下架限制，也不能假定中国区老用户可以更新或购买。

2.0.0 的权益规则、实现入口与验证清单见 [Pro 使用与开发说明](../docs/pro.md)，对外更新说明见 [2.0.0 更新日志](../changelog/2.0.0.md)。

2.0.0 正式版于北京时间 2026 年 11 月 5 日提前发布，App 同时改为免费。老用户永久 Pro 的固定分界时间仍为北京时间 11 月 10 日 00:00，正式构建使用 `PRO_LEGACY_CUTOFF="2026-11-09T16:00:00Z"`，以后版本不得调整。Apple 验证通过的 AppTransaction 中，生产环境 `originalPurchaseDate` 早于该时间的账户自动获得永久 Pro，无需购买；换机或重装后使用同一个 Apple 账户恢复验证。沙盒获取日期是模拟数据，不用于赠送老用户权益。不要用本地资产文件、设置或导入备份判断老用户身份。由于提前发布，分界前免费获取 App 的用户也获得永久 Pro；App Store 改价展示尚未同步时按旧价购买的用户同样获得永久 Pro。

`PRO_PRIVACY_URL` 默认使用现有的 `https://bitlap.org/iAssets-privacy/`，可覆盖为其他已发布的 HTTPS 隐私政策，购买页同时提供 Apple 标准 EULA、恢复购买与管理订阅。分界时间缺失或隐私政策链接无效时购买按钮不可用，发布脚本会停止。

自动续期订阅的 App Store 产品页也必须显示使用条款链接。提交审核前，核对 `changelog/app_store/<App 语言代码>.txt` 中对应平台支持语言的每份产品描述均包含 Apple 标准 EULA 链接：`https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`。应用内购买页的链接不能替代商店描述中的链接。

本机调试可通过 `flutter run --dart-define=PRO_LEGACY_CUTOFF=<UTC时间> --dart-define=PRO_PRIVACY_URL=<HTTPS地址>` 传入同样配置。请勿把示例时间当成正式分界时间。

StoreKit 2 交易在设备端验证，应用启动、回到前台、收到交易更新及订阅到期时刷新权益；账单宽限期按 StoreKit 返回的状态和截止时间处理。买断不会自动取消已存在的订阅，购买前和购买后均提示用户管理原订阅。权益不写入用户可导入的备份，也不使用本地布尔值永久解锁。

最低支持 iOS 16，AppTransaction 用于验证老用户身份。首次获取信息暂时无法验证时保留已有数据并禁用购买，提示联网恢复验证，避免误向老用户收费。

真机/沙盒验证建议覆盖：首次购买、取消、待批准购买、恢复、跨设备恢复、订阅到期、续订、退款撤销、宽限期、订阅转买断，以及网络断开/恢复；生产环境老用户凭据单独记录验证状态。未完成的项目如实标记，不要求用户先提供人工验收证明才能继续已授权送审。Flutter 单元测试中的模拟权益不代表真实付款链路已验证。

README 截图使用 `python3 scripts/capture_readme.py --device <专用模拟器 UUID> --output output/readme-refresh/<设备>`，仅允许专用 UI／README 模拟器。脚本调用真实 App 入口和页面，以演示接口代替行情和交易所请求，不使用真实凭证。默认采集 40 张，包括四组中英文／黑白主题的 8 个既有功能页面、设置货币及收起分类状态；`--details-only` 仅更新自定义股票与资产的 12 张原图；`--summary-only` 定向采集中文黑白主题的三页汇总、收益图展开、数字币现货／合约及分类状态，共 14 张，不与前者混用。原图先存本地忽略目录，采集清单记录源码 SHA、未提交文件、时间、PNG 尺寸和校验值；仅挑选 README 与发布展示实际使用的 6 张，以无损 WebP 更新 `docs/images/`；不将所有语言、主题和设备组合加入仓库。仓库的 `manifest.json` 只记录保留图片的来源及尺寸，其余评审截图留在本地忽略目录，只在 README 中嵌入图片；此脚本不构建发布包或上传。
