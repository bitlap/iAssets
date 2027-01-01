part of 'analysis_page.dart';

typedef _Schedule = ({DateTime date, String name, String kind, String amount});
typedef _Balance = (List<AssetBase>, List<AssetCategory>);

extension _DashboardPage on AnalysisPageState {
  Widget _overview() {
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final stats = AnnualIncome(
      year: today.year,
      today: today,
      currency: widget.currency,
    );
    for (final (_, r) in _records) {
      stats.add(r.date, r.afterTaxAmount, r.currency, isInterest: false);
    }
    final rows = <_Schedule>[];
    for (final t in _terms) {
      if (t.paid) {
        stats.add(t.date, t.amount, t.deposit.currency, isInterest: true);
      } else if (!t.date.isBefore(today)) {
        rows.add((
          date: t.date,
          name: t.deposit.name.isEmpty ? L10n.t('timeDeposit') : t.deposit.name,
          kind: L10n.t('incomeTermInterest'),
          amount: _money(t.amount, t.deposit.currency),
        ));
      }
    }
    for (final (s, e) in _unrecorded) {
      final date = e.paymentDate;
      if (date == null || date.isBefore(today) || !e.announcementConfirmed) {
        continue;
      }
      final amount = _gross(s, e);
      rows.add((
        date: date,
        name: withAccount(s.companyName, s),
        kind: L10n.t('analysisBeforeTax'),
        amount: amount == null
            ? '—'
            : _money(amount, _projection(s, e).currency),
      ));
    }
    if (widget.stockRecordsReady == true) _periods.apply(stats);
    final loading =
        _termsLoading ||
        _stockRecordsLoading ||
        _annualLoading ||
        _dashboardRefreshing;
    final failed = _termError || _stockRecordsFailed || _annualFailed;
    if (!loading && !failed) _previousIncome = stats;
    final previous = _previousIncome;
    final cached =
        previous != null &&
        previous.today == today &&
        previous.currency == widget.currency;
    rows.sort((a, b) => a.date.compareTo(b.date));
    return _Dashboard(
      onAddStock: _firstStockAction,
      onCrypto: widget.onCrypto,
      input: widget.dashboard!,
      stockValuationIssue: widget.stockValuationIssue,
      currency: widget.currency,
      stocks: widget.stocks,
      active: widget.active && _visibleTab == -_offset,
      balances: _balances,
      failed: _balanceError,
      balancesLoading: _balancesLoading,
      refreshing: _dashboardRefreshing,
      incomeError: failed,
      scheduleError: _termError || _stockRecordsFailed,
      incomeLoading: loading && !cached,
      scheduleLoading: _termsLoading || _stockRecordsLoading || _loading,
      stockRecordsReady: widget.stockRecordsReady,
      stats: cached ? previous : stats,
      rows: rows.take(3).toList(),
      amount: _incomeTotal,
      refresh: _refreshDashboard,
      calendar: (date) {
        showCalendar();
        if (date != null) {
          _selected = DateUtils.dateOnly(date);
          _month = DateTime(date.year, date.month);
        }
      },
      annual: (month, {bool details = false}) {
        _revealDetails = details;
        _year = today.year;
        _annualSource = IncomeSource.all;
        _selectedMonth = month;
        _pages.jumpToPage(_offset + 2);
      },
      holding: (key) =>
          key == null ? _pages.jumpToPage(_offset + 1) : _showHoldings(key),
    );
  }
}

