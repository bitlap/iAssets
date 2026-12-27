import '../l10n/l10n.dart';

class SettingsConfig {
  SettingsConfig._();

  // 设置页 分区标题
  static String get settingsTitle => L10n.t('settingsTitle');
  static String get sectionGeneral => L10n.t('sectionGeneral');
  static String get themeLabel => L10n.t('themeLabel');
  static String get themeSystem => L10n.t('themeSystem');
  static String get themeLight => L10n.t('themeLight');
  static String get themeDark => L10n.t('themeDark');
  static String get languageLabel => L10n.t('languageLabel');
  static String get redUpGreenDown => L10n.t('redUpGreenDown');
  static String get languageAuto => L10n.t('languageAuto');
  static String get languageZh => L10n.t('languageZh');
  static String get languageZhHant => L10n.t('languageZhHant');
  static String get languageEn => L10n.t('languageEn');
  static String get sectionCurrency => L10n.t('sectionCurrency');
  static String get sectionStock => L10n.t('sectionStock');
  static String get sectionSync => L10n.t('sectionSync');
  static String get sectionOther => L10n.t('sectionOther');

  // 股票设置 文案
  static String get syncSettingsLabel => L10n.t('syncSettingsLabel');
  static String get syncScope => L10n.t('syncScope');
  static String get sortLabel => L10n.t('sortLabel');
  static String get sortByProfit => L10n.t('sortByProfit');
  static String get sortByHoldings => L10n.t('sortByHoldings');
  static String get sortByName => L10n.t('sortByName');
  static String get sortByManual => L10n.t('sortByManual');
  static String get sortByAssetName => L10n.t('sortByAssetName');
  static String get sortByAssetAmount => L10n.t('sortByAssetAmount');
  static String get sortDirectionLabel => L10n.t('sortDirectionLabel');
  static String get sortAscending => L10n.t('sortAscending');
  static String get sortDescending => L10n.t('sortDescending');

  // 其他设置 文案
  static String get feedbackLabel => L10n.t('feedbackLabel');
  static String get rateAppLabel => L10n.t('rateAppLabel');
  static String get versionLabel => L10n.t('versionLabel');

  // 反馈提示
  static String get feedbackTitle => L10n.t('feedbackTitle');
  static String get feedbackHint => L10n.t('feedbackHint');
  static String get contactEmail => L10n.t('contactEmail');
  static String get contactWechat => L10n.t('contactWechat');

  // 手续费设置 文案
  static String get sectionFee => L10n.t('sectionFee');
  static String get feeTypeLabel => L10n.t('feeTypeLabel');
  static String get feeTypePercentage => L10n.t('feeTypePercentage');
  static String get feeTypeFixed => L10n.t('feeTypeFixed');
  static String get feeValueLabel => L10n.t('feeValueLabel');
  static String get feeValueHint => L10n.t('feeValueHint');
  static String get feeAmountLabel => L10n.t('feeAmountLabel');
  static String get feeAmountHint => L10n.t('feeAmountHint');
  static String get feeSummary => L10n.t('feeSummary');
}
