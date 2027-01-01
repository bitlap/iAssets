import 'package:flutter/gestures.dart' show kTouchSlop, kPrimaryButton;
import 'package:material_ui/material_ui.dart';

enum AppPress {
  icon(1.10),
  choice(1.04),
  primary(.97),
  row(.99);

  const AppPress(this.scale);
  final double scale;
}

/// 只处理视觉反馈。点击、长按、拖动和语义仍由原控件处理。
class AppPressMotion extends StatefulWidget {
  const AppPressMotion({
    super.key,
    required this.child,
    required this.effect,
    this.enabled = true,
    this.highlighted = false,
    this.foreground = false,
  });
  final Widget child;
  final AppPress effect;
  final bool enabled;
  final bool highlighted;
  final bool foreground;

  @override
  State<AppPressMotion> createState() => _AppPressMotionState();
}

class _AppPressMotionState extends State<AppPressMotion> {
  int? _pointer;
  Offset _origin = Offset.zero;

  void _release(PointerEvent event) {
    if (mounted && event.pointer == _pointer) setState(() => _pointer = null);
  }

  @override
  void deactivate() {
    // 拖拽重排可能先移除原行，再向原命中路径派发移动和松手事件。
    _pointer = null;
    super.deactivate();
  }

  @override
  void didUpdateWidget(AppPressMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _pointer = null;
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active = widget.enabled && !reduced;
    final down = active && (_pointer != null || widget.highlighted);
    final scale = down ? widget.effect.scale : 1.0;
    final duration = reduced
        ? Duration.zero
        : Duration(milliseconds: down ? 90 : 140);
    return Listener(
      onPointerDown: active
          ? (event) {
              if (_pointer != null || event.buttons != kPrimaryButton) return;
              _origin = event.position;
              setState(() => _pointer = event.pointer);
            }
          : null,
      onPointerMove: (event) {
        if ((event.position - _origin).distanceSquared >
            kTouchSlop * kTouchSlop) {
          _release(event);
        }
      },
      onPointerCancel: _release,
      onPointerUp: _release,
      child: widget.foreground
          ? AnimatedScale(
              scale: scale,
              duration: duration,
              curve: Curves.easeOutCubic,
              child: widget.child,
            )
          : TweenAnimationBuilder<double>(
              tween: Tween(end: scale),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (context, value, child) => Transform.scale(
                scale: value,
                transformHitTests: false,
                child: child,
              ),
              child: widget.child,
            ),
    );
  }
}

/// 复用原 InkWell 的命中范围、键盘焦点和长按行为，只缩放行内容。
InkWell appPressTile({
  Key? key,
  required Widget child,
  required VoidCallback? onTap,
  VoidCallback? onLongPress,
  BorderRadius? borderRadius,
  AppPress effect = AppPress.row,
}) => InkWell(
  key: key,
  onTap: onTap,
  onLongPress: onLongPress,
  borderRadius: borderRadius,
  child: AppPressMotion(
    enabled: onTap != null || onLongPress != null,
    effect: effect,
    child: child,
  ),
);
