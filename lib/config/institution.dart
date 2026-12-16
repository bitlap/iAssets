import '../l10n/l10n.dart';
import '../models/asset_account.dart';

part 'institution_catalog.dart';

/// Offline display metadata. Neither search text nor icon URLs enter asset data.
class Institution {
  final String id, market, zh, hant, en, file, _aliases;
  final String? shortZh, shortHant;
  final bool digital;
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
  });

  static const all = _catalog;
  static final _byId = {for (final item in all) item.id: item};
  static Institution? find(String? id) => _byId[id];
  static String label(String? id) => find(id)?.displayName ?? id ?? '—';
  String get path => 'assets/institutions/$file';
  static bool get _traditional => L10n.currentLang == L10n.langZhHant;
  static bool get _chinese => _traditional || L10n.currentLang == L10n.langZh;
  String get displayName => !_chinese
      ? en
      : _traditional
      ? shortHant ?? hant
      : shortZh ?? zh;
  String get _localName => _traditional ? hant : zh;
  String get primary => _chinese ? _localName : en;
  String get secondary => _chinese ? en : zh;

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

  static final _punctuation = RegExp(r'[\s.()（）,·\-]+');
  static String _normalize(String s) {
    const from = '銀國滙匯豐農興業設聯華眾臺儲東發廣亞歐蘭門螞蟻數擬網億橋賬虛際創陽陸寶動達賞雲閃錢éèëáàäãíóöúüçñ';
    const to = '银国汇汇丰农兴业设联华众台储东发广亚欧兰门蚂蚁数拟网亿桥账虚际创阳陆宝动达赏云闪钱eeeaaaaioouucn';
    return s.toLowerCase().replaceAll(_punctuation, '').split('').map((c) {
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
        ?item.shortZh,
        ?item.shortHant,
        ...item._aliases.split(' '),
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
    final candidates = all.where((i) => market == null || i.market == market);
    if (query.isEmpty) {
      const preferred = {
        'HK': [
          'CNCBI',
          'CMBWLB',
          'ANTHK',
          'ELE',
          'WELAB',
          'ZA',
          'CCBASIA',
          'ALIPAYHK',
          'WECHATPAYHK',
          'OCTOPUS',
          'BOCPAY',
          'TAPGO',
        ],
        'CN': ['WECHATPAY', 'ALIPAY', 'UNIONPAY'],
      };
      final ids = preferred[market] ?? const <String>[];
      return [
        for (final id in ids) _byId[id]!,
        ...candidates.where((i) => !ids.contains(i.id)),
      ];
    }
    final places = {
      for (final entry in _regions.entries)
        entry.key: {
          entry.key,
          region(entry.key),
          entry.value.split(' ').first.replaceFirst('中国', ''),
          ...entry.value.split(' '),
          if (entry.key == 'US') 'United States',
          if (entry.key == 'UK') 'United Kingdom',
        }.map(_normalize).toSet(),
    };
    // Bucket by relevance, retaining the curated order for ties.
    final matches = List.generate(5, (_) => <Institution>[]);
    for (final item in candidates) {
      final terms = _index[item]!;
      if (terms.contains(query)) {
        matches[0].add(item);
      } else if (terms.any((t) => t.startsWith(query))) {
        matches[1].add(item);
      } else if (terms.any((t) => t.contains(query))) {
        matches[2].add(item);
      } else {
        for (final place in places[item.market]!) {
          if (query == place) {
            matches[4].add(item);
            break;
          }
          final rest = query.startsWith(place)
              ? query.substring(place.length)
              : query.endsWith(place)
              ? query.substring(0, query.length - place.length)
              : '';
          if (rest.isNotEmpty && terms.any((t) => t.contains(rest))) {
            matches[3].add(item);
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
