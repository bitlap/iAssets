# 未发布

## 简体中文

- 改进 iCloud 记录合并与删除同步，保留冲突版本。设置支持按数据类型处理冲突、重新同步，并显示手动同步的尝试和成功时间。
- 股票、交易和派息一起保存；读取损坏或保存失败时保留原数据，避免显示错误的空资产。
- 备份包含盈亏记录与冲突恢复历史，继续支持旧格式导入；本机保存与云端同步结果分别提示。
- 自定义股票图片支持同步与备份，选图失败说明具体原因；恢复成功的记录自动移出冲突列表。
- 切换 iCloud 账号时暂停同步并确认合并；并发卖出造成股数不足时保留记录供选择，同一期自动转存不再重复记账。
- 整包备份导入失败自动恢复原数据，中途退出后也会先恢复未完成的导入。

## 繁體中文

- 改善 iCloud 記錄合併與刪除同步，保留衝突版本。設定支援按資料類型處理衝突、重新同步，並顯示手動同步的嘗試與成功時間。
- 股票、交易與派息一併儲存；讀取損壞或儲存失敗時保留原資料，避免顯示錯誤的空資產。
- 備份包含盈虧紀錄與衝突復原歷史，繼續支援舊格式匯入；本機儲存與雲端同步結果分別提示。
- 自訂股票圖片支援同步與備份，選圖失敗說明具體原因；復原成功的紀錄自動移出衝突清單。
- 切換 iCloud 帳號時暫停同步並確認合併；並行賣出造成股數不足時保留紀錄供選擇，同一期自動轉存不再重複記帳。
- 整份備份匯入失敗會自動恢復原資料，中途退出後也會先復原未完成的匯入。

## English

- Improve iCloud record merging and deletion sync and retain conflicting versions. In Settings, manage conflicts by data type, resync and view manual sync attempt and success times.
- Save stocks, trades and dividends together. Preserve existing data when reading damaged files or when a save fails, instead of displaying incorrect empty assets.
- Include profit/loss and conflict recovery history in backups and continue to import older formats. Report local saves and cloud sync results separately.
- Sync and back up custom stock images, explain image selection failures, and remove resolved records from the pending conflict list.
- Pause sync for confirmation when the iCloud account changes. Retain concurrent sales for review when shares are insufficient, and avoid duplicate activity for the same automatic deposit renewal.
- Restore original data if a full backup import fails, including recovery after the app exits during import.
