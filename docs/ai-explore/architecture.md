# AI 投研架构

[智能体](../../lib/ai/core/research_agent.dart)关联全局资讯源、已验证的模型和可选股票。每个智能体独立保存研究记录。设备直接请求资讯站点和模型服务，iAssets 无中转服务器。

## 智能体目录

首次进入 AI 投研时，若 SQLite 尚无 `initialized` 标记，按[默认配置](../../lib/ai/feeds/starter_agents.dart)创建美股宏观和四个行业智能体。写入事务内再次检查标记，一并保存智能体、新增来源和标记。删除全部智能体仍保留标记。后台任务只读已保存的名单，示例模式独立加载模拟数据。

「＋」菜单分为自定义、从预置模板创建和复制已有智能体。后两项各自筛选来源，选定后将配置传给同一编辑页。预置模板目录按[公司清单](../../assets/explore/us_agents.json)中的上市代码关联[本地来源索引](../../lib/ai/feeds/company_sources.dart)。选择公司时才解析来源，将研究重点写入角色提示词的默认值。保存时生成独立 ID，智能体和新增资讯源在同一事务写入。取消不写库，删除不改模板。

## 快讯采集

```mermaid
---
config:
  flowchart: {padding: 8, nodeSpacing: 28, rankSpacing: 38}
---
flowchart TB
    subgraph check["按来源检查刷新条件"]
        direction LR
        A[自动到期] --> C[查共享响应]
        B[手动刷新] --> C
    end
    subgraph fetch["按站点限流"]
        direction LR
        D[检查冷却期] -->|可请求| E[合并排队] --> F[获取并解析]
    end
    subgraph save["归档与提醒"]
        direction LR
        G[复核任务] -->|有效| H[写入修订] --> I[检查通知条件]
    end
    check -->|未命中| fetch
    fetch -->|成功| save
    check -->|命中| save
```

