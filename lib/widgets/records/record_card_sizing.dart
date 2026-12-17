import '../stock/corporate_action_sheet.dart';
import '../../utils/date_time_util.dart';
import '../../l10n/l10n.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../config/app_config.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../common/app_ui.dart';

/// 两类记录共用内容高度；依当前宽度和系统字体计算，保留金额换行。
class RecordCardSizing {
  static double height(
    BuildContext context,
    double listWidth,
    StockModel stock,
    List<OperationRecord> operations,
    List<DividendRecord> dividends,
  ) {
    // 列表左右各 12、卡片内边距各 12、图标 36 与间距 10。
    final bodyWidth = math.max(1.0, listWidth - 94);
    double measure(String text, TextStyle style, double width) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: math.max(1, width));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    double result = 84;
    void include(
      String summary,
      String detail,
      String trailing,
      DateTime time,
      TextStyle trailingStyle,
    ) {
      final header = math.max(
        measure('Ag', TextStyles.body13, bodyWidth),
        measure(
          summary,
          TextStyles.body13.copyWith(fontWeight: FontWeight.bold),
          bodyWidth / 2,
        ),
      );
      final detailHeight = math.max(
        measure(detail, TextStyles.caption, (bodyWidth - 12) / 2),
        measure(trailing, trailingStyle, (bodyWidth - 12) / 2),
      );
      final timestamp = measure(
        AppDateTime.timestamp(time),
        TextStyles.caption,
        bodyWidth,
      );
      result = math.max(
        result,
        24 + math.max(36, header + 4 + detailHeight + 2 + timestamp),
      );
    }

    for (final record in operations) {
      if (record.corporateAction case final resolution?) {
        include(
          corporateActionRatio(resolution.event),
          L10n.t('corporateEffectiveDate'),
          AppDateTime.date(resolution.event.date),
          record.operationTime,
          TextStyles.caption,
        );
        continue;
      }
      final buy = record.type == StockConfig.opBuyType;
      include(
        '${record.isAdjustment
            ? ''
            : buy
            ? '+'
            : '-'}${CurrencyUtil.formatRate(record.adjustment?.shares ?? record.shares)}${StockConfig.stockSharesSuffix}',
        record.isAdjustment
            ? L10n.t('positionTotalCost')
            : record.amount > 0
            ? '${CurrencyUtil.formatPrice(record.amount)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatRate(record.shares)}'
            : '-',
        CurrencyUtil.formatMoney(
          record.adjustment?.cost ?? record.amount * record.shares,
          stock.currency,
          digits: 4,
        ),
        record.operationTime,
        TextStyles.smallBold,
      );
    }
    for (final record in dividends) {
      include(
        CurrencyUtil.formatMoney(
          record.afterTaxAmount,
          record.currency,
          digits: 4,
        ),
        record.receivedAmount != null
            ? L10n.t('dividendReceivedAmount')
            : '${CurrencyUtil.formatRate(record.shares)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatPrice(record.amount)}${StockConfig.recordsTimesSign}${1 - record.taxRate}',
        AppDateTime.date(record.date),
        record.operationTime,
        TextStyles.caption,
      );
    }
    // 外层高度包含统一列表间距；调整间距时保持卡片内容高度不变。
    return result.ceilToDouble() + AppLayout.listItemGap;
  }
}
