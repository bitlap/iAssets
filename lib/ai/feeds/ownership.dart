part of 'market_data.dart';

final _accession = RegExp(r'^\d{10}-\d{2}-\d{6}$');

List<Observation> _filings(String body, String form) {
  if (body.contains('<!DOCTYPE')) throw const FormatException('SEC feed');
  final root = XmlDocument.parse(body).rootElement;
  if (root.name.local != 'feed') throw const FormatException('SEC feed');
  final byId = <String, Observation>{};
  for (final e in root.findElements('entry')) {
    final title = e.getElement('title')?.innerText.trim() ?? '';
    if (!title.startsWith('$form - ') && !title.startsWith('$form/A - ')) {
      continue;
    }
    final uri = Uri.tryParse(e.getElement('link')?.getAttribute('href') ?? '');
    final date = DateTime.tryParse(e.getElement('updated')?.innerText ?? '');
    if (uri == null ||
        uri.scheme != "https" ||
        uri.host.isEmpty ||
        date == null ||
        uri.origin != 'https://www.sec.gov' ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        !RegExp(
          r'^/Archives/edgar/data/\d+/\d{18}/\d{10}-\d{2}-\d{6}-index\.htm$',
        ).hasMatch(uri.path)) {
      continue;
    }
    final id = uri.pathSegments.last;
    final previous = byId[id];
    final headline = previous == null
        ? title
        : '${previous.headline} · ${title.split(' - ').skip(1).join(' - ')}';
    if (headline.length <= 600) {
      byId[id] = (
        date: date.toUtc(),
        link: previous?.link ?? uri,
        headline: headline,
      );
    }
  }
  return byId.values.toList();
}

List<Observation> _ownership(String body, String cik) {
  final data = jsonDecode(body);
  if (data['cik'] != cik) throw const FormatException('SEC issuer mismatch');
  final filings = data['filings']['recent'];
  final forms = filings['form'] as List;
  final rows = <Observation>[];
  final seen = <String>{};
  final counts = <String, int>{};
  for (var i = 0; i < forms.length; i++) {
    final form = forms[i] as String;
    final type = form.replaceFirst(RegExp(r'/A$'), '');
    if (!const {
          '4',
          'SCHEDULE 13D',
          'SCHEDULE 13G',
          'SC 13D',
          'SC 13G',
          '13F-HR',
        }.contains(type) ||
        (counts[type] ?? 0) >= 10) {
      continue;
    }
    final acc = filings['accessionNumber'][i] as String;
    final doc = filings['primaryDocument'][i] as String;
    final period = filings['reportDate'][i];
    final date = DateTime.tryParse('${filings['filingDate'][i]}T12:00:00Z');
    if (date == null || !_accession.hasMatch(acc) || !seen.add(acc)) continue;
    final file =
        type == '13F-HR' ||
            doc.contains('..') ||
            !RegExp(r'^(?:[a-zA-Z0-9_-]+/)?[a-zA-Z0-9._-]+\.(xml|htm|html)$')
                .hasMatch(doc)
        ? '$acc-index.htm'
        : doc;
    counts[type] = (counts[type] ?? 0) + 1;
    rows.add((
      date: date,
      headline:
          'SEC $form · ${data['name']} · filed ${_day(date)}${DateTime.tryParse('$period') == null ? '' : ' · report date $period'} · $acc',
      link: Uri.https(
        'www.sec.gov',
        '/Archives/edgar/data/${int.parse(cik)}/${acc.replaceAll('-', '')}/$file',
      ),
    ));
  }
  return rows;
}
