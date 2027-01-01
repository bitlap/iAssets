import 'app_press_motion.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';

import '../../l10n/l10n.dart';
import 'app_button_style.dart';

/// 异步操作原位显示进度并阻止连点，异常仍交给原有业务层处理。
class AppActionButton extends StatefulWidget {
  final Key? buttonKey;
  final FutureOr<void> Function()? onTap;
  final String text;
  final Color? background;
  final bool loading;
  final bool autoLoading;
  final Gradient? gradient;

  const AppActionButton({
    super.key,
    this.buttonKey,
    required this.onTap,
    required this.text,
    this.background,
    this.loading = false,
    this.autoLoading = true,
    this.gradient,
  });

  @override
  State<AppActionButton> createState() => _AppActionButtonState();
}

class _AppActionButtonState extends State<AppActionButton> {
  bool _pending = false;
  Future<void> _run() async {
    if (_pending || widget.loading || widget.onTap == null) return;
    final result = widget.onTap!();
    if (result is! Future) return;
    // 自管加载提示的表单同样需要防止重复提交。
    if (mounted) setState(() => _pending = true);
    try {
      await result;
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = (_pending && widget.autoLoading) || widget.loading;
    final enabled = widget.onTap != null && !_pending && !widget.loading;
    final style =
        AppButtonStyle.filled(
          busy: busy,
          background: busy || widget.gradient == null
              ? widget.background
              : Colors.transparent,
        ).copyWith(
          foregroundBuilder: (context, states, child) =>
              child ?? const SizedBox.shrink(),
        );
    final button = FilledButton(
      key: widget.buttonKey,
      onPressed: enabled ? _run : null,
      style: style,
      child: AppButtonLabel(text: widget.text, loading: busy),
    );
    return AppPressMotion(
      effect: AppPress.primary,
      enabled: enabled,
      child: widget.gradient == null || !enabled
          ? button
          : DecoratedBox(
              decoration: BoxDecoration(
                gradient: widget.gradient,
                borderRadius: BorderRadius.circular(24),
              ),
              child: button,
            ),
    );
  }
}

/// 筛选等明确选择动作才触发轻触觉反馈，普通按钮沿用系统反馈。
void appSelectionFeedback() => HapticFeedback.selectionClick();

/// 同时为原文案和进度文案预留空间，切换状态时宽高保持稳定。
class AppButtonLabel extends StatelessWidget {
  final String text;
  final bool loading;
  const AppButtonLabel({super.key, required this.text, required this.loading});
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: loading,
    // 保留两种文案的最大尺寸，只绘制当前项，减少玻璃浮层中叠放的透明层。
    child: IndexedStack(
      index: loading ? 1 : 0,
      alignment: Alignment.center,
      children: [
        Text(text, textAlign: TextAlign.center),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            SizedBox.square(
              dimension: 16,
              child: loading && !MediaQuery.disableAnimationsOf(context)
                  ? const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    )
                  : loading
                  ? const Icon(Icons.hourglass_top_rounded, size: 16)
                  : const SizedBox.shrink(),
            ),
            Text(
              L10n.t(text == L10n.t('btnSave') ? 'btnSaving' : 'btnProcessing'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ],
    ),
  );
}
