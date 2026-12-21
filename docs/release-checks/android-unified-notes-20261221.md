# Android 测试章节统一到原版本 Release

用户要求草稿和正式发布都不再为 Android 测试包单独创建 Release note：在原版本说明增加一个 Android 章节，日常构建更新草稿，tag 自动跟随。

## 目标与边界

- 复用原 `v3.3.0` 草稿 #486328156；Android APK 为 `3.3.0-internal`（100010），实际归档 `96930f5aee7592d195ca2e8f2b919017f0622f8d`，来源 Android CI #50783404525。
- APK SHA-256：`4b3b72edf4b86420bb0cf66534007c47896581e8cbd79fd49db10e721b7a0071`。先上传并核对原版本草稿中的 APK，再撤掉旧独立预发布 #491079274。旧 Git tag 保留追溯，不移动或覆盖。
- 3.3.0 仍是草稿，APK 随该版本发布后公开；日常测试改用原 CI 产物。不会提前发布 3.3.0 或修改 App Store 状态。
- 正式 `v<版本>` 标签仍按实际 Apple 在售归档创建。Android 测试 APK 独立标示来源，不声称与正式源码 tag 同源，也不是正式 iOS 二进制。

## 实现与本地核验

原三语主说明保持，追加唯一托管 Android 章节。构建信息保存在章节中，草稿刷新保留并核对附件摘要；草稿、APK、tag、发布事件共用同步逻辑与串行锁。标签主说明从实际归档读取，流程不创建或移动 tag，不发布草稿。正式版本普通日常构建不覆盖附件。

15 项相关测试及完整轻量工具、Python 编译和 actionlint 检查通过。覆盖：主版本草稿复用、重复执行不新建、章节与 APK 状态保留、已公开版本主说明保护、Latest 显式保留、版本／摘要冲突、旧构建不能覆盖新构建、历史独立预发布先复制后撤除、tag 实际归档读取及重复草稿拒绝。

官网仍以 App Store 为下载入口，未声称 Android 已上架 Google Play，本轮不需部署官网。README 与 Android 指南改为主版本章节，并注明草稿阶段从 Actions 下载。

## 实际迁移和回读

2026-12-21，PR #215 合入 master `9ef958a1951e2424958ebdb20362c2dd9f1cc875` 后，[Release Drafter](https://github.com/bitlap/iAssets/actions/runs/50792378106)成功追加原版本章节；再重跑[原 APK 同步任务](https://github.com/bitlap/iAssets/actions/runs/50786739230)，实际迁移成功，没有新建版本 Release。

| 项目 | 独立核对结果 |
| --- | --- |
| 原版本草稿 | 保留 ID `486328156`、标题 `v3.3.0` 和草稿状态，非 Pre-release。剥离托管 Android 章节后，与操作前三语主说明逐字一致（仅规范末尾换行）。Android 章节恰好一个。 |
| APK | 新附件 ID `915562025`，名称 `iAssets-3.3.0-internal-100010-96930f5aee75.apk`；摘要与原 CI、旧预发布及本地实际下载相同，完整归档 SHA 仍为 `96930f5aee7592d195ca2e8f2b919017f0622f8d`。草稿仅有该 APK，不附校验文件。 |
| 独立预发布 | 复制与核验主草稿附件后，撤除 #491079274；Release 列表不再出现旧 Android 独立条目。操作前后 JSON 保存在忽略目录 `output/android-release-unification/`。 |
| Git tag | 未创建 `v3.3.0`，未创建新 Android tag。旧 `android-test-3.3.0-100010` 附注 tag 保留，仍解析到原归档 SHA，没有移动。 |
| 正式版本 | Latest 仍为 `v3.2.0`（#480339311），其正文与源码附件状态未变。没有发布 3.3.0，也未操作 App Store 或重建、重新签名 APK。 |
| 日常／tag 流程 | 日常草稿更新及 APK 迁入实际执行通过；tag／发布事件入口、实际归档读取和章节生成由本地测试及 actionlint 覆盖，本轮没有为测试而新推正式 tag。历史 tag CI 元数据确认 head_branch 为版本 tag，可用于旧归档补查。 |
| 每小时任务 | 已通过 Codex 工具更新原任务 `71e81b42-d1a9-42e7-b500-e9a5672d50f2`，回读仍 ACTIVE、每小时频率和当前会话不变。任务保留实际 Apple 归档主说明，并允许经独立核验的同版本 Android 测试 APK；不将其误判为未知附件。 |

3.3.0 草稿和其中的 APK 尚未公开，日常测试使用 [Android CI 产物](https://github.com/bitlap/iAssets/actions/workflows/android.yml?query=branch%3Amaster)。正式发布仍须遵循 App Store 上架核对规则，不能用当前 master 或 Android 构建替换 Apple 实际归档。

后续用户明确：Android 目前无论置于草稿还是正式 Release 都是测试版。生成器在两种状态及尚未附包状态均保留三语测试标识，公开下载按钮标注 Android 测试 APK；公开分发只改变可见性，不改变 APK 的测试性质。APK 本身及草稿／正式状态不因此变更。
