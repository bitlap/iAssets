import 'package:decimal/decimal.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';

/// 股票与分析页共用同一条派息说明，不改变到账金额的计算。
String dividendRecordDetail(DividendRecord record) {
  if (record.receivedAmount != null) return L10n.t('dividendReceivedAmount');

  // 导入记录可能有自定义税率。用十进制相减，避免 7% 显示为 0.929999…。
  final rate = Decimal.tryParse(record.taxRate.toString());
  if (rate == null) return '—';
  final factor = Decimal.one - rate;
  return [
    CurrencyUtil.formatQuantity(record.shares),
    CurrencyUtil.formatPrice(record.amount),
    factor.scale == 0 ? factor.toStringAsFixed(1) : factor.toString(),
  ].join(StockConfig.recordsTimesSign);
}
