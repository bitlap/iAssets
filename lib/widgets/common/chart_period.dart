import 'app_press_motion.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import '../../l10n/l10n.dart';
import '../asset/asset_style.dart';
import 'app_colors.dart';
import 'app_ui.dart';

abstract final class TrendLayout {
  // Only the plotting canvas. Axis labels and controls sit outside it.
  static double plotHeight(bool wide) => wide ? 140 : 100;
  static const plotGap = 2.0;
  // Room for the highest point and its axis label.
  static const plotTopInset = 8.0;
  static const toggleGap = 2.0;
  static const periodGap = AppLayout.sectionGap;
}

class TrendEmpty extends StatelessWidget {
  const TrendEmpty({
    super.key,
    this.intraday = false,
    this.missingRates = false,
  });
  final bool missingRates;
  final bool intraday;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        missingRates
            ? "${L10n.t('assetExchangeRate')} · ${L10n.t('exchangeRateMissing')}"
            : L10n.t(intraday ? 'profitTrendHint' : 'dashboardHistory'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    ),
  );
}

enum ChartPeriod {
  today(0),
  month(1),
  quarter(3),
  halfYear(6),
  year(12),
  all(0);

  const ChartPeriod(this.months);
  final int months;

  String get label => switch (this) {
    today => StockConfig.profitRangeToday,
    all => L10n.t('marketAll'),
    _ => AssetConfig.monthDuration(months),
  };

  /// Inclusive local calendar boundary. Intraday trading sessions are
  /// selected separately by the stock chart.
  DateTime? start(DateTime now) {
    if (this == all) return null;
    final first = DateUtils.addMonthsToMonthDate(now, -months);
    return DateTime(
      first.year,
      first.month,
      math.min(now.day, DateUtils.getDaysInMonth(first.year, first.month)),
    );
  }
}

class ChartPeriodSelector extends StatelessWidget {
  const ChartPeriodSelector({
    super.key,
    required this.selected,
    required this.onChanged,
    this.includeToday = false,
  });
  final ChartPeriod selected;
  final ValueChanged<ChartPeriod> onChanged;
  final bool includeToday;

  @override
  Widget build(BuildContext context) {
    final options = ChartPeriod.values.skip(includeToday ? 0 : 1).toList();
    final style = DefaultTextStyle.of(context).style
        .copyWith(fontSize: 12, color: AppColors.chartPeriodLabel);
    double widest = 0;
    for (final option in options) {
      final painter = TextPainter(
        text: TextSpan(text: option.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return LayoutBuilder(
      builder: (context, box) {
        final columns = [
          options.length,
          3,
          2,
          1,
        ].firstWhere((n) => n == 1 || (widest + 4) * n <= box.maxWidth);
        return Wrap(
          alignment: WrapAlignment.center,
          runSpacing: 4,
          children: [
            for (final option in options)
              SizedBox(
                width: box.maxWidth / columns,
                child: Semantics(
                  button: true,
                  selected: selected == option,
                  child: appPressTile(
                    effect: AppPress.choice,
                    key: ValueKey('chart-period-${option.name}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => onChanged(option),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 2,
                      ),
                      decoration: BoxDecoration(
                        color: selected == option
                            ? AssetStyle.tint(AppColors.accent)
                            : null,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        option.label,
                        textAlign: TextAlign.center,
                        style: selected == option
                            ? style.copyWith(
                                color: AppColors.chartPeriodSelected,
                              )
                            : style,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
