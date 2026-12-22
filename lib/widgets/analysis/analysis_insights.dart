part of 'analysis_page.dart';

typedef _HoldingPosition = ({
  StockModel stock,
  double? value,
  ConvertedTotal paid,
});

class _HoldingGroup {
  final String key;
  final List<_HoldingPosition> positions;
  _HoldingGroup(this.key, this.positions);
  bool get multi => positions.length > 1;
  // 合计行和试算标题只借用证券名称与图标，不显示首个账户的名称。
  late final StockModel labelStock = multi
      ? positions.first.stock.copyWith(institutionId: '')
      : positions.first.stock;
  late final double? value = positions.any((p) => p.value == null)
      ? null
      : positions.fold<double>(0, (v, p) => v + p.value!);
  late final ConvertedTotal paid = positions
      .map((p) => p.paid)
      .reduce(
        (a, b) => (
          amount: a.amount + b.amount,
          counted: a.counted + b.counted,
          missing: a.missing + b.missing,
        ),
      );
}

/// Uses the same panels, sensitive values and spacing as the existing analysis tabs.
extension _AnalysisInsights on AnalysisPageState {
  String _signed(double value) =>
      CurrencyUtil.formatMoney(value, widget.currency, showPositiveSign: true);
  String _percent(double value, {int digits = 2}) =>
      "${value > 0 ? '+' : ''}${CurrencyUtil.formatDecimal(value, digits: digits)}%";

  Widget _choiceRow<T>(
    Map<T, String> choices,
    T current,
    ValueChanged<T> select,
    String key,
  ) => LayoutBuilder(
    builder: (context, box) {
      final width =
          (box.maxWidth - AppLayout.listItemGap * (choices.length - 1)) /
          choices.length;
      final fits = choices.values.every(
        (v) => _textWidth(context, v, TextStyles.filterLabel) + 16 <= width,
      );
      final children = [
        for (final e in choices.entries)
          Semantics(
            selected: current == e.key,
            button: true,
            child: FilterPill(
              key: ValueKey('$key-${e.key}'),
              label: e.value,
              selected: current == e.key,
              compact: true,
              onTap: () => select(e.key),
            ),
          ),
      ];
      return fits
          ? Row(
              spacing: AppLayout.listItemGap,
              children: [for (final child in children) Expanded(child: child)],
            )
          : Wrap(
              spacing: AppLayout.listItemGap,
              runSpacing: AppLayout.listItemGap,
              children: children,
            );
    },
  );

