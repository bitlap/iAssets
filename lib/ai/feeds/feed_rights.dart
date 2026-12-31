/// Scope of the publisher's reuse notice. Only the exact URLs reviewed in
/// docs/ai-explore/feed-rights.tsv can enter the bundled catalog.
enum FeedRights {
  ogl(
    'www.gov.uk',
    'GOV.UK',
    'https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/',
  ),
  bls(
    'api.bls.gov',
    'U.S. Bureau of Labor Statistics',
    'https://www.bls.gov/opub/copyright-information.htm',
  ),
  dol(
    'www.dol.gov',
    'U.S. Department of Labor',
    'https://www.dol.gov/general/aboutdol/copyright',
  ),
  fed(
    'www.federalreserve.gov',
    'Federal Reserve Board',
    'https://www.federalreserve.gov/disclaimer.htm',
  ),
  bea(
    'apps.bea.gov',
    'U.S. Bureau of Economic Analysis',
    'https://www.bea.gov/help/faq/145',
  );

  const FeedRights(this.host, this.credit, this.terms);
  final String host, credit, terms;

  static const dolReleases = 'https://www.dol.gov/rss/releases.xml';
  static final _series = RegExp(
    r'^https://www\.federalreserve\.gov/feeds/(h15|g17|h10|g19|h8|h41|z1|cp|sloos|chgdel|scoos|prates|g20)\.xml$',
  );

  // These publishers still emit HTTP permalinks. Never upgrade a redirect,
  // a different host, or an arbitrary user-provided feed.
  static Uri articleLink(Uri origin, Uri link) {
    if (link.scheme != 'http' ||
        link.userInfo.isNotEmpty ||
        link.hasPort ||
        origin.host != link.host ||
        link.hasQuery) {
      return link;
    }
    if ((origin.toString() == dolReleases &&
            link.path.startsWith('/newsroom/releases/')) ||
        seriesAnchor(origin, link)) {
      return link.replace(scheme: 'https');
    }
    return link;
  }

  static bool seriesAnchor(Uri origin, Uri link) {
    if (!link.hasFragment ||
        link.host != fed.host ||
        link.hasQuery ||
        link.hasPort ||
        !RegExp(r'^[0-9]{1,12}$').hasMatch(link.fragment)) {
      return false;
    }
    final code = _series.firstMatch(origin.toString())?.group(1);
    return code != null && link.path == '/feeds/${code.toUpperCase()}.html';
  }

  static FeedRights? forFeed(Uri url) =>
      values.where((p) => p.host == url.host).firstOrNull;

  bool includes(Uri article) =>
      article.host == host || (this == bea && article.host == 'www.bea.gov');

  // OGL excludes personal data. Suppress common personnel and case
  // announcements before storage. This is not a general identity detector.
  static final _personal = RegExp(
    r'\b(?:appoint\w*|reappoint\w*|resigns?|resignation|obituary|honours|'
    r'mr|mrs|ms|dr|sir|dame|lord|lady|baroness|CBE|OBE|MBE|MP|'
    r'prosecutions?|sentenced|convicted|disqualified|death of|tributes? to|'
    r'new chair|new chief|new director|register of interests)\b',
    caseSensitive: false,
  );

  bool permitsHeadline(String title) =>
      this != ogl || !_personal.hasMatch(title);

  static const notice =
      'Contains public sector information licensed under the Open Government Licence v3.0.';
}