- 全局库从预置目录中选取标记为 `starter` 的 180 个来源。SQLite 用 `library-starters-v1` 标记本次补充，保留原有订阅和自定义来源，不恢复已删除的原始模板来源。后续启动不重复添加。
- 打开投研时按智能体和来源检查 SQLite 成功时间，新建智能体默认间隔 3 小时，首次创建预置智能体后即注册后台任务。选择「打开时」不安排后台资讯刷新，复用 24 小时内的结果。失败保留旧数据，本次运行中自动重试至少间隔 10 分钟。示例、已暂停或无来源时不自动请求。刷新不调用模型。
- 首次同步后，最近 24 小时发布的新资讯或已有资讯更正会写入 `checkpoints.unread_at`，按智能体和来源独立记录。股票页角标读取本地状态。Pro 用户下拉刷新时，独立检查定时资讯源，合并并发检查，复用定时刷新缓存和限流规则，跳过报告调度。展开来源只清除对应批次。主动选择智能体时，在同一事务内按智能体、来源和未读时间逐项清除点击时已有的标记，保留之后的新批次。智能体角标在各自范围内按规范化 URL 去重，股票页和 App 图标跨智能体去重。系统通知权限和通知间隔不影响股票页未读来源计数。iOS 按规范化 URL 去重后串行更新主屏幕角标，最后一个未读来源已读或 Pro 权益失效时清零。
- 订阅和归档仍按分类与地址识别。请求、缓存和角标按规范化 URL 共享。统一主机大小写、默认端口、根路径和路径点段，保留路径大小写、非根尾斜线、查询参数及顺序。同一引擎合并在途请求，内存最多保留 16 份响应。SQLite 按 `checkpoints.feed_key` 检索其他订阅的最近成功批次，通过 `batch`、`publisher_ids` 和 `evidence` 恢复文章及摘要，按接收方分类和原始地址重建事件 ID。已有记录下次成功刷新后参与共享。沿用原获取时间，删除最后一份关联归档后不再复用。手动刷新只复用 1 小时内的手动成功批次。此期间再次手动刷新，跳过已成功的来源，只请求失败或尚未请求的来源。
- [请求队列](../../lib/ai/feeds/feed_pacer.dart)每个引擎最多并发两个站点，启动间隔至少 350 毫秒。同一主机串行，至少间隔 1.5 秒。GDELT 排在普通来源之后。[共享限流](../../lib/ai/feeds/feed_throttle.dart)通过 SQLite 事务为不同引擎的 GDELT 请求预留 15～20 秒随机间隔。等待和联网都在事务外。
- 按主机共享 429 和带 Retry-After 的 503 冷却期，重启后仍有效。GDELT 返回限流文本也按 429 处理，连续限流分别等待 5、15、30、60 分钟，后续保持 60 分钟。服务端要求更久时取更长时间。成功获取并解析后重置次数。冷却期间可读缓存，不阻塞其他来源，不会自动调用付费模型替代资讯源。
- [ResearchDesk](../../lib/ai/research/research_desk.dart)在前台补跑到期任务。后台由 [iOS BGAppRefreshTask](../../ios/Runner/ExploreBridge.swift) 或 [Android WorkManager](../../lib/task/profit_task.dart) 调度。关闭自动刷新不影响手动刷新、报告计划或通知。
- [FeedSource](../../lib/ai/feeds/feed_source.dart) 仅请求公开 HTTPS 地址，拒绝重定向。超时 8 秒，GDELT 为 20 秒。响应上限 1,500,000 字节，最多解析 200 条，支持 RSS、RDF、Atom 和 JSON Feed。
- [归档](../../lib/ai/research/research_memory.dart)按来源 ID 和 GUID 识别事件，缺少 GUID 时用原文链接。内容变化保留修订。研究资讯按智能体和来源各保留最近 250 条，刷新与重启均按发布时间降序、事件 ID 升序排列。列表只加载资讯元数据，打开详情时从 SQLite 读取摘要和修订。历史检索使用完整归档。
- [更新通知](../../lib/ai/research/research_memory.dart)首次回填静默。开启后，修订或最近 24 小时的新事件可触发通知。[批次汇总](../../lib/ai/research/research_alerts.dart)按规范化文章地址、标题和摘要的组合哈希去重，只统计开启提醒的智能体。SQLite 事务为同一设备预留 8 小时提醒间隔，前后台共用。已通知的相同内容 24 小时内不重复提醒。系统拒绝时撤销本次预留，保留归档和未读状态。

## 报告自动化

[计划](../../lib/ai/core/report_schedule.dart)按智能体和报告类型分别保存本地时间、每日或每周、启用时间和完成提醒。自动生成默认关闭。后台调度不保证准点。密钥不可用（如 iOS 锁屏）或没有 Pro 权益时不发起付费请求。

```mermaid
---
config:
  flowchart: {padding: 8, nodeSpacing: 28, rankSpacing: 38}
---
flowchart TB
    subgraph schedule["系统唤醒或前台检查"]
        direction LR
        A[取最近到期任务] --> B[核对权益与模型] --> C[任务去重]
    end
    subgraph inputs["按顺序检查各类任务"]
        direction LR
        D[资讯 · 各源快讯] --> E[综合 · 已有资讯报告] --> F[趋势 · 主题样本]
    end
    subgraph run["跳过空输入和未变化的任务"]
        direction LR
        G[材料与记忆] -->|有变化| H[检查缓存与额度] --> I[生成并按需提醒]
    end
    schedule --> inputs --> run
```

[自动任务](../../lib/ai/research/report_automation.dart)按资讯、综合、趋势顺序检查。自动综合只用现有资讯报告及允许共享的笔记和评价，不补生成资讯报告。每次只补最近一期，已启用的任务不会追溯启用前的时间。同一轮自动任务按智能体、报告类型和报告 ID 去重，按类型汇总为一条通知。手动生成只在后台完成时提醒。两者均遵守各智能体的分类型开关，缓存命中不提醒。

## 研究目标与证据检查

