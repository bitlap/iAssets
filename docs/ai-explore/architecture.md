# AI 探索技术架构

**快讯直接读取公开订阅，报告按需调用模型。** 调度、检索和存储都在设备端完成，无需 iAssets 后端。

## 1. 组件与数据边界

```mermaid
flowchart TB
    Sources["全局资讯源库"] -->|多选| Agent["智能体 ResearchPlan"]
    Models["已验证模型库"] -->|单选| Agent
    Agent -->|来源与周期| Desk["刷新协调 ResearchDesk"]
    Agent -->|股票、模型、提示词| Calls["调用管理 ModelCalls"]
    Desk <-->|HTTPS 订阅| Feed["公开资讯源"]
    Calls <-->|按需请求| API["模型服务"]
    Desk -->|事件与检查点| DB[("本机 SQLite")]
    DB -->|证据与缓存| Calls
    Calls -->|报告快照| DB
    DB --> View["快讯、历史报告、长期记忆"]
```

- **智能体**　[模板](../../lib/ai/core/research_presets.dart)提供初值。[每个智能体](../../lib/ai/core/research_agent.dart)独立保存股票、订阅、刷新策略和三组提示词（角色、单源分析、综合分析）。
- **来源选择**　[离线目录与公司映射](companies.md)生成推荐，区分已添加和可添加。用户选定后，[全局库与智能体](../../lib/ai/storage/research_store.dart)在同一事务保存。分类用于分组，不参与相关性判断。
- **联网边界**　持仓标记仅在本机计算。股票字段仅发送所关联的名称和代码，不读取持仓数量、金额或盈亏。股票搜索向行情服务发送查询词。主动[发现官网](../../lib/ai/feeds/feed_discovery.dart)会向 Wikidata 发送市场和代码。检测订阅访问候选网站。启用 GDELT 后按订阅中的预置关键词查询。

### 模块边界

| 目录 | 职责 |
|---|---|
| [core](../../lib/ai/core/) | 智能体、研究计划、预置模板和传输接口。[ResearchLimits](../../lib/ai/core/research_limits.dart) 统一管理筛选批量、每个来源的入选上限、近期事件数、评价数、超时和缓存时间。 |
| [feeds](../../lib/ai/feeds/) | 目录、公司匹配、发现和采集。[协议注册表](../../lib/ai/feeds/protocols/feed_protocols.dart)负责选择解析器。 |
| [models](../../lib/ai/models/) | 模型目录、请求额度、缓存、适配器和[综合报告的引用映射](../../lib/ai/models/report_synthesis.dart)。 |
| [research](../../lib/ai/research/) | 刷新调度、研究日志、事件归档、[报告快照](../../lib/ai/research/research_report.dart)与评价。 |
| [storage](../../lib/ai/storage/) | SQLite 事务、配置和凭证。 |
| [platform](../../lib/ai/platform/) | 统一声明原生通道，供调度、凭证与模型适配器使用。 |

## 2. 刷新与归档

```mermaid
flowchart TD
    Manual["手动刷新或单源重试"] --> Check["跳过暂停或刷新中的智能体"]
    Auto["前台补齐或系统后台任务"] --> Due["检查订阅间隔与剩余时间"]
    Due --> Check
    Check --> Fetch["按来源 ID 合并并发请求"]
    Fetch --> Parse["按内容识别协议，校验条目"]
    Fetch -->|请求失败| Fail["保留旧快讯，标记失败来源"]
    Parse -->|格式错误| Fail
    Parse -->|有效| Save["事务写入事件版本与刷新检查点"]
    Save --> List["按来源展示原文快讯"]
    Save -->|满足提醒条件| Notify["发送本地通知"]
```

| 环节 | 核心规则 |
|---|---|
| [调度](../../lib/ai/research/research_desk.dart) | 自动刷新优先处理最久未尝试的来源。后台时间有限，可能延迟或跳过。每日提醒只发通知。 |
| [iOS](../../ios/Runner/ExploreBridge.swift) | BGAppRefreshTask 复用前台引擎。任务到期或配置变化时丢弃迟到的响应。 |
| [Android 测试版](../../lib/task/profit_task.dart) | WorkManager 按最短启用周期注册一个联网任务。独立引擎提交前复查订阅，回到前台后合并更新。[每日闹钟](../../android/valuation_bridge/android/src/main/kotlin/org/bitlap/assets/valuation/ExploreBridge.kt)按本地时间调度。 |
| [请求](../../lib/ai/feeds/feed_source.dart) | 仅公开 HTTPS，拒绝重定向。常规超时 8 秒，GDELT 20 秒。单次最多 1,500,000 字节、200 项。 |
| [解析](../../lib/ai/feeds/protocols/feed_protocols.dart) | RSS、RDF、Atom 和 JSON Feed 统一为事件。格式不匹配时尝试下一适配器，已识别但损坏时直接报错。 |
| [去重与修订](../../lib/ai/research/research_memory.dart) | 分类与地址确定来源 ID。来源 ID 与 GUID 确定事件 ID，缺少 GUID 时用原文地址。内容不变时只更新版本号，内容修订时保留旧版。快讯按智能体保留最近 250 条供展示。 |
| 更新通知 | 首次回填静默。启用提醒后，修订或最近一天的新事件可触发通知，同一智能体的更新通知间隔超过 8 小时。投递失败不回滚归档。 |

