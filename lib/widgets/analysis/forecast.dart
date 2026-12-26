part of 'analysis_page.dart';

typedef _ForecastRead = ({
  ForecastResult? data,
  int count,
  int span,
  int skipped,
});

extension _ForecastData on AnalysisPageState {
  Widget _forecastGate() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(Icons.lock_outline, size: 34, color: AppColors.accent),
            Text(
              '${L10n.t('assetForecast')} · Pro',
              style: TextStyles.headline,
            ),
            for (final k in ['forecastDetail', 'forecastCompareDetail'])
              Text(
                L10n.t(k),
                textAlign: TextAlign.center,
                style: TextStyles.body13Grey,
              ),
            FilledButton(
              onPressed: () => showProPage(context, reason: ProReason.forecast),
              child: Text(L10n.t('proView')),
            ),
          ],
        ),
      ),
    ).withScrollEdges(),
  );

  Future<_ForecastRead> _estimate(int months) async {
    final input = widget.dashboard!;
    final currency = widget.currency;
    final records = _records, terms = _terms;
    final today = forecastDay(DateTime.now());
    final expected = <({int day, double amount, String from, String stream})>[];
    final open = {
      for (final stock in widget.stocks)
        if (stock.shares > 0) 'div:${stock.positionKey}',
    };
    for (final (stock, event) in _unrecorded) {
      final date = event.paymentDate;
      if (date == null ||
          forecastDay(date) <= today ||
          !event.announcementConfirmed ||
          stock.shares <= 0) {
        continue;
      }
      final projection = _projection(stock, event);
      if (projection.needsAmountReview || projection.registerAmount == null) {
        continue;
      }
      final net = projection.net(_shares(stock, event));
      final from = projection.currency;
      if (net != null && from != null && net > 0 && net.isFinite) {
        expected.add((
          day: forecastDay(date),
          amount: net,
          from: from,
          stream: 'div:${stock.positionKey}',
        ));
      }
    }
    final days = input.demo
        ? PortfolioDay.current(
                _balances!.$1,
                _balances!.$2,
                widget.stocks,
                input.cryptoUsd,
              )?.demo() ??
              <PortfolioDay>[]
        : await input.loadHistory();

    final totals = <int, double>{};
    final recorded = <int>{};
    final rates = <int, Map<String, double>>{};
    for (final d in days) {
      final day = forecastDay(d.date);
      if (day > today) continue;
      recorded.add(day);
      final value = d.total(currency, includeCrypto: input.includeCrypto);
      if (value != null && value.isFinite) {
        totals[day] = value;
        rates[day] = d.rates;
      }
    }
    final count = totals.length;
    final latest = count == 0 ? today : totals.keys.reduce(math.max);
    final span = count == 0 ? 0 : latest - totals.keys.reduce(math.min);
    _ForecastRead report(ForecastResult? data) => (
      data: data,
      count: count,
      span: span,
      skipped: recorded.length - count,
    );
    if (count < forecastMinCount || span < forecastMinDays) return report(null);
    final history = [
      for (final e in totals.entries) (day: e.key, value: e.value),
    ];
    final scheduled = <CashEvent>[];
    for (final e in expected) {
      final rate = e.from == currency
          ? 1.0
          : ExchangeRateService.conversionRateFrom(
              rates[latest]!,
              e.from,
              currency,
            );
      if (rate != null) {
        scheduled.add((day: e.day, value: e.amount * rate, stream: e.stream));
      }
    }
    // Deposits already enter the snapshot at principal plus interest.
    // Suppress recurring receipts through the current term's maturity.
    for (final t in terms) {
      if (!t.paid && t.current && forecastDay(t.date) > latest) {
        scheduled.add((
          day: forecastDay(t.date),
          value: 0,
          stream: 'term:${t.deposit.id}',
        ));
      }
    }
    final flows = <CashEvent>[];
    void add(DateTime date, String from, double amount, String stream) {
      final day = forecastDay(date);
      if (day > today) return;
      double? rate = from == currency ? 1 : null;
      for (int i = 0; rate == null && i <= 30; i++) {
        final fx = rates[day - i];
        if (fx != null) {
          rate = ExchangeRateService.conversionRateFrom(fx, from, currency);
        }
      }
      if (rate != null) {
        flows.add((day: day, value: rate * amount, stream: stream));
      }
    }

    for (final (s, r) in records) {
      add(r.date, r.currency, r.afterTaxAmount, 'div:${s.positionKey}');
    }
    for (final t in terms) {
      if (t.paid) {
        add(t.date, t.deposit.currency, t.amount, 'term:${t.deposit.id}');
      }
    }
    if (!input.demo) {
      for (final a in await IcloudStorage.forecastActivity()) {
        if (a.action != 'increase' && a.action != 'decrease') continue;
        final value = double.tryParse(a.movementAmount ?? '');
        final code = a.after?['currency'];
        if (value != null && code is String) {
          add(
            a.time,
            code,
            a.action == 'increase' ? value : -value,
            '${a.action}:${a.assetId}',
          );
        }
      }
    }
    return report(
      await compute(calculateForecast, (
        history: history,
        flows: flows,
        months: months,
        scheduled: scheduled,
        inactive: {
          for (final f in flows)
            if (f.stream.startsWith('div:') && !open.contains(f.stream))
              f.stream,
        },
      )),
    );
  }
}

