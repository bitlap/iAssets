import 'app_press_motion.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';

/// 选项行统一最小高度与留白，长文案按需增高，不裁切大字体。
class AppOptionSpacing {
  AppOptionSpacing._();
  static const double height = 72;
  static const double vertical = 12;
  static const double gap = 12;
}

/// 弹窗选项只在相邻两项之间插入分隔线，不单独扩大某一项的间距。
class AppOptionList extends StatelessWidget {
  final List<Widget> children;

  const AppOptionList({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const AppDivider(height: 1),
        children[i],
      ],
    ],
  );
}

Widget appOptionTile({
  Key? key,
  required Widget title,
  Widget? subtitle,
  Widget? leading,
  Widget? trailing,
  VoidCallback? onTap,
  bool enabled = true,
  EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(horizontal: 4),
}) => AppPressMotion(
  enabled: enabled && onTap != null,
  effect: AppPress.row,
  child: ListTile(
    key: key,
    title: title,
    subtitle: subtitle,
    leading: leading,
    trailing: trailing,
    onTap: onTap,
    enabled: enabled,
    contentPadding: contentPadding,
    minTileHeight: AppOptionSpacing.height,
    minVerticalPadding: AppOptionSpacing.vertical,
    horizontalTitleGap: AppOptionSpacing.gap,
    minLeadingWidth: 40,
    titleAlignment: ListTileTitleAlignment.center,
    visualDensity: VisualDensity.standard,
  ),
);

class AppMethodTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final VoidCallback? onTap;

  const AppMethodTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final tint = enabled ? color : AppColors.iconMuted;
    return appOptionTile(
      enabled: enabled,
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: tint),
      ),
      title: Text(
        title,
        style: enabled
            ? TextStyles.bodyMedium
            : TextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
      ),
      trailing: enabled
          ? Icon(Icons.chevron_right, color: AppColors.textSecondary)
          : null,
    );
  }
}