## 3. 从快讯到报告

```mermaid
flowchart TD
    Group["快讯按来源分组，股票合并请求"]
    Group --> Screen["模型筛选标题，每批最多 32 条"]
    Screen --> Count{"该来源入选数"}
    Count -->|超过 8 条| Screen
    Count -->|0 条| Skip["跳过该来源"]
    Count -->|1 至 8 条| Single["单源分析，校验引用并保存"]
    Single -->|来源内入口| Show["展示报告与原文链接"]
    Single -->|首页入口，处理完全部来源| Merge["重排引用编号，综合单源分析"]
    Context["已授权的笔记与评价"] -.-> Merge
    Merge --> Verify["校验每份单源报告均被引用"]
    Verify -->|通过并保存快照| Show
```

1. **筛选**　设备不按股票关键词预筛。模型根据关联股票、条目编号、域名和标题选择相关资讯，无股票时依据来源语境。编号须唯一且有效，全部落选时不生成报告。
2. **分析**　[模型适配器](../../lib/ai/models/research_models.dart)加入日期、提示词和 App 当前语言。提示模型核对原文、区分事实与推断，不给买卖结论。能否读取原文取决于模型服务。引用校验只保证编号与来源对应。
3. **综合**　[首页入口](../../lib/widgets/explore/explore_news.dart)即使只有一份单源报告也执行综合。笔记和评价仅作背景，选取规则见第 5 节。
4. **提交**　发送前和保存前复查智能体、语言和事件版本。用户取消、页面离开或资料失效时停止后续步骤。已保存的单源报告可独立查看。

## 4. 模型调用与费用

**计费示例**　两个来源各有 20 条标题，均有入选且全部未命中缓存。生成首页综合报告需要 5 次调用（2 次筛选、2 次单源分析、1 次综合）。

```mermaid
flowchart TD
    Cache{"命中有效缓存？"}
    Cache -->|是| Result["复用结果"]
    Cache -->|否| Gate["检查密钥、限流与额度"]
    Gate -->|通过| Send["事务预占 1 次后调用模型"]
    Gate -->|未通过| Error["提示原因，不自动重试"]
    Send -->|结果有效| Store["写入缓存"]
    Send -->|失败| Error
```

- **调用次数**　[ModelCalls](../../lib/ai/models/model_calls.dart)按模型配置共享额度，默认不限，可设每日或累计上限。连接测试也计次。已发出的请求可能收费，超时不退本地次数。
- **缓存**　按智能体和请求指纹隔离，并发的相同请求只发送一次。每个智能体最多 64 项，有效期 24 小时，命中不扣次数。
- **限流**　[当前运行实例](../../lib/ai/core/research_failure.dart)按资讯站点或模型额度账户分别冷却。429 默认等待 60 秒，429 和 503 支持读取 `Retry-After`。冷却期间拦截请求，不预占额度。

## 5. 长期记忆如何参与下一次分析

**首页综合报告回看用户关心的问题，研究回顾追踪公开证据的变化。** 两条路径都限定在当前智能体内。标题筛选和单源分析均不附带笔记、评价或历史报告正文。

```mermaid
flowchart TD
    Notes["研究笔记"] -->|开启笔记分享| Questions["问题与假设"]
    Ratings["用户评分与评论"] -->|逐条加入长期记忆| Pick["匹配当前模型，取最近 3 条"]
    History[("历史报告快照")] -->|对应报告首段| Pick
    Questions -.->|背景| Combined["首页综合报告"]
    Pick -.->|背景| Combined
    Current["本次单源报告"] -->|可引用证据| Combined
    History -->|上次同主题报告的事件 ID| Resolve["在本机查找事件最新版本"]
    Resolve -->|最多 2 条| Packet["合并去重，最多 8 条"]
    Period["本期与上期公开资讯"] --> Packet
    Packet -->|直接分析| Review["长期研究回顾"]
    Combined --> Save["校验引用，保存新快照"]
    Review --> Save
    Save -->|仅实际参与综合的笔记| Links["本机笔记 ID 和版本"]
    Links --> Detail["笔记详情"]
    Detail -->|同一智能体| Reports["关联的历史报告"]
    Reports -->|引用编号| Cited["文章标题、来源与原文链接"]
```

### 首页综合报告

