import 'package:flutter/material.dart';

/// 空状态占据标题、筛选栏之后的剩余区域；内容过高时仍可随页面滚动。
class SliverEmptyState extends StatelessWidget {
  final Widget child;
  final double bottomInset;

  const SliverEmptyState({
    super.key,
    required this.child,
    this.bottomInset = 0,
  });

  @override
  Widget build(BuildContext context) => SliverFillRemaining(
    hasScrollBody: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Center(child: child),
    ),
  );
}
