import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../l10n/l10n.dart';
import '../../services/privacy_service.dart';
import 'app_borders.dart';
import 'app_colors.dart';
import 'app_ui.dart';

/// 股息和定期收益共用。整列可点，隐藏金额时不暴露柱高、金额或提示。
class MonthlyAmountChart extends StatefulWidget {
  final int year;
  final List<double> values;
  final List<String> amounts;
  final Color? color;
  final double plotHeight;

  /// 已包含在 values 中的上层金额。
  final List<double>? upperValues;
  final Color? upperColor;
  final int? selectedMonth;
  final ValueChanged<int>? onSelected;
  const MonthlyAmountChart({
    super.key,
    required this.year,
    required this.values,
    required this.amounts,
    this.color,
    this.plotHeight = 100,
    this.upperValues,
    this.upperColor,
    this.selectedMonth,
    this.onSelected,
  }) : assert(plotHeight > 0 && plotHeight < double.infinity),
       assert(values.length == 12 && amounts.length == 12),
       assert(
         upperValues == null ||
             (upperValues.length == 12 && upperColor != null),
       );

  @override
  State<MonthlyAmountChart> createState() => _MonthlyAmountChartState();
}

class _MonthlyAmountChartState extends State<MonthlyAmountChart> {
  final _monthTooltips = List.generate(12, (_) => GlobalKey<TooltipState>());

  @override
  Widget build(BuildContext context) {
    final maxValue = widget.values
        .where((value) => value.isFinite)
        .fold<double>(0, math.max);
    double ratio(int i) => maxValue > 0 && widget.values[i].isFinite
        ? widget.values[i] / maxValue
        : 0;
    Widget bar(int i) {
      final height = ratio(i).clamp(0.0, 1.0) * widget.plotHeight;
      final upper = widget.upperValues?[i] ?? 0;
      return Opacity(
        opacity: widget.selectedMonth == null || widget.selectedMonth == i
            ? 1
            : .45,
        child: Container(
          width: 16,
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: widget.color ?? AppColors.accent,
            borderRadius: BorderRadius.circular(3),
          ),
          child: upper <= 0 || height == 0
              ? null
              : Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    color: widget.upperColor,
                    height: height * (upper / widget.values[i]).clamp(0, 1),
                  ),
                ),
        ),
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: PrivacyService.instance.hideAmounts,
      builder: (context, hidden, _) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: !hidden && widget.selectedMonth == i,
                label:
                    '${DateFormat.MMMM(L10n.intlLocale).format(DateTime(widget.year, i + 1))}: ${hidden ? '••••' : widget.amounts[i]}',
                child: InkWell(
                  key: ValueKey('monthly-bar-$i'),
                  onTap: hidden
                      ? null
                      : () {
                          widget.onSelected?.call(i);
                          Tooltip.dismissAllToolTips();
                          if (widget.onSelected != null &&
                              widget.selectedMonth == i) {
                            return;
                          }
                          _monthTooltips[i].currentState
                              ?.ensureTooltipVisible();
                        },
                  child: Column(
                    children: [
                      SizedBox(
                        height: widget.plotHeight,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: hidden
                              ? const SizedBox.shrink()
                              : Tooltip(
                                  key: _monthTooltips[i],
                                  message:
                                      '${DateFormat.yMMMM(L10n.intlLocale).format(DateTime(widget.year, i + 1))}\n${widget.amounts[i]}',
                                  triggerMode: TooltipTriggerMode.manual,
                                  preferBelow: false,
                                  verticalOffset:
                                      ratio(i) * widget.plotHeight / 2 + 8,
                                  excludeFromSemantics: true,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceOverlay,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.fromBorderSide(
                                      AppBorders.side(
                                        color: AppColors.overlayBorder,
                                      ),
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x14000000),
                                        blurRadius: 12,
                                        offset: Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  textStyle: TextStyles.valueSmall,
                                  textAlign: TextAlign.center,
                                  child: bar(i),
                                ),
                        ),
                      ),
                      const SizedBox(height: AppLayout.listItemGap),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          NumberFormat.decimalPattern(
                            L10n.intlLocale,
                          ).format(i + 1),
                          style: !hidden && widget.selectedMonth == i
                              ? TextStyles.caption.copyWith(
                                  color: widget.color ?? AppColors.accent,
                                  decoration: TextDecoration.underline,
                                  fontWeight: FontWeight.bold,
                                )
                              : TextStyles.caption,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
