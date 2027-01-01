import 'package:material_ui/material_ui.dart';

import 'app_button_style.dart';
import 'app_colors.dart';
import 'app_ui.dart';

/// 仅显示图标与一段提示文字，图标对齐首行。直接放在可用区域内，
/// 空状态不绘制卡片或底色。
class EmptyStateWidget extends StatelessWidget {
  final IconData icon;
  final String title;
  final double iconSize;
  final EdgeInsets padding;

  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    this.iconSize = 28,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    final titleStyle = TextStyles.body13Grey;
    // 图标对齐提示首行；长文案自然换行，不拉大首行与图标的间距。
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(titleStyle.fontSize ?? 13) *
        (titleStyle.height ?? 1.2);
    return Center(
      child: Padding(
        padding: padding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: iconSize,
              height: lineHeight,
              child: OverflowBox(
                minWidth: iconSize,
                maxWidth: iconSize,
                minHeight: iconSize,
                maxHeight: iconSize,
                alignment: Alignment.center,
                child: Icon(icon, size: iconSize, color: AppColors.iconMuted),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(title, textAlign: TextAlign.start, style: titleStyle),
            ),
          ],
        ),
      ),
    );
  }
}

/// 首次添加入口。保持提示和操作整体居中，普通筛选空结果仍使用 EmptyStateWidget。
class EmptyAddAction extends StatelessWidget {
  final Widget child;
  final String label;
  final VoidCallback onAdd;
  const EmptyAddAction({
    super.key,
    required this.child,
    required this.label,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    if (ModalRoute.isCurrentOf(context) == false) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onAdd,
            style: AppButtonStyle.filled().copyWith(
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              ),
            ),
            icon: const Icon(Icons.add, size: 20),
            label: Text(label, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
