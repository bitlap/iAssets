# 交易日历维护

[六个市场的日期依据和时间口径](sync-storage.md#交易所日历)适用于内置数据、GitHub 发布文件及历史日线。更新前核实交易所公告，把公告链接和生效时间写入 PR。

1. 修改 [calendar/v1.json](../calendar/v1.json)，递增整数 `version`（年月日及两位序号）。兼容更新保持 `schema: 1`。六个市场各用交易所时区作为键，日期使用当地的 `YYYY-MM-DD`。
2. 每个日期只出现一次。整日休市用 `"closed"`，取消旧例外用 `"regular"`。特殊交易日用 `{"open":"10:00","close":"16:30"}`，可仅指定一侧，另一侧按常规时间。保留所有历史条目，禁止删键回滚。周末始终休市。美股常规节日、港英年末半日市等规则在代码中计算，按日例外优先。
3. 运行 `python3 scripts/embed_market_calendar.py` 生成离线副本，再运行 `flutter test test/services/market_calendar_test.dart test/services/holiday_session_test.dart test/services/exchange_close_test.dart`。同时提交源文件和副本。每个市场每年最多 65 条，文件最多 128 KiB，超时 10 秒，不跟随重定向。
4. 检查 `calendar/` 只包含公开的 `v1.json`。经授权后从已核实的提交导出该文件，在同仓库 `market-calendar` 分支根目录更新，保留远端分支历史，禁止强推。回读 [公开文件](https://raw.githubusercontent.com/bitlap/iAssets/market-calendar/v1.json)，与提交逐字节比较。缓存尚未更新时稍后回读。

日历分支可独立发布，无须重新打包。下次构建前将最新版本同步进内置副本。若发布内容有误，用更高版本显式纠正。若修改格式，另建文件版本并保留旧地址。更新不重写已保存的历史成交或手动校正。
