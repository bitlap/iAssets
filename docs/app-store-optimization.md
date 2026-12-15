# App Store 优化维护

2026-12-13 本地文案调整：README 和仓库介绍不再宣传语言数量，重点说明持仓、派息到账、币安只读与现金存款记录。全部语言产品描述将分析能力列入主要功能，小组件替换语言数量条目，继续覆盖四项功能、四项隐私与体验说明。此次仅维护仓库来源，未改 App Store 后台或重新送审；当前后台文案仍以逐次发布记录为准。

## 版本与状态

3.1.0 的本地文案已补充收入日历、存款到期提醒和按币种查看资产，关键词同步更新。下方名称和副标题是下次正式发布的候选文案。TestFlight 的测试说明按构建保存，Beta 产品描述由各构建共享。正式商店的文案、关键词和截图只在获准正式发布时另行核对并提交。

2026-12-12 按用户确认将方案落实到仓库：33种 App 语言的名称、副标题、推广文本和描述首屏已统一维护；三语手机与 iPad 共36张展示图已替换 `docs/images/` 原路径，两份 README 使用对应语言和新顺序。随后经用户明确授权，已撤回旧审核，保存32个locale的文案和384张展示图并重新送审，后台回读见[本轮发布记录](release-checks/3.0.0-55-aso.md)。后续[状态回读](release-checks/3.0.0-55-age-rating.md)确认 3.0.0 已通过审核并可供分发。

标题、副标题和推广文本维护在 [metadata.json](../changelog/app_store/metadata.json)，关键词继续使用 [keywords.json](../changelog/app_store/keywords.json)，描述继续使用各语言 `.txt`，避免关键词出现两份来源。`metadata.json` 是本地维护格式，发布时按字段映射为 Apple 的 `name`、`subtitle`、`promotionalText`，不能直接将整个文件发送给 API。31种平台支持的 App 语言加 `en-GB` 共32个 locale，`fil`/`fa` 的译文独立保存在 `unsupported_localizations`，不冒充平台支持；其中 `fallback` 仅指定本地英文文案来源，不代表 Apple 的实际回退结果。

## 已发现的问题与调整

历史依据为本机 `output/release-3.0.0-55/app-info-locales-*.json` 和[3.0.0（55）发布记录](release-checks/3.0.0-55-app-store.md)，这些记录不代表当前后台状态。历史回读中，`en-US` 名称为「iAssets — 看清资产，轻松记录」，副标题为「股票基金资产一站管理」；`en-GB` 则为英文。本轮明确为两个英文 locale 准备同一套英文名称与副标题，发布时必须分别保存并回读。

| 语言 | 名称 | 副标题 |
| --- | --- | --- |
| 简体中文 | iAssets - 资产管理与投资组合 | 股票持仓、收入日历与多币种汇总 |
| 繁體中文 | iAssets - 資產管理與投資組合 | 股票持倉、收入日曆與多幣種彙總 |
| English（美/英） | iAssets: Portfolio Tracker | Stocks, Dividends & Crypto |

名称说明产品用途，副标题覆盖股票、股息和数字币等实际场景。关键词补充现金、存款、持仓等内容，删去本轮三语中偏泛或容易暗示交易执行的旧词，例如「炒股」。描述首屏改为具体资产种类与使用场景，保留原有4项功能、分析口径、4项隐私与体验说明和法律链接。推广文本提示数字币需要 Pro，避免把付费能力描述成免费能力。

