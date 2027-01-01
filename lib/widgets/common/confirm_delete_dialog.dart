import 'app_glass_transition.dart';

import 'package:material_ui/material_ui.dart';

import '../../config/app_config.dart';
import 'app_borders.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'dialog_utils.dart';

/// 删除及其他需要二次确认的操作共用布局，长文案与大字体可滚动。
class ConfirmDeleteDialog extends StatelessWidget {
  final String title;
  final String content;
  final VoidCallback onConfirm;

  const ConfirmDeleteDialog({
    super.key,
    required this.title,
    required this.content,
    required this.onConfirm,
  });

  /// 默认显示删除操作，可指定图标、按钮文案及颜色用于其他确认场景。
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String content,
    Widget? details,
    IconData icon = Icons.delete_outline,
    Color iconColor = AppColors.danger,
    String? confirmText,
    Color confirmColor = AppColors.destructiveButton,
  }) => showAppDialog<bool>(
    context: context,
    builder: (ctx) => _ConfirmationDialog(
      title: title,
      content: content,
      details: details,
      icon: icon,
      iconColor: iconColor,
      confirmText: confirmText ?? AppConfig.btnDelete,
      confirmColor: confirmColor,
      onCancel: () => Navigator.pop(ctx, false),
      onConfirm: () => Navigator.pop(ctx, true),
    ),
  ).then((value) => value ?? false);

  @override
  Widget build(BuildContext context) => _ConfirmationDialog(
    title: title,
    content: content,
    icon: Icons.delete_outline,
    iconColor: AppColors.danger,
    confirmText: AppConfig.btnDelete,
    confirmColor: AppColors.destructiveButton,
    onCancel: () => Navigator.pop(context),
    onConfirm: () {
      onConfirm();
      Navigator.pop(context);
    },
  );
}

class _ConfirmationDialog extends StatelessWidget {
  final String title, content, confirmText;
  final Widget? details;
  final IconData icon;
  final Color iconColor, confirmColor;
  final VoidCallback onCancel, onConfirm;

  const _ConfirmationDialog({
    required this.title,
    required this.content,
    this.details,
    required this.confirmText,
    required this.icon,
    required this.iconColor,
    required this.confirmColor,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) => dialogFrame(
    context: context,
    insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: .15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
        ),
        const SizedBox(height: 12),
        Text(title, textAlign: TextAlign.center, style: TextStyles.dialogTitle),
        const SizedBox(height: 8),
        Text(
          content,
          textAlign: TextAlign.center,
          style: TextStyles.subtitle.copyWith(height: 1.4),
        ),
        if (details != null) ...[const SizedBox(height: 12), details!],
        const SizedBox(height: 20),
        actionButtonRow(
          onCancel: onCancel,
          onConfirm: onConfirm,
          confirmText: confirmText,
          confirmBgColor: confirmColor,
        ),
      ],
    ),
  );
}

class AppDeleteBackground extends StatelessWidget {
  const AppDeleteBackground({
    super.key,
    required this.margin,
    required this.radius,
  });
  final EdgeInsetsGeometry margin;
  final double radius;
  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    decoration: BoxDecoration(
      color: AppColors.danger.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: AppColors.danger.withValues(alpha: 0.4),
        width: AppBorders.width,
      ),
    ),
    alignment: AlignmentDirectional.centerEnd,
    padding: const EdgeInsetsDirectional.only(end: 20),
    child: Icon(Icons.delete, color: AppColors.danger, size: 22),
  );
}
