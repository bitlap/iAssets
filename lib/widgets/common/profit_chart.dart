import 'dart:async';
import '../../services/icloud_storage.dart';
import '../../services/serde/reliable_profit_store.dart';
import 'demo_scope.dart';
import '../../utils/date_time_util.dart';
import '../../l10n/l10n.dart';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'app_colors.dart';
import 'app_menu_layout.dart';
import '../../config/app_config.dart';
import '../../services/stock_data_manager.dart';
import '../../models/stock_model.dart';
import '../../utils/currency_util.dart';
import '../../utils/trading_day_util.dart';
import '../../utils/profit_util.dart';
import 'app_ui.dart';

class ProfitChartWidget extends StatefulWidget {
  static const double footerSpacing = 6;

  final TodayProfitSeries? todaySeries;
  final VoidCallback? onResetToday;
  final ValueChanged<ProfitSnapshot>? onRemovePoint;
  final double totalProfit;
  final String targetCurrency;

  const ProfitChartWidget({
    super.key,
    this.todaySeries,
    this.onResetToday,
    this.onRemovePoint,
    required this.totalProfit,
    required this.targetCurrency,
  });

  @override
  State<ProfitChartWidget> createState() => _ProfitChartWidgetState();
}

class _ProfitChartWidgetState extends State<ProfitChartWidget> {
  late final _demo = DemoScope.read(context);
  bool _isExpanded = false;
  int _selectedRange = 0;
  int? _selectedIndex;
  Timer? _selectionHintTimer;
  List<ProfitSnapshot> _snapshots = [];
  List<ProfitSnapshot> _dailySnapshots = [];
  List<ProfitSnapshot> _intradaySnapshots = [];