[研究目标](../../lib/ai/core/research_agent.dart)与角色提示词一起解析，参与标题筛选、报告请求、缓存指纹和提示词快照。名称只在本机使用。检索工具不接收目标或私人记忆。自动任务按模型、语言、目标、对应任务提示词、关联股票、有效读取设置、材料和记忆判断是否跳过。

[综合报告来源选择](../../lib/ai/research/combined_sources.dart)按每源入选资讯中的最新发布时间取前 N 个来源，N 默认为 10，最高为 20。同一时间优先关联顺序靠前的来源。手动生成超限时，先按各来源最新候选的发布时间降序筛选标题。若后续候选即使全部相关也无法入选，提前停止。无匹配的来源不占名额，只有入选来源才进入原文读取和分析。自动生成在各来源最新有效资讯报告中按同一规则选取，不补做资讯报告。最终按关联顺序汇总，稳定分批和缓存键。

[生成前检查](../../lib/ai/research/report_cache.dart)只读本机索引。综合报告逐个核对来源和已选材料，再匹配最终汇总。候选变化但尚未筛选时，不承诺免费命中。

[证据检查](../../lib/ai/research/report_audit.dart)只统计实际引用。来源已更正、缺少比较期引用、只有标题或材料类型未知时显示证据不足。至少两个域名且至少一半引用有原文材料时显示覆盖较广，其余显示有限。该指标不表示事实正确率。按同一智能体、语言、类型、来源或趋势主题与周期，比较前一份报告的引用 ID 和版本。

## 从快讯到报告

**资讯报告**

```mermaid
---
config:
  flowchart: {padding: 8, nodeSpacing: 28, rankSpacing: 38}
---
flowchart TB
    subgraph selectNews["逐源筛选 · 无匹配则跳过该源"]
        direction LR
        A[合并关联股票] --> B[检查入选列表] -->|未命中或重做| C[模型分批筛选]
    end
    subgraph match["检查资讯报告缓存"]
        direction LR
        D[入选资讯与记忆] --> E[匹配分析请求] -->|可复用| F[返回原报告]
    end
    subgraph writeNews["生成资讯报告"]
        direction LR
        G[准备文章材料] --> H[模型分析] --> I[逐段校验并保存]
    end
    selectNews -->|有入选资讯| match
    match -->|未命中或重做| writeNews
```

**综合报告**

```mermaid
---
config:
  flowchart: {padding: 8, nodeSpacing: 28, rankSpacing: 38}
---
flowchart TB
    subgraph collect["收集有效资讯报告"]
        direction LR
        A[手动按需补做] --> C[重排引用编号]
        B[自动只取已有报告] --> C
    end
    subgraph reuse["核对来源报告、记忆与分析请求"]
        direction LR
        D[查综合报告缓存] -->|可复用| E[打开原报告]
    end
    subgraph merge["综合分析"]
        direction LR
        F[按需分批汇总] --> G[加入笔记与评价] --> H[校验并保存关联]
    end
    collect --> reuse
    reuse -->|未命中或重做| merge
```

1. [筛选](../../lib/ai/models/research_models.dart)由模型判断相关性。本机不按股票关键词剔除资讯。每批最多 32 条，提供研究目标、编号、域名、标题及股票名称和代码。筛选阶段不查原文，返回编号须有效且不重复。每源默认最多保留 8 条。深度研究设为 9–20 篇时，筛选上限同步提高。普通模式合并后超限，由模型复筛。深度模式让模型返回每批所有相关条目的编号，合并后按发布时间从新到旧截取，同一时间保留入选顺序。
2. **资讯报告**加入发布时间、App 语言和地区。查看报告时，[iOS 26 及以上](../../ios/Runner/ExploreBridge.swift)可用已安装的离线语言包翻译标题和结论，不改写归档或引文。预置智能体默认开启深度研究，空白新建默认关闭。开启后按下方流程补充原文。
3. [综合分析](../../lib/ai/models/report_synthesis.dart)至少需要一份有效资讯报告。即使只有一个来源也生成综合报告，命中缓存时复用。每段至少引用一条输入证据。模型可略过无关或重复的来源。来源报告关联保留全部输入，资讯关联只计实际引用。

