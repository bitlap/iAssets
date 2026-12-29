import 'data_load_status.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../l10n/l10n.dart';
import 'app_colors.dart';
import 'scroll_edges.dart';
import 'app_ui.dart';
import 'floating_bottom_bar.dart';

final _revealTickers = Expando<Ticker>();

/// 只滚动最近的纵向区域，避免外层横向分页或嵌套滚动参与产生回弹。
/// 懒加载列表的 maxScrollExtent 可能先高估再收缩，逐帧按最新上限截断目标，
/// 防止越过真实底部后又被弹性物理弹回。
void revealVertically(BuildContext anchor, {double alignment = 0}) {
  final render = anchor.findRenderObject();
  if (render == null || !render.attached) return;
  var targetBox = render;
  ScrollableState? state;
  anchor.visitAncestorElements((element) {
    final widget = element.widget;
    if (widget is! Scrollable) return true;
    if (axisDirectionToAxis(widget.axisDirection) == Axis.vertical) {
      state = (element as StatefulElement).state as ScrollableState;
      return false;
    }
    // Reveal the horizontal strip as a unit in its parent vertical viewport.
    targetBox = element.findRenderObject() ?? targetBox;
    return true;
  });
  final scrollable = state;
  final position = scrollable?.position;
  if (scrollable == null ||
      position == null ||
      !position.hasPixels ||
      !position.hasContentDimensions) {
    return;
  }
  final viewport = RenderAbstractViewport.maybeOf(targetBox);
  if (viewport == null) return;
  final target = viewport.getOffsetToReveal(targetBox, alignment).offset;
  final start = position.pixels;
  double end() =>
      target.clamp(position.minScrollExtent, position.maxScrollExtent);
  _revealTickers[position]?.dispose();
  _revealTickers[position] = null;
  if ((end() - start).abs() < .5) return;
  if (MediaQuery.disableAnimationsOf(anchor)) {
    position.jumpTo(end());
    return;
  }
  const duration = Duration(milliseconds: 200);
  late final Ticker ticker;
  ticker = Ticker((elapsed) {
    if (!scrollable.mounted ||
        !position.hasPixels ||
        !position.hasContentDimensions) {
      _revealTickers[position] = null;
      ticker.dispose();
      return;
    }
    final progress = (elapsed.inMicroseconds / duration.inMicroseconds).clamp(
      0.0,
      1.0,
    );
    final value = start + (end() - start) * Curves.easeOut.transform(progress);
    if ((position.pixels - value).abs() > .01) {
      position.jumpTo(value);
    }
    if (progress >= 1) {
      _revealTickers[position] = null;
      ticker.dispose();
    }
  });
  _revealTickers[position] = ticker;
  ticker.start();
}

/// 按实际窗口分栏。窄分屏、横屏手机和辅助大字号沿用单列。
class PortfolioPanes extends StatelessWidget {
  const PortfolioPanes({
    super.key,
    required this.onRefresh,
    required this.slivers,
    this.details,
    this.history,
    this.controller,
    this.detailKey,
    this.showRefreshStatus = false,
  }) : assert(history == null || details == null);

  final RefreshCallback onRefresh;
  final List<Widget> slivers;
  final List<Widget>? details;
  final Widget? history;
  final ScrollController? controller;
  final Key? detailKey;
  final bool showRefreshStatus;

  static bool fits(BuildContext context, BoxConstraints box) =>
      box.maxWidth >= 840 &&
      box.maxHeight >= 460 &&
      MediaQuery.textScalerOf(context).scale(14) <= 20;

  static Widget bottomInset(BuildContext context) => SliverToBoxAdapter(
    child: SizedBox(height: FloatingBottomBar.contentInset(context)),
  );

  @override
  Widget build(BuildContext context) {
    Widget pane(List<Widget> items, {bool detail = false}) => RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.accent,
      backgroundColor: AppColors.surface,
      child: ScrollEdges(
        child: CustomScrollView(
          key: detail ? detailKey : null,
          primary: false,
          controller: detail ? null : controller,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: !detail && showRefreshStatus
              ? [
                  const SliverToBoxAdapter(
                    key: ValueKey('portfolio-refresh-status'),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: AppLayout.listItemGap),
                      child: DataLoadStatus(phase: DataLoadPhase.refreshing),
                    ),
                  ),
                  ...items,
                ]
              : items,
        ),
      ),
    );
    if (details == null && history == null) return pane(slivers);
    return Row(
      key: const ValueKey('portfolio-split'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: pane(slivers)),
        VerticalDivider(width: 1, thickness: .5, color: AppColors.border),
        Expanded(child: history ?? pane(details!, detail: true)),
      ],
    );
  }
}

/// 同一份记录列表在宽屏常驻右栏，在窄屏作为独立页面打开。
class PortfolioHistory extends StatelessWidget {
  const PortfolioHistory({
    super.key,
    required this.title,
    required this.embedded,
    required this.child,
    this.refreshing = false,
  });

  final String title;
  final bool embedded;
  final Widget child;
  final bool refreshing;

  // 记录页共用选项顺序，各页独立决定默认时间范围。
  static List<DropdownMenuItem<int>> get timeRangeItems => [
    DropdownMenuItem(value: 0, child: Text(L10n.t('activityAllTime'))),
    DropdownMenuItem(value: 30, child: Text(L10n.t('activityLast30'))),
  ];

  @override
  Widget build(BuildContext context) {
    Widget heading(TextStyle style) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(title, style: style)),
        if (refreshing) ...[
          const SizedBox(width: 6),
          const Flexible(
            child: DataLoadStatus(
              phase: DataLoadPhase.refreshing,
              inline: true,
            ),
          ),
        ],
      ],
    );
    if (!embedded) {
      return Scaffold(
        appBar: AppBar(title: heading(TextStyles.appBarTitle)),
        body: SafeArea(child: child.withScrollEdges()),
      );
    }
    // 首页的悬浮导航不会随键盘缩放，记录栏需自行避开搜索键盘。
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final inset = FloatingBottomBar.contentInset(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: heading(TextStyles.sectionTitle),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: keyboard > inset ? keyboard : inset,
            ),
            child: child.withScrollEdges(),
          ),
        ),
      ],
    );
  }
}
