import '../widgets/common/app_borders.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/common/app_colors.dart';
import '../widgets/common/app_ui.dart';
import 'dart:async';
import '../l10n/l10n.dart';

/// 屏幕中间弹出的轻提示
class CenterToast {
  /// 显式保存完成后调用；调用方须先等待持久化成功。
  static void saved(BuildContext context) =>
      success(context, L10n.t('toastSaved'));

  /// 显示成功提示（绿色）
  static void success(BuildContext context, String message) {
    HapticFeedback.lightImpact();
    _show(context, message, Icons.check_circle_outline, AppColors.success);
  }

  /// 显示错误提示（红色）
  static void error(BuildContext context, String message) {
    _show(context, message, Icons.error_outline, AppColors.danger);
  }

  /// 显示警告提示（橙色）
  static void warning(BuildContext context, String message) {
    _show(context, message, Icons.warning_amber_rounded, AppColors.warning);
  }

  static void _show(
    BuildContext context,
    String message,
    IconData icon,
    Color color,
  ) {
    // 使用根浮层，让关闭表单或详情路由后仍能看到结果。
    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _CenterToastWidget(
        message: message,
        icon: icon,
        color: color,
        onDismiss: () => entry.remove(),
      ),
    );
    overlay.insert(entry);
  }
}

class _CenterToastWidget extends StatefulWidget {
  final String message;
  final IconData icon;
  final Color color;
  final VoidCallback onDismiss;

  const _CenterToastWidget({
    required this.message,
    required this.icon,
    required this.color,
    required this.onDismiss,
  });

  @override
  State<_CenterToastWidget> createState() => _CenterToastWidgetState();
}

class _CenterToastWidgetState extends State<_CenterToastWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 300),
      reverseDuration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));

    _controller.forward();

    // 1.8秒后自动消失
    _dismissTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) {
        _controller.reverse().then((_) {
          if (mounted) widget.onDismiss();
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    _controller.duration = Duration(milliseconds: reduced ? 0 : 220);
    _controller.reverseDuration = Duration(milliseconds: reduced ? 0 : 180);
    if (reduced) _controller.value = 1;
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return FadeTransition(
              opacity: _fadeAnimation,
              child: SlideTransition(
                position: MediaQuery.disableAnimationsOf(context)
                    ? const AlwaysStoppedAnimation(Offset.zero)
                    : _slideAnimation,
                child: Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.toastBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.toastBorder,
                        width: AppBorders.width,
                      ),
                      boxShadow: AppColors.toastShadow,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(widget.icon, color: widget.color, size: 20),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            widget.message,
                            style: TextStyles.subtitle.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w500,
                              decoration: TextDecoration.none,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
