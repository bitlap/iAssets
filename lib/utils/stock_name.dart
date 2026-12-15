import '../l10n/l10n.dart';

/// 名称显示与网络查询共用同一条规则，跟随系统时使用解析后的语言。
bool get usesEnglishStockNames => L10n.currentLang != L10n.langZh;

/// 简体优先来源名称，其他语言优先已核对的英文名；不机器翻译证券身份。
String localizedStockName(String original, String? english) =>
    usesEnglishStockNames && english?.trim().isNotEmpty == true
    ? english!.trim()
    : original;