class _ForecastPage extends StatefulWidget {
  final AnalysisPageState owner;
  final bool waiting, failed;
  final Record revision;
  const _ForecastPage({
    super.key,
    required this.owner,
    required this.waiting,
    required this.failed,
    required this.revision,
  });
  @override
  State<_ForecastPage> createState() => _ForecastState();
}

class _ForecastState extends State<_ForecastPage> {
  static const terms = [3, 6, 12, 36, 60];
  static const keys = forecastKeys;
  // Restrict simultaneous curves to keep the legend readable on phones.
  static const comparisonLimit = 5;
  final selected = <int>{0, 1, 2};
  int model = 0, mode = 0, months = 12, back = 6;
  int? focus;
  bool get test => mode == 2;
  bool get compare => mode == 1;
  AnalysisPageState get owner => widget.owner;
  String t(String k) => L10n.t(k);
  String name(int i) => t(keys[i]);
  String money(double v) => CurrencyUtil.formatMoney(v, owner.widget.currency);
  String period(int n) =>
      n < 12 ? '$n${t('forecastMonths')}' : '${n ~/ 12}${t('forecastYears')}';
  String date(int d) => DateFormat('yyyy/MM/dd').format(forecastDate(d));
  Color color(int i) => [
    AppColors.accent,
    AppColors.isDark ? const Color(0xffbb9aff) : const Color(0xff8050cc),
    AppColors.warningText,
    AppColors.isDark ? const Color(0xff36d4bb) : const Color(0xff008675),
    AppColors.isDark ? const Color(0xffff86be) : const Color(0xffca3374),
    AppColors.isDark ? const Color(0xffa9cc62) : const Color(0xff58770b),
    AppColors.isDark ? const Color(0xffe89c75) : const Color(0xffae4920),
    AppColors.isDark ? const Color(0xff8fd9ff) : const Color(0xff18768b),
    AppColors.isDark ? const Color(0xffee9eff) : const Color(0xff994294),
    AppColors.isDark ? const Color(0xff99adff) : const Color(0xff43499d),
  ][i];
  _ForecastRead? current;
  int generation = 0, requestedMonths = 12;
  bool readFailed = false, computing = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(_ForecastPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revision != widget.revision ||
        oldWidget.waiting != widget.waiting ||
        oldWidget.failed != widget.failed) {
      _reload();
    }
  }

  // Keep the last complete chart, controls and scroll position mounted.
  // A later refresh or a new horizon supersedes any pending calculation.
  void _reload() {
    final token = ++generation;
    computing = false;
    if (widget.failed || widget.waiting) return;
    computing = true;
    final term = requestedMonths;
    owner
        ._estimate(term)
        .then(
          (read) {
            if (!mounted || generation != token) return;
            setState(() {
              computing = false;
              readFailed = false;
              current = read;
              months = term;
              focus = null;
              final data = read.data;
              if (data != null) {
                selected.removeWhere((i) => data.paths[i].isEmpty);
                for (int i = 0; selected.length < 2 && i < keys.length; i++) {
                  if (data.paths[i].isNotEmpty) selected.add(i);
                }
              }
            });
          },
          onError: (Object error, StackTrace stack) {
            if (!mounted || generation != token) return;
            setState(() {
              computing = false;
              requestedMonths = months;
              readFailed = true;
            });
          },
        );
  }

  Widget column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.sectionGap,
    children: children,
  );
  void change(VoidCallback action) {
    appSelectionFeedback();
    setState(() {
      focus = null;
      action();
    });
  }

  Widget controls() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onHorizontalDragUpdate: (_) {},
    child: AppSlidingTabTrack(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < 3; i++)
                Expanded(
                  child: Semantics(
                    selected: i == mode,
                    child: AppTapSurface(
                      onTap: () {
                        if (i != mode) change(() => mode = i);
                      },
                      minimumSize: const Size(
                        0,
                        AppSlidingTabTrack.minSelectionHeight,
                      ),
                      child: AnimatedContainer(
                        duration: AppButtonStyle.duration(context, 180),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: AppSlidingTabTrack.selectionRadius,
                          color: i == mode
                              ? (AppColors.isDark
                                    ? AppColors.surfaceElevated
                                    : Colors.white)
                              : Colors.transparent,
                          boxShadow: i == mode
                              ? const [
                                  BoxShadow(
                                    color: Color(0x20000000),
                                    blurRadius: 4,
                                    offset: Offset(0, 1),
                                  ),
                                ]
                              : null,
                        ),
                        child: Text(
                          t(
                            [
                              'forecastMode',
                              'forecastCompare',
                              'forecastBacktest',
                            ][i],
                          ),
                          textAlign: TextAlign.center,
                          style: AppSlidingTabTrack.labelStyle(context)
                              .copyWith(
                                color: i == mode
                                    ? AppColors.textPrimary
                                    : AppColors.textSecondary,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  Widget ranges() => Row(
    children: [
      for (final n in terms.take(test ? 3 : 5))
        Expanded(
          child: AppTapSurface(
            minimumSize: const Size(0, 36),
            onTap: () {
              if (n == (test ? back : requestedMonths)) return;
              change(() {
                if (test) {
                  back = n;
                } else {
                  requestedMonths = n;
                  _reload();
                }
              });
            },
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: (test ? back : months) == n
                    ? AppColors.accent.withValues(alpha: .13)
                    : null,
              ),
              child: Text(
                period(n),
                textAlign: TextAlign.center,
                style: TextStyles.body13.copyWith(
                  color: (test ? back : months) == n
                      ? AppColors.accent
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
    ],
  );
  Widget label(String text, Color c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.circle, color: c, size: 9),
      const SizedBox(width: 5),
      Flexible(child: Text(text, style: TextStyles.body13Grey)),
    ],
  );
  String error(List<Trial> trials, int i) {
    final e = forecastError(trials, i);
    return e == null ? '—' : '${(e * 100).toStringAsFixed(2)}%';
  }

  String delta(double amount) => CurrencyUtil.formatMoney(
    amount,
    owner.widget.currency,
    showPositiveSign: true,
  );
  String percent(double from, double to) {
    if (from == 0) return '—';
    final pct = (to - from) * 100 / from.abs();
    return '${pct > 0 ? '+' : ''}${pct.toStringAsFixed(2)}%';
  }

  Color changeColor(double v) => v == 0
      ? AppColors.textSecondary
      : v > 0
      ? AppColors.rise
      : AppColors.fall;
  Widget modelMenu() => AppPopupMenuButton<int>(
    constraints: const BoxConstraints(minWidth: 125, maxWidth: 360),
    itemBuilder: (_) => [
      for (int i = 0; i < keys.length; i++)
        PopupMenuItem(
          value: i,
          child: AppMenuSelection(
            selected: model == i,
            child: Text(name(i), style: TextStyles.body13),
          ),
        ),
    ],
    onSelected: (i) {
      if (i != model) change(() => model = i);
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              name(model),
              style: TextStyles.body13Bold.copyWith(color: AppColors.accent),
            ),
          ),
          Icon(Icons.arrow_drop_down, size: 18, color: AppColors.accent),
        ],
      ),
    ),
  );
  Widget metrics(ForecastResult data, List<Trial> trials) {
    final base = data.history.last.value;

    final sorted = selected.toList()
      ..sort((a, b) => data.paths[a].last.compareTo(data.paths[b].last));
    final pairs = test
        ? [
            (t('forecastActual'), money(trials.last.actual)),
            (name(model), money(trials.last.predictions[model]!)),
          ]
        : compare
        ? [
            for (final i in [sorted.first, sorted.last])
              (name(i), money(data.paths[i].last)),
          ]
        : [
            (t('forecastActual'), money(base)),
            (
              t('forecastMonthly'),
              delta((data.paths[model].last - base) / months),
            ),
          ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (final pair in pairs)
            Expanded(
              child: owner._panel(
                column([
                  Text(pair.$1, style: TextStyles.body13Grey),
                  SensitiveText(
                    pair.$2,
                    fitWidth: true,
                    style: TextStyles.valueMedium.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _condition(String title, bool met) => Row(
    children: [
      Expanded(flex: 2, child: Text(title, style: TextStyles.body13Bold)),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          t(met ? 'forecastMet' : 'forecastUnmet'),
          textAlign: TextAlign.end,
          style: TextStyles.body13Bold.copyWith(
            color: met ? AppColors.accent : AppColors.warningText,
          ),
        ),
      ),
    ],
  );

  Widget requirements(_ForecastRead read, List<Trial> trials) {
    final data = read.data;
    final checkingTrials = test && data != null;
    final sampleCount = trials
        .where((trial) => trial.predictions[model] != null)
        .length;
    return column([
      owner._panel(
        column([
          _condition(
            "${t('cryptoOverview')} → ${t('assetTotalAssets')}",
            data != null,
          ),
          Text(t('forecastMin'), style: TextStyles.body13Grey),
          Text(
            t('forecastProgress')
                .replaceAll('{count}', read.count.toString())
                .replaceAll('{days}', read.span.toString())
                .replaceAll('{currency}', owner.widget.currency),
            style: TextStyles.body13Bold,
          ),
          if (read.skipped > 0)
            Text(
              t('forecastSkipped')
                  .replaceAll('{count}', read.skipped.toString()),
              style: TextStyles.body13Grey,
            ),
        ]),
      ),
      owner._panel(
        column([
          for (int i = 0; i < keys.length; i++) ...[
            if (i > 0) const AppDivider(height: 1),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                _condition(
                  name(i),
                  checkingTrials
                      ? trials.any((t) => t.predictions[i] != null)
                      : data?.paths[i].isNotEmpty ?? false,
                ),
                Text(t('${keys[i]}Hint'), style: TextStyles.body13Grey),
                if (i == cashModel || i == compoundModel || i == seasonalModel)
                  Text(t('${keys[i]}Min'), style: TextStyles.body13Grey),
              ],
            ),
          ],
        ]),
      ),
      owner._panel(
        column([
          _condition(
            "${t('forecastBacktest')} · ${period(back)}",
            sampleCount > 0,
          ),
          if (data != null)
            Text(
              '${name(model)} · n = $sampleCount',
              style: TextStyles.body13Bold,
            ),
          Text(t('forecastTestMin'), style: TextStyles.body13Grey),
        ]),
      ),
    ]);
  }

  Future<void> _help(_ForecastRead read, List<Trial> trials) =>
      showAppBottomSheet<void>(
        context: context,
        builder: (context) => AppFormSheet(
          title: t(test ? 'forecastBacktest' : 'assetForecast'),
          onClose: () => Navigator.pop(context),
          child: AppSheetBody(child: requirements(read, trials)),
        ),
      );

  Widget models(_ForecastRead read, List<Trial> trials) {
    final data = read.data!;
    return owner._panel(
      column([
        owner._heading(
          test ? t('forecastError') : t('assetForecast'),
          trailing: AppTapSurface(
            key: const ValueKey('forecastModelHelp'),
            onTap: () => _help(read, trials),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                if (compare || test)
                  Text(
                    compare ? '${selected.length} / $comparisonLimit' : 'MAPE',
                    style: TextStyles.body13Grey,
                  ),
                Icon(
                  Icons.info_outline,
                  size: 20,
                  color: AppColors.accent,
                  semanticLabel: t('assetForecast'),
                ),
              ],
            ),
          ),
        ),
        for (int i = 0; i < keys.length; i++)
          Builder(
            builder: (context) {
              final missing = test
                  ? !trials.any((t) => t.predictions[i] != null)
                  : data.paths[i].isEmpty;
              final active = compare ? selected.contains(i) : model == i;
              final blocked =
                  compare &&
                  (missing || !active && selected.length >= comparisonLimit);
              return Semantics(
                selected: active,
                child: AppTapSurface(
                  onTap: blocked
                      ? null
                      : () {
                          if (compare && active && selected.length <= 2 ||
                              !compare && active) {
                            return;
                          }
                          change(() {
                            if (compare) {
                              if (active) {
                                selected.remove(i);
                              } else {
                                selected.add(i);
                              }
                            } else {
                              model = i;
                            }
                          });
                        },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 8,
                    ),
                    decoration: BoxDecoration(
                      color: active ? color(i).withValues(alpha: .09) : null,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          active ? Icons.check_circle : Icons.circle_outlined,
                          color: blocked ? AppColors.textSecondary : color(i),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 4,
                            children: [
                              Text(name(i), style: TextStyles.body13Bold),
                              Text(
                                t('${keys[i]}Use'),
                                style: TextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 4,
                            children: [
                              if (missing)
                                Text(
                                  test
                                      ? t('forecastBacktestMissing')
                                      : t(
                                          i == cashModel
                                              ? 'forecastCashMissing'
                                              : 'forecastUnmet',
                                        ),
                                  textAlign: TextAlign.end,
                                  style: TextStyles.body13Grey,
                                )
                              else
                                SensitiveText(
                                  test
                                      ? error(trials, i)
                                      : money(data.paths[i].last),
                                  fitWidth: true,
                                  textAlign: TextAlign.end,
                                  style: TextStyles.bodyMedium.copyWith(
                                    color: active
                                        ? color(i)
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              if (!test && !missing)
                                Text(
                                  percent(
                                    data.history.last.value,
                                    data.paths[i].last,
                                  ),
                                  textAlign: TextAlign.end,
                                  style: TextStyles.caption,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final read = current;
    final data = read?.data;
    final failed = widget.failed || readFailed;
    if (data == null && failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: columnCompact(t('analysisUnavailable')),
        ),
      );
    }
    if (read == null) return owner._loadingContent();
    if (data == null) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 110),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 550),
            child: column([
              columnCompact(t('forecastUnavailable')),
              requirements(read, const []),
            ]),
          ),
        ),
      ).withScrollEdges();
    }
    final end = forecastDate(data.dates.first);
    final lastDay = DateTime.utc(end.year, end.month - back + 1, 0);
    final cutoff = forecastDay(
      DateTime.utc(lastDay.year, lastDay.month, math.min(end.day, lastDay.day)),
    );
    final trials = data.trials.where((e) => e.day >= cutoff).toList();
    final visibleTrials = trials
        .where((t) => t.predictions[model] != null)
        .toList();
    final missing = test
        ? visibleTrials.isEmpty
        : !compare && data.paths[model].isEmpty;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = PortfolioPanes.fits(context, box);
        List<Widget> pane(List<Widget> items) => [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(child: column(items)),
          ),
          PortfolioPanes.bottomInset(context),
        ];
        final chart = owner._panel(
          column([
            if (missing)
              Padding(
                padding: const EdgeInsets.all(16),
                child: column([
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: modelMenu(),
                  ),
                  Text(
                    test
                        ? t('forecastBacktestMissing')
                        : t(
                            model == cashModel
                                ? 'forecastCashMissing'
                                : 'forecastUnavailable',
                          ),
                    textAlign: TextAlign.center,
                    style: TextStyles.body13Bold,
                  ),
                  if (test)
                    Text(
                      t('forecastTestMin'),
                      textAlign: TextAlign.center,
                      style: TextStyles.body13Grey,
                    ),
                  if (model == cashModel ||
                      model == compoundModel ||
                      model == seasonalModel)
                    Text(
                      t('${keys[model]}Min'),
                      textAlign: TextAlign.center,
                      style: TextStyles.body13Grey,
                    ),
                ]),
              )
            else
              ...graph(data, visibleTrials),
            ranges(),
          ]),
        );
        final info = Text(t('forecastNote'), style: TextStyles.body13Grey);
        final basis = owner._panel(
          column([
            if (test)
              owner._heading(
                t('forecastBacktest'),
                trailing: Flexible(
                  child: Text(
                    'n = ${visibleTrials.length}',
                    style: TextStyles.body13Bold,
                  ),
                ),
              ),
            AppTapSurface(
              key: const ValueKey('forecastRequirements'),
              onTap: () => _help(read, trials),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${date(data.history.first.day)} – ${date(data.history.last.day)} · ${data.history.length}',
                      style: TextStyles.body13Grey,
                    ),
                  ),
                  Icon(Icons.info_outline, size: 18, color: AppColors.accent),
                ],
              ),
            ),
            if (test)
              Text(
                '${t('forecastError')} · MAPE · ${t('profitRange30d')}',
                style: TextStyles.body13Grey,
              ),
            if (failed)
              Text(t('analysisUnavailable'), style: TextStyles.body13Grey),
            info,
          ]),
        );
        final summary = column([
          chart,
          if (!missing) metrics(data, visibleTrials),
        ]);
        return PortfolioPanes(
          onRefresh: owner._refreshDashboard,
          slivers: pane([
            controls(),
            if (!wide) summary,
            models(read, trials),
            if (!wide) basis,
          ]),
          details: wide ? pane([summary, basis]) : null,
        );
      },
    );
  }

  Widget columnCompact(String message) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.show_chart, color: AppColors.textSecondary),
      const SizedBox(height: 8),
      Text(message, textAlign: TextAlign.center, style: TextStyles.body13Grey),
      IconButton(
        key: const ValueKey('forecastRefresh'),
        onPressed: widget.waiting || computing ? null : owner._refreshDashboard,
        // Local recalculations can follow several independent data updates.
        // Only show progress for the user-initiated dashboard refresh.
        icon: owner._dashboardRefreshing
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.refresh, color: AppColors.accent),
      ),
    ],
  );
  List<Widget> graph(ForecastResult data, List<Trial> trials) {
    final ids = compare ? (selected.toList()..sort()) : [model];
    final history = test
        ? <Observation>[]
        : data.history
              .where(
                (p) =>
                    p.day >= data.dates.first - 90 && p.day < data.dates.first,
              )
              .toList();
    final dates = test
        ? [for (final p in trials) p.day]
        : [for (final p in history) p.day, ...data.dates];
    final lines = <List<double>>[
      for (final i in ids)
        test
            ? [for (final p in trials) p.predictions[i]!]
            : [for (final p in history) p.value, ...data.paths[i]],
      if (test) [for (final p in trials) p.actual],
    ];
    final colors = [
      for (final i in ids) color(i),
      if (test) AppColors.textSecondary,
    ];
    final index = focus ?? dates.length - 1;
    final value = lines.first[index];
    final simulation =
        !test &&
        (compare
            ? ids.contains(simulationModel)
            : model <= simulationModel && model != cashModel);
    final base = data.history.last.value;
    final diff = value - base;
    List<double> band(List<double> values) => [
      for (int i = 0; i < values.length; i++)
        values[i] +
            (compare
                ? 0
                : data.paths[model][i] - data.paths[simulationModel][i]),
    ];
    final low = simulation ? band(data.low) : null,
        high = simulation ? band(data.high) : null;
    final now = history.length;
    final format = DateFormat('yy/MM/dd');
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              focus != null
                  ? date(dates[index])
                  : test
                  ? t('forecastBacktest')
                  : compare
                  ? t('forecastCompare')
                  : '${period(months)} · ${t('assetTotalAssets')}',
              style: TextStyles.sectionTitle,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: compare
                ? Text(date(dates[index]), style: TextStyles.body13Grey)
                : modelMenu(),
          ),
        ],
      ),
      if (!compare && !test) ...[
        SensitiveText(
          money(value),
          style: TextStyles.valueLarge.copyWith(
            color: AppColors.textPrimary,
            fontSize: 28,
          ),
          fitWidth: true,
        ),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            Text(
              delta(diff),
              style: TextStyles.body13Bold.copyWith(color: changeColor(diff)),
            ),
            Text(
              percent(base, value),
              style: TextStyles.body13.copyWith(color: changeColor(diff)),
            ),
          ],
        ),
      ],
      if (compare || test)
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (int i = 0; i < lines.length; i++)
              label(
                '${i == ids.length ? t('forecastActual') : name(ids[i])}  ${money(lines[i][index])}',
                colors[i],
              ),
          ],
        ),
      LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          void pick(Offset offset) {
            final x = (offset.dx / width).clamp(0.0, 1.0);
            int best = 0;
            for (int i = 1; i < dates.length; i++) {
              if ((_position(dates, i, now) - x).abs() <
                  (_position(dates, best, now) - x).abs()) {
                best = i;
              }
            }
            setState(() => focus = best);
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) {
              if (focus != null) {
                setState(() => focus = null);
              } else {
                pick(e.localPosition);
              }
            },
            onHorizontalDragStart: (e) => pick(e.localPosition),
            onHorizontalDragUpdate: (e) => pick(e.localPosition),
            child: CustomPaint(
              size: Size(width, width > 500 ? 188 : 132),
              painter: _ForecastPainter(
                xs: [
                  for (int i = 0; i < dates.length; i++)
                    _position(dates, i, now),
                ],
                lines: lines,
                colors: colors,
                start: now,
                selected: focus,
                low: low,
                high: high,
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
            for (final d in [dates.first, if (dates.length > 1) dates.last])
              Flexible(
                child: Text(
                  format.format(forecastDate(d)),
                  style: TextStyles.caption,
                ),
              ),
          ],
        ),
      ),
      if (!test)
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            label(t('forecastActual'), AppColors.textSecondary),
            label(t('forecastMode'), colors.first),
            if (simulation)
              label('P10–P90', colors.last.withValues(alpha: .65)),
          ],
        ),
      if (simulation && focus != null && index >= now)
        Text(
          '${money(low![index - now])} – ${money(high![index - now])}',
          style: TextStyles.body13Grey,
        ),
    ];
  }

  double _position(List<int> dates, int i, int start) {
    if (dates.length == 1) return .5;
    if (start == 0) {
      return (dates[i] - dates.first) / (dates.last - dates.first);
    }
    if (i < start) {
      return .32 * (dates[i] - dates.first) / (dates[start] - dates.first);
    }
    return .32 + .68 * (dates[i] - dates[start]) / (dates.last - dates[start]);
  }
}

