# App Store 优化维护

关键词和描述按平台支持的语言分别维护。

下一次更新商店素材时，展示图按股票、资产总览、收益日历、资产预测、加密货币、AI 投研排序。产品描述先介绍基础功能，再列出资产预测、加密货币和 AI 投研三项 Pro 功能。

[3.4.0（189）商店草稿](release-checks/3.4.0-189-app-store.md)覆盖 32 个地区。每个地区分别维护 iPhone 和 iPad 各 6 张图。名称、副标题、推广文本、关键词和产品描述以 [App Store 文案](../release-copy/app_store/)为准。TestFlight 共享描述单独维护。

## 版本与状态

[3.4.0（197）](release-checks/3.4.0-197-testflight.md) 已更新仓库的三语 iPhone 和 iPad 展示图，宽屏 iPad 底部显示添加操作名称。App Store 待审构建 189 的截图和文案未随内测更新。

3.3.0（117）发布时更新了三语展示图，展示当时的股票列表和分析入口。截图使用演示数据，官网与 README 共用仓库图片，商店采用同批排版 PNG。实际送审及在售状态见[发布记录](release-checks/index.md)。

[3.3.0（86）](release-checks/3.3.0-86-testflight.md) 更新三语手机和平板展示图，收益日历的待核对入口标注过去 365 天。商店产品描述和关键词仍适用。

[3.3.0（93）展示图](release-checks/3.3.0-93-screenshots.md)已按年度贡献界面重新采集三语、两种设备的 48 张图片。年度统计突出收入占比与同比，股息记录保留逐笔到账，iPad 使用分栏。README 与官网引用同一批图片；App Store 后台截图尚未同步。

[3.3.0（85）](release-checks/3.3.0-85-testflight.md) 已在仓库更新分账户持仓的三语展示图、31 种语言的产品描述与关键词。内测只修改构建专属说明。正式送审前需以最终版本同步商店各地区的文案、截图与升级提醒。

[3.3.0（84）](release-checks/3.3.0-84-testflight.md) 已重新采集 iPhone 和 iPad 的简体中文、繁体中文和英文展示图，包含新版收益日历、年度统计和持仓分析。此次仅更新仓库图片，商店草稿中的图片和更新说明待正式送审前同步。三种语言沿用同一组演示数据，来源见[展示图清单](images/manifest.json)。README 和官网直接引用对应的 iPhone 图片。[3.3.0 商店草稿](release-checks/3.3.0-无构建-store-copy.md)已同步下表所列文案。[更新说明和截图](release-checks/3.3.0-无构建-screenshots-notes.md)此前已按四条版本日志和构建 79、80 的展示图同步至 32 个地区，当时回读 512 张截图均已处理完成。草稿尚未绑定构建或送审。

