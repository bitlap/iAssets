/// Scope of the publisher's reuse notice. Only the exact URLs reviewed in
/// docs/ai-explore/feed-rights.tsv can enter the bundled catalog.
enum FeedRights {
  ogl(
    'www.gov.uk',
    'GOV.UK',
    'https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/',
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
