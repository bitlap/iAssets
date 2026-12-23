import '../../models/corporate_action.dart';
import '../../utils/custom_stock_image.dart';
import 'replicated_document.dart' show storageFingerprint;

import 'package:assets/config/app_config.dart';

import '../../models/stock_model.dart';
import '../../models/asset_account.dart';

List<Map<String, dynamic>> stocksToJson(List<StockModel> stocks) {
  return stocks
      .map(
        (s) => {
          'symbol': s.symbol,
          if (s.positionId != null) 'positionId': s.positionId,
          if (s.institutionId != null) 'institutionId': s.institutionId,
          'companyName': s.originalCompanyName,
          if (s.englishName != null) 'englishName': s.englishName,
          'currentPrice': s.currentPrice,
          'shares': s.shares,
          'totalValue': s.totalValue,
          'profitLossPercent': s.profitLossPercent,
          'profitLossAmount': s.profitLossAmount,
          'isPositive': s.isPositive,
          'logoUrl': s.logoUrl,
          if (s.isCustom && (s.customLogo != null || s.customLogoSpecified))
            'customLogo': s.customLogo,
          'marketType': s.marketType,
          'changePercent': s.changePercent,
          'currency': s.currency,
          'secid': s.secid,
          'isCustom': s.isCustom,
        },
      )
      .toList();
}

List<StockModel> stocksFromJson(List<Map<String, dynamic>> json) {
  return json
      .map(
        (j) => StockModel(
          symbol: j['symbol'] as String,
          positionId: j['positionId'] as String?,
          institutionId: j['institutionId'] as String?,
          companyName: j['companyName'] as String,
          englishName: j['englishName'] is String
              ? j['englishName'] as String
              : null,
          currentPrice: (j['currentPrice'] as num).toDouble(),
          shares: (j['shares'] as num).toDouble(),
          totalValue: (j['totalValue'] as num).toDouble(),
          profitLossPercent: (j['profitLossPercent'] as num).toDouble(),
          profitLossAmount: (j['profitLossAmount'] as num).toDouble(),
          isPositive: j['isPositive'] as bool,
          logoUrl: j['logoUrl'] as String?,
          customLogo: _customLogoFromJson(j),
          customLogoSpecified: j.containsKey('customLogo'),
          marketType: j['marketType'] as String,
          changePercent: (j['changePercent'] as num).toDouble(),
          currency: j['currency'] as String?,
          secid: j['secid'] as String,
          isCustom: j['isCustom'] as bool? ?? false,
        ),
      )
      .toList();
}

String? _customLogoFromJson(Map<String, dynamic> json) {
  final value = json['customLogo'];
  if (value == null) return null;
  if (json['isCustom'] != true || value is! String) {
    throw const FormatException('Invalid custom stock image');
  }
  CustomStockImage.decode(value);
  return value;
}

List<Map<String, dynamic>> recordsToJson(
  Map<String, List<OperationRecord>> records,
) {
  return records.entries
      .where((e) => e.value.isNotEmpty)
      .map(
        (e) => {
          'symbol': e.key,
          'records': e.value
              .map(
                (r) => {
                  'id': r.id,
                  'date': r.date.toIso8601String(),
                  'operationTime': r.operationTime.toIso8601String(),
                  if (r.executedAt case final executedAt?)
                    'executedAt': executedAt.toUtc().toIso8601String(),
                  'type': r.type,
                  'description': r.description,
                  if (r.action != null) 'action': r.action!.name,
                  'amount': r.amount,
                  'shares': r.shares,
                  'fee': r.fee,
                  if (r.adjustment != null)
                    'adjustment': r.adjustment!.toJson(),
                  if (r.corporateAction != null)
                    'corporateAction': r.corporateAction!.toJson(),
                },
              )
              .toList(),
        },
      )
      .toList();
}

Map<String, List<OperationRecord>> recordsFromJson(
  List<Map<String, dynamic>> json,
) {
  final map = <String, List<OperationRecord>>{};
  for (final entry in json) {
    if (map.containsKey(entry['symbol'])) {
      throw const FormatException('Duplicate record group');
    }
    final occurrences = <String, int>{};
    for (final record in entry['records'] as List) {
      if (record['corporateAction'] != null) {
        final action = CorporateActionResolution.fromJson(
          (record['corporateAction'] as Map).cast<String, dynamic>(),
        );
        if (record['type'] != 'corporateAction' ||
            record['id'] != action.event.id ||
            !StockModel.matchesSymbol(
              entry['symbol'] as String,
              action.event.security.split('/')[1],
            ) ||
            DateTime.parse(record['date'] as String).toUtc() !=
                action.event.effectiveAt ||
            record['adjustment'] != null ||
            record['action'] != null ||
            record['amount'] != 0 ||
            record['shares'] != 0 ||
            (record['fee'] ?? 0) != 0) {
          throw const FormatException('Corporate action identity mismatch');
        }
      }
      if (record['type'] == 'corporateAction' &&
          record['corporateAction'] == null) {
        throw const FormatException('Missing corporate action');
      }
      if ((record['action'] == 'adjust' ||
              record['type'] == 'positionAdjustment') &&
          record['adjustment'] == null) {
        throw const FormatException('Missing position adjustment snapshot');
      }
    }
    map[entry['symbol'] as String] = (entry['records'] as List)
        .map(
          (r) => OperationRecord(
            id: _recordId(
              'op',
              entry['symbol'] as String,
              r as Map,
              occurrences,
            ),
            date: r.containsKey('date')
                ? DateTime.parse(r['date'] as String)
                : DateTime.now(),
            operationTime: r.containsKey('operationTime')
                ? DateTime.parse(r['operationTime'] as String)
                : DateTime.parse(r['date'] as String),
            executedAt: r['executedAt'] == null
                ? null
                : DateTime.parse(r['executedAt'] as String),
            type: r['type'] as String,
            description: r['description'] as String,
            action: TradeAction.fromName(r['action']),
            amount: (r['amount'] as num).toDouble(),
            shares: (r['shares'] as num).toDouble(),
            fee: (r['fee'] as num?)?.toDouble() ?? 0.0,
            corporateAction: r['corporateAction'] == null
                ? null
                : CorporateActionResolution.fromJson(
                    (r['corporateAction'] as Map).cast<String, dynamic>(),
                  ),
            adjustment: r['adjustment'] == null
                ? null
                : PositionAdjustment.fromJson(
                    (r['adjustment'] as Map).cast<String, dynamic>(),
                  ),
          ),
        )
        .toList();
  }
  return map;
}

