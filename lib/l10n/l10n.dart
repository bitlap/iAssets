import 'dart:async';
import 'dart:io';

import '../config/free_plan.dart';

import 'android_strings.dart';
import 'hong_kong.dart';

import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'strings_zh.dart';
import 'strings_en.dart';
import 'strings_zh_hant.dart';
import 'strings_ja.dart';
import 'strings_ko.dart';
import 'strings_fr.dart';
import 'strings_de.dart';
import 'strings_es.dart';
import 'strings_pt_br.dart';
import 'strings_it.dart';
import 'strings_ru.dart';
import 'strings_ar.dart';
import 'strings_hi.dart';
import 'strings_id.dart';
import 'strings_vi.dart';
import 'strings_th.dart';
import 'strings_tr.dart';
import 'strings_nl.dart';
import 'strings_pl.dart';
import 'strings_pt_pt.dart';
import 'strings_uk.dart';
import 'strings_ms.dart';
import 'strings_bn.dart';
import 'strings_he.dart';
import 'strings_sv.dart';
import 'strings_da.dart';
import 'strings_nb.dart';
import 'strings_fi.dart';
import 'strings_cs.dart';
import 'strings_ro.dart';
import 'strings_el.dart';

// Switching between a fixed language and the system may change number and
// date formats even when the resolved translation is identical.
class _LanguageNotifier extends ValueNotifier<String> {
  _LanguageNotifier(super.value);

  void update(String language, {required bool modeChanged}) {
    if (value == language && modeChanged) {
      notifyListeners();
    } else {
      value = language;
    }
  }
}

/// Shared language registry for preferences, Flutter locales and translations.
class L10n {
  L10n._();

  static const String langSystem = 'system';
  static const String langZh = 'zh';
  static const String langZhHant = 'zh_Hant';
  static const String langEn = 'en';

  /// Names stay in their own language so users can always find their language.
  static const languages = <String, ({String name, Locale locale})>{
    langZh: (name: '简体中文', locale: Locale('zh', 'CN')),
    langZhHant: (
      name: '繁體中文',
      locale: Locale.fromSubtags(
        languageCode: 'zh',
        scriptCode: 'Hant',
        countryCode: 'TW',
      ),
    ),
    langEn: (name: 'English', locale: Locale('en', 'US')),
    'ja': (name: '日本語', locale: Locale('ja')),
    'ko': (name: '한국어', locale: Locale('ko')),
    'fr': (name: 'Français', locale: Locale('fr')),
    'de': (name: 'Deutsch', locale: Locale('de')),
    'es': (name: 'Español', locale: Locale('es')),
    'pt_BR': (name: 'Português (Brasil)', locale: Locale('pt', 'BR')),
    'it': (name: 'Italiano', locale: Locale('it')),
    'ru': (name: 'Русский', locale: Locale('ru')),
    'ar': (name: 'العربية', locale: Locale('ar')),
    'hi': (name: 'हिन्दी', locale: Locale('hi')),
    'id': (name: 'Bahasa Indonesia', locale: Locale('id')),
    'vi': (name: 'Tiếng Việt', locale: Locale('vi')),
    'th': (name: 'ไทย', locale: Locale('th')),
    'tr': (name: 'Türkçe', locale: Locale('tr')),
    'nl': (name: 'Nederlands', locale: Locale('nl')),
    'pl': (name: 'Polski', locale: Locale('pl')),
    'pt_PT': (name: 'Português (Portugal)', locale: Locale('pt', 'PT')),
    'uk': (name: 'Українська', locale: Locale('uk')),
    'ms': (name: 'Bahasa Melayu', locale: Locale('ms')),
    'bn': (name: 'বাংলা', locale: Locale('bn')),
    'he': (name: 'עברית', locale: Locale('he')),
    'sv': (name: 'Svenska', locale: Locale('sv')),
    'da': (name: 'Dansk', locale: Locale('da')),
    'nb': (name: 'Norsk bokmål', locale: Locale('nb')),
    'fi': (name: 'Suomi', locale: Locale('fi')),
    'cs': (name: 'Čeština', locale: Locale('cs')),
    'ro': (name: 'Română', locale: Locale('ro')),
    'el': (name: 'Ελληνικά', locale: Locale('el')),
  };

  static const translations = <String, Map<String, String>>{
    langZh: stringsZh,
    langZhHant: stringsZhHant,
    langEn: stringsEn,
    'ja': stringsJa,
    'ko': stringsKo,
    'fr': stringsFr,
    'de': stringsDe,
    'es': stringsEs,
    'pt_BR': stringsPtBr,
    'it': stringsIt,
    'ru': stringsRu,
    'ar': stringsAr,
    'hi': stringsHi,
    'id': stringsId,
    'vi': stringsVi,
    'th': stringsTh,
    'tr': stringsTr,
    'nl': stringsNl,
    'pl': stringsPl,
    'pt_PT': stringsPtPt,
    'uk': stringsUk,
    'ms': stringsMs,
    'bn': stringsBn,
    'he': stringsHe,
    'sv': stringsSv,
    'da': stringsDa,
    'nb': stringsNb,
    'fi': stringsFi,
    'cs': stringsCs,
    'ro': stringsRo,
    'el': stringsEl,
  };

  static String currentLang = langZh;
  static Locale currentLocale = const Locale('zh', 'CN');
  static bool followSystem = false;
  static Locale deviceLocale = const Locale('zh', 'CN');
  static final _language = _LanguageNotifier(langZh);
  static ValueNotifier<String> get notifier => _language;

  // 英文共用一份翻译。跟随系统时保留支持的区域日期、时制和每周首日。
  static const _regionalEnglish = [
    Locale('en', 'GB'),
    Locale('en', 'IE'),
    Locale('en', 'CA'),
    Locale('en', 'AU'),
    Locale('en', 'NZ'),
  ];

