import 'stock_trading_hours.dart';
import '../../services/closed_profit.dart';
import '../../utils/trading_day_util.dart';
import '../../services/serde/stock_snapshot.dart';
import 'profit_backfill_sheet.dart';
import 'chart_period.dart';
import 'app_popup_menu.dart';

import 'dart:async';

import '../../services/icloud_storage.dart';
import '../../services/profit_history_fx.dart';
import '../../services/serde/reliable_profit_store.dart';
import 'demo_scope.dart';
import '../../utils/date_time_util.dart';
import '../../services/asset_history.dart';
import '../../l10n/l10n.dart';

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_menu_layout.dart';
import 'dialog_utils.dart';
import '../../config/app_config.dart';
import '../../services/stock_data_manager.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/profit_util.dart';
import 'app_ui.dart';

// The painter reserves space above the highest tick.
const _plotInsets = EdgeInsets.fromLTRB(44, 0, 8, 20);

class ProfitChartWidget extends StatefulWidget {
  final bool wide;
  final StockSnapshot? ledger;

  final TodayProfitSeries? todaySeries;
  final VoidCallback? onResetToday;
  final ValueChanged<ProfitSnapshot>? onRemovePoint;
  final double totalProfit;
  final bool includeDividends;
  final String targetCurrency;

  const ProfitChartWidget({
    super.key,
    this.wide = false,
    this.ledger,
    this.todaySeries,
    this.onResetToday,
    this.onRemovePoint,
    required this.totalProfit,
    this.includeDividends = false,
    required this.targetCurrency,
  });

  @override
  State<ProfitChartWidget> createState() => _ProfitChartWidgetState();
}

