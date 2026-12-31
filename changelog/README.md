# 更新日志与产品描述

版本日志只保留简体中文。其他语言按需生成并[逐语言审校](../docs/localization.md#版本日志译文审校)，按最终功能合并重复调整。发布时点与实际构建状态见 [发布记录](../docs/release-checks/index.md)。

## 版本记录

- [3.4.0](3.4.0.md) 钱包支持同一家银行的多张卡。可按月查看股票收益，金额格式跟随所选语言或系统地区。Pro 新增资产预测与回测、AI 投研。[TestFlight 测试说明](../release-copy/testflight/README.md)
- [3.3.0](3.3.0.md) 新增持仓股息明细和分析页滑动切换，统一金额和小数显示，删除股票前提示影响。
- [3.2.0](3.2.0.md) 支持为资产添加机构标识、查看全部持仓和修正今日盈亏曲线，统一金额显示格式。
- [3.1.0](3.1.0.md) 新增收入日历、存款到期提醒和币种分布，支持平仓记录、公司行动、演示组合和同步恢复。[查看正式发布记录](../docs/release-checks/3.1.0-64-github.md)。
- [3.0.0](3.0.0.md)：分析与股息日历、持仓校正、资产操作记录及统一的界面与数据保护。
- [2.2.0](2.2.0.md)：定期本息及自动转存、同模板修改分类、33 种语言和卡片布局改进。
- [2.1.0](2.1.0.md)：应用锁、隐藏金额和资产组件。
- [2.0.1](2.0.1.md)：更新截图。
- [2.0.0](2.0.0.md)：Pro、资产统计及分类改进。
- [1.6.0](1.6.0.md)：加密货币只读查看、更多股票市场及行情。
- [1.5.0](1.5.0.md)：主题、涨跌配色和自定义股票。
- [1.4.1](1.4.1.md)：标题栏修复。
- [1.4.0](1.4.0.md)：备份文件浏览与导入导出改进。
- [1.3.1](1.3.1.md)：保存、同步及股息记录修复。
- [1.3.0](1.3.0.md)：今日盈亏与三语切换。
- [1.2.0](1.2.0.md)：界面、资产类型及 A 股支持。
- [1.1.0](1.1.0.md)：资产分类、手续费及同步。
- [1.0.0](1.0.0.md)：首次发布。

历史日志按当时版本保留，不套用 2.2.0 新增的语言范围或当前功能。旧的后台任务、平仓设置、市场和语言说明是历史行为，当前约定以 [功能文档](../docs/README.md) 为准；有事实错误时修正事实，不批量重写历史记录。

## 产品描述

全部语言的产品描述统一放在 `../release-copy/app_store/<App 语言代码>.txt`，例如 [简体中文](../release-copy/app_store/zh.txt)、[繁體中文](../release-copy/app_store/zh_Hant.txt)、[英文](../release-copy/app_store/en.txt)。名称、副标题、推广文本统一维护在 [metadata.json](../release-copy/app_store/metadata.json)，关键词维护在 [keywords.json](../release-copy/app_store/keywords.json)。完整文件与平台语言映射见 [多语言维护说明](../docs/localization.md)。

先列总览、收益日历、股票与基金、存款与理财、隐私与同步、设备支持，再列资产预测、加密货币和 AI 投研。标题只保留功能名和适用的 Pro 标记，说明写在正文。购买方案放在功能之后。

重要功能变更须同时核对产品描述、关键词和使用限制。提交后按地区回读，区分草稿、测试版和在售版。见[商店优化说明](../docs/app-store-optimization.md)。

## TestFlight 测试说明

[测试重点与已知限制](../release-copy/testflight/README.md) 按版本及 App 语言代码保存，生成每个构建的 What to Test，可按构建选择仅输出测试重点，或组合对应更新说明。产品描述仍使用 `../release-copy/app_store/`，平台文案按发布需要准备，分别核对支持范围与回读结果。

## 维护与检查

- 版本日志、GitHub Release 和 App Store Connect「此版本的新内容」按同一套[写作规则](../RELEASE_CHECKLIST.md#changelog-写作规则)精简。只保留重要功能、主要修复和必要提醒，各语言主题与顺序一致。
- `python3 scripts/check_release_notes.py` 核对中文源稿、条目数量、全部 App 语言的产品描述及商店字段长度、语言映射与标题一致性。
- `python3 scripts/test_release_notes.py` 验证缺失语言、英文回退及缺失产品文案等情况会被拒绝。
- `python3 scripts/github_release_notes.py --version <版本> --translations-dir <译文目录>` 生成 GitHub 的简中、繁中和英文说明；`python3 scripts/test_github_release_notes.py` 验证筛选及缺失语言检查。
- 自动化不代替母语校对、真机测试或后台发布验证；实现、测试日志和提交记录写入发布检查记录。
