# 文档索引

[当前源码 3.4.0](../pubspec.yaml) · [更新日志](../changelog/3.4.0.md) · [测试与发布记录](release-checks/index.md)

这些文档说明当前实现与维护流程，技术说明以中文维护；界面和发布文案的语言覆盖单独核对，不把技术文档的示例语言数量当作产品支持范围。

| 文档 | 内容 |
| --- | --- |
| [首次使用与演示组合](first-use.md) | 首笔持仓、派息登记、现金记录和示例数据的隔离与清除。 |
| [Android 内测下载与安装](android-testing.md) | master CI 的 APK、免购买 Pro、独立包名、数据迁移、签名与升级。 |
| [Android 平台与商店接入](android.md) | 手机／平板适配、平台依赖、Google Drive、购买验证与正式签名。 |
| [多语言维护](localization.md) | 31 种语言、[股票名称适配](implementation-checks/stock-name-localization.md)、更新日志、产品描述源文件及平台映射；[2.3.0 文案核对](implementation-checks/product-copy-2.3.0-review.md)。 |
| [App Store 优化](app-store-optimization.md) | 31 种语言的名称、副标题、推广文本、关键词及三语36张展示图的维护与验证；区分本地准备与线上效果。 |
| [发布前检查清单](../RELEASE_CHECKLIST.md) | 各发布阶段的检查与问题处理规则。 |
| [发布测试索引](release-testing.md) | 每项功能的测试入口、场景、设备与语言矩阵。 |
| [发布记录索引](release-checks/index.md) | 最新内测、待审及 GitHub tag/Release 的时点与历史记录。 |
| [iOS 发布指南](../scripts/README.md) | 签名、归档、TestFlight 上传及正式配置。 |
| [钱包与资产分类](asset-categories.md) | 账户筛选、多卡、余额调整、分类与排序。 |
| [记录菜单](implementation-checks/record-choice-menu.md) | 交易与派息独立底部列表、移除 Tab、共用「操作」选项样式。 |
| [同步、保存与恢复](sync-storage.md) | 原子保存、盈亏与自定义图片、同步时间、冲突处理、备份兼容与真机验证边界。 |
| [统一操作结果提示](implementation-checks/2026-12-13-operation-feedback.md) | 底部 2 秒提示、主题与失败原因、入口覆盖及同步边界。 |
| [表单保存与记录权限](form-save-and-record-permissions.md) | 未修改时禁用保存、校正与交易记录只读、派息可编辑删除。 |
| [公司行动：拆股、合股与派息](corporate-actions.md) | 横滑提醒、共用详情、确认换算、来源合并与回退、缓存及收益快照保护。 |
| [持仓校正](stock-position-adjustments.md) | 最终股数、成本校正、快照、收益口径及本地验证范围。 |
| [股票财务口径](financial-terms.md) | 金额、盈亏与股息指标的统一定义。 |
| [收益日历与分析](dividend-analysis.md) | 股息与定期利息、实际到账登记、公开公告来源及统计口径。 |
| [交易表单与资产变更记录](trade-forms-asset-activity.md) | 开仓、加减仓、派息股数、资产变更快照及深浅主题。 |
| [平板弹窗](button-styles-and-motion.md#平板弹窗) | iPad 和 Android 平板的资产分布、定期表单和今日涨跌布局。 |
| [底部弹窗验证记录](implementation-checks/bottom-action-sheets.md) | 自适应高度、仅变化项对照、统一按钮及多语言主题验证。 |
| [桌面组件](widgets.md) | 尺寸、语言、数据更新、隐私与 App Groups。 |
| [资产预测](forecast.md) | 十种模型、模拟区间、历史回测和最低记录要求。 |
| [加密货币只读同步](crypto-sync.md) | 账户范围、权限、估值、凭据与刷新边界。 |
| [AI 投研](ai-explore/README.md) | Pro。[模型能力与调用流程](ai-explore/architecture.md)、[提示词清单](ai-explore/prompts.md)、[本地表结构](ai-explore/architecture.md#本地存储)、[记忆与删除](ai-explore/README.md#长期记忆与删除)、[资讯源](ai-explore/feeds.md)、[股票推荐来源](ai-explore/companies.md)、[送审检查](ai-explore/review.md)。 |
| [Pro 说明](pro.md) / [购买测试](pro-testing.md) | 免费限制、Apple／Google 分开购买、内测 Pro、StoreKit 与沙盒验证。 |
| [构建53后仓库复查](implementation-checks/repository-audit-build53.md) | 文档、注释、33语言、间距、36张展示图及商店文案核对。 |
| [全语言国际化复查](implementation-checks/2026-12-11-i18n-audit.md) | 33语言术语、数量词形、键/参数、原生权限及区域格式；区分自动检查与真人验收。 |
| [仓库视觉、国际化与截图审查](implementation-checks/repository-visual-localization-review.md) | 主要组件 8 点、卡片 4 点，33 语言检查与历次截图来源。 |
| [加密货币与资产逐行复查](implementation-checks/crypto-asset-row-spacing.md) | 信息行行高、操作记录筛选和卡片间距。 |
| [首页留白复查](implementation-checks/portfolio-spacing-audit.md) | 首页汇总、列表与底部避让检查；后续间距规则见仓库审查。 |
| [更新日志](../changelog/README.md) | 当前及历史版本说明，产品描述源文件。 |
| [TestFlight CI 检查](implementation-checks/2026-12-13-testflight-ci.md) | 初版验证记录。当前入口及签名校验见[手动上传指南](../scripts/README.md#testflight-构建上传-ci) |

`docs/release-checks/` 保存带时间、源码 SHA 和实际结果的历史记录，不随新语言或新流程出现而追溯标为通过。[早期文档审查](release-checks/documentation-review.md) 和 [后续文档审查](release-checks/documentation-review-build27.md) 分别记录当时的修正及验证范围。

[默认英文首页](../README.md)和[简体中文首页](../README.zh-CN.md)分别展示对应语言的六张 iPhone、六张 Android 手机图片。Android 下载入口标明内测渠道，README 中 iPad 和 Android 平板只提供截图链接。官网三语页面先切换 iOS／Android，再选择 iPhone／iPad 或 Android 手机／平板，直接展示对应设备的截图，截图语言随页面切换。

[产品描述](../changelog/README.md#产品描述)先列基础功能，再列 Pro 功能。商店素材模板、官网和根目录 README 的截图依次展示股票、资产总览、收益日历、资产预测、加密货币和 AI 投研。[产品官网](https://bitlap.org/iAssets/zh-hans/)使用真实手机与 iPad 界面展示功能和下载入口，构建与部署见[网站维护说明](../site/README.md)。

仓库只保存官网和根目录 README 使用的 72 张界面原图。三种语言、四类设备各有六张，来源与校验值见 [iOS 清单](images/manifest.json)和 [Android 清单](images/android-beta/manifest.json)。商店排版图和验收截图保存在本地 `output/`。

[Android 内测截图清单](images/android-beta/manifest.json)记录简中、繁中、英文，两种设备各六个场景，共 36 张原始 PNG 的源码提交、设备尺寸、演示种子和 SHA-256。截图由 internal 配置在干净工作区实际采集，保留 Test Pro 标识；不声明为已发布 APK 实拍。手机图用于 README 与官网，平板图通过链接查看。原始采集日志保留在忽略目录。

历史过程：[股票只读详情](implementation-checks/record-actions-compact.md)、[设置汇率与 README](implementation-checks/settings-currency-readme.md)、[首页汇总布局](implementation-checks/portfolio-summary-compact.md)。
