import '../l10n/l10n.dart';
import '../models/asset_account.dart';
import 'institution_picker_names.dart';

part 'institution_catalog.dart';
part 'brokerage_catalog.dart';

/// Offline display metadata. Neither search text nor icon URLs enter asset data.
class Institution {
  final String id, market, zh, hant, en, file, _aliases;
  final String? shortZh, shortHant;
  final bool digital;
  final bool isWallet;
  final Map<String, String> localizedNames;
  const Institution._(
    this.id,
    this.market,
    this.zh,
    this.hant,
    this.en,
    this.file,
    this._aliases, {
    this.shortZh,
    this.shortHant,
    this.digital = false,
    this.isWallet = false,
    this.localizedNames = const {},
  });

  // Every region inherits the same English subtitle order.
  static final all = List<Institution>.unmodifiable(
    [..._catalog, ..._brokerages]..sort((a, b) {
      final byName = a.secondary.toLowerCase().compareTo(
        b.secondary.toLowerCase(),
      );
      return byName != 0 ? byName : a.id.compareTo(b.id);
    }),
  );
  static final _brokerageSet = _brokerages.toSet();
  bool get isBrokerage => _brokerageSet.contains(this);

  static final _byId = {for (final item in all) item.id: item};
  static Institution? find(String? id) => _byId[id];
  static String label(String? id) => find(id)?.displayName ?? id ?? '—';
  String get path => 'assets/institutions/$file';
  // Picker-only wording must not change card labels or history snapshots.
  String get displayName => switch (L10n.currentLang) {
    L10n.langZh => shortZh ?? zh,
    L10n.langZhHant => shortHant ?? hant,
    final lang => localizedNames[lang] ?? en,
  };

  String get _typeKey => isBrokerage
      ? 'institutionBrokerType'
      : isWallet
      ? 'institutionWalletType'
      : 'institutionBankType';

  String get primary => institutionPickerNames[L10n.currentLang]![id]!;
  String get secondary => en;

  static const _regions = {
    'CN': '中国大陆 China Mainland',
    'HK': '中国香港 Hong Kong HongKong',
    'MO': '中国澳门 Macau Macao',
    'US': '美国 United States USA',
    'UK': '英国 United Kingdom Britain GB',
    'JP': '日本 Japan',
    'EU': '欧洲 Europe',
    'SG': '新加坡 Singapore',
    'CA': '加拿大 Canada',
    'AU': '澳大利亚 Australia',
  };
  static Iterable<String> get markets => _regions.keys;
  static String region(String code) => L10n.t('assetRegion$code');

  static final _punctuation = RegExp(r'[\s.()（）,·・\-]+');
  static final _wideLatin = RegExp(r'[Ａ-Ｚａ-ｚ０-９]');
  static String _normalize(String s) {
    const from =
        '銀國滙匯豐農興業設聯華眾臺儲東發廣亞歐蘭門螞蟻數擬網億橋賬虛際創陽陸寶動達賞雲閃錢證劵資長龍貝萬實義éèëáàäãíóöúüçñ';
    const to =
        '银国汇汇丰农兴业设联华众台储东发广亚欧兰门蚂蚁数拟网亿桥账虚际创阳陆宝动达赏云闪钱证券资长龙贝万实义eeeaaaaioouucn';
    // Full-width Latin letters and digits are common with Japanese keyboards.
    final narrow = s.replaceAllMapped(
      _wideLatin,
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
    );
    return narrow.toLowerCase().replaceAll(_punctuation, '').split('').map((c) {
      final i = from.indexOf(c);
      return i < 0 ? c : to[i];
    }).join();
  }

  static final _index = {
    for (final item in all)
      item: {
        item.id,
        item.zh,
        item.hant,
        item.en,
        ...item.localizedNames.values,
        for (final names in institutionPickerNames.values) names[item.id]!,
        ?item.shortZh,
        ?item.shortHant,
        ...item._aliases.split(' '),
        if (item.isBrokerage) ...[
          '券商',
          '证券',
          '证券公司',
          '股票',
          'broker',
          'brokerage',
          'stockbroker',
          'securities',
        ],
        if (item.digital) ...[
          '数字银行',
          '虚拟银行',
          '互联网银行',
          '网银',
          'digitalbank',
          'onlinebank',
          'neobank',
        ],
      }.map(_normalize).toSet(),
  };

  static List<Institution> search(String input, {String? market}) {
    final query = _normalize(input);
    final candidates = market == null
        ? all
        : all.where((item) => item.market == market);
    if (query.isEmpty) return candidates.toList();
    if (query == _normalize(L10n.t('institutionBrokers'))) {
      return candidates.where((item) => item.isBrokerage).toList();
    }
    for (final key in const [
      'institutionBankType',
      'institutionWalletType',
      'institutionBrokerType',
    ]) {
      if (query == _normalize(L10n.t(key))) {
        return candidates.where((item) => item._typeKey == key).toList();
      }
    }
    final places = {
      for (final entry in _regions.entries)
        entry.key: {
          entry.key,
          region(entry.key),
          entry.value.split(' ').first.replaceFirst('中国', ''),
          ...entry.value.split(' '),
          if (entry.key == 'CN') ...['中国', 'A股'],
          if (entry.key == 'HK') '港股',
          if (entry.key == 'US') ...['United States', '美股'],
          if (entry.key == 'SG') '新加坡股市',
          if (entry.key == 'UK') ...['英股', 'United Kingdom'],
        }.map(_normalize).toSet(),
    };
    // Bucket by relevance, retaining English subtitle order for ties.
    final matches = List.generate(6, (_) => <Institution>[]);
    for (final item in candidates) {
      final terms = _index[item]!;
      if (terms.contains(query)) {
        // A branch may also list the parent institution's name as an alias.
        final isTitle = _normalize(item.primary) == query;
        matches[isTitle ? 0 : 1].add(item);
      } else if (terms.any((t) => t.startsWith(query))) {
        matches[2].add(item);
      } else if (terms.any((t) => t.contains(query))) {
        matches[3].add(item);
      } else {
        for (final place in places[item.market]!) {
          if (query == place) {
            matches[5].add(item);
            break;
          }
          final rest = query.startsWith(place)
              ? query.substring(place.length)
              : query.endsWith(place)
              ? query.substring(0, query.length - place.length)
              : '';
          if (rest.isNotEmpty && terms.any((t) => t.contains(rest))) {
            matches[4].add(item);
            break;
          }
        }
      }
    }
    return matches.expand((group) => group).toList();
  }

  /// Only use the current portfolio, including its isolated demo scope.
  static List<Institution> recent(Iterable<AssetBase> assets) {
    final latest = <Institution, int>{};
    for (final asset in assets) {
      final item = find(asset.institutionId);
      if (item == null) continue;
      final time =
          (asset.updatedAt ?? asset.createdAt)?.millisecondsSinceEpoch ?? 0;
      if ((latest[item] ?? -1) < time) latest[item] = time;
    }
    return (latest.keys.toList()
          ..sort((a, b) => latest[b]!.compareTo(latest[a]!)))
        .take(4)
        .toList();
  }
}
