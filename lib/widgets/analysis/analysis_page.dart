import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_config.dart';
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
import '../dividend/global_dividend_page.dart';
import '../common/app_borders.dart';
import '../common/app_colors.dart';
import '../common/app_filter_dropdown.dart';
import '../common/app_number_field.dart';
import '../common/app_ui.dart';
import '../common/currency_selector.dart';
import '../common/empty_state_widget.dart';
import '../common/floating_bottom_bar.dart';
import '../common/form_sheet.dart';
import '../common/sensitive_text.dart';
import '../common/sliver_empty_state.dart';
import '../stock/stock_entry_header.dart';
import '../stock/stock_logo.dart';
import '../../utils/center_toast.dart';

/// 派息日历、实际到账统计和持仓分析；公告从不写入资产或实际股息记录。
class AnalysisPage extends StatefulWidget {
  final List<StockModel> stocks;
  final Map<String, List<OperationRecord>> operations;
  final Map<String, List<DividendRecord>> dividends;
  final String currency;
  final bool active;
  final ValueChanged<String> onCurrencyChanged;
  final void Function(StockModel, DividendRecord?) onRegister;
  final DividendAnnouncementService? service;
  final ValueChanged<DateTime>? onDataUpdated;
  final Future<void> Function()? onRefreshRecords;
  const AnalysisPage({
    super.key,
    required this.stocks,
    required this.operations,
    required this.dividends,
    required this.currency,
    required this.active,
    required this.onCurrencyChanged,
    required this.onRegister,
    this.service,
    this.onDataUpdated,
    this.onRefreshRecords,
  });
  @override
  State<AnalysisPage> createState() => AnalysisPageState();
}

