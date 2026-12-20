import 'demo_scope.dart';
import 'app_option_tile.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';
import 'form_sheet.dart';

/// 统一底部入口，保留完整宽度，并给长文案和键盘留出空间。
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: DemoScope.read(context) == null,
  sheetAnimationStyle: appSheetAnimationStyle(context),
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  builder: builder,
);

AnimationStyle appSheetAnimationStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : const AnimationStyle(
        duration: Duration(milliseconds: 260),
        reverseDuration: Duration(milliseconds: 220),
      );

/// 操作菜单随内容展开，较小窗口下正文滚动，标题和底部操作保留。
class AppActionSheet extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? footer;
  final Widget? leading;
  final bool detail;

  const AppActionSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.footer,
    this.leading,
    this.detail = false,
  });

  @override
  Widget build(BuildContext context) => AppFormSheet(
    title: title,
    subtitle: subtitle,
    action: leading,
    showHeaderDivider: detail,
    onClose: () => Navigator.pop(context),
    child: detail
        ? AppSheetBody(footer: footer, child: child)
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    footer == null ? 12 : AppFormSpacing.bodyBottom,
                  ),
                  child: child,
                ),
              ),
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: footer,
                ),
            ],
          ),
  );
}

/// 普通操作使用主题强调色，破坏性操作使用危险色，选项间距保持一致。
class AppSheetAction extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Color? iconColor;
  final bool destructive;
  final Widget? accessory;
  const AppSheetAction({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.iconColor,
    this.destructive = false,
    this.accessory,
  });

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? AppColors.danger
        : iconColor ?? AppColors.accent;
    final arrow = Icon(
      Icons.chevron_right,
      color: AppColors.textSecondary,
      size: 18,
    );
    return appOptionTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: color.withValues(alpha: AppColors.isDark ? .16 : .08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(
        title,
        style: TextStyles.bodyRegular.copyWith(
          color: destructive ? AppColors.danger : AppColors.textPrimary,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: TextStyles.body13Grey),
      trailing: accessory == null
          ? arrow
          : Row(mainAxisSize: MainAxisSize.min, children: [accessory!, arrow]),
      onTap: onTap,
    );
  }
}