[预置提示词](../../lib/ai/core/research_agent.dart)可按智能体修改。角色提示词贯穿筛选和分析，资讯报告、综合报告和趋势回顾各用独立提示词。趋势回顾由回顾请求标识，选择全部时间时无需分期。每次生成前解析预置与自定义提示词，筛选、缓存和模型请求共用同一份文本。`report_prompts` 保存当次角色和任务提示词原文，综合请求不会转发资讯报告的提示词快照。报告要求说明证据与不确定性，避免买卖、仓位和择时建议。

[提示词清单](prompts.md)包含各阶段实际指令、模拟输入及更新命令。

**内置分析规则**由 [BriefProvider](../../lib/ai/models/research_models.dart) 统一组装，所有模型协议共用。标题筛选关注盈利能力、现金流、财务稳健性、竞争地位和行业周期。分析时只解释证据最充分的影响路径。

| 范围 | 分析重点 |
|---|---|
| 公司 | 需求、定价、竞争或管理决策如何影响营收、利润率、现金流或债务 |
| 行业 | 供需、价格周期和技术替代 |
| 宏观 | 利率、通胀、汇率或政策如何影响成本、融资或需求 |

资讯报告区分事件日与发布日期。综合报告按证据质量处理冲突，重复报道不算独立验证。趋势报告用可比样本判断延续、增强、减弱或反转，单一事件不足以确立趋势。仅在请求含相关历史观点时，才依据本次证据说明哪些观点获得支持、被推翻或仍无法验证。后续观察指标必须有依据，不虚构阈值。中间汇总只提炼事实与分歧，保留证据编号。

[手动报告任务](../../lib/ai/research/manual_report.dart)由共享的 ResearchDesk 按智能体 ID 管理。综合报告补拉快讯、资讯筛选、趋势分析和保存不依赖页面生命周期。重新进入时复用任务、计时器和取消操作，恢复对应资讯源或趋势主题与时间范围。离开后完成的报告可从探索页打开，不抢占当前页面。任务状态仅保存在进程内，已保存的报告保留在 SQLite。

[生成进度](../../lib/widgets/explore/report_progress.dart)按实际筛选批次、原文读取、报告生成和保存更新。计时使用单调时钟，每秒只刷新耗时标签。新报告的 `elapsedMs` 记录从任务开始到写入前的耗时。综合报告包含刷新和各来源处理时间，过程中生成的资讯报告按来源单独计时。该字段不参与模型请求或缓存匹配。

## 原文缓存与摘要

```mermaid
---
config:
  flowchart: {padding: 8, nodeSpacing: 28, rankSpacing: 38}
---
flowchart TB
    subgraph lookup["深度研究 · 篇数内的合规链接"]
        direction LR
        A[查共享缓存] -->|命中| B[按字数上限取用]
    end
    subgraph readPage["补充原文"]
        direction LR
        C[工具与额度] -->|可用| D[原厂工具]
        D -->|缺原文| E[本机读取]
        C -->|不可用| E
    end
    subgraph material["按可用材料取舍"]
        direction LR
        F[原文节选] -->|缺失| G[订阅摘要] -->|缺失| H[仅用标题]
    end
    lookup -->|未命中且不在冷却期| readPage
    readPage --> material
    lookup -->|命中或冷却| material
```

