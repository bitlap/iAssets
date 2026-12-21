/// 平台专用文案，其他语言回退英文，避免错误声称 Apple 购买或凭证同步。
String? androidText(String language, String key, String original) {
  final table = androidTranslations[language] ?? androidTranslations['en']!;
  return table[key] ??
      (original.contains('iCloud')
          ? original.replaceAll('iCloud', 'Google Drive')
          : null);
}

/// Android 平台覆盖与专用键；其余语言明确回退英文。
const androidTranslations = {'en': _en, 'zh': _zh, 'zh_Hant': _hant};

const _en = {
  'internalPro': 'Test Pro',
  'internalLocalOnly': 'Test build: portfolio data stays on this device. Google sync is not connected.',
  'syncSettingsLabel': 'Google Drive sync',
  'syncScope': 'Sync portfolio data with your Google account. Privacy settings, reminders and API credentials stay on this device.',
  'cryptoRemoveConfirm': 'Remove this connection and its credentials from this device? Your exchange account is unchanged.',
  'cryptoNotesBody': 'Use a dedicated read-only API key. Disable trading, withdrawals and transfers. This app only queries data and never trades. Credentials are encrypted with AndroidKeyStore on this device; they are excluded from Google Drive sync, system backup and JSON exports. Check IP restrictions. Market prices and exchange rates are estimates for reference only.',
  'cryptoLeadNotesBody': 'Use a dedicated read-only API key for each lead portfolio. Add Spot and Futures separately. Disable trading where possible, and disable withdrawals and transfers. This app never trades. Credentials are encrypted with AndroidKeyStore on this device and are excluded from cloud sync and backups. Valuations are estimates for reference only.',
  'proRenewalTerms': 'Monthly and annual plans renew automatically until canceled in Google Play. Manage or cancel in Google Play subscription settings. Lifetime is a one-time purchase. Apple and Google Play purchases and restores are separate.',
  'proNotConfigured': 'Google Play purchases are not available yet.',
  'proDataStorage': 'Local storage · Your own Google Drive sync',
};
const _zh = {
  'internalPro': '内测 Pro',
  'internalLocalOnly': '内测版仅在本机保存数据，Google 同步尚未接通。',
  'syncSettingsLabel': 'Google Drive 同步',
  'syncScope': '通过 Google 账号同步资产数据。隐私设置、提醒和 API 凭证仅保存在本机。',
  'cryptoRemoveConfirm': '移除此连接及本机保存的凭证？不会影响交易所账户。',
  'cryptoNotesBody': '优先使用专用只读 API，关闭交易、提现和划转权限。带交易权限的密钥有资产损失风险，请谨慎；测试通过并确认风险后仍可添加。本应用只查询，不执行交易。凭证通过 AndroidKeyStore 在本机加密保存，不参与 Google Drive 同步、系统备份或 JSON 导出。请核对 IP 限制。币价和汇率估值仅供参考。',
  'cryptoLeadNotesBody': '优先使用对应带单组合的只读 API，现货和合约分别添加。部分专用密钥具有交易权限，有资产损失风险，请谨慎；测试通过并确认风险后仍可添加。尽可能关闭交易，并关闭提现和划转。本应用不执行交易。凭证通过 AndroidKeyStore 在本机加密保存，不参与云同步或备份。估值仅供参考。',
  'proRenewalTerms': '月付和年付通过 Google Play 自动续订，可在 Google Play 订阅设置中管理或取消。买断为一次性购买。Apple 与 Google Play 分别购买和恢复权益。',
  'proNotConfigured': 'Google Play 购买尚未开放。',
  'proDataStorage': '本地保存 · 自己的 Google Drive 同步',
};
const _hant = {
  'internalPro': '內測 Pro',
  'internalLocalOnly': '內測版僅在本機保存資料，Google 同步尚未接通。',
  'syncSettingsLabel': 'Google Drive 同步',
  'syncScope': '透過 Google 帳號同步資產資料。隱私設定、提醒和 API 憑證僅保存在本機。',
  'cryptoRemoveConfirm': '移除此連線及本機保存的憑證？不會影響交易所帳戶。',
  'cryptoNotesBody': '優先使用專用唯讀 API，關閉交易、提領和劃轉權限。具交易權限的金鑰有資產損失風險，請謹慎；測試通過並確認風險後仍可新增。本應用僅查詢，不執行交易。憑證透過 AndroidKeyStore 在本機加密保存，不參與 Google Drive 同步、系統備份或 JSON 匯出。請核對 IP 限制。幣價和匯率估值僅供參考。',
  'cryptoLeadNotesBody': '優先使用對應帶單組合的唯讀 API，現貨和合約分別新增。部分專用金鑰具有交易權限，有資產損失風險，請謹慎；測試通過並確認風險後仍可新增。盡可能關閉交易，並關閉提領和劃轉。本應用不執行交易。憑證透過 AndroidKeyStore 在本機加密保存，不參與雲端同步或備份。估值僅供參考。',
  'proRenewalTerms': '月付和年付透過 Google Play 自動續訂，可在 Google Play 訂閱設定中管理或取消。買斷為一次性購買。Apple 與 Google Play 分別購買和恢復權益。',
  'proNotConfigured': 'Google Play 購買尚未開放。',
  'proDataStorage': '本機保存 · 自己的 Google Drive 同步',
};
