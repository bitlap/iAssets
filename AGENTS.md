# 发布工作约定

- 发布前阅读[发布清单](RELEASE_CHECKLIST.md)和 [iOS 发布指南](scripts/README.md)，按任务选择步骤。只改官网按[网站维护说明](site/README.md)检查，只改代码或文档执行相关检查。清单不扩大用户授权。
- 每次发布都核对官网，按需更新。先完成本地检查并提交归档源码。上传并回读确认后，再复核文档与注释、创建或更新中文 PR、按授权合并并记录结果。异步核对 CI，不要求等待远程 CI 才能上传。
- App Store 正式送审、上架核对和官网部署前，同时检查 iPhone、iPad、Android 手机和平板的三语展示图。执行发布清单第 3 节的 Android 截图复核，记录重拍范围或复用理由。Android 图片仅用于 README、文档和官网，不上传 App Store。
- 从 3.2.0 起，每次 App Store 正式上架后同步发布同版本 GitHub 源码 Release。送审时确认后续跟进已安排。核实在售版本、实际构建和公开商店版本后，用该构建的归档提交打附注标签 `v<版本>`，按[发布清单第 6 节](RELEASE_CHECKLIST.md#6-github-tag-与-release)发布并回读。TestFlight 和等待审核阶段只维护草稿。
- Android 测试说明作为同版本 Release note 的一个章节，日常构建同步到原版本草稿，tag／发布时自动带入；不创建独立 Android Release。正式源码标签仍指向 Apple 实际归档，已核验的同版本 Android 测试 APK 保留独立构建来源，只公开 APK 与自动源码归档。
- Android 目前无论附于草稿还是正式 Release，均标记为测试版；主版本公开分发不代表 Android 转为正式版或已上架 Google Play。
- 发现问题先向用户说明，再在授权范围内修复并复查。影响发布正确性的问题未解决时停止后续发布。每次单独记录版本、实际构建号、完整 SHA、检查结果和证据，未验证项如实标明。
- 版本日志、GitHub Release 和 App Store Connect「此版本的新内容」遵循同一套[精简写作规则](RELEASE_CHECKLIST.md#changelog-写作规则)。聚焦用户能感知的重要变化，合并或省略次要调整，保留影响使用的提醒。
- 版本日志只维护简中、繁中和英文。App 内文案和产品描述仍按语言注册表维护，平台译文、回读结果和测试细节归入发布证据。

# PR 合并约定

- 所有 PR 使用 Squash and merge，以一条简短提交归纳实际改动。发布记录使用实际归档的完整 SHA，若该 SHA 与 squash 合并提交不同，分别登记。

# 金融国际化约定

数字币术语参考币安官方文档，交易所专属名称参考对应交易所；股票术语参考Yahoo Finance及专业金融机构资料。Long / Short等行业惯用词不得按普通词义改译，不因与英文同形就认定漏译。修改前核对目标语言正文与App字段含义，记录来源；无依据不批量改写。具体规则见[金融术语依据](docs/localization.md#金融术语依据)。