- [输入准备](../../lib/ai/storage/article_cache.dart)按入选顺序保留编号。普通模式只附已有订阅摘要，每条最多 600 个 Unicode 码点。预置、搜索和受发布方规则限制的来源不提取订阅摘要。资讯和趋势报告、来源选择和自动任务的缓存键包含订阅摘要的哈希值。即使时间戳不变，更正摘要也会使旧缓存失效。
- 深度模式按来源限制篇数。趋势分析在取样后最多选 20 个合规链接，节选和摘要平分 24,000 字上限。原厂工具核对网址并确认读取页面，或设备核对标题并提取正文后，才标为原文，否则使用订阅摘要，再退到标题。搜索引用不作为正文。鉴权和模型限流错误仍向用户提示。
- 同一设备按链接、标题、资讯版本和订阅摘要内容匹配，跨智能体和模型复用。SQLite 事务只负责认领和读写，网络在事务外执行。请求占用最多 120 秒，其他任务最多等待 90 秒。未取得正文的条目冷却 15 分钟，成功结果不设时间期限。命中时按当前上限截短，不为增加字数重新获取。
- [本机文件](../../lib/ai/storage/article_files.dart)位于 `explore/v4/articles/`。仅保留公开节选或已确认读取的工具摘要，按最近使用顺序最多保留 16 MiB 和 2,048 个索引项。删除归档时移除对应引用，最后一个引用移除时清理文件。缓存缺失后按需重取。
- 报告快照和请求缓存按输入顺序保存原文、摘要、仅标题的分类，不复制正文。综合报告沿用最终汇总输入的分类。正文引用数单独计算。旧报告缺少分类时不推测。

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

[响应解析](../../lib/ai/models/model_response.dart)按协议合并同一回答的正文片段，排除思考过程和工具数据。筛选与报告统一请求包含 `items` 的 JSON 对象。也接受完整数组和 Markdown 代码块，兼容返回的数组不计入结构化能力验证。模型明确标记截断时拒绝保存。无有效段落时不写入缓存，不自动重试。

连接测试只验证文本请求。结构化结果通过解析、工具返回有效摘要且网址匹配时，分别记录对应能力。缓存和设备补读不计入验证。SQLite 按配置保存标记，更换密钥或删除配置后清除。