  static List<_RangeOption> get _rangeOptions => [
    _RangeOption(StockConfig.profitRangeToday, 0),
    _RangeOption(StockConfig.profitRange7d, 1),
    _RangeOption(StockConfig.profitRange30d, 2),
    _RangeOption(StockConfig.profitRange180d, 3),
    _RangeOption(StockConfig.profitRange360d, 4),
  ];

  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadSnapshots();
  }

  @override
  void dispose() {
    _selectionHintTimer?.cancel();
    super.dispose();
  }

  void _clearSelectionHint() {
    _selectionHintTimer?.cancel();
    _selectionHintTimer = null;
  }

  void _showSelectionHint() {
    if (!mounted ||
        !_isExpanded ||
        _selectedRange != 0 ||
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
    if (widget.todaySeries != oldWidget.todaySeries ||
        widget.totalProfit != oldWidget.totalProfit ||
        widget.targetCurrency != oldWidget.targetCurrency) {
      _selectedIndex = null;
      _clearSelectionHint();
      _loadSnapshots();
    }
  }

  Future<void> _loadSnapshots() async {
    final generation = ++_generation;
    final currency = widget.targetCurrency;
    final demo = _demo;
    final series =
        widget.todaySeries ??
        (demo == null
            ? await IcloudStorage.loadTodayProfit()
            : (
                day: TradingDayUtil.tradingDayKey(demo.now),
                baseline: demo.todayBaseline,
                points: await demo.loadIntradayProfitHistory(),
              ));
    if (!mounted || generation != _generation) return;
    final base = series.baseline;
    final day = TradingDayUtil.tradingDayKey(demo?.now ?? DateTime.now());
    final intraday = <ProfitSnapshot>[
      if (base != null && series.day == day)
        for (final point in series.points)
          ProfitSnapshot(
            time: point.time,
            totalProfit: CurrencyUtil.convertCurrency(
              point.totalProfit - base,
              AppConfig.defaultCurrency,
              currency,
            ),
          ),
    ];
    setState(() {
      _intradaySnapshots = intraday;
      _applyRange();
    });
    if (!_isExpanded) return;
    final daily =
        await (demo?.loadDailyProfitHistory ??
            StockDataManager.loadDailyProfitHistory)(targetCurrency: currency);
    if (!mounted || generation != _generation) return;
    setState(() {
      _dailySnapshots = daily;
      _applyRange();
    });
  }

  void _applyRange() {
    final now = DateTime.now();
    final todayDate = DateTime(now.year, now.month, now.day);

    if (_selectedRange == 0) {
      // 今日快照按美东 9:00 日界过滤，与卡片使用相同基线。
      _snapshots = _intradaySnapshots;
    } else {
      final cutoff = todayDate.subtract(
        Duration(days: [0, 7, 30, 180, 360][_selectedRange]),
      );
      _snapshots = _dailySnapshots
          .where((s) => s.time.isAfter(cutoff))
          .toList();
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
          // 汇总区已留出 listItemGap，展开时补齐按钮组上下的等距留白。
          Padding(
            padding: const EdgeInsets.only(
              top: AppLayout.sectionGap - AppLayout.listItemGap,
              bottom: AppLayout.sectionGap,
            ),
            child: _buildRangeSelector(),
          ),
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
        ],
        const SizedBox(height: 4),
        _buildFooter(),
      ],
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
    final toggle = Semantics(
      expanded: _isExpanded,
      label:
          '${_isExpanded ? StockConfig.profitCollapse : StockConfig.profitExpand} ${StockConfig.profitChartTitle}',
      child: SizedBox(
        width: double.infinity,
        child: TextButton(
          onPressed: _toggleExpanded,
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 28),
            fixedSize: const Size.fromHeight(28),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: EdgeInsets.zero,
            splashFactory: NoSplash.splashFactory,
            enableFeedback: false,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: SizedBox(
            height: 28,
            child: Icon(
              _isExpanded ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
    if (!_isExpanded ||
        _selectedRange != 0 ||
        (widget.onResetToday == null &&
            (_snapshots.isEmpty || widget.onRemovePoint == null))) {
      return toggle;
    }
    final style = DefaultTextStyle.of(
      context,
    ).style.merge(TextStyles.bodyRegular);
    final labels = [
      if (widget.onRemovePoint != null && _snapshots.isNotEmpty)
        L10n.t('profitRemovePoint'),
      if (widget.onResetToday != null) L10n.t('profitResetToday'),
    ];
    // Share the existing 28-point footer and keep the chevron centered.
    return Row(
      children: [
        const SizedBox(width: 48),
        Expanded(child: toggle),
        SizedBox(
          width: 48,
          height: 28,
          child: PopupMenuButton<VoidCallback>(
            key: const ValueKey('profit-corrections'),
            tooltip:
                '${StockConfig.profitChartTitle} · ${L10n.t('opMoreActions')}',
            position: PopupMenuPosition.under,
            color: AppColors.surfaceMenu,
            padding: EdgeInsets.zero,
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
    final remove = widget.onRemovePoint;
    final reset = widget.onResetToday;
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
      return Container(
        constraints: const BoxConstraints(minHeight: 44),
        alignment: Alignment.center,
        child: Text(
          StockConfig.profitNoData,
          textAlign: TextAlign.center,
          style: TextStyles.caption,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        child: CustomPaint(
          size: const Size(double.infinity, 38),
          painter: _MiniChartPainter(
            data: data.map((s) => s.totalProfit).toList(),
            isPositive: data.last.totalProfit >= 0,
            color: ProfitUtil.colorOf(data.last.totalProfit),
          ),
        ),
      ),
    );
  }

  Widget _buildRangeSelector() {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: _rangeOptions.map((option) {
        final isSelected = option.index == _selectedRange;
        return GestureDetector(
          onTap: () => setState(() {
            _selectedRange = option.index;
            _selectedIndex = null;
            _clearSelectionHint();
            _applyRange();
          }),
          // 描边仅绘制，不改变按钮尺寸或换行位置。
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.warning.withValues(alpha: 0.3)
                  : AppColors.textPrimary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: isSelected
                  ? Border.all(color: AppColors.warning, width: 1.5)
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                option.label,
                style: TextStyles.label.copyWith(
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  ProfitSnapshot? get _selectedPoint {
    final index = _selectedIndex;
    final original = widget.todaySeries?.points;
    if (index == null ||
        original == null ||
        index >= original.length ||
        original.length != _snapshots.length ||
        _snapshots.any((s) => !s.totalProfit.isFinite)) {
      return null;
    }
    return original[index];
  }

  Widget _buildChart() {
    final data = _snapshots
        .where((snapshot) => snapshot.totalProfit.isFinite)
        .toList();
    if (data.isEmpty) {
      return Container(
        constraints: const BoxConstraints(minHeight: 200),
        alignment: Alignment.center,
        child: Text(
          StockConfig.profitNoData,
          textAlign: TextAlign.center,
          style: TextStyles.bodySmall,
        ),
      );
    }

    return SizedBox(
      height: 200,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.textPrimary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.only(
              left: 44,
              right: 8,
              top: 16,
              bottom: 20,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  onTapDown: (details) =>
                      _onTapDownAt(details.localPosition.dx, constraints, data),
                  onHorizontalDragUpdate: (details) =>
                      _onTapDownAt(details.localPosition.dx, constraints, data),
                  child: CustomPaint(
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
                      selectedRange: _selectedRange,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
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

class _RangeOption {
  final String label;
  final int index;
  const _RangeOption(this.label, this.index);
}

class _ProfitChartPainter extends CustomPainter {
  final List<ProfitSnapshot> snapshots;
  final bool isPositive;
  final Color color;
  final int? selectedIndex;
  final int selectedRange;

  _ProfitChartPainter({
    required this.snapshots,
    required this.isPositive,
    required this.color,
    this.selectedIndex,
    this.selectedRange = 1,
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
          ((val - minVal) / (maxVal - minVal)) * (paintHeight - 8);
    }

    double scaleX(int index) {
      if (data.length == 1) return paintWidth / 2;
      return (index / (data.length - 1)) * paintWidth;
    }

    // 纵轴标签
    for (int i = 0; i <= 4; i++) {
      final val = minVal + (maxVal - minVal) * i / 4;
      final y = paintHeight - (i / 4) * (paintHeight - 8);
      final tp = TextPainter(
        text: TextSpan(
          text: CurrencyUtil.formatCompact(val),
          style: TextStyles.label.copyWith(
            fontSize: 9,
            color: AppColors.textPrimary.withValues(alpha: 0.4),
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: 60);
      tp.paint(canvas, Offset(-tp.width, y - tp.height / 2));
    }

    // 网格线
    final gridPaint = Paint()
      ..color = AppColors.textPrimary.withValues(alpha: 0.06)
      ..strokeWidth = 0.5;
    for (int i = 1; i < 4; i++) {
      final y = paintHeight * i / 4;
      canvas.drawLine(Offset(0, y), Offset(paintWidth, y), gridPaint);
    }

    // 零值基准线
    if (minVal < 0 && maxVal > 0) {
      final zeroY = scaleY(0);
      final zeroPaint = Paint()
        ..color = AppColors.textPrimary.withValues(alpha: 0.15)
        ..strokeWidth = 1;
      canvas.drawLine(Offset(0, zeroY), Offset(paintWidth, zeroY), zeroPaint);
    }

    // 曲线区域填充
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.3), color.withValues(alpha: 0.02)],
      ).createShader(Rect.fromLTWH(0, 0, paintWidth, paintHeight));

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
      final selSnapshot = snapshots[selectedIndex!];

      // 贯穿图表容器顶部与底部的垂直虚线
      final dashPaint = Paint()
        ..color = AppColors.textPrimary.withValues(alpha: 0.5)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      const dashLen = 5.0;
      const gapLen = 3.0;
      const topInset = 16.0;
      const bottomInset = 20.0;
      double dashY = -topInset;
      while (dashY < paintHeight + bottomInset) {
        final endY = (dashY + dashLen).clamp(
          -topInset,
          paintHeight + bottomInset,
        );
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
      final dateText = selectedRange == 0
          ? AppDateTime.time(selSnapshot.time)
          : DateFormat.Md(L10n.intlLocale).format(selSnapshot.time.toLocal());
      final dateTp = TextPainter(
        text: TextSpan(
          text: dateText,
          style: TextStyles.label.copyWith(
            color: AppColors.textPrimary.withValues(alpha: 0.7),
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      final dateLabelW = dateTp.width + 10;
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
        oldDelegate.isPositive != isPositive ||
        oldDelegate.color != color ||
        oldDelegate.selectedIndex != selectedIndex;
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
          ((val - minVal) / (maxVal - minVal)) * (paintHeight - 4);
    }

    double scaleX(int index) {
      if (data.length == 1) return paintWidth / 2;
      return (index / (data.length - 1)) * paintWidth;
    }

    // 零值基准虚线
    if (minVal < 0 && maxVal > 0) {
      final zeroY = scaleY(0);
      final dashPaint = Paint()
        ..color = AppColors.textPrimary.withValues(alpha: 0.3)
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

    // 曲线区域填充
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.02)],
      ).createShader(Rect.fromLTWH(0, 0, paintWidth, paintHeight));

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
