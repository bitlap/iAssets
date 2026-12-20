import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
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
  late final _states = WidgetStatesController()..addListener(_syncPressed);
  final _pressed = ValueNotifier(false);

  void _syncPressed() {
    void update() {
      if (mounted) _pressed.value = _states.value.contains(WidgetState.pressed);
    }

    if (_pressed.value == _states.value.contains(WidgetState.pressed)) return;
    // Material 会在自身构建时同步 disabled/pressed，父层动效延后一帧更新。
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => update());
    } else {
      update();
    }
  }

  @override
  void dispose() {
    _states.dispose();
    _pressed.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (_pending || widget.loading || widget.onTap == null) return;
    final result = widget.onTap!();
    if (result is! Future) return;
    if (!widget.autoLoading) {
      await result;
      return;
    }
    if (mounted) setState(() => _pending = true);
    try {
      await result;
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _pending || widget.loading;
    final enabled = widget.onTap != null && !busy;
    final style =
        AppButtonStyle.filled(
          background: widget.gradient == null
              ? widget.background
              : Colors.transparent,
        ).copyWith(
          foregroundBuilder: (context, states, child) =>
              child ?? const SizedBox.shrink(),
        );
    final button = FilledButton(
      key: widget.buttonKey,
      statesController: _states,
      onPressed: enabled ? _run : null,
      // 处理中仍保留主操作颜色，用进度及无障碍状态说明不可重复提交。
      style: busy
          ? style.copyWith(
              backgroundColor: WidgetStatePropertyAll(
                widget.background ?? const Color(0xFF0066DD),
              ),
              foregroundColor: const WidgetStatePropertyAll(Colors.white),
            )
          : style,
      child: AppButtonLabel(text: widget.text, loading: busy),
    );
    return ValueListenableBuilder<bool>(
      valueListenable: _pressed,
      child: widget.gradient == null || !enabled
          ? button
          : DecoratedBox(
              decoration: BoxDecoration(
                gradient: widget.gradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: button,
            ),
      builder: (context, pressed, child) {
        final reduced = MediaQuery.disableAnimationsOf(context);
        return TweenAnimationBuilder<double>(
          tween: Tween(end: pressed && !reduced ? .98 : 1),
          duration: AppButtonStyle.duration(context, pressed ? 90 : 140),
          curve: Curves.easeOutCubic,
          builder: (context, scale, child) => Transform.scale(
            scale: scale,
            transformHitTests: false,
            child: child,
          ),
          child: child,
        );
      },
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
    child: Stack(
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          excluding: loading,
          child: IgnorePointer(
            ignoring: loading,
            child: Opacity(
              opacity: loading ? 0 : 1,
              child: Text(text, textAlign: TextAlign.center),
            ),
          ),
        ),
        ExcludeSemantics(
          excluding: !loading,
          child: IgnorePointer(
            ignoring: !loading,
            child: Opacity(
              opacity: loading ? 1 : 0,
              child: Wrap(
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
                    L10n.t(
                      text == L10n.t('btnSave') ? 'btnSaving' : 'btnProcessing',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
