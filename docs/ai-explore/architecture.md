# AI 探索架构

[智能体](../../lib/ai/core/research_agent.dart)关联全局资讯源、已验证的模型和可选股票。每个智能体独立保存研究记录。设备直接请求资讯站点和模型服务，iAssets 无中转服务器。

## 智能体目录

首次进入 AI 探索时，若 SQLite 尚无 `initialized` 标记，按[默认配置](../../lib/ai/feeds/starter_agents.dart)创建美股宏观和四个行业智能体。写入事务内再次检查标记，一并保存智能体、新增来源和标记。删除全部智能体仍保留标记。后台任务只读已保存的名单，示例模式独立加载模拟数据。

「＋」菜单分为自定义、从预置模板创建和复制已有智能体。后两项各自筛选来源，选定后将配置传给同一编辑页。预置模板目录按[公司清单](../../assets/explore/us_agents.json)中的上市代码关联[本地来源索引](../../lib/ai/feeds/company_sources.dart)。选择公司时才解析来源，将研究重点写入角色提示词的默认值。保存时生成独立 ID，智能体和新增资讯源在同一事务写入。取消不写库，删除不改模板。

## 快讯采集

```mermaid
flowchart LR
    A["进入探索或到期任务"] --> I{"按来源检查是否到期"}
    I -->|否| G["展示快讯"]
    I -->|是| J{"有可复用的公开响应？"}
    J -->|有| D
    J -->|无| B["合并请求，按站点排队"]
    M["手动刷新"] --> K{"上次手动成功已满 1 小时、失败或未请求？"}
    K -->|是且不在冷却期| B
    K -->|否| G
    B --> C["HTTPS 获取并解析"]
    C -->|成功| D["复核配置和任务期限"]
    D -->|仍有效| E["事务写入事件、修订与检查时间"]
    C -->|失败| F["保留旧快讯并记录失败"]
    E --> G["展示快讯"]
    E --> H["检查更新通知条件"]
```

- 全局库从预置目录中选取标记为 `starter` 的 180 个来源。SQLite 用 `library-starters-v1` 标记本次补充，保留原有订阅和自定义来源，不恢复已删除的原始模板来源。后续启动不重复添加。
- 打开探索时按智能体和来源检查 SQLite 成功时间，默认有效期 24 小时。选定刷新间隔后使用该间隔。失败保留旧数据，本次运行中自动重试至少间隔 10 分钟。示例、已暂停或无来源时不自动请求。刷新不调用模型。
- 同一智能体串行刷新。相同来源合并在途请求，另保留最近 16 份成功响应供其他智能体复用，沿用原获取时间。进度只统计本次需处理的来源。手动刷新跳过自动缓存，按智能体和来源在 `checkpoints.manual_at` 记录手动成功时间。1 小时内跳过成功项，单源和批量刷新共用记录。失败项在站点冷却结束后可重试。
- [请求限速](../../lib/ai/feeds/feed_pacer.dart)在每个运行引擎内最多同时请求两个站点，启动间隔至少 350 毫秒。同一主机串行，启动间隔至少 1.5 秒，GDELT 为 6 秒。遇到 429 或带 Retry-After 的 503 按站点冷却，手动刷新也受限。
- [ResearchDesk](../../lib/ai/research/research_desk.dart)在前台补跑到期任务。后台由 [iOS BGAppRefreshTask](../../ios/Runner/ExploreBridge.swift) 或 [Android WorkManager](../../lib/task/profit_task.dart) 调度。关闭自动刷新不影响手动刷新、报告计划或通知。
- [FeedSource](../../lib/ai/feeds/feed_source.dart) 仅请求公开 HTTPS 地址，拒绝重定向。超时 8 秒，GDELT 为 20 秒。响应上限 1,500,000 字节，最多解析 200 条，支持 RSS、RDF、Atom 和 JSON Feed。
- [归档](../../lib/ai/research/research_memory.dart)按来源 ID 和 GUID 识别事件，缺少 GUID 时用原文链接。内容变化保留修订。近期列表限 250 条，历史检索使用完整归档。
- [更新通知](../../lib/ai/research/research_memory.dart)首次回填静默。开启后，修订或最近 24 小时的新事件可触发通知，同一智能体两次通知间隔超过 8 小时。

