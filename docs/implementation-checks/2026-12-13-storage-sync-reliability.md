# #110 / #111：记录合并与本地可靠提交

本记录对应 `fix/storage-sync-reliability`，最初基于 `fb87c6b2692d2842ec43a9a22750ef50bcb807f7`，提交前已对齐主分支 `9702852649004a8ac791b05970e1bee74c87daaf`（上游仅工具链及 CI 变化，无运行时代码重叠）。本轮不上传、不送审、不创建 tag；这些改动不在已上传的 3.1.0（56）中。功能说明见[同步、保存与恢复](../sync-storage.md)。

## 文件与提交边界

| 聚合 | 本机权威文件 | 内容 |
| --- | --- | --- |
| 股票 | `stock_state.json` | 股票、交易、派息的带版本实体 |
| 手动资产 | `asset_sync_state.json` | 资产、操作历史、分类名称基线 |
| 盈亏 | `profit_sync_state.json` | 每日、日内曲线点与各交易日基线 |
| 设置 | `settings_sync_state.json` | 独立配置项，本机同步开关不参与合并 |

文档包含 schema、payload 及 SHA-256 校验。临时文件刷新后原子 rename 为唯一提交点；提交前失败保持旧权威文档。上一完整版本保留为 `.previous`，损坏读取直接报错；显式恢复先保留 `.damaged.<随机标识>`。兼容镜像可能在崩溃时滞后，但不再是提交依据，后续读取按权威数据重建。提交后的清理或镜像异常不把已完成的提交伪报为失败。

同一 isolate 的队列与 POSIX `flock` 共同串行化，同进程不同 isolate 也互斥；关闭描述符、NativeFinalizer 或进程结束释放锁。资产读取、自动转存与写入的业务步骤另有同范围操作锁。强制结束的是独立子进程，不把抛异常等同于进程崩溃验证；不将这些测试扩大为断电持久性保证。

## 云端协议与失败

每个聚合在 `<权威文件名>.replicas/<设备标识>.json` 保存独立副本，包络校验与本机一致；一台设备不覆盖另一台设备的副本。版本向量识别先后与并发，删除标记保留，重复合并幂等。同一设备从过时页面提交时，以最新本机时钟分配新计数，不重复使用旧计数。交易/派息保留已有顺序元数据，以创建时间和稳定序号显示，前插新记录不会把全部旧记录误标为编辑冲突。同记录并发版本保留以供选择，选择时合并活动及归档版本的因果时钟。

原生桥在后台队列获取容器，启动占位文件下载，用 `NSFileCoordinator` 协调原子写入。同步身份组合不可迁移、不可同步的 Keychain UUID 与安装标记；标记位于 Application Support，并设置备份排除提示。该提示不是系统保证，不能单独作为恢复后版本计数安全的依据。身份不可用时使用本进程唯一的临时 actor 保障本机可写，禁止以该临时身份发布副本，并显示同步未完成；重试重新查询容器和身份。关闭同步不掩盖本地读写异常。

本机文档另有只在本机保存的 `pending` 待同步记录，与用户数据通过同一提交点落盘；上传的副本排除该字段。提交副本后才清理已交付任务；读到坏副本时不覆盖其原件，保留待同步任务。恢复旧备份导致计数上下文回退时，若远端版本压过尚未提交的修改，保留该修改及远端版本并提示人工选择；重启后仍可恢复，过时页面不能重新引入已确认的任务。冲突恢复历史保留匿名版本标识以维持因果关系，不导出设备身份文件或 Keychain 内容。

设置的缓存发布与写入队列保持一致，只提交本次实际改动的配置项；同步读取不再触发反向保存。加载期间发生本机提交时，跳过过时的缓存发布。首次初始化地区配色前先读取同步配置，避免地区默认值覆盖另一台设备的选择。

容器不可用、下载中、单个坏副本、协调写入失败均保留本地完整提交。其他有效副本仍可合并；失败记录用于设置状态及保存后的本机成功/云端未完成提示。首次迁移没有本地数据且 iCloud 尚在下载时，不提前将“尚未下载”迁移为空数据。

