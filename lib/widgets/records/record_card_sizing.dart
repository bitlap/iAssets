import '../stock/trading_account.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/record_card_frame.dart';
import '../common/sensitive_text.dart';
import '../dividend/dividend_record_text.dart';
import '../stock/company_action_notice.dart';

/// 卡片测量和渲染共用同一组格式化后的字段。
class RecordCardContent {
  final String title, summary, detail, trailing, timestamp;
  final String? footer;
  final Color accent;
  final bool isCorporateAction, isDividend, isAdjustment;

  const RecordCardContent._({
    required this.title,
    required this.summary,
    required this.detail,
    required this.trailing,
    required this.timestamp,
    required this.accent,
    this.footer,
    this.isCorporateAction = false,
    this.isDividend = false,
    this.isAdjustment = false,
  });

  factory RecordCardContent.operation(
    StockModel stock,
    OperationRecord record,
  ) {
    final timestamp = AppDateTime.timestamp(
      record.executedAt ?? record.operationTime,
    );
    if (record.corporateAction case final action?) {
      return RecordCardContent._(
        title: '${corporateActionLabel(action.event)} ${stock.symbol}',
        summary: corporateActionRatio(action.event),
        detail: L10n.t('corporateEffectiveDate'),
        trailing: AppDateTime.date(action.event.date),
        timestamp: timestamp,
        footer: L10n.t(
          action.applied ? 'operationCompleted' : 'corporateHandled',
        ),
        accent: AppColors.accent,
        isCorporateAction: true,
      );
    }
    final buy = record.type == StockConfig.opBuyType;
    final adjustment = record.adjustment;
    String money(double amount) =>
        CurrencyUtil.formatMoney(amount, stock.currency);
    final shares = CurrencyUtil.formatStockShares(
      adjustment?.shares ?? record.shares,
      sign: adjustment != null ? '' : (buy ? '+' : '-'),
    );
    return RecordCardContent._(
      title: adjustment?.accountOnly == true
          ? "${L10n.t('opChangeSecuritiesAccount')} ${stock.symbol}"
          : StockConfig.recordTitle(
              record.description,
              stock.symbol,
              action: record.action,
              type: record.type,
            ),
      // 校正没有成交额，保留最终股数及明确标注的持仓总成本。
      summary: adjustment == null
          ? money(record.amount * record.shares)
          : shares,
      detail: adjustment != null
          ? L10n.t('positionTotalCost')
          : record.amount > 0
          ? '${CurrencyUtil.formatPrice(record.amount)}${StockConfig.recordsTimesSign}${CurrencyUtil.formatQuantity(record.shares)}'
          : '-',
      trailing: adjustment == null ? shares : money(adjustment.cost),
      timestamp: timestamp,
      footer: adjustment?.accountChanged == true
          ? '${accountName(adjustment!.beforeInstitution)} → ${accountName(adjustment.afterInstitution)}'
          : adjustment == null && record.fee != 0
          ? "${L10n.t('sectionFee')} ${CurrencyUtil.formatFee(record.fee, stock.currency)}"
          : null,
      accent: adjustment != null
          ? AppColors.accent
          : buy
          ? AppColors.rise
          : AppColors.fall,
      isAdjustment: adjustment != null,
    );
  }

  factory RecordCardContent.dividend(StockModel stock, DividendRecord record) =>
      RecordCardContent._(
        title: '${StockConfig.recordsDivTab} ${stock.symbol}',
        summary: CurrencyUtil.formatMoney(
          record.afterTaxAmount,
          record.currency,
        ),
        detail: dividendRecordDetail(record),
        trailing: AppDateTime.date(record.date),
        timestamp: AppDateTime.timestamp(record.operationTime),
        accent: AppColors.amber,
        isDividend: true,
      );

  bool get summaryIsShares => isAdjustment;
  bool get trailingIsShares =>
      !isCorporateAction && !isDividend && !isAdjustment;

  bool get sensitiveSummary => !isCorporateAction;
  bool get sensitiveDetail => !isCorporateAction && !isAdjustment;
  bool get sensitiveTrailing => !isCorporateAction && !isDividend;
  bool get sensitiveFooter => !isCorporateAction;

  TextStyle get titleStyle => RecordCardFrame.titleStyle;
  TextStyle get summaryStyle => RecordCardFrame.summaryStyle(accent);
  TextStyle get trailingStyle => isDividend || isCorporateAction
      ? TextStyles.caption
      : TextStyles.smallBold.copyWith(color: accent);
}

/// 两类记录共用内容高度；依当前宽度和系统字体计算，保留金额换行。
class RecordCardSizing {
  static const padding = RecordCardFrame.padding;
  static const logoSize = RecordCardFrame.logoSize;
  static const logoGap = RecordCardFrame.logoGap;
  static const columnGap = RecordCardFrame.columnGap;

  static double height(
    BuildContext context,
    double listWidth,
    StockModel stock,
    List<OperationRecord> operations,
    List<DividendRecord> dividends,
  ) {
    final bodyWidth = math.max(
      1.0,
      listWidth - 24 - 2 * (padding + AppBorders.width) - logoSize - logoGap,
    );
    final half = (bodyWidth - columnGap) / 2;
    double measure(
      String text,
      TextStyle style,
      double width, {
      bool sensitive = false,
      int? maxLines,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style
              .merge(sensitive ? SensitiveText.numberStyle(style) : style),
        ),
        maxLines: maxLines,
        ellipsis: maxLines == 1 ? '…' : null,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: math.max(1, width));
      final height = painter.height;
      painter.dispose();
      return height;
    }

    double result = 84;
    void include(RecordCardContent card) {
      final header = math.max(
        measure(card.title, card.titleStyle, bodyWidth / 2, maxLines: 1),
        measure(
          card.summary,
          card.summaryStyle,
          bodyWidth / 2,
          sensitive: card.sensitiveSummary,
          maxLines: card.summaryIsShares ? 1 : null,
        ),
      );
      final detailHeight = math.max(
        measure(
          card.detail,
          TextStyles.caption,
          half,
          sensitive: card.sensitiveDetail,
        ),
        measure(
          card.trailing,
          card.trailingStyle,
          half,
          sensitive: card.sensitiveTrailing,
          maxLines: card.trailingIsShares ? 1 : null,
        ),
      );
      final footer = card.footer;
      final footerHeight = footer == null
          ? measure(card.timestamp, TextStyles.caption, bodyWidth)
          : math.max(
              measure(card.timestamp, TextStyles.caption, half),
              measure(
                footer,
                TextStyles.caption,
                half,
                sensitive: card.sensitiveFooter,
              ),
            );
      result = math.max(
        result,
        2 * (padding + AppBorders.width) +
            math.max(logoSize, header + 4 + detailHeight + 2 + footerHeight),
      );
    }

    for (final record in operations) {
      include(RecordCardContent.operation(stock, record));
    }
    for (final record in dividends) {
      include(RecordCardContent.dividend(stock, record));
    }
    return result.ceilToDouble() + AppLayout.listItemGap;
  }
}
