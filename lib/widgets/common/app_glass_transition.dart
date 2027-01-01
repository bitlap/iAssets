import 'package:material_ui/material_ui.dart';

enum GlassPresentation { menu, dialog, sheet }

/// 菜单、居中弹窗和底部面板共用路由进度，不创建额外的动画控制器。
class AppGlassTransition extends StatelessWidget {
  static const menuMs = 320;
  static const enter = Duration(milliseconds: 320);
  static const exit = Duration(milliseconds: 260);

  static AnimationStyle timing(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: enter, reverseDuration: exit);

  final Animation<double> progress;
  final GlassPresentation presentation;
  final Alignment origin;
  final Widget child;

  const AppGlassTransition({
    super.key,
    required this.progress,
    required this.presentation,
    required this.child,
    this.origin = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final sheet = presentation == GlassPresentation.sheet;
    // 底部面板的垂直移动和拖拽交给 BottomSheet。轻微回弹使用同一条
    // 连续曲线，手势中途取消或快速反向时不会跳到另一条曲线。
    return AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) {
        final t = progress.value;
        // 给缩放保留可见的行程，收起时先缩回触发点，最后再淡出。
        final spring = const Cubic(.33, .42, .44, 1.15).transform(t);
        final (x, y) = switch (presentation) {
          GlassPresentation.menu => (.38, .23),
          GlassPresentation.dialog => (.78, .78),
          GlassPresentation.sheet => (.88, .94),
        };
        return Transform.scale(
          alignment: sheet ? Alignment.bottomCenter : origin,
          scaleX: x + (1 - x) * spring,
          scaleY: y + (1 - y) * spring,
          // 入场初段才淡入，避免在玻璃后方持续叠加半透明图层。
          child: Opacity(
            opacity: sheet
                ? 1
                : const Interval(0, .36, curve: Curves.easeOut).transform(t),
            child: child,
          ),
        );
      },
    );
  }
}

/// 保留 DialogRoute 的焦点、无障碍、主题、遮罩和安全区行为。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = true,
  Color? barrierColor,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push<T>(
    _GlassDialogRoute<T>(
      context: context,
      builder: builder,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierColor:
          barrierColor ??
          DialogTheme.of(context).barrierColor ??
          Colors.black54,
      timing: AppGlassTransition.timing(context),
    ),
  );
}

class _GlassDialogRoute<T> extends DialogRoute<T> {
  _GlassDialogRoute({
    required super.context,
    required super.builder,
    required super.themes,
    required super.barrierColor,
    required AnimationStyle timing,
  }) : reverseTransitionDuration =
           timing.reverseDuration ?? timing.duration ?? Duration.zero,
       super(
         animationStyle: timing,
         traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
       );

  @override
  final Duration reverseTransitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => AppGlassTransition(
    progress: animation,
    presentation: GlassPresentation.dialog,
    child: child,
  );
}