## 验证入口

- `replicated_document_test.dart`：独立修改、幂等、交换律、并发冲突、删除与坏结构。
- `reliable_storage_sync_test.dart`：两份独立设备目录、离线新增/删除、最后一条记录、未来文件时间、校验损坏、恢复历史及导入、页面旧版本与其他读取入口、资产和不同设置项，以及待同步状态跨重启、计数回退后恢复、迁移顺序和新版副本优先。
- `settings_sync_cache_test.dart`、`settings_initial_sync_test.dart`：远端配置合并后的连续/并发保存、拒绝过时发布、首次启动保留已有偏好。
- `atomic_document_test.dart`：四个提交前故障点、校验、恢复、顺序写入和四 isolate 并发读改写。
- `atomic_process_crash_test.dart`：独立 Dart 进程分别在临时写入后、替换前、替换后被 SIGKILL；重开完整数据并重新获取锁。
- `sync_recovery_page_test.dart`：深浅主题、320 点、两倍字体、确认恢复损坏数据、保留原件及选择冲突版本。股票资料及关联记录分项恢复；预览按保留的交易重算股数，避免展示已过时的缓存股数。
- `RunnerTests`：受控路径、协调替换、普通文件下载准备、设备身份适配器的稳定性/不可迁移/不同步属性和失败传播，以及安装标记排除属性、删除后的身份轮换。身份测试使用注入的 Keychain 适配器；未签名模拟器不能据此声称真实 Keychain 或 iCloud 账号验证通过。
- 旧备份、校正、买卖、资产活动、转存、设置和完整 Flutter 回归另跑，不删除原有失败场景。备份夹具改为与交易费用一致的派生股票盈亏；损坏测试指向新权威文件。页面测试销毁前排空真实存储，避免上一个 FakeAsync 区域的文件锁等待遗留到下一个用例。

完整日志位于忽略目录 `output/storage-sync/`，2026-12-13 本地验证结果如下：

| 检查 | 实际结果 | 日志 |
| --- | --- | --- |
| Flutter 完整回归 | 831 项通过 | `full-tests-delivery.log` |
| 最后界面与导出保护调整后的相关回归 | 33 项通过，与全量有重叠，不累加为独立用例数 | `polish-tests.log` |
| Flutter 静态分析 | 通过 | `analyze-final-polish.log` |
| Dart 格式 | 283 文件，0 修改 | `format-source-final.log` |
| iOS 原生 XCTest | 13 项通过 | `native-installation-tests.log`、同名 `.xcresult` |
| iOS 模拟器 Debug 构建 | 通过，52.7 秒 | `ios-build-delivery.log` |
| 更新日志脚本测试 | 21 项通过 | `release-notes-delivery.log` |
| 原生语言映射测试 | 2 项通过 | `native-l10n-delivery.log` |
| TestFlight 说明脚本测试 | 7 项通过 | `testflight-notes-delivery.log` |
| 工具链脚本测试 | 2 项通过 | `toolchain-tests-delivery.log` |
| 更新日志及产品文案结构 | 3.1.0 与 UNRELEASED 三语言条目一致，33 种产品描述及元数据结构通过 | `metadata-source-final.log` |

环境：Flutter 3.44.6、Dart 3.12.2、Xcode 26.6（17F113）、iOS Simulator SDK 26.5。最后调整仅涉及恢复页面的配置项/自定义名称预览和备份目标保护，已运行相关 33 项回归、静态分析及格式检查；未将其描述为再次完整运行全部用例。恢复预览额外覆盖全部注册语言，备份保护覆盖副本目录中的任意文件名及符号链接路径。

原生身份测试注入 Keychain 适配器，不代表真实签名 Keychain 读写通过。模拟器构建不代表真机、App Store 或 iCloud 双设备验收。结构检查不替代母语审校；本轮未修改 App Store 后台文案、上传构建、创建 tag 或发布。

