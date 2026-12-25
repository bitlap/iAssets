part of 'analysis_page.dart';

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
    ),
  );

  Future<ForecastResult?> _estimate(int months) async {
    final input = widget.dashboard!;
    final currency = widget.currency;
    final records = _records, terms = _terms;
    final days = input.demo
        ? PortfolioDay.current(
                _balances!.$1,
                _balances!.$2,
                widget.stocks,
                input.cryptoUsd,
              )?.demo() ??
              <PortfolioDay>[]
        : await input.loadHistory();
    final today = forecastDay(DateTime.now());
    final history = <Observation>[];
    final rates = <int, Map<String, double>>{};
    for (final d in days) {
      final day = forecastDay(d.date);
      if (day > today) continue;
      final value = d.total(currency, includeCrypto: input.includeCrypto);
      if (value != null && value.isFinite) {
        history.add((day: day, value: value));
        rates[day] = d.rates;
      }
    }
    if (history.length < 7) return null;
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
    return compute(calculateForecast, (
      history: history,
      flows: flows,
      months: months,
    ));
  }
}

class _ForecastPage extends StatefulWidget {
  final AnalysisPageState owner;
  const _ForecastPage({super.key, required this.owner});
  @override
  State<_ForecastPage> createState() => _ForecastState();
}

class _ForecastState extends State<_ForecastPage> {
  static const terms = [3, 6, 12, 36, 60];
  static const keys = [
    'forecastSmart',
    'forecastStable',
    'forecastRecent',
    'forecastCash',
    'forecastSimulation',
  ];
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
  ][i];
  late Future<ForecastResult?> result = owner._estimate(months);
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
                      minimumSize: const Size(0, 38),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: AppSlidingTabTrack.selectionRadius,
                          color: i == mode
                              ? AppColors.primaryButton
                              : Colors.transparent,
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
                                color: AppSlidingTabTrack.labelColor(
                                  mode.toDouble(),
                                  i,
                                ),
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
              if (n == (test ? back : months)) return;
              change(() {
                if (test) {
                  back = n;
                } else {
                  months = n;
                  result = owner._estimate(n);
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

  Widget models(ForecastResult data, List<Trial> trials) => owner._panel(
    column([
      owner._heading(
        test ? t('forecastError') : t('assetForecast'),
        trailing: Text(
          compare
              ? '${selected.length} / 5'
              : test
              ? 'MAPE'
              : 'Pro',
          style: TextStyles.body13Grey,
        ),
      ),
      for (int i = 0; i < 5; i++)
        Builder(
          builder: (context) {
            final active = compare ? selected.contains(i) : model == i;
            return Semantics(
              selected: active,
              child: AppTapSurface(
                onTap: () {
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
                        color: color(i),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(name(i), style: TextStyles.body13Bold),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: SensitiveText(
                          test ? error(trials, i) : money(data.paths[i].last),
                          fitWidth: true,
                          textAlign: TextAlign.end,
                          style: TextStyles.bodyMedium.copyWith(
                            color: active ? color(i) : AppColors.textPrimary,
                          ),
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
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return owner._loadingContent();
      }
      final data = snapshot.data;
      if (data == null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: columnCompact(
              snapshot.hasError ? t('analysisUnavailable') : t('forecastMin'),
            ),
          ),
        );
      }
      final end = forecastDate(data.dates.first);
      final cutoff = forecastDay(
        DateTime.utc(end.year, end.month - back, end.day),
      );
      final trials = data.trials.where((e) => e.day >= cutoff).toList();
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
              if (test && trials.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(t('profitNoData'), textAlign: TextAlign.center),
                )
              else
                ...graph(data, trials),
              ranges(),
            ]),
          );
          final info = Text(t('forecastNote'), style: TextStyles.body13Grey);
          final basis = owner._panel(
            column([
              owner._heading(
                test ? t('forecastBacktest') : t('forecastActual'),
                trailing: Flexible(
                  child: Text(
                    test
                        ? 'n = ${trials.length}'
                        : money(data.history.last.value),
                    style: TextStyles.body13Bold,
                  ),
                ),
              ),
              Text(
                '${date(data.history.first.day)} – ${date(data.history.last.day)} · ${data.history.length}',
                style: TextStyles.body13Grey,
              ),
              if (test)
                Text(
                  '${t('forecastError')} · MAPE · ${t('profitRange30d')}',
                  style: TextStyles.body13Grey,
                ),
              info,
            ]),
          );
          return PortfolioPanes(
            onRefresh: owner._refreshDashboard,
            slivers: pane([
              controls(),
              if (!wide) chart,
              models(data, trials),
              if (!wide) basis,
            ]),
            details: wide ? pane([chart, basis]) : null,
          );
        },
      );
    },
  );
  Widget columnCompact(String message) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.show_chart, color: AppColors.textSecondary),
      const SizedBox(height: 8),
      Text(message, textAlign: TextAlign.center, style: TextStyles.body13Grey),
      IconButton(
        onPressed: () async {
          await owner._refreshDashboard();
          if (mounted) setState(() => result = owner._estimate(months));
        },
        icon: const Icon(Icons.refresh),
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
            ? [for (final p in trials) p.predictions[i]]
            : [for (final p in history) p.value, ...data.paths[i]],
      if (test) [for (final p in trials) p.actual],
    ];
    final colors = [
      for (final i in ids) color(i),
      if (test) AppColors.textSecondary,
    ];
    final index = focus ?? dates.length - 1;
    final value = lines.first[index];
    final simulation = !test && ids.contains(4);
    final now = history.length;
    final format = DateFormat('yy/MM/dd');
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              !test && index < now ? t('forecastActual') : name(ids.first),
              style: TextStyles.sectionTitle,
            ),
          ),
          Flexible(
            child: Text(date(dates[index]), style: TextStyles.body13Grey),
          ),
        ],
      ),
      SensitiveText(
        money(value),
        style: TextStyles.valueLarge.copyWith(
          color: colors.first,
          fontSize: 28,
        ),
        fitWidth: true,
      ),
      if (!compare && !test)
        Text(
          CurrencyUtil.formatMoney(
            value - data.history.last.value,
            owner.widget.currency,
            showPositiveSign: true,
          ),
          style: TextStyles.body13Bold.copyWith(color: AppColors.textSecondary),
        ),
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
              size: Size(width, width > 500 ? 205 : 152),
              painter: _ForecastPainter(
                xs: [
                  for (int i = 0; i < dates.length; i++)
                    _position(dates, i, now),
                ],
                lines: lines,
                colors: colors,
                start: now,
                selected: focus,
                low: simulation ? data.low : null,
                high: simulation ? data.high : null,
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
            for (final d in [dates.first, dates.last])
              Flexible(
                child: Text(
                  format.format(forecastDate(d)),
                  style: TextStyles.caption,
                ),
              ),
          ],
        ),
      ),
      if (simulation && index >= now)
        Text(
          'P10 – P90   ${money(data.low[index - now])} – ${money(data.high[index - now])}',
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
            ..color = colors[j],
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
