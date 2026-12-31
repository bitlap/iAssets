import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../services/notification_access.dart';
import '../../utils/center_toast.dart';
import 'app_colors.dart';
import 'confirm_delete_dialog.dart';

/// Invoked only by a user action, never by a background job or page load.
Future<bool> ensureNotificationAccess(
  BuildContext context,
  String title,
) async {
  try {
    final decision = await NotificationAccess.requestForReminder();
    if (decision != null) return decision;
    if (!context.mounted) return false;
    final open = await ConfirmDeleteDialog.show(
      context,
      title: title,
      content: L10n.t('reminderAllow'),
      icon: Icons.notifications_none_rounded,
      iconColor: AppColors.accent,
      confirmText: L10n.t('notificationSettings'),
      confirmColor: AppColors.primaryButton,
    );
    if (!open || !context.mounted) return false;
    return await NotificationAccess.openSettings();
  } catch (error) {
    if (context.mounted) CenterToast.failure(context, error);
    return false;
  }
}
