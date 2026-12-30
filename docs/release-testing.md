# 发布测试索引

Android 内测需额外验证 `store` 包不能获得测试 Pro、`internal` 的调试与 Release 安装包均可免购买使用测试 Pro，且两者包名和本机数据隔离。单元入口为 `test/services/internal_store_backend_test.dart`，原生入口为 `integration_test/android_platform_test.dart` 与 `integration_test/android_internal_test.dart`；Actions 验证 x86_64 Release APK 可覆盖原调试内测包并启动，仅 master 上传各架构安装包。安装、签名和升级见 [Android 内测指南](android-testing.md)，真实 Google 购买验收与测试权益分开记录。

配合 [发布前检查清单](../RELEASE_CHECKLIST.md) 使用。表中列出检查场景和现有测试入口，不代表这些场景已经全部覆盖或通过。

## 如何使用

1. 从本次变更列出受影响的功能，逐项填写发布记录中的测试结果；共享计算、存储、主题和本地化变更须覆盖所有调用方。
2. 每项功能检查正常、边界和失败路径。修复缺陷时补充能复现问题的回归测试，避免只测试实现细节。
3. 记录具体用例、设备/系统/语言、提交、结果及证据；区分自动化、模拟平台、真机和线上验证。
4. 首次安装与旧版升级、空数据与历史数据、断网与恢复、前后台切换及权限拒绝均须按影响范围覆盖。
5. 内测待验证项列入 What to Test；真机、升级、隐私和购买链路按实际结果记录，未执行项标为未验证，不以单元测试替代，也不因缺少人工验收记录阻断已授权送审。

## 功能与测试入口

[资产预测](forecast.md)使用 `test/asset_forecast_test.dart` 验证时间截断、异常值、零分母、模拟复现和月末边界。使用 `test/dashboard_test.dart` 核对手机、平板、隐藏金额及点按切换，购买入口另见 `test/pro_page_test.dart`。

以下代码路径相对于仓库根目录。