  static const _hongKong = Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hant',
    countryCode: 'HK',
  );
  static bool get isHongKong => currentLocale == _hongKong;

  static List<Locale> get supportedLocales => [
    for (final language in languages.values) language.locale,
    ..._regionalEnglish,
    _hongKong,
    const Locale('zh', 'TW'),
    const Locale('zh', 'HK'),
  ];

  static String get listSeparator => switch (currentLang) {
    langZh || langZhHant => '，',
    'ja' => '、',
    'ar' => '، ',
    _ => ', ',
  };

  static bool get isRtl => const {'ar', 'he'}.contains(currentLang);
  static String get intlLocale {
    // 本地符号同步装载，独立组件首次格式化时也能使用默认语言。
    unawaited(_dateFormatting);
    // intl 的繁中日期符号按地区注册，传入带 Hant 的代码会回退到 zh。
    if (isHongKong) return 'zh_HK';
    if (currentLang == langZhHant) return 'zh_TW';
    return currentLocale.toString();
  }

  // Local intl symbols initialize synchronously; cache the completed future.
  static final Future<void> _dateFormatting = initializeDateFormatting();

  /// 旧版设置或备份可能引用当前版本不再提供的语言。
  static String normalizePreference(String? preferred) {
    if (preferred == null || preferred == langSystem) return langSystem;
    return languages.containsKey(preferred) ? preferred : langEn;
  }

  static void applyLanguage(String preferred) {
    unawaited(_dateFormatting);
    final wasSystem = followSystem;
    followSystem = preferred == langSystem;
    final lang = followSystem
        ? resolveSystemLang(deviceLocale)
        : normalizePreference(preferred);
    currentLang = lang;
    final region = Locale(deviceLocale.languageCode, deviceLocale.countryCode);
    currentLocale = localeOf(lang);
    if (lang == langZhHant && region.countryCode == 'HK') {
      currentLocale = _hongKong;
    } else if (followSystem && _regionalEnglish.contains(region)) {
      currentLocale = region;
    }
    Intl.defaultLocale = intlLocale;
    _language.update(lang, modeChanged: wasSystem != followSystem);
  }

  static String t(String key) {
    if (currentLang == langEn && key == 'timeDeposit') {
      if (deviceLocale.countryCode == 'US') {
        return 'Certificate of deposit (CD)';
      }
      if (deviceLocale.countryCode == 'GB') return 'Fixed-term deposit';
    }
    final text =
        (isHongKong ? hongKongText[key] : null) ??
        translations[currentLang]?[key] ??
        stringsEn[key] ??
        stringsZh[key] ??
        key;
    final value = Platform.isAndroid
        ? androidText(currentLang, key, text) ?? text
        : text;
    if (value.contains('{limit}')) {
      return value.replaceAll('{limit}', freePortfolioLimit.toString());
    }
    return value;
  }

  // 香港的證券戶口和交易所帳戶使用不同稱呼。
  // 股票卡片使用繁中短称，为金额保留空间。
  static String get stockResearchLabel =>
      currentLang == langZhHant ? 'AI 投研' : t('exploreTitle');

  static String get allStockAccounts => isHongKong ? '全部戶口' : t('cryptoAll');
  static String get exchangeAccount =>
      isHongKong ? '交易帳戶' : t('tradingAccount');

  static String dailyComparisonHelp(String detailKey) =>
      "${t('dailyComparisonTimeHelp')}\n\n${t(detailKey)}";

  /// 基数变化使用当前语言的 CLDR 规则，不以 count == 1 代替所有语言。
  static String counted(String key, int count, {String? parameter}) {
    final result = Intl.plural(
      count,
      zero: currentLang == 'ar' ? t('${key}Few') : null,
      one: t('${key}One'),
      two: t('${key}Two'),
      few: t('${key}Few'),
      many: t(key),
      other: t(key),
      locale: intlLocale,
    );
    return parameter == null
        ? result
        : result.replaceAll(
            '{$parameter}',
            NumberFormat('0', intlLocale).format(count),
          );
  }

  /// 股数支持碎股，不能使用只接受整数的 counted。
  static String stockShareCount(num count) {
    // intl 0.20.2 用 round() 取 CLDR 的整数部分。以下语言的碎股需要按截断值选词。
    if (count % 1 != 0) {
      switch (currentLang) {
        case 'fr':
        case 'pt_BR':
        case 'da':
          return t(count < 2 ? 'stockShareCountOne' : 'stockShareCount');
        case 'he':
          return t(count < 1 ? 'stockShareCountOne' : 'stockShareCount');
      }
    }
    return Intl.pluralLogic(
      count,
      locale: intlLocale,
      useExplicitNumberCases: false,
      one: t('stockShareCountOne'),
      two: t('stockShareCountTwo'),
      few: t('stockShareCountFew'),
      many: t('stockShareCountMany'),
      other: t('stockShareCount'),
    );
  }

  static String resolveSystemLang(Locale locale) {
    final code = switch (locale.languageCode) {
      'no' => 'nb',
      'iw' => 'he',
      'in' => 'id',
      _ => locale.languageCode,
    };
    if (code == 'zh') {
      if (locale.scriptCode == 'Hant') return langZhHant;
      if (locale.scriptCode == 'Hans') return langZh;
      return const {'TW', 'HK', 'MO'}.contains(locale.countryCode)
          ? langZhHant
          : langZh;
    }
    if (code == 'pt') return locale.countryCode == 'PT' ? 'pt_PT' : 'pt_BR';
    return languages.containsKey(code) ? code : langEn;
  }

  static Locale localeOf(String lang) =>
      languages[lang]?.locale ?? languages[langEn]!.locale;
}