## 恢复界面复核

按用户反馈统一设置入口：直接复用其他设置行的字体、图标容器、内边距及右箭头。页面区分同步状态、本机备份恢复和保留版本；保留版本按股票资料、股票操作记录、股息记录、资产、资产操作记录、分类及设置分组。字段名和值采用两列并右对齐内容，税率显示为百分比，交易价格与每股派息使用不同标签。

“重新同步”说明连接、上传及读取的范围，关闭同步时隐藏操作；“恢复此版本”与“恢复本机备份”分别说明单条记录和整组本机数据的恢复范围。确认前不显示正在处理，确认后禁止重复提交；恢复完成提示“已恢复”。新增说明覆盖 33 种注册语言。

- 相关页面回归 10 项通过（`redesign-tests-final.log`），包括深浅主题、320 点大字体、33 种语言、字段对齐、恢复确认及读取所选版本后的实际值；这是本次界面变更后的相关回归，未再次运行全量 831 项。
- 静态分析、格式及更新日志/产品文案结构检查通过（`redesign-analyze-final.log`、`redesign-format.log`、`redesign-metadata.log`）。
- 18 张深浅主题组件渲染图与临时采集源码保存在忽略目录 `output/storage-sync/redesign-screenshots/`，不增加仓库 images。使用真实页面及隔离演示文件，按 iOS 平台样式渲染，并加载本机字体以替代 Flutter 测试字体；不是原生设备截图，不包含真实 iCloud 验收。采集运行退出码为 0。

### 分类默认折叠

每个冲突分类首次进入时默认折叠，标题显示记录数量和展开箭头，各分类独立展开/收起。仅展开时构建记录内容；同页操作后保持展开状态，退出页面后再次进入恢复默认折叠。恢复行为不变。分类名称与资产分类统一为 17 号半粗体，括号及数量沿用资产分类的 14 号次要文字色、常规字重。分类点击行复用资产页的 AppTapSurface，按内容确定高度，去掉固定 48 点行高及额外上下内边距，仅保留分类间 8 点间隔；小屏和大字体下允许自然增高。

页面相关 5 项回归通过（`collapsed-groups-tests.log`）：覆盖默认隐藏、重复展开/收起、分类互不影响、实际恢复、深浅主题/大字体以及 33 种语言。静态分析通过（`collapsed-groups-analyze.log`），相关文件格式与差异空白检查通过。

数量样式调整后，恢复流程相关 1 项回归通过（`conflict-count-style-tests.log`），静态分析、相关格式及差异空白检查通过（`conflict-count-style-analyze.log`）。

分类留白调整后，页面相关 5 项回归通过（含深浅主题、大字体、33 种语言及实际恢复，`conflict-group-spacing-tests.log`）；静态分析、相关格式及差异检查通过（`conflict-group-spacing-analyze.log`）。新版深浅主题组件渲染图保存在忽略目录 `output/storage-sync/group-spacing-screenshots/`，不更新发布图片。

### 同步关闭时隐藏入口

关闭本机 iCloud 同步时，设置内不显示“同步与恢复”；开启后显示。初始页面先读取已缓存的开关，设置读取尚未完成时不提前显示入口。不会删除已有备份或保留版本。

开关显示与持久化回归 1 项通过（同一用例覆盖深浅主题、关闭、开启、再次关闭及重新进入设置，`sync-entry-visibility-tests.log`）；静态分析、相关格式和差异空白检查通过（`sync-entry-visibility-analyze.log`）。本次未发布。

### 手动同步请求时间

状态卡新增“上次成功同步”和“上次同步尝试”，按应用语言及本地时区显示至秒。仅手动重新同步记录时间；请求开始更新尝试时间，三个聚合全部完成且没有同步错误/待处理问题后才更新成功时间。关闭同步、失败、等待下载与普通读取均不刷新成功时间；旧版本未记录的时间不补造，也不把时间当作其他设备收到数据的证明。