class _ForecastPainter extends CustomPainter {
  final List<double> xs;
  final List<List<double>> lines;
  final List<Color> colors;
  final int start;
  final int? selected;
  final List<double>? low, high;
  _ForecastPainter({
    required this.xs,
    required this.lines,
    required this.colors,
    required this.start,
    required this.selected,
    this.low,
    this.high,
  });
  @override
  void paint(Canvas canvas, Size size) {
    final values = [...lines.expand((e) => e), ...?low, ...?high];
    final min = values.reduce(math.min), max = values.reduce(math.max);
    Offset point(int i, double v) => Offset(
      4 + xs[i] * (size.width - 8),
      max == min
          ? size.height / 2
          : 6 + (max - v) / (max - min) * (size.height - 12),
    );
    final grid = Paint()
      ..color = AppColors.border
      ..strokeWidth = AppBorders.width;
    for (int i = 0; i < 4; i++) {
      final y = 6 + (size.height - 12) * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (low != null) {
      final band = Path()
        ..addPolygon([
          for (int i = 0; i < low!.length; i++) point(i + start, low![i]),
          for (int i = high!.length - 1; i >= 0; i--)
            point(i + start, high![i]),
        ], true);
      canvas.drawPath(
        band,
        Paint()..color = colors.last.withValues(alpha: .14),
      );
    }
    for (int j = lines.length - 1; j >= 0; j--) {
      final line = lines[j];
      final pts = [for (int i = 0; i < line.length; i++) point(i, line[i])];
      if (start > 0 && j == 0) {
        final h = pts.sublist(0, start + 1);
        final shape = Path()
          ..addPolygon([
            ...h,
            Offset(h.last.dx, size.height),
            Offset(h.first.dx, size.height),
          ], true);
        canvas.drawPath(
          shape,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colors[j].withValues(alpha: .25),
                colors[j].withValues(alpha: .015),
              ],
            ).createShader(Offset.zero & size),
        );
        canvas.drawPath(
          Path()..addPolygon(h, false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 1.8
            ..color = AppColors.textSecondary,
        );
        canvas.drawLine(
          Offset(h.last.dx, 0),
          Offset(h.last.dx, size.height),
          grid,
        );
      }
      final path = Path()..addPolygon(pts.sublist(start), false);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = colors[j];
      if (start == 0) {
        canvas.drawPath(path, paint);
      } else {
        for (final m in path.computeMetrics()) {
          for (double p = 0; p < m.length; p += 10) {
            canvas.drawPath(m.extractPath(p, p + 5), paint);
          }
        }
      }
      final mark = pts[selected ?? pts.length - 1];
      if (selected != null) {
        canvas.drawLine(Offset(mark.dx, 0), Offset(mark.dx, size.height), grid);
      }
      canvas.drawCircle(mark, 3.5, Paint()..color = colors[j]);
    }
  }

  @override
  bool shouldRepaint(_ForecastPainter old) => true;
}
