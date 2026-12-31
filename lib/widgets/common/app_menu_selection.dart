import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// 选择列表共用的末尾勾：固定占位，长文案换行时仍保持两端对齐。
/// 外侧留白由菜单项提供，文字起点与勾末端到菜单边沿的距离相同。
class AppMenuSelection extends StatefulWidget {
  final Widget child;
  final bool selected;
  final Color? checkColor;

  const AppMenuSelection({
    super.key,
    required this.child,
    required this.selected,
    this.checkColor,
  });

  @override
  State<AppMenuSelection> createState() => _AppMenuSelectionState();
}

class _AppMenuSelectionState extends State<AppMenuSelection> {
  @override
  void initState() {
    super.initState();
    if (!widget.selected) return;
    // 仅在弹出时定位整行。设置列表、平板侧栏和后续重建不改变滚动位置。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.visitAncestorElements((ancestor) {
        if (ancestor.widget is Scrollable) return false;
        if (ancestor.widget is! PopupMenuEntry) return true;
        Scrollable.ensureVisible(
          ancestor,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
        return false;
      });
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    selected: widget.selected,
    child: Row(
      children: [
        Expanded(child: widget.child),
        const SizedBox(width: 8),
        SizedBox(
          width: 18,
          child: widget.selected
              ? Icon(
                  Icons.check,
                  size: 18,
                  color: widget.checkColor ?? AppColors.accent,
                )
              : null,
        ),
      ],
    ),
  );
}
