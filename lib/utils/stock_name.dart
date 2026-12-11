import '../l10n/l10n.dart';

/// 简体优先来源名称，其他语言优先已核对的英文名；不机器翻译证券身份。
String localizedStockName(String original, String? english) =>
    L10n.currentLang != L10n.langZh && english?.trim().isNotEmpty == true
    ? english!.trim()
    : original;
