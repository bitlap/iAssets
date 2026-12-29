# 预置资讯源

[目录](../../assets/explore/feeds.json)包含 15 个分类。在「资讯源」或「智能体设置 → 关联资讯源」中点「预置资讯源」进入目录，支持按市场、名称、域名筛选及跨分类多选。分类数量统计目录条目，含已关联的来源。智能体设置中，已入库但未关联的来源可以直接选用。基础库覆盖全部 15 类，每类 12 个，共 180 个。首次创建五个默认智能体时，额外补齐它们关联的公司与行业来源。仅入库的来源不自动刷新。[核验记录](feed-check.tsv)按公司、行业、宏观三组统计。2026-12-27 共收录 704 个 HTTPS 地址，分别为 220、260、224 个。

「并购与竞争」可按公司、审查阶段或结果订阅英国 CMA 案件。「宏观」可按 GDP、通胀、零售等指标订阅英国 ONS 发布。一个机构的不同订阅可能覆盖同一篇资讯。

[逐项记录](feed-rights.tsv)列出地址、核对日期、条款依据和取舍，其中 67 个地址已排除。收录不代表发布方已授权所有商业或 AI 用途。手动订阅和[推荐资讯源](companies.md)中的动态 SEC 申报及 GDELT 搜索不在这份核验清单内。

## 采集范围

资讯归档与报告引文分开保存。文章更新时，快讯展示新版本，历史报告保留分析时的标题和链接。取消订阅后，已保存的引文仍可查看。详见[长期记忆与删除](README.md#长期记忆与删除)。

- [解析器](../../lib/ai/feeds/feed_source.dart)为预置来源、SEC 申报和 GDELT 保存标题、时间、链接和标识。无专门发布方规则的自定义订阅可另存最多 4,000 个字符的纯文本摘要。RSS 和 Atom 优先读取 summary、description，再尝试 encoded、content。JSON Feed 只读取 summary，不提取正文。初筛只附已有的可用摘要，每条最多 120 个字符。资讯和趋势分析在没有原文时可使用最多 600 字的订阅摘要。深度研究另行获取的[原文节选](architecture.md#原文缓存与摘要)由本机智能体共享，不写入订阅归档和全文检索。
- [发布方规则](../../lib/ai/feeds/feed_rights.dart)对 [GOV.UK](https://www.gov.uk/help/terms-conditions)、[美联储](https://www.federalreserve.gov/disclaimer.htm)和[美国经济分析局](https://www.bea.gov/help/faq/145)检查链接域名与权利标记。英国来源按 [OGL v3](https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/)显示署名，并过滤常见人事和个人案件标题。

## 更新目录

1. 逐项核对条款和适用范围，更新目录及取舍记录。新增发布方规则时同步处理署名和例外。
2. 运行 `flutter test --no-pub scripts/check_explore_feeds.dart`，复核 `output/feed-check.tsv` 后更新解析记录。可用 `FEED_SNAPSHOTS` 指定响应快照目录。
3. 运行 `flutter test --no-pub test/explore_catalog_test.dart` 核对地址、分类、市场、模板和选择流程。
