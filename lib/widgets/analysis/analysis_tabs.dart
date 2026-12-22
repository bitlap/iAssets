import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../common/app_action_button.dart';
import '../common/app_button_style.dart';
import '../common/app_colors.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';

/// 横向拖动由起手时所在的页面接管，滑到末页的同一次手势不会再翻到股票。
class AnalysisPager extends StatefulWidget {
  const AnalysisPager({
    super.key,
    required this.controller,
    required this.itemBuilder,
    this.onPageChanged,
    this.trailing,
    this.overview = false,
  });

  final PageController controller;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int>? onPageChanged;
  final Widget? trailing;
  final bool overview;

  @override
  State<AnalysisPager> createState() => _AnalysisPagerState();
}

class _AnalysisPagerState extends State<AnalysisPager> {
  List<String> get _keys => [
    if (widget.overview) 'cryptoOverview',
    'analysisCalendar',
    'analysisHoldings',
    'analysisAnnual',
    'dividendOverviewTitle',
  ];
  final _strip = ScrollController(keepScrollOffset: false);
  (double, double, double)? _lastReveal;
  Drag? _drag;
  DragStartDetails? _start;
  PageController get _pages => widget.controller;

  void _begin(DragStartDetails details) {
    _start = details;
  }

  void _update(DragUpdateDetails details) {
    final start = _start;
    if (start != null && _pages.hasClients) {
      _start = null;
      final inner = _pages.position;
      final forward = inner.axisDirection == AxisDirection.right
          ? details.delta.dx < 0
          : details.delta.dx > 0;
      final outer = Scrollable.maybeOf(context, axis: Axis.horizontal);
      final canLeave = forward && inner.extentAfter == 0 && outer != null;
      ScrollPosition target = canLeave ? outer.position : inner;
      if (_strip.hasClients && _strip.position.maxScrollExtent > .5) {
        final strip = _strip.position;
        final box = strip.context.notificationContext?.findRenderObject();
        final inStrip =
            box is RenderBox &&
            box.size.contains(box.globalToLocal(start.globalPosition));
        // 先滚动超宽标签栏。只有末项已选中且起手时已到边缘，才向外翻页。
        if (inStrip && !(canLeave && strip.extentAfter <= .5)) {
          target = strip;
        }
      }
      _drag = target.drag(start, () => _drag = null);
    }
    _drag?.update(details);
  }

  void _end(DragEndDetails details) {
    _start = null;
    _drag?.end(details);
    _drag = null;
  }

  void _cancel() {
    _start = null;
    _drag?.cancel();
    _drag = null;
  }

  @override
  void dispose() {
    _cancel();
    _strip.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (!_pages.hasClients || _pages.page == index) return;
    appSelectionFeedback();
    final duration = AppButtonStyle.duration(context, 240);
    if (duration == Duration.zero) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    dragStartBehavior: DragStartBehavior.down,
    onHorizontalDragStart: _begin,
    onHorizontalDragUpdate: _update,
    onHorizontalDragEnd: _end,
    onHorizontalDragCancel: _cancel,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, AppLayout.sectionGap),
          child: Row(
            children: [
              Expanded(child: LayoutBuilder(builder: _buildStrip)),
              if (widget.trailing != null) ...[
                const SizedBox(width: 8),
                widget.trailing!,
              ],
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            key: const ValueKey('analysis-pages'),
            controller: _pages,
            onPageChanged: widget.onPageChanged,
            physics: const NeverScrollableScrollPhysics(
              parent: ClampingScrollPhysics(),
            ),
            itemCount: _keys.length,
            itemBuilder: widget.itemBuilder,
          ),
        ),
      ],
    ),
  );

  Widget _buildStrip(BuildContext context, BoxConstraints box) {
    const inset = 3.0;
    final labels = _keys.map(L10n.t).toList();
    // 测量与绘制使用相同字距和系统粗体，避免长单词在最后一个字母处换行。
    final style = DefaultTextStyle.of(context).style
        .merge(TextStyles.filterLabel)
        .copyWith(
          inherit: false,
          letterSpacing: 0,
          fontWeight: MediaQuery.boldTextOf(context)
              ? FontWeight.bold
              : FontWeight.w600,
        );
    final available = box.maxWidth - inset * 2;
    var width = available / labels.length;
    // 优先单行等宽排列。超出可用宽度后整条横向滚动，单个标签也放不下才换行。
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout();
      width = math.max(width, painter.width.ceilToDouble() + 20);
    }
    width = math.min(width, available);
    var height = 38.0;
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout(maxWidth: math.max(1, width - 12));
      height = math.max(height, painter.height.ceilToDouble() + 8);
    }
    painter.dispose();
    final overflow = width * labels.length > available;
    Widget tabLabel(int i, double page) => Text(
      labels[i],
      textAlign: TextAlign.center,
      style: style.copyWith(
        color: Color.lerp(
          AppColors.onAccent,
          AppColors.textSecondary,
          (page - i).abs().clamp(0, 1),
        ),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.isDark ? AppColors.darkPanel : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SingleChildScrollView(
          key: const ValueKey('analysis-strip'),
          controller: _strip,
          scrollDirection: Axis.horizontal,
          // 横向手势在 _update 中统一分配给标签栏、内容或主页面。
          physics: const NeverScrollableScrollPhysics(
            parent: ClampingScrollPhysics(),
          ),
          child: AnimatedBuilder(
            animation: _pages,
            builder: (context, _) {
              final page = _pages.hasClients && _pages.position.hasPixels
                  ? (_pages.page ?? 0.0).clamp(0.0, labels.length - 1.0)
                  : 0.0;
              // 数据刷新不应把用户刚滑到的标签重新拉回去。
              final reveal = (page, width, available);
              if (overflow && _lastReveal != reveal) {
                _lastReveal = reveal;
                final offset = (page + .5) * width - available / 2;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !_strip.hasClients || _lastReveal != reveal) {
                    return;
                  }
                  final target = offset.clamp(
                    0.0,
                    _strip.position.maxScrollExtent,
                  );
                  if ((_strip.offset - target).abs() > .5) {
                    _strip.jumpTo(target);
                  }
                });
              }
              if (!overflow) _lastReveal = null;
              return SizedBox(
                width: width * labels.length + inset * 2,
                height: height + inset * 2,
                child: Stack(
                  children: [
                    for (var i = 1; i < labels.length; i++)
                      PositionedDirectional(
                        start: inset + width * i - .5,
                        top: height * .28 + inset,
                        bottom: height * .28 + inset,
                        child: Container(
                          width: 1,
                          color: AppColors.textSecondary.withValues(alpha: .22),
                        ),
                      ),
                    PositionedDirectional(
                      start: inset + page * width,
                      top: inset,
                      bottom: inset,
                      width: width,
                      child: DecoratedBox(
                        key: const ValueKey('analysis-selection'),
                        decoration: BoxDecoration(
                          color: AppColors.primaryButton,
                          borderRadius: BorderRadius.circular(13),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x17000000),
                              blurRadius: 5,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                    for (var i = 0; i < labels.length; i++)
                      PositionedDirectional(
                        start: inset + width * i,
                        top: 0,
                        bottom: 0,
                        width: width,
                        child: AnalysisTab(
                          key: ValueKey(_keys[i]),
                          selected: page.round() == i,
                          onTap: () => _select(i),
                          child: tabLabel(i, page),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class AnalysisTab extends StatelessWidget {
  const AnalysisTab({
    super.key,
    required this.selected,
    required this.onTap,
    required this.child,
  });
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: AppTapSurface(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Center(child: child),
      ),
    ),
  );
}