  Widget? _monthList(
    List<DepositTerm> terms,
    List<(StockModel, DividendRecord)> actual,
    List<(StockModel, DividendAnnouncement)> events,
    ValueChanged<DateTime> select,
  ) {
    final rows = <(DateTime, String, String, String, bool)>[
      for (final term in terms)
        (
          term.date,
          term.deposit.name.isEmpty ? L10n.t('timeDeposit') : term.deposit.name,
          L10n.t('incomeTermInterest'),
          _money(term.amount, term.deposit.currency),
          term.paid,
        ),
      for (final (stock, r) in actual)
        (
          r.date,
          withAccount(stock.companyName, stock),
          L10n.t('incomeDividends'),
          _money(r.afterTaxAmount, r.currency),
          true,
        ),
      for (final (stock, event) in events)
        if (event.calendarDate != null &&
            _sameMonth(event.calendarDate!, _month))
          (
            event.calendarDate!,
            withAccount(stock.companyName, stock),
            L10n.t('incomeDividends'),
            event.announcementConfirmed &&
                    event.paymentDate != null &&
                    _gross(stock, event) != null
                ? _money(
                    _gross(stock, event)!,
                    _projection(stock, event).currency,
                  )
                : '—',
            false,
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    if (rows.isEmpty) return null;
    return Column(
      key: const ValueKey('income-month-list'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayout.sectionGap,
      children: [
        _heading(
          L10n.t('incomeMonthList'),
          trailing: Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(_count(rows.length), style: TextStyles.caption),
            ),
          ),
        ),
        _panel(
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              for (final (date, name, type, value, paid) in rows)
                Semantics(
                  selected: _sameDay(date, _selected),
                  button: true,
                  child: InkWell(
                    onTap: () => select(date),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      decoration: BoxDecoration(
                        color: _sameDay(date, _selected)
                            ? AppColors.accent.withValues(alpha: .1)
                            : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        spacing: 8,
                        children: [
                          _dot(
                            paid ? AppColors.warning : AppColors.accent,
                            size: 7,
                          ),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                Text(name, style: TextStyles.body13Bold),
                                Text(
                                  '${DateFormat.Md(L10n.intlLocale).format(date)} · $type',
                                  style: TextStyles.caption,
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              spacing: 4,
                              children: [
                                SensitiveText(
                                  value,
                                  style: TextStyles.body13Bold.copyWith(
                                    color: paid
                                        ? AppColors.warningText
                                        : AppColors.accent,
                                  ),
                                  textAlign: TextAlign.end,
                                  fitWidth: true,
                                ),
                                Text(
                                  L10n.t(
                                    paid
                                        ? 'analysisRecorded'
                                        : value == '—'
                                        ? 'incomeReview'
                                        : 'incomePending',
                                  ),
                                  style: TextStyles.caption,
                                  textAlign: TextAlign.end,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _maturityPlan(
    DepositTerm term,
    MaturityPlan plan,
    ValueChanged<MaturityPlan> select, {
    required bool showName,
  }) {
    final deposit = term.deposit;
    final result = plan.estimate(deposit.principal, term.amount);
    String money(double v) => _money(v, deposit.currency);
    return Column(
      spacing: AppLayout.sectionGap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading([L10n.t('planTitle'), if (showName) deposit.name].join(' · ')),
        _panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.sectionGap,
            children: [
              _choiceRow(
                {
                  MaturityPlan.withdraw: L10n.t('planCash'),
                  MaturityPlan.principal: L10n.t('planPrincipal'),
                  MaturityPlan.compound: L10n.t('depositRollover'),
                },
                plan,
                select,
                'plan-${term.id}',
              ),
              _line(
                L10n.t('fieldPrincipal'),
                money(deposit.principal),
                sensitive: true,
              ),
              _line(
                L10n.t('depositAtMaturity'),
                money(term.amount),
                sensitive: true,
              ),
              _line(
                L10n.t('activityRenew'),
                money(result.renewed),
                sensitive: true,
              ),
              _panel(
                _line(
                  L10n.t('planAvailable'),
                  money(result.available),
                  sensitive: true,
                  color: AppColors.accent,
                ),
                fill: true,
              ),
              Text(L10n.t('scenarioNote'), style: TextStyles.caption),
            ],
          ),
        ),
      ],
    );
  }

  Widget _holdingRow(
    _HoldingGroup group,
    double? weight,
    double? dividend, {
    required bool selected,
    required bool expanded,
    required VoidCallback? onTap,
  }) {
    final stock = group.labelStock;
    final value = group.value;
    Widget bar(double? share, Color color, String label) => Semantics(
      label: label,
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: ValueListenableBuilder<bool>(
              valueListenable: _hiddenAmounts,
              builder: (_, hidden, child) => hidden || share == null
                  ? const SizedBox(height: 5)
                  : LinearProgressIndicator(
                      minHeight: 5,
                      value: share.clamp(0, 1),
                      color: color,
                      backgroundColor: AppColors.border.withValues(alpha: .55),
                      borderRadius: BorderRadius.circular(4),
                    ),
            ),
          ),
          SensitiveText(
            share == null ? '—' : CurrencyUtil.formatRatio(share, 1),
            style: TextStyles.bodySmall,
          ),
        ],
      ),
    );
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                withAccount(stock.companyName, stock),
                style: TextStyles.body13Bold,
              ),
            ),
            if (group.multi) ...[
              const SizedBox(width: 4),
              Text('(${group.positions.length})', style: TextStyles.caption),
              Icon(
                expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                size: 16,
                color: AppColors.accent,
              ),
            ],
          ],
        ),
        SensitiveText(
          value == null ? '—' : _money(value),
          style: TextStyles.caption,
        ),
      ],
    );
    final weights = Column(
      spacing: 4,
      children: [
        bar(weight, AppColors.accent, L10n.t('assetTotalCost')),
        bar(dividend, AppColors.warning, L10n.t('incomeNetDividends')),
      ],
    );
    return Semantics(
      selected: selected,
      button: onTap != null,
      child: InkWell(
        key: group.multi
            ? ValueKey('holding-group-${group.key}')
            : ValueKey('holding-weights-${stock.positionKey}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: selected ? AppColors.accent.withValues(alpha: .10) : null,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              width: AppBorders.width,
              color: selected ? AppColors.accent : Colors.transparent,
            ),
          ),
          child: LayoutBuilder(
            builder: (context, c) =>
                c.maxWidth < 255 ||
                    MediaQuery.textScalerOf(context).scale(14) > 20
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [name, weights],
                  )
                : Row(
                    spacing: 8,
                    children: [
                      Expanded(flex: 4, child: name),
                      Expanded(flex: 6, child: weights),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _holdingAccounts(
    _HoldingGroup group,
    String? selected,
    ValueChanged<_HoldingPosition> onSelect,
  ) {
    Widget columns(Widget name, Widget value, Widget dividends) => Row(
      spacing: 6,
      children: [
        Expanded(flex: 4, child: name),
        Expanded(flex: 3, child: value),
        Expanded(flex: 3, child: dividends),
      ],
    );
    Widget heading(String key) =>
        Text(L10n.t(key), style: TextStyles.caption, textAlign: TextAlign.end);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final stacked =
              c.maxWidth < MediaQuery.textScalerOf(context).scale(264);
          Widget row(_HoldingPosition p) {
            final s = p.stock;
            final active = selected == s.positionKey;
            final label = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppLayout.listItemGap,
              children: [
                TradingAccountLabel(
                  s.institutionId,
                  size: 17,
                  style: TextStyles.body13.copyWith(
                    color: active ? AppColors.accent : AppColors.textPrimary,
                  ),
                ),
                SensitiveText(
                  CurrencyUtil.formatStockShares(s.shares),
                  style: TextStyles.caption,
                ),
              ],
            );
            Widget money(String text) => SensitiveText(
              text,
              style: TextStyles.body13,
              textAlign: TextAlign.end,
              fitWidth: true,
            );
            final value = money(p.value == null ? '—' : _money(p.value!));
            final dividends = money(_incomeTotal(p.paid));
            return Semantics(
              selected: active,
              button: true,
              child: InkWell(
                key: ValueKey('holding-weights-${s.positionKey}'),
                onTap: () => onSelect(p),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: AppLayout.listItemGap,
                          children: [
                            label,
                            for (final (title, amount) in [
                              ('assetTotalCost', value),
                              ('scenarioYear', dividends),
                            ])
                              Row(
                                spacing: 8,
                                children: [
                                  Expanded(
                                    child: Text(
                                      L10n.t(title),
                                      style: TextStyles.caption,
                                    ),
                                  ),
                                  Expanded(child: amount),
                                ],
                              ),
                          ],
                        )
                      : columns(label, value, dividends),
                ),
              ),
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!stacked)
                columns(
                  Text(L10n.t('tradingAccount'), style: TextStyles.caption),
                  heading('assetTotalCost'),
                  heading('scenarioYear'),
                ),
              for (final (i, p) in group.positions.indexed) ...[
                if (i > 0) const AppDivider(),
                row(p),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _scenario(
    StockModel stock,
    double? value,
    ConvertedTotal paid,
    ConvertedTotal total,
    double? weight,
    ValueChanged<int> update,
  ) {
    final model = DividendScenario(total.amount, paid.amount, _payoutChange);
    final available = paid.amount > 0;
    final gap = weight != null
        ? (paid.amount / total.amount - weight) * 100
        : null;
    return Column(
      spacing: AppLayout.sectionGap,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              StockDetailRow(
                stock: stock,
                trailing: SensitiveText(
                  value == null ? '—' : _money(value),
                  style: TextStyles.subtitle,
                ),
              ),
              _line(
                L10n.t('scenarioYear'),
                _incomeTotal(paid),
                sensitive: true,
                color: AppColors.warningText,
              ),
              if (gap != null)
                SensitiveText(
                  L10n.t('scenarioGap').replaceAll(
                    '{n}',
                    "${gap > 0 ? '+' : ''}${CurrencyUtil.formatDecimal(gap)}",
                  ),
                  style: TextStyles.body13Grey,
                ),
            ],
          ),
        ),
        _heading(L10n.t('scenarioDividend')),
        if (!available)
          EmptyStateWidget(
            icon: Icons.calculate_outlined,
            title: L10n.t('profitNoData'),
          )
        else
          _panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppLayout.sectionGap,
              children: [
                _line(
                  withAccount(stock.symbol, stock),
                  _percent(_payoutChange.toDouble(), digits: 0),
                  color: AppColors.accent,
                ),
                Slider(
                  key: const ValueKey('dividend-scenario-slider'),
                  min: -100,
                  max: 50,
                  divisions: 30,
                  activeColor: AppColors.accent,
                  value: _payoutChange.toDouble(),
                  semanticFormatterCallback: (v) => _percent(v, digits: 0),
                  onChanged: (v) => update(v.round()),
                ),
                _choiceRow(
                  {
                    for (final v in [-100, -50, 0, 10])
                      v: _percent(v.toDouble(), digits: 0),
                  },
                  _payoutChange,
                  update,
                  'payout',
                ),
                _panel(
                  Column(
                    spacing: 8,
                    children: [
                      _line(
                        L10n.t('scenarioResult'),
                        _money(model.result),
                        sensitive: true,
                        color: AppColors.accent,
                      ),
                      _line(
                        L10n.t('scenarioDelta'),
                        '${_signed(model.change)}  (${_percent(model.changePercent!)})',
                        sensitive: true,
                      ),
                      _line(
                        L10n.t('scenarioMonthly'),
                        _signed(model.monthly),
                        sensitive: true,
                      ),
                    ],
                  ),
                  fill: true,
                ),
                Text(L10n.t('scenarioNote'), style: TextStyles.caption),
              ],
            ),
          ),
      ],
    );
  }
}