class _ProfitChartWidgetState extends State<ProfitChartWidget>
    with WidgetsBindingObserver {
  late final _demo = DemoScope.read(context);
  bool _isExpanded = false;
  bool _cumulative = false;
  bool _incomplete = false;
  ChartPeriod _selectedRange = ChartPeriod.today;
  int? _selectedIndex;
  Timer? _selectionHintTimer;
  List<ProfitSnapshot> _snapshots = [];
  final _flatPoints = <DateTime>{};
  List<ProfitSnapshot> _dailySnapshots = [];
  List<ProfitSnapshot> _intradaySnapshots = [];
  bool _intradayLoading = true, _dailyLoading = true;
  bool _intradayFailed = false, _dailyFailed = false;

  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
    WidgetsBinding.instance.addObserver(this);
    IcloudStorage.closeBackfillRevision.addListener(_backfillChanged);
    IcloudStorage.dataRevision.addListener(_backfillChanged);
  }

  void _backfillChanged() {
    if (_demo == null && _isExpanded) _loadSnapshots();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _backfillChanged();
  }

  @override
  void dispose() {
    _selectionHintTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    IcloudStorage.closeBackfillRevision.removeListener(_backfillChanged);
    IcloudStorage.dataRevision.removeListener(_backfillChanged);
    super.dispose();
  }

  void _clearSelectionHint() {
    _selectionHintTimer?.cancel();
    _selectionHintTimer = null;
  }

  void _showSelectionHint() {
    if (!mounted ||
        !_isExpanded ||
        _selectedRange != ChartPeriod.today ||
        _selectedIndex != null ||
        _snapshots.isEmpty) {
      return;
    }
    setState(() {
      _selectionHintTimer?.cancel();
      _selectionHintTimer = Timer(const Duration(milliseconds: 2400), () {
        setState(_clearSelectionHint);
      });
    });
  }

  @override
  void didUpdateWidget(covariant ProfitChartWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedRange != ChartPeriod.today &&
        (widget.includeDividends != oldWidget.includeDividends ||
            widget.ledger != oldWidget.ledger)) {
      _selectedIndex = null;
      _applyRange();
    }
    if (widget.todaySeries != oldWidget.todaySeries ||
        widget.totalProfit != oldWidget.totalProfit ||
        widget.targetCurrency != oldWidget.targetCurrency) {
      if (_selectedRange == ChartPeriod.today ||
          widget.targetCurrency != oldWidget.targetCurrency) {
        _selectedIndex = null;
        _clearSelectionHint();
      }
      if (widget.targetCurrency != oldWidget.targetCurrency) {
        _intradaySnapshots = [];
        _dailySnapshots = [];
        _snapshots = [];
      }
      _loadSnapshots(
        reloadDaily: widget.targetCurrency != oldWidget.targetCurrency,
      );
    }
  }

  Future<void> _loadSnapshots({bool reloadDaily = true}) async {
    final generation = ++_generation;
    _intradayLoading = true;
    _intradayFailed = false;
    final readDaily = _isExpanded && (reloadDaily || _dailyLoading);
    if (readDaily) {
      _dailyLoading = true;
      _dailyFailed = false;
    }
    await Future.wait([
      _readSnapshots(generation).catchError((Object error) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _intradayLoading = false;
          _intradayFailed = true;
        });
      }),
      if (readDaily)
        _readDailySnapshots(generation).catchError((Object error) {
          if (!mounted || generation != _generation) return;
          setState(() {
            _dailyLoading = false;
            _dailyFailed = true;
          });
        }),
    ]);
  }

  Future<void> _readSnapshots(int generation) async {
    final currency = widget.targetCurrency;
    final demo = _demo;
    final series =
        widget.todaySeries ??
        (demo == null
            ? await IcloudStorage.loadLocalTodayProfit()
            : (
                day: localPortfolioDay(demo.now),
                baseline: demo.todayBaseline,
                latest: null,
                points: await demo.loadIntradayProfitHistory(),
              ));
    if (!mounted || generation != _generation) return;
    final base = series.baseline;
    final day = localPortfolioDay(demo?.now ?? DateTime.now());
    final intraday =
        base == null ||
            (widget.todaySeries == null &&
                series.latest?.session == null &&
                series.day != day)
        ? <ProfitSnapshot>[]
        : await convertProfitHistory(
            series.points,
            currency,
            baseline: base,
            now: demo?.now ?? DateTime.now(),
            readDays: demo?.portfolioDays ?? IcloudStorage.portfolioDays,
          );
    if (!mounted || generation != _generation) return;
    setState(() {
      _intradaySnapshots = intraday;
      _intradayLoading = false;
      _applyRange();
    });
  }

  Future<void> _readDailySnapshots(int generation) async {
    final demo = _demo;
    final currency = widget.targetCurrency;
    final daily =
        await (demo?.loadDailyProfitHistory ??
            StockDataManager.loadDailyProfitHistory)(targetCurrency: currency);
    if (!mounted || generation != _generation) return;
    setState(() {
      _dailySnapshots = daily;
      _dailyLoading = false;
      _applyRange();
    });
  }

  void _applyRange() {
    _incomplete = false;
    _flatPoints.clear();
    if (_selectedRange == ChartPeriod.today) {
      // The card and intraday curve share the same valuation baseline.
      _snapshots = List.of(_intradaySnapshots);
    } else {
      final now = _demo?.now ?? DateTime.now();
      final since = _selectedRange.start(now);
      final closed = _cumulative && widget.ledger != null
          ? ClosedProfitTimeline(widget.ledger!, widget.targetCurrency)
          : null;
      double value(ProfitSnapshot point) {
        final result =
            closed?.dailyValue(point, widget.includeDividends) ??
            point.holdingAmount(widget.includeDividends);
        if (!result.isFinite) _incomplete = true;
        return result;
      }

      _snapshots = [
        for (final point in _dailySnapshots)
          if (since == null || !point.time.isBefore(since))
            ProfitSnapshot(
              time: point.time,
              totalProfit: value(point),
              closingRates: point.closingRates,
              marketCloseCutoff: point.marketCloseCutoff,
            ),
      ];
      if (closed != null) {
        final occupied = _snapshots
            .map((p) => TradingDayUtil.tradingDayKey(p.time))
            .toSet();
        for (final at in closed.bySession.flatBoundaries(
          since,
          now,
          widget.includeDividends,
        )) {
          if (!occupied.add(TradingDayUtil.tradingDayKey(at))) continue;
          final extra = closed.bySession.amount(at, widget.includeDividends);
          if (!extra.isFinite) _incomplete = true;
          _flatPoints.add(at);
          _snapshots.add(ProfitSnapshot(time: at, totalProfit: extra));
        }
      }
    }
    _snapshots.sort((a, b) => a.time.compareTo(b.time));
  }

  void _toggleExpanded() {
    setState(() {
      _isExpanded = !_isExpanded;
      _selectedIndex = null;
      _clearSelectionHint();
    });
    if (_isExpanded) _loadSnapshots();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!_isExpanded)
          KeyedSubtree(
            key: const ValueKey('profit-preview'),
            child: _buildMiniChart(),
          ),
        if (_isExpanded) ...[
          Stack(
            key: const ValueKey('profit-expanded-chart'),
            children: [
              _buildChart(),
              if (_selectionHintTimer != null)
                Positioned.fill(
                  left: 8,
                  right: 8,
                  top: 8,
                  bottom: 11,
                  child: IgnorePointer(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: _buildSelectionHint(),
                    ),
                  ),
                ),
            ],
          ),
          if (_snapshots.any((s) => !s.totalProfit.isFinite) &&
              _snapshots.any((s) => s.totalProfit.isFinite))
            if (_incomplete)
              Text(L10n.t('profitIncomplete'), style: TextStyles.caption)
            else
              const TrendEmpty(missingRates: true),
          const SizedBox(height: TrendLayout.periodGap),
          ChartPeriodSelector(
            includeToday: true,
            selected: _selectedRange,
            onChanged: (range) => setState(() {
              _selectedRange = range;
              _selectedIndex = null;
              _clearSelectionHint();
              _applyRange();
            }),
          ),
        ],
        // The collapsed footer stays compact.
        const SizedBox(height: TrendLayout.toggleGap),
        _buildFooter(),
      ],
    );
  }

  Widget _modePicker() {
    final labels = [StockConfig.assetTotalProfit, L10n.t('profitCumulative')];
    final style = TextStyles.caption.copyWith(color: AppColors.accent);
    return AppPopupMenuButton<bool>(
      key: const ValueKey('profit-mode'),
      tooltip: StockConfig.profitChartTitle,
      constraints: appTextMenuConstraints(
        context,
        labels,
        TextStyles.bodyRegular,
      ),
      itemBuilder: (_) => [
        for (final mode in [false, true])
          PopupMenuItem(
            value: mode,
            child: Text(
              labels[mode ? 1 : 0],
              style: TextStyles.bodyRegular.copyWith(
                color: mode == _cumulative
                    ? AppColors.accent
                    : AppColors.textPrimary,
              ),
            ),
          ),
      ],
      onSelected: (mode) => setState(() {
        _cumulative = mode;
        _selectedIndex = null;
        _applyRange();
      }),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                labels[_cumulative ? 1 : 0],
                style: style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Icons.arrow_drop_down, color: AppColors.accent, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionHint() {
    final color = AppColors.hintForeground;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: AppColors.hintSurface,
        borderRadius: BorderRadius.circular(18),
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.touch_app_outlined, size: 17, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  L10n.t('profitSelectPointHint'),
                  textAlign: TextAlign.center,
                  style: TextStyles.body13.copyWith(
                    height: 1.25,
                    fontWeight: FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    final height = _isExpanded ? 44.0 : 28.0;
    final toggle = Semantics(
      expanded: _isExpanded,
      label:
          '${_isExpanded ? StockConfig.profitCollapse : StockConfig.profitExpand} ${StockConfig.profitChartTitle}',
      child: SizedBox(
        width: double.infinity,
        child: TextButton(
          onPressed: _toggleExpanded,
          style: TextButton.styleFrom(
            minimumSize: Size(44, height),
            fixedSize: Size.fromHeight(height),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
            splashFactory: NoSplash.splashFactory,
            enableFeedback: false,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: SizedBox(
            height: height,
            child: Icon(
              _isExpanded ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
    if (!_isExpanded) return toggle;
    final hasCorrections =
        _selectedRange == ChartPeriod.today &&
        (widget.onResetToday != null ||
            (_snapshots.isNotEmpty && widget.onRemovePoint != null));
    final help = SizedBox(
      width: 48,
      height: height,
      child: IconButton(
        key: const ValueKey('profit-chart-help'),
        tooltip: StockConfig.profitChartTitle,
        padding: EdgeInsets.zero,
        icon: Icon(
          Icons.help_outline,
          size: 18,
          color: AppColors.textSecondary,
        ),
        onPressed: () => showHelpDialog(
          context,
          title: StockConfig.profitChartTitle,
          pinClose: _selectedRange == ChartPeriod.today,
          icon: Icons.show_chart_rounded,
          iconColor: AppColors.accent,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_selectedRange == ChartPeriod.today) ...[
                Text(
                  StockConfig.sessionHelp(widget.ledger?.stocks ?? const []),
                  style: TextStyles.body13.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                StockTradingHours(widget.ledger?.stocks ?? const []),
              ] else
                Text(
                  [
                    L10n.t('profitChartSourceHelp'),
                    L10n.t('profitChartCarryHelp'),
                    if (widget.targetCurrency != AppConfig.defaultCurrency)
                      L10n.t('profitChartRateHelp'),
                    if (_demo == null)
                      L10n.t('profitChartBackfillHelp')
                          .replaceAll('{action}', L10n.t('backfillTitle')),
                  ].join('\n'),
                  style: TextStyles.body13.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final style = DefaultTextStyle.of(context).style
        .merge(TextStyles.bodyRegular);
    final labels = [
      if (_demo == null) L10n.t('backfillTitle'),
      if (hasCorrections &&
          widget.onRemovePoint != null &&
          _snapshots.isNotEmpty)
        L10n.t('profitRemovePoint'),
      if (hasCorrections && widget.onResetToday != null)
        L10n.t('profitResetToday'),
    ];
    return Stack(
      children: [
        toggle,
        PositionedDirectional(start: 0, child: help),
        if (_selectedRange != ChartPeriod.today)
          PositionedDirectional(
            start: 44,
            end: 44,
            top: 0,
            bottom: 0,
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _modePicker(),
                  ),
                ),
                const SizedBox(width: 36),
                const Spacer(),
              ],
            ),
          ),
        if (labels.isNotEmpty)
          PositionedDirectional(
            end: 0,
            width: 48,
            height: height,
            child: AppPopupMenuButton<VoidCallback>(
              key: const ValueKey('profit-corrections'),
              tooltip:
                  '${StockConfig.profitChartTitle} · ${L10n.t('opMoreActions')}',
              menuPadding: const EdgeInsets.symmetric(vertical: 4),
              constraints: appTextMenuConstraints(context, labels, style),
              onOpened: () {
                if (_selectionHintTimer != null) setState(_clearSelectionHint);
              },
              onSelected: (action) => action(),
              itemBuilder: (_) => _correctionItems(style),
              child: Center(
                child: Icon(
                  Icons.more_horiz,
                  size: 22,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<PopupMenuEntry<VoidCallback>> _correctionItems(TextStyle style) {
    // Capture the selected USD sample when the menu opens. A refresh can
    // change the selected index while the menu is still visible.
    final point = _selectedPoint;
    final today = _selectedRange == ChartPeriod.today;
    final remove = today ? widget.onRemovePoint : null;
    final reset = today ? widget.onResetToday : null;
    final series = widget.todaySeries;
    bool stillCurrent() =>
        mounted &&
        widget.todaySeries?.day == series?.day &&
        widget.todaySeries?.baseline == series?.baseline;
    PopupMenuItem<VoidCallback> item(
      String label,
      TextStyle textStyle,
      VoidCallback action, {
      String? hint,
    }) => PopupMenuItem<VoidCallback>(
      value: action,
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Semantics(
        hint: hint,
        child: Center(
          child: Text(label, textAlign: TextAlign.center, style: textStyle),
        ),
      ),
    );
    return [
      if (_demo == null)
        item(L10n.t('backfillTitle'), style, () {
          if (mounted) showProfitBackfillSheet(context);
        }),
      if (remove != null && _snapshots.isNotEmpty)
        item(
          L10n.t('profitRemovePoint'),
          style.copyWith(
            color: point == null ? AppColors.menuActionMuted : AppColors.danger,
          ),
          () {
            if (!stillCurrent()) return;
            if (point == null) {
              _showSelectionHint();
            } else {
              remove(point);
            }
          },
          hint: point == null ? L10n.t('profitSelectPointHint') : null,
        ),
      if (reset != null)
        item(L10n.t('profitResetToday'), style, () {
          if (stillCurrent()) reset();
        }),
    ];
  }

  Widget _buildMiniChart() {
    final data = _intradaySnapshots
        .where((snapshot) => snapshot.totalProfit.isFinite)
        .toList();
    if (data.length < 2) {
      if (_intradayLoading) return const SizedBox(height: 32);
      if (_intradayFailed && data.isEmpty) return _unavailable();
      return TrendEmpty(
        intraday: true,
        missingRates: data.length < _intradaySnapshots.length,
      );
    }
    final flat = data.every(
      (point) => point.totalProfit == data.first.totalProfit,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: flat ? 20 : 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: CustomPaint(
          size: Size.infinite,
          painter: _MiniChartPainter(
            data: data.map((s) => s.totalProfit).toList(),
            isPositive: data.last.totalProfit >= 0,
            color: ProfitUtil.colorOf(data.last.totalProfit),
          ),
        ),
      ),
    );
  }

  ProfitSnapshot? get _selectedPoint {
    final index = _selectedIndex;
    if (index == null || _selectedRange != ChartPeriod.today) return null;
    final displayed = _snapshots
        .where((s) => s.totalProfit.isFinite)
        .elementAtOrNull(index);
    if (displayed == null) return null;
    return widget.todaySeries?.points
        .where((p) => p.time.isAtSameMomentAs(displayed.time))
        .firstOrNull;
  }

  Widget _unavailable() => Center(
    child: Text(L10n.t('analysisUnavailable'), style: TextStyles.caption),
  );

  Widget _buildChart() {
    final chartHeight =
        TrendLayout.plotHeight(widget.wide) + _plotInsets.vertical;
    final data = _snapshots
        .where((snapshot) => snapshot.totalProfit.isFinite)
        .toList();
    if (data.isEmpty) {
      final today = _selectedRange == ChartPeriod.today;
      if (today ? _intradayLoading : _dailyLoading) {
        return SizedBox(height: chartHeight);
      }
      final hint = _incomplete
          ? Text(L10n.t('profitIncomplete'), style: TextStyles.caption)
          : (today ? _intradayFailed : _dailyFailed)
          ? _unavailable()
          : TrendEmpty(intraday: today, missingRates: _snapshots.isNotEmpty);
      // Keep period controls stationary when another range has a plot.
      if (_intradaySnapshots.any((s) => s.totalProfit.isFinite) ||
          _dailySnapshots.any((s) => s.totalProfit.isFinite)) {
        return SizedBox(
          height: chartHeight,
          child: Center(
            child: SingleChildScrollView(primary: false, child: hint),
          ),
        );
      }
      return hint;
    }

    return SizedBox(
      height: chartHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: _plotInsets,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final selected = _selectedIndex;
                  final point = selected != null && selected < data.length
                      ? data[selected]
                      : null;
                  final label = point == null ? null : _pointLabel(point);
                  return Semantics(
                    label: label,
                    child: GestureDetector(
                      onTapDown: (details) => _onTapDownAt(
                        details.localPosition.dx,
                        constraints,
                        data,
                      ),
                      onHorizontalDragUpdate: (details) => _onTapDownAt(
                        details.localPosition.dx,
                        constraints,
                        data,
                      ),
                      child: CustomPaint(
                        key: const ValueKey('profit-plot'),
                        size: Size(constraints.maxWidth, constraints.maxHeight),
                        painter: _ProfitChartPainter(
                          snapshots: data,
                          isPositive: data.last.totalProfit >= 0,
                          color: ProfitUtil.colorOf(data.last.totalProfit),
                          selectedIndex:
                              _selectedIndex != null &&
                                  _selectedIndex! < data.length
                              ? _selectedIndex
                              : null,
                          selectedLabel: label,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: _plotInsets.left,
              right: _plotInsets.right,
              bottom: 0,
              height: _plotInsets.bottom,
              child: _buildEndpointLabels(data),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEndpointLabels(List<ProfitSnapshot> data) {
    Widget label(ProfitSnapshot point, Alignment alignment) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(
        _selectedRange == ChartPeriod.today
            ? AppDateTime.timestamp(point.time)
            : AppDateTime.date(
                point.closeBackfilled
                    ? point.time.toUtc()
                    : point.time.toLocal(),
              ),
        style: TextStyles.label.copyWith(color: AppColors.chartAxisLabel),
      ),
    );

    return Row(
      textDirection: ui.TextDirection.ltr,
      children: [
        Expanded(
          child: label(
            data.first,
            data.length == 1 ? Alignment.center : Alignment.centerLeft,
          ),
        ),
        if (data.length > 1) ...[
          const SizedBox(width: 8),
          Expanded(child: label(data.last, Alignment.centerRight)),
        ],
      ],
    );
  }

  String _pointLabel(ProfitSnapshot point) {
    if (_selectedRange == ChartPeriod.today) {
      return AppDateTime.time(point.time);
    }
    final date = AppDateTime.date(
      point.closeBackfilled ? point.time.toUtc() : point.time.toLocal(),
    );
    if (_flatPoints.contains(point.time)) return date;
    return "$date · ${L10n.t(point.closeBackfilled ? 'profitCloseBackfilled' : 'profitHistorySample')}";
  }

  void _onTapDownAt(
    double localX,
    BoxConstraints constraints,
    List<ProfitSnapshot> data,
  ) {
    if (data.isEmpty) return;
    final count = data.length;
    final index = (localX / constraints.maxWidth * (count - 1)).round().clamp(
      0,
      count - 1,
    );
    setState(() {
      _clearSelectionHint();
      _selectedIndex = index;
    });
  }
}

Paint _profitFill(Color color, Size size) => Paint()
  ..shader = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [color.withValues(alpha: 0.16), color.withValues(alpha: 0)],
  ).createShader(Offset.zero & size);

class _ProfitChartPainter extends CustomPainter {
  final List<ProfitSnapshot> snapshots;
  final bool isPositive;
  final Color color;
  final int? selectedIndex;
  final String? selectedLabel;
  final Color axisLabelColor = AppColors.chartAxisLabel;

  _ProfitChartPainter({
    required this.snapshots,
    required this.isPositive,
    required this.color,
    this.selectedIndex,
    required this.selectedLabel,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (snapshots.isEmpty) return;

    final data = snapshots.map((s) => s.totalProfit).toList();
    final paintWidth = size.width;
    final paintHeight = size.height;
    final minVal = data.reduce((a, b) => a < b ? a : b);
    final maxVal = data.reduce((a, b) => a > b ? a : b);
    double scaleY(double val) {
      if (minVal == maxVal) return paintHeight / 2;
      return paintHeight -
          ((val - minVal) / (maxVal - minVal)) *
              (paintHeight - TrendLayout.plotTopInset);
    }

    double scaleX(int index) {
      if (data.length == 1) return paintWidth / 2;
      return (index / (data.length - 1)) * paintWidth;
    }

    // 纵轴标签
    for (int i = 0; i <= 4; i++) {
      final val = minVal + (maxVal - minVal) * i / 4;
      final y =
          paintHeight - (i / 4) * (paintHeight - TrendLayout.plotTopInset);
      final tp = TextPainter(
        text: TextSpan(
          text: CurrencyUtil.formatCompact(val),
          style: TextStyles.label.copyWith(fontSize: 9, color: axisLabelColor),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: 60);
      tp.paint(canvas, Offset(-tp.width, y - tp.height / 2));
    }

    // 网格线
    final gridPaint = Paint()
      ..color = AppColors.textPrimary.withValues(alpha: 0.045)
      ..strokeWidth = 0.5;
    for (int i = 1; i < 4; i++) {
      final y = paintHeight * i / 4;
      canvas.drawLine(Offset(0, y), Offset(paintWidth, y), gridPaint);
    }

    // 零值基准线
    if (minVal < 0 && maxVal > 0) {
      final zeroY = scaleY(0);
      final zeroPaint = Paint()
        ..color = AppColors.textPrimary.withValues(alpha: 0.11)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(0, zeroY), Offset(paintWidth, zeroY), zeroPaint);
    }

    final fillPaint = _profitFill(color, size);

    final path = Path();
    for (int i = 0; i < data.length; i++) {
      final x = scaleX(i);
      final y = scaleY(data[i]);
      if (i == 0) {
        path.moveTo(x, paintHeight);
        path.lineTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.lineTo(scaleX(data.length - 1), paintHeight);
    path.close();
    canvas.drawPath(path, fillPaint);

    // 曲线
    final linePaint = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final linePath = Path();
    for (int i = 0; i < data.length; i++) {
      final x = scaleX(i);
      final y = scaleY(data[i]);
      if (i == 0) {
        linePath.moveTo(x, y);
      } else {
        linePath.lineTo(x, y);
      }
    }
    canvas.drawPath(linePath, linePaint);

    // 数据点
    for (int i = 0; i < data.length; i++) {
      final x = scaleX(i);
      final y = scaleY(data[i]);
      final isSel = i == selectedIndex;
      canvas.drawCircle(
        Offset(x, y),
        isSel ? 4 : 1.5,
        Paint()
          ..color = isSel
              ? color.withValues(alpha: 1)
              : color.withValues(alpha: 0.4),
      );
    }

    // 选中指示器：垂直虚线、数值和日期
    if (selectedIndex != null && selectedIndex! < data.length) {
      final selX = scaleX(selectedIndex!);

      // 选中虚线只覆盖绘图区，保留底部日期标签。
      final dashPaint = Paint()
        ..color = AppColors.textPrimary.withValues(alpha: 0.5)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      const dashLen = 5.0;
      const gapLen = 3.0;
      double dashY = 0;
      while (dashY < paintHeight) {
        final endY = (dashY + dashLen).clamp(0.0, paintHeight);
        canvas.drawLine(Offset(selX, dashY), Offset(selX, endY), dashPaint);
        dashY += dashLen + gapLen;
      }

      // 顶部数值标签
      final valueText = CurrencyUtil.formatCompact(data[selectedIndex!]);
      final valueTp = TextPainter(
        text: TextSpan(
          text: valueText,
          style: TextStyles.whiteBold11.copyWith(
            color: color.withValues(alpha: 0.95),
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final labelW = valueTp.width + 10;
      final labelH = valueTp.height + 6;
      final labelX = (selX - labelW / 2).clamp(0.0, paintWidth - labelW);
      final labelRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(labelX, 0, labelW, labelH),
        const Radius.circular(4),
      );
      canvas.drawRRect(labelRect, Paint()..color = AppColors.border);
      canvas.drawRRect(
        labelRect,
        Paint()
          ..color = color.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      valueTp.paint(canvas, Offset(labelX + 5, 3));

      // 底部日期标签
      if (paintWidth <= 10 || selectedLabel == null) return;
      final dateTp = TextPainter(
        text: TextSpan(
          text: selectedLabel,
          style: TextStyles.label.copyWith(
            color: AppColors.textPrimary.withValues(alpha: 0.7),
            fontWeight: FontWeight.w500,
          ),
        ),
        maxLines: 1,
        ellipsis: '…',
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: paintWidth - 10);
      final dateLabelW = (dateTp.width + 10).clamp(0.0, paintWidth);
      final dateLabelH = dateTp.height + 6;
      final dateLabelX = (selX - dateLabelW / 2).clamp(
        0.0,
        paintWidth - dateLabelW,
      );
      final dateLabelY = paintHeight - dateLabelH;
      final dateRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(dateLabelX, dateLabelY, dateLabelW, dateLabelH),
        const Radius.circular(4),
      );
      canvas.drawRRect(dateRect, Paint()..color = AppColors.border);
      canvas.drawRRect(
        dateRect,
        Paint()
          ..color = AppColors.textPrimary.withValues(alpha: 0.3)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5,
      );
      dateTp.paint(canvas, Offset(dateLabelX + 5, dateLabelY + 3));
    }
  }

  @override
  bool shouldRepaint(covariant _ProfitChartPainter oldDelegate) {
    return oldDelegate.snapshots != snapshots ||
        oldDelegate.axisLabelColor != axisLabelColor ||
        oldDelegate.isPositive != isPositive ||
        oldDelegate.color != color ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.selectedLabel != selectedLabel;
  }
}

/// 缩小版今日盈亏曲线绘制器（用于折叠预览行）
class _MiniChartPainter extends CustomPainter {
  final List<double> data;
  final bool isPositive;
  final Color color;

  _MiniChartPainter({
    required this.data,
    required this.isPositive,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;

    final paintWidth = size.width;
    final paintHeight = size.height;
    final minVal = data.reduce((a, b) => a < b ? a : b);
    final maxVal = data.reduce((a, b) => a > b ? a : b);
    double scaleY(double val) {
      if (minVal == maxVal) return paintHeight / 2;
      return paintHeight -
          1 -
          ((val - minVal) / (maxVal - minVal)) * (paintHeight - 2);
    }

    double scaleX(int index) {
      if (data.length == 1) return paintWidth / 2;
      return (index / (data.length - 1)) * paintWidth;
    }

    // 零值基准虚线
    if (minVal < 0 && maxVal > 0) {
      final zeroY = scaleY(0);
      final dashPaint = Paint()
        ..color = AppColors.textPrimary.withValues(alpha: 0.16)
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke;
      const dashLen = 4.0;
      const gapLen = 2.0;
      double dx = 0;
      while (dx < paintWidth) {
        canvas.drawLine(
          Offset(dx, zeroY),
          Offset((dx + dashLen).clamp(0, paintWidth), zeroY),
          dashPaint,
        );
        dx += dashLen + gapLen;
      }
    }

    final fillPaint = _profitFill(color, size);

    final path = Path();
    for (int i = 0; i < data.length; i++) {
      final x = scaleX(i);
      final y = scaleY(data[i]);
      if (i == 0) {
        path.moveTo(x, paintHeight);
        path.lineTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.lineTo(scaleX(data.length - 1), paintHeight);
    path.close();
    canvas.drawPath(path, fillPaint);

    // 曲线
    final linePaint = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final linePath = Path();
    for (int i = 0; i < data.length; i++) {
      final x = scaleX(i);
      final y = scaleY(data[i]);
      if (i == 0) {
        linePath.moveTo(x, y);
      } else {
        linePath.lineTo(x, y);
      }
    }
    canvas.drawPath(linePath, linePaint);
  }

  @override
  bool shouldRepaint(covariant _MiniChartPainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.isPositive != isPositive ||
        oldDelegate.color != color;
  }
}
