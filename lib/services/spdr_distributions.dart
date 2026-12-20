import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml_events.dart';

/// 校验美国证券标识，避免将缺失或截断的产品编号用于查派息。
bool validCusip(String code) {
  if (!RegExp(r'^[0-9A-Z]{8}[0-9]$').hasMatch(code) || code == '000000000') {
    return false;
  }
  var sum = 0;
  for (var i = 0; i < code.length; i++) {
    final value = int.parse(code[i], radix: 36) * (i.isOdd ? 2 : 1);
    sum += value ~/ 10 + value % 10;
  }
  return sum % 10 == 0;
}

/// State Street 全市场工作簿只读取现金股息列，排除资本利得及标识冲突的代码。
typedef SpdrIncome = ({String ex, String pay, String income});

Map<String, List<SpdrIncome>> parseSpdrWorkbook(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  Iterable<XmlEvent> events(String path, int limit) {
    final entry = archive.findFile('xl/$path.xml');
    if (entry == null || entry.size > limit) {
      throw const FormatException('Invalid SPDR workbook');
    }
    return parseEvents(utf8.decode(entry.content), validateNesting: true);
  }

  final strings = <String>[];
  final text = StringBuffer();
  for (final event in events('sharedStrings', 2 * 1024 * 1024)) {
    if (event is XmlStartElementEvent && event.name == 'si') text.clear();
    if (event is XmlTextEvent) text.write(event.value);
    if (event is XmlEndElementEvent && event.name == 'si') {
      strings.add(text.toString().trim());
    }
  }
  final result = <String, List<SpdrIncome>>{};
  final identifiers = <String, String>{};
  final conflicted = <String>{};
  final digits = RegExp(r'[0-9]+$');
  final row = <String, String>{};
  String? col;
  bool shared = false, value = false, header = false;
  for (final event in events('worksheets/sheet1', 12 * 1024 * 1024)) {
    if (event is XmlStartElementEvent) {
      if (event.name == 'row') row.clear();
      if (event.name == 'c') {
        col = null;
        shared = false;
        for (final attr in event.attributes) {
          if (attr.name == 'r') col = attr.value.replaceAll(digits, '');
          if (attr.name == 't') shared = attr.value == 's';
        }
      }
      if (event.name == 'v') value = true;
    } else if (event is XmlTextEvent && value && col != null) {
      row[col] = shared ? strings[int.parse(event.value)] : event.value.trim();
    } else if (event is XmlEndElementEvent) {
      if (event.name == 'v') value = false;
      if (event.name != 'row') continue;
      if (!header) {
        if (row['B'] != 'TICKER' ||
            row['C'] != 'CUSIP' ||
            row['D'] != 'EX-DATE' ||
            row['F'] != 'PAYABLE DATE' ||
            row['G'] != r'DIVIDEND ($)') {
          throw const FormatException('Unexpected SPDR columns');
        }
        header = true;
        continue;
      }
      final symbol = row['B'];
      final cusip = row['C'] ?? '';
      if (symbol == null || symbol.isEmpty || !validCusip(cusip)) continue;
      if (identifiers.putIfAbsent(symbol, () => cusip) != cusip) {
        conflicted.add(symbol);
        continue;
      }
      (result[symbol] ??= []).add((
        ex: row['D'] ?? '',
        pay: row['F'] ?? '',
        income: row['G'] ?? '',
      ));
    }
  }
  conflicted.forEach(result.remove);
  if (result.isEmpty) throw const FormatException('Missing SPDR distributions');
  return result;
}