class _Dashboard extends StatefulWidget {
  final VoidCallback? onCrypto;
  final VoidCallback? onAddStock;
  const _Dashboard({
    this.onAddStock,
    this.onCrypto,
    required this.input,
    required this.stockValuationIssue,
    required this.currency,
    required this.stocks,
    required this.active,
    required this.balances,
    required this.failed,
    required this.balancesLoading,
    required this.refreshing,
    required this.incomeError,
    required this.incomeLoading,
    required this.scheduleLoading,
    required this.scheduleError,
    required this.stockRecordsReady,
    required this.stats,
    required this.rows,
    required this.amount,
    required this.refresh,
    required this.calendar,
    required this.annual,
    required this.holding,
  });
  final DashboardInput input;
  final String? Function()? stockValuationIssue;
  final String currency;
  final List<StockModel> stocks;
  final bool active;
  final _Balance? balances;
  final bool failed, balancesLoading, refreshing;
  final bool incomeError, incomeLoading, scheduleLoading, scheduleError;
  final bool? stockRecordsReady;
  final AnnualIncome stats;
  final List<_Schedule> rows;
  final String Function(ConvertedTotal) amount;
  final RefreshCallback refresh;
  final ValueChanged<DateTime?> calendar;
  final void Function(int?, {bool details}) annual;
  final ValueChanged<String?> holding;
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard>
    with AutomaticKeepAliveClientMixin {
  int dimension = 0, mode = 0;
  ChartPeriod period = ChartPeriod.month;
  String? selectedDay;
  List<PortfolioDay> _days = [];
  // 权益确认前无法判断历史是否应计入加密货币，不能先按免费版重算。
  List<PortfolioDay> get days =>
      widget.input.status == ValuationStatus.checkingAccess ||
          widget.input.status == ValuationStatus.accessFailed
      ? const []
      : _days;
  PortfolioDay? live;
  PortfolioDay? get focusDay =>
      days.where((d) => d.day == selectedDay).firstOrNull;
  double? value(PortfolioDay d) =>
      d.total(widget.currency, includeCrypto: widget.input.includeCrypto);
  // 合并项不使用展示文案作标识，避免与自定义分类同名。
  ({String? category})? selectedSlice;

  int generation = 0;
  int? _requestedRevision;
  bool? _requestedCryptoScope;
  bool get _historyCryptoScope =>
      widget.input.includeCrypto ||
      widget.input.status == ValuationStatus.checkingAccess ||
      widget.input.status == ValuationStatus.accessFailed;
  bool historyLoading = true;
  bool historyError = false;
  double? total;

  bool get valuationLoading =>
      widget.balancesLoading || widget.input.loading || widget.refreshing;
  bool get sampling => valuationLoading || widget.input.sampling;
  PortfolioDay? get previousValuation =>
      days.reversed.where((day) => value(day) != null).firstOrNull;
  PortfolioDay? get allocationFrame =>
      live ?? days.reversed.where((day) => day.legacy == null).firstOrNull;

  static const palette = [
    Color(0xff087ffe),
    Color(0xff20b59e),
    Color(0xffffa20a),
    Color(0xff9068ee),
    Color(0xff6587ae),
    Color(0xffec6480),
    Color(0xff52bbdb),
  ];
  String t(String key) => L10n.t(key);
  String money(double n) => CurrencyUtil.formatMoney(n, widget.currency);
  String percent(double n) => signedPercent(n);
  TextStyle get small =>
      TextStyle(fontSize: 12, color: AppColors.textSecondary);
  Color sign(double n) => n.abs() < .005
      ? AppColors.textSecondary
      : n > 0
      ? AppColors.rise
      : n < 0
      ? AppColors.fall
      : AppColors.textPrimary;

  // 页签切换时保留已加载的估值，回到总览后再读取最新记录。
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    if (widget.active && !widget.input.demo) _readHistory();
    _updateValuation();
  }

  @override
  void didUpdateWidget(_Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = oldWidget.input.demo != widget.input.demo;
    final coverageChanged =
        oldWidget.input.includeCrypto != widget.input.includeCrypto;
    if (coverageChanged) {
      live = null;
      total = null;
      selectedSlice = null;
    }
    if (sourceChanged) {
      _days = [];
      live = null;
      total = null;
      generation++;
      historyLoading = true;
      historyError = false;
    }
    if (sourceChanged || (oldWidget.active && !widget.active)) {
      dimension = mode = 0;
      period = ChartPeriod.month;
      selectedDay = null;
      selectedSlice = null;
    }
    // 启动时可先读完整缓存。后续采样等本轮刷新结束，再一起切换曲线和估值。
    if (widget.active &&
        !widget.input.demo &&
        (sourceChanged ||
            !oldWidget.active ||
            (!sampling &&
                (_requestedRevision != widget.input.historyRevision ||
                    _requestedCryptoScope != _historyCryptoScope)))) {
      _readHistory();
    }
    _updateValuation();
  }

  void _updateValuation() {
    if (!widget.active) return;
    final input = widget.input;
    final b = widget.balances;
    if (b == null ||
        input.status != ValuationStatus.ready ||
        widget.failed ||
        (!input.demo && historyLoading) ||
        sampling) {
      total = live?.total(widget.currency, includeCrypto: input.includeCrypto);
      return;
    }
    final next = PortfolioDay.current(
      b.$1,
      b.$2,
      widget.stocks,
      input.cryptoUsd,
    );
    if (next != null) live = next;
    final current = AssetCalculator.calculateTotalAssets(
      b.$1,
      input.stockValue,
      widget.currency,
      cryptoTotalValue: CurrencyUtil.convertCurrency(
        input.cryptoUsd,
        'USD',
        widget.currency,
      ),
    );
    total = current.isFinite
        ? current
        : live?.total(widget.currency, includeCrypto: input.includeCrypto);
    if (input.demo) {
      _days = live?.demo() ?? [];
      historyLoading = false;
      historyError = false;
    }
  }

  void _readHistory() {
    _requestedRevision = widget.input.historyRevision;
    _requestedCryptoScope = _historyCryptoScope;
    final token = ++generation;
    historyLoading = true;
    historyError = false;
    widget.input
        .loadHistory()
        .then((history) async {
          if (!mounted ||
              token != generation ||
              widget.stocks.isEmpty ||
              widget.input.cryptoUsd != 0 ||
              widget.balances?.$1.isNotEmpty == true) {
            return history;
          }
          return StockCloseBackfill.withOverviewEstimates(history);
        })
        .then(
          (result) {
            if (mounted && token == generation) {
              setState(() {
                // Daily observations can overlap during an import. Keep one
                // point per local date, as in the forecast and storage layers.
                _days = {for (final row in result) row.day: row}.values.toList()
                  ..sort((a, b) => a.day.compareTo(b.day));
                historyLoading = false;
                _updateValuation();
              });
            }
          },
          onError: (Object _) {
            if (mounted && token == generation) {
              setState(() {
                historyLoading = false;
                historyError = true;
                _updateValuation();
              });
            }
          },
        );
  }