class AnalysisPageState extends State<AnalysisPage>
    with AutomaticKeepAliveClientMixin {
  late final DividendAnnouncementService _service =
      widget.service ?? DividendAnnouncementService();
  final Map<String, DividendAnnouncementResult> _results = {};
  Map<String, DividendEstimateOverride> _overrides = {};
  int _tab = 0, _request = 0;
  bool _loading = false;
  DateTime _selected = DateUtils.dateOnly(DateTime.now());
  late DateTime _month = DateTime(_selected.year, _selected.month);
  int _year = DateTime.now().year;
  int? _upcomingDays = 30;
  final _monthTooltips = List.generate(12, (_) => GlobalKey<TooltipState>());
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
    unawaited(_loadOverrides());
    if (widget.active) unawaited(refresh());
  }

  Future<void> _loadOverrides() async {
    final values = await SettingsService.getDividendEstimates();
    if (mounted) setState(() => _overrides = values);
  }

  @override
  void didUpdateWidget(AnalysisPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        (!oldWidget.active || _requestedStocks != _signature) &&
        !_loading) {
      unawaited(refresh());
    }
  }

  Future<void> refresh({bool force = false}) async {
    if (_loading) return;
    final generation = ++_request;
    final stocks = widget.stocks.toList();
    _requestedStocks = _signature;
    setState(() => _loading = true);
    try {
      // 每批最多三个证券请求，避免持仓较多时同时打满公开接口。
      for (var i = 0; i < stocks.length; i += 3) {
        final batch = stocks.skip(i).take(3);
        final values = await Future.wait(
          batch.map(
            (s) async => (s.symbol, await _service.fetch(s, force: force)),
          ),
        );
        if (!mounted || generation != _request) return;
        setState(() {
          for (final value in values) {
            _results[value.$1] = value.$2;
          }
        });
        for (final value in values) {
          final requestedAt = value.$2.requestedAt;
          if (requestedAt != null &&
              (_lastDataRequest == null ||
                  requestedAt.isAfter(_lastDataRequest!))) {
            _lastDataRequest = requestedAt;
            widget.onDataUpdated?.call(requestedAt);
          }
        }
      }
      if (force && mounted && generation == _request) {
        final failed = _results.values.any(
          (r) =>
              r.status == DividendSourceStatus.failed ||
              r.status == DividendSourceStatus.cached,
        );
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
    if (widget.service == null) _service.dispose();
    super.dispose();
  }

  List<(StockModel, DividendAnnouncement)> get _announcements => [
    for (final stock in widget.stocks)
      for (final row
          in _results[stock.symbol]?.announcements ?? <DividendAnnouncement>[])
        (stock, row),
  ];
  List<(StockModel, DividendRecord)> get _records => [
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
  String _number(double value) => CurrencyUtil.formatDecimal(value, digits: 4);
  double? _shares(StockModel stock, DividendAnnouncement row) =>
      dividendReferenceShares(
        stock,
        widget.operations[stock.symbol] ?? [],
        row,
        _overrides[row.id],
      );
  bool _recorded(DividendAnnouncement row) =>
      dividendAlreadyRecorded(row, widget.dividends[row.symbol] ?? []);
  double? _gross(StockModel stock, DividendAnnouncement row) {
    final shares = _shares(stock, row);
    return shares == null || !row.hasCashAmount ? null : row.amount! * shares;
  }

  (double, bool) _sum(Iterable<(double?, String?)> values) {
    var total = 0.0, missing = false;
    for (final (amount, currency) in values) {
      final converted = amount == null || currency == null
          ? null
          : CurrencyUtil.tryConvertCurrency(amount, currency, widget.currency);
      if (converted == null) {
        missing = true;
      } else {
        total += converted;
      }
    }
    return (total, missing);
  }

  String _total((double, bool) total, {bool signed = false}) {
    final money = CurrencyUtil.formatMoney(
      total.$1,
      widget.currency,
      showPositiveSign: signed,
    );
    return total.$2 ? '$money *' : money;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tabs = Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final entry in [
                  'analysisCalendar',
                  'analysisHoldings',
                  'analysisAnnual',
                  'dividendOverviewTitle',
                ].indexed) ...[
                  if (entry.$1 > 0) const SizedBox(width: 8),
                  FilterPill(
                    label: L10n.t(entry.$2),
                    selected: _tab == entry.$1,
                    onTap: () => setState(() => _tab = entry.$1),
                  ),
                ],
              ],
            ),
          ),
        ),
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
              RefreshIndicator(
                onRefresh: () => refresh(force: true),
                color: AppColors.accent,
                backgroundColor: AppColors.surface,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (widget.stocks.isEmpty)
                      SliverEmptyState(
                        bottomInset: FloatingBottomBar.contentInset(context),
                        child: EmptyStateWidget(
                          icon: Icons.insights_outlined,
                          title: L10n.t('homeEmptyTitle'),
                          subtitle: L10n.t('analysisNoStocksHint'),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverList.list(
                          children: [
                            ...(_tab == 0
                                ? _calendar()
                                : _tab == 2
                                ? _annual()
                                : _holdings()),
                            SizedBox(
                              height: FloatingBottomBar.contentInset(context),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              GlobalDividendPage(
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
            _gap(4),
            Text(hint, style: TextStyles.caption),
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

  List<Widget> _calendar() {
    final actual = _records
        .where((e) => _sameMonth(e.$2.date, _month))
        .toList();
    final pending = _announcements
        .where(
          (e) =>
              e.$2.announcementConfirmed &&
              e.$2.paymentDate != null &&
              _sameMonth(e.$2.paymentDate!, _month) &&
              !_recorded(e.$2),
        )
        .toList();
    final received = _sum(
      actual.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
    );
    final forecast = _sum(
      pending.map((e) => (_gross(e.$1, e.$2), e.$2.currency)),
    );
    final selectedRecords = actual
        .where((e) => _sameDay(e.$2.date, _selected))
        .toList();
    final selectedEvents = _announcements
        .where(
          (e) =>
              !_recorded(e.$2) &&
              e.$2.calendarDate != null &&
              _sameDay(e.$2.calendarDate!, _selected),
        )
        .toList();
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming =
        _announcements
            .where(
              (e) =>
                  !_recorded(e.$2) &&
                  isUpcomingDividendDate(
                    e.$2.calendarDate,
                    today,
                    _upcomingDays,
                  ) &&
                  !_sameDay(e.$2.calendarDate!, _selected),
            )
            .toList()
          ..sort((a, b) => a.$2.calendarDate!.compareTo(b.$2.calendarDate!));
    final hasProblems = widget.stocks.any(
      (s) => {
        DividendSourceStatus.failed,
        DividendSourceStatus.unsupported,
        DividendSourceStatus.cached,
      }.contains(_results[s.symbol]?.status),
    );
    return [
      _metrics(
        _metric(
          L10n.t('analysisReceived'),
          _total(received),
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
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: L10n.t('analysisPreviousMonth'),
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      DateFormat.yMMMM(L10n.intlLocale).format(_month),
                      style: TextStyles.sectionTitle,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _selected = DateUtils.dateOnly(DateTime.now());
                    _month = DateTime(_selected.year, _selected.month);
                  }),
                  child: Text(L10n.t('analysisToday')),
                ),
                IconButton(
                  tooltip: L10n.t('analysisNextMonth'),
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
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
              Row(
                children: [
                  for (var day = 0; day < 7; day++)
                    Expanded(
                      child: _day(week * 7 + day - (_month.weekday - 1) + 1),
                    ),
                ],
              ),
            _gap(4),
            Wrap(
              spacing: AppLayout.sectionGap,
              runSpacing: AppLayout.listItemGap,
              alignment: WrapAlignment.center,
              children: [
                _legend(L10n.t('analysisReceived'), AppColors.warning),
                _legend(L10n.t('analysisAnnounced'), AppColors.accent),
              ],
            ),
          ],
        ),
      ),
      _gap(),
      _heading(DateFormat.yMMMMEEEEd(L10n.intlLocale).format(_selected)),
      _gap(),
      if (selectedRecords.isNotEmpty || selectedEvents.isNotEmpty)
        _cardList([
          for (final (stock, row) in selectedRecords) _recordCard(stock, row),
          for (final (stock, row) in selectedEvents)
            _announcementCard(stock, row),
        ]),
      if (selectedRecords.isEmpty && selectedEvents.isEmpty)
        EmptyStateWidget(
          icon: Icons.event_available_outlined,
          title: L10n.t('analysisNoEvents'),
        ),
      _gap(),
      _heading(L10n.t('analysisUpcoming')),
      _gap(),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (index, entry) in <(int?, String)>[
              (7, 'profitRange7d'),
              (30, 'profitRange30d'),
              (180, 'profitRange180d'),
              (null, 'marketAll'),
            ].indexed) ...[
              if (index > 0) const SizedBox(width: AppLayout.sectionGap),
              FilterPill(
                key: ValueKey('upcoming-range-${entry.$1 ?? 'all'}'),
                label: L10n.t(entry.$2),
                selected: _upcomingDays == entry.$1,
                onTap: () => setState(() => _upcomingDays = entry.$1),
              ),
            ],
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
          child: _cardList([
            for (final (stock, row) in upcoming) _announcementCard(stock, row),
          ]),
        )
      else
        EmptyStateWidget(
          icon: Icons.event_available_outlined,
          title: L10n.t('profitNoData'),
        ),
      if (received.$2 || forecast.$2) ...[
        _gap(),
        Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
      ],
      if (hasProblems) ...[_gap(), _sourceStatus()],
      _gap(),
      Text(L10n.t('analysisDataNotice'), style: TextStyles.caption),
    ];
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
  Widget _day(int number) {
    if (number < 1 ||
        number > DateUtils.getDaysInMonth(_month.year, _month.month)) {
      return const SizedBox(height: 44);
    }
    final date = DateTime(_month.year, _month.month, number),
        selected = _selected.day == number;
    final actual = _records.any((e) => _sameDay(e.$2.date, date));
    final announced = _announcements.any(
      (e) =>
          !_recorded(e.$2) &&
          e.$2.calendarDate != null &&
          _sameDay(e.$2.calendarDate!, date),
    );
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
            }.contains(_results[stock.symbol]?.status))
              _line(
                stock.symbol,
                L10n.t(switch (_results[stock.symbol]!.status) {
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

  List<Widget> _annual() {
    final records = _records.where((e) => e.$2.date.year == _year).toList();
    final total = _sum(
      records.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
    );
    final pending = _announcements.where(
      (e) =>
          e.$2.announcementConfirmed &&
          e.$2.paymentDate?.year == _year &&
          !_recorded(e.$2),
    );
    final forecast = _sum(
      pending.map((e) => (_gross(e.$1, e.$2), e.$2.currency)),
    );
    final years = {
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
    final maxValue = monthly.fold<double>(1, (v, e) => math.max(v, e.$1));
    final contributors = [
      for (final stock in widget.stocks)
        (
          stock,
          _sum(
            records
                .where((e) => e.$1.symbol == stock.symbol)
                .map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
          ),
        ),
    ]..sort((a, b) => b.$2.$1.compareTo(a.$2.$1));
    return [
      AppFilterDropdown<int>(
        value: _year,
        items: [
          for (final year in years)
            DropdownMenuItem(
              value: year,
              child: Text(DateFormat.y(L10n.intlLocale).format(DateTime(year))),
            ),
        ],
        onChanged: (value) {
          if (value != null) setState(() => _year = value);
        },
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
              trailing: Text(widget.currency, style: TextStyles.caption),
            ),
            _gap(AppLayout.listItemGap),
            // 点按整列，在柱顶附近显示月份和金额；隐藏金额时不显示浮层或高度。
            ValueListenableBuilder<bool>(
              valueListenable: _hiddenAmounts,
              builder: (context, hidden, _) => Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < 12; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        label:
                            '${DateFormat.MMMM(L10n.intlLocale).format(DateTime(_year, i + 1))}: ${hidden ? '••••' : _total(monthly[i])}',
                        child: InkWell(
                          key: ValueKey('monthly-bar-$i'),
                          onTap: hidden
                              ? null
                              : () {
                                  Tooltip.dismissAllToolTips();
                                  _monthTooltips[i].currentState
                                      ?.ensureTooltipVisible();
                                },
                          child: Column(
                            children: [
                              SizedBox(
                                height: 100,
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Tooltip(
                                    key: _monthTooltips[i],
                                    message: hidden
                                        ? ''
                                        : '${DateFormat.yMMMM(L10n.intlLocale).format(DateTime(_year, i + 1))}\n${_total(monthly[i])}',
                                    triggerMode: TooltipTriggerMode.manual,
                                    preferBelow: false,
                                    verticalOffset:
                                        monthly[i].$1 / maxValue * 50 + 8,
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
                                    child: Container(
                                      width: 12,
                                      height: hidden
                                          ? 0
                                          : monthly[i].$1 / maxValue * 100,
                                      decoration: BoxDecoration(
                                        color: AppColors.accent,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              _gap(AppLayout.listItemGap),
                              Text(
                                NumberFormat.decimalPattern(
                                  L10n.intlLocale,
                                ).format(i + 1),
                                style: TextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _gap(AppLayout.listItemGap),
            Text(L10n.t('analysisAfterTax'), style: TextStyles.caption),
          ],
        ),
      ),
      _gap(),
      _heading(L10n.t('analysisContribution')),
      _gap(),
      if (contributors.every((e) => e.$2.$1 == 0))
        EmptyStateWidget(
          icon: Icons.payments_outlined,
          title: L10n.t('recordsEmptyDiv'),
        )
      else
        _panel(
          Column(
            spacing: AppLayout.listItemGap,
            children: [
              for (final (stock, value) in contributors.where(
                (e) => e.$2.$1 > 0,
              ))
                _contribution(
                  stock.companyName,
                  _total(value),
                  total.$1 > 0 ? value.$1 / total.$1 : 0,
                ),
            ],
          ),
        ),
      _gap(),
      Text(L10n.t('analysisCurrentRates'), style: TextStyles.caption),
      if (total.$2 || forecast.$2) ...[
        _gap(),
        Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
      ],
    ];
  }

  ValueListenable<bool> get _hiddenAmounts =>
      PrivacyService.instance.hideAmounts;
  Widget _contribution(String label, String value, double ratio) => Column(
    children: [
      _line(label, value, sensitive: true),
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

  List<Widget> _holdings() {
    final stocks = widget.stocks.where((stock) => stock.shares > 0).toList()
      ..sort(
        (a, b) =>
            (CurrencyUtil.tryConvertCurrency(
                      b.totalValue,
                      b.currency,
                      widget.currency,
                    ) ??
                    0)
                .compareTo(
                  CurrencyUtil.tryConvertCurrency(
                        a.totalValue,
                        a.currency,
                        widget.currency,
                      ) ??
                      0,
                ),
      );
    final total = _sum(stocks.map((s) => (s.totalValue, s.currency)));
    final market = <String, double>{};
    for (final stock in stocks) {
      final value = CurrencyUtil.tryConvertCurrency(
        stock.totalValue,
        stock.currency,
        widget.currency,
      );
      if (value != null) {
        market.update(
          stock.marketType,
          (v) => v + value,
          ifAbsent: () => value,
        );
      }
    }
    final profit = _sum(stocks.map((s) => (s.profitLossAmount, s.currency)));
    final dividends = _sum(
      _records.map((e) => (e.$2.afterTaxAmount, e.$2.currency)),
    );
    final fees = _sum([
      for (final s in stocks)
        for (final r in widget.operations[s.symbol] ?? <OperationRecord>[])
          if (!r.isAdjustment) (r.fee, s.currency),
    ]);
    return [
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(L10n.t('analysisHoldings')),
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
            for (final s in stocks.take(3))
              _contribution(
                s.companyName,
                total.$1 > 0 && !total.$2
                    ? '${CurrencyUtil.formatDecimal((CurrencyUtil.tryConvertCurrency(s.totalValue, s.currency, widget.currency) ?? 0) / total.$1 * 100)}%'
                    : '—',
                total.$1 > 0 && !total.$2
                    ? (CurrencyUtil.tryConvertCurrency(
                                s.totalValue,
                                s.currency,
                                widget.currency,
                              ) ??
                              0) /
                          total.$1
                    : 0,
              ),
          ],
        ),
      ),
      _gap(),
      _heading(L10n.t('analysisMarketDistribution')),
      _gap(),
      _panel(
        Column(
          spacing: AppLayout.listItemGap,
          children: [
            for (final entry in market.entries)
              _line(
                MarketUtil.marketLabel(entry.key),
                total.$1 > 0 && !total.$2
                    ? '${CurrencyUtil.formatDecimal(entry.value / total.$1 * 100)}%'
                    : '—',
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
              color: profit.$1 >= 0 ? AppColors.rise : AppColors.fall,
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
      if (total.$2 || profit.$2 || fees.$2 || dividends.$2) ...[
        _gap(),
        Text(L10n.t('analysisPartialData'), style: TextStyles.caption),
      ],
    ];
  }

  Future<void> _openSource(BuildContext context, String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri != null &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
      if (context.mounted) CenterToast.error(context, L10n.t('proLinkError'));
    } catch (error) {
      if (context.mounted) {
        CenterToast.failure(context, error, message: L10n.t('proLinkError'));
      }
    }
  }

  Future<void> _showDetail(StockModel stock, DividendAnnouncement row) async {
    await showAppBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final shares = _shares(stock, row),
            gross = _gross(stock, row),
            override = _overrides[row.id];
        return AppFormSheet(
          title: L10n.t('analysisDetails'),
          onClose: () => Navigator.pop(ctx),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(AppFormSpacing.inset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  StockEntryHeader(stock: stock, currency: row.currency ?? '—'),
                  _gap(),
                  _panel(
                    Column(
                      spacing: AppLayout.listItemGap,
                      children: [
                        if (!row.announcementConfirmed)
                          Text(
                            L10n.t('analysisUnverified'),
                            style: TextStyles.caption.copyWith(
                              color: AppColors.warning,
                            ),
                          ),
                        _line(L10n.t('analysisExDate'), _date(row.exDate)),
                        _line(
                          L10n.t('analysisPaymentDate'),
                          _date(row.paymentDate),
                        ),
                        _line(
                          L10n.t('analysisDeclaredDate'),
                          _date(row.declaredDate),
                        ),
                        _line(
                          L10n.t('dividendAmountLabel'),
                          row.hasCashAmount
                              ? '${_number(row.amount!)} ${row.currency}'
                              : L10n.t('analysisAmountUnknown'),
                          sensitive: true,
                        ),
                        _line(
                          L10n.t('analysisEstimatedShares'),
                          shares == null
                              ? L10n.t('analysisSharesUnknown')
                              : _number(shares),
                          sensitive: true,
                        ),
                        _line(
                          L10n.t('dividendTaxRateLabel'),
                          override == null
                              ? L10n.t('analysisTaxUnknown')
                              : '${CurrencyUtil.formatDecimal(override.taxRate * 100)}%',
                        ),
                        _line(
                          L10n.t('analysisBeforeTax'),
                          gross == null ? '—' : _money(gross, row.currency),
                          sensitive: true,
                          color: AppColors.accent,
                        ),
                        if (gross != null && override != null)
                          _line(
                            L10n.t('analysisAfterTax'),
                            _money(
                              gross * (1 - override.taxRate),
                              row.currency,
                            ),
                            sensitive: true,
                            color: AppColors.accent,
                          ),
                      ],
                    ),
                    fill: true,
                  ),
                  _gap(),
                  Text(
                    L10n.t('analysisEstimateHelp'),
                    style: TextStyles.caption,
                  ),
                  _gap(),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _adjust(stock, row);
                      },
                      child: Text(L10n.t('analysisAdjust')),
                    ),
                  ),
                  _gap(),
                  InkWell(
                    borderRadius: BorderRadius.circular(AppLayout.cardRadius),
                    onTap: () => _openSource(ctx, row.sourceUrl),
                    child: _panel(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppLayout.listItemGap,
                        children: [
                          _line(L10n.t('analysisSource'), row.source),
                          _line(
                            L10n.t('analysisRetrieved'),
                            formatRefreshTime(row.fetchedAt),
                          ),
                          if (row.description != null)
                            Text(row.description!, style: TextStyles.caption),
                          _panelAction(L10n.t('analysisViewSource')),
                        ],
                      ),
                    ),
                  ),
                  _gap(),
                  FilledButton(
                    onPressed: _recorded(row)
                        ? null
                        : () {
                            Navigator.pop(ctx);
                            widget.onRegister(
                              stock,
                              DividendRecord(
                                date: row.paymentDate ?? DateTime.now(),
                                amount: row.amount ?? 0,
                                shares: shares ?? stock.shares,
                                taxRate: override?.taxRate ?? 0,
                                currency: row.currency ?? stock.currency,
                                announcementId: row.id,
                              ),
                            );
                          },
                    child: Text(
                      L10n.t(
                        _recorded(row)
                            ? 'analysisRecorded'
                            : 'analysisRegister',
                      ),
                    ),
                  ),
                  _gap(),
                  Text(
                    L10n.t('analysisConfirmReceipt'),
                    style: TextStyles.caption,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _adjust(StockModel stock, DividendAnnouncement row) async {
    final current = _overrides[row.id];
    await showAppBottomSheet<void>(
      context: context,
      builder: (ctx) => _EstimateSheet(
        initial: current,
        onSave: (value) async {
          await SettingsService.setDividendEstimate(row.id, value);
          if (mounted) setState(() => _overrides[row.id] = value);
          if (ctx.mounted) {
            CenterToast.saved(ctx);
            Navigator.pop(ctx);
          }
        },
      ),
    );
    if (mounted) await _showDetail(stock, row);
  }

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

class _EstimateSheet extends StatefulWidget {
  final DividendEstimateOverride? initial;
  final Future<void> Function(DividendEstimateOverride) onSave;
  const _EstimateSheet({required this.initial, required this.onSave});
  @override
  State<_EstimateSheet> createState() => _EstimateSheetState();
}

class _EstimateSheetState extends State<_EstimateSheet> {
  String? _saveError;
  late final shares = TextEditingController(
    text: widget.initial == null
        ? ''
        : CurrencyUtil.formatInput(widget.initial!.shares),
  );
  late final tax = TextEditingController(
    text: widget.initial == null
        ? ''
        : CurrencyUtil.formatInput(widget.initial!.taxRate * 100),
  );
  @override
  void initState() {
    super.initState();
    shares.addListener(_changed);
    tax.addListener(_changed);
  }

  void _changed() => setState(() {});
  @override
  void dispose() {
    shares.dispose();
    tax.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = CurrencyUtil.parseInput(shares.text),
        t = CurrencyUtil.parseInput(tax.text);
    final valid =
        q != null &&
        q >= 0 &&
        t != null &&
        t >= 0 &&
        t <= 100 &&
        (q != widget.initial?.shares || t / 100 != widget.initial?.taxRate);
    return AppSheetForm(
      title: L10n.t('analysisAdjust'),
      confirmText: AppConfig.btnSave,
      confirmEnabled: valid,
      errorText: _saveError,
      fields: [
        AppNumberField(
          controller: shares,
          hintText: L10n.t('analysisEstimatedShares'),
          label: L10n.t('analysisEstimatedShares'),
        ),
        const SizedBox(height: AppFormSpacing.field),
        AppNumberField(
          controller: tax,
          hintText: '0–100',
          label: '${L10n.t('dividendTaxRateLabel')} (%)',
        ),
        const SizedBox(height: 8),
        Text(L10n.t('analysisEstimateHelp'), style: TextStyles.caption),
      ],
      onConfirm: () async {
        try {
          await widget.onSave(
            DividendEstimateOverride(shares: q!, taxRate: t! / 100),
          );
        } catch (error) {
          if (context.mounted) CenterToast.failure(context, error);
          if (mounted) setState(() => _saveError = L10n.t('assetSaveFailed'));
        }
      },
    );
  }
}
