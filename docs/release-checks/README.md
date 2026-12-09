# 发布记录索引

每份记录描述其执行时点的源码、构建和验证结果。旧记录中的“当前”“本轮”和 Latest 等状态只适用于当时，不代表最新后台状态；后续操作通过新记录说明，不把新功能或验收结果倒填到旧构建。

截至 2026-12-09 构建 28 内测发布后的回读：

| 阶段 | 结果 | 记录 |
| --- | --- | --- |
| TestFlight | 2.3.0（28）已通过处理，可供内部测试；包含统一交易表单、独立派息股数与资产操作记录 | [构建 28 内测](2.3.0-28-testflight.md) |
| GitHub | PR #67 已合并；v2.2.0 Release 仍为 Latest，v2.3.0 仅自动草稿，本轮未公开发布或新增正式 tag | [构建 28 发布范围](2.3.0-28-testflight.md) |
| App Store | 正式版 2.2.0 为 READY_FOR_SALE；本轮未为 2.3.0 送审或上架 | [构建 28 线上回读](2.3.0-28-testflight.md) |
| 人工验收 | 构建 28 的真机安装、升级与数据保留、iCloud 多设备、购买/恢复、VoiceOver 及母语者审校等仍需验证 | [测试索引](../release-testing.md) |

## 2.2.0 历史过程

| 阶段 | 记录 |
| --- | --- |
| 构建 10 初始内测 | [发布记录](2.2.0-10-testflight.md) |
| 构建 22 送审及文案 | [送审](2.2.0-22-app-store.md)、[元数据同步](2.2.0-22-metadata-sync.md)、[文案对齐](2.2.0-22-copy-parity.md) |
| 构建 23 分类修改及手动转存 | [内测](2.2.0-23-testflight.md)、[Release 更新](2.2.0-23-github-release.md)、[tag 调整](2.2.0-23-github-retag.md) |
| 构建 24 自动转存 | [内测](2.2.0-24-testflight.md) |
| 构建 26 样式与说明 | [正式包准备](2.2.0-26-app-store.md)、[临时预发布](2.2.0-26-notes-release.md)、[删除预发布并修正原 tag](2.2.0-26-github-retag.md) |
| 构建 27 紧凑菜单及内测 | [发布记录](2.2.0-27-testflight.md) |
| 构建 27 替换待审版本 | [准备、用户取消人工验收门槛与送审结果](2.2.0-27-app-store.md) |
| GitHub 草稿流程 | [草稿修复](2.2.0-github-draft.md) |
| 文档审查 | [早期审查](documentation-review.md)、[构建 27 后审查](documentation-review-build27.md) |

发布记录中的 `build/` 与 `/tmp/` 证据路径指执行机器上的本地文件，不是 GitHub 下载附件；归档、IPA 和 dSYM 另行保存。发布前仍须重新执行 [检查清单](../../RELEASE_CHECKLIST.md)，不能沿用历史“通过”。
