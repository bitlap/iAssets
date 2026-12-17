import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../l10n/l10n.dart';
import '../../models/deposit_term.dart';
import '../../models/dividend_announcement.dart';
import '../../models/stock_model.dart';
import '../../services/deposit_reminders.dart';
import '../../services/dividend_announcement_service.dart';
import '../../services/privacy_service.dart';
import '../../services/serde/closed_position.dart';
import '../../services/settings_service.dart';
import '../../utils/annual_income.dart';
import '../../utils/center_toast.dart';
import '../../utils/currency_util.dart';
import '../../utils/date_time_util.dart';
import '../../utils/dividend_analysis.dart';
import '../../utils/market_util.dart';
import '../asset/asset_style.dart';
import '../asset/term_sheet.dart';
import '../common/action_sheet.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_menu_selection.dart';
import '../common/app_option_tile.dart';
import '../common/app_ui.dart';
import '../common/currency_selector.dart';
import '../common/demo_scope.dart';
import '../common/detail_panel.dart';
import '../common/empty_state_widget.dart';
import '../common/floating_bottom_bar.dart';
import '../common/form_sheet.dart';
import '../common/monthly_amount_chart.dart';
import '../common/portfolio_panes.dart';
import '../common/sensitive_text.dart';
import '../common/sliver_empty_state.dart';
import '../dividend/dividend_announcement_sheet.dart';
import '../dividend/global_dividend_page.dart';
import '../stock/stock_logo.dart';
import 'income_review_sheet.dart';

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
  IncomeSource _annualSource = IncomeSource.all;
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
  IncomeSource _source = IncomeSource.all;
  void showCalendar() => setState(() {
    _tab = 0;
    _source = IncomeSource.all;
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
        if (terms.isEmpty) _source = IncomeSource.all;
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
      _source = _terms.isEmpty ? IncomeSource.all : IncomeSource.interest;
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
    if (oldWidget.currency != widget.currency) _selectedMonth = null;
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

  ConvertedTotal _sum(Iterable<(double?, String?)> values) =>
      convertedTotal(values, widget.currency);

  String _total(ConvertedTotal total, {bool signed = false}) {
    final money = CurrencyUtil.formatMoney(
      total.amount,
      widget.currency,
      showPositiveSign: signed,
    );
    return total.missing > 0 ? '$money *' : money;
  }

  double _textWidth(BuildContext context, String label, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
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
              final fits = labels.every(
                (label) =>
                    _textWidth(context, label, TextStyles.filterLabel) + 16 <=
                    width,
              );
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
  Widget _metric(
    String label,
    String value,
    String hint,
    Color color, {
    String? change,
  }) => _panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyles.caption),
        _gap(AppLayout.listItemGap),
        SensitiveText(
          value,
          style: TextStyles.headline.copyWith(color: color),
          fitWidth: true,
        ),
        if (hint.isNotEmpty) ...[
          _gap(4),
          if (change == null)
            Text(hint, style: TextStyles.caption)
          else
            Wrap(
              spacing: 4,
              children: [
                Text(hint, style: TextStyles.caption),
                SensitiveText(
                  change,
                  style: TextStyles.caption.copyWith(color: AppColors.accent),
                ),
              ],
            ),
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
    final dividends = _source != IncomeSource.interest;
    final combined = _terms.isNotEmpty && _source != IncomeSource.dividend;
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
    final outstanding = _unrecorded;
    final events = dividends
        ? outstanding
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
    final review = <IncomeReviewItem>[
      for (final (stock, event) in outstanding)
        if (event.announcementConfirmed &&
            event.paymentDate != null &&
            DateUtils.dateOnly(event.paymentDate!).isBefore(today) &&
            _shares(stock, event) != 0)
          (
            date: event.paymentDate!,
            source: IncomeSource.dividend,
            row: (_) => _reviewDividend(stock, event),
            open: () => _showDetail(stock, event),
          ),
      for (final term in _terms)
        if (!term.paid && DateUtils.dateOnly(term.date).isBefore(today))
          (
            date: term.date,
            source: IncomeSource.interest,
            row: (_) => _termRow(term, review: true),
            open: () => _openTerm(term),
          ),
    ]..sort((a, b) => a.date.compareTo(b.date));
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
          _incomeTotal(received),
          received.missing > 0
              ? check(received.missing)
              : combined
              ? ''
              : L10n.t('analysisAfterTax'),
          AppColors.warning,
        ),
        _metric(
          L10n.t(combined ? 'incomePending' : 'analysisAnnounced'),
          _incomeTotal(forecast),
          forecast.missing > 0
              ? check(forecast.missing)
              : combined
              ? ''
              : L10n.t('analysisBeforeTax'),
          AppColors.accent,
        ),
      ),
      if (review.isNotEmpty) ...[
        _gap(),
        InkWell(
          key: const ValueKey('income-review'),
          onTap: () => showIncomeReview(context, review),
          child: _panel(
            Row(
              children: [
                const Icon(
                  Icons.update_rounded,
                  size: 21,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    L10n.t('incomeReviewTitle'),
                    style: TextStyles.subtitle,
                  ),
                ),
                Text(
                  _count(review.length),
                  style: TextStyles.subtitle.copyWith(color: AppColors.accent),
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

  String _count(int n) => L10n.t('incomeEntryCount').replaceAll(
    '{n}',
    CurrencyUtil.formatDecimal(n.toDouble(), digits: 0, grouped: true),
  );

  Widget _termCard(DepositTerm term) => InkWell(
    key: ValueKey('income-${term.id}'),
    onTap: () => _openTerm(term),
    child: _panel(_termRow(term)),
  );

  Widget _termRow(DepositTerm term, {bool review = false}) {
    final deposit = term.deposit;
    return _incomeRow(
      icon: Container(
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
      title: deposit.name.isEmpty ? L10n.t('timeDeposit') : deposit.name,
      date: review
          ? "${L10n.t('incomeMaturity')} ${AppDateTime.regionalDate(term.date)}"
          : '${_date(term.date)} · ${deposit.currency}',
      amount: _money(term.amount, deposit.currency),
      caption: L10n.t(
        term.paid
            ? 'incomeActual'
            : review
            ? 'incomeExpectedInterest'
            : 'depositAtMaturity',
      ),
      paid: term.paid,
    );
  }

  Widget _reviewDividend(StockModel stock, DividendAnnouncement row) {
    final gross = _gross(stock, row);
    return _incomeRow(
      icon: _stockIcon(stock),
      title: stock.companyName,
      date:
          "${L10n.t('analysisPaymentDate')} ${AppDateTime.regionalDate(row.paymentDate!)}",
      amount: gross == null ? '—' : _money(gross, row.currency),
      caption: L10n.t('analysisBeforeTax'),
      paid: false,
    );
  }

  Widget _incomeRow({
    required Widget icon,
    required String title,
    required String date,
    required String amount,
    required String caption,
    required bool paid,
  }) => Row(
    children: [
      icon,
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Expanded(child: Text(title, style: TextStyles.subtitle)),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: SensitiveText(
                      amount,
                      fitWidth: true,
                      textAlign: TextAlign.end,
                      style: TextStyles.subtitle.copyWith(
                        color: paid ? AppColors.warning : AppColors.accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            _gap(4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Expanded(flex: 3, child: Text(date, style: TextStyles.caption)),
                Expanded(
                  flex: 2,
                  child: Text(
                    caption,
                    style: TextStyles.caption,
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      Icon(Icons.chevron_right, size: 18, color: AppColors.textSecondary),
    ],
  );

  Widget _monthBar() {
    final options = {
      for (final source in IncomeSource.values) source: source.label,
    };
    final picker = PopupMenuButton<IncomeSource>(
      key: const ValueKey('income-filter'),
      constraints: const BoxConstraints(minWidth: 112, maxWidth: 400),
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
        // 两个 48pt 的月份按钮和 16pt 展开图标。来源按实际宽度排版，
        // 避免与月份等分剩余空间，导致双位数月份换行。
        final needed =
            112 +
            _textWidth(context, month, TextStyles.subtitle) +
            math.max(
              64,
              _textWidth(
                    context,
                    L10n.t('analysisToday'),
                    TextStyles.subtitle,
                  ) +
                  24,
            ) +
            (_terms.isEmpty
                ? 0
                : 28 +
                      _textWidth(
                        context,
                        options[_source]!,
                        TextStyles.body13Bold,
                      ));
        final split = needed > box.maxWidth;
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
                  if (_terms.isNotEmpty) ...[const SizedBox(width: 8), picker],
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

  Widget _dot(Color color, {double size = 4}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
  Widget _stockIcon(StockModel stock) => SizedBox.square(
    dimension: 34,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: StockLogo(stock: stock),
    ),
  );
  Widget _stockTitle(StockModel stock, Widget trailing) => Row(
    children: [
      _stockIcon(stock),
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
        _source == IncomeSource.all &&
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

  String _yearLabel(int year) =>
      DateFormat.y(L10n.intlLocale).format(DateTime(year));
  String _monthLabel(int month) =>
      DateFormat.MMM(L10n.intlLocale).format(DateTime(_year, month));

  Widget _annualFilters(List<int> years) {
    void update(VoidCallback change) => setState(() {
      change();
      _selectedMonth = null;
    });
    final fields = [
      AppFilterDropdown<int>(
        value: _year,
        items: [
          for (final year in years)
            DropdownMenuItem(value: year, child: Text(_yearLabel(year))),
        ],
        onChanged: (value) {
          if (value != null) update(() => _year = value);
        },
      ),
      AppFilterDropdown<IncomeSource>(
        key: const ValueKey('annual-source'),
        wrapSelectedLabel: true,
        value: _annualSource,
        items: [
          for (final item in IncomeSource.values)
            DropdownMenuItem(value: item, child: Text(item.label)),
        ],
        onChanged: (value) {
          if (value != null) update(() => _annualSource = value);
        },
      ),
      if (_annualSource == IncomeSource.dividend)
        AppFilterDropdown<PositionScope>(
          value: _scope,
          items: [
            for (final item in PositionScope.values)
              DropdownMenuItem(value: item, child: Text(item.label)),
          ],
          onChanged: (value) {
            if (value != null) update(() => _scope = value);
          },
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        const gap = AppLayout.sectionGap;
        final width =
            (box.maxWidth - gap * (fields.length - 1)) / fields.length;
        final labels = [
          _yearLabel(_year),
          _annualSource.label,
          if (fields.length == 3) _scope.label,
        ];
        final fits = labels.every(
          (label) =>
              _textWidth(context, label, TextStyles.body13) + 54 <= width,
        );
        if (!fits) return Column(spacing: gap, children: fields);
        return Row(
          spacing: gap,
          children: [for (final field in fields) Expanded(child: field)],
        );
      },
    );
  }

  String _incomeTotal(ConvertedTotal total) =>
      total.missing > 0 && total.counted == 0 ? '—' : _total(total);

  Widget _annual(bool wide) {
    final today = DateUtils.dateOnly(DateTime.now());
    final all = _annualSource == IncomeSource.all;
    final dividend = _annualSource == IncomeSource.dividend;
    final interest = _annualSource == IncomeSource.interest;
    final records = _records;
    final paid = _terms
        .where((t) => t.paid && !DateUtils.dateOnly(t.date).isAfter(today))
        .toList();
    final years = {
      _year,
      today.year,
      ...records.map((e) => e.$2.date.year),
      ...paid.map((t) => t.date.year),
      for (final (_, event) in _announcements)
        if (event.paymentDate != null && event.paymentDate!.year <= today.year)
          event.paymentDate!.year,
    }.toList()..sort((a, b) => b.compareTo(a));
    final stats = AnnualIncome(
      year: _year,
      today: today,
      currency: widget.currency,
    );
    final month = _selectedMonth;
    bool detailDate(DateTime d) =>
        d.year == _year && (month == null || d.month == month + 1);
    final groups =
        <
          (String, String, String),
          ({String name, List<DividendRecord> records})
        >{};
    if (!interest) {
      for (final (stock, record) in records) {
        if (dividend && !_scope.includes(stock)) continue;
        stats.add(
          record.date,
          record.afterTaxAmount,
          record.currency,
          isInterest: false,
        );
        if (dividend && detailDate(record.date)) {
          final key = (stock.marketType, stock.symbol, stock.secid);
          final group = groups.putIfAbsent(
            key,
            () => (name: stock.companyName, records: []),
          );
          group.records.add(record);
        }
      }
    }
    if (!dividend) {
      for (final term in paid) {
        stats.add(
          term.date,
          term.amount,
          term.deposit.currency,
          isInterest: true,
        );
      }
    }
    final contributions = [
      for (final group in groups.values)
        (
          group.name,
          _sum(group.records.map((r) => (r.afterTaxAmount, r.currency))),
        ),
    ]..sort((a, b) => b.$2.amount.compareTo(a.$2.amount));
    final receipts = paid.where((t) => interest && detailDate(t.date)).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final forecast = _sum([
      if (dividend && _scope != PositionScope.closed)
        for (final (stock, event) in _unrecorded)
          if (event.announcementConfirmed && event.paymentDate?.year == _year)
            (_gross(stock, event), event.currency),
    ]);
    final error = !dividend && _termError;
    final change = error ? null : stats.changePercent;
    final rate = change == null
        ? '—'
        : "${change > 0 ? '+' : ''}${CurrencyUtil.formatDecimal(change)}%";
    final range = stats.months == 1
        ? _monthLabel(1)
        : (L10n.currentLang.startsWith('zh') || L10n.currentLang == 'ja')
        ? '1–${_monthLabel(stats.months)}'
        : '${_monthLabel(1)}–${_monthLabel(stats.months)}';
    final overview = <Widget>[
      _annualFilters(years),
      _gap(),
      if (error)
        TextButton(
          onPressed: reloadTerms,
          child: Text(L10n.t('activityRetry')),
        ),
      _metrics(
        _metric(
          L10n.t(stats.current ? 'incomeThisYear' : 'analysisAnnualReceived'),
          _incomeTotal(stats.total),
          L10n.t('incomeYoY'),
          AppColors.warning,
          change: rate,
        ),
        _metric(
          L10n.t('incomeMonthlyAverage'),
          _incomeTotal(stats.average),
          stats.current ? "$range · ${L10n.t('incomeIncludesCurrent')}" : range,
          AppColors.textPrimary,
        ),
      ),
      _gap(),
      _annualChart(stats, forecast, receipts.length),
    ];
    final historyTitle = L10n.t('incomeHistory');
    final through = stats.current
        ? L10n.t(
            'incomeThrough',
          ).replaceAll('{date}', DateFormat.MMMd(L10n.intlLocale).format(today))
        : null;
    final selectedTotal = month == null ? stats.total : stats.monthly[month];
    final hasData = all
        ? stats.history.isNotEmpty
        : dividend
        ? contributions.isNotEmpty
        : receipts.isNotEmpty;
    final content = <Widget>[
      if (all)
        _heading(
          historyTitle,
          trailing: through == null
              ? null
              : Flexible(
                  child: Text(
                    through,
                    textAlign: TextAlign.end,
                    style: TextStyles.caption,
                  ),
                ),
        )
      else
        _heading(
          dividend
              ? L10n.t('analysisContribution')
              : month == null
              ? L10n.t('incomeDetails')
              : L10n.t(
                  'incomeMonthDetails',
                ).replaceAll('{month}', _monthLabel(month + 1)),
          trailing: Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: InkWell(
                key: const ValueKey('annual-history'),
                onTap: () => _showHistory(stats, through, error),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          L10n.t('incomeSamePeriod'),
                          style: TextStyles.body13Bold.copyWith(
                            color: AppColors.accent,
                          ),
                          textAlign: TextAlign.end,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        size: 18,
                        color: AppColors.accent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      if (all) _gap(),
      if (hasData && all) _panel(_historyRows(stats)),
      if (hasData && dividend)
        _panel(
          Column(
            spacing: 8,
            children: [
              for (final (name, total) in contributions)
                _contribution(
                  name,
                  _incomeTotal(total),
                  selectedTotal.amount > 0
                      ? total.amount / selectedTotal.amount
                      : 0,
                ),
            ],
          ),
        ),
      if (interest)
        for (final term in receipts) ...[_termCard(term), _gap(4)],
    ];
    return _sections(
      wide,
      overview,
      content,
      empty: hasData ? null : _annualEmpty(dividend: dividend),
      footer: [
        if (interest)
          Text(L10n.t('incomeInterestOnly'), style: TextStyles.caption),
        _gap(),
        Text(L10n.t('analysisCurrentRates'), style: TextStyles.caption),
        if (error ||
            stats.history.values.any((e) => e.missing > 0) ||
            forecast.missing > 0) ...[
          _gap(),
          Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
        ],
      ],
    );
  }

  Widget _annualEmpty({bool dividend = false}) => EmptyStateWidget(
    icon: Icons.payments_outlined,
    title: L10n.t(dividend ? 'recordsEmptyDiv' : 'profitNoData'),
  );

  Future<void> _showHistory(AnnualIncome stats, String? through, bool error) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => AppFormSheet(
          title: L10n.t('incomeHistory'),
          subtitle: through,
          onClose: () => Navigator.pop(context),
          child: AppSheetBody(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                _historyRows(stats),
                Text(L10n.t('analysisCurrentRates'), style: TextStyles.caption),
                if (error || stats.history.values.any((e) => e.missing > 0))
                  Text(
                    L10n.t('analysisPartialData'),
                    style: TextStyles.caption,
                  ),
              ],
            ),
          ),
        ),
      );

  Widget _historyRows(AnnualIncome stats) {
    if (stats.history.isEmpty) return _annualEmpty();
    final years = stats.history.keys.toList()..sort((a, b) => b.compareTo(a));
    final max = stats.history.values.fold(
      0.0,
      (value, item) => math.max(value, item.amount),
    );
    return Column(
      spacing: 8,
      children: [
        for (final year in years) ...[
          if (year != years.first) const AppDivider(height: 1),
          _contribution(
            _yearLabel(year),
            _incomeTotal(stats.history[year]!),
            max > 0 ? stats.history[year]!.amount / max : 0,
          ),
        ],
      ],
    );
  }

  Widget _annualChart(AnnualIncome stats, ConvertedTotal forecast, int count) {
    final all = _annualSource == IncomeSource.all;
    final interest = _annualSource == IncomeSource.interest;
    final month = _selectedMonth;
    final label = month == null ? '' : _monthLabel(month + 1);
    const teal = Color(0xFF00B897);
    final color = interest ? teal : AppColors.accent;
    Widget summary(
      String title,
      String amount, {
      Color? dot,
      Color? textColor,
    }) => Column(
      children: [
        const AppDivider(height: 1),
        _gap(6),
        Row(
          children: [
            if (dot != null) ...[_dot(dot, size: 7), const SizedBox(width: 6)],
            Expanded(child: Text(title, style: TextStyles.body13)),
            const SizedBox(width: 6),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: SensitiveText(
                  amount,
                  fitWidth: true,
                  textAlign: TextAlign.end,
                  style: TextStyles.body13.copyWith(color: textColor),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          _heading(
            L10n.t('analysisMonthly'),
            trailing: month == null
                ? Text(widget.currency, style: TextStyles.caption)
                : Flexible(
                    child: SensitiveText(
                      '$label  ${_incomeTotal(stats.monthly[month])}',
                      style: TextStyles.body13Bold.copyWith(color: color),
                      textAlign: TextAlign.end,
                      fitWidth: true,
                    ),
                  ),
          ),
          MonthlyAmountChart(
            year: _year,
            selectedMonth: month,
            onSelected: (i) =>
                setState(() => _selectedMonth = month == i ? null : i),
            values: [for (final item in stats.monthly) item.amount],
            amounts: [for (final item in stats.monthly) _incomeTotal(item)],
            color: color,
            upperValues: all
                ? [for (final item in stats.interestByMonth) item.amount]
                : null,
            upperColor: teal,
          ),
          if (!interest)
            summary(
              L10n.t('incomeNetDividends'),
              _incomeTotal(stats.dividends),
              dot: all ? AppColors.accent : null,
            ),
          if (all || interest)
            summary(
              L10n.t('incomeTermInterest'),
              _incomeTotal(stats.interest),
              dot: all ? teal : null,
            )
          else
            summary(
              "${L10n.t('analysisAnnounced')} · ${L10n.t('analysisBeforeTax')}",
              _incomeTotal(forecast),
              textColor: AppColors.accent,
            ),
          if (interest)
            summary(
              month == null
                  ? L10n.t('analysisRecorded')
                  : L10n.t('incomeMonthRecorded').replaceAll('{month}', label),
              _count(count),
            ),
        ],
      ),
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
