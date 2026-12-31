import 'package:material_ui/material_ui.dart';

import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../utils/income_review.dart';
import '../common/app_popup_menu.dart';
import '../common/app_menu_selection.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';

enum IncomeSource {
  all('incomeAll'),
  dividend('incomeDividends'),
  interest('incomeTermInterest'),
  stock('incomeStock');

  const IncomeSource(this.key);
  final String key;
  String get label => L10n.t(key);
  String get annualLabel => this == all ? L10n.t('annualAll') : label;
}

extension IncomeRangeLabel on IncomeRange {
  String get label => L10n.t(switch (this) {
    IncomeRange.all => 'marketAll',
    IncomeRange.days7 => 'profitRange7d',
    IncomeRange.days30 => 'profitRange30d',
    IncomeRange.days180 => 'profitRange180d',
  });
  String get pastLabel => days == null
      ? label
      : L10n.t(
          'incomeReviewDays',
        ).replaceAll('{days}', NumberFormat('0', L10n.intlLocale).format(days));
}

Widget _incomeSourceMenu({
  required Key key,
  required IncomeSource source,
  required ValueChanged<IncomeSource> onSelected,
}) => AppPopupMenuButton<IncomeSource>(
  key: key,
  constraints: const BoxConstraints(minWidth: 112, maxWidth: 400),
  onSelected: onSelected,
  itemBuilder: (_) => [
    for (final e in IncomeSource.values.where((s) => s != IncomeSource.stock))
      PopupMenuItem(
        value: e,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: AppMenuSelection(
          selected: e == source,
          child: Text(e.label, style: TextStyles.body13),
        ),
      ),
  ],
  child: Container(
    constraints: const BoxConstraints(minHeight: 44),
    padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(source.label, style: TextStyles.body13Bold)),
        Icon(Icons.arrow_drop_down, color: AppColors.textSecondary, size: 20),
      ],
    ),
  ),
);

String incomeRangePeriod(
  DateTime today,
  IncomeRange range, {
  required bool past,
}) {
  final format = DateFormat.yMd(L10n.intlLocale);
  String day(int offset) =>
      format.format(DateUtils.addDaysToDate(today, offset));
  final days = range.days;
  if (days == null) return past ? '≤ ${day(-1)}' : '≥ ${day(0)}';
  return past ? '${day(-days)} – ${day(-1)}' : '${day(0)} – ${day(days - 1)}';
}

/// 后续日程时间选项，位于「后续日程」标题下方。
class IncomeRangePills extends StatelessWidget {
  const IncomeRangePills({
    super.key,
    required this.prefix,
    this.undated = false,
    this.onUndated,
    required this.range,
    required this.onChanged,
  });
  final String prefix;
  final bool undated;
  final VoidCallback? onUndated;
  final IncomeRange range;
  final ValueChanged<IncomeRange> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: AppLayout.sectionGap,
      children: [
        for (final option in IncomeRange.values)
          FilterPill(
            key: ValueKey('$prefix-range-${option.days ?? 'all'}'),
            label: option.label,
            selected: !undated && range == option,
            onTap: () => onChanged(option),
          ),
        if (onUndated != null)
          FilterPill(
            key: ValueKey('$prefix-undated'),
            label: L10n.t('incomeReviewUndated'),
            selected: undated,
            onTap: onUndated!,
          ),
      ],
    ),
  );
}

/// 两处共用时间选项。待核对截至昨天，后续日程从今天开始。
class IncomeRangeFilters extends StatelessWidget {
  const IncomeRangeFilters({
    super.key,
    required this.today,
    required this.range,
    required this.onChanged,
    required this.past,
    required this.source,
    required this.onSourceChanged,
    this.showRanges = true,
    this.undated = false,
    this.onUndated,
    this.showPeriod = true,
  });
  final DateTime today;
  final IncomeRange range;
  final ValueChanged<IncomeRange> onChanged;
  final bool past;
  final IncomeSource source;
  final ValueChanged<IncomeSource> onSourceChanged;
  final bool showRanges;
  final bool undated;
  final VoidCallback? onUndated;
  final bool showPeriod;

  @override
  Widget build(BuildContext context) {
    final prefix = past ? 'income-review' : 'upcoming';
    final dates = incomeRangePeriod(today, range, past: past);
    // 日期和菜单可分行。大字或长译文换行时仍与上下内容留出最小间距。
    final period = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppLayout.sectionGap),
      child: Text(dates, style: TextStyles.caption),
    );
    final sourceMenu = _incomeSourceMenu(
      key: ValueKey(past ? 'income-review-source' : 'income-filter'),
      source: source,
      onSelected: onSourceChanged,
    );
    if (!showRanges && !showPeriod) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: sourceMenu,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showRanges)
          IncomeRangePills(
            prefix: prefix,
            range: range,
            onChanged: onChanged,
            undated: undated,
            onUndated: onUndated,
          ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppLayout.sectionGap,
          children: [if (showPeriod) period, sourceMenu],
        ),
      ],
    );
  }
}

/// 年度统计。时间和收益类型等宽并排，长译文或大字放不下时整行排列。
class IncomeFilters extends StatelessWidget {
  final Widget timeField;
  final String timeLabel;
  final Key sourceKey;
  final IncomeSource source;
  final ValueChanged<IncomeSource> onSourceChanged;
  final ({String label, Widget field})? scope;

  const IncomeFilters({
    super.key,
    required this.timeField,
    required this.timeLabel,
    required this.sourceKey,
    required this.source,
    required this.onSourceChanged,
    this.scope,
  });

  @override
  Widget build(BuildContext context) {
    final fields = [
      timeField,
      AppFilterDropdown<IncomeSource>(
        key: sourceKey,
        wrapSelectedLabel: true,
        value: source,
        items: [
          for (final item in IncomeSource.values)
            DropdownMenuItem(value: item, child: Text(item.annualLabel)),
        ],
        onChanged: (value) {
          if (value != null) onSourceChanged(value);
        },
      ),
      ?scope?.field,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        const gap = AppLayout.sectionGap;
        final width =
            (box.maxWidth - gap * (fields.length - 1)) / fields.length;
        final labels = [timeLabel, source.annualLabel, ?scope?.label];
        final style = Theme.of(context).textTheme.bodyMedium!
            .merge(TextStyles.body13);
        // 为下拉箭头及输入框左右内边距预留空间。
        final fits = labels.every(
          (label) =>
              TextPainter.computeWidth(
                    text: TextSpan(text: label, style: style),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    locale: Localizations.maybeLocaleOf(context),
                  ) +
                  54 <=
              width,
        );
        if (!fits) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: fields,
          );
        }
        return Row(
          spacing: gap,
          children: [for (final field in fields) Expanded(child: field)],
        );
      },
    );
  }
}