- **来源校验**　智谱与 Z.ai 核对 `web_search[].link`，Kimi 和 Qwen 核对已完成搜索的 `action.sources`。Gemini 只采纳首个候选中读取成功的链接。依据 [Google 搜索使用条款](https://ai.google.dev/gemini-api/terms#grounding-with-google-search)，报告不使用 Google Search 结果。
- [检索](../../lib/ai/models/web_research.dart)只使用编号、公开标题、域名、日期和文章链接。工具返回的网址须与入选链接相同。仅搜索引用不计入原文篇数。笔记、评价、关联股票和用户提示词不进入搜索。仅深度资讯和深度趋势分析可调用工具。标题筛选、综合汇总和资讯刷新不调用搜索。
- [读取上限](../../lib/ai/core/research_limits.dart)由智能体保存。资讯报告从入选条目中、趋势报告从所选周期的样本中，按发布时间从新到旧选取合规链接，每源最多 1–20 篇。时间相同保留原顺序，引用编号不变。先选链接再查缓存，旧缓存不挤占新文章的名额。原厂搜索和设备补读共用这批链接。每篇传给分析模型的节选上限可选 200–12,000 个字符，默认每源 8 篇、每篇 1,200 字。两项设置参与深度研究的缓存键。标题筛选缓存按实际筛选上限区分。原厂工具返回简短摘要，节选字数上限不要求模型扩写。
- [设备读取](../../lib/ai/feeds/article_reader.dart)只请求入选的公开 HTTPS 文章，不带查询参数、密钥或 Cookie，不跟随重定向。并发 2，每篇限 750 KB、5 秒。每批开始 10 秒后不再启动新请求。标题匹配后按智能体的字数上限提取正文，跳过受限页面。仅保存可用节选，不保存网页 HTML。
- **失败处理**　工具返回 400、404、422 或无法解析时尝试设备补读。认证失败、限流等错误按请求失败处理。报告须为完整 JSON。逐段检查非空正文和引用编号，缺失、重复、越界的引用会使该段失效。跳过重复段落、照抄标题和夹带网址的段落，只缓存和保存有效分析。没有有效段落时提示首个失败原因。
- **篇幅**　标题筛选只返回编号。原厂工具每篇只写一句事实摘要，要求不超过 240 个字符。资讯、趋势和中间汇总最多 3 段，最终综合最多 4 段。每段 1–2 句，保留证据编号，不强求写满。篇幅由提示词控制，解析时不截断有效段落。
- **内容约束**　提示词要求数字有证据支持，允许引用原文节选中的数据。系统提示词禁止投资建议。本机不按交易关键词、标题数字、段数或单段字数拦截。

[报告数据与缓存规则](report-data.md)按操作列出何时刷新资讯源、读取摘要和原文，以及何时重新调用模型。

## 调用与费用

手动与自动报告共享本机缓存，按智能体和输入内容匹配，无固定过期时间。命中不扣次数。资讯源刷新间隔和网络限流独立计算。

- `ResearchAgent.reuseReports` 默认开启，随智能体保存和复制。关闭时仅手动请求的目标报告跳过历史报告和模型分析结果缓存。标题筛选、综合报告依赖的资讯报告及中间摘要继续复用。成功后更新缓存，失败保留原结果。自动任务不受此开关影响。
- [报告缓存](../../lib/ai/research/report_cache.dart)在 `model_cache` 中用 `report:` 前缀保存历史报告 ID 或筛选成功但无匹配的标记。报告与索引在同一事务中写入。复用前检查资讯版本和任务授权，不重复写入历史或发送提醒。
- 首页综合分析按来源检查 `report:source:` 索引。它随资讯报告保留。先匹配完整候选集、股票、模型、语言、提示词和深度研究参数。候选变化后重新筛选，入选资讯及分析请求相同则更新索引、复用原报告。每个来源只保留最近一次筛选无匹配的标记，新筛选结果会替换它。删除报告、移除来源或清除资讯归档时删除对应索引。
- 综合报告先按来源报告 ID、模型、语言、股票、提示词、共享笔记版本和评价查缓存。未命中时按来源顺序每组最多 8 份。每组序列化后的分析内容超过 24,000 个 UTF-16 代码单元且多于两份时，对半拆分。单份直接传递，其余组分别生成摘要，逐层合并。此阈值用于分批，不是模型的上下文上限。
- 中间摘要按实际请求和证据版本以 `batch:` 前缀独立缓存，每个智能体保留最近 256 项，不占常规请求的 64 项额度。每层只传递有原始资讯引用的结论。中间摘要不进入历史，最终报告保留全部输入报告关联。综合汇总的共享记忆只加入最终请求，资讯和趋势分析另按各自范围选择。
- 趋势报告匹配主题、周期、分期统计和实际请求，单纯查看时间变化不触发重算。
- [ModelCalls](../../lib/ai/models/model_calls.dart) 合并并发的相同请求。每个智能体另保留最近 64 项标题筛选和分析结果，淘汰这些结果不会移除报告索引。

[报告共享授权](../../lib/ai/storage/research_credential.dart)使用 SQLite 的 `settings` 表，以授权文案版本和模型账户标识为键。标识区分厂商、型号、基础地址和协议。默认无授权，连接测试和验证标记均不能替代授权。清除验证时一并移除授权。

手动任务在缓存未命中、准备调用模型时才向前台请求授权。取消后结束任务。定时任务在占用执行时段前检查授权，缺失时跳过。标题筛选、原文工具、分批汇总和最终分析共用授权检查，排队期间撤回会阻止后续调用。

缓存命中不排队。同一 Dart isolate 内，共用模型配置的远程请求串行发送，启动间隔至少 350 毫秒。轮到发送时复查授权和冷却状态，取消或冷却中的请求不扣次。可选联网检索在扣次事务内为分析保留最后一次额度。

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
---
config:
  flowchart: {padding: 8, nodeSpacing: 28, rankSpacing: 38}
---
flowchart TB
    subgraph scope["在当前智能体内匹配历史报告"]
        direction TB
        A[资讯 · 同源]
        B[趋势 · 股票、主题或引文]
        C[综合 · 全部]
    end
    subgraph shared["按原报告筛选共享内容"]
        direction LR
        D[笔记正文与版本] --> F[计算记忆指纹]
        E[当前模型最近三条匹配评价] --> F
    end
    subgraph review["手动生成或计划到期"]
        direction LR
        G[核对输入] -->|可复用| H[打开报告或跳过本期]
        G -->|需生成| I[分析并保存引文与记忆关联]
    end
    scope --> shared --> review
```

[记忆选择](../../lib/ai/research/report_memory.dart)按当前智能体的原报告匹配。资讯看来源 ID。趋势按[股票、主题或共同引文](report-data.md#趋势报告如何匹配记忆)取并集。共同引文按事件 ID 跨修订匹配。后续使用同一笔记的报告不转移笔记归属。评价先按模型和范围过滤，再取最近 3 条，每条附原报告的首条结论。笔记和评价是待验证的观点，不能充当引文，不进入标题筛选、原文请求或分批汇总。模型只收到笔记正文，不收到本机笔记 ID。

[报告快照](../../lib/ai/research/research_report.dart)在 SQLite 的 `reports.snapshot` 保存含市场的股票标识 `stockIds`，仅供本机匹配。多股票归属按代码、名称或别名识别，未引用的候选标题不参与。没有股票快照的旧报告只用主题和引文匹配，不按现在的关联股票回填。

趋势主题去首尾空格并忽略大小写。按空白拆词后逐项做字面匹配，英文和数字检查边界，避免将 AI 匹配到 paid。笔记与评价分别检查，未共享内容不参与。匹配不调用模型，也不改变资讯筛选、时间窗口或引用范围。

[定时任务](../../lib/ai/research/report_automation.dart)把实际入选笔记的 ID、版本、正文和评价内容的哈希纳入各来源、趋势主题或综合任务的输入指纹。[手动和自动生成](../../lib/ai/research/report_generation.dart)在同一分析流程核对请求缓存。来源索引保留入选列表，记忆变化时仍可跳过标题筛选。文章缓存独立匹配。保存记忆不立即发起请求。

切换模型会关闭笔记分享。评价按模型配置匹配，切回原配置后仍可使用。清除资讯归档会删除归档、跟踪词、刷新记录和模型缓存，保留已有报告、笔记、评价及共享设置。

[笔记详情](../../lib/widgets/explore/note_details.dart)用智能体 ID 与报告创建时间定位原报告，再按笔记 ID 查找使用该笔记的报告。文章按链接和标题去重。SQLite 在同一事务中删除原报告及其自建笔记。三类报告均记录参与分析的笔记 ID 和版本，不复制笔记正文。编辑保留 ID，删除后重建会生成新 ID。复用缓存仍核对版本关联。

**报告类型**由已有记录判断。有趋势回顾数据的是趋势报告，其余带来源 ID 的是资讯报告，其余为综合报告。历史报告和关联报告共用筛选与计数。

**关联筛选**按当前智能体的报告引文去重，跨修订版本匹配同一事件。资讯时间线在 SQLite 分页前筛选，研究资讯按当前时间范围筛选。两者都不改变模型输入。

**趋势回顾**在[本机检索](../../lib/ai/research/research_memory.dart)关键词，比较本期和等长上期，选择全部时间时不分期。智能体的 `trendCount` 可选 20、50、100、200，默认 50，适用于手动和自动任务。手动生成采用页面所选周期，默认 90 天，返回运行中的任务时恢复其周期。自动任务使用 90 天。模型接收周期长度和每条资讯的分期标记，选择全部时不传分期标记。回查同一关键词、同一周期最近报告中最多 2 条仍匹配的引文，按最新修订去重后计入上限。其余名额交替从本期和上期补足。每期按来源轮流取样，同一来源优先覆盖不同时间段。分期时以周期长度的 1/12 为间隔，全部时间按 30 天分段。时间线分页和关联筛选不影响取样。[回顾入口](../../lib/widgets/explore/explore_memory.dart)跳过标题筛选，按智能体的深度研究设置补充原文或摘要。检索词和完整旧报告不发送。分析请求只加入按上述规则选出的记忆。

## 本地存储

[SQLite](../../lib/ai/storage/research_database.dart) 位于应用支持目录 `explore/v4/research.sqlite`，包含 21 张业务表和 1 张 FTS5 全文检索虚拟表。数据库操作在独立 isolate 中执行，研究记录不参与资产同步或导出。

首次启用新库时直接建表，旧内测库不导入、不覆盖。数据库版本与资产备份格式相互独立。

| 数据 | 表 | 用途 |
|---|---|---|
| 全局配置 | `settings`、`feed_library`、`model_library` | 初始化状态、资讯源库和模型配置 |
| 智能体 | `researchers`、`agent_stocks`、`feeds` | 研究设置、有序股票列表和订阅 |
| 原文缓存 | `article_cache`、`article_refs` | 文件索引、冷却、在途请求和资讯修订关联 |
| 自动任务 | `report_jobs` | 最近执行时段及各来源或主题的输入摘要 |
| 采集与检索 | `feed_throttle`、`feed_alerts`、`checkpoints`、`evidence`、`watches`、`search_index` | 站点冷却、设备提醒间隔与内容去重、刷新批次、资讯修订、跟踪词和全文检索 |
| 研究记录 | `reports`、`report_prompts`、`report_feedback`、`report_evidence`、`report_relations`、`notes` | 报告、提示词、评价、引文、来源关系和笔记 |
| 用量与缓存 | `model_usage`、`model_tokens`、`model_cache` | 按模型统计次数和 Token，按智能体隔离模型请求结果 |

**资讯修订与原文缓存**

```mermaid
erDiagram
    direction LR
    evidence ||--o{ article_refs : "关联资讯修订"
    article_cache ||--o{ article_refs : "复用同一节选"
```

**智能体与任务**

```mermaid
erDiagram
    direction LR
    researchers ||--o{ report_jobs : "按类型和输入去重"
    researchers ||--o{ agent_stocks : "按选择顺序关联"
```

**提示词与评价**

```mermaid
erDiagram
    direction LR
    reports ||--o| report_prompts : "生成时的提示词"
    reports ||--o| report_feedback : "当前评价"
```

**引文与来源报告**

```mermaid
erDiagram
    direction LR
    reports ||--o{ report_evidence : "当时的资讯版本"
    reports ||--o{ report_relations : "综合报告"
    reports ||--o{ report_relations : "参与汇总的资讯报告"
```

- `agent_stocks` 按智能体保存股票 ID、代码、名称、别名和顺序。删除智能体时一并删除。
- [报告存储](../../lib/ai/storage/report_store.dart)在同一事务中写入 `reports`、提示词、资讯和来源关系。修改评分或评论只更新 `report_feedback`。停止共享已有记忆会在同一事务中停用该智能体已有笔记和评价的分享，保留其内容。
- `report_evidence` 保存分析时的标题、链接、发布时间、版本和引用段落序号。仅有段落引用的资讯计入关联报告。取消订阅或清除 `evidence` 后仍能查看报告中的原始引文。
- `report_relations` 按汇总顺序记录实际使用的资讯报告。删除任一端时级联删除对应关系，另一端的报告及引文保留。复用历史综合报告前核对来源报告及笔记版本。来源报告的本机主键不发给模型。
- 报告以智能体 ID 和微秒级创建时间为联合主键。加载历史时一次联查正文、提示词和评价，再按顺序批量读取资讯和来源关系。写入时引用缺失或来源报告不属于该智能体，整笔事务回滚。
- [模型密钥](../../lib/ai/storage/research_credential.dart)在 iOS 使用仅本机解锁时可读的钥匙串，在 Android 使用 Keystore 密钥加密。SQLite 不保存明文密钥。

## 扩展

- 新订阅格式实现 [FeedProtocol](../../lib/ai/feeds/protocols/feed_protocol.dart)，注册到 `FeedProtocols.standard`，补充[协议测试](../../test/explore_protocols_test.dart)。新增原厂模型在 [ModelService](../../lib/ai/models/model_catalog.dart) 中登记，新协议还需实现认证、连接测试、请求编码及响应校验。
