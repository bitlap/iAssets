# 多语言维护与发布文案

## 语言来源与覆盖

以 [`L10n.languages`](../lib/l10n/l10n.dart) 为语言注册表，目前为 33 种。App 字符串、iOS 权限说明、小组件及产品描述按该表逐一核对。版本 changelog 自 2.3.0 起只维护简体中文、繁体中文和英文；发布平台需要其他语言时另行翻译并保存本轮证据，不要求写回版本日志。

[2.3.0 更新日志](../changelog/2.3.0.md) 三语各 63 条，含义和顺序一致，源码版本为 2.3.0+47。[构建 44 内测](release-checks/2.3.0-44-testflight.md) 已发布第 55—57 条，无新增翻译键。33 种语言说明已准备，32 个实际平台 locale 已保存并回读；fil/fa 独立条目被平台拒绝，设备实际回退未验证。第 58—60 条全局轮廓、资产标题及设置样式为后续修订，准备进入构建 45；第 61—63 条股票搜索筛选与确认弹窗取消按钮边框修复、设置计算公式入口移除准备进入构建 47。逐语言发布与母语者人工审校状态见本次记录；旧构建文案及共享 Beta 描述保持不变。

本轮核对全部 33 份、每份 685 个界面文案键和参数，复查保存、添加、确认、操作、记录及持仓校正等高频文案；修订 17 种语言中的按钮语法、语气或大小写，未增加新键。具体范围及例外见[仓库收尾审查](implementation-checks/repository-visual-localization-review.md)。这是结构检查与 AI 文案复核，不是母语者人工验收。

产品描述的本地源文件也覆盖全部语言。[搜索关键词源文件](../changelog/app_store/keywords.json) 按 App 代码保存；发布时沿用既有平台关键词并补齐新语言的必填项，逐条核对 100 字符上限及后台回读。全部产品描述统一放在 `changelog/app_store/<App 语言代码>.txt`；各语言描述以中英文为基准，对应 4 项主要功能、4 项隐私与体验说明，并保持相同的 EULA、隐私政策及反馈链接。逐条检查含义，不以相同条数代替语义核对；本地修改不自动代表后台已更新。TestFlight 的 What to Test 应在更新说明之外补充本构建的测试重点和已知限制。

## 构建 29 文案发布

构建 29 发布当时的日志包含底部弹窗、仅变化项编辑对照、资产卡片及按钮主题修复，为 33 种语言、每种 8 条；这是历史状态，当前版本日志采用上方三语规则。本地 TestFlight 测试重点同步覆盖全部语言，已按实际构建号 29 生成并保存 32 个平台语言条目，逐项回读一致；fil/fa 独立条目仍被平台拒绝，保留本地译文并按平台回退。旧构建 28 的线上说明保持不变。通用 `btnSave` 也已覆盖全部语言，表单复用同一文案；马来语使用 `Simpan`，葡萄牙葡语使用 `Guardar`。已完成 AI 逐条复核，尚未取得全部语言的母语者人工审校记录。

## 平台语言映射

本版已补做 [33 种语言文案质量复核](implementation-checks/2.3.0-language-review.md)，统一「本次派息股数」语义，修正股数误译、手续费术语及更新说明表达。该记录区分 AI 复核与母语者人工审校，后者尚无验收记录。

下表是准备文案时的 App Store locale 参考，不代表后台已建立该语言，也不保证 TestFlight 接受相同代码。发布时分别确认 App Store 与 TestFlight 的可用语言、保存结果及回退，并按构建记录实际状态。

Apple 的[可本地化语言列表](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations)列有 Bangla，未列 Filipino 和 Persian 的专属语言。不能因界面支持这些语言就宣称商店同样支持；也不能把英文回退记为完成翻译。元数据最终展示受已配置语言、主语言、用户设备和商店地区影响，见 [Apple 本地化说明](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information)。平台支持范围会变化，发布时重新核对。

