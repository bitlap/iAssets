# 发布记录索引

每份记录描述其执行时点的源码、构建和验证结果。旧记录中的“当前”“本轮”和 Latest 等状态只适用于当时，不代表最新后台状态；后续操作通过新记录说明，不把新功能或验收结果倒填到旧构建。

截至本轮后台回读：

| 阶段 | 结果 | 记录 |
| --- | --- | --- |
| App Store 草稿 | 3.3.0 已核对 32 个地区的文案及 512 张截图，未绑定构建或送审 | [草稿核对](3.3.0-77-testflight.md) |
| App Store 在售 | 3.2.0（72）已上架，GitHub [v3.2.0](https://github.com/bitlap/iAssets/releases/tag/v3.2.0) 为最新正式版 | [送审核对](3.2.0-72-app-store.md) · [上架记录 PR](https://github.com/bitlap/iAssets/pull/162) |
| App Store 历史草稿 | 3.2.0 送审前曾精简 32 份更新说明，最终文案见送审记录 | [更新说明核对](3.2.0-无构建-whats-new.md) |
| TestFlight 当前 | 3.3.0（77）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 77](3.3.0-77-testflight.md) |
| TestFlight 上次 | 3.3.0（76）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 76](3.3.0-76-testflight.md) |
| TestFlight 历史 | 3.3.0（75）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 75](3.3.0-75-testflight.md) |
| TestFlight 历史 | 3.3.0（74）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 74](3.3.0-74-testflight.md) |
| TestFlight 历史 | 3.2.0（71）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 71](3.2.0-71-testflight.md) |
| TestFlight 历史 | 3.2.0（70）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 70](3.2.0-70-testflight.md) |
| TestFlight 历史 | 3.2.0（69）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 69](3.2.0-69-testflight.md) |
| TestFlight 历史 | 3.2.0（68）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 68](3.2.0-68-testflight.md) |
| TestFlight 历史 | 3.2.0（67）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 67](3.2.0-67-testflight.md) |
| TestFlight 历史 | 3.2.0（66）内部群可用，已回读 32 个地区的测试说明，真机安装待验 | [构建 66](3.2.0-66-testflight.md) |
| TestFlight 历史 | 3.2.0（65）内部群可用，已核对 32 个地区的测试说明，真机安装待验 | [构建 65](3.2.0-65-testflight.md) |
| TestFlight 3.1.0 | 3.1.0（63）内部群可用，已核对 32 个地区的测试说明和 Beta 描述 | [构建 63](3.1.0-63-testflight.md) · [构建 62](3.1.0-62-testflight.md) · [构建 61](3.1.0-61-testflight.md) · [构建 60](3.1.0-60-testflight.md) · [构建 59](3.1.0-59-testflight.md) · [构建 58](3.1.0-58-testflight.md) · [构建 57](3.1.0-57-testflight.md) |
| GitHub 历史 | [v3.1.0](https://github.com/bitlap/iAssets/releases/tag/v3.1.0) 已公开 | [源码发布核对](3.1.0-64-github.md) · [3.0.0 文案修订](3.0.0-55-copy-refresh.md) |
| App Store 历史 | 3.1.0（64）已上架，美区公开版本已核对 | [上架回读](3.1.0-64-github.md) · [送审核对](3.1.0-64-app-store.md) |
| 历史正式版 | 3.0.0（55）已审核通过，后台READY_FOR_SALE / READY_FOR_DISTRIBUTION；实际下载安装未验证 | [ASO上传与重新送审](3.0.0-55-aso.md)、[后续状态回读](3.0.0-55-age-rating.md) |
| TestFlight历史 | 2.3.0（54）内部组可用，32个平台locale测试说明及Beta描述已回读 | [前次内测](2.3.0-54-testflight.md) |
| 文档与图片 | [英文首页](../../README.md)和[简体中文版](../../README.zh-CN.md)各六图。三语两种设备共 [48 张展示图](../images/manifest.json)，32 个地区共 512 张已核对。 | [商店优化](../app-store-optimization.md) |
| 产品官网 | [三语官网](https://bitlap.org/iAssets/)已切换至 master 自动部署。已核对 24 张截图和新旧隐私入口 | [首次自动部署](website-20261217.md) · [历次运行](https://github.com/bitlap/iAssets/actions/workflows/website.yml) · [网站维护](../../site/README.md) |
| 年龄分级 | 3.1.0 问卷更正，已回读 13+ 覆盖。各设备与地区的最终分级以商店为准 | [本次核对](3.1.0-64-app-store.md) · [前次记录](3.0.0-55-age-rating.md) |
| 待验证 | 真机安装和升级、多设备同步、真实行情、购买恢复、母语审校、上架后展示 | [检查边界](3.1.0-64-app-store.md) |

历史记录使用当时条目编号，不对应当前整理后的版本日志；须从对应原始提交生成旧说明。构建 46 仅被 Xcode 预留，未上传文件。当前展示截图范围与语言、设备组合以 [README](../../README.md) 和[图片清单](../images/manifest.json) 为准；发布记录中的数量按当时状态保留。

## 2.3.0 历史过程

| 阶段 | 记录 |
| --- | --- |
| 构建54备份导出保护、保存提示与筛选按钮统一 | [内测](2.3.0-54-testflight.md) |
| 构建53默认分类、区域日期、持仓盈亏、分析顺序与市场筛选 | [内测](2.3.0-53-testflight.md) |
| 构建52金额符号、金融术语、区域显示及盈亏帮助 | [内测](2.3.0-52-testflight.md) |
| 构建51柱形提示、底栏按压及中英股票名称/旧持仓补齐 | [内测](2.3.0-51-testflight.md) |
| 构建50分析四标签、日程筛选、缓存时间及底栏按压 | [内测](2.3.0-50-testflight.md) |
| 构建 49 股息日历、年度与持仓分析、实际到账额及六场景白色展示图 | [内测](2.3.0-49-testflight.md) |
| 构建 28 统一交易表单、派息及资产操作记录 | [内测](2.3.0-28-testflight.md) |
| 构建 29 底部弹窗、编辑对照及主题统一 | [内测](2.3.0-29-testflight.md) |
| 构建 30 记录与菜单修复、深色浮层及资产分类布局 | [内测](2.3.0-30-testflight.md) |
| 构建 31 参考价、空记录及资产菜单/筛选修复 | [内测](2.3.0-31-testflight.md) |
| 构建 32 全局 UI/UX、大字体、大小屏及 iPad 全宽弹窗 | [内测](2.3.0-32-testflight.md) |
| 构建 33 大字体底部添加按钮及加号适配 | [内测](2.3.0-33-testflight.md) |
| 构建 34 首页菜单、货币选择和文件选图 | [内测](2.3.0-34-testflight.md) |
| 构建 35 资产变动、空状态及选择控件 | [内测](2.3.0-35-testflight.md) |
| 构建 36 按钮样式、按下及保存中反馈 | [内测](2.3.0-36-testflight.md) |
| 构建 37 表单菜单等宽及数字币标题 | [内测](2.3.0-37-testflight.md) |
| 构建 38 下拉勾选、表单列宽及标签间距 | [内测](2.3.0-38-testflight.md) |
| 构建 39 持仓校正及只读记录 | [内测与证据缺失](2.3.0-39-testflight.md) |
| 构建 40 设置汇率、汇总及列表间距 | [内测](2.3.0-40-testflight.md) |
| 构建 41 三页逻辑间距、刷新主题和按钮译文 | [内测](2.3.0-41-testflight.md) |
| 构建 42 可见组件与卡片内部留白 | [内测](2.3.0-42-testflight.md) |
| 构建 43 信息行对齐与操作记录间距 | [内测](2.3.0-43-testflight.md) |
| 构建 44 交易留白、记录间距与导航 | [内测](2.3.0-44-testflight.md) |
| 构建 45 细线、资产标题与设置样式 | [内测](2.3.0-45-testflight.md) |
| 构建 47 市场筛选、取消按钮与精简设置 | [内测](2.3.0-47-testflight.md) |
| 构建 48 文档整理与简洁测试说明 | [内测](2.3.0-48-testflight.md) |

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
