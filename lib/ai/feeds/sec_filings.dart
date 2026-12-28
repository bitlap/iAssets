/// Public company filing indexes. The CIK comes from SEC's ticker directory,
/// never from a user's stock name, alias or portfolio.
abstract final class SecFilings {
  static Uri url(String cik) =>
      Uri.https('www.sec.gov', '/cgi-bin/browse-edgar', {
        'action': 'getcompany',
        'CIK': cik,
        'owner': 'exclude',
        'count': '20',
        'output': 'atom',
      });

  static bool matches(Uri uri) {
    final cik = uri.queryParameters['CIK'];
    return cik != null && RegExp(r'^\d{10}$').hasMatch(cik) && uri == url(cik);
  }

  static bool validLink(Uri uri) =>
      uri.host == 'www.sec.gov' && uri.path.startsWith('/Archives/edgar/data/');
}
