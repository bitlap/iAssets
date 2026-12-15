import '../../models/deposit_term.dart';
import '../../services/deposit_reminders.dart';
import '../asset/term_sheet.dart';
import '../asset/asset_style.dart';
import '../common/app_menu_selection.dart';
import '../common/detail_panel.dart';
import '../common/monthly_amount_chart.dart';
import '../common/demo_scope.dart';
import '../../services/serde/closed_position.dart';
import '../dividend/dividend_announcement_sheet.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../l10n/l10n.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../../services/dividend_announcement_service.dart';
import '../../services/settings_service.dart';
import '../../services/privacy_service.dart';
import '../../utils/currency_util.dart';
import '../../utils/dividend_analysis.dart';
import '../../utils/market_util.dart';
import '../common/action_sheet.dart';
import '../common/app_option_tile.dart';
import '../dividend/dividend_filter_row.dart';
import '../dividend/global_dividend_page.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_ui.dart';
import '../common/portfolio_panes.dart';
import '../common/currency_selector.dart';
import '../common/empty_state_widget.dart';
import '../common/floating_bottom_bar.dart';
import '../common/sensitive_text.dart';
import '../common/sliver_empty_state.dart';
import '../stock/stock_logo.dart';
import '../../utils/center_toast.dart';

typedef _ConvertedTotal = ({double amount, int missing, int counted});

/// 收入日历、实际到账统计和持仓分析。公告从不写入资产或实际股息记录。
class AnalysisPage extends StatefulWidget {
  final List<ClosedPosition> closed;
  final List<StockModel> stocks;
  final Map<String, List<OperationRecord>> operations;
  final Map<String, List<DividendRecord>> dividends;
  final String currency;
  final bool active;
  final bool currencyInHeader;
  final ValueChanged<String> onCurrencyChanged;
  final void Function(StockModel, DividendRecord?) onRegister;
  final DividendAnnouncementService? service;
  final ValueChanged<DateTime>? onDataUpdated;
  final Future<void> Function()? onRefreshRecords;
  final Future<List<DepositTerm>> Function()? loadTerms;
  final ValueChanged<String>? onDeposit;
  const AnalysisPage({
    super.key,
    this.closed = const [],
    required this.stocks,
    required this.operations,
    required this.dividends,
    required this.currency,
    required this.active,
    this.currencyInHeader = false,
    required this.onCurrencyChanged,
    required this.onRegister,
    this.service,
    this.onDataUpdated,
    this.onRefreshRecords,
    this.loadTerms,
    this.onDeposit,
  });
  @override
  State<AnalysisPage> createState() => AnalysisPageState();
}

enum _Source { all, dividend, interest }

