# 多语言维护与发布文案

## 地区设计优先级

优先面向北美、欧洲、日本、韩国、新加坡等海外市场设计和验证，再检查中国大陆、香港和台湾的使用体验。所有已支持语言仍按原有规则验收。

- 交付评审的原型默认用简体中文展示界面和交互说明。示例账户和交易场景优先选用目标市场的常见案例。
- 评审时用目标市场的本地文案核对金融术语和操作习惯。用英文、德文、法文长标签以及日文、韩文检查窄屏布局、换行和按钮宽度。
- 涉及金额、日期、交易时间或涨跌颜色时，按当地习惯检查示例和截图，保留用户选择的显示偏好。面向新加坡的多币种示例要能清楚区分新元和美元。

## 3.4 资产预测用词

预测与回测使用各语言资产、余额和时间单位的现有表达。算法名称对照 `lib/utils/asset_forecast.dart`，百分比误差指平均绝对百分比误差（MAPE），区间标签 P10–P90 表示模拟分位数。产品说明中的预测段落沿用同一语言的预测字段。推广文本与 TestFlight 共享介绍沿用各语言产品描述的股票、基金、加密货币和存款用语，按 [Pro 说明](pro.md)标明加密货币只读范围，不更改交易方向及交易所术语。

## 语言来源与覆盖

以 [`L10n.languages`](../lib/l10n/l10n.dart) 为语言注册表，目前为 31 种。App 字符串、iOS 权限说明、小组件及产品描述按该表逐一核对。版本日志仅保留简体中文。发布时按平台准备并审校译文。

界面文案核对全部语言的键、参数、按钮语义和术语。历史 AI 复核范围见 [仓库审查](implementation-checks/repository-visual-localization-review.md) 和 [语言质量复核](implementation-checks/2.3.0-language-review.md)；AI 复核不等于母语者人工验收，未取得验收记录的语言保持未验证。