| 输入 | 选取规则 | 如何影响分析 |
|---|---|---|
| [研究笔记](../../lib/ai/core/research_runtime.dart) | 默认留在本机。开启「向模型发送研究笔记用于综合报告」后，按创建时间从新到旧发送全部非空笔记的正文。 | 模型将笔记视为待验证的假设，用本次公开证据说明支持、反驳或暂时无法判断的原因。 |
| [用户评价](../../lib/ai/research/research_desk.dart) | 保存评价时勾选「加入长期记忆」。按评价更新时间倒序，取授权给当前模型配置的最近 3 条，跨主题选取。 | 每条附对应历史报告的首条结论，以及已填写的星级和评论。星级表示满意度。模型只回应相关疑问，不复述私密评论或分数。 |
| [历史报告](../../lib/ai/models/research_models.dart) | 仅随入选评价带入对应首段，不发送整篇旧报告。 | 模型对照本次单源分析，说明旧结论是否仍成立。笔记、评分和旧结论均不能充当引文。 |

例如，笔记问「收入增长是否来自提价」，上次评价指出「缺少销量对比」。下一次综合报告应对照本期价格与销量证据。若只有收入数据，应注明无法区分提价与销量的贡献。

### 长期研究回顾

1. **本机检索**　按跟踪词查询[资讯归档](../../lib/ai/research/research_memory.dart)，比较本期和等长上期。选择全部时间时不划分两期。
2. **回查旧证据**　找到同一检索词下最近一份报告，按事件 ID 回查最新版本。只保留仍匹配检索条件和时间范围的事件，最多 2 条。
3. **组装与分析**　依次取本期前 3 条、上期前 2 条、回查事件，再用两期剩余事件补足，按事件 ID 去重，最多 8 条。[回顾入口](../../lib/widgets/explore/explore_memory.dart)跳过标题筛选，直接分析公开事件。检索词、旧报告正文、笔记和评价均留在本机。

### 笔记与报告的关联

- [笔记详情](../../lib/widgets/explore/note_details.dart)按智能体和笔记 ID 反查报告，从结论引用编号提取文章，按原文链接和标题去重。未引用的候选快讯不会出现。
- 编辑笔记保留 ID 并增加版本号。报告只存 ID 和版本，不保存笔记正文副本。删除后重建同文笔记不会继承关联。只记录数量的旧报告不推断关联。
- 模型收到的是授权的笔记正文。命中缓存时仍核对本机 ID 和版本，内容相同但关联不同的请求可以复用分析结果，单独保存关联。

### 下次生成、切换模型与清除

- 保存笔记或评价不会自动调用模型。下次点击获取综合报告时，实际带入的内容参与[请求指纹](../../lib/ai/models/model_calls.dart)计算。若内容变化，旧综合结果不再命中。输入未变的标题筛选和单源分析仍可复用缓存。
- 更换模型配置后，笔记分享自动关闭。评价按授权时的模型配置匹配，不转给新模型。
- 「清除研究记忆」删除资讯、修订和跟踪词，取消评价分享，保留本机报告、评价和笔记。笔记分享由独立开关控制。

## 6. 本地存储与数据隔离

| 数据 | 保存与使用 |
|---|---|
| [研究库](../../lib/ai/storage/research_database.dart) | 应用支持目录下的 `explore/research.sqlite`。事务在独立 isolate 执行，研究数据不进入资产同步和导出。 |
| 事件与跟踪词 | `evidence` 保留版本，FTS5 和字面匹配检索归档。`watches` 保存跟踪词与已读位置。解除来源关联时清除该智能体对应的资讯归档。 |
| 报告与评价 | `reports` 保存结论、证据快照、语言和评价。[历史报告搜索](../../lib/widgets/explore/explore_history.dart)直接匹配快照，解绑来源后仍可查阅。 |
| [模型密钥](../../lib/ai/storage/research_credential.dart) | 测试通过后保存。SQLite 不保存明文密钥。iOS 钥匙串仅在设备解锁时可读。Android 使用独立的 Keystore 密钥加密凭证。模型密钥不跨设备同步。 |

## 7. 扩展入口

| 需求 | 改动与验证 |
|---|---|
| 增加订阅格式 | 实现 [FeedProtocol](../../lib/ai/feeds/protocols/feed_protocol.dart)，注册到 `FeedProtocols.standard`。发现与刷新共用适配器，补齐[协议样本测试](../../test/explore_protocols_test.dart)。 |
| 增加传输方式 | 在 [ResearchSource](../../lib/ai/core/research_runtime.dart) 与调度层处理认证、游标和截止时间，复用事件归档。 |
| 增加模型 | 更新[模型目录](../../scripts/update_explore_models.py)。新协议需实现认证、连接测试、请求编码和响应校验。 |
| 调整外发字段 | 同步核对[审核清单](review.md)、[隐私说明](../../site/privacy/zh.html#explore)和应用内提示。 |