## 报告自动化

[计划](../../lib/ai/core/report_schedule.dart)按智能体和报告类型分别保存本地时间、每日或每周、启用时间和完成提醒。自动生成默认关闭。后台调度不保证准点。密钥不可用（如 iOS 锁屏）或没有 Pro 权益时不发起付费请求。

```mermaid
flowchart TD
    A["系统唤醒、回到前台或前台定时检查"] --> B["检查最近到期时间、权益与模型"]
    B --> C["SQLite 按智能体、类型和时间去重"]
    C --> D["资讯：每个来源的标题"]
    C --> E["综合：各来源最新有效资讯报告"]
    C --> F["趋势：跟踪主题或全部，对比两个 90 天周期"]
    D & E & F --> G["跳过空输入和未变化的输入"]
    G --> H["复核配置，复用报告生成、缓存和限额"]
    H --> I["保存新报告，按类型选择是否通知"]
```

[自动任务](../../lib/ai/research/report_automation.dart)按资讯、综合、趋势顺序检查。自动综合只用现有资讯报告及允许共享的笔记和评价，不补生成资讯报告。每次只补最近一期，已启用的任务不会追溯启用前的时间。完成提醒同样适用于手动生成。

## 从快讯到报告

```mermaid
flowchart TD
    A["用户获取报告"] --> B["按来源分组，合并关联股票"]
    B --> C["模型分批筛选标题"]
    C -->|无匹配| D["跳过该来源"]
    C -->|每源默认最多 8 条| K{"开启深度研究且未命中缓存？"}
    K -->|否| E["生成或复用资讯报告"]
    K -->|是| L{"有搜索或原文工具且剩余额度足够？"}
    L -->|是| M["调用原厂工具并核对原文网址"]
    L -->|否| N["设备读取入选文章，核对标题并提取正文"]
    M -->|缺少原文| N
    M -->|已读取| E
    N -->|有节选则附上，否则标明证据限制| E
    E --> F["逐段校验正文和引用"]
    F --> G["保存或复用资讯报告"]
    G -->|首页获取| H["汇总有效资讯报告，重排引用编号"]
    H --> I["模型选择性引用，逐段校验综合分析"]
    I --> J["保存综合报告、引文和来源报告关联"]
```

1. [筛选](../../lib/ai/models/research_models.dart)由模型判断相关性。本机不按股票关键词剔除资讯。每批最多 32 条，提供编号、域名、标题及股票名称和代码。筛选阶段不查原文，返回编号须有效且不重复。每源默认最多保留 8 条。深度研究设为 9–20 篇时，筛选上限同步提高。合并后超过上限再筛选。
2. **资讯报告**加入发布时间、App 语言和地区。查看报告时，[iOS 26 及以上](../../ios/Runner/ExploreBridge.swift)可用已安装的离线语言包翻译标题和结论，不改写归档或引文。预置智能体默认开启深度研究，空白新建默认关闭。开启后按下方流程补充原文。
3. [综合分析](../../lib/ai/models/report_synthesis.dart)至少需要一份有效资讯报告。即使只有一个来源也生成综合报告，命中缓存时复用。每段至少引用一条输入证据。模型可略过无关或重复的来源。来源报告关联保留全部输入，资讯关联只计实际引用。

[预置提示词](../../lib/ai/core/research_agent.dart)可按智能体修改。角色提示词贯穿筛选和分析，资讯报告、综合报告和趋势回顾各用独立提示词。趋势回顾由回顾请求标识，选择全部时间时无需分期。每次生成前解析预置与自定义提示词，筛选、缓存和模型请求共用同一份文本。`report_prompts` 保存当次角色和任务提示词原文，综合请求不会转发资讯报告的提示词快照。报告要求说明证据与不确定性，避免买卖、仓位和择时建议。

[手动报告任务](../../lib/ai/research/manual_report.dart)由共享的 ResearchDesk 按智能体 ID 管理。综合报告补拉快讯、资讯筛选、趋势分析和保存不依赖页面生命周期。重新进入时复用任务、计时器和取消操作，恢复对应资讯源或趋势主题与时间范围。离开后完成的报告可从探索页打开，不抢占当前页面。任务状态仅保存在进程内，已保存的报告保留在 SQLite。