| App 代码 | 语言名称 | App Store 参考 locale | 本地产品描述 |
| --- | --- | --- | --- |
| `zh` | 简体中文 | `zh-Hans` | [文案](../changelog/app_store/zh.txt) |
| `zh_Hant` | 繁體中文 | `zh-Hant` | [文案](../changelog/app_store/zh_Hant.txt) |
| `en` | English | `en-US` | [文案](../changelog/app_store/en.txt) |
| `ja` | 日本語 | `ja` | [文案](../changelog/app_store/ja.txt) |
| `ko` | 한국어 | `ko` | [文案](../changelog/app_store/ko.txt) |
| `fr` | Français | `fr-FR` | [文案](../changelog/app_store/fr.txt) |
| `de` | Deutsch | `de-DE` | [文案](../changelog/app_store/de.txt) |
| `es` | Español | `es-ES` | [文案](../changelog/app_store/es.txt) |
| `pt_BR` | Português (Brasil) | `pt-BR` | [文案](../changelog/app_store/pt_BR.txt) |
| `it` | Italiano | `it` | [文案](../changelog/app_store/it.txt) |
| `ru` | Русский | `ru` | [文案](../changelog/app_store/ru.txt) |
| `ar` | العربية | `ar-SA` | [文案](../changelog/app_store/ar.txt) |
| `hi` | हिन्दी | `hi` | [文案](../changelog/app_store/hi.txt) |
| `id` | Bahasa Indonesia | `id` | [文案](../changelog/app_store/id.txt) |
| `vi` | Tiếng Việt | `vi` | [文案](../changelog/app_store/vi.txt) |
| `th` | ไทย | `th` | [文案](../changelog/app_store/th.txt) |
| `tr` | Türkçe | `tr` | [文案](../changelog/app_store/tr.txt) |
| `nl` | Nederlands | `nl-NL` | [文案](../changelog/app_store/nl.txt) |
| `pl` | Polski | `pl` | [文案](../changelog/app_store/pl.txt) |
| `pt_PT` | Português (Portugal) | `pt-PT` | [文案](../changelog/app_store/pt_PT.txt) |
| `uk` | Українська | `uk` | [文案](../changelog/app_store/uk.txt) |
| `ms` | Bahasa Melayu | `ms` | [文案](../changelog/app_store/ms.txt) |
| `fil` | Filipino | 未列专属语言；按平台回退 | [文案](../changelog/app_store/fil.txt) |
| `bn` | বাংলা | `bn-BD` | [文案](../changelog/app_store/bn.txt) |
| `fa` | فارسی | 未列专属语言；按平台回退 | [文案](../changelog/app_store/fa.txt) |
| `he` | עברית | `he` | [文案](../changelog/app_store/he.txt) |
| `sv` | Svenska | `sv` | [文案](../changelog/app_store/sv.txt) |
| `da` | Dansk | `da` | [文案](../changelog/app_store/da.txt) |
| `nb` | Norsk bokmål | `no` | [文案](../changelog/app_store/nb.txt) |
| `fi` | Suomi | `fi` | [文案](../changelog/app_store/fi.txt) |
| `cs` | Čeština | `cs` | [文案](../changelog/app_store/cs.txt) |
| `ro` | Română | `ro` | [文案](../changelog/app_store/ro.txt) |
| `el` | Ελληνικά | `el` | [文案](../changelog/app_store/el.txt) |

2.2.0 构建 22 送审准备时已保存并回读 32 个 App Store 版本语言条目：31 种平台支持的项目语言，加上保留的 `en-GB`；描述和更新说明与该构建逐项对应。主语言为 `zh-Hans`，Filipino/波斯语使用平台回退，不能计为商店翻译。原有三语截图沿用，新增语言尚无单独翻译截图，按平台规则回退。后台保存不等于审核通过或上架，见 [构建 22 送审记录](release-checks/2.2.0-22-app-store.md)。

截至 2026-11-08 构建 27 的发布回读，32 个平台 locale 的 Beta 产品描述与本地产品译文一致，构建 27 的测试说明也逐项保存并回读成功。`fil`、`fa` 被 TestFlight 拒绝，保留本地译文并依平台默认语言回退，真实设备最终回退显示未验证。构建 24/26 的说明及仍关联构建 22 的待审商店字段未被覆盖，见 [构建 27 内测记录](release-checks/2.2.0-27-testflight.md)。早期构建的覆盖见 [文案同步记录](release-checks/2.2.0-22-metadata-sync.md)，后续状态按 [发布记录索引](release-checks/README.md) 查阅；全部母语校对仍未完成。