[产品描述](../changelog/README.md#产品描述)按 App 语言保存在 `release-copy/app_store/<App 语言代码>.txt`。各语言统一先列六项基础功能，再列三项 Pro 功能，最后说明购买方案。标题只保留功能名和适用的 Pro 标记。逐项核对含义、使用限制及开源项目、隐私政策和使用条款链接。

TestFlight 共享介绍沿用相同的功能顺序，省略商店购买方案。各构建的 What to Test 单独说明测试重点和已知限制。发布时按地区保存并回读[产品描述和关键词](app-store-optimization.md)。

## App Store 优化来源

App Store 搜索与转化文案见 [ASO 维护说明](app-store-optimization.md)，名称、副标题和推广文本源为 [metadata.json](../release-copy/app_store/metadata.json)。31 种 App 语言映射到 32 个商店地区，`en-US` 与 `en-GB` 使用同一英文来源。全部关键词同时校验100字符与100个 UTF-8 字节。发布检查同时核对名称与产品描述首行一致、字段长度和注册表覆盖；本地通过不代表后台已保存或母语审校完成。

## 地区化文案规则

首次添加入口沿用各语言的股票、资产和智能体添加菜单名称。智能体空提示（`exploreNoAgents`）与 `exploreNew` 用词一致。连接交易所（`cryptoConnectExchange`）对应 `cryptoEmpty` 和已有只读 API 连接流程。

- 按目标国家或地区的用户习惯写界面文案。先确认用户在当前页面想做什么，再选用当地常见的词、语气和句式。导航、按钮、表单、空状态、错误、帮助、通知和小组件均适用。中文分别按中国大陆和香港的现有地区适配核对，共用繁体资源仍按其覆盖地区维护。
- 同一语言有地区差异时，沿用现有地区映射和覆盖机制。共享文案用各覆盖地区都容易理解的写法。有明显用语差异时，核对当地实际表达后补充地区文案。日期、时间、数字、金额等使用对应 locale 的格式。金融等领域的常用术语以当地行业用法和字段实际含义为准，参见下节。
- 复核实际页面里的上下文、操作后果、同义词一致性和长文案布局。发布时以本次变更和受影响流程为范围，记录核对过的地区、界面及结果。自动化验证资源覆盖、占位符和格式。语义和地区用语另行审校，未核对的地区按未验证记录。

## 金融术语依据

2027-01-01 「AI 投研」指用 AI 跟踪公司、行业和经济数据，生成可核对来源的报告。英文沿用 AI Research，繁中全称为 AI 投資研究，底部导航用短称 AI 投研。日语 AI投資分析、韩语 AI 투자 분석 强调分析用途。参考 [Yahoo Finance 投资研究用语](https://finance.yahoo.com/technology/ai/articles/investing-com-unveils-next-generation-140000457.html)、[Yahoo!ファイナンス 企业披露分析](https://finance.yahoo.co.jp/news/detail/74008f1320c07e4be854bd03bc1c746779c531d7)和[未来资产证券财报分析](https://securities.miraeasset.com/newir/view/pc/kr/about/newsView.jsp?seq=571)。App Store 功能标题和 Pro 权益采用各语言的完整名称，明确自备密钥和额外费用。

2027-01-01 美股流动性、机构持仓与能源模板采用 [纽约联储利率与操作分类](https://markets.newyorkfed.org/static/docs/markets-api.html)、[SEC 申报表单](https://www.sec.gov/forms)、[BEA 价格指数](https://www.bea.gov/data/personal-consumption-expenditures-price-index)和 [EIA 库存口径](https://www.eia.gov/petroleum/supply/weekly/)。保留 TGA、SOFR、EFFR、PCE、WTI 与表单编号。持仓、交易和资金流分别表述，统计期与申报日期分开。

2027-01-01 美国经济日历采用 [BLS 公布计划](https://www.bls.gov/schedule/news_release/)中的四类发布，NFP 对应整份就业报告。PPI 口径依据 [BLS 最终需求分类](https://www.bls.gov/ppi/fd-id/ppi-final-demand-intermediate-demand-aggregation-indexes-by-title-and-series-id.htm)，实际收益率依据[财政部 XML](https://home.treasury.gov/treasury-daily-interest-rate-xml-feed)，结构化财务指标按 [SEC Company Facts](https://www.sec.gov/search-filings/edgar-application-programming-interfaces) 的报告期、标签和单位展示。日历采用应用译名，统计标题保留英文原始记录，简繁中文可在设备上直接替换固定字段，其他语言沿用系统翻译。

2027-01-01 「美国经济数据」的研究说明沿用各语言就业、通胀和国债模板的术语。指标口径依据 [BLS CPI-U](https://www.bls.gov/cpi/factsheets/cpi-series-ids.htm)、[非农就业岗位](https://data.bls.gov/timeseries/CES0000000001) 和[美国财政部名义收益率曲线](https://home.treasury.gov/treasury-daily-interest-rate-xml-feed)。各地译文用于应用内说明，不代表机构官方译名。

钱包导航沿用各语言的 `institutionWalletType`，资产本身仍用原资产术语。证券账户与银行账户按 [机构目录](../lib/config/institution.dart) 中的券商和银行类型区分，其他资产沿用 `assetCategoryOther`。账户详情的标题、操作、资产明细和最近变动随 App 语言切换。机构按目录 ID 合并，三大分组名称随 App 语言切换，自定义资产分类和资产名称保留原文。

AI 投研的[个股影响](ai-explore/report-data.md#如何看个股影响)沿用产品定义的经营影响量表。方向由 [ImpactDirection](../lib/ai/core/stock_impact.dart) 决定。简中和台湾繁体用「利多／利空」，香港繁体用「利好／利淡」，英文用 Positive / Negative。星级表示影响程度，不对应券商买卖评级、持仓方向或股价预测。「无明显影响」有证据支持，「待判断」表示证据不足或存在分歧。

股票设置的「开盘」「收盘」对应交易所当地常规交易时段的首开和终收，香港地区使用「開市」「收市」。设置显示交易所城市和当前 UTC 时差，帮助按设备时区显示各市场的开盘、收盘及下次开盘时间。设置和盈亏帮助共用 `marketCalendarHint`，说明夏令时自动切换和特殊时段优先。各市场时区、预置值和公告依据见[市场交易时间](sync-storage.md#市场交易时间)及[交易所日历](sync-storage.md#交易所日历)。

交易记录的 `stockDetailMinPrice` 和 `stockDetailMaxPrice` 按产品约定为「最低交易价」「最高交易价」。[IBKR Status Columns](https://www.ibkrguides.com/traderworkstation/status-columns.htm) 将 Trade Price 定义为订单或其部分实际成交的价格。[IBKR 交易报表](https://ibkrguides.com/reportingreference/reportguide/tradesfq.htm) 分列买卖方向、价格、数量和佣金。这里对同一持仓买入和卖出记录的 `OperationRecord.amount` 取极值，不计手续费或持仓校正。英文为 Lowest Trade Price 和 Highest Trade Price，繁中为「最低交易價」和「最高交易價」。其余界面语言对照本地成交价字段 `editPriceHint` 翻译，未逐语种经过母语审校。

2026-12-22 分析总览新增 `dashboardHeat`（持仓热力图）与 `dashboardDaily`（今日涨跌）。[Charles Schwab 的 Heat Map 说明](https://www.schwab.com/learn/story/using-thinkorswim-to-spot-sector-strength) 用颜色表示单只股票的当日价格变化，并列出每日涨跌百分比。热力图的 Daily change 对应 `StockModel.changePercent`。总览卡片按 `PortfolioDay.comparison` 选择比较日，汇率影响用比较日余额按两天汇率换算后相减。股票使用 `stockSessionHelp` 说明交易日与前收价。含自定义持仓时改用 `customStockSessionHelp` 说明昨日估值基准。两段沿用各语言原有术语，分别对应[持仓计算](../lib/services/stock_session_profit.dart)和[本地日估值](../lib/services/serde/reliable_profit_store.dart)。美股时段依据 [NYSE 交易日历](https://www.nyse.com/trade/hours-calendars)，前收字段对应 Yahoo Finance 的 Previous Close、腾讯行情第 5 项和东方财富 f18。非美元显示时，`todayProfitRateHelp` 对应股票页 `todayProfit`，先计算美元盈亏差额，再按当前可用汇率换算。`profitChartRateHelp` 说明曲线的汇率换算方式。参见[计算口径](financial-terms.md)。股票曲线的 `backfillTitle` 和 `backfillHint` 指按收盘价补齐日线缺口，沿用 `profitCloseBackfilled` 的语义。补算结果中的三个数字均为天数。面积按用户持仓市值计算，红绿方向沿用用户设置。各语言对照当时的腾讯行情说明和 `analysisHoldings`，保留原有行情术语。其他语言尚未逐一经过母语审校。

股票卡片的更多菜单现在使用 `opChangeAssignedAccount`，简中按产品指定为「更换账户」，英文为 Change account。该按钮选择持仓归属，交易记录继续使用原有的「修改证券账户」说明。

2026-12-18 股票卡片操作 `opChangeSecuritiesAccount` 按产品指定使用「修改证券账户」，只改变持仓的机构归属。英文 Change brokerage account 沿用 [Fidelity 证券账户介绍](https://www.fidelity.com/investing/brokerage-account) 的 Brokerage Account。股票与加密货币列表的共用标题仍为「交易账户」。其余语言为本应用菜单译文，未逐语种核对机构官网。

2026-12-18 新增共用界面字段 `tradingAccount`。简中按产品约定使用「交易账户」。英文采用 Trading account，参照 [IBKR 账户说明](https://www.interactivebrokers.com/support/faq/content/ib-australia-account-types-product-1117409435) 中的 Trading Account。[币安演示交易说明](https://www.binance.com/en-NG/learn/binance-demo-trading) 分列 Spot 和 Futures Accounts。股票和加密货币首页的账户筛选框通过辅助功能朗读账户类型，框上方不重复显示标题。其余语言为应用界面译文，未逐语种取得机构官方译名。

加密货币以币安官方帮助中心、交易界面及API字段定义为主要依据；OKX、Bybit专属账户和产品名称再核对各自官方文档。股票以Yahoo Finance帮助中心及证券交易所、券商等金融机构的术语为依据。不得用普通词典的字面含义替换行业惯用词，也不得因为界面中出现英文就认定漏译。修改须记录术语、目标语言、实际读取的来源正文、对应字段及理由。

英文合约方向保留 **Long / Short**，它们是标准交易术语，不是待翻译的“长／短”。其他语言采用对应金融语境的惯用表达；不能一律强制翻译，也不能一律替换成英文。官方页面URL含目标语言但正文回退英文时，只能作为英文依据，不能标记为已核对目标语言译文。未取得来源的项目保留待核对状态，不根据AI判断批量改写。

| 场景 | 参考术语及使用边界 | 依据 |
| --- | --- | --- |
| 合约方向 | Long / Short；中文做多／做空、多头／空头，区别于长度、期限 | [币安英文方向说明](https://www.binance.com/en/support/faq/detail/489c90b44dbe454d85fc4cbdca10dcb1)、[币安中文合约指南](https://www.binance.com/zh-CN/support/faq/detail/360039304272) |
| 合约产品及估值 | Futures、USDⓈ-M、COIN-M、Mark Price、Unrealized PNL、Leverage；参考价不能改称标记价格 | [币安合约指南](https://www.binance.com/en/support/faq/detail/360039304272) |
| 带单与跟单 | Lead Trader、Copy Trader、Copy Trading；lead不是潜在客户或金属铅，copy不是复制按钮 | [币安现货跟单参数](https://www.binance.com/en/support/faq/detail/08f6143fc9d84ced97213d35f08ad60b) |
| 简中股票与资产 | `searchStockCode` 保留股票代码，`opChangeSecuritiesAccount` 指证券账户。自定义股票的计价币种与汇总用的显示币种分开。 | [上交所技术文档](https://www.sse.com.cn/services/tradingtech/development/c/10781338/files/b251f026187849cdb57db7d4e2205269.pdf)中的证券账户、证券代码、成交数量（2026-12-26） |
| 香港繁中股票 | `searchStockCode` 和 `customStockCode` 用「股份代號」，`profitCloseBackfilled` 和日线说明用「收市價」。`assetTotalProfit` 与累计值统一使用「盈虧」。 | [披露易年报](https://www.hkexnews.hk/listedco/listconews/sehk/2026/0424/2026042401439_c.pdf)中的港交所股份代号、[港交所交易须知](https://www.hkex.com.hk/global/exchange/faq/securities-market/trading/securities-market-operations?sc_lang=zh-hk)的收市价说明、[香港汇丰投资指南](https://www.hsbc.com.hk/zh-hk/investments/investment-platform-guide/)的投资盈亏（2026-12-26） |
| 香港繁中账户与收益 | `tradingAccount` 在股票页用「交易戶口」，`fieldBalance` 用「結餘」。`incomeYoY` 和 `incomeMoM` 分别表示按年、按月比较。 | [香港汇丰户口说明](https://www.hsbc.com.hk/zh-hk/help/faq/accounts/)的可用结余、[香港统计月刊](https://www.censtatd.gov.hk/en/data/stat_report/product/B1010002/att/B10100022026MM04B0100.pdf)的按年与按月变动率（2026-12-26） |
| 繁中加密货币 | `cryptoTitle`、`proBenefitCrypto`、`widgetCrypto` 统一用「加密貨幣」。交易所保留「帳戶」和「現貨」，区别于证券户口。 | [币安繁中现货指南](https://www.binance.com/zh-TC/support/faq/detail/115003765031)的加密货币、现货账户余额（2026-12-26） |
| 英文股票搜索与手动录入 | Yahoo Finance 将证券代码称为 ticker symbol，可按名称或代码搜索。`searchStockCode` 与 `customStockCode` 统一为 Ticker symbol，`searchInitHint` 提示两种搜索方式。`searchRealtimePrice` 显示最近取得的报价，使用 Latest price，避免承诺实时。 | [Yahoo Finance 搜索说明](https://help.yahoo.com/kb/finance-for-web/find-ticker-symbol-quotes-company-names-market-info-sln2340.html)（2026-12-26） |
| 股票盈亏 | Unrealized / Realized Gains/Losses须与计算范围匹配；采用术语不代表照搬网站公式 | [Yahoo Finance组合说明](https://help.yahoo.com/kb/finance-for-web/started-yahoo-finance-portfolio-sln36927.html) |

2026-12-11核对：当前英文 `cryptoLong` / `cryptoShort` 仍为Long / Short，从未在前次复查中改成普通形容词。其他语言已有的金融表达不因与英文不同而判错。本次补充来源规范并纠正前次审查记录的笼统表述，不将其追溯标记为33语言均经官方资料核验。

`closedCumulative` 对应 [ClosedPosition.profit](../lib/services/serde/closed_position.dart) 的跨周期合计，英文为 Closed P&L to date。`profitCumulative` 对应[持仓与平仓合计](financial-terms.md)，英文为 Cumulative P&L。各语言沿用现有平仓、盈亏和股息术语，区分完整平仓周期与部分卖出。

`closedDividends` 和 `cumulativeDividends` 沿用各语言 `assetTotalDividends` 的股息用词与 `closedCumulative` 的平仓表述。前者取 [ClosedProfitTimeline.dividendsAt](../lib/services/closed_profit.dart) 中已归档的税后到账金额，后者再加本轮持仓股息。两项都以金额显示。

App仍有持仓股票的盈亏包含部分卖出影响，并不等于纯未实现盈亏；旧版保留的已平仓股票统计也不等于账户完整已实现收益。因此英文说明中的 `Holding P&L`、`Closed-position P&L` 保留本App范围限定，不机械替换为Yahoo的指标名或计算公式。

平仓记录使用 Closed positions，状态筛选为 Open / Closed。参照 [IBKR 对持仓状态和盈亏的区分](https://www.ibkrguides.com/releasenotes/archive/statements-and-reports-archive.htm)，结合本 App 的交易范围，Net proceeds 仅指最后一笔卖出净额，Position P&L 在平仓记录中指平仓盈亏（该次持仓周期），股息另列。详见[汇总范围与全部平仓](financial-terms.md#汇总范围与全部平仓)。

年度统计的 `analysisMonthly` 对应[月度图表](../lib/widgets/analysis/analysis_page.dart)和[年度收益汇总](../lib/utils/annual_income.dart)，供全部收益、股息、定期利息和股票收益四种筛选共用。年度筛选 `annualAll` 包含股票盈亏，使用「全部收益」。收益日历的 `incomeAll` 也使用「全部收益」，仅筛选日历内的股息与定期利息。股息贡献的 `incomeShare` 只按实际到账金额计算，使用「到账占比」。总览和年度统计共用 `analysisMonthly` 和 `incomeDetails`，简中为「月度收益」「收益明细」，英文为 Monthly earnings 和 Earnings details。31 种语言对照现有收入和盈亏用语，范围包括未实现盈亏，避免暗示已收到现金。

股票收益卡片的 `stockProfitShare` 沿用 `profitCumulative` 的盈亏术语，分母为同期间股票净盈亏。`stockTradeCount` 统计账本买卖记录，与股息到账笔数分开，见[年度统计口径](dividend-analysis.md)和[计算实现](../lib/utils/monthly_stock_income.dart)。

选中日线点时，`profitHistorySample` 指 App 旧版保存的历史估值，`profitCloseBackfilled` 说明按收盘价计价，沿用各语言 `profitChartSourceHelp` 和 `backfillHint` 的收盘价术语，参照[日线补算逻辑](../lib/services/stock_close_backfill.dart)。`profitChartBackfillHelp` 引用本语言菜单名，不将补算误写为覆盖已有记录。

分析页说明沿用现有各语言的收盘价、股息和利息用语。多项说明按段落编号，缺失数据提示优先。回测说明 `forecastErrorNote` 依据[平均绝对百分比误差的计算](../lib/utils/asset_forecast.dart)及[回测说明](forecast.md)，零实际值不参与百分比平均。

### 加密货币的地区用语

2026-12-26 核对 31 种语言。下表列出界面短名称、Pro 权益名称及实际查阅的目标语言用词。来源用于确认资产类别，账户名称和完整句子按 App 功能及当地语法编写。币安没有相应语言正文或返回英文时，另查当地机构或交易平台。未进行全部语言的母语者审校。

1. 导航和小组件使用同一短名称（`cryptoTitle`、`widgetCrypto`）。中英文、日文等分别沿用当地惯用词，避免把中文逐字翻译为数字形式的货币。
2. 账户指用户已连接的交易所账户。`proBenefitCrypto` 和 `proFeatures` 保持一致。`proReasonCrypto`、`proCryptoTitle`、`proCryptoDescription`、`proBenefitCryptoDetail` 和 `proHeroSubtitle` 按句子处理单复数、词形和语气。连接说明明确只读范围，避免暗示能下单。
3. `assetOverallAssetsHelp` 表示估值和分类，保留相应语言的资产类用语。英语标题用 Crypto，正文可用 cryptocurrency。法语可用 crypto 或 cryptomonnaie，不能把资产写作 cryptographie。葡语加密资产类别可写 criptoativos，账户用 contas de criptomoedas。阿拉伯语界面沿用商店文案的 العملات المشفرة，与来源的 العملات الرقمية 区分。
4. 加密算法、API 凭证保护和备份加密按安全语境翻译。现货、合约、带单、跟单和 Long / Short 沿用交易所定义。语言切换不改变存储键、交易对代码、币种符号或估值方式。

| 语言 | 导航与小组件 | Pro 权益 | 参考正文用词（按词形归纳） |
|---|---|---|---|
| 简中 | 加密货币 | 加密货币账户 | [币安 · 加密货币](https://www.binance.com/zh-CN/how-to-buy/all-coins) |
| 繁中 | 加密貨幣 | 加密貨幣帳戶 | [币安 · 加密貨幣](https://www.binance.com/zh-TC/how-to-buy/all-coins) |
| 英语 | Crypto | Crypto accounts | [币安 · cryptocurrency](https://www.binance.com/en/how-to-buy/all-coins) |
| 日语 | 暗号資産 | 暗号資産口座 | [币安日本 · 暗号資産](https://www.binance.com/ja) |
| 韩语 | 암호화폐 | 암호화폐 계정 | [Upbit · 암호화폐](https://static.upbit.com/guide/senior_goldenbell_textbook.pdf#page=48) |
| 法语 | Crypto | Comptes crypto | [币安 · cryptomonnaies](https://www.binance.com/fr/how-to-buy/all-coins) |
| 德语 | Krypto | Krypto-Konten | [币安 · Kryptowährungen](https://www.binance.com/de/how-to-buy/all-coins) |
| 西班牙语 | Cripto | Cuentas de criptomonedas | [币安 · criptomonedas](https://www.binance.com/es/how-to-buy/all-coins) |
| 巴西葡语 | Cripto | Contas de criptomoedas | [币安 · criptomoedas](https://www.binance.com/pt-BR/how-to-buy/all-coins) |
| 意大利语 | Cripto | Conti in criptovalute | [币安 · criptovalute](https://www.binance.com/it/how-to-buy/all-coins) |
| 俄语 | Крипто | Криптосчета | [币安 · криптовалюты](https://www.binance.com/ru/how-to-buy/all-coins) |
| 阿拉伯语 | عملات مشفرة | حسابات العملات المشفرة | [币安 · العملات الرقمية](https://www.binance.com/ar/how-to-buy/all-coins) |
| 印地语 | क्रिप्टो | क्रिप्टो खाते | [币安 · क्रिप्टो](https://www.binance.com/en-IN/blog/p2p/421499824684901839) |
| 印尼语 | Kripto | Akun kripto | [币安 · mata uang kripto](https://www.binance.com/id/how-to-buy/all-coins) |
| 越南语 | Tiền mã hóa | Tài khoản tiền mã hóa | [币安 · tiền mã hóa](https://www.binance.com/vi/how-to-buy/all-coins) |
| 泰语 | คริปโท | บัญชีคริปโท | [币安泰国 · คริปโท](https://www.binance.th/th/aboutus/security-%7C-2fa/bfdc74b69d83464b9831866b439e4423) |
| 土耳其语 | Kripto | Kripto para hesapları | [币安土耳其 · kripto para](https://www.binance.tr/tr/blog/UserGuideFAQ/44f777f63f1d42aca6685ba17d422304) |
| 荷兰语 | Crypto | Crypto-accounts | [荷兰税务局 · cryptovaluta](https://download.belastingdienst.nl/knw/assets/bestanden/Handout_voorjaarswebinar_2024.pdf#page=6) |
| 葡萄牙葡语 | Cripto | Contas de criptomoedas | [Coinbase · criptomoedas](https://www.coinbase.com/pt-pt) |
| 马来语 | Kripto | Akaun kripto | [马来西亚证券委员会 · mata wang kripto](https://www.sc.com.my/bm/sumber/siaran-akhbar-dan-pengumuman/siaran-akhbar/kenyataan-bersama-bnm-dan-sc-berkenaan-kekeliruan-dasar-terhadap-mata-wang-kripto) |
| 孟加拉语 | ক্রিপ্টো | ক্রিপ্টো অ্যাকাউন্ট | [币安 · ক্রিপ্টো](https://www.binance.com/en-IN/blog/p2p/421499824684903849) |
| 希伯来语 | קריפטו | חשבונות קריפטו | [以色列证券管理局 · מטבעות קריפטוגרפיים](https://www.new.isa.gov.il/images/Fittings/isa/asset_library_pic/al_lobby/al_lobby-637a14ea5b6d9/amir_a.pdf#page=10) |
| 瑞典语 | Krypto | Kryptokonton | [币安 · kryptovalutor](https://www.binance.com/sv/how-to-buy/all-coins) |
| 丹麦语 | Krypto | Kryptokonti | [丹麦税务局 · kryptovaluta](https://skat.dk/skole/investering/krypto) |
| 挪威博克马尔语 | Krypto | Kryptokontoer | [挪威税务局 · kryptovaluta](https://www.skatteetaten.no/rettskilder/type/handboker/skatte-abc/skatte-abc-2024-2025/v-13-virtuelle-eiendeler-/V-13.001/V-13.003/) |
| 芬兰语 | Krypto | Kryptotilit | [芬兰金融监管局 · kryptovarat](https://www.finanssivalvonta.fi/globalassets/fi/rahanpesun-estaminen/tilaisuuden-22.5.2024-esitys.pdf#page=5) |
| 波兰语 | Krypto | Konta kryptowalutowe | [币安 · kryptowaluty](https://www.binance.com/pl/how-to-buy/all-coins) |
| 乌克兰语 | Крипто | Крипторахунки | [币安 · криптовалюта](https://www.binance.com/uk-UA) |
| 罗马尼亚语 | Cripto | Conturi cripto | [Revolut 罗马尼亚 · criptomonede](https://help.revolut.com/ro-RO/help/wealth/cryptocurrencies/understanding-revolut-cryptocurrency/are-there-any-limits-on-crypto-exchanges/) |
| 捷克语 | Krypto | Kryptoúčty | [币安 · kryptoměny](https://www.binance.com/cs/how-to-buy/all-coins) |
| 希腊语 | Κρύπτο | Λογαριασμοί κρυπτονομισμάτων | [币安 · κρυπτονομίσματα](https://www.binance.com/el/how-to-buy/all-coins) |

维护时检查 App、原生小组件、官网、隐私政策、产品描述和 TestFlight 共享简介。同步原生文案后运行 `test/l10n_catalog_test.dart`、`scripts/test_native_l10n.py` 和 `scripts/test_release_notes.py`。已发布的版本日志和核验记录保留原文。

### 收益来源筛选

年度统计的 `incomeStock` 参考各语言已有的 `profitCumulative` 与股票页面术语，按[月度股票收益](../lib/utils/monthly_stock_income.dart)取两个收盘值之差。英文采用 Stock P&L，包含亏损。`annualTotal` 表示包含股票盈亏的年度合计，区别于实际到账。

收益日历、待核对收益和年度统计共用 `incomeDividends`。日历涵盖已登记和预计的股息，年度统计汇总已登记的税后股息。筛选名表达股息带来的收入，不限定税前税后，也不表示股息率或股价涨跌。收益日历、待核对筛选和年度统计统一使用 `incomeTermInterest`，范围为利息，不含本金。简繁中文按本次产品命名要求使用「股息分红／股息分紅」。下表的原始用语保留为语义参考。资产页原有的 `depositIncome` 仍表示定期收益功能。

新增分析文案沿用下表的股息用语及各语言已有的 `incomeNetDividends`、`depositRollover`、`fieldPrincipal` 和 `incomeYoY`。每股净派息指登记的税后到账额除以派息股数，`scenarioGap` 的参数为百分点差，非收益率。新增译文已按字段校对，尚未经全部语言的母语者确认。

年度统计的「同比变化来源」和详情共用金额标签。按[同期比较计算](../lib/utils/income_comparison.dart)核对 31 种语言已有的 `incomeShares`、`incomeUnit` 和 `incomeTermInterest` 文案，前两项明确表示对税后股息金额的影响。简中按产品命名使用「持股数量变化影响」「每股派息变化影响」。利息差额单独使用 `incomeInterestChange`，筛选项和月度图例仍用 `incomeTermInterest`。金融术语沿用各语言原有用词和下表依据。

股息记录的 31 种语言逐项对照同语言的 `dividendOverviewTitle`、`analysisHoldings`、`tabStock`、`incomeNetDividends` 和 `incomeUnit`。新增标题、股票数、持仓分析链接及每股税后股息标签沿用这些用词和下表依据。[逐笔记录](../lib/widgets/dividend/dividend_record_list.dart)按股数和税率计算税后总额与每股税后股息，填写的实际税后到账额另起一行显示；日期使用当前语言的年月日格式，股数使用原有复数规则。

下表记录各语言中表示股息收益的用语依据。结合原有 `incomeAll`、`incomeNetDividends` 和定期利息文案，按当地用法选择短语或复合词。资料中的税务和会计规则不用于应用计算。

| 语言代码 | 筛选名称 | 目标语言来源 |
| --- | --- | --- |
| `ar` | دخل توزيعات الأرباح | [沙特交易所披露的基金财报](https://www.saudiexchange.sa/Resources/fsPdf/16410_324_2026-03-30_17-50-00_ar.pdf#page=31) |
| `bn` | লভ্যাংশ আয় | [孟加拉国央行](https://www.bb.org.bd/aboutus/regulationguideline/act/bank_comp_act1991_2013.pdf#page=129) |
| `cs` | Příjmy z dividend | [捷克税务局](https://financnisprava.gov.cz/cs/dane/dane/dan-z-prijmu/dotazy-a-odpovedi/dan-z-prijmu-fyzickych-osob/aktualne-k-dani-z-prijmu-fyzickych-osob-2025) |
| `da` | Udbytteindtægter | [丹麦税务局](https://info.skat.dk/data.aspx?oid=1977348) |
| `de` | Dividendenerträge | [德国储蓄银行](https://www.sparkasse.de/pk/ratgeber/finanzplanung/investieren/in-wertpapiere-investieren/aktienstrategien.html) |
| `el` | Έσοδα από μερίσματα | [Alpha Bank](https://www.alpha.gr/-/media/AlphaGr/Files/Group/Apotelesmata/2025-FY/Alpha-Group-31122025GR.pdf#page=315) |
| `en` | Dividend income | [Charles Schwab](https://www.schwab.com/learn/story/strategic-role-dividend-paying-stocks) |
| `es` | Ingresos por dividendos | [BBVA](https://accionistaseinversores.bbva.com/glosario/) |
| `fi` | Osinkotulot | [芬兰税务局](https://www.vero.fi/contentassets/b64a4e9b20df4f4ebe2f348f51347e23/6163v20_ws.pdf#page=2) |
| `fr` | Revenus de dividendes | [宏利投资管理](https://www.manulifeim.com/content/dam/mim-ca/viewpoints/pdf-fr/Solutions-Final_Transcript-Understanding_Investment_Income_Fr_AODA.pdf#page=2) |
| `he` | הכנסה מדיבידנד | [以色列税务局](https://www.gov.il/BlobFolder/generalpage/income-tax-guide-knowyourright/he/Guides_IncomeTax_da-2025.pdf#page=40) |
| `hi` | लाभांश आय | [印度所得税局](https://www.incometax.gov.in/iec/foportal/sites/default/files/2022-04/Refer%20Notification%202.pdf#page=11) |
| `id` | Pendapatan dividen | [印尼证券交易所披露的公司财报](https://www.idx.co.id/StaticData/NewsAndAnnouncement/ANNOUNCEMENTSTOCK/From_EREP/202611/20261105152615-64918-0/KREN%200926.pdf#page=136) |
| `it` | Reddito da dividendi | [摩根资产管理](https://am.jpmorgan.com/it/it/asset-management/adv/products/jpm-eur-ultra-short-income-active-ucits-etf-eur-dist-ie00bl0bmx65) |
| `ja` | 配当収入 | [乐天证券](https://www.rakuten-sec.co.jp/web/fund/think/recommend/answer03.html)、[Yahoo! 财经日本](https://finance.yahoo.co.jp/feature/promotion/shinkin_central_bank) |
| `ko` | 배당소득 | [韩国国税厅](https://taxlaw.nts.go.kr/qt/USEQTA002P.do?ntstDcmId=200000000000018972) |
| `ms` | Pendapatan dividen | [马来西亚内陆税收局](https://www.hasil.gov.my/media/cfmmufs5/notapenerangan_be2025_1.pdf#page=5) |
| `nb` | Utbytteinntekter | [挪威税务局](https://www.skatteetaten.no/rettskilder/type/uttalelser/domskommentarer/hoyesteretts-dom-av-6.-mars-2014-aban-international-norway-as--skattedirektoratets-domskommentar/) |
| `nl` | Dividendinkomsten | [DEGIRO](https://www.degiro.nl/helpdesk/belasting/bronbelasting/welk-wettelijk-bronbelastingtarief-van-toepassing-op-de-dividendinkomsten) |
| `pl` | Dochody z dywidend | [ING 银行](https://www.ing.pl/indywidualni/inwestycje-i-oszczednosci/nauka-inwestowania/inwestor-zaawansowany/dywidendy) |
| `pt_BR` | Renda de dividendos | [InfoMoney](https://www.infomoney.com.br/onde-investir/analistas-recomendam-7-acoes-para-ganhar-renda-de-dividendos/) |
| `pt_PT` | Rendimentos de dividendos | [欧盟法规葡萄牙语版](https://eur-lex.europa.eu/legal-content/PT/TXT/PDF/?uri=CELEX%3A02013R0575-20250101#page=453) |
| `ro` | Venituri din dividende | [罗马尼亚税务局](https://static.anaf.ro/static/10/Anaf/legislatie/OPANAF_154_2024.pdf#page=2) |
| `ru` | Доход от дивидендов | [T 银行](https://www.tbank.ru/invest/shelves/supersquare/1693be85-37d4-4885-af20-feceb18a746e/) |
| `sv` | Utdelningsinkomster | [瑞典税务局](https://www4.skatteverket.se/rattsligvagledning/edition/2026.14/339245.html) |
| `th` | รายได้จากเงินปันผล | [汇商银行](https://www.scb.co.th/th/personal-banking/stories/grow-your-wealth/filing-tips-dividends-and-tax-credits.html) |
| `tr` | Temettü geliri | [Garanti BBVA](https://www.garantibbva.com.tr/content/dam/public-website/pdf/yatirim/vergilendirme/mk-vergilendirme-2026.pdf#page=36) |
| `uk` | Дохід від дивідендів | [乌克兰央行](https://bank.gov.ua/admin_uploads/article/OperRisk_FinClub_29.08.pdf?v=6#page=8) |
| `vi` | Thu nhập từ cổ tức | [TPBank](https://tpb.vn/wps/wcm/connect/3b271427-af6d-4927-85f5-b1f138cf2692/BCTN%2B2024%2BVIEW%2B17-4-2025%2BWEB.pdf?CACHEID=ROOTWORKSPACE-3b271427-af6d-4927-85f5-b1f138cf2692-pqw4yMx&CONVERT_TO=url&MOD=AJPERES#page=39) |
| `zh` | 股息收益 | [工银红利混合投资目标](https://fundf10.eastmoney.com/jbgk_481006.html) |
| `zh_Hant` | 股息收益 | [摩根资产管理](https://am.jpmorgan.com/hk/zh/asset-management/adv/products/jpm-emerging-markets-dividend-a-mth-hkd-lu0862451670) |

### 股票数量单位

持仓列表、交易记录和持仓校正中的独立股数共用 `CurrencyUtil.formatStockShares`。中文、日文和韩文的量词紧随数字，其他语言在数字和单位之间留一个空格。英文显示 `1 share`、`100 shares` 和 `0.5 shares`。交易方向符号跟随数字，在从右向左的界面中两者保持从左到右显示。单价乘股数的算式和输入框保留纯数字。

下表记录 31 种语言中股票数量用词的参考原文。词形按[Unicode CLDR 基数规则](https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html)和显示精度处理，例如俄语的 `1 акция`、`2 акции` 和 `5 акций`。布局与词形测试见 `test/stock_share_count_test.dart`。本次核对未经过母语者审校。

| 语言代码 | 参考用词 | 目标语言来源 |
| --- | --- | --- |
| `ar` | 3 أسهم | [沙特交易所](https://www.saudiexchange.sa/wps/wcm/connect/a2adda1f-e88d-4a5b-97c6-452f398860e0/Saudi%2BExchange%2BStatistical%2BReport%2B1st%2BQuarter%2B2026.pdf?MOD=AJPERES#page=6) |
| `bn` | শেয়ার | [孟加拉国证券交易委员会](https://sec.gov.bd/storage/publications/bangla/publication_bangla_20260723171621_EQWRZO7UBwE5fLFkImB5uXlC.pdf#page=67) |
| `cs` | akcií | [布拉格证券交易所](https://www.pse.cz/userfiles/related_documents/cs/START-Nastaveni-lotu.pdf#page=1) |
| `da` | aktier | [Nordnet 丹麦](https://files.nordnet.dk/pdf/da-DK/risk.pdf#page=2) |
| `de` | Aktie | [德意志交易所](https://live.deutsche-boerse.com/wissen/wertpapiere/aktien) |
| `el` | μετοχές | [Eurobank](https://www.eurobank.gr/el/retail/proionta-upiresies/proionta/ependuseis/xrimatistiriakes-sunallages/ilektroniki-platforma-eurobanktrader) |
| `en` | 1 share | [Fidelity](https://www.fidelity.com/bin-public/060_www_fidelity_com/documents/WLP_User_Guide.pdf#page=306) |
| `es` | acción | [西班牙证券市场委员会](https://www.bolsasymercados.es/bme-exchange/docs/docsSubidos/Para-inversores/Guias-del-inversor/CNMV-Como-invertir-en-Bolsa.pdf#page=7) |
| `fi` | osaketta | [Nordnet 芬兰](https://www.nordnet.fi/faq/kaupankaynti-ja-arvopaperit/toimeksiannot/kuinka-stop-loss-toimeksiantoja-kaytetaan) |
| `fr` | action | [Boursorama](https://www.boursorama.com/patrimoine/fiches-pratiques/comment-acheter-sa-premiere-action-en-bourse-852a28bc784024eae05715bd62cb55e4) |
| `he` | מניות | [特拉维夫证券交易所](https://www.tase.co.il/he/content/knowledge_center/securities_derivatives) |
| `hi` | शेयर | [印度证券交易委员会](https://investor.sebi.gov.in/pdf/reference-material/languages/hindi/homemakerhindi.pdf#page=12) |
| `id` | 100 Saham | [印度尼西亚证券交易所](https://www.idx.co.id/id/produk/derivatif/) |
| `it` | azione | [意大利证券交易所](https://www.borsaitaliana.it/borsa/glossario/azioni.html) |
| `ja` | 100株 | [乐天证券](https://www.rakuten-sec.co.jp/web/domestic/special/beginner/stock03.html) |
| `ko` | 1주 | [三星证券](https://www.samsungpop.com/contents/poptrading/help/2401.html) |
| `ms` | 100 saham | [马来西亚交易所](https://www.bursamalaysia.com/sites/5d809dcf39fba22790cad230/assets/67e0a01fcd34aab230a6217f/250321_Bursa_SSF_Booklet.pdf#page=4) |
| `nb` | aksje | [Nordnet 挪威](https://www.nordnet.no/tjenester/kontoer/aksje-og-fondskonto) |
| `nl` | aandeel | [DEGIRO](https://www.degiro.nl/zelf-beleggen/aandelen-kopen) |
| `pl` | akcje | [ING 波兰](https://www.ing.pl/wiem/inwestowanie/instrumenty-finansowe-na-gieldzie) |
| `pt_BR` | ação | [巴西交易所 B3](https://www.b3.com.br/pt/para-voce/tipos-de-investimentos/renda-variavel/acoes) |
| `pt_PT` | ações | [葡萄牙证券市场委员会](https://investidor.cmvm.pt/PInvestidor/SimuladorAcaoMS) |
| `ro` | de acțiuni | [布加勒斯特证券交易所](https://m.bvb.ro/info/Rapoarte/Ghiduri/Ghid%20Fluent%20in%20Finante%202017.pdf#page=7) |
| `ru` | Акция | [莫斯科交易所](https://school.moex.com/articles/chto-takoe-aktsii-i-kak-oni-rabotayut%3A-ob%22yasnyaem-s-nulya) |
| `sv` | aktie | [Nordnet 瑞典](https://www.nordnet.se/aktier) |
| `th` | 100 หุ้น | [泰国证券交易所](https://elearning.set.or.th/SETGroup/glossary/odd-lot?lang=th) |
| `tr` | 100 adet hisse | [Garanti BBVA Yatırım](https://www.garantibbvayatirim.com.tr/blog/finansal-okuryazarlik/hisse-bolunmesi-stock-split-ne-demek-orneklerle-acikliyoruz) |
| `uk` | акції | [乌克兰国家银行](https://events.bank.gov.ua/gmw2021/src/files/Financial_Literacy_Textbook_Aug2019.pdf#page=149) |
| `vi` | 90 cổ phiếu | [胡志明市证券交易所公告](https://staticfile.hsx.vn/Uploads/UploadDocuments/2518536/20261202%20-%20BID%20-%20TB%20ngay%20DKCC%20vv%20phat%20hanh%20co%20phieu%20de%20tra%20co%20tuc.pdf#page=1) |
| `zh_Hant` | 1股 | [台湾证券交易所](https://www.twse.com.tw/zh/products/system/trading.html) |
| `zh` | 100股 | [上海证券交易所](https://www.sse.com.cn/lawandrules/sselawsrules2025/stocks/exchange/c/c_20260424_10816482.shtml) |

### 股票派息提醒的股权登记日

2026-12-18 核对了下表各语言的派息说明、交易所日程或公司公告。表中术语对应股东名册确定派息资格的日期。股票提醒只有在派息日、除息日、公告日均缺失时，才用 `analysisRecordDate` 标注来源明示的 `recordDate`，不能据此推算除息或到账。日期按 App 语言显示。详情的 `analysisViewSource` 表示查看数据提供方的页面，避免将英文 “Open source” 误读为开源软件。

| 语言 | 股权登记日 | 用语依据 |
| --- | --- | --- |
| `ar` | تاريخ الاستحقاق | [saudiexchange.sa](https://www.saudiexchange.sa/Resources/fsPdf/444_0_2026-03-31_16-19-07_Ar.pdf#page=69) |
| `bn` | রেকর্ড তারিখ | [dse.com.bd](https://www.dse.com.bd/bn/corporate-actions) |
| `cs` | Rozhodný den | [fio.cz](https://www.fio.cz/zpravodajstvi/odborne-clanky/212322-dividendovy-expres-jak-ziskat-dividendu-jak-casto-je-vyplacena) |
| `da` | Registreringsdato | [nordea.com](https://www.nordea.com/da/investorer) |
| `de` | Nachweisstichtag | [wienerborse.at](https://www.wienerborse.at/wissen/finanzinstrumente/aktien/dividendenberechtigt/) |
| `el` | Ημερομηνία καταγραφής | [degiro.gr](https://www.degiro.gr/helpdesk/platforma-synallagon/hartofylakio-moy/pos-mporo-na-tyho-mias-eperhomenis-pliromis-merismatos) |
| `en` | Record date | [investor.gov](https://www.investor.gov/introduction-investing/investing-basics/glossary/ex-dividend-dates-when-are-you-entitled-stock-and) |
| `es` | Fecha de registro | [r4.com](https://www.r4.com/centro-de-ayuda/articulo/como-funciona-el-cobro-de-dividendos) |
| `fi` | Täsmäytyspäivä | [nordnet.fi](https://www.nordnet.fi/faq/yhtiotapahtumat-ja-osingot/osingot/osingonmaksut-kenella-on-oikeus-osinkoon) |
| `fr` | Date d’enregistrement | [pernod-ricard.com](https://www.pernod-ricard.com/sites/default/files/inline-files/Q%26A%20-%20dividende%20en%20actions1.pdf#page=2) |
| `he` | היום הקובע | [mayafiles.tase.co.il](https://mayafiles.tase.co.il/reports/1623001-1624000/E1623472.pdf#page=1) |
| `hi` | रिकॉर्ड तिथि | [idbi.bank.in](https://www.idbi.bank.in/hindi/pdf/Tax-on-Dividend-Payouts.pdf#page=1) |
| `id` | Tanggal pencatatan | [bankbba.co.id](https://www.bankbba.co.id/bumiarta/id/kebijakandividen) |
| `it` | Data di registrazione | [help.mintos.com](https://help.mintos.com/hc/it/articles/51723311300113-Come-funzionano-i-dividendi-delle-azioni) |
| `ja` | 権利確定日 | [faq.mizuho-sc.com](https://faq.mizuho-sc.com/faq/show/5047?site_domain=default) |
| `ko` | 배당기준일 | [ktb.co.kr](https://www.ktb.co.kr/customer/task/bizDividend.jsp) |
| `ms` | Tarikh rekod | [ifcmarkets.my](https://www.ifcmarkets.my/trading-instruments/stock-dividends/lloy) |
| `nb` | Registreringsdato | [aksje.net](https://aksje.net/articles/utbytteaksjer-oslo-bors) |
| `nl` | Registratiedatum | [brokers.nl](https://brokers.nl/kennisbank/dividend/) |
| `pl` | Dzień dywidendy | [aliorbank.pl](https://www.aliorbank.pl/dodatkowe-informacje/relacje-inwestorskie/dywidenda.html) |
| `pt_br` | Data de registro | [borainvestir.b3.com.br](https://borainvestir.b3.com.br/tipos-de-investimentos/saiba-tudo-sobre-dividendos-como-receber-esse-dinheiro/) |
| `pt_pt` | Data de registo | [santander.pt](https://www.santander.pt/investimentos/bolsas-e-mercados/curso-mercados-financeiros) |
| `ro` | Data de înregistrare | [bvb.ro](https://bvb.ro/info/Raportari/APP/APP_20230411104312_Raport-Anual-2022-APP-ANEXE.pdf#page=16) |
| `ru` | Дата закрытия реестра | [fs.moex.com](https://fs.moex.com/f/23697/prezentacija-dividendnaja-popravka-i-fanding-v-v.pdf#page=7) |
| `sv` | Avstämningsdag | [nordea.se](https://www.nordea.se/privat/produkter/spara-investera/aktier/aktieutdelning.html) |
| `th` | วันกำหนดรายชื่อผู้ถือหุ้น | [scb.co.th](https://www.scb.co.th/th/personal-banking/stories/grow-your-wealth/what-is-dividend) |
| `tr` | Kayıt tarihi | [getmidas.com](https://www.getmidas.com/midas-akademi/temettu-nedir/) |
| `uk` | Дата фіксації реєстру | [brokerchooser.com](https://brokerchooser.com/uk/education/stocks/dividend-stocks-in-italy) |
| `vi` | Ngày đăng ký cuối cùng | [vsdc.vn](https://vsdc.vn/vi/ad/201621) |
| `zh` | 股权登记日 | [big5.sse.com.cn](https://big5.sse.com.cn/site/cht/www.sse.com.cn/disclosure/listedinfo/announcement/c/new/2026-11-20/600663_20261120_6MNZ.pdf#page=2) |
| `zh_hant` | 股權登記日 | [hk.usmartglobal.com](https://hk.usmartglobal.com/zh-cn/helpframe/103/detail/10217) |

### 派息金额与日期提示

2026-12-18 对照 [31 种语言目录](../lib/l10n/)中的 `analysisDeclaredDate`、`analysisSourceAmount` 和 `incomeReview`，按[派息详情](../lib/widgets/dividend/dividend_announcement_sheet.dart)和[校正表单](../lib/widgets/dividend/dividend_estimate_sheet.dart)区分提示。沿用各语言已有的公告日与金额术语。缺失公告日使用 `analysisNoDeclaredDate`，参考金额使用 `analysisReferenceOnly` 和「≈」。派息详情用 `analysisReferenceHelp` 说明参考金额不计入预计收益，登记时会预填每股单价。表单用 `entryDividendReferenceHint` 提醒核对实际金额。多个待核对金额使用 `analysisAmountReview`。`analysisTapToFill` 只表示填入表单，不能译作确认到账或保存。

2026-12-19 收益日历已登记到账卡片与年度统计收益明细共用 `analysisAfterTaxReceived`，表示已实际到账的税后金额，简中为「税后到账」、繁中为「稅後到帳」、英文为 After-tax received，沿用各语言 `analysisAfterTax` 的税后用语并搭配已到账表达。31 种语言均已补齐，尚未经母语者审校。

31 种语言为来源缺项提供完整句子，分别对应除息日 `exDate`、派息日 `paymentDate`、公告日 `declaredDate`、每股金额、校正前的来源金额和 `currency`，避免在所有语言中拼接同一组前后缀。简中沿用「暂无××数据」。本地估算不使用来源缺项提示。

2026-12-18 核对日期字段及上述文案时，以下语言的旧标签存在将除息误解为「过去的股息」、混用付款日或译为结算日的情况。对应来源如下。

| 语言 | 字段用语及依据 |
| --- | --- |
| 阿拉伯语、孟加拉语、印地语 | 除息日分别采用 [Boursa Kuwait 的 تداول السهم دون استحقاق](https://www.boursakuwait.com.kw/ar/securities/company-information/corporate-actions/)、[MTrading 的 এক্স-ডিভিডেন্ড তারিখ](https://mtrading.com/bn/education/articles/forex-basics/what-is-a-dividend-stock-and-how-does-it-work) 和 [Angel One 的 एक्स-डिविडेंड](https://www.angelone.in/news/hindi/market-updates/ajanta-pharma-power-grid-route-mobile-among-6-stocks-going-ex-dividend-today-november-10-2025)，强调从这一天起交易不带本次股息权利。 |
| 芬兰语、波兰语 | [Nordnet 的 Osingon irtoamispäivä](https://www.nordnet.fi/faq/yhtiotapahtumat-ja-osingot/osingot/osingonmaksut-kenella-on-oikeus-osinkoon) 和 [XTB 的 Data odcięcia dywidendy](https://www.xtb.com/pl/edukacja/dywidenda) 均指除息日，波兰语[派息日使用 Data wypłaty](https://www.xtb.com/pl/centrum-pomocy/instrumenty/gdzie-mozna-sprawdzic-date-wyplaty-dywidendy)。 |
| 泰语、土耳其语 | [泰国交易所](https://www.set.or.th/th/about/mediacenter/set-fact-check/article/789-xd)用 วันขึ้น XD 指除息日，区别于实际派息。[KAP 公告](https://www.kap.org.tr/tr/Bildirim/1701640)将 Kâr payı hak kullanım tarihi 和 Ödeme tarihi 分列。 |
| 韩语 | [韩国交易所披露](https://kind.krx.co.kr/external/2026/10/23/000653/20261013000618/61500.htm)的 배당금지급 예정일자 指股息支付时间，派息日标签采用 배당금 지급일。 |

### 派息登记

选股弹窗、新增表单与平仓补记入口共用 `dividendAddTitle`。中文按「添加派息记录」「保存记录」「已添加派息记录」区分操作、按钮和结果。已有记录仍使用 `dividendEditTitle`。预填公告只提供初始值，保存后才有实收记录。

2026-12-18 对照 31 种语言的 `dividendRecords`、`dividendEditTitle`、`dividendTitle` 和 `btnSave`，沿用各语言现有股息名词，按当地表达选择「记录」或「添加记录」的动词。参考上表各语言股息用语以及 [IBKR 股息报表](https://www.ibkrguides.com/reportingreference/reportguide/dividends.htm)中按派付日、币种与每股金额列示的款项。这里表示用户保存一笔到账记录，不会发起付款。

### 股票页持仓股息

`assetTotalDividends` 和 `assetTotalDividendsHelp` 使用上表的各语言股息术语，逐项对照 `incomeNetDividends`、`assetTotalProfit` 与原有股息占比说明。三列汇总采用短标题，例如「持仓股息」「持倉股息」和 Dividends。详情说明范围为当前持仓周期内已到账的税后股息，并解释清仓后重新累计以及占当前市值的比例。这里采用[应用的计算口径](financial-terms.md)，与近 12 个月股息率分开。

### 股票交易记录

股票卡片的「记录」菜单使用「交易记录／交易記錄」，与英文 `recordsOpTab` 的 Trade records 对应。该列表包含[买卖与持仓校正](form-save-and-record-permissions.md)，派息另列。空状态、平仓详情和同步恢复沿用同一名称。钱包页继续使用独立的 `activityTitle`「变更记录／變更紀錄」，英文为 Change history。

2026-12-17 核对了 [IBKR 交易报表](https://www.ibkrguides.com/reportingreference/reportguide/trades.htm)中开仓与平仓交易的区别，以及 [IBKR 股息报表](https://www.ibkrguides.com/reportingreference/reportguide/dividends.htm)按派付日列示股息的方式。31 种语言的交易说明沿用[交易动作](../lib/config/stock_config.dart)中开仓、加仓、减仓、平仓和持仓校正的含义。派息删除提示复用 `analysisTitle` 指向[分析页](../lib/widgets/analysis/analysis_page.dart)，列表与确认框共用 `recordsDivDeleteImpact`。滑动方向跟随 `DismissDirection.endToStart`，阿拉伯语和希伯来语向右，其余语言向左。

2026-12-17 复核了股票记录菜单、派息列表和同步恢复页共用的 `dividendRecords`。根据 [Yahoo Finance 投资组合说明](https://help.yahoo.com/kb/finance-for-web/overview-enhanced-portfolio-yahoo-finance-sln36784.html)和应用中逐笔登记的含义，标题沿用各语言 `dividendRecordCount` 的名词，采用适合独立标题的复数形式。芬兰语用 `Osinkokirjaukset`（[Nordnet 芬兰的股息及账户流水](https://www.nordnet.fi/palvelut/verotus-ja-raportit)），捷克语用 `Dividendové záznamy`（[XTB 捷克的派息历史](https://www.xtb.com/cz/help-center/obchodni-platformy-6/historie-pozic-a-hotovostnich-operaci-web-i-mobilni-aplikace)），瑞典语用 `Utdelningsposter`（[Nordnet 瑞典的股息说明](https://www.nordnet.se/blogg/sa-tar-du-del-av-borsens-guldregn-2)和[交易明细](https://www.nordnet.se/faq/allman-kontohantering/kontoinstaellningar/har-ser-du-dina-transaktioner)）。

### 股票删除提示

删除范围以[持仓与平仓记录](dividend-analysis.md)为准。31 种语言的 `deleteConfirmContent` 沿用 `closedDelete` 和 `closeArchiveHint` 的持仓术语，只说明删除不可恢复、记录不再计入分析。仅删除有派息的平仓记录时，通过 `stockDeleteImpact` 列出受影响的分析页面。`stockDeleteKeepHistory` 引用菜单的 `opReducePosition` 和交易表单的 `entrySellAll`，便于用户找到保留记录的操作。平仓记录使用与详情页一致的本地时间格式。中文与繁体中文的 `deleteConfirmContent`、`closedDelete` 和 `stockDeleteKeepHistory` 用 `\n` 标出适合断句的换行位置，界面按可用宽度决定是否换行：窄屏在断句处换行，宽屏能放下时合并为一行，避免短句被拆成孤字。

### 设置页说明

交易手续费和 iCloud 同步的说明在 31 种语言中都放在设置标题下。`feeSummary` 简述按成交金额比例或每笔固定金额计算的两种方式，沿用[原有费率术语](implementation-checks/2026-12-11-i18n-audit.md)和[交易表单的预填逻辑](../lib/widgets/stock/trade_entry_sheet.dart)。

`syncScope` 说明隐私设置和到期提醒偏好仅保存在本机；交易所连接与凭证由系统 iCloud 钥匙串独立同步，不受 App 资产同步开关控制。31 种语言的普通/带单连接说明及移除确认同步说明系统钥匙串开关、同一 Apple 账户和跨设备移除，金融权限及估值措辞保持原样。到期日及存款记录仍属于[同步范围](sync-storage.md)。长文案可以换行，开关独立操作。

### Pro 试用与续费说明

`proFreeTrialMonth`、`proStartTrial`、`proTrialBilling`、`proRenewsAt` 和 `proAccessUntil` 覆盖 31 种语言。月付仅在 Apple 同时返回免费一个月的介绍试用和当前账户资格时使用试用文案；试用后的当地月费直接使用 StoreKit 返回的价格字符串，不自行换算或写死美元金额。下一次续费和有效期的日期时间按 App 语言排版并转为本地时区。

产品描述的 Pro 条目同样说明一个月试用、后续按当地月费自动续订和 Apple 资格限制，保留其他功能与隐私/EULA 链接。关键词继续描述产品用途，不增加优惠或限免用语。仓库文案更新不自动覆盖 App Store Connect 的共享描述；发布时按授权同步并回读。

试用和续费场景见[内购测试指南](pro-testing.md)。31 种语言的手机、iPad 布局自动检查不替代母语者审校；真实 Apple 账户的付款与续费单独验收。

## 平台语言映射

2.3.0 期间完成了 [33 种语言文案质量复核](implementation-checks/2.3.0-language-review.md)，统一「本次派息股数」语义，修正股数误译、手续费术语及更新说明表达。该记录区分 AI 复核与母语者人工审校，后者尚无验收记录。

下表是准备文案时的 App Store locale 参考，不代表后台已建立该语言，也不保证 TestFlight 接受相同代码。发布时分别确认 App Store 与 TestFlight 的可用语言、保存结果及回退，并按构建记录实际状态。

Apple 的[可本地化语言列表](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)列有 Bangla，未列 Filipino 和 Persian 的专属语言。构建 66 后移除菲律宾语和波斯语的界面、原生资源、产品文案与测试说明。旧设置、备份或系统语言指定这些语言时，App 回退到英文。小组件遇到旧快照中的未知语言时先按系统语言选择，系统语言不受支持时回退到英文。元数据最终展示受已配置语言、主语言、用户设备和商店地区影响，见 [Apple 本地化说明](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information)。平台支持范围会变化，发布时重新核对。

| App 代码 | 语言名称 | App Store 参考 locale | 本地产品描述 |
| --- | --- | --- | --- |
| `zh` | 简体中文 | `zh-Hans` | [文案](../release-copy/app_store/zh.txt) |
| `zh_Hant` | 繁體中文 | `zh-Hant` | [文案](../release-copy/app_store/zh_Hant.txt) |
| `en` | English | `en-US`、`en-GB` | [文案](../release-copy/app_store/en.txt) |
| `ja` | 日本語 | `ja` | [文案](../release-copy/app_store/ja.txt) |
| `ko` | 한국어 | `ko` | [文案](../release-copy/app_store/ko.txt) |
| `fr` | Français | `fr-FR` | [文案](../release-copy/app_store/fr.txt) |
| `de` | Deutsch | `de-DE` | [文案](../release-copy/app_store/de.txt) |
| `es` | Español | `es-ES` | [文案](../release-copy/app_store/es.txt) |
| `pt_BR` | Português (Brasil) | `pt-BR` | [文案](../release-copy/app_store/pt_BR.txt) |
| `it` | Italiano | `it` | [文案](../release-copy/app_store/it.txt) |
| `ru` | Русский | `ru` | [文案](../release-copy/app_store/ru.txt) |
| `ar` | العربية | `ar-SA` | [文案](../release-copy/app_store/ar.txt) |
| `hi` | हिन्दी | `hi` | [文案](../release-copy/app_store/hi.txt) |
| `id` | Bahasa Indonesia | `id` | [文案](../release-copy/app_store/id.txt) |
| `vi` | Tiếng Việt | `vi` | [文案](../release-copy/app_store/vi.txt) |
| `th` | ไทย | `th` | [文案](../release-copy/app_store/th.txt) |
| `tr` | Türkçe | `tr` | [文案](../release-copy/app_store/tr.txt) |
| `nl` | Nederlands | `nl-NL` | [文案](../release-copy/app_store/nl.txt) |
| `pl` | Polski | `pl` | [文案](../release-copy/app_store/pl.txt) |
| `pt_PT` | Português (Portugal) | `pt-PT` | [文案](../release-copy/app_store/pt_PT.txt) |
| `uk` | Українська | `uk` | [文案](../release-copy/app_store/uk.txt) |
| `ms` | Bahasa Melayu | `ms` | [文案](../release-copy/app_store/ms.txt) |
| `bn` | বাংলা | `bn-BD` | [文案](../release-copy/app_store/bn.txt) |
| `he` | עברית | `he` | [文案](../release-copy/app_store/he.txt) |
| `sv` | Svenska | `sv` | [文案](../release-copy/app_store/sv.txt) |
| `da` | Dansk | `da` | [文案](../release-copy/app_store/da.txt) |
| `nb` | Norsk bokmål | `no` | [文案](../release-copy/app_store/nb.txt) |
| `fi` | Suomi | `fi` | [文案](../release-copy/app_store/fi.txt) |
| `cs` | Čeština | `cs` | [文案](../release-copy/app_store/cs.txt) |
| `ro` | Română | `ro` | [文案](../release-copy/app_store/ro.txt) |
| `el` | Ελληνικά | `el` | [文案](../release-copy/app_store/el.txt) |

实际平台覆盖、后台状态及回退结果按 [逐次发布记录](release-checks/index.md) 查阅，不以历史成功代替本次回读。

## 股票名称

股票名称属于数据内容，不放进界面翻译表，也不机器翻译。搜索先显示东方财富原名。简体中文始终显示原名，搜索、添加持仓和刷新行情均不发起英文名请求。其他界面语言（包括繁体）优先显示已核对的英文名，缺失时保留原名。股票搜索和智能体选股优先显示已缓存的英文名。含汉字的名称等待核对时显示「…」，代码和市场立即可见。未映射或核对失败时保留原名。股票搜索列表只为当前筛选结果中可见的行补取英文名，滚动后继续查询新显示的行。旧搜索不能覆盖新结果。

AI 投研的「个股影响」与关联股票优先采用持仓页名称，其次按市场和代码匹配内置公司名。历史报告也跟随 App 语言切换，未命中时使用报告保存的名称、英文别名或本机已核对的英文名缓存。查看报告不联网补名，不改写生成时的股票资料。

从简体中文切换到其他语言时，持仓页在后台补齐并保存缺失的英文名。跟随系统时按实际界面语言处理。切回简体中文后保留已有英文名，停止发起排队中的查询、后续批次及备用交易所请求。已发出的请求可能仍会完成。

英文名取自 Yahoo Finance 免登录搜索接口，优先使用英文长名，缺失时使用英文短名。必须同时匹配证券代码、交易所及股票/ETF类型，不采用模糊结果第一项。支持映射美股、港股、沪深A股、日股、韩股、英股及场外股票。京A、境内基金/债券/指数/三板等未映射品种保留原名。身份校验不代表发行人官方名称核验或完整覆盖。

搜索、添加和旧持仓刷新共用英文名请求队列。同一证券的并发查询合并，最多同时请求2次，任意连续1秒最多发起3次，韩股备用交易所查询也计数。内存缓存最多512项，成功保存24小时，空结果及普通失败保存15分钟。收到 HTTP 429 后，按 `Retry-After` 指定的秒数或日期暂停英文名请求，缺失或无效时暂停15分钟。排队和冷却期间跳过的请求立即回退到原名，不另加失败缓存。已缓存的英文名仍可使用，主搜索和行情请求不受该冷却限制。

新增持仓保存原始 `companyName` 与可选 `englishName`，搜索、确认、卡片、记录和分析按当前语言显示。备份及 iCloud 沿用现有序列化格式。需要英文名的语言在添加持仓和刷新行情时并行查询缺失的英文名，跳过已有英文名和自定义股票。行情返回后最多再等500毫秒，已取得的名称随股票保存，迟到的结果只更新内存缓存，后续刷新时再补齐。读取本地数据不触发查询。名称请求不改变行情更新时间、价格、股数、成本或交易记录。自定义股票始终显示用户填写的名称。

## 银行、钱包或证券

[主标题目录](../lib/config/institution_picker_names.dart)按语言注册表列出 31 种语言。每份[语言文件](../lib/config/institution_titles)按稳定 ID 为 231 家机构各提供一个完整标题。选择器直接读取标题，不在运行时拼接品牌和类型。标题可跨语言搜索，地区使用 `assetRegion*`，参考 Unicode CLDR 地区名及短名。类型词 `institutionBankType`、`institutionWalletType`、`institutionBrokerType` 用于按类别搜索。

每行副标题始终显示[机构清单](institution-icons.tsv)中的英文名称，包括英文界面。默认排序和匹配度相同的结果按英文名称升序，不区分大小写，重名时再比较 ID。资产卡片、最近使用、编辑预览及变更记录沿用原有名称，备份和同步仍只保存标识符。

主标题是应用内展示名。来源和取舍如下。

- 按[银行及钱包目录](../lib/config/institution_catalog.dart)和[证券目录](../lib/config/brokerage_catalog.dart)的 ID、市场、中英文名与别名核对实体。英文主标题可使用品牌简称，例如 IBKR。简繁中文区分建行亚洲和澳门。地区分支使用当地语言标注地区。
- [多语言名称依据](institution-names.tsv)记录引用的 Wikidata 实体、版本和语言。没有查到正式本地名时，采用展示译名、音译或保留品牌商标并使用本地语言标明市场。例子包括日语「AJベル」和法语「AJ Bell (Royaume-Uni)」。这些写法未经机构逐一确认，不应作为法定名称使用。
- 当地用词参考 Wikidata 各语言的[银行](https://www.wikidata.org/wiki/Q22687)、[数字钱包](https://www.wikidata.org/wiki/Q1147226)、[证券经纪人](https://www.wikidata.org/wiki/Q4182927)和[证券经纪公司](https://www.wikidata.org/wiki/Q2073644)词条。香港支付品牌参照[香港金管局储值支付工具持牌人名册](https://www.hkma.gov.hk/eng/regulatory-resources/registers/register-of-svf-licensees/)，葡萄牙语「Banco da China」参照[中国银行巴西分行资料](https://pic.bankofchina.com/bocappd/brazil/202604/P020260421357210536746.pdf)。
- 增加机构或界面语言时同时补全各语言标题，执行 `flutter test test/institution_test.dart` 核对 ID、名称、搜索、英文副标题和排序。

资产表单、选择器和变更记录的 `institution`、`institutionOptional`、`institutionChoose` 统一使用「银行、钱包或证券」及其繁体写法。「证券」在此指证券公司，英文使用 “securities firm”。三类机构共用地区筛选。`institutionBrokers` 保留为各语言的本地搜索词。机构名称和搜索别名参考[盈透证券](https://www.interactivebrokers.com.hk/cn/general/about/ibkr-fact-sheet.php)、[盈立证券](https://www.usmart.hk/zh-cn/helpframe/142/detail/10830)、[富途证券](https://www.futuhk.com/about-us)和 [Moomoo Singapore](https://www.moomoo.com/sg)。地区标注用于区分机构或品牌，不代表其可交易市场。

选择器使用[日语标题](../lib/config/institution_titles/ja.dart)。机构目录中已有的 `localizedNames["ja"]` 另供卡片显示与搜索使用。仅使用机构品牌名，省略法人组织形式，不改变账户所属市场。核对依据如下。

- 银行使用[全国銀行協会会员名录](https://www.zenginkyo.or.jp/abstract/outline/organization/member-01/)中的日文名称，如「みずほ銀行」「三菱UFJ銀行」「ゆうちょ銀行」。中国银行的日文字形参照[中国银行东京分行](https://www.bankofchina.com/jp/jp/aboutus/ab6/201303/t20130322_2203704.html)。Capital One 的日语品牌部分参照 [Yahoo!ファイナンス](https://finance.yahoo.co.jp/quote/COF)。
- 日本券商按[日本証券業協会会员名录](https://www.jsda.or.jp/kyoukaiin/kyoukaiin/website/kaiin.html)保留「野村證券」与「楽天証券」等用字差异。盈透使用品牌部分，参照[盈透日文说明](https://www.interactivebrokers.co.jp/jp/index.php?f=54642)区分美国集团与日本法人。
- 支付品牌参照[三井住友カード](https://www.smbc-card.com/nyukai/magazine/tabisapo/knowhow/e-money_taiwan.jsp)的「ウィーチャットペイ」和「アリペイ」、[PayPal 日本](https://www.paypal.com/jp/webapps/mpp/account-selection?country.x=JP)的「ペイパル」及[银联国际日本站](https://www.unionpayintl.com/jp/)的「銀聯」。香港版保留独立品牌和标识符。
- 美国品牌的日语写法参考 Yahoo!ファイナンス的[アライ](https://finance.yahoo.co.jp/quote/ALLY/profile)、[チャールズ・シュワブ](https://finance.yahoo.co.jp/quote/SCHW/history)与[ロビンフッド](https://finance.yahoo.co.jp/quote/HOOD)。

## 数字输入与显示

手动选择 App 语言时，货币符号位置和数字分隔符跟随所选语言。选择「跟随系统」时按设备地区排版。例如设备地区为德国，手动选择英语显示 `$1,234.56`，切回「跟随系统」显示 `1.234,56 $`。切换时刷新页面和小组件快照，保留已选币种。德国为 `1.234,56 €`，法国为 `1 234,56 €`，荷兰为 `€ 1.234,56`。Pro 年费折算月价遵循同一规则，实际商品价格保留商店返回的格式。其他适配地区见 [CurrencyUtil](../lib/utils/currency_util.dart)，未列出的地区沿用 `1,234,567.89`。大额摘要在简体中文下使用「万、亿」，其他语言使用 K、M、B。切换语言不改动存储的数值。

货币符号前置地区按正负号、货币符号、数值的顺序展示，如 `-$1,234.56`、`HK$42.68`。股票搜索保留原报价精度，平仓详情按派息原币分列，冲突预览保留可供比对的小数位。金额已带符号时，汇总标题与收益日历日期旁不重复标注币种。币种选择、证券标识、无符号输入框和合约计价或结算单位仍显示对应代码。

金额、总额、盈亏、到账股息和百分比通常展示两位小数，单价、每股股息、净值、汇率和手续费保留两到四位小数，例如 `143.52`、`0.125`、`0.0025`。股数和份额最多四位，不补末尾零。资产占比和持仓权重统一显示两位小数。年利率输入框的标题标明单位，只读时百分号跟在数字后。加密货币沿用最多八位的规则。

同步冲突和合并派息公告中供比对的原始金额至少显示两位小数，保留更多有效位。持仓校正前后值若舍入后相同，会增加展示位数以区分变动。

输入框回填原始数值，不按展示位数舍入，不强制补零。输入框回填和粘贴使用不带千位分隔符的数字，例如 `1234567.89`。粘贴含逗号、分组空格、货币符号或科学计数法的文本时保留原值。单独按键盘上的小数逗号键会输入 `.`。输入框也会将阿拉伯、波斯、天城文、孟加拉文、泰文和全角数字转为半角数字，将 `٫` 转为 `.`。实现见 `LocalizedDecimalInputFormatter`，回归入口为 `test/localized_number_input_test.dart` 和 `test/portfolio_amount_test.dart`。

## 日期与时间显示

日期顺序、月份与星期名称、每周首日和 12／24 小时制均按应用语言确定。选择「跟随系统」时，英国、爱尔兰、加拿大、澳大利亚和新西兰的英语环境使用对应地区的日期、时制和每周首日。其他英语环境和手动选择英语时使用 `en_US`。简体中文使用 `zh_CN`（年/月/日，24 小时制，周一为每周首日）。当设备地区为香港且 App 使用繁体中文时，使用 `zh_HK`（日/月/年，上午或下午，周日为每周首日），其他繁中环境沿用 `zh_TW`。香港用语见[地区文案](../lib/l10n/hong_kong.dart)，沿用 `zh_Hant` 语言标识，不新增备份或同步字段。预测图与其他页面共用日期格式，历史数据与金额精度不变。

首页四个页面的更新时间当天只显示时分，跨日附上完整日期。汇率、交易、派息、平仓、资产操作及公告读取时间均使用 `AppDateTime`，按页面需要保留到分钟或秒。真实时间戳先转设备本地时区，格式切换不改变请求时间或缓存判断。

「待核对收益」入口使用 `incomeReviewDays` 表示过去 30 天。弹窗和日历「后续日程」标题下方的筛选共用 `marketAll` 和 `profitRange7d/30d/180d`。日期范围按应用语言显示，弹窗截至昨天，日程从今天开始。右侧收益类型菜单使用相同译文，放不下时换行。空列表使用 `incomeReviewEmpty`，保留时间按钮和收益类型菜单。测试说明沿用各语言现有股息与交易账户术语。

「待核对收益」按派息日或到期日显示短日期。缺派息日时，单列为「日期待确认」，标注实际可用日期的类型。各语言的 `stockActionWindow`、`analysisDataNotice` 与 `incomeReviewUndatedHint` 沿用同一语言的公司行动、派息日和公告日术语，分别对应股票卡片显示范围、股息登记和缺日期时的计数规则。到期提醒的时分是用户指定的本地钟点，切换语言只改变显示方式。

派息日期、除息日、存入日期和到期日属于业务日期，只按原年月日进行本地化展示，不将UTC零点转换到本地时区而提前或延后一天。日历、年度和月份标题保留相应语言的长日期格式；原生小组件使用语言对应的紧凑月日及含秒时间，并转换为本地时区。存储、API、备份时间及备份文件名继续使用稳定格式，不随界面语言重写。

修改需覆盖所有 App 语言、时区跨日、大小屏与大字体；回归入口为 `test/date_time_display_test.dart`、`test/l10n_catalog_test.dart`、`test/wallet_test.dart`、记录／分析／汇率相关测试及原生 `testWidgetUpdateTimeUsesLocalizedDateAndSeconds`。自动化检查不代替所有语言的真机和辅助功能验收。

## 更新与验证

1. 修改语言注册表和 `lib/l10n/strings_*.dart`，保持键及动态参数一致。
2. 执行 `python3 scripts/sync_native_l10n.py`，核对原生权限说明、组件文案和语言声明。
3. 版本日志只维护简体中文，译文按需生成，保持含义、顺序及使用限制一致。重要功能变更同时核对所有 App 语言的产品描述和[关键词](../release-copy/app_store/keywords.json)。
4. 执行 `python3 scripts/check_release_notes.py` 和 `python3 scripts/test_release_notes.py`。检查中文源稿和全部产品描述。发布时另加 `--translations-dir` 核对各语言更新条目和审校记录。
5. 发布文案时按平台映射逐语言保存并回读，区分本地准备、后台保存、人工校对及实际可见状态。

检查默认使用 `pubspec.yaml` 的当前版本。历史版本以当时发布的功能为准，原始译文见对应归档提交。

## 版本日志译文审校

1. 以归档提交的 `changelog/<版本>.md` 为准。GitHub 草稿可只用简中，正式发布补繁中和英文。商店按语言注册表准备所有译文，逐地区检查。TestFlight 仅在包含版本更新条目时需要这些译文。
2. 对照实际界面和目标地区习惯改写。逐条核对语序、称谓、数字、标点、金融术语、Pro 范围、费用及限制。按[金融术语依据](#金融术语依据)记录来源。禁止照搬英文、机械直译或只做简繁转换。缺少依据或未审校时暂停使用该译文。
3. 译文放在本地 `output/<版本>/translations/<App 语言代码>.md`，首行为 `# <版本>`，二级标题为语言注册表中的原名，每条以 `- ` 开头，与源稿一一对应。简中直接读取源稿。
4. 审校后在同目录 `review.json` 按语言代码记录对象。每项包含 `review`（具体用词、核对依据与结论）、`source_sha256`（中文文件摘要）和 `translation_sha256`（该译文文件摘要）。用 `shasum -a 256 <文件>` 读取摘要。源稿或译文变更后须重新审校，禁止仅替换摘要。
5. 商店全语言检查用 `python3 scripts/check_release_notes.py --version <版本> --translations-dir <译文目录>`。GitHub 和 TestFlight 生成命令也传入 `--translations-dir`。脚本只核对结构与记录是否匹配。逐语言审校、平台回读和母语者复核分别记录，不得把自动检查当作语言质量结论。

最新描述一致性审查及 GitHub 显示规则调整见 [文案对齐记录](release-checks/2.2.0-22-copy-parity.md)。

TestFlight 测试重点覆盖全部 App 语言，按实际版本与构建生成；简洁模式不重复版本日志。需要其他语言更新条目时以 `--translations-dir` 提供独立译文，缺失会报错。历史范围整理后禁止在当前源码重建旧说明，须使用原始发布提交；详见 [测试说明维护](../release-copy/testflight/README.md)。

2026-12-11 产品描述已补齐分析、持仓校正与操作记录等重要功能，核对范围、检查结果及未验证项见[本轮文案审查](implementation-checks/product-copy-2.3.0-review.md)。该审查阶段仅更新本地来源；随后[构建51发布](release-checks/2.3.0-51-testflight.md)已回读确认32份平台产品描述。后续本地修订不自动同步后台。

## 定期存款金融语境

定期存款的本金字段及无效输入提示统一使用存款本金语义，不能将英文 principal 翻成校长、负责人等人事称谓；rate 在此指年利率，而不是价格、汇率或服务费。分类名、默认名、新增/编辑标题和「本金＋利息」估值方式采用一致的存款术语。日文期限使用「か月」表示月数，区别于日历月份。

2026-12-11 已按33语言注册表核对这组文案，修正本金、利率提示、分类名称、期限及部分示例。相关表单、转存、操作记录共用这些键；用户填写的资产名与自定义分类名属于用户数据，不随语言切换自动改写。此为AI语义复核，不代表真人母语审校完成；不改变存款估值、到期转存或已保存记录。

总资产卡片的 `depositUnmaturedInterest` 与定期收益详情的 `depositTermInterest` 均取自 `DepositIncomeSummary.interest`。范围按 `DepositIncome.active` 限定在已起存、未到期的当前存期，包含整期利息。翻译时应保留预计性质，区别于累计至昨天的 `depositAccrued` 和已到账的 `incomeActual`。详情末尾的 `depositIncomeNote` 与 `depositIncomeHelp` 沿用同一估值口径。

年度收入沿用各语言的 `dividendTotalAfterTax`、`depositIncome` 和 `incomeActual` 口径，对应 `DividendRecord.afterTaxAmount` 与已登记的 `DepositTerm.amount`。月均收益是已到账收入的月平均值，区别于按本金和利率估算的 `depositMonthlyAverage`。年度总额标签 `analysisAnnualReceived` 同时适用于两种收入，税后限定只用于股息分项。

## 发布文案核对记录

3.2.0 构建 70 的测试说明和产品描述沿用各语言收益日历、定期利息及股息用语。待核对列表对应已过期但未登记的收入，月均收益取已登记的到账金额，历年对比按同期计算。关键词补充收入相关搜索词，英文已含 income。未改动交易方向或交易所术语。本地产品描述与关键词供下次商店更新使用，内测只写入该构建的测试说明。

3.1.0 的[构建 63 内测说明](release-checks/3.1.0-63-testflight.md)和[构建 64 送审文案](release-checks/3.1.0-64-app-store.md)分别回读了 32 个地区。简体中文、繁体中文和英文使用对应语言的展示图，其余 28 个地区使用英文图。商店文案按上表映射，这些回读不代表已完成母语审校。

### 历史复查

2026-12-11 已复查33语言、每份744个键，修正金融多义词、带单/跟单、旧入口说明与数量词形，统一部分遗漏的数字/日期显示并同步原生权限。完整范围、证据及未完成的真人验收见[全语言复查记录](implementation-checks/2026-12-11-i18n-audit.md)。数量文案通过 `L10n.counted` 按CLDR规则选择，不把所有语言简化成“等于1/其他”。

构建52发布补充：本地产品描述的盈亏范围说明已同步至32份平台共享Beta描述并回读；33语言测试重点按平台映射保存，fil/fa独立locale仍不支持，详见[本轮内测记录](release-checks/2.3.0-52-testflight.md)。App Store正式产品描述与关键词本轮未修改。

[构建 53 后的复查](implementation-checks/repository-audit-build53.md)修正了 33 份本地产品描述的句子边界，明确持仓盈亏包含仍持有股票的部分减仓盈亏，卖出现金另记。当时的复查限于本地文案。

拆股／合股使用 Stock split／Reverse stock split（不是买卖或现金股息），依据 [Yahoo Finance](https://finance.yahoo.com/quote/AAPL/key-statistics/)、[SEC](https://www.sec.gov/answers/stocksplit.htm) 与 [Schwab](https://www.schwab.com/learn/story/what-are-stock-splits-and-why-do-stocks-split)。比例表示新股数／旧股数，总成本保持不变。新增提示覆盖全部 App 语言，IANA市场生效日期按应用语言显示，详情见[公司行动](corporate-actions.md)。译文结构及布局测试不替代母语者审校。

### 资产变更记录

2026-12-21 按产品命名约定，将资产页的标题 `activityTitle` 、空状态 `activityEmpty` 与详情标题 `activityDetails` 统一为「变更记录／變更紀錄」（英文 Change history）及对应的无变更提示、变更详情，覆盖 31 种 App 语言。名称指资产新增、编辑、转存、分类移动及删除的前后快照，不代表资金进出或完整投资流水；这是通用界面名称调整，未改写金融产品或交易术语。依据为本应用 AssetActivity 的动作和快照字段；其他语言为界面译文，未取得逐语种母语者审校。入口、iPad 右栏及同步恢复共用原键，保留已有数据和序列化字段。

31 种语言的搜索、筛选和前后对比文案以 [AssetActivity 的操作和快照](../lib/models/asset_activity.dart) 与 [资产字段](../lib/models/asset_account.dart) 为准。余额和本金沿用各语言资产表单对应字段的含义，转存比较本金，余额变动不表示投资收益。日期与时间使用 App 语言，机构名称复用机构目录，资产名称和备注保留用户原文。

平仓列表与详情使用独立的 `closedProfit` 标签。简繁中文显示「平仓盈亏／平倉損益」，其他语言沿用原有的持仓周期盈亏译文，未改变计算口径。仍持有股票的顶部盈亏标签继续使用原有键。

## 本轮年度筛选标题

总览与年度筛选的 `incomeThisYearTitle` 使用「今年收益」，英语为 Earnings this year。选择「全部收益」时使用 `annualTotal`，仅筛选股息或利息时保留「已到账」。`overviewIncomeNote` 对照[总览](../lib/widgets/analysis/overview.dart)的总资产变动和股票收益定义，`dividendLedgerNote` 对照[股息记录](../lib/widgets/dividend/global_dividend_page.dart)的原币税后金额与持仓范围。31 种语言均已提供这两处说明，未逐语种进行母语审校。

股息标题复用 `dividendThisYear`。其他语言原值已表达「今年股息」，保持不变；简中、繁中去掉末尾「记录」，与该含义及当前精简标题一致。全部时间和往年仍使用已有时间范围译文。

`syncScope` 的 31 种语言说明统一精简，保留两点：隐私设置和提醒仅留本机；凭证同步受系统钥匙串设置控制。钥匙串名称及凭证用词沿用各语言原文，没有改变同步开关、凭证保存或同步行为。其他语言仍按翻译草稿记录。
### 购买页功能说明（2026-12-20）

购买页的八张 Pro 权益卡片覆盖 31 种语言。原数量不限权益拆为股票、资产分类、资产记录三项，其余为加密货币账户、导入导出、自定义股票、资产预测和模型对比与回测；不单列免费功能区。数量文案依据 `ProAccess.canAddStock`、`ProAccess.canAddAsset`、[Pro 功能表](pro.md#免费版与-pro)和[账户计数说明](trading-accounts.md)，明确全部账户合计的持仓卡片、有资产的分类与每类记录。此处描述 App 内卡片计数，不改变股票、交易方向或交易所术语。31 种语言的文案与布局由自动检查覆盖，未完成母语者审校。

购买方案的 `proPlanAccess`、`proNoAds` 和 `proDataStorage` 覆盖 31 种语言；月付试用保留单独的价格与续费披露，年付说明自动续订和可取消，买断说明一次购买永久解锁。隐私措辞依据[现有隐私政策](../site/privacy/zh.html)的数据存储、广告与分析章节，使用「本机存储／个人 iCloud 同步」，不声称数据只在本地。

## 年度贡献卡片

`incomeShare` 是本 App 的「收入占比」标签，含义为所选时段单股实际到账除以当前收入筛选下的总到账，不是股息率或市值权重。31 种语言依据各语言已有的 `incomeAll`、`incomeNetDividends`、`incomeYoY` 正文匹配收入范围；同比及上年同期直接复用 `incomeYoY`、`priorPeriod`，未批量改写现有金融术语。新增标签为界面译文，尚无全部语言的母语者审校记录；计算定义见[股息与分析](dividend-analysis.md)。

股票页持仓盈亏弹窗的 `profitWithDividends` 和 `profitWithoutDividends` 以各语言原有 `assetTotalDividends` 和 `incomeNetDividends` 为依据。英文沿用 Holding P&L，用 With dividends 和 Without dividends 区分是否计入本轮已收税后股息。范围见[计算口径](financial-terms.md)，对应 `StockCalculator.calculateAssetSummary` 中实际收到的税后金额。各语言尚未逐一经过母语审校。

持仓股息弹窗的 `holdingMarketYield` 沿用各语言 `dividendMarketYield` 的含义和 `StockCalculator.calculateDividendItem` 的近 12 个月范围。短标题的统计期在 `assetTotalDividendsHelp` 中说明。股息金额与市值股息率的区别见[计算口径](financial-terms.md)。

### 3.4 股票刷新和总览比较

- `profitVerifying` 表示报价已返回，公司行动仍在核对。`profitNotUpdated` 表示本次未更新今日盈亏，下一行给出原因。沿用各语言的 `assetTodayProfit` 和 `corporateActions`。英文参考 [IBKR Daily P&L](https://www.interactivebrokers.com/support/faq/content/daily-p-l-wrong-tws-28219781)，意大利语参考 [Borsa Italiana](https://www.borsaitaliana.it/derivati/corporateactions/intro/corporateactionshome.htm)。
- `dailyComparisonTimeHelp` 解释本地日期和比较基准。总览默认比较昨日总资产，使用更早的可比记录时，`comparisonDate` 显示当地格式的日期。≈ 和 `valuationEstimate` 标记估算，详见[计算口径](financial-terms.md)。繁中按地区区分[台湾「收盤價」](https://wwwc.twse.com.tw/zh/trading/historical/mi-index.html)和[香港「收市價」](https://www.hkex.com.hk/-/media/HKEX-Market/Services/Rules-and-Forms-and-Fees/Rules/SEHK/Securities/Rules/Chap_01.pdf?la=zh-HK)。
- `dashboardDailyHelp` 说明资金进出与汇率影响。葡萄牙语的取款分别采用[巴西央行的 saques](https://normativos.bcb.gov.br/Lists/Normativos/Attachments/50847/Res_4753_v3_P.pdf#page=2)和[葡萄牙央行的 levantamentos](https://clientebancario.bportugal.pt/pt-pt/abertura)，收盘用语区分 [B3 的 fechamento](https://borainvestir.b3.com.br/glossario/leilao-de-fechamento/) 与 [Euronext 的 fecho](https://www.euronext.com/sites/default/files/2025-02/harmonised_rulebook_pt_03032025.pdf)。
- `test/refresh_locale_test.dart` 覆盖 31 种语言及香港繁中的日期占位符、说明和刷新提示，包含窄屏大字与从右至左布局。其余用语对照各语言现有字段，未逐地区完成母语审校。
- TestFlight 操作说明中的总览、股票入口按 `cryptoOverview`、`tabStock` 核对，可按句法变格。155 的孟加拉语股票入口和印地语、西班牙语、法语、印尼语、马来语总览入口用了近义词。后续说明引用界面原词，保留已发构建记录。

### 钱包名称

底部导航、Pro 权益、商店描述和展示图使用 App 的 `institutionWalletType` 译名（钱包、錢包、Wallet）。`tabAsset` 表示记录对象，保留「资产」用于笔数、余额调整和备份数据类型。总资产、资产预测、资产分布仍按原有财务含义翻译。历史发布记录保留当时的页面名称。

### 欧美投资组合用语和市场核验

- 英文日历采用 Income Calendar，展示股息和利息。[Yahoo Finance 的 Earnings Calendar](https://finance.yahoo.com/calendar/earnings) 展示公司财报。美区定期存款示例参考 [Investor.gov 的 CD 说明](https://www.investor.gov/introduction-investing/investing-basics/glossary/certificate-deposit)，英国界面采用 Fixed-term deposit。
- 英欧演示参考 [Vanguard S&P 500 UCITS ETF](https://www.vanguard.co.uk/professional/product/etf/equity/9503/vanguard-sp-500-ucits-etf-usd-distributing) 和 [FTSE All-World UCITS ETF](https://www.vanguard.co.uk/professional/product/etf/equity/9505/ftse-all-world-ucits-etf-usd-distributing)。金额和公司行动均为模拟值。切换设备地区不会改动用户账户。
- 2026-12-31 使用应用的搜索接口核对。VOO、SCHD 返回美国代码，VUSA 和 IWDA 返回伦敦代码。伦敦报价按 GBP、GBp、GBX 区分，见[报价测试](../test/services/lse_currency_quote_test.dart)。IE00B3XXRP09 和 EUNL 没有返回结果。ASML 和 RY 命中美股，CBA 命中英股，不能据此判断已支持阿姆斯特丹、多伦多或悉尼挂牌。未确认 Xetra、Euronext 或通用 ISIN 检索，商店文案不承诺这些功能。
