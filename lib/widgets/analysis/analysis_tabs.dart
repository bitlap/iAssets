import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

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
    this.trailing,
  });

  final PageController controller;
  final IndexedWidgetBuilder itemBuilder;
  final Widget? trailing;

  @override
  State<AnalysisPager> createState() => _AnalysisPagerState();
}

class _AnalysisPagerState extends State<AnalysisPager> {
  static const _keys = [
    'analysisCalendar',
    'analysisHoldings',
    'analysisAnnual',
    'dividendOverviewTitle',
  ];
  final _strip = ScrollController(keepScrollOffset: false);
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
      final target = forward && inner.extentAfter == 0 && outer != null
          ? outer.position
          : inner;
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
    // 普通宽度四等分。长译文允许两行，辅助字号下保留可滑动的完整标签。
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final naturalWidths = <double>[];
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout();
      naturalWidths.add(painter.width);
      // iOS 的断词规则可能允许在复合词内部折行。直接量完整单词，避免孤字。
      var requiredWidth = painter.width / 2;
      for (final word in label.split(RegExp(r'\s+'))) {
        painter.text = TextSpan(text: word, style: style);
        painter.layout();
        requiredWidth = math.max(requiredWidth, painter.width);
      }
      width = math.max(width, requiredWidth.ceilToDouble() + 14);
    }
    width = math.min(width, available);
    var height = 38.0;
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout(maxWidth: math.max(1, width - 12));
      height = math.max(height, painter.height.ceilToDouble() + 8);
    }
    painter.dispose();
    final accent = AppColors.isDark
        ? AppColors.accent
        : AppColors.primaryButton;
    Widget tabLabel(int i, double page) {
      final fitsLine = naturalWidths[i] <= width - 12;
      final label = Text(
        labels[i],
        textAlign: TextAlign.center,
        softWrap: !fitsLine,
        style: style.copyWith(
          color: Color.lerp(
            accent,
            AppColors.textSecondary,
            (page - i).abs().clamp(0, 1),
          ),
        ),
      );
      // 系统字体回退时实际渲染宽度可能略有差异。只对原本可放下的单行做微调。
      return fitsLine ? FittedBox(fit: BoxFit.scaleDown, child: label) : label;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.isDark ? AppColors.darkPanel : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SingleChildScrollView(
          controller: _strip,
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          child: AnimatedBuilder(
            animation: _pages,
            builder: (context, _) {
              final page = _pages.hasClients && _pages.position.hasPixels
                  ? (_pages.page ?? 0.0).clamp(0.0, labels.length - 1.0)
                  : 0.0;
              if (width * labels.length > available) {
                final offset = (page + .5) * width - available / 2;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !_strip.hasClients) return;
                  final target = offset.clamp(
                    0.0,
                    _strip.position.maxScrollExtent,
                  );
                  if ((_strip.offset - target).abs() > .5) {
                    _strip.jumpTo(target);
                  }
                });
              }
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
                          color: AppColors.isDark
                              ? AppColors.surfaceElevated
                              : AppColors.surface,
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