  Widget card(
    List<Widget> children, {
    Key? key,
    bool hero = false,
    double bottomPadding = 12,
  }) => Container(
    key: key,
    padding: EdgeInsets.fromLTRB(12, 12, 12, bottomPadding),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: hero
            ? AppColors.accent.withValues(alpha: .23)
            : AppColors.overlayBorder,
      ),
      gradient: hero
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.accent.withValues(alpha: .07),
                AppColors.accent.withValues(alpha: 0),
              ],
            )
          : null,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  );
  static const headingStyle = TextStyle(
    fontWeight: FontWeight.w600,
    fontSize: 17,
  );

  Widget heading(String key, [Widget? action]) => Row(
    children: [
      Expanded(child: Text(t(key), style: headingStyle)),
      if (action != null)
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: action,
          ),
        ),
    ],
  );
  Widget link(String key, VoidCallback tap) => appPressTile(
    onTap: tap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        '${t(key)} ›',
        style: TextStyle(color: AppColors.accent, fontSize: 13),
      ),
    ),
  );
  Widget filter(List<String> keys, int value, ValueChanged<int> change) =>
      AppPopupMenuButton<int>(
        constraints: const BoxConstraints(minWidth: 125, maxWidth: 360),
        itemBuilder: (_) => [
          for (final (i, k) in keys.indexed)
            PopupMenuItem(
              value: i,
              child: AppMenuSelection(
                selected: i == value,
                child: Text(t(k), style: TextStyles.body13),
              ),
            ),
        ],
        onSelected: (i) => setState(() => change(i)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  t(keys[value]),
                  style: TextStyles.body13Bold.copyWith(
                    color: AppColors.accent,
                  ),
                ),
              ),
              Icon(Icons.arrow_drop_down, size: 18, color: AppColors.accent),
            ],
          ),
        ),
      );
  Widget amount(String s, {double size = 19, Color? color, bool end = false}) =>
      SensitiveText(
        s,
        textAlign: end ? TextAlign.end : TextAlign.start,
        fitWidth: true,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      );
  Widget empty([String key = 'profitNoData']) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(t(key), textAlign: TextAlign.center, style: small),
  );

  double get extraHeight =>
      ((MediaQuery.sizeOf(context).height - 1000) * .24).clamp(0, 85);

  bool get _showTrend {
    final input = widget.input;
    return widget.balances?.$1.isNotEmpty == true ||
        widget.stocks.any((s) => s.shares != 0) ||
        (input.stockValue.isFinite && input.stockValue != 0) ||
        (input.includeCrypto &&
            input.cryptoUsd.isFinite &&
            input.cryptoUsd != 0) ||
        days.any((day) => _hasValuation(day, input.includeCrypto));
  }

  Widget _periodFilter() => ChartPeriodSelector(
    selected: period,
    onChanged: (range) => setState(() {
      period = range;
      selectedDay = null;
    }),
  );

  Widget trend(bool hide, bool wide) {
    final now = widget.stats.today;
    final since = period.start(now);
    final inRange = hide
        ? <PortfolioDay>[]
        : days.where((d) => since == null || !d.date.isBefore(since)).toList();
    final points = <AssetPoint>[
      for (final d in inRange)
        if (value(d) case final n?) (date: d.date, value: n),
    ];
    final showPeriods = !hide && days.length > 1;
    final focused = hide ? null : focusDay;
    final selected = points.indexWhere((p) => p.date == focused?.date);
    final prior = total == null ? previousValuation : null;
    final display = focused == null
        ? total ?? (prior == null ? null : value(prior))
        : value(focused);
    final waiting = sampling || historyLoading;
    final change = points.isEmpty || display == null
        ? 0.0
        : display - points.first.value;
    String date(DateTime d) => DateFormat.yMd(L10n.intlLocale).format(d);
    final heading = Text(t('assetTotalAssets'), style: headingStyle);
    return card(
      [
        SummaryHeading(title: heading, currency: widget.currency),
        const SizedBox(height: 4),
        amount(display == null ? '—' : money(display), size: 31),
        if (!hide && focused == null && prior != null)
          Text(date(prior.date), style: small),
        if (focused != null && display == null)
          empty('exchangeRateCannotValue'),
        if (widget.failed && !waiting)
          TextButton(onPressed: widget.refresh, child: Text(t('activityRetry')))
        else if (!waiting && widget.input.status.warning != null)
          Text(widget.input.status.warning!, style: small)
        else if (!hide &&
            !waiting &&
            widget.input.status != ValuationStatus.ready &&
            (live != null || prior != null))
          Text(t('analysisCached'), style: small)
        else if (!waiting &&
            focused == null &&
            display == null &&
            widget.balances != null)
          empty(
            widget.input.status == ValuationStatus.ready
                ? 'exchangeRateCannotValue'
                : 'analysisUnavailable',
          ),
        if (!hide && points.length < 2 && waiting)
          SizedBox(
            key: const ValueKey('overview-trend-loading'),
            height: TrendLayout.plotHeight(wide),
            child: const SizedBox(),
          )
        else if (!hide && historyError)
          empty('analysisUnavailable')
        else if (inRange.length > points.length && display != null)
          empty('exchangeRateIncomplete')
        else if (!hide && points.length < 2 && display != null)
          const TrendEmpty(),
        if (points.length > 1) ...[
          const SizedBox(height: 4),
          if (display != null)
            Wrap(
              key: const ValueKey('asset-history-change'),
              spacing: 8,
              children: [
                Text(t('activityChange'), style: small),
                Text(
                  signedMoney(change),
                  style: small.copyWith(
                    color: sign(change),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (points.first.value > 0)
                  Text(
                    percent(change / points.first.value * 100),
                    style: small.copyWith(color: sign(change)),
                  ),
              ],
            ),
          const SizedBox(height: TrendLayout.plotGap),
          LayoutBuilder(
            builder: (context, box) {
              final painter = _TrendPainter(
                points,
                selected < 0 ? null : selected,
                AppColors.accent,
              );
              void pick(double dx, {bool toggle = false}) {
                final i = painter.closest(dx, box.maxWidth);
                if (selected == i && !toggle) return;
                setState(() {
                  selectedDay = selected == i
                      ? null
                      : points[i].date.toIso8601String().substring(0, 10);
                });
              }

              Widget marker(String label, bool top) {
                final x = painter.x(selected, box.maxWidth);
                return Align(
                  alignment: Alignment(2 * x / box.maxWidth - 1, top ? -1 : 1),
                  child: Container(
                    key: ValueKey(top ? 'history-value' : 'history-date'),
                    constraints: BoxConstraints(
                      maxHeight: TrendLayout.plotHeight(wide) * .32,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceOverlay,
                      border: Border.all(
                        color: AppColors.accent.withValues(alpha: .45),
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: small.copyWith(
                          color: top ? AppColors.accent : AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                );
              }

              return GestureDetector(
                key: const ValueKey('asset-history-chart'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (e) => pick(e.localPosition.dx, toggle: true),
                onHorizontalDragStart: (e) => pick(e.localPosition.dx),
                onHorizontalDragUpdate: (e) => pick(e.localPosition.dx),
                child: SizedBox(
                  width: box.maxWidth,
                  height: TrendLayout.plotHeight(wide),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(painter: painter),
                      if (selected >= 0) ...[
                        marker(money(points[selected].value), true),
                        marker(
                          '${focused?.estimated == true ? "≈ " : ""}${date(points[selected].date)}',
                          false,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(date(points.first.date), style: small)),
                Flexible(child: Text(date(points.last.date), style: small)),
              ],
            ),
          ),
        ],
        if (showPeriods) ...[
          const SizedBox(height: TrendLayout.periodGap),
          _periodFilter(),
        ],
      ],
      key: const ValueKey('overview-trend'),
      hero: true,
      bottomPadding: showPeriods ? TrendLayout.periodGap : 12,
    );
  }

  String groupName(String kind, String? name) => switch (kind) {
    'stock' => t('tabStock'),
    'crypto' => t('cryptoTitle'),
    _ => name ?? AssetConfig.labelForType(AssetType.values.byName(kind)),
  };

  String signedMoney(double value) => CurrencyUtil.formatMoney(
    visibleAmount(value),
    widget.currency,
    showPositiveSign: true,
  );

  String _dailyIssue(PortfolioDay? today) {
    if (historyError) return t('operationStorageError');
    final now = widget.stats.today;
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    final prior = days
        .where((d) => DateUtils.isSameDay(d.date, yesterday))
        .firstOrNull;
    final missing = <DateTime>[
      if (prior == null || prior.legacy != null) yesterday,
      if (today == null || today.legacy != null) now,
    ];
    if (missing.isNotEmpty) {
      final format = DateFormat.yMd(L10n.intlLocale);
      final issue =
          widget.stockValuationIssue?.call() ?? widget.input.status.warning;
      return [
        if (issue != null && today == null) issue,
        '${t("valuationMissing")} · ${missing.map(format.format).join(" / ")}',
      ].join('\n');
    }
    if (value(prior!) == null || value(today!) == null) {
      return t('exchangeRateIncomplete');
    }
    return '${t("cryptoTitle")} · ${t("incomeNoComparison")}';
  }

  void showDailyChange(
    DailyAssetChange? change,
    PortfolioDay? today,
    String title,
  ) {
    (String, Color) display(double? value, {bool percentage = false}) {
      if (value == null || !value.isFinite) {
        return ('—', AppColors.textSecondary);
      }
      final zero = CurrencyUtil.formatDecimal(value.abs()) == '0.00';
      final visible = zero ? 0.0 : value;
      return (
        percentage ? percent(visible) : signedMoney(visible),
        zero ? AppColors.textSecondary : sign(visible),
      );
    }

    final total = display(change?.total);
    final rate = display(change?.percent, percentage: true);
    final fx = display(change?.exchangeRateChange);
    final assets = today == null ? null : value(today);
    final rows = change?.amounts.entries.toList() ?? [];
    rows.sort((a, b) => b.value.abs().compareTo(a.value.abs()));
    showAppBottomSheet<void>(
      context: context,
      builder: (_) => ValueListenableBuilder(
        valueListenable: PrivacyService.instance.hideAmounts,
        builder: (context, hidden, _) => DetailListSheet(
          title: title,
          headerGap: 0,
          header: hidden || change == null
              ? null
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HoldingSummaryRow(
                      first: (t('activityChange'), total.$1),
                      last: (t('dashboardDailyPercent'), rate.$1),
                      firstValueColor: total.$2,
                      lastValueColor: rate.$2,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: HoldingSummaryDivider(),
                    ),
                    HoldingSummaryRow(
                      first: (t('dashboardDailyFx'), fx.$1),
                      last: (
                        t('assetTotalAssets'),
                        assets == null ? '—' : money(assets),
                      ),
                      firstValueColor: fx.$2,
                    ),
                  ],
                ),
          note: L10n.dailyComparisonHelp('dashboardDailyHelp'),
          numberNotes: true,
          showNoteWhenEmpty: true,
          empty: EmptyStateWidget(
            icon: Icons.show_chart,
            title: hidden
                ? '••••'
                : change == null
                ? _dailyIssue(today)
                : t('profitNoData'),
          ),
          itemCount: hidden ? 0 : rows.length,
          itemBuilder: (_, index) {
            final row = rows[index];
            final (text, color) = display(row.value);
            return Row(
              key: ValueKey(('daily-change', row.key)),
              children: [
                Expanded(
                  child: Text(
                    groupName(row.key.kind, row.key.name),
                    style: TextStyles.body13Bold,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: amount(text, size: 16, end: true, color: color),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget metrics(bool hide) {
    final s = widget.stats;
    final today = days
        .where((day) => DateUtils.isSameDay(day.date, s.today))
        .firstOrNull;
    final comparison = hide
        ? null
        : today?.comparison(
            days,
            widget.currency,
            includeCrypto: widget.input.includeCrypto,
          );
    final base = comparison?.base;
    final change = comparison?.change;
    final yesterday = DateTime(s.today.year, s.today.month, s.today.day - 1);
    final title = base == null || DateUtils.isSameDay(base.date, yesterday)
        ? [
            t('dashboardDaily'),
            if (base?.estimated == true) t('valuationEstimate'),
          ].join(' · ')
        : t("comparisonDate").replaceAll(
            "{date}",
            DateFormat.yMd(L10n.intlLocale).format(base.date),
          );
    Widget tile(
      String title,
      String value,
      String note,
      Color color,
      VoidCallback? tap,
    ) => Expanded(
      child: appPressTile(
        onTap: tap,
        child: card([
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(title, style: small, maxLines: 1),
          ),
          const SizedBox(height: AppLayout.listItemGap),
          amount(value, color: hide ? null : color),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: SensitiveText(note, style: small, fitWidth: true),
              ),
              Icon(
                Icons.chevron_right,
                size: 15,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ]),
      ),
    );
    return Row(
      key: const ValueKey('overview-metrics'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile(
          title,
          change == null
              ? '—'
              : '${base?.estimated == true ? "≈ " : ""}${signedMoney(change.total)}',
          change?.percent == null
              ? (historyError && !sampling ? t('analysisUnavailable') : '—')
              : percent(change!.percent!),
          sign(change?.total ?? 0),
          change == null && (sampling || historyLoading)
              ? null
              : () => showDailyChange(change, today, title),
        ),
        const SizedBox(width: 10),
        tile(
          t('incomeThisYearTitle'),
          widget.incomeError || widget.incomeLoading
              ? '—'
              : widget.amount(s.total),
          "${t('incomeYoY')} ${s.changePercent == null || widget.incomeError || widget.incomeLoading ? '—' : percent(s.changePercent!)}",
          s.total.amount.abs() < .005
              ? AppColors.textSecondary
              : AppColors.warningText,
          () => widget.annual(null),
        ),
      ],
    );
  }

  Widget row(
    String label,
    String text,
    Color color, {
    VoidCallback? onTap,
    bool muted = false,
    bool percentage = false,
  }) => appPressTile(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.circle, size: 9, color: color),
          const SizedBox(width: 7),
          Expanded(
            flex: percentage ? 62 : 1,
            child: Text(
              label,
              maxLines: percentage ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          if (percentage) const SizedBox(width: 4),
          Expanded(
            flex: percentage ? 38 : 1,
            child: amount(
              text,
              size: 13,
              end: true,
              color: muted ? AppColors.textSecondary : null,
            ),
          ),
        ],
      ),
    ),
  );
  Widget monthly(bool wide) {
    final s = widget.stats;
    return card([
      heading(
        'analysisMonthly',
        link('incomeDetails', () => widget.annual(null, details: true)),
      ),
      if (widget.incomeLoading)
        const SizedBox(height: 102)
      else if (widget.incomeError)
        empty('analysisUnavailable')
      else ...[
        MonthlyAmountChart(
          year: s.year,
          plotHeight: wide ? 140 + extraHeight : 102,
          values: [for (final m in s.monthly) m.amount],
          upperValues: [for (final m in s.interestByMonth) m.amount],
          stockValues: s.stock.counted > 0
              ? [for (final m in s.stockByMonth) m.amount]
              : null,
          amounts: s.monthly.map(widget.amount).toList(),
          color: AppColors.warning,
          upperColor: AppColors.accent,
          onSelected: widget.annual,
        ),
        row(
          t('incomeNetDividends'),
          widget.amount(s.dividends),
          AppColors.warning,
          muted: s.dividends.amount.abs() < .005,
        ),
        const AppDivider(height: 1),
        row(
          t('incomeTermInterest'),
          widget.amount(s.interest),
          AppColors.accent,
          muted: s.interest.amount.abs() < .005,
        ),
        const AppDivider(height: 1),
        row(
          t('incomeStock'),
          s.stock.counted == 0
              ? '—'
              : "${signedMoney(s.stock.amount)}${s.stock.missing > 0 ? ' *' : ''}",
          AppColors.purple,
          muted: s.stock.amount.abs() < .005,
        ),
        const SizedBox(height: AppLayout.listItemGap),
        OrderedNotes([
          if (s.total.missing > 0) t('analysisPartialData'),
          t('overviewIncomeNote'),
        ]),
      ],
    ], key: const ValueKey('overview-monthly'));
  }

  Widget allocation(bool hide, bool wide) {
    final frame = allocationFrame;
    final waiting = sampling || historyLoading;
    final values = <String, double>{};
    String? cryptoLabel;
    final native = <String, Map<String, double>>{};
    if (!hide && frame != null) {
      for (final e in frame.amounts.entries) {
        final k = e.key;
        if (k.kind == 'crypto' && !widget.input.includeCrypto) continue;
        if (dimension >= 2 && k.kind != 'stock') continue;
        final label = switch (dimension) {
          0 => groupName(k.kind, k.name),
          1 => k.kind == 'crypto' ? t('cryptoTitle') : k.currency,
          2 => MarketUtil.marketLabel(k.market ?? ''),
          _ => accountName(k.account),
        };
        if (k.kind == 'crypto') cryptoLabel = label;
        final converted = frame.convert(k, widget.currency) ?? double.nan;
        values[label] = (values[label] ?? 0) + converted;
        final group = native.putIfAbsent(label, () => {});
        group[k.currency] = (group[k.currency] ?? 0) + e.value;
      }
    }
    final items = values.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final sum = values.values.fold(0.0, (a, b) => a + b);
    final invalid =
        values.values.any((v) => !v.isFinite || v < 0) ||
        !sum.isFinite ||
        frame == null ||
        frame.legacy != null;
    const limit = 5;
    final rest = items.skip(limit).toList();
    final shown = items.take(limit).toList();
    if (rest.isNotEmpty) {
      shown.add(
        MapEntry(
          "${t('sectionOther')} +${rest.length}",
          rest.fold(0.0, (a, b) => a + b.value),
        ),
      );
    }
    ({String? category}) slice(int index) =>
        (category: index == limit ? null : shown[index].key);
    final index = shown
        .asMap()
        .keys
        .where((i) => slice(i) == selectedSlice)
        .firstOrNull;
    final selected = index == null ? null : shown[index];
    final details = index == limit ? rest : [?selected];
    return card([
      heading(
        dimension < 2 ? 'assetPositionRatioLabel' : 'assetTotalCost',
        filter(
          ['fxType', 'fxCurrency', 'searchMarket', 'tradingAccount'],
          dimension,
          (i) {
            dimension = i;
            selectedSlice = null;
          },
        ),
      ),
      if (hide)
        const Text('••••')
      else if ((invalid || items.isEmpty) && waiting)
        const SizedBox(height: 44)
      else if (invalid)
        empty('analysisUnavailable')
      else if (items.isEmpty)
        empty()
      else ...[
        if (!identical(live, frame))
          Text(
            DateFormat.yMd(L10n.intlLocale).format(frame.date),
            style: small,
          ),
        Row(
          children: [
            Expanded(
              flex: 43,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: wide ? 173 + extraHeight / 2 : 142,
                  ),
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(
                      painter: _RingPainter([
                        for (final e in shown) e.value / sum,
                      ], palette),
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: .65,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                selected?.key ?? shown.first.key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                              ),
                              amount(
                                CurrencyUtil.formatRatio(
                                  selected?.value ?? shown.first.value,
                                  sum,
                                ),
                                size: 17,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 57,
              child: Column(
                children: [
                  for (final (i, e) in shown.indexed)
                    row(
                      e.key,
                      CurrencyUtil.formatRatio(e.value, sum),
                      palette[i],
                      percentage: true,
                      onTap: e.key == cryptoLabel && widget.onCrypto != null
                          ? widget.onCrypto
                          : () {
                              setState(
                                () => selectedSlice = i == index
                                    ? null
                                    : slice(i),
                              );
                            },
                    ),
                ],
              ),
            ),
          ],
        ),
        if (index != null) ...[
          if (details.length > 1) ...[
            row(selected!.key, money(selected.value), palette[index]),
            const AppDivider(height: 1),
          ],
          for (final detail in details) ...[
            row(detail.key, money(detail.value), palette[index]),
            if (index != limit)
              for (final item in native[detail.key]!.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '${CurrencyUtil.formatMoney(item.value, item.key)} · ${item.key} → ${widget.currency} × ${CurrencyUtil.formatDecimal(ExchangeRateService.conversionRateFrom(frame.rates, item.key, widget.currency)!, digits: 6)}',
                    style: small,
                  ),
                ),
          ],
        ],
        if (selected != null &&
            (frame.source ?? frame.fetched) != null &&
            index != limit)
          Text(
            "${t('exchangeRateDate')} · ${DateFormat.yMd(L10n.intlLocale).format((frame.source ?? frame.fetched)!.toLocal())}",
            style: small,
          ),
      ],
    ], key: const ValueKey('overview-allocation'));
  }

  Widget heatmap(bool hide, bool wide) {
    final cells = <_Cell>[];
    if (!hide) {
      final groups = <(String, String), List<StockModel>>{};
      for (final stock in widget.stocks.where((s) => s.shares > 0)) {
        groups
            .putIfAbsent((stock.securityKey, stock.currency), () => [])
            .add(stock);
      }
      for (final group in groups.values) {
        final stock = group.first;
        final value = group.fold(0.0, (a, s) => a + s.totalValue);
        final profit = group.fold(0.0, (a, s) => a + s.profitLossAmount);
        final converted = CurrencyUtil.convertCurrency(
          value,
          stock.currency,
          widget.currency,
        );
        final rate = mode == 0
            ? (stock.isCustom ? null : stock.changePercent)
            : value > profit
            ? profit / (value - profit) * 100
            : null;
        if (converted > 0) {
          cells.add((stock: stock, value: converted, rate: rate));
        }
      }
    }
    cells.sort((a, b) => b.value.compareTo(a.value));
    final sum = cells.fold(0.0, (a, c) => a + c.value);
    return card([
      heading(
        'dashboardHeat',
        filter(['dashboardDaily', 'assetTotalProfit'], mode, (i) => mode = i),
      ),
      if (hide)
        const Text('••••')
      else if (!sum.isFinite ||
          !widget.input.stockValue.isFinite ||
          (widget.input.stockValue - sum).abs() > .01)
        empty('analysisUnavailable')
      else if (cells.isEmpty)
        if (widget.stockRecordsReady == null)
          SizedBox(height: wide ? 202 + extraHeight : 174)
        else
          empty(
            widget.stockRecordsReady == false
                ? 'analysisUnavailable'
                : 'profitNoData',
          )
      else
        ZoomableHeatmap(
          height: wide ? 202 + extraHeight : 174,
          footer: link('analysisHoldings', () => widget.holding(null)),
          child: _split(cells),
        ),
    ]);
  }

  Widget _split(List<_Cell> cells) {
    if (cells.length == 1) {
      final c = cells.single;
      final n = c.rate;
      final valid = n != null && n.isFinite;
      final color = valid && n != 0 ? sign(n) : AppColors.textSecondary;
      return LayoutBuilder(
        builder: (_, box) {
          final inset = math.min(
            1.5,
            math.min(box.maxWidth, box.maxHeight) / 24,
          );
          return Padding(
            padding: EdgeInsets.all(inset),
            child: Material(
              color: Color.alphaBlend(
                Colors.black.withValues(
                  alpha: valid
                      ? 0.24 -
                            .14 * (n.abs() / (mode == 0 ? 3 : 25)).clamp(0, 1)
                      : .15,
                ),
                color,
              ),
              borderRadius: BorderRadius.circular(inset * 6),
              clipBehavior: Clip.antiAlias,
              child: appPressTile(
                onTap: () => widget.holding(c.stock.securityKey),
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(inset * 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            c.stock.companyName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            valid ? percent(n) : '—',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
    }
    final sum = cells.fold(0.0, (a, c) => a + c.value);
    var cut = 1, part = cells.first.value;
    while (cut < cells.length - 1 && part + cells[cut].value / 2 < sum / 2) {
      part += cells[cut++].value;
    }
    final weight = (part / sum * 10000).round().clamp(1, 9999);
    return LayoutBuilder(
      builder: (_, box) => Flex(
        direction: box.maxWidth >= box.maxHeight
            ? Axis.horizontal
            : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: weight, child: _split(cells.sublist(0, cut))),
          Expanded(flex: 10000 - weight, child: _split(cells.sublist(cut))),
        ],
      ),
    );
  }

  Widget upcoming() => LayoutBuilder(
    builder: (context, box) {
      final format = DateFormat.Md(L10n.intlLocale);
      final dates = [
        for (final event in widget.rows) format.format(event.date),
      ];
      final style = small.copyWith(color: AppColors.accent);
      final dateMeasure = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      );
      double dateWidth = 0;
      for (final date in dates) {
        dateMeasure.text = TextSpan(
          text: date,
          style: DefaultTextStyle.of(context).style.merge(style),
        );
        dateMeasure.layout();
        dateWidth = math.max(dateWidth, dateMeasure.width);
      }
      dateMeasure.dispose();
      // Keep a shared date column, with room for the title at large text sizes.
      final columnWidth = math.min(
        dateWidth.ceilToDouble(),
        box.maxWidth * .30,
      );
      return card([
        heading(
          'analysisUpcoming',
          link('analysisCalendar', () => widget.calendar(null)),
        ),
        if (widget.rows.isEmpty)
          if (widget.scheduleLoading)
            const SizedBox(height: 44)
          else
            empty(
              widget.scheduleError ? 'analysisUnavailable' : 'profitNoData',
            ),
        for (final (index, event) in widget.rows.indexed) ...[
          const SizedBox(height: AppLayout.listItemGap),
          appPressTile(
            onTap: () => widget.calendar(event.date),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppLayout.listItemGap,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: columnWidth,
                      child: Text(
                        dates[index],
                        style: style,
                        textAlign: TextAlign.end,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            event.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(event.kind, style: small),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: amount(event.amount, size: 14, end: true),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ]);
    },
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final showTrend = _showTrend;
    if (!showTrend &&
        widget.rows.isEmpty &&
        widget.stats.history.isEmpty &&
        !widget.incomeError &&
        !widget.scheduleError) {
      if (sampling ||
          historyLoading ||
          widget.incomeLoading ||
          widget.scheduleLoading) {
        return _analysisPlaceholder(
          context,
          widget.refresh,
          const SizedBox.shrink(),
          reading: true,
        );
      }
      if (widget.failed || historyError) {
        return _analysisPlaceholder(
          context,
          widget.refresh,
          TextButton(
            onPressed: widget.refresh,
            child: Text(t('activityRetry')),
          ),
        );
      }
      return ValueListenableBuilder(
        valueListenable: PrivacyService.instance.hideAmounts,
        builder: (context, hidden, _) => _emptyAnalysis(
          context,
          widget.refresh,
          Icons.insights_outlined,
          title: widget.onAddStock == null ? 'profitNoData' : 'homeEmptyTitle',
          onAddStock: widget.onAddStock,
          filters: hidden ? null : _periodFilter(),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = PortfolioPanes.fits(context, box);
        List<Widget> pane(List<Widget> list) => [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: list.length,
              itemBuilder: (_, i) => list[i],
              separatorBuilder: (_, _) =>
                  const SizedBox(height: AppLayout.sectionGap),
            ),
          ),
          PortfolioPanes.bottomInset(context),
        ];
        return ValueListenableBuilder(
          valueListenable: PrivacyService.instance.hideAmounts,
          builder: (context, hide, _) => PortfolioPanes(
            onRefresh: widget.refresh,
            showRefreshStatus: widget.refreshing,
            reading:
                live == null &&
                days.isEmpty &&
                (sampling ||
                    historyLoading ||
                    widget.incomeLoading ||
                    widget.scheduleLoading),
            slivers: pane([
              if (showTrend)
                trend(hide, wide)
              else if (historyError || widget.failed)
                TextButton(
                  onPressed: widget.refresh,
                  child: Text(t('activityRetry')),
                )
              else if (widget.input.status.warning case final warning?)
                Text(warning, style: small, textAlign: TextAlign.center),
              metrics(hide),
              if (!wide) allocation(hide, wide),
              monthly(wide),
              if (!wide) ...[heatmap(hide, wide), upcoming()],
            ]),
            details: wide
                ? pane([
                    allocation(hide, wide),
                    heatmap(hide, wide),
                    upcoming(),
                  ])
                : null,
          ),
        );
      },
    );
  }
}

typedef _Cell = ({StockModel stock, double value, double? rate});

class _RingPainter extends CustomPainter {
  final List<double> fractions;
  final List<Color> colors;
  _RingPainter(this.fractions, this.colors);
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .122;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    var start = -math.pi / 2;
    for (final (i, f) in fractions.indexed) {
      final angle = f * 2 * math.pi;
      final gap = fractions.length == 1 ? 0.0 : math.min(.026, angle * .15);
      canvas.drawArc(
        rect,
        start,
        angle - gap,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = colors[i],
      );
      start += angle;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => !listEquals(old.fractions, fractions);
}

class _TrendPainter extends CustomPainter {
  final List<AssetPoint> points;
  final int? focus;
  final Color color;
  _TrendPainter(this.points, this.focus, this.color);
  double x(int index, double width) =>
      5 +
      (width - 10) *
          points[index].date.difference(points.first.date).inSeconds /
          points.last.date.difference(points.first.date).inSeconds;
  int closest(double dx, double width) {
    var index = 0;
    for (var i = 1; i < points.length; i++) {
      if ((x(i, width) - dx).abs() < (x(index, width) - dx).abs()) index = i;
    }
    return index;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final values = points.map((e) => e.value);
    final min = values.reduce(math.min), max = values.reduce(math.max);
    Offset point(int i) => Offset(
      x(i, size.width),
      max == min
          ? size.height / 2
          : TrendLayout.plotTopInset +
                (size.height - TrendLayout.plotTopInset - 6) *
                    (max - points[i].value) /
                    (max - min),
    );
    final path = Path()
      ..addPolygon([for (var i = 0; i < points.length; i++) point(i)], false);
    final fill = Path.from(path)
      ..lineTo(size.width - 5, size.height)
      ..lineTo(5, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .21), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2,
    );
    if (focus case final i?) {
      final dx = x(i, size.width);
      final guide = Paint()
        ..color = color.withValues(alpha: .75)
        ..strokeWidth = 1.2;
      for (double y = 0; y < size.height; y += 6) {
        canvas.drawLine(
          Offset(dx, y),
          Offset(dx, math.min(size.height, y + 3)),
          guide,
        );
      }
    }
    canvas.drawCircle(
      point(focus ?? points.length - 1),
      4,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.focus != focus ||
      old.color != color ||
      !listEquals(old.points, points);
}