[生成进度](../../lib/widgets/explore/report_progress.dart)按实际筛选批次、原文读取、报告生成和保存更新。计时使用单调时钟，每秒只刷新耗时标签。新报告的 `elapsedMs` 记录从任务开始到写入前的耗时。综合报告包含刷新和各来源处理时间，过程中生成的资讯报告按来源单独计时。该字段不参与模型请求或缓存匹配。

## 联网与输出约束

[能力表](../../lib/ai/models/model_capabilities.dart)按原厂、型号和协议匹配。所有配置在深度研究中均可由设备补读原文。

| 预置模型 | 原厂联网工具 | 输出约束 |
|---|---|---|
| OpenAI、Claude | 搜索、读取原文 | JSON Schema |
| xAI、[Kimi K3 系列](https://platform.kimi.ai/docs/api/responses) | 搜索 | JSON Schema |
| [Gemini](https://ai.google.dev/api/generate-content) | URL Context 读取指定原文 | JSON Schema |
| [DeepSeek Flash](https://api-docs.deepseek.com/guides/web_tools/) | 搜索、读取原文 | JSON 对象 |
| DeepSeek V4 Pro | 无 | JSON 对象 |
| [智谱 BigModel](https://docs.bigmodel.cn/cn/guide/tools/web-search)、[Z.ai](https://docs.z.ai/guides/tools/web-search) 的 GLM-5.4、5.3、5.3-Flash | 搜索 | JSON 对象 |
| Z.ai 的 GLM-5.1、4.7 和 [Qwen 3.7](https://www.alibabacloud.com/help/en/model-studio/web-search) | 搜索 | 提示词 |
| 其他预置型号和自定义 HTTPS | 无 | 提示词 |

[响应解析](../../lib/ai/models/model_response.dart)按协议合并同一回答的正文片段，排除思考过程和工具数据。筛选与报告统一请求包含 `items` 的 JSON 对象。也接受完整数组和 Markdown 代码块，兼容返回的数组不计入结构化能力验证。模型明确标记截断时拒绝保存。没有有效引文、数字缺少依据或综合报告漏引来源时，整份报告不写入缓存，不自动重试。

连接测试只验证文本请求。结构化结果通过解析、工具返回有效摘要且网址匹配时，分别记录对应能力。缓存和设备补读不计入验证。SQLite 按配置保存标记，更换密钥或删除配置后清除。

- **来源校验**　智谱与 Z.ai 核对 `web_search[].link`，Kimi 和 Qwen 核对已完成搜索的 `action.sources`。Gemini 只采纳首个候选中读取成功的链接。依据 [Google 搜索使用条款](https://ai.google.dev/gemini-api/terms#grounding-with-google-search)，报告不使用 Google Search 结果。
- [检索](../../lib/ai/models/web_research.dart)只使用编号、公开标题、域名、日期和文章链接。工具返回的网址须与入选链接相同。仅搜索引用不计入原文篇数。笔记、评价、关联股票和用户提示词不进入搜索。筛选、综合、趋势回顾及资讯刷新不调用搜索。
- [读取上限](../../lib/ai/core/research_limits.dart)由智能体保存。按模型排序取每源前 1–20 篇合规链接，保留原引用编号。原厂搜索和设备补读共用这批链接。每篇传给分析模型的节选上限可选 200–12,000 个字符，默认每源 8 篇、每篇 1,200 字。两项设置参与深度研究的缓存键。标题筛选缓存按实际筛选上限区分。原厂工具返回简短摘要，节选字数上限不要求模型扩写。
- [设备读取](../../lib/ai/feeds/article_reader.dart)只请求入选的公开 HTTPS 文章，不带查询参数、密钥或 Cookie，不跟随重定向。并发 2，每篇限 750 KB、5 秒。每批开始 10 秒后不再启动新请求。标题匹配后按智能体的字数上限提取正文，跳过受限页面。节选仅供本轮分析，报告保存原文篇数。缺少正文时要求模型区分标题推断与检索引用。
- **失败处理**　工具返回 400、404、422 或无法解析时尝试设备补读。认证失败、限流等错误按请求失败处理。报告须为完整 JSON。逐段检查非空正文和引用编号，缺失、重复、越界的引用会使该段失效。跳过重复段落、照抄标题和夹带网址的段落，只缓存和保存有效分析。没有有效段落时提示首个失败原因。
- **内容约束**　提示词要求数字有证据支持，允许引用原文节选中的数据。系统提示词禁止投资建议。本机不按交易关键词、标题数字、段数或单段字数拦截。

## 调用与费用

[ModelCalls](../../lib/ai/models/model_calls.dart) 合并并发的相同请求。缓存按智能体和实际请求内容区分，每个智能体最多 64 项，[有效期 24 小时](../../lib/ai/core/research_limits.dart)。命中缓存不扣次数。

未命中时检查密钥、[限流](../../lib/ai/core/research_failure.dart)和额度。共享模型配置的智能体共用每日或累计额度，默认不限。连接测试也计次。发送前在事务中扣一次，失败或超时（45 秒）不退回。HTTP 429 默认冷却 60 秒，429 和 503 支持 `Retry-After`。

连接测试、标题筛选、联网工具请求和报告生成共用[用量解析](../../lib/ai/models/model_tokens.dart)。收到响应后先记录厂商返回的输入与输出 Token，再校验内容。SQLite 按模型配置只保存当日与累计汇总、返回用量的请求数。缓存命中不计费、不计量，缺失用量不估算。

例如，两个来源各 20 条标题，均有入选且无缓存，生成综合报告需要 5 次调用，包括两次筛选、两次资讯分析和一次综合。启用深度研究后，每个来源最多增加一次原厂工具请求。只剩一次额度时跳过工具调用，保留给该来源的分析。厂商还可能按工具使用次数收费。

[模型目录](../../lib/ai/models/model_catalog.dart)在本地定义原厂、型号、HTTPS 地址和协议。预置配置只保存厂商和型号，不能覆盖请求地址。密钥与厂商、型号、地址和协议绑定。测试连接、筛选标题和生成报告共用同一请求路径，不跟随重定向。

自定义接入需填写型号和 HTTPS 基础地址，选择协议并测试通过。基础地址包含 API 版本，客户端追加以下路径。

| 请求协议 | 基础地址之后的路径 | 认证方式 |
|---|---|---|
| Chat Completions | /chat/completions | Bearer |
| Responses | /responses | Bearer |
| Messages | /messages | x-api-key |
| generateContent | /models/{model}:generateContent | x-goog-api-key |
| [Bedrock Converse](https://docs.aws.amazon.com/bedrock/latest/userguide/api-keys-use.html) | /model/{model}/converse | Bedrock API Key，Bearer |

## 长期记忆如何参与下一次分析

```mermaid
flowchart TD
    R["原报告和引用的资讯"] -->|在报告中添加| A["关联笔记"]
    A -->|长期记忆默认开启，可逐条关闭| B["笔记正文"]
    C["历史报告与评价"] -->|同一模型且允许分享，新评价默认开启| D["最近三条评价、评论和对应首条结论"]
    B --> E["首页综合分析"]
    D --> E
    F["本次资讯报告与引文"] --> E
    E --> G["保存报告、来源报告关联和笔记版本"]
    G --> C
    C -->|同一关键词的最近报告| H["按实际引用的事件编号回查最新版本"]
    I["本期与上期归档"] --> J["合并去重，最多 8 条"]
    H --> J
    J --> K["趋势回顾"]
```

**首页综合报告**由[手动报告任务](../../lib/ai/research/manual_report.dart)读取[已分享笔记](../../lib/ai/core/research_runtime.dart)和[授权评价](../../lib/ai/research/research_journal.dart)。笔记和评价用于提出待验证的问题，只有本次公开资讯可作为引文。保存笔记或评价不会触发请求。切换模型会关闭笔记分享。评价按模型配置匹配，切回原配置后仍可使用。清除研究记忆会删除归档、跟踪词、刷新记录和模型缓存，撤销评价分享，保留笔记分享设置。

[笔记详情](../../lib/widgets/explore/note_details.dart)用智能体 ID 与报告创建时间定位原报告，再按笔记 ID 查找引用该笔记的综合报告。文章按链接和标题去重。SQLite 在同一事务中删除原报告及其自建笔记。综合报告记录参与分析的笔记 ID 和版本，不复制笔记正文。编辑保留 ID，删除后重建会生成新 ID。复用缓存仍核对版本关联。

**报告类型**由已有记录判断。有趋势回顾数据的是趋势报告，其余带来源 ID 的是资讯报告，其余为综合报告。历史报告和关联报告共用筛选与计数。

**关联筛选**按当前智能体的报告引文去重，跨修订版本匹配同一事件。证据时间线在 SQLite 分页前筛选，主题快讯按当前时间范围筛选。两者都不改变模型输入。

**趋势回顾**在[本机检索](../../lib/ai/research/research_memory.dart)关键词，比较本期和等长上期，选择全部时间时不分期。先取本期 3 条、上期 2 条，再从最近同词报告的实际引文中回查最多 2 条仍匹配的最新事件，用其余结果补足。[回顾入口](../../lib/widgets/explore/explore_memory.dart)跳过标题筛选，直接分析公开事件。检索词、旧报告正文、笔记和评价不随回顾请求发送。

## 本地存储

[SQLite](../../lib/ai/storage/research_database.dart) 位于应用支持目录 `explore/v4/research.sqlite`，包含 19 张业务表和 1 张 FTS5 全文检索虚拟表。数据库操作在独立 isolate 中执行，研究记录不参与资产同步或导出。

首次启用新库时直接建表，旧内测库不导入、不覆盖。数据库版本与资产备份格式相互独立。

| 数据 | 表 | 用途 |
|---|---|---|
| 全局配置 | `settings`、`feed_library`、`model_library` | 初始化状态、资讯源库和模型配置 |
| 智能体 | `researchers`、`agent_stocks`、`feeds` | 研究设置、有序股票列表和订阅 |
| 自动任务 | `report_jobs` | 最近执行时段及各来源或主题的输入摘要 |
| 采集与检索 | `checkpoints`、`evidence`、`watches`、`search_index` | 刷新进度、资讯修订、跟踪词和全文检索 |
| 研究记录 | `reports`、`report_prompts`、`report_feedback`、`report_evidence`、`report_relations`、`notes` | 报告、提示词、评价、引文、来源关系和笔记 |
| 用量与缓存 | `model_usage`、`model_tokens`、`model_cache` | 按模型统计次数和 Token，按智能体隔离缓存 |

```mermaid
erDiagram
    researchers ||--o{ report_jobs : "按类型和输入去重"
    researchers ||--o{ agent_stocks : "按选择顺序关联"
    reports ||--o| report_prompts : "生成时的提示词"
    reports ||--o| report_feedback : "当前评价"
    reports ||--o{ report_evidence : "当时的资讯版本"
    reports ||--o{ report_relations : "综合报告"
    reports ||--o{ report_relations : "参与汇总的资讯报告"
```

- `agent_stocks` 按智能体保存股票 ID、代码、名称、别名和顺序。删除智能体时一并删除。
- [报告存储](../../lib/ai/storage/report_store.dart)在同一事务中写入 `reports`、提示词、资讯和来源关系。修改评分或评论只更新 `report_feedback`。清除长期记忆会撤销评价共享，保留评价内容。
- `report_evidence` 保存分析时的标题、链接、发布时间、版本和引用段落序号。仅有段落引用的资讯计入关联报告。取消订阅或清除 `evidence` 后仍能查看报告中的原始引文。
- `report_relations` 按汇总顺序记录实际使用的资讯报告。删除任一端时级联删除对应关系，另一端的报告及引文保留。复用历史综合报告前核对来源报告及笔记版本。来源报告的本机主键不发给模型。
- 报告以智能体 ID 和微秒级创建时间为联合主键。加载历史时一次联查正文、提示词和评价，再按顺序批量读取资讯和来源关系。写入时引用缺失或来源报告不属于该智能体，整笔事务回滚。
- [模型密钥](../../lib/ai/storage/research_credential.dart)在 iOS 使用仅本机解锁时可读的钥匙串，在 Android 使用 Keystore 密钥加密。SQLite 不保存明文密钥。

## 扩展

- 新订阅格式实现 [FeedProtocol](../../lib/ai/feeds/protocols/feed_protocol.dart)，注册到 `FeedProtocols.standard`，补充[协议测试](../../test/explore_protocols_test.dart)。新增原厂模型在 [ModelService](../../lib/ai/models/model_catalog.dart) 中登记，新协议还需实现认证、连接测试、请求编码及响应校验。