class AnalysisPageState extends State<AnalysisPage>
    with AutomaticKeepAliveClientMixin {
  late final DividendAnnouncementService _service =
      widget.service ?? DividendAnnouncementService();
  final Map<String, DividendAnnouncementResult> _results = {};
  late final StreamSubscription<(String, DividendAnnouncementResult)> _updates;
  static final _key = DividendAnnouncementService.securityKey;
  Map<String, DividendEstimateOverride> _overrides = {};
  int _tab = 0, _request = 0;
  bool _loading = false;
  bool _weekOnly = false;
  DateTime _selected = DateUtils.dateOnly(DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);
  PositionScope _scope = PositionScope.all;
  int _year = DateTime.now().year;
  int? _selectedMonth;
  int? _upcomingDays;
  String _requestedStocks = '';
  DateTime? _lastDataRequest;
  String get _signature => widget.stocks
      .map((s) => '${s.marketType}/${s.symbol}/${s.secid}/${s.isCustom}')
      .join('|');
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    _updates = _service.updates.listen((update) {
      // 股票页可能先拿到仍在本页队列末尾的公告。
      if (mounted &&
          (widget.active || _loading) &&
          widget.stocks.any((s) => _key(s) == update.$1)) {
        _accept(update.$1, update.$2);
      }
    });
    unawaited(_loadOverrides());
    if (widget.active) {
      unawaited(reloadTerms());
      unawaited(refresh());
    }
  }

  List<DepositTerm> _terms = [];
  bool _termError = false;
  int _termGeneration = 0;
  _Source _source = _Source.all;
  void showCalendar() => setState(() {
    _tab = 0;
    _source = _Source.all;
  });
  Future<void> reloadTerms() async {
    if (widget.loadTerms == null) return;
    final token = ++_termGeneration;
    try {
      final terms = await widget.loadTerms!();
      if (!mounted || token != _termGeneration) return;
      setState(() {
        _terms = terms;
        _termError = false;
        if (terms.isEmpty) _source = _Source.all;
      });
    } catch (_) {
      if (mounted && token == _termGeneration) {
        setState(() => _termError = true);
      }
    }
  }

  Future<void> _openTerm(DepositTerm term) async {
    if (await showTerm(context, term, widget.onDeposit) && mounted) {
      await reloadTerms();
      if (!mounted) return;
      final saved = _terms.where((t) => t.id == term.id && t.paid).firstOrNull;
      if (saved != null) {
        setState(() {
          _selected = saved.date;
          _month = DateTime(_selected.year, _selected.month);
        });
      }
    }
  }

  Future<void> openMaturities(Set<String> targets) async {
    await reloadTerms();
    if (!mounted) return;
    final matching = _terms
        .where((t) => targets.contains(DepositReminders.target(t.deposit)))
        .toList();
    setState(() {
      _tab = 0;
      _source = _terms.isEmpty ? _Source.all : _Source.interest;
      _selected =
          matching.firstOrNull?.date ??
          DateTime.tryParse(targets.first.split('@').first) ??
          DateTime.now();
      _month = DateTime(_selected.year, _selected.month);
    });
    if (matching.length == 1) await _openTerm(matching.single);
    if (matching.length > 1 && mounted) {
      final chosen = await showAppBottomSheet<DepositTerm>(
        context: context,
        builder: (ctx) => AppActionSheet(
          detail: true,
          title: L10n.t('reminderTitle'),
          child: DetailPanel.options([
            for (final t in matching)
              detailOption(
                Icons.savings_outlined,
                t.deposit.name.isEmpty ? L10n.t('timeDeposit') : t.deposit.name,
                subtitle: _date(t.deposit.endDate),
                tap: () => Navigator.pop(ctx, t),
              ),
          ]),
        ),
      );
      if (chosen != null && mounted) await _openTerm(chosen);
    }
  }

  Future<void> _loadOverrides() async {
    final values =
        DemoScope.read(context)?.estimates ??
        await SettingsService.getDividendEstimates();
    if (mounted) setState(() => _overrides = values);
  }

  @override
  void didUpdateWidget(AnalysisPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      unawaited(_loadOverrides());
      unawaited(reloadTerms());
    }
    if (widget.active &&
        (!oldWidget.active || _requestedStocks != _signature) &&
        !_loading) {
      unawaited(refresh());
    }
  }

  void _reportTime(DateTime? time) {
    if (!mounted ||
        time == null ||
        (_lastDataRequest != null && !time.isAfter(_lastDataRequest!))) {
      return;
    }
    _lastDataRequest = time;
    widget.onDataUpdated?.call(time);
  }

  void _accept(String key, DividendAnnouncementResult result) {
    if (identical(_results[key], result)) return;
    setState(() => _results[key] = result);
    _reportTime(result.requestedAt);
  }

  Future<void> refresh({bool force = false}) async {
    if (_loading) return;
    final generation = ++_request;
    final stocks = widget.stocks.toList();
    _requestedStocks = _signature;
    final queue = <StockModel>[];
    DateTime? latest;
    // 先扫完所有持仓的有效缓存，首帧就能显示，不占用网络请求名额。
    for (final stock in stocks) {
      final hit = _service.cached(stock);
      if (hit != null) {
        _results[_key(stock)] = hit;
        final time = hit.requestedAt;
        if (time != null && (latest == null || time.isAfter(latest))) {
          latest = time;
        }
      }
      if (force || hit == null) queue.add(stock);
    }
    // initState / didUpdateWidget 期间不能同步更新父级标题。
    if (latest != null) scheduleMicrotask(() => _reportTime(latest));
    setState(() => _loading = queue.isNotEmpty);
    if (queue.isEmpty && !force) return;
    try {
      var next = 0;
      Future<void> worker() async {
        while (mounted && generation == _request && next < queue.length) {
          final stock = queue[next++];
          final result = await _service.fetch(stock, force: force);
          if (!mounted || generation != _request) return;
          _accept(_key(stock), result);
        }
      }

      // 保持最多三只并行，每只完成就更新，不等待同批的其他股票。
      await Future.wait(
        List.generate(math.min(3, queue.length), (_) => worker()),
      );
      if (force && mounted && generation == _request) {
        final failed = stocks.any((stock) {
          final status = _results[_key(stock)]?.status;
          return status == DividendSourceStatus.failed ||
              status == DividendSourceStatus.cached;
        });
        if (failed) {
          CenterToast.warning(context, L10n.t('analysisUnavailable'));
        } else {
          CenterToast.success(context, L10n.t('operationCompleted'));
        }
      }
    } catch (error) {
      if (force && mounted) CenterToast.failure(context, error);
    } finally {
      if (mounted && generation == _request) {
        setState(() => _loading = false);
        if (widget.active && _requestedStocks != _signature) {
          unawaited(refresh());
        }
      }
    }
  }

  @override
  void dispose() {
    ++_request;
    _updates.cancel();
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  List<(StockModel, DividendAnnouncement)> get _announcements => [
    for (final stock in widget.stocks)
      for (final row
          in _results[_key(stock)]?.announcements ?? <DividendAnnouncement>[])
        (stock, row),
  ];
  List<(StockModel, DividendRecord)> get _records => [
    ..._activeRecords,
    for (final position in widget.closed)
      for (final row in position.dividends)
        if (!row.date.isAfter(DateTime.now())) (position.stock, row),
  ];
  List<(StockModel, DividendRecord)> get _activeRecords => [
    for (final stock in widget.stocks)
      for (final row in widget.dividends[stock.symbol] ?? <DividendRecord>[])
        if (!row.date.isAfter(DateTime.now())) (stock, row),
  ];
  bool _sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a, b);
  bool _sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;
  String _date(DateTime? date) => date == null
      ? L10n.t('analysisDateUnknown')
      : DateFormat.yMd(L10n.intlLocale).format(date);
  String _money(double value, [String? currency]) =>
      CurrencyUtil.formatMoney(value, currency ?? widget.currency);
  double? _shares(StockModel stock, DividendAnnouncement row) =>
      dividendReferenceShares(
        stock,
        widget.operations[stock.symbol] ?? [],
        row,
        _overrides[row.id],
      );
  List<DividendRecord> _receipts(StockModel stock) => [
    ...?widget.dividends[stock.symbol],
    for (final p in widget.closed)
      if (p.stock.symbol == stock.symbol &&
          p.stock.marketType == stock.marketType &&
          p.stock.secid == stock.secid)
        ...p.dividends,
  ];
  // 每次构建只匹配一次公告与到账，避免每个日历格重扫全部平仓记录。
  List<(StockModel, DividendAnnouncement)> get _unrecorded {
    final receipts = <StockModel, List<DividendRecord>>{};
    return [
      for (final (stock, event) in _announcements)
        if (!dividendAlreadyRecorded(
          event,
          receipts.putIfAbsent(stock, () => _receipts(stock)),
        ))
          (stock, event),
    ];
  }

  double? _gross(StockModel stock, DividendAnnouncement row) {
    final shares = _shares(stock, row);
    return shares == null || !row.hasCashAmount ? null : row.amount! * shares;
  }

  _ConvertedTotal _sum(Iterable<(double?, String?)> values) {
    var total = 0.0, missing = 0, counted = 0;
    for (final (amount, currency) in values) {
      final converted = amount == null || currency == null
          ? null
          : CurrencyUtil.tryConvertCurrency(amount, currency, widget.currency);
      if (converted == null) {
        missing++;
      } else {
        counted++;
        total += converted;
      }
    }
    return (amount: total, missing: missing, counted: counted);
  }

  String _total(_ConvertedTotal total, {bool signed = false}) {
    final money = CurrencyUtil.formatMoney(
      total.amount,
      widget.currency,
      showPositiveSign: signed,
    );
    return total.missing > 0 ? '$money *' : money;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final labels = [
      'analysisCalendar',
      'analysisHoldings',
      'analysisAnnual',
      'dividendOverviewTitle',
    ].map(L10n.t).toList();
    final tabs = Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final width = (box.maxWidth - 3 * 6) / 4;
              final fits = labels.every((label) {
                final p = TextPainter(
                  text: TextSpan(text: label, style: TextStyles.filterLabel),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout();
                final ok = p.width + 16 <= width;
                p.dispose();
                return ok;
              });
              Widget tab(int index) => Builder(
                builder: (ctx) => FilterPill(
                  label: labels[index],
                  selected: _tab == index,
                  compact: fits,
                  onTap: () {
                    setState(() => _tab = index);
                    if (!fits) {
                      Scrollable.of(ctx).position.ensureVisible(
                        ctx.findRenderObject()!,
                        alignment: .5,
                      );
                    }
                  },
                ),
              );
              final row = Row(
                spacing: 6,
                children: [
                  for (var i = 0; i < labels.length; i++)
                    if (fits) Expanded(child: tab(i)) else tab(i),
                ],
              );
              return fits
                  ? row
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: row,
                    );
            },
          ),
        ),
        if (!widget.currencyInHeader) ...[
          const SizedBox(width: 8),
          CurrencySelectorButton(
            currency: widget.currency,
            onTap: (ctx) => CurrencySelector.show(
              context: ctx,
              selectedCurrency: widget.currency,
              onCurrencyChanged: widget.onCurrencyChanged,
            ),
          ),
        ],
      ],
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, AppLayout.sectionGap),
          child: tabs,
        ),
        Expanded(
          child: IndexedStack(
            index: _tab == 3 ? 1 : 0,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final wide = PortfolioPanes.fits(context, box);
                  if (widget.stocks.isEmpty &&
                      (_tab == 1 ||
                          (_tab == 0 &&
                              widget.closed.isEmpty &&
                              _terms.isEmpty &&
                              !_termError))) {
                    return PortfolioPanes(
                      onRefresh: _refreshAll,
                      slivers: [
                        SliverEmptyState(
                          bottomInset: FloatingBottomBar.contentInset(context),
                          child: EmptyStateWidget(
                            icon: Icons.insights_outlined,
                            title: L10n.t(
                              _tab == 0 && widget.loadTerms != null
                                  ? 'profitNoData'
                                  : 'homeEmptyTitle',
                            ),
                            subtitle: _tab == 0 && widget.loadTerms != null
                                ? null
                                : L10n.t('analysisNoStocksHint'),
                          ),
                        ),
                      ],
                    );
                  }
                  return switch (_tab) {
                    0 => _calendar(wide),
                    2 => _annual(wide),
                    _ => _holdings(wide),
                  };
                },
              ),
              GlobalDividendPage(
                closed: widget.closed,
                embedded: true,
                stocks: widget.stocks,
                operationRecords: widget.operations,
                dividendRecords: widget.dividends,
                selectedCurrency: widget.currency,
                onRefresh: widget.onRefreshRecords,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _refreshAll() async {
    await Future.wait([reloadTerms(), refresh(force: true)]);
  }

  Widget _sections(
    bool wide,
    List<Widget> overview,
    List<Widget> detail, {
    Widget? empty,
    List<Widget> footer = const [],
  }) => PortfolioPanes(
    key: ValueKey(_tab),
    onRefresh: _refreshAll,
    slivers: wide
        ? _sectionSlivers(overview)
        : _sectionSlivers(
            [...overview, _gap(), ...detail],
            empty: empty,
            footer: footer,
          ),
    details: wide
        ? _sectionSlivers(detail, empty: empty, footer: footer)
        : null,
    detailKey: _tab == 0 ? ValueKey(_selected) : null,
  );

  // 只有末尾空区占满剩余高度，夹在两段内容间的提示保持紧凑。
  List<Widget> _sectionSlivers(
    List<Widget> content, {
    Widget? empty,
    List<Widget> footer = const [],
  }) {
    const padding = EdgeInsets.symmetric(horizontal: 16);
    final inset = FloatingBottomBar.contentInset(context);
    return [
      SliverPadding(
        padding: padding,
        sliver: SliverList.list(
          children: [
            ...content,
            if (empty == null) ...[...footer, SizedBox(height: inset)],
          ],
        ),
      ),
      if (empty != null)
        SliverPadding(
          padding: padding,
          sliver: SliverEmptyState(
            bottomInset: inset,
            footer: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: footer,
            ),
            child: empty,
          ),
        ),
    ];
  }

  Widget _gap([double height = AppLayout.sectionGap]) =>
      SizedBox(height: height);

  // 间距由父级单独控制，避免标题内边距、列表尾间距重复叠加。
  Widget _cardList(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppLayout.listItemGap,
    children: cards,
  );
  Widget _panel(Widget child, {bool fill = false}) => Container(
    width: double.infinity,
    alignment: AlignmentDirectional.centerStart,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: fill ? AppColors.surfaceMuted : AppColors.surface,
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      border: Border.all(color: AppColors.border, width: AppBorders.width),
    ),
    child: DefaultTextHeightBehavior(
      textHeightBehavior: const TextHeightBehavior(
        applyHeightToFirstAscent: false,
        applyHeightToLastDescent: false,
        leadingDistribution: TextLeadingDistribution.even,
      ),
      // 并排卡片等高时，正文按内容收缩并居中，不把额外高度留在底部。
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [child],
      ),
    ),
  );
  Widget _heading(String title, {Widget? trailing}) => Row(
    children: [
      Expanded(child: Text(title, style: TextStyles.sectionTitle)),
      ?trailing,
    ],
  );
  Widget _line(
    String label,
    String value, {
    bool sensitive = false,
    Color? color,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label, style: TextStyles.body13Grey)),
      const SizedBox(width: AppLayout.sectionGap),
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.topEnd,
          child: sensitive
              ? SensitiveText(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyles.body13.copyWith(color: color),
                )
              : Text(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyles.body13.copyWith(color: color),
                ),
        ),
      ),
    ],
  );
  Widget _metric(String label, String value, String hint, Color color) =>
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyles.caption),
            _gap(AppLayout.listItemGap),
            SensitiveText(
              value,
              style: TextStyles.headline.copyWith(color: color),
            ),
            if (hint.isNotEmpty) ...[
              _gap(4),
              Text(hint, style: TextStyles.caption),
            ],
          ],
        ),
      );
  Widget _metrics(Widget first, Widget second) => LayoutBuilder(
    builder: (context, c) =>
        c.maxWidth < 340 || MediaQuery.textScalerOf(context).scale(14) > 20
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, _gap(), second],
          )
        : IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: first),
                const SizedBox(width: 8),
                Expanded(child: second),
              ],
            ),
          ),
  );

  Widget _calendar(bool wide) {
    final dividends = _source != _Source.interest;
    final combined = _terms.isNotEmpty && _source != _Source.dividend;
    final terms = _terms
        .where(
          (t) =>
              combined &&
              _sameMonth(t.date, _month) &&
              (!t.paid || !t.date.isAfter(DateTime.now())),
        )
        .toList();
    final selectedTerms = terms
        .where((t) => _sameDay(t.date, _selected))
        .toList();
    final actual = _records
        .where((e) => dividends && _sameMonth(e.$2.date, _month))
        .toList();
    final events = dividends
        ? _unrecorded
        : <(StockModel, DividendAnnouncement)>[];
    final paidDays = actual.map((row) => row.$2.date.day).toSet();
    final eventDays = <int>{
      for (final (_, event) in events)
        if (event.calendarDate != null &&
            _sameMonth(event.calendarDate!, _month))
          event.calendarDate!.day,
    };
    for (final term in terms) {
      (term.paid ? paidDays : eventDays).add(term.date.day);
    }
    final pending = events
        .where(
          (e) =>
              e.$2.announcementConfirmed &&
              e.$2.paymentDate != null &&
              _sameMonth(e.$2.paymentDate!, _month),
        )
        .toList();
    final received = _sum([
      ...actual.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
      for (final t in terms)
        if (t.paid) (t.amount, t.deposit.currency),
    ]);
    final forecast = _sum([
      ...pending.map((e) => (_gross(e.$1, e.$2), e.$2.currency)),
      for (final t in terms)
        if (!t.paid) (t.amount, t.deposit.currency),
    ]);
    String check(int n) =>
        "${L10n.t('incomeReview')} (${CurrencyUtil.formatDecimal(n.toDouble(), digits: 0)})";
    final selectedRecords = actual
        .where((e) => _sameDay(e.$2.date, _selected))
        .toList();
    final selectedEvents = events
        .where(
          (e) =>
              e.$2.calendarDate != null &&
              _sameDay(e.$2.calendarDate!, _selected),
        )
        .toList();
    final today = DateUtils.dateOnly(DateTime.now());
    bool upcomingDate(DateTime? d) =>
        d != null &&
        !_sameDay(d, _selected) &&
        isUpcomingDividendDate(d, today, _upcomingDays);
    final upcoming = <(DateTime, Widget)>[
      for (final (stock, event) in events)
        if (upcomingDate(event.calendarDate))
          (event.calendarDate!, _announcementCard(stock, event)),
      if (combined)
        for (final term in _terms)
          if (!term.paid && upcomingDate(term.date))
            (term.date, _termCard(term)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final hasProblems = widget.stocks.any(
      (s) => {
        DividendSourceStatus.failed,
        DividendSourceStatus.unsupported,
        DividendSourceStatus.cached,
      }.contains(_results[_key(s)]?.status),
    );
    final overview = <Widget>[
      if (_termError)
        TextButton(
          onPressed: reloadTerms,
          child: Text(L10n.t('activityRetry')),
        ),
      _metrics(
        _metric(
          L10n.t(combined ? 'incomeReceived' : 'analysisReceived'),
          received.missing > 0 && received.counted == 0
              ? '—'
              : _total(received),
          received.missing > 0
              ? check(received.missing)
              : combined
              ? ''
              : L10n.t('analysisAfterTax'),
          AppColors.warning,
        ),
        _metric(
          L10n.t(combined ? 'incomePending' : 'analysisAnnounced'),
          forecast.missing > 0 && forecast.counted == 0
              ? '—'
              : _total(forecast),
          forecast.missing > 0
              ? check(forecast.missing)
              : combined
              ? ''
              : L10n.t('analysisBeforeTax'),
          AppColors.accent,
        ),
      ),
      _gap(),
      _panel(
        Column(
          children: [
            _monthBar(),
            _gap(4),
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        MaterialLocalizations.of(
                          context,
                        ).narrowWeekdays[(i + 1) % 7],
                        style: TextStyles.caption,
                      ),
                    ),
                  ),
              ],
            ),
            _gap(4),
            for (
              var week = 0;
              week <
                  ((_month.weekday -
                          1 +
                          DateUtils.getDaysInMonth(_month.year, _month.month) +
                          6) ~/
                      7);
              week++
            )
              if (!_weekOnly ||
                  week == (_selected.day + _month.weekday - 2) ~/ 7)
                Row(
                  children: [
                    for (var day = 0; day < 7; day++)
                      Expanded(
                        child: _day(
                          week * 7 + day - (_month.weekday - 1) + 1,
                          paidDays,
                          eventDays,
                        ),
                      ),
                  ],
                ),
            _gap(4),
            Wrap(
              spacing: AppLayout.sectionGap,
              runSpacing: AppLayout.listItemGap,
              alignment: WrapAlignment.center,
              children: [
                _legend(
                  L10n.t(combined ? 'incomeReceived' : 'analysisReceived'),
                  AppColors.warning,
                ),
                _legend(
                  L10n.t(combined ? 'incomePending' : 'analysisAnnounced'),
                  AppColors.accent,
                ),
              ],
            ),
          ],
        ),
      ),
    ];
    final content = <Widget>[
      _heading(DateFormat.yMMMMEEEEd(L10n.intlLocale).format(_selected)),
      _gap(),
      if (selectedTerms.isNotEmpty ||
          selectedRecords.isNotEmpty ||
          selectedEvents.isNotEmpty)
        _cardList([
          for (final t in selectedTerms) _termCard(t),
          for (final (stock, row) in selectedRecords) _recordCard(stock, row),
          for (final (stock, row) in selectedEvents)
            _announcementCard(stock, row),
        ]),
      if (selectedTerms.isEmpty &&
          selectedRecords.isEmpty &&
          selectedEvents.isEmpty)
        EmptyStateWidget(
          icon: Icons.event_available_outlined,
          title: L10n.t(combined ? 'incomeEmpty' : 'analysisNoEvents'),
        ),
      _gap(),
      _heading(L10n.t('analysisUpcoming')),
      _gap(),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: AppLayout.sectionGap,
          children: [
            for (final entry in const <(int?, String)>[
              (null, 'marketAll'),
              (7, 'profitRange7d'),
              (30, 'profitRange30d'),
              (180, 'profitRange180d'),
            ])
              FilterPill(
                key: ValueKey('upcoming-range-${entry.$1 ?? 'all'}'),
                label: L10n.t(entry.$2),
                selected: _upcomingDays == entry.$1,
                onTap: () => setState(() => _upcomingDays = entry.$1),
              ),
          ],
        ),
      ),
      _gap(),
      Text(
        _upcomingDays == null
            ? '≥ ${DateFormat.yMd(L10n.intlLocale).format(today)}'
            : '${DateFormat.yMd(L10n.intlLocale).format(today)} – '
                  '${DateFormat.yMd(L10n.intlLocale).format(DateTime(today.year, today.month, today.day + _upcomingDays! - 1))}',
        style: TextStyles.caption,
      ),
      _gap(),
      if (upcoming.isNotEmpty)
        KeyedSubtree(
          key: const ValueKey('upcoming-announcements'),
          child: _cardList([for (final entry in upcoming) entry.$2]),
        ),
    ];
    return _sections(
      wide,
      overview,
      content,
      empty: upcoming.isEmpty
          ? EmptyStateWidget(
              icon: Icons.event_available_outlined,
              title: L10n.t('profitNoData'),
            )
          : null,
      footer: [
        if (received.missing > 0 || forecast.missing > 0) ...[
          _gap(),
          Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
        ],
        if (dividends && hasProblems) ...[_gap(), _sourceStatus()],
        _gap(),
        if (combined) Text(L10n.t('incomeNote'), style: TextStyles.caption),
        if (dividends)
          Text(L10n.t('analysisDataNotice'), style: TextStyles.caption),
      ],
    );
  }

  Widget _termCard(DepositTerm term) {
    final deposit = term.deposit;
    return InkWell(
      key: ValueKey('income-${term.id}'),
      onTap: () => _openTerm(term),
      child: _panel(
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AssetStyle.deposit.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.savings_outlined,
                size: 20,
                color: AssetStyle.deposit,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    deposit.name.isEmpty ? L10n.t('timeDeposit') : deposit.name,
                    style: TextStyles.subtitle,
                  ),
                  _gap(4),
                  Text(
                    '${_date(term.date)} · ${deposit.currency}',
                    style: TextStyles.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SensitiveText(
                    _money(term.amount, deposit.currency),
                    textAlign: TextAlign.end,
                    style: TextStyles.subtitle.copyWith(
                      color: term.paid ? AppColors.warning : AppColors.accent,
                    ),
                  ),
                  _gap(4),
                  Text(
                    L10n.t(term.paid ? 'incomeActual' : 'depositAtMaturity'),
                    style: TextStyles.caption,
                    textAlign: TextAlign.end,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _monthBar() {
    final options = {
      _Source.all: L10n.t('incomeAll'),
      _Source.dividend: L10n.t('recordsDivLabel'),
      _Source.interest: L10n.t('depositIncome'),
    };
    final picker = PopupMenuButton<_Source>(
      key: const ValueKey('income-filter'),
      color: AppColors.surfaceMenu,
      onSelected: (s) => setState(() => _source = s),
      itemBuilder: (_) => [
        for (final e in options.entries)
          PopupMenuItem(
            value: e.key,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AppMenuSelection(
              selected: e.key == _source,
              child: Text(e.value, style: TextStyles.body13),
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(options[_source]!, style: TextStyles.body13Bold),
            ),
            Icon(
              Icons.arrow_drop_down,
              color: AppColors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
    final today = TextButton(
      onPressed: () => setState(() {
        _selected = DateUtils.dateOnly(DateTime.now());
        _month = DateTime(_selected.year, _selected.month);
      }),
      child: Text(L10n.t('analysisToday')),
    );
    final month = DateFormat.yMMMM(L10n.intlLocale).format(_month);
    return LayoutBuilder(
      builder: (context, box) {
        final split =
            MediaQuery.textScalerOf(context).scale(14) > 16 ||
            box.maxWidth < 330 ||
            month.length +
                    options[_source]!.length +
                    L10n.t('analysisToday').length >
                20;
        return Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: L10n.t('analysisPreviousMonth'),
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton(
                    key: const ValueKey('calendar-week-toggle'),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: () => setState(() => _weekOnly = !_weekOnly),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            month,
                            textAlign: TextAlign.center,
                            style: TextStyles.subtitle,
                          ),
                        ),
                        Icon(
                          _weekOnly ? Icons.expand_more : Icons.expand_less,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: L10n.t('analysisNextMonth'),
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                if (!split) ...[
                  today,
                  if (_terms.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(child: picker),
                  ],
                ],
              ],
            ),
            if (split)
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [today, if (_terms.isNotEmpty) picker],
              ),
          ],
        );
      },
    );
  }

  void _changeMonth(int change) => setState(() {
    _month = DateTime(_month.year, _month.month + change);
    _selected = _month;
  });
  Widget _legend(String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Flexible(child: Text(label, style: TextStyles.caption)),
    ],
  );
  Widget _day(int number, Set<int> paidDays, Set<int> eventDays) {
    if (number < 1 ||
        number > DateUtils.getDaysInMonth(_month.year, _month.month)) {
      return const SizedBox(height: 44);
    }
    final date = DateTime(_month.year, _month.month, number),
        selected = _selected.day == number;
    final actual = paidDays.contains(number);
    final announced = eventDays.contains(number);
    return Semantics(
      selected: selected,
      label: DateFormat.yMMMMEEEEd(L10n.intlLocale).format(date),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selected = date),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primaryButton : null,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  NumberFormat.decimalPattern(L10n.intlLocale).format(number),
                  style: TextStyles.body13.copyWith(
                    color: selected ? Colors.white : AppColors.textPrimary,
                  ),
                ),
              ),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (actual) _dot(AppColors.warning),
                    if (actual && announced) const SizedBox(width: 3),
                    if (announced) _dot(AppColors.accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 4,
    height: 4,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
  Widget _stockTitle(StockModel stock, Widget trailing) => Row(
    children: [
      SizedBox(
        width: 34,
        height: 34,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: StockLogo(stock: stock),
        ),
      ),
      const SizedBox(width: AppLayout.sectionGap),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(stock.companyName, style: TextStyles.subtitle),
            Text(
              '${stock.symbol} · ${MarketUtil.marketLabel(stock.marketType)}',
              style: TextStyles.caption,
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: trailing,
        ),
      ),
    ],
  );
  Widget _recordCard(StockModel stock, DividendRecord row) => _panel(
    Column(
      spacing: AppLayout.listItemGap,
      children: [
        _stockTitle(
          stock,
          SensitiveText(
            _money(row.afterTaxAmount, row.currency),
            style: TextStyles.subtitle.copyWith(color: AppColors.warning),
          ),
        ),
        _line(
          L10n.t('analysisReceived'),
          '${_date(row.date)} · ${row.currency}',
        ),
      ],
    ),
  );
  Widget _announcementCard(StockModel stock, DividendAnnouncement row) {
    final gross = _gross(stock, row);
    if (_terms.isNotEmpty &&
        _source == _Source.all &&
        row.paymentDate != null &&
        _sameDay(row.paymentDate!, _selected) &&
        row.announcementConfirmed) {
      return InkWell(
        onTap: () => _showDetail(stock, row),
        child: _panel(
          Row(
            children: [
              Expanded(
                child: _stockTitle(
                  stock,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SensitiveText(
                        gross == null ? '—' : _money(gross, row.currency),
                        style: TextStyles.subtitle.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                      _gap(4),
                      Text(
                        L10n.t('entryGrossDividend'),
                        style: TextStyles.caption,
                        textAlign: TextAlign.end,
                      ),
                    ],
                  ),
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
      );
    }
    return InkWell(
      borderRadius: BorderRadius.circular(AppLayout.cardRadius),
      onTap: () => _showDetail(stock, row),
      child: _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayout.listItemGap,
          children: [
            _stockTitle(
              stock,
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SensitiveText(
                    gross == null ? '—' : _money(gross, row.currency),
                    style: TextStyles.subtitle.copyWith(
                      color: AppColors.accent,
                    ),
                  ),
                  Text(L10n.t('analysisBeforeTax'), style: TextStyles.caption),
                ],
              ),
            ),
            if (!row.announcementConfirmed)
              Text(
                L10n.t('analysisUnverified'),
                style: TextStyles.caption.copyWith(color: AppColors.warning),
              ),
            _line(L10n.t('analysisExDate'), _date(row.exDate)),
            _line(L10n.t('analysisPaymentDate'), _date(row.paymentDate)),
            Row(
              children: [
                Expanded(child: Text(row.source, style: TextStyles.caption)),
                Expanded(
                  child: Text(
                    L10n.t('analysisDetails'),
                    style: TextStyles.accentLink,
                    textAlign: TextAlign.end,
                  ),
                ),
                const Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sourceStatus() => InkWell(
    borderRadius: BorderRadius.circular(AppLayout.cardRadius),
    onTap: _loading ? null : () => refresh(force: true),
    child: _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayout.listItemGap,
        children: [
          Text(L10n.t('analysisSourceHelp'), style: TextStyles.caption),
          for (final stock in widget.stocks)
            if ({
              DividendSourceStatus.failed,
              DividendSourceStatus.unsupported,
              DividendSourceStatus.cached,
            }.contains(_results[_key(stock)]?.status))
              _line(
                stock.symbol,
                L10n.t(switch (_results[_key(stock)]!.status) {
                  DividendSourceStatus.unsupported => 'analysisUnsupported',
                  DividendSourceStatus.cached => 'analysisCached',
                  _ => 'analysisUnavailable',
                }),
              ),
          _panelAction(L10n.t('analysisRetry'), loading: _loading),
        ],
      ),
      fill: true,
    ),
  );

  Widget _panelAction(String label, {bool loading = false}) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      Flexible(child: Text(label, style: TextStyles.accentLink)),
      const SizedBox(width: AppLayout.listItemGap),
      SizedBox.square(
        dimension: 16,
        child: loading
            ? CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
                semanticsLabel: label,
              )
            : const Icon(Icons.chevron_right, size: 16),
      ),
    ],
  );

  Widget _annual(bool wide) {
    final records = _records
        .where((e) => e.$2.date.year == _year && _scope.includes(e.$1))
        .toList();
    final total = _sum(
      records.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
    );
    final pending = _unrecorded.where(
      (e) =>
          e.$2.announcementConfirmed &&
          _scope != PositionScope.closed &&
          e.$2.paymentDate?.year == _year,
    );
    final forecast = _sum(
      pending.map((e) => (_gross(e.$1, e.$2), e.$2.currency)),
    );
    final years = {
      _year,
      DateTime.now().year,
      ..._records.map((e) => e.$2.date.year),
      ..._announcements
          .where((e) => e.$2.calendarDate != null)
          .map((e) => e.$2.calendarDate!.year),
    }.toList()..sort((a, b) => b.compareTo(a));
    final monthly = [
      for (var month = 1; month <= 12; month++)
        _sum(
          records
              .where((e) => e.$2.date.month == month)
              .map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
        ),
    ];
    (String, String, String) identity(StockModel s) =>
        (s.marketType, s.symbol, s.secid);
    final contributors = [
      for (final stock in {
        for (final e in records) identity(e.$1): e.$1,
      }.values)
        (
          stock,
          _sum(
            records
                .where((e) => identity(e.$1) == identity(stock))
                .map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
          ),
        ),
    ]..sort((a, b) => b.$2.amount.compareTo(a.$2.amount));
    final hasContributions = contributors.any((e) => e.$2.amount > 0);
    final overview = <Widget>[
      DividendScopeRow(
        primary: AppFilterDropdown<int>(
          value: _year,
          items: [
            for (final year in years)
              DropdownMenuItem(
                value: year,
                child: Text(
                  DateFormat.y(L10n.intlLocale).format(DateTime(year)),
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _year = value);
          },
        ),
        scope: _scope,
        onScopeChanged: (value) => setState(() => _scope = value),
      ),
      _gap(),
      _metrics(
        _metric(
          L10n.t('analysisAnnualReceived'),
          _total(total),
          L10n.t('analysisAfterTax'),
          AppColors.warning,
        ),
        _metric(
          L10n.t('analysisAnnounced'),
          _total(forecast),
          L10n.t('analysisBeforeTax'),
          AppColors.accent,
        ),
      ),
      _gap(),
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              L10n.t('analysisMonthly'),
              trailing: _selectedMonth == null
                  ? Text(widget.currency, style: TextStyles.caption)
                  : Flexible(
                      child: SensitiveText(
                        "${DateFormat.MMM(L10n.intlLocale).format(DateTime(_year, _selectedMonth! + 1))} · ${_total(monthly[_selectedMonth!])} ${widget.currency}",
                        style: TextStyles.body13Bold,
                        textAlign: TextAlign.end,
                      ),
                    ),
            ),
            _gap(AppLayout.listItemGap),
            MonthlyAmountChart(
              selectedMonth: _selectedMonth,
              onSelected: (i) => setState(() => _selectedMonth = i),
              year: _year,
              values: [for (final item in monthly) item.amount],
              amounts: [for (final item in monthly) _total(item)],
            ),
            _gap(AppLayout.listItemGap),
            Text(L10n.t('analysisAfterTax'), style: TextStyles.caption),
          ],
        ),
      ),
    ];
    final content = <Widget>[
      _heading(L10n.t('analysisContribution')),
      _gap(),
      if (hasContributions)
        _panel(
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              for (final (stock, value) in contributors.where(
                (e) => e.$2.amount > 0,
              ))
                _contribution(
                  stock.companyName,
                  _total(value),
                  total.amount > 0 ? value.amount / total.amount : 0,
                ),
            ],
          ),
        ),
    ];
    return _sections(
      wide,
      overview,
      content,
      empty: hasContributions
          ? null
          : EmptyStateWidget(
              icon: Icons.payments_outlined,
              title: L10n.t('recordsEmptyDiv'),
            ),
      footer: [
        _gap(),
        Text(L10n.t('analysisCurrentRates'), style: TextStyles.caption),
        if (total.missing > 0 || forecast.missing > 0) ...[
          _gap(),
          Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
        ],
      ],
    );
  }

  ValueListenable<bool> get _hiddenAmounts =>
      PrivacyService.instance.hideAmounts;
  Widget _contribution(
    String label,
    String value,
    double ratio, {
    String? weight,
  }) => Column(
    children: [
      if (weight == null)
        _line(label, value, sensitive: true)
      else
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayout.sectionGap,
          children: [
            Expanded(child: Text(label, style: TextStyles.body13Grey)),
            Expanded(
              flex: 2,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 12,
                children: [
                  SensitiveText(
                    value,
                    style: TextStyles.body13,
                    textAlign: TextAlign.end,
                  ),
                  SensitiveText(
                    weight,
                    style: TextStyles.body13Grey,
                    textAlign: TextAlign.end,
                  ),
                ],
              ),
            ),
          ],
        ),
      _gap(4),
      ValueListenableBuilder<bool>(
        valueListenable: _hiddenAmounts,
        builder: (context, hidden, _) => hidden
            ? const SizedBox(height: 4)
            : ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: ratio.clamp(0, 1),
                  color: AppColors.accent,
                  backgroundColor: AppColors.surfaceMuted,
                ),
              ),
      ),
    ],
  );

  Widget _holdings(bool wide) {
    // 排序、金额和占比复用同一次估值。无法换算的持仓列在末尾，不能当成零市值。
    final stocks =
        [
          for (final stock in widget.stocks)
            if (stock.shares > 0)
              (
                stock,
                CurrencyUtil.tryConvertCurrency(
                  stock.totalValue,
                  stock.currency,
                  widget.currency,
                ),
              ),
        ]..sort((a, b) {
          final byValue = (b.$2 ?? double.negativeInfinity).compareTo(
            a.$2 ?? double.negativeInfinity,
          );
          return byValue != 0 ? byValue : a.$1.symbol.compareTo(b.$1.symbol);
        });
    final market = <String, double>{};
    var amount = 0.0, missing = 0;
    for (final (stock, value) in stocks) {
      if (value == null) {
        missing++;
        continue;
      }
      amount += value;
      market.update(stock.marketType, (v) => v + value, ifAbsent: () => value);
    }
    final total = (
      amount: amount,
      missing: missing,
      counted: stocks.length - missing,
    );
    final complete = missing == 0 && amount > 0;
    String weight(double value) =>
        complete ? '${CurrencyUtil.formatDecimal(value / amount * 100)}%' : '—';
    final profit = _sum(
      stocks.map((e) => (e.$1.profitLossAmount, e.$1.currency)),
    );
    final dividends = _sum(
      _activeRecords.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
    );
    final fees = _sum([
      for (final (s, _) in stocks)
        for (final r in widget.operations[s.symbol] ?? <OperationRecord>[])
          if (!r.isAdjustment) (r.fee, s.currency),
    ]);
    final overview = [
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(L10n.t('assetTotalCost')),
            _gap(4),
            SensitiveText(_total(total), style: TextStyles.amountLarge),
            _gap(4),
            Text(
              '${L10n.t('tabStock')}(${stocks.length})',
              style: TextStyles.caption,
            ),
          ],
        ),
      ),
      _gap(),
      _heading(L10n.t('analysisConcentration')),
      _gap(),
      _panel(
        Column(
          spacing: AppLayout.listItemGap,
          children: [
            for (final (stock, value) in stocks)
              _contribution(
                stock.companyName,
                value == null ? '—' : _money(value),
                complete && value != null ? value / amount : 0,
                weight: value == null ? '—' : weight(value),
              ),
          ],
        ),
      ),
    ];
    return _sections(wide, overview, [
      if (market.length != 1) ...[
        _heading(L10n.t('analysisMarketDistribution')),
        _gap(),
      ],
      _panel(
        Column(
          spacing: AppLayout.listItemGap,
          children: [
            for (final entry in market.entries)
              _line(
                MarketUtil.marketLabel(entry.key),
                weight(entry.value),
                sensitive: true,
              ),
          ],
        ),
      ),
      _gap(),
      _heading(L10n.t('analysisProfitBreakdown')),
      _gap(),
      _panel(
        Column(
          spacing: AppLayout.listItemGap,
          children: [
            _line(
              L10n.t('assetFloatProfitLabel'),
              _total(profit, signed: true),
              sensitive: true,
              color: profit.amount >= 0 ? AppColors.rise : AppColors.fall,
            ),
            _line(
              L10n.t('dividendTotalAfterTax'),
              _total(dividends),
              sensitive: true,
              color: AppColors.warning,
            ),
            _line(L10n.t('analysisFees'), _total(fees), sensitive: true),
          ],
        ),
      ),
      _gap(),
      Text(L10n.t('analysisHoldingsNotice'), style: TextStyles.caption),
      if (total.missing > 0 ||
          profit.missing > 0 ||
          fees.missing > 0 ||
          dividends.missing > 0) ...[
        _gap(),
        Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
      ],
    ]);
  }

  Future<void> _showDetail(StockModel stock, DividendAnnouncement row) =>
      showDividendAnnouncementDetails(
        context,
        stock: stock,
        row: row,
        records: widget.operations[stock.symbol] ?? [],
        dividends: _receipts(stock),
        currency: widget.currency,
        initialEstimate: _overrides[row.id],
        onRegister: widget.onRegister,
        onEstimateChanged: (value) {
          if (mounted) setState(() => _overrides[row.id] = value);
        },
      );

  void showAddDividendPicker() {
    showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => AppActionSheet(
        title: L10n.t('analysisSelectStock'),
        child: AppOptionList(
          children: [
            for (final stock in widget.stocks)
              appOptionTile(
                leading: SizedBox(
                  width: 32,
                  height: 32,
                  child: StockLogo(stock: stock),
                ),
                title: Text(stock.companyName),
                subtitle: Text(stock.symbol),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onRegister(stock, null);
                },
              ),
          ],
        ),
      ),
    );
  }
}
