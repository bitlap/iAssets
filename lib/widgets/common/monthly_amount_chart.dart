import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../services/privacy_service.dart';
import 'app_borders.dart';
import 'app_colors.dart';
import 'app_ui.dart';

/// 股息、定期利息与股票收益共用。整列可点，隐藏金额时不暴露柱高、金额或提示。
class MonthlyAmountChart extends StatefulWidget {
  final int year;
  final List<double> values;
  final List<String> amounts;
  final Color? color;
  final double plotHeight;

  /// 已包含在 values 中的上层金额。
  final List<double>? upperValues;

  /// Included in the net total. Losses extend below the common zero line.
  final List<double>? stockValues;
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
    this.stockValues,
    this.upperColor,
    this.selectedMonth,
    this.onSelected,
  }) : assert(plotHeight > 0 && plotHeight < double.infinity),
       assert(stockValues == null || stockValues.length == 12),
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
    final segments = List.generate(12, (i) {
      final total = widget.values[i].isFinite ? widget.values[i] : 0.0;
      final upper = widget.upperValues?[i] ?? 0.0;
      final stock = widget.stockValues?[i] ?? 0.0;
      return [
        (total - upper - stock, widget.color ?? AppColors.accent),
        (upper, widget.upperColor ?? AppColors.accent),
        (stock, AppColors.purple),
      ];
    });
    final tops = [
      for (final group in segments)
        group.fold(0.0, (v, e) => v + math.max(0.0, e.$1)),
    ];
    final bottoms = [
      for (final group in segments)
        group.fold(0.0, (v, e) => v + math.max(0.0, -e.$1)),
    ];
    final peak = tops.reduce(math.max);
    final loss = bottoms.reduce(math.max);
    final scale = peak + loss > 0 ? widget.plotHeight / (peak + loss) : 0.0;
    double ratio(int i) => (tops[i] + bottoms[i]) * scale / widget.plotHeight;
    Widget bar(int i) {
      final zero = peak * scale;
      Widget side(bool positive) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          verticalDirection: positive
              ? VerticalDirection.up
              : VerticalDirection.down,
          children: [
            for (final (value, color) in segments[i])
              if (positive ? value > 0 : value < 0)
                Container(width: 16, height: value.abs() * scale, color: color),
          ],
        ),
      );
      return Opacity(
        opacity: widget.selectedMonth == null || widget.selectedMonth == i
            ? 1
            : .45,
        child: SizedBox(
          height: widget.plotHeight,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              if (tops[i] > 0)
                Positioned(bottom: widget.plotHeight - zero, child: side(true)),
              if (bottoms[i] > 0) Positioned(top: zero, child: side(false)),
              if (loss > 0)
                Positioned(
                  top: zero.clamp(0.0, math.max(0.0, widget.plotHeight - 1)),
                  left: 0,
                  right: 0,
                  child: Container(height: 1, color: AppColors.separator),
                ),
            ],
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
                          NumberFormat.decimalPattern(L10n.intlLocale)
                              .format(i + 1),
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