List<Map<String, dynamic>> dividendRecordsToJson(
  Map<String, List<DividendRecord>> records,
) {
  return records.entries
      .where((e) => e.value.isNotEmpty)
      .map(
        (e) => {
          'symbol': e.key,
          'records': e.value
              .map(
                (r) => {
                  'id': r.id,
                  'date': r.date.toIso8601String(),
                  'operationTime': r.operationTime.toIso8601String(),
                  'amount': r.amount,
                  'shares': r.shares,
                  'taxRate': r.taxRate,
                  if (r.receivedAmount != null)
                    'receivedAmount': r.receivedAmount,
                  if (r.announcementId != null)
                    'announcementId': r.announcementId,
                  'currency': r.currency,
                },
              )
              .toList(),
        },
      )
      .toList();
}

List<Map<String, dynamic>> assetsToJson(List<AssetBase> assets) {
  return assets.map((a) => a.toJson()).toList();
}

List<AssetBase> assetsFromJson(List<Map<String, dynamic>> json) {
  return json.map((j) {
    final id = j['id'];
    final type = j['type'] ?? 'cash';
    if (id is! String ||
        id.isEmpty ||
        !AssetType.values.any((v) => v.name == type)) {
      throw const FormatException('Invalid asset identity or type');
    }
    final fields = switch (type) {
      'timeDeposit' => ['principal'],
      'wealthProduct' => ['shares', 'nav'],
      _ => ['balance'],
    };
    for (final key in fields) {
      final value = j[key];
      if (value is! num || !value.isFinite) {
        throw const FormatException('Invalid asset amount');
      }
    }
    if (type == 'timeDeposit') {
      if (j['annualRate'] != null &&
          (j['annualRate'] is! num || !(j['annualRate'] as num).isFinite)) {
        throw const FormatException('Invalid deposit rate');
      }
      if (j['durationMonths'] != null &&
          (j['durationMonths'] is! int || (j['durationMonths'] as int) <= 0)) {
        throw const FormatException('Invalid deposit duration');
      }
      if (j['autoRenew'] == true &&
          (j['startDate'] is! String ||
              DateTime.tryParse(j['startDate'] as String) == null)) {
        throw const FormatException('Missing renewal start date');
      }
    }
    return AssetBase.fromJson(j);
  }).toList();
}

Map<String, List<DividendRecord>> dividendRecordsFromJson(
  List<Map<String, dynamic>> json,
) {
  final map = <String, List<DividendRecord>>{};
  for (final entry in json) {
    if (map.containsKey(entry['symbol'])) {
      throw const FormatException('Duplicate record group');
    }
    final occurrences = <String, int>{};
    map[entry['symbol'] as String] = (entry['records'] as List)
        .map(
          (r) => DividendRecord(
            id: _recordId(
              'div',
              entry['symbol'] as String,
              r as Map,
              occurrences,
            ),
            receivedAmount: (r['receivedAmount'] as num?)?.toDouble(),
            announcementId: r['announcementId'] as String?,
            date: r.containsKey('date')
                ? DateTime.parse(r['date'] as String)
                : DateTime.now(),
            operationTime: r.containsKey('operationTime')
                ? DateTime.parse(r['operationTime'] as String)
                : DateTime.parse(r['date'] as String),
            amount: (r['amount'] as num).toDouble(),
            shares: (r['shares'] as num).toDouble(),
            taxRate: r.containsKey('taxRate')
                ? (r['taxRate'] as num).toDouble()
                : 0.0,
            currency: r['currency'] as String? ?? AppConfig.defaultCurrency,
          ),
        )
        .toList();
  }
  return map;
}

String _recordId(
  String kind,
  String symbol,
  Map record,
  Map<String, int> occurrences,
) {
  final id = record['id'];
  if (id != null) {
    if (id is! String || id.isEmpty) {
      throw const FormatException('Invalid record identity');
    }
    return id;
  }
  // 完全相同的旧记录也分别保留；同一份旧备份在不同设备迁移得到相同 ID。
  final hash = storageFingerprint({
    'kind': kind,
    'symbol': symbol,
    'record': record,
  });
  final occurrence = occurrences.update(hash, (n) => n + 1, ifAbsent: () => 0);
  return 'legacy-$hash-$occurrence';
}
