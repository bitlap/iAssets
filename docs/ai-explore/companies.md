# 关联股票与推荐资讯源

在智能体设置中搜索并关联股票。推荐在本机生成，默认显示三条，优先让不同股票各有一条。点加号勾选，保存后同时加入全局资讯源库并关联当前智能体。返回取消不会订阅。取消勾选已存来源只解除当前智能体的关联，移除股票会清理只与该股票相关的未入库选择。

## 名单与口径

2026-12-27 按 Stock Analysis 各交易所公开榜单核对[六组各 100 家公司](market-coverage.tsv)。按上市市场分组，同一市场按公司名合并不同股类，采用较高市值的一行，不累加。跨市场上市的公司在各自市场单独计算。同一市场的榜单用当地货币市值合并，网页数值有舍入，各市场收盘时间不同。序号只用于复核，不是实时排名。

| 市场 | 样本范围 | 有公司发布源 | 有公司专题源 |
|---|---|---:|---:|
| 美股 | [Nasdaq](https://stockanalysis.com/list/nasdaq-stocks/)、[NYSE](https://stockanalysis.com/list/nyse-stocks/)、[NYSE American](https://stockanalysis.com/list/nyseamerican-stocks/)，包含 ADR | 9 | 17 |
| 港股 | [港交所](https://stockanalysis.com/list/hong-kong-stock-exchange/)，含跨市场上市公司 | 1 | 1 |
| A 股 | [沪市](https://stockanalysis.com/list/shanghai-stock-exchange/)和[深市](https://stockanalysis.com/list/shenzhen-stock-exchange/)合并，另用[北交所总市值排序](https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeData?page=1&num=10&sort=mktcap&asc=0&node=hs_bjs&symbol=&_s_r_a=init)复核，最高值低于第 100 名 | 0 | 0 |
| 日股 | [东京证券交易所](https://stockanalysis.com/list/tokyo-stock-exchange/) | 2 | 2 |
| 韩股 | [KRX](https://stockanalysis.com/list/korea-stock-exchange/) 和 [KOSDAQ](https://stockanalysis.com/list/kosdaq-korea/)，普通股 | 1 | 1 |
| 英股 | [伦交所](https://stockanalysis.com/list/london-stock-exchange/)，主表排除以 0 开头的国际交易代码，另补充包含这些代码的前 100 名 | 3 | 18 |

[本地映射](../../assets/explore/companies.json)共 812 条市场和公司映射，含美股、港股和英股各 40 家补充公司及伦敦国际交易代码。只按市场和代码匹配，支持港股前导零、美英股类别符号、同一公司不同股类。原始报价不随 App 分发。名单随版本维护，不请求排名服务。

## 推荐列表

「已添加」表示地址已在全局资讯源库中，「可添加」表示还未入库。勾选表示当前智能体使用该来源。保存时一并加入新来源，取消勾选并确认保存会解除关联、清除当前智能体对应的资讯归档，保留全局来源和其他智能体的订阅。推荐按地址复用已有名称和分类，旁边标注来源类型与匹配的股票代码。监管机构和政府部门的订阅按发布方标注，即使推荐原因是行业或市场相关。

## 发现更多资讯源

在智能体设置中关联股票后打开[发现页](../../lib/widgets/explore/discover_feeds.dart)。点选股票时，[设备端查询](../../lib/ai/feeds/feed_discovery.dart)将交易所和代码发送至 [Wikidata](https://www.wikidata.org/wiki/Property:P249)，按 P414、P249 查询 P856，不发送公司别名、持仓或笔记。候选网址可能缺失或过时。可直接输入官网、新闻室或投资者关系页的 HTTPS 地址。

确认网址后点「检测订阅」。设备访问页面，优先检测页面声明的链接，再尝试常用路径。只检测同源 HTTPS 地址，排除已知受限域名、已添加和已选择的地址，不跟随重定向。每次最多验证 6 个候选，最多同时请求 2 个。支持 RSS、Atom 和 [JSON Feed 1/1.1](https://www.jsonfeed.org/version/1.1/)，至少一条记录需有标题、有效链接及发布时间或更新时间。结果仅表示当前可读取，使用前仍需核对发布方条款。跨域托管、动态页面和缺少日期的订阅可能无法发现。

选择后返回编辑页，保存智能体时才加入全局库。发现过程不使用模型，也不会定期探测网站。

## 来源与限制

- 公司发布源包括公司新闻室、投资者公告和官方业务博客。专题源包括英国竞争与市场管理局的公司案件、英国政府的公司专题。两类合计覆盖 47 个市场内公司条目，部分重合。
- 每家公司都配置了公司关键词检索、行业和综合补充订阅。行业与综合源可供同业比较，不能保证出现指定公司。原语言快讯不经模型。公司关键词只用于检索，不在本地判断文章是否相关。
- [GDELT DOC](https://blog.gdeltproject.org/gdelt-doc-2-0-api-debuts/) 只在勾选、保存并刷新对应来源时接收预置英文关键词。请求最新 25 条，只归档标题、链接、时间与跟踪标识，跳过已排除的发布域名。检索可能返回同名、弱相关或空结果。未逐个验证实时命中，两轮共九次抽测有七次限流。复测丰田返回 25 条，苹果和腾讯返回 HTTP 429。单个执行环境内请求至少间隔 6 秒，网络超时 20 秒，手动刷新先处理常规来源。聚合源不代替原发布方的授权。
- [匹配逻辑](../../lib/ai/feeds/company_sources.dart)先复用全局库内同地址的名称和分组。多只股票共享订阅只保存一次。只有保存启用的智能体或刷新订阅时才访问来源，推荐过程不调用大模型。

## 更新

核对榜单及股类，更新映射和覆盖表。维护关键词时检查同名公司和简称。来源名称必须能在[目录](../../assets/explore/feeds.json)中唯一匹配。新增或移除发布方同步更新[许可记录](feed-rights.tsv)和[检索限制](../../lib/ai/feeds/company_search.dart)。执行 `flutter test --no-pub test/explore_company_sources_test.dart test/explore_catalog_test.dart`，检查六份名单、别名、受限域名和保存行为。
