/// User-selected RSS search, separate from the offline recommendation index.
/// Shared across agents in this isolate, including manual refreshes.
abstract final class CompanySearch {
  static const host = 'api.gdeltproject.org';
  static Uri url(String keyword) => Uri.https(host, '/api/v2/doc/doc', {
    'query': '"$keyword"',
    'mode': 'artlist',
    'format': 'rss',
    'maxrecords': '25',
    'sort': 'datedesc',
  });

  static final _clock = Stopwatch()..start();
  static Duration _next = Duration.zero;

  static Future<void> waitForSlot() async {
    while (_clock.elapsed < _next) {
      await Future<void>.delayed(_next - _clock.elapsed);
    }
    _next = _clock.elapsed + const Duration(seconds: 6);
  }

  // A search provider can link back to a publisher excluded from the
  // directory. Never reintroduce those titles via a search result.
  static const _excluded = {
    'adb.org',
    'amd.com',
    'apple.com',
    'atlanticcouncil.org',
    'azure.microsoft.com',
    'blog.cloudflare.com',
    'blogs.microsoft.com',
    'blogs.nvidia.com',
    'blogs.windows.com',
    'boeing.com',
    'boeing.mediaroom.com',
    'chinanews.com.cn',
    'cleanenergyfuels.com',
    'cleantechnica.com',
    'cloudflare.com',
    'coca-colacompany.com',
    'cytodyn.com',
    'defenseone.com',
    'fred.stlouisfed.org',
    'fsb.org',
    'gevernova.com',
    'immunitybio.com',
    'investors.coca-colacompany.com',
    'ir.amd.com',
    'ir.tonixpharma.com',
    'jpx.co.jp',
    'lenovo.com',
    'microsoft.com',
    'news.gov.hk',
    'news.lenovo.com',
    'news.samsung.com',
    'news.samsungcnt.com',
    'news.samsungsemiconductor.com',
    'news.skhynix.com',
    'news.un.org',
    'newsroom.arm.com',
    'nvidia.com',
    'nvidianews.nvidia.com',
    'oilprice.com',
    'paloaltonetworks.com',
    'prnewswire.com',
    'rthk.hk',
    'rthk9.rthk.hk',
    'samsung.com',
    'scmp.com',
    'semiconductor-digest.com',
    'semiengineering.com',
    'snb.ch',
    'spacenews.com',
    'statnews.com',
    'stocktitan.net',
    'techcrunch.com',
    'waymo.com',
  };

  static bool permits(String domain) {
    var name = domain.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    while (true) {
      if (_excluded.contains(name)) return false;
      final dot = name.indexOf('.');
      if (dot < 0) return true;
      name = name.substring(dot + 1);
    }
  }
}
