import 'custom_stock_image.dart';
import '../services/backup_export_policy.dart' show ProtectedBackupDestination;
import '../services/serde/replicated_document.dart'
    show SyncConflictException, StockTradeConflictException;
import '../services/icloud_storage.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import '../widgets/common/app_glass.dart';
import '../widgets/common/operation_feedback_anchor.dart';
import '../widgets/common/demo_scope.dart';

/// 全 App 共用的底部操作结果提示；保留旧名称以兼容现有调用。
/// 根浮层保证表单关闭后仍可见，新提示替换旧提示，不积压过时结果。
class CenterToast {
  static int _revision = 0;
  static int get revision => _revision;
  static const duration = Duration(seconds: 2);
  static VoidCallback? _dismissActive;
  static OverlayState? _activeOverlay;

  static void saved(BuildContext context, {String? message}) {
    if (!context.mounted) return;
    if (DemoScope.read(context) != null) {
      success(context, message ?? L10n.t('guideDemo'));
      return;
    }
    final cloudError = IcloudStorage.pendingCloudError;
    if (cloudError != null) {
      warning(
        context,
        L10n.t('operationCloudReason')
            .replaceAll('{reason}', reason(cloudError)),
      );
    } else {
      success(context, message ?? L10n.t('toastSaved'));
    }
  }

  static void success(BuildContext context, String message) {
    HapticFeedback.lightImpact();
    _show(context, message, _Kind.success);
  }

  static void error(BuildContext context, String message) =>
      _show(context, message, _Kind.error);
  static void warning(BuildContext context, String message) =>
      _show(context, message, _Kind.warning);
  static void info(BuildContext context, String message) =>
      _show(context, message, _Kind.info);

  /// 只显示安全、可本地化的原因，不把路径、凭证或原始异常直接交给用户。
  static String reason(Object error) {
    if (error is ProtectedBackupDestination) {
      return L10n.t('backupInvalidFileName');
    }
    if (error is CustomStockImageException) {
      return L10n.t(
        error.reason == CustomStockImageFailure.tooLarge
            ? 'imageTooLarge'
            : 'imageInvalid',
      );
    }
    if (error is StockTradeConflictException) {
      return L10n.t('syncTradeConflict');
    }
    if (error is SyncConflictException) {
      return '${L10n.t('syncRecovery')}: ${L10n.t('syncVersions')}';
    }
    if (error is TimeoutException) return L10n.t('operationTimeout');
    if (error is SocketException) return L10n.t('operationNetwork');
    if (error is FormatException) {
      return L10n.t('operationInvalidData');
    }
    if (error is FileSystemException) {
      return L10n.t(switch (error.osError?.errorCode) {
        1 || 13 => 'operationPermission',
        30 => 'operationReadOnly',
        28 => 'operationStorageFull',
        2 => 'operationFileMissing',
        _ => 'operationStorageError',
      });
    }
    if (error is PlatformException) {
      return L10n.t(switch (error.code) {
        'cloud_unavailable' || 'cloud_identity' => 'syncCloudUnavailable',
        'cloud_pending' => 'syncCloudPending',
        'cloud_account_changed' => 'syncAccountChanged',
        'network_error' || 'network' => 'operationNetwork',
        'permission_denied' ||
        'permissionDenied' ||
        'photo_access_denied' ||
        'photo_access_restricted' ||
        'camera_access_denied' ||
        'camera_access_restricted' => 'operationPermission',
        _ => 'operationUnknownError',
      });
    }
    return L10n.t('operationUnknownError');
  }

  /// 已有具体原因时不再叠加通用失败句；未知错误才使用调用方的安全说明。
  static String failureText(Object cause, {String? message}) {
    if (cause is FormatException && message == L10n.t('backupImportFail')) {
      return message!;
    }
    final detail = reason(cause);
    return detail == L10n.t('operationUnknownError') && message != null
        ? message
        : detail;
  }

  static void failure(BuildContext context, Object cause, {String? message}) =>
      error(context, failureText(cause, message: message));

  static void _show(BuildContext context, String message, _Kind kind) {
    if (!context.mounted) return;
    _revision++;
    if (kind == _Kind.error) OperationFeedbackAnchor.reportFailure(message);
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    if (_activeOverlay?.mounted == true) _dismissActive?.call();
    late final OverlayEntry entry;
    var removed = false;
    void dismiss() {
      if (removed) return;
      removed = true;
      if (overlay.mounted) entry.remove();
      entry.dispose();
      if (identical(_dismissActive, dismiss)) _dismissActive = null;
    }

    entry = OverlayEntry(
      builder: (_) =>
          _OperationToast(message: message, kind: kind, onDismiss: dismiss),
    );
    _dismissActive = dismiss;
    _activeOverlay = overlay;
    overlay.insert(entry);
  }
}

enum _Kind { success, error, warning, info }

class _OperationToast extends StatefulWidget {
  const _OperationToast({
    required this.message,
    required this.kind,
    required this.onDismiss,
  });
  final String message;
  final _Kind kind;
  final VoidCallback onDismiss;
  @override
  State<_OperationToast> createState() => _OperationToastState();
}

class _OperationToastState extends State<_OperationToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  late final Timer _dismissTimer, _exitTimer;
  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      reverseDuration: const Duration(milliseconds: 180),
    )..forward();
    _exitTimer = Timer(
      CenterToast.duration - const Duration(milliseconds: 180),
      () {
        if (mounted && !MediaQuery.disableAnimationsOf(context)) {
          _animation.reverse();
        }
      },
    );
    _dismissTimer = Timer(CenterToast.duration, widget.onDismiss);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _animation.value = 1;
  }

  @override
  void dispose() {
    _dismissTimer.cancel();
    _exitTimer.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final color = switch (widget.kind) {
      _Kind.success => dark ? const Color(0xFF81D99B) : const Color(0xFF1B7138),
      _Kind.error => dark ? const Color(0xFFFFA49E) : const Color(0xFFB3261E),
      _Kind.warning => dark ? const Color(0xFFFFD477) : const Color(0xFF855300),
      _Kind.info => dark ? const Color(0xFF99C2FF) : const Color(0xFF0057B8),
    };
    final icon = switch (widget.kind) {
      _Kind.success => Icons.check_circle_outline,
      _Kind.error => Icons.error_outline,
      _Kind.warning => Icons.warning_amber_rounded,
      _Kind.info => Icons.info_outline,
    };
    return ListenableBuilder(
      listenable: OperationFeedbackAnchor.changes,
      builder: (context, _) => Positioned(
        left: media.padding.left + 16,
        right: media.padding.right + 16,
        bottom: OperationFeedbackAnchor.bottomInset(context),
        child: IgnorePointer(
          child: FadeTransition(
            opacity: _animation,
            child: SlideTransition(
              position:
                  Tween<Offset>(
                    begin: const Offset(0, -.08),
                    end: Offset.zero,
                  ).animate(
                    CurvedAnimation(parent: _animation, curve: Curves.easeOut),
                  ),
              child: Semantics(
                liveRegion: true,
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: AppGlass(
                      key: const ValueKey('operation-feedback'),
                      panel: true,
                      tint: dark
                          ? const Color(0xFF25262B)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(20),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Row(
                            children: [
                              Icon(icon, color: color, size: 22),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  widget.message,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 1.35,
                                    color: dark
                                        ? const Color(0xFFF5F5F7)
                                        : const Color(0xFF181B20),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
