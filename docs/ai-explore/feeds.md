# 预置资讯源

[目录](../../assets/explore/feeds.json)包含 16 个分类。在「资讯源」或「智能体设置 → 关联资讯源」中点「预置资讯源」进入目录，支持按市场、名称、域名筛选及跨分类多选。分类数量统计目录条目，含已关联的来源。智能体设置中，已入库但未关联的来源可以直接选用。基础库覆盖全部 16 类，每类 12 个，共 192 个。首次创建六个默认智能体时，额外补齐它们关联的公司、行业和官方统计来源。仅入库的来源不自动刷新。[核验记录](feed-check.tsv)按公司、行业、宏观三组统计。2027-01-01 共收录 752 个 HTTPS 地址，分别为 226、264、262 个。

「并购与竞争」可按公司、审查阶段或结果订阅英国 CMA 案件。「宏观经济数据」包含 38 个美国官方来源和 18 个英国 ONS 指标订阅。一个机构的不同订阅可能覆盖同一篇资讯。

[逐项记录](feed-rights.tsv)列出地址、核对日期、条款依据和取舍，其中 67 个地址已排除。收录不代表发布方已授权所有商业或 AI 用途。手动订阅和[推荐资讯源](companies.md)中的动态 SEC 申报、持股披露、Company Facts 及 GDELT 搜索不在这份核验清单内。

## 美国经济数据

默认智能体「美国经济数据」关联 19 个来源。已保存的智能体保留原有订阅。在「智能体设置 → 关联资讯源 → 预置资讯源 → 宏观经济数据」搜索 BLS、PPI、职位空缺或美债，勾选后保存。

