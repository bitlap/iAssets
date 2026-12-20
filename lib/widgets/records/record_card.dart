import 'package:material_ui/material_ui.dart';

import '../../models/stock_model.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';
import '../stock/stock_logo.dart';
import 'record_card_sizing.dart';

/// 手势由列表提供，交易和派息共用卡片内的三行布局。
class StockRecordCard extends StatelessWidget {
  final StockModel stock;
  final RecordCardContent content;
  final double height;

  const StockRecordCard({
    super.key,
    required this.stock,
    required this.content,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final c = content;
    return Container(
      height: height,
      margin: const EdgeInsets.only(bottom: AppLayout.listItemGap),
      padding: const EdgeInsets.all(RecordCardSizing.padding),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: AppBorders.width),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: ColoredBox(
              color: c.accent.withValues(alpha: .15),
              child: SizedBox.square(
                dimension: RecordCardSizing.logoSize,
                child: StockLogo(stock: stock),
              ),
            ),
          ),
          const SizedBox(width: RecordCardSizing.logoGap),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: c.titleStyle,
                      ),
                    ),
                    Expanded(
                      child: !c.sensitiveSummary
                          ? Text(
                              c.summary,
                              style: c.summaryStyle,
                              textAlign: TextAlign.end,
                            )
                          : SensitiveText(
                              c.summary,
                              fitWidth: c.summaryIsShares,
                              style: c.summaryStyle,
                              textAlign: TextAlign.end,
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _row(
                  !c.sensitiveDetail
                      ? Text(c.detail, style: TextStyles.caption)
                      : SensitiveText(c.detail, style: TextStyles.caption),
                  !c.sensitiveTrailing
                      ? Text(
                          c.trailing,
                          style: c.trailingStyle,
                          textAlign: TextAlign.end,
                        )
                      : SensitiveText(
                          c.trailing,
                          fitWidth: c.trailingIsShares,
                          style: c.trailingStyle,
                          textAlign: TextAlign.end,
                        ),
                ),
                const SizedBox(height: 2),
                _row(
                  Text(c.timestamp, style: TextStyles.caption),
                  c.footer == null
                      ? null
                      : !c.sensitiveFooter
                      ? Text(
                          c.footer!,
                          style: TextStyles.caption,
                          textAlign: TextAlign.end,
                        )
                      : SensitiveText(
                          c.footer!,
                          style: TextStyles.caption,
                          textAlign: TextAlign.end,
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(Widget leading, Widget? trailing) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: leading),
      if (trailing != null) ...[
        const SizedBox(width: RecordCardSizing.columnGap),
        Expanded(child: trailing),
      ],
    ],
  );
}