extension _ChangeDetails on AnalysisPageState {
  List<Widget> _drivers(
    IncomeComparison data, {
    required bool dividend,
    required bool interest,
    bool summary = true,
  }) {
    final changes = data.changes;
    final period = data.month == null
        ? _yearLabel(_year)
        : _monthLabel(data.month! + 1);
    double sum(double Function(IncomeDelta) get) =>
        changes.fold(0.0, (s, e) => s + get(e));
    final unmatched = sum((e) => e.unmatched);
    final effects = {
      if (dividend && changes.isNotEmpty) ...{
        'incomeShares': sum((e) => e.quantity),
        'incomeUnit': sum((e) => e.perShare),
        if (changes.any((e) => e.unmatched != 0)) 'incomeUnpaired': unmatched,
      },
      if (interest &&
          (changes.isEmpty || data.interest != 0 || data.previousInterest != 0))
        'incomeInterestChange': data.interest - data.previousInterest,
    };
    final peak = effects.values.fold(0.0, (s, e) => math.max(e.abs(), s));
    final date = data.month == null
        ? _yearLabel(data.stats.year)
        : DateFormat.yMMM(L10n.intlLocale)
              .format(DateTime(data.stats.year, data.month! + 1));
    return [
      if (summary) ...[
        _heading('${L10n.t('incomeYoY')} · $period'),
        _panel(
          Column(
            spacing: AppLayout.sectionGap,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  SensitiveText(
                    _signed(data.change),
                    style: TextStyles.headline.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                  SensitiveText(
                    data.before > 0
                        ? _percent(data.change / data.before * 100)
                        : '—',
                    style: TextStyles.subtitle,
                  ),
                ],
              ),
              _line(
                L10n.t('priorPeriod'),
                _money(data.before),
                sensitive: true,
              ),
            ],
          ),
          selected: true,
        ),
        _gap(),
      ],
      _heading(L10n.t('incomeDrivers')),
      _gap(),
      _panel(
        Column(
          spacing: AppLayout.sectionGap,
          children: [
            for (final e in effects.entries)
              Column(
                spacing: 4,
                children: [
                  if (e.key == 'incomeInterestChange')
                    InkWell(
                      key: const ValueKey('interest-change'),
                      onTap: () => _changeSheet(
                        date,
                        data.previousInterest,
                        data.interest,
                      ),
                      child: Row(
                        spacing: 4,
                        children: [
                          Expanded(
                            child: _line(
                              L10n.t(e.key),
                              _signed(e.value),
                              sensitive: true,
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                        ],
                      ),
                    )
                  else
                    _line(L10n.t(e.key), _signed(e.value), sensitive: true),
                  ValueListenableBuilder<bool>(
                    valueListenable: _hiddenAmounts,
                    builder: (context, hidden, _) {
                      if (hidden) return const SizedBox(height: 6);
                      final fraction = peak == 0 ? 0.0 : e.value.abs() / peak;
                      final positive = e.value >= 0;
                      final bar = Align(
                        alignment: positive
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: FractionallySizedBox(
                          widthFactor: fraction,
                          child: Container(
                            height: 6,
                            decoration: BoxDecoration(
                              color: positive
                                  ? AppColors.accent
                                  : AppColors.warning,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      );
                      return Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          textDirection: TextDirection.ltr,
                          children: [
                            Expanded(child: positive ? const SizedBox() : bar),
                            Container(
                              height: 8,
                              width: 1,
                              color: AppColors.textSecondary,
                            ),
                            Expanded(child: positive ? bar : const SizedBox()),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
          ],
        ),
      ),
      if (changes.isNotEmpty) ...[
        _gap(),
        _heading(
          L10n.t('incomeDividends'),
          trailing: Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(L10n.t('incomeYoY'), style: TextStyles.caption),
            ),
          ),
        ),
        _gap(),
        _panel(
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              for (final d in changes)
                InkWell(
                  onTap: () => _changeSheet(date, d.before, d.after, item: d),
                  key: ValueKey('income-change-${d.symbol}'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: StockCardIdentity(
                            stock: d.stock,
                            title: d.name.isEmpty ? d.symbol : d.name,
                            subtitle: d.symbol,
                          ),
                        ),
                        Expanded(
                          child: SensitiveText(
                            _signed(d.after - d.before),
                            style: TextStyles.body13Bold,
                            textAlign: TextAlign.end,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (interest && data.interestChanges.isNotEmpty) ...[
        _gap(),
        _heading(
          L10n.t('incomeTermInterest'),
          trailing: Text(L10n.t('incomeYoY'), style: TextStyles.caption),
        ),
        _gap(),
        _panel(
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              for (final d in data.interestChanges)
                InkWell(
                  key: ValueKey('income-interest-change-${d.deposit.id}'),
                  onTap: () => _changeSheet(
                    date,
                    d.before,
                    d.after,
                    depositName: d.deposit.name,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      spacing: 8,
                      children: [
                        _depositIcon(),
                        Expanded(
                          child: Text(
                            d.deposit.name.isEmpty
                                ? L10n.t('incomeTermInterest')
                                : d.deposit.name,
                            style: TextStyles.body13Bold,
                          ),
                        ),
                        Expanded(
                          child: SensitiveText(
                            _signed(d.after - d.before),
                            style: TextStyles.body13Bold,
                            textAlign: TextAlign.end,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ];
  }

  Future<void> _changeSheet(
    String period,
    double before,
    double after, {
    IncomeDelta? item,
    String? depositName,
  }) {
    return showAppBottomSheet<void>(
      context: context,
      builder: (context) => AppFormSheet(
        title: item == null
            ? L10n.t('incomeInterestChange')
            : L10n.t('incomeYoYChange'),
        onClose: () => Navigator.pop(context),
        child: AppSheetBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayout.sectionGap,
            children: [
              if (item != null) StockEntryHeader(stock: item.stock),
              if (depositName != null)
                Text(depositName, style: TextStyles.sectionTitle),
              DetailPanel(
                children: [
                  DetailAmount(
                    L10n.t('incomeYoY'),
                    _signed(after - before),
                    color: AppColors.accent,
                  ),
                  const AppDivider(height: 1),
                  DetailRow(
                    L10n.t('priorPeriod'),
                    _money(before),
                    sensitive: true,
                  ),
                  DetailRow(period, _money(after), sensitive: true),
                  if (item != null) ...[
                    const AppDivider(height: 1),
                    DetailRow(
                      L10n.t('incomeShares'),
                      _signed(item.quantity),
                      sensitive: true,
                    ),
                    DetailRow(
                      L10n.t('incomeUnit'),
                      _signed(item.perShare),
                      sensitive: true,
                    ),
                    if (item.unmatched != 0)
                      DetailRow(
                        L10n.t('incomeUnpaired'),
                        _signed(item.unmatched),
                        sensitive: true,
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
