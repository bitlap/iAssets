# 关联股票与推荐资讯源

## 美股公司模板

「＋ → 从预置模板创建 → 美股」列出下方市值样本中的 100 家公司。可按行业筛选，也可搜索名称、代码或研究重点。例如搜索 NVDA 可找到侧重 Blackwell 和 CUDA 的英伟达模板。

选择公司后，App 匹配该公司的新闻搜索、行业来源及已有的公司发布和专题来源。保存时复用已入库的相同地址，新增来源同时入库。可在保存前调整。全市场通用来源仅作为推荐。

## 股票名称

关联股票和搜索结果优先显示股票页的持仓名称。未持仓的预置公司使用本地目录，简体中文显示中文名，其他语言显示英文名。其他股票按[股票页规则](../localization.md#股票名称)补查英文名，查不到时显示原名。切换语言不会改动股票代码、关联关系或手动填写的智能体名称。

## 推荐资讯源

在「智能体设置」关联股票后，App 按市场和代码匹配[本地名单](../../assets/explore/companies.json)，合并重复地址，优先为不同股票各推荐一条，默认显示三条。

- 关联股票按智能体保存，重新打开时保留顺序。模型筛选使用名称和代码，持仓标记只在本机比对。移除关联股票不改变持仓。
- 「关联资讯源」按地址去重。已关联的来源排在最前，推荐资讯源不再显示这些来源。其余已入库来源按分类折叠。取消关联后，来源会回到对应分组。
- **已入库／未入库**表示来源是否已保存到全局资讯源库。
- **已关联／未关联**表示当前智能体是否订阅该来源。
- 在智能体设置中选中未入库的来源并保存，会同时入库并关联。取消编辑不会订阅。
- 来源类型包括公司发布、监管机构、行业媒体和新闻搜索等。选用 GDELT 后才会在刷新时发起查询，结果可能包含同名公司。

## 发现更多资讯源

用户主动搜索时，App 通过 Wikidata 的交易所、股票代码和官网字段查找候选网站。也可手动输入网址。检测仅接受同源 HTTPS 订阅，最多检查六个候选，同时检查两个。发现结果需手动选择，后台不会自动发现或添加来源。

## 市值样本

2026-12-27 核对[六个市场各 100 家公司](market-coverage.tsv)。同一市场的不同股类取市值较高的一行，跨市场分别计入。表中两列可重叠，未计入 GDELT 搜索。

| 市场 | 样本范围 | 有公司发布源 | 有公司专题源 |
|---|---|---:|---:|
| 美股 | [Nasdaq](https://stockanalysis.com/list/nasdaq-stocks/)、[NYSE](https://stockanalysis.com/list/nyse-stocks/)、[NYSE American](https://stockanalysis.com/list/nyseamerican-stocks/)，包含 ADR | 9 | 17 |
| 港股 | [港交所](https://stockanalysis.com/list/hong-kong-stock-exchange/)，含跨市场上市公司 | 1 | 1 |
| A 股 | [沪市](https://stockanalysis.com/list/shanghai-stock-exchange/)和[深市](https://stockanalysis.com/list/shenzhen-stock-exchange/)合并，另用[北交所总市值排序](https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeData?page=1&num=10&sort=mktcap&asc=0&node=hs_bjs&symbol=&_s_r_a=init)复核，最高值低于第 100 名 | 0 | 0 |
| 日股 | [东京证券交易所](https://stockanalysis.com/list/tokyo-stock-exchange/) | 2 | 2 |
| 韩股 | [KRX](https://stockanalysis.com/list/korea-stock-exchange/) 和 [KOSDAQ](https://stockanalysis.com/list/kosdaq-korea/)，普通股 | 1 | 1 |
| 英股 | [伦交所](https://stockanalysis.com/list/london-stock-exchange/)，主表排除以 0 开头的国际交易代码，另补充包含这些代码的前 100 名 | 3 | 18 |

名单随版本更新。修改映射后运行 `flutter test --no-pub test/explore_company_sources_test.dart`。
