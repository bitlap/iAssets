import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../common/app_action_button.dart';
import '../common/app_sliding_tab_track.dart';
import '../common/app_tap_surface.dart';
import '../common/app_ui.dart';

/// 横向拖动由起手时所在的页面接管，仅从首尾页向外滑时切换主导航。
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
    if (widget.overview) ...['cryptoOverview', 'assetForecast'],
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
      final canLeave =
          outer != null &&
          (forward
              ? inner.extentAfter == 0 && outer.position.extentAfter > 0
              : inner.extentBefore == 0 && outer.position.extentBefore > 0);
      final target = canLeave ? outer.position : inner;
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
    AppSlidingTabTrack.animateTo(context, _pages, index);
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
    const inset = AppSlidingTabTrack.inset;
    final labels = _keys.map(L10n.t).toList();
    // 测量与绘制使用相同字距和系统粗体，避免长单词在最后一个字母处换行。
    final style = AppSlidingTabTrack.labelStyle(context);
    final available = box.maxWidth - inset * 2;
    final equalWidth = available / labels.length;
    final widths = <double>[];
    // 优先单行等宽排列。超出可用宽度后整条横向滚动，单个标签也放不下才换行。
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout();
      widths.add(
        (painter.width.ceilToDouble() + 24).clamp(
          math.min(64.0, available),
          available,
        ),
      );
    }
    final maxWidth = widths.reduce(math.max);
    // The six-page strip often contains one long translated label. Allow
    // short neighbours to stay visible without shrinking the font.
    if (maxWidth <= equalWidth || !widget.overview) {
      widths.fillRange(0, widths.length, math.max(equalWidth, maxWidth));
    } else {
      final extra =
          math.max(0.0, available - widths.reduce((a, b) => a + b)) /
          labels.length;
      for (var i = 0; i < widths.length; i++) {
        widths[i] += extra;
      }
    }
    final starts = <double>[0];
    for (final width in widths) {
      starts.add(starts.last + width);
    }
    var height = AppSlidingTabTrack.minSelectionHeight;
    for (final (index, label) in labels.indexed) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout(maxWidth: math.max(1, widths[index] - 12));
      height = math.max(height, painter.height.ceilToDouble() + 8);
    }
    painter.dispose();
    final overflow = starts.last > available + .01;
    Widget tabLabel(int i, double page) => Text(
      labels[i],
      textAlign: TextAlign.center,
      style: style.copyWith(color: AppSlidingTabTrack.labelColor(page, i)),
    );

    return AppSlidingTabTrack(
      child: SingleChildScrollView(
        key: const ValueKey('analysis-strip'),
        controller: _strip,
        scrollDirection: Axis.horizontal,
        // 标题和正文共用翻页手势，超宽标签栏随页码滚动。
        physics: const NeverScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        child: AnimatedBuilder(
          animation: _pages,
          builder: (context, _) {
            final page = _pages.hasClients && _pages.position.hasPixels
                ? (_pages.page ?? 0.0).clamp(0.0, labels.length - 1.0)
                : 0.0;
            // 仅在页码或尺寸变化时跟随选中项。
            final index = page.floor();
            final fraction = page - index;
            final start = starts[index] + fraction * widths[index];
            final width =
                widths[index] +
                fraction * (widths[page.ceil()] - widths[index]);
            final offset = start + width / 2 - available / 2;
            final reveal = (offset, starts.last, available);
            if (overflow && _lastReveal != reveal) {
              _lastReveal = reveal;

              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || !_strip.hasClients || _lastReveal != reveal) {
                  return;
                }
                final target = offset.clamp(
                  0.0,
                  _strip.position.maxScrollExtent,
                );
                if (_strip.offset != target) {
                  _strip.jumpTo(target);
                }
              });
            }
            if (!overflow) _lastReveal = null;
            return SizedBox(
              width: starts.last + inset * 2,
              height: height + inset * 2,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AppSlidingTabDividers(
                      count: labels.length,
                      starts: starts,
                    ),
                  ),
                  PositionedDirectional(
                    start: inset + start,
                    top: inset,
                    bottom: inset,
                    width: width,
                    child: AppSlidingTabTrack.slider(
                      context,
                      page,
                      const ValueKey('analysis-selection'),
                    ),
                  ),
                  for (var i = 0; i < labels.length; i++)
                    PositionedDirectional(
                      start: inset + starts[i],
                      top: 0,
                      bottom: 0,
                      width: widths[i],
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
      effect: AppPress.choice,
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Center(child: child),
      ),
    ),
  );
}