| 功能 | 检查场景 | 测试入口示例 |
| --- | --- | --- |
| 年度统计月度复盘 | 现金按已过自然日、股票按最新收盘日对齐同期，周末回退、缺收盘点标记部分合计、单年隐藏历年同期、跨年一月、闰年、空记录、零基数及缺汇率；收入/持仓筛选、全年汇总不变、返回全年、月度同比不重复和手机收益明细末置；手机原地、iPad 左侧复盘/分析与右侧收益明细、统一列表标题、31 语言大字和金额隐藏 | `test/monthly_stock_income_test.dart`、`test/monthly_income_review_test.dart`、`test/monthly_income_review_card_test.dart`、`test/analysis_page_test.dart`、`test/analysis_insights_test.dart`；原生截图 `scripts/capture_monthly_review.py` |
| iOS 系统评分 | 首次使用满 5 天、启动 6 次、至少 3 项，排除演示组合。同版本限次，跨版本至少间隔 120 天。检查保存后切页、继续操作及同步冲突时取消请求。设置中的手动评价入口独立验证目标链接和失败提示 | `test/app_review_test.dart`、`test/settings_l10n_layout_test.dart`、[评分触发条件](app-store-optimization.md#自然流量与原生评分)。开发版单独验证系统面板，不以 TestFlight 判断展示效果。 |
| 工具链与界面库迁移 | Xcode 27.3 / iOS 27.3、Flutter 3.50.3 / Dart 3.14.3；全量格式、分析、业务与 31 语言布局回归，模拟器构建和原生权益测试。独立界面库的 Tooltip 使用相应类型的查找器，继续检查命中区域与语义 | [工具链与首次环境设置](../scripts/README.md#ios-sdk-与-xcode)、`test/support/material_finders.dart`、`test/stock_list_header_test.dart`、`test/asset_reorder_widget_test.dart`、`test/floating_bottom_bar_test.dart`、`test/settings_l10n_layout_test.dart` |
| 发布工具与 CI | 官网、文档、混合变更和 tag 的检查范围，手动上传、构建号、各语言说明、签名权限及符号匹配 | [轻量检查](../scripts/check_release_tools.sh)、[触发范围](../scripts/README.md#ci-触发范围)。不上传真实包 |
| 产品官网 | 三语导航、真实截图、下载地址、八项功能展开和小屏溢出。部署后复核 HTTPS、页面路径和图片 | [构建与浏览器检查](../site/README.md)、`site/check.mjs` |
| 首次使用与演示组合 | 新安装与升级区分、设置入口、跳过与关闭、股票/派息/资产练习、退出清除、真实记录与 Pro 权益隔离；深浅主题、31 语言窄屏及平板大字体 | `test/first_use_demo_test.dart`、`test/demo_data_test.dart`、`integration_test/guide_capture_test.dart`；另做 TestFlight 首装/升级与实际设备验证 |
| [交易账户](trading-accounts.md) | 首次升级、同股多账户、清除归属、加减仓、独立股息、清仓重开、并发修改、重复拒绝、格式 1 至 4 导入和回滚、损坏文件、31 种语言布局 | `test/services/trading_account_compatibility_test.dart`、`test/trading_account_test.dart`、`test/analysis_insights_test.dart`、`test/closed_position_page_test.dart` |
| 平仓记录与股息筛选 | 全部卖出、同一证券重新开仓、补记股息、并发归档、删除与旧数据保护、格式 3 往返、缺失与空归档的区别及损坏备份保护。核对年度统计与股息记录的状态范围、市场筛选、窄屏和大字体 | `test/closed_position_test.dart`、`test/closed_position_page_test.dart`（股票标识、金额列居中与列表留白）、`test/stock_identity_title_test.dart`（名称、代码、币种顺序和窄屏回退）、`test/stock_close_widget_test.dart`、`test/global_stock_widgets_test.dart`、`test/ui_consistency_test.dart` |
| 美股与 ETF 派息 | Nasdaq 超时、证券类型回退、发行人身份、现金收入精度与去重、Yahoo 参考值不预填、限流及缓存。已知 iShares 名称和仅有代码时均不访问其官网 | `test/services/nasdaq_fallback_test.dart`、`test/services/etf_issuer_test.dart`、`test/services/yahoo_dividend_chart_test.dart`、`test/dividend_announcement_test.dart`、`test/company_action_carousel_test.dart`。参见 [Nasdaq 请求核对](implementation-checks/2026-12-18-nasdaq.md) 和 [ETF 联网核对](implementation-checks/2026-12-18-etf.md) |
| 公司行动与派息入口 | 公司行动来源冲突、市场身份、生效日与同日股息、稳定 ID 去重、完整备份导入、后台收益保护、弹窗打开后历史变化、横滑页保持/移除、派息过滤、共用详情及31语言黑白主题 | `test/corporate_action_test.dart`、`test/corporate_action_backup_test.dart`、`test/corporate_action_flow_test.dart`、`test/corporate_action_ui_test.dart`、`integration_test/corporate_action_capture_test.dart`、`test/company_action_carousel_test.dart`、`integration_test/company_action_carousel_capture_test.dart` |
| 自定义股票图片 | 文件入口与相册分离、加载中禁用保存、草稿保留、图片尺寸与坏字段、旧缓存迁移、明确无图片、无缓存设备读取、备份往返、各版本预览及主题/大字 | `test/custom_stock_file_picker_test.dart`、`test/services/custom_stock_image_test.dart`、`test/custom_stock_image_widget_test.dart`、`test/sync_image_conflict_preview_test.dart`、`test/services/backup_service_test.dart`；另做系统权限、HEIC 来源与真实 iCloud 传输验收 |
| 股票搜索与行情 | 各市场搜索、中英名称身份核对与失败回退、搜索补取竞态、双语保存及语言切换、旧持仓刷新补齐/跳过/失败保存、报价币种/单位、延迟/缺失、数据源隔离、失败重试 | `test/global_stock_widgets_test.dart`、`test/services/stock_name_service_test.dart`、`test/services/global_stock_search_test.dart`、`test/services/lse_currency_quote_test.dart`、`test/services/quote_source_isolation_test.dart` |
| 股票曲线与汇率 | 按采样点本地日期折算，缺历史汇率时回退、两种汇率都缺失、保留原始美元记录、切换币种与删除定位。核对展开收起时顶部位置、按钮点击区域和空状态 | `test/services/profit_history_test.dart`、`test/profit_correction_flow_test.dart`、`test/summary_refresh_test.dart`、`test/demo_data_test.dart` |
| 市场交易时间 | 六个市场预置、独立保存与恢复、开收盘边界、特别收盘、设备时区、窄屏大字体、切换配置隔离曲线 | `test/stock_trading_hours_test.dart`、`test/services/stock_session_profit_test.dart` |
| 今日盈亏刷新 | 手动绕过有效报价缓存，失败保留旧缓存；核对跨本地午夜、周末、休市和夏令时的前收价、碎股、费用、平仓与重开；待确认拆合股仍禁止采样 | `test/services/manual_quote_refresh_test.dart`、`test/today_profit_refresh_test.dart`、`test/services/stock_session_profit_test.dart` |
| 收入分析与试算 | 月历与周历切换、长按选择年月、当月明细和来源筛选联动。核对到期资金与派息试算不改原始记录、同比配对与缺失汇率、每股税后股息和大字号双栏布局 | `test/analysis_insights_test.dart`、`test/income_comparison_test.dart`、`test/dividend_copy_layout_test.dart`、`test/utils/stock_calculator_test.dart` |
| 同股多账户股息 | 持仓股息按持仓账户分卡，核对原币及折算值，年度统计与股息记录按股票合计分组、默认折叠、展开各账户实际明细及跳回持仓分析，日历点击已平仓记录打开派息详情。核对同一证券并发请求只执行一次，切换账户不重复查询，后台采样检查所有账户的拆合股状态 | `test/summary_refresh_test.dart`、`test/dividend_copy_layout_test.dart`、`test/trading_account_test.dart`、`test/corporate_action_test.dart`、`test/dividend_announcement_test.dart` |
| [AI 投研](ai-explore/review.md) | 股票卡片入口、Pro、演示返回、平板双栏与窄屏切换、历史筛选、密钥与能力验证、搜索与原文补读、额度及 Token、断网恢复、[研究库重启、隔离与删除](ai-explore/review.md#本机数据验收)、提示词和引文、笔记关联、隐私边界 | `test/app_tab_navigation_test.dart`、`test/explore*_test.dart`、`integration_test/readme_capture_test.dart` |
| 资产总览 | 核对原币与采样汇率、切换币种保留选中日期、选中历史曲线时资产分布仍显示当前数据、离线合并、旧记录迁移、备份恢复与回滚、演示隔离、手机单列、平板双列、金额隐藏、今日涨跌按类型汇总、缺昨日数据、弹窗换日口径说明、热力图超过六只持仓、多账户合并、双指缩放、拖动与复位、按月跳转 | `test/dashboard_test.dart`、`test/services/asset_history_test.dart` |
| 分析与主导航 | 中文标签或正文左滑下一页、右滑上一页。分析末页继续左滑进入股票，股票右滑返回总览，轻点底部分析也重置。短拖回弹，取消或竖滑不翻页，减少动态效果时直接落位。核对右到左语言和热力图手势隔离 | `test/analysis_tabs_test.dart`、`test/app_tab_navigation_test.dart` |
| 玻璃浮窗与选项 | 浅色和深色顶部高光不产生黑带，滚动只裁切实际正文。钱包和股票的菜单宽 280 点，窄窗收窄，保持图标和完整文案 | `test/app_glass_test.dart`、`test/popup_option_spacing_test.dart`、`test/asset_move_test.dart` |
| 资产变动表单 | 增加、减少和转移等宽。选中「减少」时，在标签或正文左滑到「转移」，右滑到「增加」。输入框聚焦后保留光标和选区操作。短拖回弹，快速滑动翻页，横滑无触感。切换保留金额和备注，滑到首尾时主页面仍停在钱包页。iPad 右栏返回按钮使用原生返回图标 | `test/asset_movement_sheet_test.dart` |
| 收益日历与股票分析 | 公开源身份、日期、币种及每十股单位；缺字段、失败缓存、重复登记、实际税后到账额及格式 1/2 备份；六标签点按与滑动切换、末页再次滑动进入股票、离开页面后清除筛选、账户选择和试算，保留顶部标签，跨页定位到指定持仓或记录；后续日程默认 30 天、7/30/180 天的自然日边界、历史公告和无日期；同股多账户独立核对、零笔仍显示核对入口、过去 7/30/180 天的起止日、超过一年的记录和收益类型组合、弹窗高度、年度收益与月均收益、历年同期及闰年边界、全部持仓按换算市值降序、缺失汇率排末尾、隐私模式隐藏金额及占比、大字体和卡片边框距离 | `test/dividend_announcement_test.dart`、`test/income_calendar_test.dart`、`test/analysis_page_test.dart`、`test/analysis_tabs_test.dart`、`test/app_tab_navigation_test.dart`、`test/annual_income_test.dart`、`test/trade_entry_sheet_test.dart`、`test/services/backup_service_test.dart`；公开源限流、真机升级与 iCloud 跨设备另验收 |
| 持仓校正 | 绝对股数与成本、后续买卖、删除重算、独立快照、零／负净投入、精度、磁盘失败重试、今日收益排除差额、备份恢复及 31 语言大字体 | `test/position_adjustment_test.dart`、`test/position_adjustment_sheet_test.dart`、`test/position_adjustment_flow_test.dart`、`test/services/position_adjustment_background_test.dart`、`test/services/backup_service_test.dart`；真机升级和多设备同步另验收 |
| 交易与收益 | 买卖、部分卖出、平仓、费用、股息税率、历史记录和收益曲线（图下切换今天、1/3/6/12 个月、全部，跨日归档后保留一年以前的记录） | `test/utils/stock_calculator_test.dart`、`test/services/stock_data_manager_test.dart`、`test/stock_close_widget_test.dart`、`test/trade_entry_sheet_test.dart`（参考价精度与币种换算、异步输入保护、独立派息股数、超量卖出、平仓取消、手续费及 31 语言窄屏/大字）、`test/profit_chart_test.dart`、`test/profit_chart_color_test.dart`、`test/services/reliable_profit_store_test.dart` |
| 钱包 | 筛选账户不改变顶部合计，卡片和列表共用筛选，首组标题同行切换视图，各组标题行至少 44 点，按标题文字和相邻卡片的可见边缘核对留白，核对手机展开、列表详情和宽屏右栏中「资产明细」与「最近变动」的上下间距，分组、卡片和明细长按拖动，松手落位、跨组限制、长列表滚动、多卡备份恢复 | `test/wallet_test.dart`、`test/services/asset_activity_test.dart` |
| 资产分类与记录 | 内置/地区/自定义分类、增删改、排序、移动和金额汇总 | `test/asset_categories_test.dart`、`test/asset_category_sheet_test.dart`（估值菜单按内容定宽、320 宽大字体、长翻译与 iPad）、`test/utils/asset_calculator_test.dart`、`test/utils/asset_reorder_test.dart`、`test/asset_reorder_widget_test.dart`、`test/asset_move_test.dart`（同模板拖动/修改分类、选择取消、iPad 列表宽度、样式切换、错误提示、菜单首项编辑、卡片只读详情及变动快捷入口） |
| 钱包变更记录 | 旧资产基线、原子保存失败、快照及分类名称、编辑/移动/删除/转存、备注、筛选、损坏数据保护、备份恢复不重复事件 | `test/services/asset_activity_test.dart`（资产改名、分类移动/重命名快照、连续并发改名、旧基线、失败重试和备份恢复）、`test/asset_activity_page_test.dart`（历史名称、机构和备注搜索，已删除资产和同名资产筛选，转存本金、跨币种、隐藏金额与 31 种语言窄屏布局）、`test/asset_reorder_widget_test.dart`（双栏记录与左侧分类独立操作）；另做旧版真机升级与 iCloud 多设备验收 |
| 收入登记与资产分布 | 按来源筛选、存期重建、实际利息登记与更正、备份恢复、总资产不重复计息、原币明细、汇率缺失与变动试算 | `test/income_calendar_test.dart`、`test/asset_move_test.dart`、`test/analysis_page_test.dart`、`test/annual_income_test.dart` |
| 定期到期提醒 | 首次解锁后请求权限、拒绝与设置返回、提前 3 天默认值、单笔覆盖、同一时刻合并、关闭与保存失败恢复 | `test/income_calendar_test.dart`、`test/privacy_widget_test.dart`，真机另验通知投递、切换时区和点按跳转 |
| 详情弹窗 | 标题居中、明暗主题、卡片与按钮边距、长文本、平板横屏、键盘及从右向左的布局 | `test/detail_sheet_layout_test.dart`、`test/ui_consistency_test.dart` |
| 定期自动转存 | 默认关闭与序列化、到期/闰月、跨多期补算、并发读取幂等、金额溢出/保存失败恢复、删除失败后重试、开关持久化、31 语言窄屏/大字体布局、到期日期标记 | `test/time_deposit_auto_renew_test.dart`；另做真机跨日、重启、iCloud 多设备和银行金额核对 |
| 定期本息转存 | 31 语言预填、实际银行金额/新利率、到期限制、取消、免费超额记录更新、保存失败重试、单笔落盘与金额汇总 | `test/time_deposit_rollover_test.dart`；另做真机到期转存验收 |
| 加密货币 | 普通/带单账户、只读权限、现货/合约、估值不完整、断网和缓存保留；钥匙串跨设备增删、重复账户与钱包合并估值、凭证变化清理旧值、读取失败保留数据 | `test/crypto/exchange_client_test.dart`、`test/crypto/crypto_store_test.dart`、`test/crypto/crypto_widgets_test.dart`；原生 `ios/RunnerTests/RunnerTests.swift` 覆盖可同步/解锁属性、旧本机迁移及失败重试、独立删除标记与迟到条目清理。真实多设备钥匙串传播、锁屏及账号切换另做真机验收 |
| 汇率与数字输入 | 成功请求时间持久化，缓存/失败不前移更新时间、源日期过期判断；币种换算、旧单位兼容、各语言统一小数点与千位分组、非法输入和回填后保存 | `test/utils/currency_profit_test.dart`、`test/portfolio_amount_test.dart`、`test/currency_popup_layout_test.dart`（首页与表单的汇率副标题、回调和滚动）、`test/native_currency_widgets_test.dart`、`test/localized_number_input_test.dart`、`test/localized_financial_forms_test.dart` |
| 存储、同步与备份 | 原子提交、版本合并/删除、旧数据迁移、持久待同步任务、回退保护、坏副本、上一版本恢复、导入导出及保留内部文件。按[备份规则](sync-storage.md)验证格式 1、2、3，区分缺少归档和空数组 | `test/services/serde_test.dart`、`test/services/atomic_document_test.dart`、`test/services/atomic_process_crash_test.dart`、`test/services/replicated_document_test.dart`、`test/services/reliable_storage_sync_test.dart`、`test/services/backup_service_test.dart`；另做真实 iCloud 多设备验收 |
| 并发交易与转存 | 两台离线设备卖出引起股数不足、原记录保留、选择后的复合校验和不复现；同一期自动转存只有一条活动 | `test/services/sync_business_safety_test.dart`；真实两设备另验 |
| 账号切换 | 切换后不上传、不读入、保留本机；明确确认才合并，深浅主题/小屏大字 | `test/services/sync_account_boundary_test.dart`、`test/sync_account_recovery_ui_test.dart`、`ios/RunnerTests/RunnerTests.swift`；原生注入令牌与容器模拟不替代实际 Apple 账号切换 |
| 整包导入事务 | 后段失败回滚所有数据组及原备份、SIGKILL 后读取前恢复、与设置和资产保存并发无死锁 | `test/services/storage_transaction_test.dart`、`test/services/backup_import_transaction_test.dart`、`test/support/import_crash_worker.dart` |
| 盈亏历史同步和补算 | 部分卖出后平仓、空仓与重开、含息与不含息、平仓汇率跨设备及备份恢复（`test/services/closed_profit_test.dart`）、交易日切换与旧本地日记录、跨设备日内估值、重置后保留卡片金额、自动 30 天与手动 3/6 个月、1 年，跨年补算、同股去重及限流、收盘价和汇率回退、各市场收盘前后成交、美英夏冬令时、半日市、跨月盘后平仓、交易所休市、全天停牌、缺价跳过重试、优先使用收盘记录并保留旧日线、便携备份与本机回滚 | `test/services/reliable_profit_store_test.dart`、`test/services/profit_history_test.dart`、`test/services/stock_close_backfill_test.dart`、`test/services/manual_close_backfill_test.dart`、`test/services/exchange_close_test.dart`、`integration_test/close_replay_test.dart`、`test/services/profit_migration_pending_test.dart`、`test/profit_correction_flow_test.dart` |
| 总资产曲线与今日涨跌 | UTC 时刻按本地日期归组、完整估值去重、缺数据保留旧曲线、跨设备估值范围、Pro／加密货币分组以及空状态帮助 | `test/services/asset_history_test.dart`、`test/services/position_adjustment_background_test.dart`、`test/dashboard_test.dart` |
| 同步状态与冲突处理 | 开关隐藏入口、手动时间持久化与本地化、成功/失败/下载中、恢复失败保留、成功移除、旧副本不复现、新并发再显示及历史归档 | `test/services/sync_request_history_test.dart`、`test/settings_sync_visibility_test.dart`、`test/sync_request_time_layout_test.dart`、`test/services/resolved_conflict_test.dart`、`test/sync_recovery_page_test.dart` |
| Pro 与购买 | 免费额度、老用户、订阅/买断、取消/待批准、恢复、到期/退款、跨设备 | `test/services/pro_service_test.dart`、`test/services/pro_purchase_test.dart`、`test/pro_limits_widget_test.dart`、`ios/RunnerTests/`；另做 StoreKit/沙盒及生产凭据验证 |
| 隐私与应用锁 | 隐藏金额、Face ID/Touch ID、后台预览、共享快照脱敏和恢复 | `test/privacy_widget_test.dart`、`test/widget_snapshot_service_test.dart`、`ios/RunnerTests/RunnerTests.swift`；另做真机验证 |
| 桌面与锁屏组件 | 四种尺寸、语言、日期/金额、空数据、过期/不完整、隐藏金额、点击跳转 | `test/widget_snapshot_service_test.dart`、`scripts/test_native_l10n.py`；另做 WidgetKit 实测 |
| 多语言与旧记录 | 全量键/参数、语言切换、系统语言、金融术语和旧记录标题 | `test/l10n_catalog_test.dart`、`test/l10n_locale_test.dart`、`test/trade_action_localization_test.dart` |
| 编辑前后对照 | 只显示变化项、改回原值隐藏、无效输入、零余额、派息独立股数、定存与理财总值、保存后保留历史字段 | `test/change_preview_test.dart`、`test/records_sheet_test.dart`（只读权限、独立记录列表、菜单路由、空记录紧凑高度、黑白主题及 31 语言窄屏大字体）、`test/record_detail_layout_test.dart`（交易、校正和拆合股卡片点击不弹详情，核对时间、手续费、处理状态及两倍字号下的手机和平板布局） |
| 确认弹窗 | 黑白主题及纯黑页面的浮层分层与边界、大字体、键盘、长文案滚动、取消不保存、确认仅执行一次、危险按钮字色对比度 | `test/confirmation_dialog_test.dart`、`test/stock_close_widget_test.dart`、`test/pro_purchase_page_test.dart` |
| 空状态 | 详情弹窗、搜索结果、币种分布和记录页无数据时，仅显示图标与一段短提示，在可用区域内居中，图标对齐提示首行，固定图文间距，无第二段说明，不同场景使用语义对应的图标，无独立底色或边框。无原始数据或筛选无匹配时保留搜索、筛选和必要的风险提示，空提示在筛选下方与底栏或重置按钮之间居中 | `test/forecast_access_test.dart`、`test/closed_position_page_test.dart`、`test/explore_evidence_test.dart`、`test/empty_state_layout_test.dart`、`test/home_empty_pages_test.dart`、`test/institution_test.dart`、`test/records_sheet_test.dart`、`test/summary_refresh_test.dart`、`test/analysis_page_test.dart` |
| 布局与交互 | iPhone 窄屏、iPad 横竖屏/分屏、键盘、深浅主题、长文案和 RTL | `test/floating_bottom_bar_test.dart`（底部导航及添加按钮的字号、尺寸、点击和主题，背景/阴影同步按压缩放、取消恢复及减少动态效果）、`test/home_actions_header_test.dart`（三页标题、更多菜单宽度和隐私回调）、`test/empty_state_layout_test.dart`、`test/home_empty_pages_test.dart`（空状态居中及大字体）、`test/popup_option_spacing_test.dart`、`test/summary_refresh_test.dart`（首页汇总与图表间距）、`test/settings_exchange_rate_test.dart`（设置汇率请求时间与异常提示）、`test/stock_list_header_test.dart`、`test/asset_reorder_widget_test.dart`、`test/crypto/crypto_widgets_test.dart`（标题、分类及内容间距和大字换行）、`test/ui_consistency_test.dart`、`test/app_divider_test.dart`、`test/overlay_surface_test.dart`、`test/bottom_sheet_layout_test.dart`、`test/settings_l10n_layout_test.dart`、`test/asset_card_layout_test.dart`；另做设备实测 |
| 设置与外部入口 | 设置持久化、主题/排序、反馈、GitHub 链接和帮助内容 | `test/services/settings_service_test.dart`、`test/services/settings_locale_test.dart`、`test/help_dialog_style_test.dart`、`test/option_components_test.dart`（选项行高度、主次按钮尺寸、选中图标颜色及大字体换行）；另做链接和操作实测 |

本地事务与同步新增测试见 `test/services/atomic_document_test.dart`、`atomic_process_crash_test.dart`、`replicated_document_test.dart`、`reliable_storage_sync_test.dart` 及 `test/sync_recovery_page_test.dart`。覆盖实际 SIGKILL、跨 isolate 顺序、删除标记、损坏校验、旧版本页面保存及显式恢复；真实双设备仍须另验。协议和迁移边界见[同步、保存与恢复](sync-storage.md)。

涉及共享功能时，交叉检查首装与升级、空数据与大数据、免费额度边界与 Pro、弱网与离线。模拟外部接口超时、返回缺失和损坏文件，确认已有金额及缓存不被清零，失败可重试。检查演示数据隔离、评分与通知授权不打断保存，日志和后台预览无敏感内容。

## 设备与语言矩阵

| 维度 | 覆盖要求 |
| --- | --- |
| 设备 | iPhone 窄屏、iPad 横竖屏与分屏；覆盖最低支持 iOS 和当前目标系统。 |
| 布局 | 深浅主题、键盘弹出、大字体、VoiceOver、长文案；弹窗打开后旋转和调整窗口。 |
| 语言 | 按注册表检查 31 种 App 语言和原生资源，版本日志核对简中、繁中和英文。按[平台映射](localization.md#平台语言映射)检查商店文案并记录缺失与回退。验证手动切换、跟随系统、重启、繁简中文、葡萄牙语地区及 RTL。 |
| 数字 | 各语言金额统一显示为 `1,234,567.89`，回填和粘贴用 `1234567.89`。检查小数键输入、费用与税率、币种单位、保存结果，以及粘贴带逗号的金额时是否保留原值。 |
| 组件 | 小号/中号桌面、行内/矩形锁屏；空数据、过期、不完整、隐藏金额、语言切换和点击跳转。 |
| 真实链路 | TestFlight 安装、iCloud 多设备、行情/交易所只读连接、StoreKit 沙盒及生产老用户凭据分别记录。 |

修改功能或测试文件后同步维护此索引。详细行为见 [组件](widgets.md)、[加密货币同步](crypto-sync.md)、[钱包与资产分类](asset-categories.md)、[Pro](pro.md) 和 [购买测试](pro-testing.md)。

TestFlight 构建 39 的表单保存状态及股票记录权限，检查入口与边界见[表单保存与记录权限](form-save-and-record-permissions.md)。普通交易和校正无编辑删除入口，只有派息可编辑删除；已有测试中的历史交易编辑预期已替换为只读与防删除检查。

手机底部弹窗与平板居中弹窗的布局回归见 `test/bottom_sheet_layout_test.dart`，覆盖横竖屏、分屏与键盘避让。弹窗间距回归见 `test/sheet_content_spacing_test.dart`：短表单随内容收缩，隐藏变更预览不占位，修改再还原后恢复原高度；长内容、键盘和深浅主题由 `test/bottom_sheet_layout_test.dart` 覆盖。

股票分组卡片回归见 `test/dividend_receipt_card_test.dart`：多账户只显示一张卡片，笔数及实际税后到账合计正确，零值保留，展开/折叠与隐私隐藏正常，逐笔只显示摘要，点击打开原账户记录详情，返回保留展开状态；`test/dividend_copy_layout_test.dart` 覆盖 31 种语言的小屏大字、年份筛选及持仓跳转。

年度贡献卡片：`test/annual_dividend_contribution_test.dart` 覆盖跨账户／平仓汇总、实收金额、统一币种、收入范围分母、同月同比、闰日及缺失基数／汇率；`test/annual_dividend_card_test.dart` 覆盖 31 语言窄屏大字号、账户汇总、跳转及隐私隐藏。分析页原有测试另覆盖实际／演示账户、手机／iPad、年份及持仓范围联动。`scripts/capture_dividend_groups.py` 在专用手机和 iPad 各采集 10 个年度统计与股息记录场景。