同日后续正式送审操作已将待审版本替换为构建 27，32 个平台 locale 的产品描述及最新更新说明均保存并回读一致，保留各语言既有关键词与链接。该状态取代上述内测时点的“待审仍为构建 22”，详见 [构建 27 送审记录](release-checks/2.2.0-27-app-store.md)；不代表已通过 Apple 审核或正式可下载。

## 数字输入与显示

通用金额输入框支持 ASCII 数字，以及阿拉伯、波斯、天城文、孟加拉文、泰文和全角数字，输入后统一为 ASCII 数字和小数点。可输入 `.`，使用小数逗号的语言也接受 `,`；阿拉伯小数分隔符 `٫` 会转为 `.`。输入框不接受千位分组、货币符号、负号或科学计数法，不会删除分组符后悄悄改变金额；与当前语言分组格式有歧义的整段粘贴会被拒绝。展示格式按 App 语言处理，存储仍为数值，编辑回填使用不带分组的数字。实现见 `LocalizedDecimalInputFormatter`，回归入口为 `test/localized_number_input_test.dart`。

## 更新与验证

1. 修改语言注册表和 `lib/l10n/strings_*.dart`，保持键及动态参数一致。
2. 执行 `python3 scripts/sync_native_l10n.py`，核对原生权限说明、组件文案和语言声明。
3. 版本 changelog 只更新中简、中繁和英文，保持含义、顺序及限制一致；产品描述仍维护全部 App 语言，其他发布译文按平台需要准备。
4. 执行 `python3 scripts/check_release_notes.py` 和 `python3 scripts/test_release_notes.py`。缺少三语日志、英文整段回退、条目数量不一致、任一 App 语言产品描述缺失或缺少条款链接都会失败。
5. 发布文案时按平台映射逐语言保存并回读，区分本地准备、后台保存、人工校对及实际可见状态。

检查脚本默认使用 `pubspec.yaml` 的当前版本；`--version` 可指定需按当前语言范围校验的版本，不用于把旧版本自动补成新版本的语言范围。历史更新日志保留当时的功能、语言及发布事实，见 [更新日志索引](../changelog/README.md)。

GitHub 草稿工作流在创建草稿前执行三语版本日志及全语言产品描述检查，再由 `scripts/github_release_notes.py` 仅提取简体中文、繁体中文和英文。版本 changelog 只保留三语，App Store 文案按平台需要另行准备；公开发表仍需单独确认版本、tag、发布类型和实际 App Store/TestFlight 状态。

最新描述一致性审查及 GitHub 显示规则调整见 [文案对齐记录](release-checks/2.2.0-22-copy-parity.md)。

2.3.0 的 TestFlight 测试重点与已知限制按 33 种 App 语言保存于 `changelog/testflight/2.3.0/`，用 `scripts/testflight_release_notes.py` 与对应构建的 changelog 条目组合并写入实际构建号；`builds.json` 为构建 32 指定第 18—22 条、构建 33 指定第 23 条、构建 34 指定第 24—29 条，构建 35 指定第 30—34 条，构建 36 指定第 35—36 条，构建 37 指定第 37 条，构建 38 指定第 38—44 条，构建 39 指定第 45—48 条、构建 40 指定第 49—51 条，构建 41 指定第 52 条，构建 42 指定第 52—53 条，构建 43 指定第 54 条，构建 44 指定第 55—57 条，构建 45 计划第 55—60 条，构建 46 原计划第 61 条（仅预留、未上传），构建 47 计划第 61—63 条；完整 63 条保留在版本日志，避免超出平台 4,000 字符上限；构建 44 已按平台支持范围同步并逐项回读，具体结果见[本轮内测记录](release-checks/2.3.0-44-testflight.md)。商店/TestFlight 其他语言按平台需要从本轮独立译文生成，可通过 `--translations-dir` 指定带版本和语言标题的 `<语言代码>.md` 目录；缺失译文会报错，不静默回退英文，旧版本文件按历史保留。
