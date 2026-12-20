import 'package:material_ui/material_ui.dart';

/// 空状态占据标题、筛选栏之后的剩余区域；内容过高时仍可随页面滚动。
class SliverEmptyState extends StatelessWidget {
  final Widget child;
  final double bottomInset;

  /// 说明和重试操作保留在页尾，不参与空提示的居中计算。
  final Widget? footer;

  const SliverEmptyState({
    super.key,
    required this.child,
    this.bottomInset = 0,
    this.footer,
  });

  @override
  Widget build(BuildContext context) => SliverFillRemaining(
    hasScrollBody: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: footer == null
          ? Center(child: child)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: Center(child: child)),
                ?footer,
              ],
            ),
    ),
  );
}
