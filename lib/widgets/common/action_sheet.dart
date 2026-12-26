import 'scroll_edges.dart';
import 'demo_scope.dart';
import 'app_option_tile.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_ui.dart';
import 'form_sheet.dart';

/// 手机保留底部手势。平板分屏时仍按所在显示器选择居中弹窗，
/// 实际宽高受当前窗口约束，旋转和键盘弹出不会重建表单路由。
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool? useRootNavigator,
}) {
  final root = useRootNavigator ?? DemoScope.read(context) == null;
  final scrim = Theme.of(context).dialogTheme.barrierColor;
  final display = View.of(context).display;
  if (MediaQuery.sizeOf(context).shortestSide >= 600 ||
      display.size.shortestSide / display.devicePixelRatio >= 600) {
    return showDialog<T>(
      context: context,
      useRootNavigator: root,
      barrierColor: scrim,
      animationStyle: appSheetAnimationStyle(context),
      builder: (context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: SizedBox(
            width: 560,
            child: AppSheetDialog(child: Builder(builder: builder)),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: root,
    barrierColor: scrim,
    sheetAnimationStyle: appSheetAnimationStyle(context),
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: builder,
  );
}

AnimationStyle appSheetAnimationStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? AnimationStyle.noAnimation
    : const AnimationStyle(
        duration: Duration(milliseconds: 260),
        reverseDuration: Duration(milliseconds: 220),
      );

/// 操作菜单随内容展开，较小窗口下正文滚动，标题和底部操作保留。
class AppActionSheet extends StatelessWidget {
  static const anchoredConstraints = BoxConstraints.tightFor(width: 280);

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? footer;
  final Widget? leading;
  final bool detail;
  final bool anchored;

  const AppActionSheet({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.footer,
    this.leading,
    this.detail = false,
    this.anchored = false,
  });

  @override
  Widget build(BuildContext context) => anchored
      ? Semantics(
          // 菜单由股票卡片直接展开，读屏仍能区分同一股票的不同账户。
          label: subtitle,
          child: IntrinsicWidth(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: child,
            ),
          ),
        )
      : AppFormSheet(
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
                      ).withScrollEdges(footer: footer != null),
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
  final bool compact;
  final Widget? accessory;
  const AppSheetAction({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.iconColor,
    this.destructive = false,
    this.compact = false,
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
    final leading = Container(
      width: compact ? 32 : 38,
      height: compact ? 32 : 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: AppColors.isDark ? .16 : .08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 20),
    );
    final label = Text(
      title,
      style: TextStyles.bodyRegular.copyWith(
        color: destructive ? AppColors.danger : AppColors.textPrimary,
      ),
    );
    if (compact) {
      return InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              spacing: 8,
              children: [
                leading,
                Expanded(child: label),
                arrow,
              ],
            ),
          ),
        ),
      );
    }
    return appOptionTile(
      leading: leading,
      title: label,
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