- [BLS 消费者价格指数](https://www.bls.gov/cpi/factsheets/cpi-series-ids.htm)按月列出 CPI-U 指数、总体和核心 CPI 变化。同比用未季调的同月指数，环比用季调后的相邻月指数。核心指标剔除食品和能源。变化率由指数计算，保留一位小数。
- [BLS 非农就业](https://data.bls.gov/timeseries/CES0000000001)显示季调后的非农就业岗位总数、较上月增减和初值标记。原始单位为千个岗位。缺少可比月份时不估算变化。
- 就业指标还包括失业率、劳动参与率、私营非农平均时薪和 JOLTS 职位空缺。前两项按百分点计算月变化，时薪显示美元及同比、环比，职位空缺显示岗位数及月度增减。
- [最终需求 PPI](https://www.bls.gov/ppi/fd-id/ppi-final-demand-intermediate-demand-aggregation-indexes-by-title-and-series-id.htm)及剔除食品与能源的核心 PPI 与 CPI 采用相同的同比、环比口径。
- [实际收益率](https://home.treasury.gov/treasury-daily-interest-rate-xml-feed)直接读取财政部 5、7、10、20 和 30 年期 TIPS 曲线，允许负值。不能用名义收益率减当期 CPI 替代。
- [美国财政部每日收益率曲线](https://home.treasury.gov/treasury-daily-interest-rate-xml-feed)显示 3 个月、1 年、2 年、5 年、10 年和 30 年期名义收益率。10 年减 2 年的利差用基点表示，任一期限缺失就省略利差。
- [美国劳工部公告](https://www.dol.gov/rss/releases.xml)可搜「初请失业金」「劳工部」或 DOL 找到。订阅含每周初请失业金报告，也有其他劳工新闻。周报标题重复，保留官方 RSS 摘要中的人数、统计周和修订信息。公告列表有限，长时间未刷新可能错过周报。
- [BEA](https://apps.bea.gov/rss/rss.xml)和[人口普查局](https://www.census.gov/economic-indicators/indicator.xml)提供 GDP、消费和零售等公告。
- [美联储](https://www.federalreserve.gov/feeds/feeds.htm)提供货币政策、工业生产（G.17）和利率（H.15）公告。统计订阅包含修订和发布安排，不保证每期都有数值。

### 数值与口径

- [BEA](https://www.bea.gov/data) 的总体、核心 PCE 为同比，实际 GDP 为环比折年率，货物与服务贸易差额以十亿美元计。人口普查局的零售及餐饮销售读取销售额和可用的月变化，保留原始显著性标记。库存公告不作为销售额。
- [美联储](https://www.federalreserve.gov/data.htm) 读取工业生产指数及月、年变化，消费及银行信贷折年增速，广义美元指数，以及周三资产和准备金余额。公告订阅仍用于跟踪发布安排和修订。
- [纽约联储](https://markets.newyorkfed.org/static/docs/markets-api.html) 读取 SOFR、EFFR 和每次隔夜回购、逆回购操作的接受金额。后两者分方向、分场次记录。[财政部](https://fiscaldata.treasury.gov/datasets/daily-treasury-statement/) 读取 TGA 日终余额。[国债拍卖](https://www.treasurydirect.gov/auctions/announcements-data-results/) 区分短券贴现率和其他券种收益率，显示投标倍数。
- [EIA](https://www.eia.gov/) 提供不含战略储备的商业原油库存、美国本土 48 州天然气工作气量、WTI 和亨利港周度现货价格。只有相隔七天的同一序列才计算周变化。

统计数据按所属月份或观测日排列，日期不代表公布时间。接口不提供实时行情或市场一致预期。多个智能体订阅同一地址时共用[刷新缓存和限流](architecture.md#快讯采集)。浏览模板、入库和刷新均不调用模型。

## 美国经济日历

在 AI 投研右上角菜单或关联 BLS 统计的智能体首页打开。日历按设备时区分月显示未来的 CPI、PPI、就业报告和 JOLTS，标注公布当日的 UTC 偏移。点「订阅 BLS 日历」可在 iOS 尝试订阅官方完整日历，其他平台打开[订阅说明](https://www.bls.gov/help/hlpiCAL.htm)。提醒由系统日历管理。iAssets 的资讯提醒仍以实际数据更新为准。

## 宏观经济智能体

在「＋ → 从预置模板创建 → 宏观经济」选择。前两个为默认智能体，其余按需添加。下表列出初始资讯源库下的配置，已移除的来源需重新选择。

| 智能体 | 研究重点 | 关联来源 |
|---|---|---|
| 美国宏观 | 经济周期与市场影响 | 美联储货币政策、BEA、核心 PCE、实际 GDP、非农、名义美债收益率 |
| 美国经济数据 | 公布值、预期和修订 | BLS 七项订阅、名义及实际美债收益率、劳工部、BEA、人口普查局、G.17、H.15、货币政策、总体与核心 PCE、实际 GDP、工业生产数值 |
| 美联储与利率 | 政策决议与官员表态、估值 | 名义及实际美债收益率、货币政策、官员讲话、H.15、政策利率、H.4.1、EFFR、SOFR、核心 PCE |
| 美国家庭信贷 | 偿债压力 | G.19、逾期与核销、银行信贷调查、G.20、BEA、人口普查局、消费信贷、银行信贷、SOFR |
| 美国就业市场 | 初请、续请和非农就业的统计口径 | 非农、失业率、劳动参与率、时薪、JOLTS、劳工部、HR Dive、美联储讲话、实际 GDP |
| 美国通胀 | CPI 与 PCE、总体与核心通胀 | BLS CPI 与 PPI、BEA、货币政策、美联储讲话、EIA Today in Energy、总体与核心 PCE、WTI |
| 美国经济增长 | 实际 GDP 增长的构成 | BEA、人口普查局、G.17、G.19、实际 GDP、工业生产、消费信贷数值 |
| 美国国债与收益率 | 同日不同期限的利率和融资成本 | 名义及实际美债收益率、H.15、H.4.1、货币政策、交易商融资调查、拍卖结果、TGA、美联储资产和准备金 |
| 美国贸易与关税 | 提案、已生效政策及豁免 | 白宫总统行动与事实清单、人口普查局、BEA、贸易差额、广义美元指数 |
| 美元与汇率 | 报价方向、利差与盈利影响 | 名义及实际美债收益率、H.10、H.15、货币政策、欧洲央行新闻稿、广义美元指数、EFFR |
| 美股流动性 | 资金条件和隔夜利差 | 准备金和资产、TGA、隔夜回购及逆回购、SOFR、EFFR、名义美债收益率、货币政策 |

政策利率和 G.20 订阅可能只含发布时间或修订通知。外汇订阅不提供实时报价。报告依据本次取得的证据分析，不能从公告标题推算缺失数值。各模板的角色提示词见[提示词清单](prompts.md#预置角色补充内容)。

## 美国经济与股市专题

在「＋ → 从预置模板创建」中搜索名称或股票代码。下表列出六个可选股市专题在初始资讯源库下的配置。行业股模板为每家公司关联 SEC EDGAR 申报和 SEC Company Facts 结构化财报。

| 模板 | 关联股票 | 其他资讯源 |
|---|---|---|
| 美国银行股 | JPM、BAC、WFC | H.8、银行信贷调查、逾期与核销、银行监管、Banking Dive、银行及消费信贷数值、EFFR |
| 美国能源股 | XOM、CVX、COP | EIA Today in Energy、Offshore Technology、WTI、亨利港、原油与天然气库存 |
| 美国工业股 | CAT、DE | G.17、人口普查局、Manufacturing Dive、工业生产数值、贸易差额 |
| 美股 ETF | — | SEC 新闻稿、ETF Trends、ETF Express、SEC N-PORT、497K |
| 美股机构持仓 | — | SEC 13F-HR、13D、13G、Form 4 |
| 美国能源与原油 | — | EIA 原油及天然气库存、WTI、亨利港、Today in Energy |

纳斯达克消费另配零售销售、消费信贷和 PCE，科技另配实际美债收益率和广义美元指数，AI 半导体另配实际美债收益率。

ETF 模板使用公开资讯，无法保证每只基金都有资金流或持仓数据。新增订阅在保存智能体后入库，可在保存前取消勾选。

## 采集范围

资讯归档与报告引文分开保存。文章更新时，快讯展示新版本，历史报告保留分析时的标题和链接。取消订阅后，已保存的引文仍可查看。详见[长期记忆与删除](README.md#长期记忆与删除)。

- [解析器](../../lib/ai/feeds/feed_source.dart)为预置来源、SEC 申报和 GDELT 保存标题、时间、链接和标识。无专门发布方规则的自定义订阅可另存最多 4,000 个字符的纯文本摘要。RSS 和 Atom 优先读取 summary、description，再尝试 encoded、content。JSON Feed 只读取 summary，不提取正文。初筛只附已有的可用摘要，每条最多 120 个字符。资讯和趋势分析在没有原文时可使用最多 600 字的订阅摘要。深度研究另行获取的[原文节选](architecture.md#原文缓存与摘要)由本机智能体共享，不写入订阅归档和全文检索。
- [发布方规则](../../lib/ai/feeds/feed_rights.dart)对[美国劳工部](https://www.dol.gov/general/aboutdol/copyright)、[GOV.UK](https://www.gov.uk/help/terms-conditions)、[美联储](https://www.federalreserve.gov/disclaimer.htm)和[美国经济分析局](https://www.bea.gov/help/faq/145)检查链接域名与权利标记。英国来源按 [OGL v3](https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/)显示署名，并过滤常见人事和个人案件标题。

## 更新目录

1. 逐项核对条款和适用范围，更新目录及取舍记录。新增发布方规则时同步处理署名和例外。
2. 运行 `flutter test --no-pub scripts/check_explore_feeds.dart`，复核 `output/feed-check.tsv` 后更新解析记录。可用 `FEED_SNAPSHOTS` 指定响应快照目录。
3. 运行 `flutter test --no-pub test/explore_catalog_test.dart` 核对地址、分类、市场、模板和选择流程。