本机 Application Support 下的 `iAssetsSync/sync_request_history.json` 保存 UTC 时间，通过 AtomicDocument 校验及原子提交，不进入 iCloud 或资产备份；导出目标保护同时覆盖该文件及其后缀。并发重新同步调用合并为同一任务。时间文件异常单独显示暂不可用，不改变实际同步结果。

- 最终相关 47 项回归通过（`sync-times-regression-final.log`），覆盖时间持久化、失败保留成功时间、关闭/下载中/缓存读取不更新、并发合并、时间文件异常、恢复、备份保护及国际化。
- 布局覆盖深浅主题、简中/繁中/英文/阿拉伯文、320 点两倍字体与平板，验证本地化时间和内容末端对齐，时间文件损坏时仍能读取资产。
- 新增时间区增加页面内容高度，恢复页面测试相应等待滚动完成并确认对话框真实出现，再验证恢复后的实际值；不以点中页面外坐标作为完成证据。
- 静态分析、287 文件格式、差异检查及三语更新日志/33 种产品描述结构检查通过（`sync-times-analyze-final.log`、`sync-times-format.log`、`sync-times-metadata.log`）。最后仅移除测试中的冗余非空断言，没有修改运行逻辑。
- 两张深浅主题组件渲染图在忽略目录 `output/storage-sync/sync-time-final-screenshots/`；时间为演示数据，不是实机同步证据。未再次运行全量 831 项或原生测试，本次未发布。

## 尚未验证

真实双设备 iCloud、真实账号切换与下载占位、真实 Keychain 备份迁移、长期离线、大量记录性能、VoiceOver 实机均未验证。#110 保持开放直至双设备验收，#112 的跨市场证券身份没有借此关闭。语言新增项覆盖 33 种注册语言，仅做结构、布局及语义复查，未做真人母语审校。

## 技术依据