[3.3.0（77）内测及草稿](release-checks/3.3.0-77-testflight.md)已同步持仓股息、分析标签和四页顶部币种入口。资产图显示精简后的定期收益与机构卡片金额。32 个地区的商店草稿文案、截图、审核说明和 TestFlight 共享简介已核对。营销网址指向[官网](https://bitlap.org/iAssets/)，支持网址指向 [GitHub Issues](https://github.com/bitlap/iAssets/issues)。草稿尚未送审，在售版本为 3.2.0。

[3.2.0（72）送审记录](release-checks/3.2.0-72-app-store.md)包含 32 个地区的文案、更新说明和 512 张截图的回读结果。各地区的隐私政策字段和描述均已使用[官网隐私页](https://bitlap.org/iAssets/privacy/)。3.1.0 及更早版本的用户可通过官网页脚查看隐私政策。构建 77 对应的 3.3.0 后台草稿沿用了 3.2.0 送审时的名称和副标题。

2026-12-12 按用户确认将方案落实到仓库：33种 App 语言的名称、副标题、推广文本和描述首屏已统一维护；三语手机与 iPad 共36张展示图已替换 `docs/images/` 原路径，两份 README 使用对应语言和新顺序。随后经用户明确授权，已撤回旧审核，保存32个locale的文案和384张展示图并重新送审，后台回读见[本轮发布记录](release-checks/3.0.0-55-aso.md)。后续[状态回读](release-checks/3.0.0-55-age-rating.md)确认 3.0.0 已通过审核并可供分发。

标题、副标题和推广文本维护在 [metadata.json](../release-copy/app_store/metadata.json)，关键词继续使用 [keywords.json](../release-copy/app_store/keywords.json)，描述继续使用各语言 `.txt`，避免关键词出现两份来源。`metadata.json` 是本地维护格式，发布时按字段映射为 Apple 的 `name`、`subtitle`、`promotionalText`，不能直接将整个文件发送给 API。31 种 App 语言对应 32 个商店地区，en-US 和 en-GB 共用描述，推广文本分开维护。仅维护可映射到 App Store Connect 的语言。

## 已发现的问题与调整

历史依据为本机 `output/release-3.0.0-55/app-info-locales-*.json` 和[3.0.0（55）发布记录](release-checks/3.0.0-55-app-store.md)，这些记录不代表当前后台状态。历史回读中，`en-US` 名称为「iAssets — 看清资产，轻松记录」，副标题为「股票基金资产一站管理」；`en-GB` 则为英文。本轮明确为两个英文 locale 准备同一套英文名称与副标题，发布时必须分别保存并回读。

## 3.3.0 商店草稿文案

已回读 32 个地区的名称、副标题、描述、关键词和推广文本，160 项均与仓库一致。下表列出修改名称或副标题的地区。TestFlight 共享简介未改。

| 语言 | 名称 | 副标题 |
| --- | --- | --- |
| 简体中文 | iAssets - 股票基金与多币种资产管理 | 股息日历、投资组合与存款提醒 |
| 繁體中文 | iAssets - 股票基金與多幣別資產管理 | 股息日曆、投資組合與定存提醒 |
| English（美/英） | iAssets: Stocks & Funds | Dividend Calendar & Deposits |
| 日本語 | iAssets - 資産管理と投資記録 | 株式・投資信託・配当金・定期預金の満期通知 |
| 한국어 | iAssets - 자산 관리 | 주식, 펀드, 배당금과 예금 만기 알림 |

## 3.4.0 本地文案

英文名称为 iAssets: Portfolio Tracker，副标题为 Stocks, ETFs & Dividends。美、英、德、法的推广文本突出跨账户跟踪、核对股息或按本地货币汇总。手动记账无需连接券商。31 种语言的产品描述先介绍基础功能，再说明 Pro 功能和购买方案。

- [搜索样本](../test/fixtures/stock_search_global.json)和[市场映射](../lib/utils/market_util.dart)区分基金、ETF 和股票。只描述可搜索、记录的品种，不承诺覆盖所有基金或自动更新全部净值。
- 收益日历、月均收益和定期利息对照各语言的 `analysisCalendar`、`incomeMonthlyAverage`、`incomeTermInterest` 与[收入说明](dividend-analysis.md)。持仓盈亏与税后股息分开显示。证券与币安术语沿用[金融术语依据](localization.md#金融术语依据)及原有只读查询文案。
- 按 [Pro 说明](pro.md)标明币安只读查询、手动导入导出及数量限制，区分[可选的 iCloud 同步](sync-storage.md)与手动备份。

本地结构校验不涵盖母语审校或商店回读。选词依据产品功能，尚无搜索量或转化率数据验证效果。

## 展示图

简中、繁中和英文各有 iPhone、iPad 两组，每组六张，合计 36 张。用浅色主题和演示数据，完整保留界面。第 2 张说明实收需手动核对，第 3 张介绍股票，第 4 张介绍资产预测，第 5 张说明加密货币只读访问。官网和根目录 README 使用同一批未排版原图。

## 图片维护与复现

每次从专用模拟器重新采集，再用 `scripts/prepare_readme_images.py` 校验原图。三语标题与说明维护在 `scripts/app_store/screenshots.json`，版式见 `scripts/app_store/screenshot.html`。[iOS 清单](images/manifest.json)只记录官网和 README 的原图。商店排版图及其来源清单留在本地 `output/aso-rendered/`。无损校验分别比较采集 PNG 和原图 WebP、排版 PNG 和最终 WebP。

iPad 状态栏的日期跟随模拟器系统语言，应用内日期跟随 App 语言。重拍前记录专用模拟器的语言和地区，检查原图的状态栏、日历和操作记录。若状态栏语言不符，切换系统语言后用同一提交和演示种子重拍对应语言。完成后恢复设备设置，并核对各语言的采集时间和来源。

复现命令及依赖见 [iOS 发布指南](../scripts/README.md#展示图维护)。新图保持手机1206×2622、iPad2048×2732；如需上传 App Store，使用渲染 PNG 或将 WebP 无损转换为 PNG，不能直接上传 WebP。

## 发布与效果验证

1. 按 [RELEASE_CHECKLIST.md](../RELEASE_CHECKLIST.md) 和 [iOS 发布指南](../scripts/README.md) 执行相应阶段。本地检查通过后先提交；保存后台前重新读取版本、App 信息及可编辑状态，不能用本轮历史文件判定仍在待审。不要为元数据优化自行撤审。
2. 名称、副标题、关键词和描述随下一次允许编辑的版本处理；推广文本独立可编辑，但实际更新仍需记录目标版本、locale 与回读证据。本轮未更改主语言、分类、定价、可用地区或 TestFlight 共享描述。
3. 标题及副标题各不超过30字符，推广文本不超过170字符，描述不超过4000字符。Apple 产品页指南称关键词上限100字符，Connect 字段参考称100字节；当前 31 种语言的关键词均满足100字符与100个 UTF-8 字节。其余语言在既有词汇中移除已在名称/副标题出现的词，并按完整词条缩减到同一字节上限，保留语言正文，不添加竞品词；选词未经过搜索量验证。
4. 发布前保存按地区、来源、设备拆分的曝光、产品页访问、首次下载与转化率基线；采用 App Analytics 原始口径，比较相同星期结构的连续时段，至少观察完整两周。投放、节假日、版本更新和样本不足均记录，不将短期波动归因于文案。
5. 文案更新与截图实验分开进行。截图方案使用 Apple Product Page Optimization，以当前截图为对照、候选图为一个处理组，预设转化率为主指标。使用平台置信度和样本状态判断；样本不足则延长或标记无结论，不预设必然提升。该工具测试图标、截图和预览，不用于声称完成名称或关键词 A/B 测试。

## 自然流量与原生评分

- [官网](https://bitlap.org/iAssets/)提供英文、简体中文和繁体中文单页，展示产品功能与 App Store 下载入口。[部署与验证](../site/README.md)由 GitHub Actions 在 `master` 的官网内容变更时自动执行。GitHub 仓库主页已指向官网。需要区分推广来源时，使用 [App Store Connect 生成的活动链接](https://developer.apple.com/help/app-store-connect-analytics/acquisition/campaign-links/)。
- 如需[自定产品页](https://developer.apple.com/app-store/custom-product-pages/)，股息主题优先展示收益日历、年度统计、股票，组合主题优先展示股票、资产预测、钱包，钱包主题优先展示钱包、账户详情和到期提醒。应单独渲染顺序编号并核对对应语言。这里没有创建或发布自定产品页。
- [系统评分](https://developer.apple.com/app-store/ratings-and-reviews/)按设备从首次进入已解锁界面开始计时，至少满 5 天且启动 6 次。股票交易、派息或手动资产表单保存成功后，股票页至少有 3 只持仓，钱包页按手动资产和持仓合计至少 3 项。等待 3 秒后检查页面、键盘和同步冲突。新操作、切换标签、切到后台会取消。演示组合不参与。
- 同一版本最多请求一次，跨版本至少相隔 120 天。只在应用支持目录保存启动次数、首次时间、请求版本与时间。系统决定是否展示，无法据此推断评分或满意度。测试时区分资格判断、StoreKit 调用和真实展示。
- 设置 → 其他 →「给我们评分」通过 [App Store 评价链接](https://apps.apple.com/app/id6790114856?action=write-review)打开写评价页。手动入口不要求使用天数、启动次数、资产数量或 Pro 资格，也不计入自动请求次数。链接打不开时显示本地化错误提示。参考 [Apple 的评分入口说明](https://developer.apple.com/documentation/storekit/appstore/requestreview%28in%3A%29-1q8qs)。

上述门槛和手动入口适用于当前源码。已送审的 3.1.0（64）仍沿用原评分规则，尚未包含手动入口。

## 2026-12-15 送审与官网验证

iPhone 与 iPad 三语共 48 张原图通过大小及来源校验，排版图通过边界检查和无损 WebP 回读。三语官网各一页，覆盖 320、390、1280 三种宽度，检查七个功能预览及下载入口。送审前完整 Flutter 测试通过 979 项，原生 XCTest 通过 15 项。静态分析和 iOS 模拟器构建通过。开发版使用演示数据和模拟的启动记录触发了原生评分框，没有提交评分。[Apple 的测试说明](https://developer.apple.com/documentation/storekit/appstore/requestreview%28in%3A%29-1q8qs)说明 TestFlight 中调用无效。

[官网部署](https://github.com/bitlap/iAssets/actions/runs/49515041154)在 3.1.0（64）送审后完成。30 个线上文件与构建结果一致，三语页面和功能切换复测通过。该次送审未设置营销网址。3.2.0 送审时复核了三语官网和商店后台，营销网址仍为空，支持网址仍指向 GitHub Issues。自然搜索与下载表现仍待观察。

## 历史检查证据与未验证项

2026-12-12 发布文案结构与全语言元数据校验通过，21项文案回归通过；36张展示图的排版边界、尺寸、PNG→WebP像素无损及来源哈希通过，逐语言总览和代表性原尺寸图已目视检查。检查输出保留于本机 `output/aso-2026-12-12/`。这些检查不验证自然搜索量、翻译母语质量或后台保存成功。

后台保存与回读已完成，证据见本轮发布记录。尚未验证：前台展示、关键词搜索表现、展示图在真实商店中的可读性、实验转化率及全部语言的母语审校。3.0.0 的实际审核和上架状态以另行读取的正式发布证据为准。

## Apple 官方依据

以下页面于2026-12-12读取；平台规则后续可能变化，发布时复核。

- [产品页组成与文案规范](https://developer.apple.com/app-store/product-page/)：名称、副标题、推广文本限制，首句及前三张截图的重要性，描述与推广文本用途。
- [App Store 搜索](https://developer.apple.com/app-store/search/)：名称、副标题、关键词及分类的相关性，避免重复词、竞品与无关词，推广文本不影响搜索排名。
- [版本字段参考](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)：描述、推广文本及关键词字节限制。
- [Product Page Optimization](https://developer.apple.com/app-store/product-page-optimization/)：截图、图标和预览的实验与效果评估。
- [平台本地化语言](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)：核对支持语言及回退范围。
- [截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)：核对设备尺寸及 PNG/JPEG 格式。

## 地区素材与转化核对

默认前三张为股票、资产总览、收益日历。英美共用名称与副标题，单独维护推广文案。英、美、德、法手机素材使用各自的币种和演示组合。用 [地区排版工具](../scripts/prepare_regional_pages.py) 指定美区原图目录、英德法原图目录、Playwright 路径和新的本地输出目录。地区文件名按 `gb-light-overview.png` 格式，场景键与[主图清单](../scripts/app_store/screenshots.json)一致。只用专用模拟器采集的真实画面，排版文案见[地区文案](../scripts/app_store/regional_pages.json)。保留本地预览，提交前另核对设备规格和商店实际版本。

先按地区测试股票与预测的第三张位置，固定标题、价格和流量来源。下一轮单独对比免费 3 笔和 5 笔的构建，不按账户随机分配。试用转付费只统计已结束试用且有结算结果的同批用户。买断单独核对，不计作订阅转化。

用 `python3 scripts/portfolio_conversion.py <汇总.json>` 比较同地区、同期、同币种的汇总。输入为数组，每项包含 region、cohort、variant、currency，其他字段见[计算脚本](../scripts/portfolio_conversion.py)。按同批首次下载人数计算每次下载所得，按商品页访问量计算自定义下载比率。后者可包含未访问商品页的下载，不能当成平台官方转化率。缺少数据或分母为零时输出 null。首笔及第三笔持仓、付费页浏览等 App 内事件仅在有独立测试统计时填写。工具不上传数据，App 未增加行为追踪。