本轮没有改写金融字段译文，复用现有产品描述的股票、股息、持仓和数字币用语；金融术语依据继续见[多语言维护](localization.md#金融术语依据)。没有取得关键词搜索量、竞争度或 App Analytics 数据，因此选词是基于产品能力的候选方案，不声称具备流量优势或已提高排名。

## 已完成的展示图

六个场景均来自白色主题的 iPhone 和 iPad 模拟器，使用演示数据。股票页展示平仓记录入口，年度统计展示持仓状态筛选与每月税后到账。每张图保留完整界面，顶部配有价值标题和说明。手机标题分两行，iPad 标题为单行。

| 顺序 | 场景 | 简体标题 | 繁體標題 | English heading |
| --- | --- | --- | --- | --- |
| 1 | stocks | 从开仓到平仓，每笔都有记录 | 從開倉到平倉，每筆都有記錄 | Review trades after you sell |
| 2 | assets | 多币种资产，一眼看清总额 | 多幣種資產，一眼看清總額 | See your total in one currency |
| 3 | analysis-calendar | 派息日程，按月查看 | 派息日程，按月查看 | Your dividends, on the calendar |
| 4 | analysis-annual | 年度股息，按月核对到账 | 年度股息，按月核對到帳 | Check monthly dividends |
| 5 | analysis-holdings | 持仓集中度，一目了然 | 持倉集中度，一目瞭然 | See your largest holdings |
| 6 | crypto | 数字币资产，只读查看 | 數字幣資產，唯讀查看 | Check crypto balances |

第 3 张说明公开日程与手动登记到账的区别，第 6 张标注只读权限和 Pro 要求。

现有截图源和设备尺寸见 [manifest.json](images/manifest.json)。其他语言仍使用英文图的情况必须如实记录，不能把有本地化描述等同于有本地化截图。深色主题截图可作为后续独立方案，本轮不为展示深色主题而改造现有白色截图。

## 图片维护与复现

每次从专用模拟器重新采集，再用 `scripts/prepare_readme_images.py` 校验原图。三语标题与说明维护在 `scripts/app_store/screenshots.json`，版式见 `scripts/app_store/screenshot.html`。清单的 `originalCapture` 记录原图来源，`rendering` 记录排版来源。无损校验分别比较采集 PNG 和原图 WebP、排版 PNG 和最终 WebP。

复现命令及依赖见 [iOS 发布指南](../scripts/README.md#展示图维护)。新图保持手机1206×2622、iPad2048×2732；如需上传 App Store，使用渲染 PNG 或将 WebP 无损转换为 PNG，不能直接上传 WebP。

## 发布与效果验证

1. 按 [RELEASE_CHECKLIST.md](../RELEASE_CHECKLIST.md) 和 [iOS 发布指南](../scripts/README.md) 执行相应阶段。本地检查通过后先提交；保存后台前重新读取版本、App 信息及可编辑状态，不能用本轮历史文件判定仍在待审。不要为元数据优化自行撤审。
2. 名称、副标题、关键词和描述随下一次允许编辑的版本处理；推广文本独立可编辑，但实际更新仍需记录目标版本、locale 与回读证据。本轮未更改主语言、分类、定价、可用地区或 TestFlight 共享描述。
3. 标题及副标题各不超过30字符，推广文本不超过170字符，描述不超过4000字符。Apple 产品页指南称关键词上限100字符，Connect 字段参考称100字节；本轮33种语言关键词均满足100字符与100个 UTF-8 字节。其余语言在既有词汇中移除已在名称/副标题出现的词，并按完整词条缩减到同一字节上限，保留语言正文，不添加竞品词；选词未经过搜索量验证。
4. 发布前保存按地区、来源、设备拆分的曝光、产品页访问、首次下载与转化率基线；采用 App Analytics 原始口径，比较相同星期结构的连续时段，至少观察完整两周。投放、节假日、版本更新和样本不足均记录，不将短期波动归因于文案。
5. 文案更新与截图实验分开进行。截图方案使用 Apple Product Page Optimization，以当前截图为对照、候选图为一个处理组，预设转化率为主指标。使用平台置信度和样本状态判断；样本不足则延长或标记无结论，不预设必然提升。该工具测试图标、截图和预览，不用于声称完成名称或关键词 A/B 测试。

## 检查证据与未验证项

本轮发布文案结构与全语言元数据校验通过，21项文案回归通过；36张展示图的排版边界、尺寸、PNG→WebP像素无损及来源哈希通过，逐语言总览和代表性原尺寸图已目视检查。检查输出保留于本机 `output/aso-2026-12-12/`。这些检查不验证自然搜索量、翻译母语质量或后台保存成功。

后台保存与回读已完成，证据见本轮发布记录。尚未验证：前台展示、关键词搜索表现、展示图在真实商店中的可读性、实验转化率及全部语言的母语审校。3.0.0 的实际审核和上架状态以另行读取的正式发布证据为准。

## Apple 官方依据

以下页面于2026-12-12读取；平台规则后续可能变化，发布时复核。

- [产品页组成与文案规范](https://developer.apple.com/app-store/product-page/)：名称、副标题、推广文本限制，首句及前三张截图的重要性，描述与推广文本用途。
- [App Store 搜索](https://developer.apple.com/app-store/search/)：名称、副标题、关键词及分类的相关性，避免重复词、竞品与无关词，推广文本不影响搜索排名。
- [版本字段参考](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)：描述、推广文本及关键词字节限制。
- [Product Page Optimization](https://developer.apple.com/app-store/product-page-optimization/)：截图、图标和预览的实验与效果评估。
- [平台本地化语言](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)：核对支持语言及回退范围。
- [截图规格](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications)：核对设备尺寸及 PNG/JPEG 格式。
