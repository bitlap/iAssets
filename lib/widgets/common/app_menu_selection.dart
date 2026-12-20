import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// 选择列表共用的末尾勾：固定占位，长文案换行时仍保持两端对齐。
/// 外侧留白由菜单项提供，文字起点与勾末端到菜单边沿的距离相同。
class AppMenuSelection extends StatelessWidget {
  final Widget child;
  final bool selected;

  const AppMenuSelection({
    super.key,
    required this.child,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Row(
      children: [
        Expanded(child: child),
        const SizedBox(width: 8),
        SizedBox(
          width: 18,
          child: selected
              ? Icon(Icons.check, size: 18, color: AppColors.accent)
              : null,
        ),
      ],
    ),
  );
}
