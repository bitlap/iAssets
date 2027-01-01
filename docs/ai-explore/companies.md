# 关联股票与推荐资讯源

## 美股公司模板

「＋ → 从预置模板创建 → 美股」列出下方市值样本中的 100 家公司。可按行业筛选，也可搜索名称、代码或研究重点。例如搜索 NVDA 可找到侧重 Blackwell 和 CUDA 的英伟达模板。

每个智能体最多关联 10 只股票和 5 个资讯源。100 个公司模板优先关联已核实的公司发布或投资者关系订阅，再关联该公司在 SEC EDGAR 的申报、结构化财报、持股披露、专题与行业资讯。半导体、科技、消费、医疗、银行、能源和工业股模板优先关联成分公司的 SEC 申报，剩余名额按主题配给行业数据或公司资料。美国宏观关联美联储政策、BEA 公告、核心 PCE、实际 GDP 和美债名义收益率。GDELT 和 GOV.UK 新闻关键词搜索（如 DBT · Google）仅供选配。CMA 案件订阅仍可预置。保存前可调整，保存后新增来源入库。

[SEC Company Facts](https://www.sec.gov/search-filings/edgar-application-programming-interfaces) 根据公开 CIK 读取 10-Q、10-K、20-F 及修订版中的美元数据。按申报编号和报告期筛选营收、净利润、稀释每股收益、资产、负债、权益、现金、经营现金流和资本开支。季度流量只取单季，不把半年或九个月累计值当成单季。非美元、公司自定义标签和缺失字段不补零。核验时没有适用美元数据的公司标记为 `noUsdFacts`，模板和推荐保留 EDGAR 原始申报，跳过结构化财报。已有订阅保留历史。有效响应没有适用指标时返回空列表，HTTP 错误仍按实际状态显示。

已有智能体保留原配置，复制时只带入生效的前 5 个资讯源和前 10 只股票。有适用数据时，可在关联资讯源中选择「SEC Company Facts · 股票代码」。要替换原有的搜索来源，请在「智能体设置 → 关联资讯源」选择对应的 SEC EDGAR 或公司来源，再取消关联 GDELT。不会自动删除全局来源或改写历史报告。

### 美股申报来源

[公司目录](../../assets/explore/companies.json)按股票代码映射 [SEC 公布的 CIK](https://www.sec.gov/files/company_tickers.json)。2027-01-01 逐一核验 146 家美股公司的 438 个接口。全部公司的 [EDGAR 申报](../../lib/ai/feeds/sec_filings.dart)和持股披露均有数据。130 家可提取美元财报，15 家无适用数据，ICICI Bank 的 Company Facts 返回 404。后 16 家只撤下结构化财报推荐。IR 目录另核对了 APLD、DVLT、ICCM、MARA、VUZI、WKHS 的投资者关系 RSS。并非每家公司都提供独立的 IR 订阅。

请求使用预置 CIK，不传持仓。相同公司的不同股类共用一条订阅。标题带公司名称和申报类型，点击进入 SEC 申报索引。申报时间与财报覆盖期间不同，索引页也不代表模型已读完财报。访问规则见 [SEC EDGAR 数据说明](https://www.sec.gov/search-filings/edgar-search-assistance/accessing-edgar-data)。

## 持股披露

公司模板按上市公司 CIK 读取 SEC Submissions，筛选 Form 4、13D/G、13F-HR 及修订。已保存的智能体可在关联股票后选择「SEC 4 / 13D / 13G / 13F」。公司档案只覆盖该 CIK 下的申报，无法反查所有持有该股的基金。机构模板使用全市场最新申报窗口，按申报编号合并同一申报的多方记录。

深度研究仅对选中的申报按需读取明细。Form 4 提取非衍生交易代码、数量和日期，13D/G 提取申报人及该类别持股比例。13F 按申报价值选取最多八行非期权股份明细，允许同一发行人分行列示。明细受节选长度限制，不能当作完整持仓、净买入或实时资金流。N-PORT 和 497K 提供申报索引。

## 股票名称

关联股票和搜索结果优先显示股票页的持仓名称。未持仓的预置公司使用本地目录，简体中文显示中文名，其他语言显示英文名。其他股票按[股票页规则](../localization.md#股票名称)补查英文名，查不到时显示原名。切换语言不会改动股票代码、关联关系或手动填写的智能体名称。

## 推荐资讯源

在「智能体设置」关联股票后，App 按市场和代码匹配[本地名单](../../assets/explore/companies.json)，合并重复地址，优先为不同股票各推荐一条，默认显示三条。GOV.UK 新闻关键词搜索和 GDELT 排在直接来源、行业及市场来源之后。

- 关联股票按智能体保存，重新打开时保留顺序。模型筛选使用名称和代码，持仓标记只在本机比对。移除关联股票不改变持仓。
- 「关联资讯源」按地址去重。已关联的来源排在最前，推荐资讯源不再显示这些来源。其余已入库来源按分类折叠。取消关联后，来源会回到对应分组。
- **已入库／未入库**表示来源是否已保存到全局资讯源库。
- **已关联／未关联**表示当前智能体是否订阅该来源。
- 在智能体设置中选中未入库的来源并保存，会同时入库并关联。取消编辑不会订阅。
- 来源类型包括公司发布、监管机构、行业媒体和新闻搜索等。选用 GDELT 后才会在刷新时发起查询，结果可能包含同名公司。

## 发现更多资讯源

用户主动搜索时，App 通过 Wikidata 的交易所、股票代码和官网字段查找候选网站。也可手动输入网址。检测仅接受同源 HTTPS 订阅，最多检查六个候选，同时检查两个。发现结果需手动选择，后台不会自动发现或添加来源。

## 市值样本

2026-12-27 核对[六个市场各 100 家公司](market-coverage.tsv)。同一市场的不同股类取市值较高的一行，跨市场分别计入。表中两列可重叠，未计入动态生成的 SEC 申报和 GDELT 搜索。

| 市场 | 样本范围 | 有公司发布源 | 有公司专题源 |
|---|---|---:|---:|
| 美股 | [Nasdaq](https://stockanalysis.com/list/nasdaq-stocks/)、[NYSE](https://stockanalysis.com/list/nyse-stocks/)、[NYSE American](https://stockanalysis.com/list/nyseamerican-stocks/)，包含 ADR | 9 | 17 |
| 港股 | [港交所](https://stockanalysis.com/list/hong-kong-stock-exchange/)，含跨市场上市公司 | 1 | 1 |
| A 股 | [沪市](https://stockanalysis.com/list/shanghai-stock-exchange/)和[深市](https://stockanalysis.com/list/shenzhen-stock-exchange/)合并，另用[北交所总市值排序](https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeData?page=1&num=10&sort=mktcap&asc=0&node=hs_bjs&symbol=&_s_r_a=init)复核，最高值低于第 100 名 | 0 | 0 |
| 日股 | [东京证券交易所](https://stockanalysis.com/list/tokyo-stock-exchange/) | 2 | 2 |
| 韩股 | [KRX](https://stockanalysis.com/list/korea-stock-exchange/) 和 [KOSDAQ](https://stockanalysis.com/list/kosdaq-korea/)，普通股 | 1 | 1 |
| 英股 | [伦交所](https://stockanalysis.com/list/london-stock-exchange/)，主表排除以 0 开头的国际交易代码，另补充包含这些代码的前 100 名 | 3 | 18 |

名单随版本更新。修改映射后运行 `flutter test --no-pub test/explore_company_sources_test.dart`。
