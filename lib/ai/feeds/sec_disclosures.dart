import 'dart:isolate';

import 'package:html/parser.dart' as html;
import 'package:xml/xml.dart';

/// Only resolve the exact document type within the selected EDGAR accession.
/// Never follow another host, directory, query, redirect or attachment chain.
abstract final class SecDisclosures {
  static final _archive = RegExp(
    r'^https://www\.sec\.gov(/Archives/edgar/data/\d+/\d{18}/)(?:xsl[\w-]+/)?([\w-]+(?:\.\w+)*\.(?:htm|xml))$',
  );
  static final _form = RegExp(
    r'^(?:SEC )?(13F-HR|4|SCHEDULE 13[DG])(?:/A)? (?:·|-) ',
  );
  static bool supports(Uri url, String title) =>
      _archive.hasMatch('$url') && _form.hasMatch(title);

  static Future<String?> read(
    Uri url,
    String title,
    int limit,
    Future<String> Function(Uri) get,
  ) async {
    final m = _archive.firstMatch('$url')!;
    final folder = m[1]!;
    final type = _form.firstMatch(title)![1]!;
    String? period;
    String file = m[2]!;
    if (file.endsWith('-index.htm')) {
      final page = await get(url);
      final index = await Isolate.run(() => _index(page, folder, type));
      if (index == null) return null;
      file = index.file;
      period = index.period;
    }
    if (!file.endsWith('.xml')) return null;
    final xml = await get(Uri.https('www.sec.gov', '$folder$file'));
    return _extract(xml, type, period, limit);
  }

  static ({String file, String? period})? _index(
    String page,
    String folder,
    String type,
  ) {
    final doc = html.parse(page);
    final period = RegExp(r'Period of Report\s+(\d{4}-\d\d-\d\d)')
        .firstMatch(doc.body?.text ?? '')?[1];
    final expected = type == '13F-HR' ? 'INFORMATION TABLE' : type;
    for (final row in doc.querySelectorAll('table.tableFile tr')) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 4 ||
          cells[3].text.trim().replaceFirst(RegExp(r'/A$'), '') != expected) {
        continue;
      }
      final path = cells[2].querySelector('a')?.attributes['href'] ?? '';
      if (!path.startsWith(folder)) continue;
      final file = path.substring(folder.length);
      if (RegExp(r'^[\w-]+(?:\.\w+)*\.xml$').hasMatch(file)) {
        return (file: file, period: period);
      }
    }
    return null;
  }

  static Future<String?> _extract(
    String xml,
    String type,
    String? period,
    int limit,
  ) => Isolate.run(() {
    if (xml.contains('<!DOCTYPE')) return null;
    final root = XmlDocument.parse(xml).rootElement;
    String field(XmlElement e, String key) =>
        e.findAllElements(key).firstOrNull?.innerText.trim() ?? '';
    final lines = <String>[];
    if (type == '13F-HR' && root.name.local == 'informationTable') {
      final entries = <({String text, num value})>[];
      for (final r in root.findElements('infoTable')) {
        final issuer = field(r, 'nameOfIssuer');
        final shares = num.tryParse(field(r, 'sshPrnamt'));
        final value = num.tryParse(field(r, 'value'));
        if (issuer.isEmpty ||
            issuer == 'NONE' ||
            shares == null ||
            shares <= 0 ||
            value == null ||
            value <= 0 ||
            field(r, 'putCall').isNotEmpty ||
            field(r, 'sshPrnamtType') != 'SH') {
          continue;
        }
        entries.add((
          text: '$issuer (${field(r, 'titleOfClass')}) $shares shares',
          value: value,
        ));
      }
      entries.sort((a, b) => b.value.compareTo(a.value));
      if (entries.isNotEmpty) {
        lines.addAll([
          '13F ${period ?? ''} · largest individual share entries by reported value, excluding options. Partial list, not issuer totals.',
          ...entries.take(8).map((e) => e.text),
        ]);
      }
    } else if (type == '4' && root.name.local == 'ownershipDocument') {
      for (final r
          in root.findAllElements('nonDerivativeTransaction').take(8)) {
        final code = field(r, 'transactionCode');
        final amount = field(r, 'transactionShares');
        final date = field(r, 'transactionDate');
        if (code.isEmpty || amount.isEmpty || date.isEmpty) continue;
        lines.add(
          '${field(root, 'issuerName')} · ${field(root, 'rptOwnerName')} · $date · transaction code $code · $amount ${field(r, 'securityTitle')} · ${field(r, 'transactionAcquiredDisposedCode')}',
        );
      }
    } else if (type.startsWith('SCHEDULE') &&
        field(root, 'submissionType').replaceFirst(RegExp(r'/A$'), '') ==
            type) {
      final d = type == 'SCHEDULE 13D';
      for (final r
          in root
              .findAllElements(
                d
                    ? 'reportingPersonInfo'
                    : 'coverPageHeaderReportingPersonDetails',
              )
              .take(8)) {
        final name = field(r, 'reportingPersonName');
        final pct = field(r, d ? 'percentOfClass' : 'classPercent');
        if (name.isEmpty || num.tryParse(pct) == null) continue;
        lines.add('${field(root, 'issuerName')} · $name · $pct% of class');
      }
    }
    if (lines.isEmpty) return null;
    final output = StringBuffer();
    for (final line in lines) {
      if (output.length + line.length + (output.isEmpty ? 0 : 1) > limit) break;
      if (output.isNotEmpty) output.writeln();
      output.write(line);
    }
    return output.isEmpty ||
            type == '13F-HR' && !output.toString().contains('\n')
        ? null
        : output.toString();
  });
}
