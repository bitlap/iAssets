import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'floating_bottom_bar.dart';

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
  }) : assert(history == null || details == null);

  final RefreshCallback onRefresh;
  final List<Widget> slivers;
  final List<Widget>? details;
  final Widget? history;
  final ScrollController? controller;
  final Key? detailKey;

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
      child: CustomScrollView(
        key: detail ? detailKey : null,
        primary: false,
        controller: detail ? null : controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: items,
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
  });

  final String title;
  final bool embedded;
  final Widget child;

  // 记录页共用选项顺序，各页独立决定默认时间范围。
  static List<DropdownMenuItem<int>> get timeRangeItems => [
    DropdownMenuItem(value: 0, child: Text(L10n.t('activityAllTime'))),
    DropdownMenuItem(value: 30, child: Text(L10n.t('activityLast30'))),
  ];

  @override
  Widget build(BuildContext context) {
    if (!embedded) {
      return Scaffold(
        appBar: AppBar(title: Text(title, style: TextStyles.appBarTitle)),
        body: SafeArea(child: child),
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
          child: Text(title, style: TextStyles.sectionTitle),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: keyboard > inset ? keyboard : inset,
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}