- [Dart 文件锁](https://api.dart.dev/dart-io/RandomAccessFile/lock.html) 的进程级语义不足以隔离同进程 isolate；实现使用 [Apple flock](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man2/flock.2.html)。
- [Apple 文件下载](https://developer.apple.com/documentation/foundation/filemanager/startdownloadingubiquitousitem(at:)) 与 [NSFileCoordinator](https://developer.apple.com/documentation/foundation/nsfilecoordinator) 用于 Documents 文件协作；文件写入成功不等于远端设备接收。
- [Apple 备份排除提示](https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup) 只提供系统提示，不保证文件绝不出现在恢复结果中；因此另以持久待同步记录和版本恢复保护尚未提交的内容。
- [AfterFirstUnlockThisDeviceOnly](https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly) 不随备份迁移至新设备，避免复制同步 actor。


## 补齐盈亏记录与数据范围核对

核对发现原实现仍使用整文件修改时间同步每日/日内曲线及今日盈亏基线，“重新同步”、冲突恢复和 JSON 备份均未包含它们。本次新增 `profit_sync_state.json`，沿用原子提交、独立设备副本、删除标记和保留版本机制。

- 每日与日内曲线按 UTC 时刻标识；同一时刻不同金额拒绝在一次导入中悄悄覆盖，多设备并发值保留版本。跨时区的相同时刻不会生成两个身份。
- 基线按交易日保存，当前读取最新交易日，长期离线设备的旧日基线不会覆盖新日。存储币种固定 USD，与现有收益快照口径一致；外币读取只作显示换算。
- 列表携带读取时的版本，日内、每日或基线的其他读取不改变该版本；清理旧点不会删除页面未见的远端新增点。
- 逐个迁移每日、日内及基线旧文件，某种文件在本机缺失时单独查看云端来源。损坏文件报错并保留原件；iOS 下载准备及协调写入白名单包含这三种旧文件和新聚合。
- 恢复页增加默认折叠的“盈亏记录”，区分每日、日内与今日基线，预览按语言显示时间并明确 USD。重新同步只有包含盈亏在内的全部聚合完成才记录成功时间。
- 备份格式仍为 2，新增可选 `profitHistory` 及 `syncRecovery.profits`；含每日、日内和各交易日基线。旧格式/旧备份缺少该字段时保留已有盈亏记录；坏字段在写入前校验，不覆盖现有回滚备份。新权威文件及副本目录一并禁止作为导出目标。
- 核对股票资料、买卖/校正、股息、资产、活动、分类、设置、股息估算均已有存储路径。第三方行情、汇率、公告、数字币余额与小组件为可重建缓存；数字币凭证、Pro、设备身份与隐私偏好不参与同步。手动同步时间只存在本机。
- **另发现的未覆盖项**：自定义股票上传图片只在本机 `logos/`，尚未进入记录同步/JSON 备份。已明确记录，不能把它当作普通可重新下载的股票 logo。停用的 `profit_history.json` 币种不明确，不擅自按 USD 导入，原文件保留。

新增 `reliable_profit_store_test.dart` 覆盖旧数据迁移、跨设备合并、新设备引导、时区身份、旧页面删除、版本恢复、损坏恢复、旧镜像防覆盖与非法货币；另扩展备份、手动重试、恢复页面及原生桥测试。旧图表颜色夹具为同一时刻提供两个不同金额，改为相邻时刻后保留原颜色/切换断言，并在销毁时排空真实存储。

原生首次运行因本机截图遗留的 `FLUTTER_TARGET=integration_test/sync_review_capture_test.dart` 指向已删除文件而失败；显式使用 `FLUTTER_TARGET=lib/main.dart` 重跑后 13 项通过。没有将此误记为业务代码失败或跳过原生验证。真机双设备、账号切换与服务端实际传输仍待验收；本轮未发布。


本轮专项与最终相关回归：`profit-scope-related-final.log`，87 项通过（覆盖存储、盈亏、备份、手动时间、恢复界面、33 语言及深浅主题/小屏大字/平板）；新增存储和原有图表颜色独立复测 `profit-scope-final-focused.log`，13 项通过，有重叠不累加。`profit-scope-native-final.log` / `.xcresult` 为 iOS 原生 13 项通过；`profit-scope-analyze-delivery.log` 无问题，`profit-scope-format-final.log` 289 文件无变化，`profit-scope-metadata.log` 未发布三语言各 3 条、33 产品语言与商店元数据结构通过。结构检查不代表所有新增译文已通过母语审校。


最终复查额外发现首次迁移的部分下载场景：本机已有每日文件不能证明云端日内文件和基线已到达。现要求首次创建盈亏权威文档前等待下载准备完成，已有权威文档仍可离线读取和保存。`profit_migration_pending_test.dart` 复现部分本机文件、下载中不建空文档/不上传、下载就绪后重新同步迁入三类数据；与手动同步时间回归合跑 `profit-scope-pending-final.log`，5 项通过。


最终全量复查 `profit-scope-full-final.log`：849 项通过，4 分 33 秒，退出 0。首次下载保护新增用例另在上述 5 项专项中通过。最终格式检查 `profit-scope-format-last.log`：290 文件无变化；静态分析 `profit-scope-analyze-last.log` 无问题。前一轮全量过程中的旧图表重复时刻夹具及校验测试已修正并复查；本记录以上述最终日志为准，不将失败轮次计为通过。


## 冲突分类前的说明留白

说明采用 12 点小字号，首个分类前原有的 8 点空隙视觉偏紧。说明后额外留 4 点，使该处段落间距为 12 点；分类之间继续保持 8 点，未增加分类行高或展开卡片间距。未修改文案、数据或同步逻辑。


验证：`conflict-intro-spacing-tests.log` 中恢复页及同步时间布局 8 项通过，覆盖默认折叠、实际恢复、深浅主题、33 语言、小屏大字及平板；`conflict-intro-spacing-analyze.log` 无问题，相关格式检查与差异空白检查通过。未重复全量或原生测试，未发布。
