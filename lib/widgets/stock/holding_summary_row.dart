import 'package:material_ui/material_ui.dart';

import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/sensitive_text.dart';

/// 交易记录、持仓盈亏与持仓股息共用。标题与数值分行布局，长译文换行时三列数字仍对齐。
class HoldingSummaryRow extends StatelessWidget {
  const HoldingSummaryRow({
    super.key,
    required this.first,
    required this.middle,
    required this.last,
    this.highlight,
    this.firstValueColor,
    this.middleValueColor,
    this.lastValueColor,
  });

  final (String, String) first, middle, last;
  final Color? highlight, firstValueColor, middleValueColor, lastValueColor;

  @override
  Widget build(BuildContext context) {
    final color = highlight ?? AppColors.textPrimary;
    final columns = [
      (
        first.$1,
        first.$2,
        TextAlign.start,
        AlignmentDirectional.centerStart,
        firstValueColor ?? AppColors.textPrimary,
      ),
      (
        middle.$1,
        middle.$2,
        TextAlign.center,
        AlignmentDirectional.center,
        middleValueColor ?? color,
      ),
      (
        last.$1,
        last.$2,
        TextAlign.end,
        AlignmentDirectional.centerEnd,
        lastValueColor ?? color,
      ),
    ];
    Widget row({required bool numbers}) => Row(
      spacing: AppLayout.sectionGap,
      children: [
        for (final (label, value, align, position, tint) in columns)
          Expanded(
            child: Align(
              alignment: position,
              child: numbers
                  ? SensitiveText(
                      value,
                      fitWidth: true,
                      textAlign: align,
                      style: TextStyles.subtitle.copyWith(color: tint),
                    )
                  : Text(label, style: TextStyles.caption, textAlign: align),
            ),
          ),
      ],
    );
    return Padding(
      // 上方间距由 RecordList 或空状态容器提供。
      padding: const EdgeInsets.fromLTRB(4, 0, 4, AppLayout.sectionGap),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: AppLayout.listItemGap,
        children: [row(numbers: false), row(numbers: true)],
      ),
    );
  }
}
