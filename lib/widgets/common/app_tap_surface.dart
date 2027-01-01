import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_press_motion.dart';

export 'app_press_motion.dart' show AppPress;

/// 自绘操作入口保留原布局，补齐键盘、触摸反馈及可访问按钮语义。
class AppTapSurface extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget child;
  final BorderRadius borderRadius;
  final AppPress effect;
  final bool? selected;
  final Size minimumSize;
  const AppTapSurface({
    super.key,
    required this.onTap,
    required this.child,
    this.effect = AppPress.primary,
    this.selected,
    this.minimumSize = const Size(44, 44),
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });
  @override
  State<AppTapSurface> createState() => _AppTapSurfaceState();
}

class _AppTapSurfaceState extends State<AppTapSurface> {
  bool _highlighted = false, _focused = false, _hovered = false;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.selected,
    enabled: widget.onTap != null,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: widget.minimumSize.width,
        minHeight: widget.minimumSize.height,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onFocusChange: (value) => setState(() => _focused = value),
          onHover: (value) => setState(() => _hovered = value),
          borderRadius: widget.borderRadius,
          splashFactory: NoSplash.splashFactory,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          onHighlightChanged: (value) => setState(() => _highlighted = value),
          child: AppPressMotion(
            effect: widget.effect,
            enabled: widget.onTap != null,
            highlighted: _highlighted,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: widget.borderRadius,
                color: _highlighted
                    ? AppColors.accent.withValues(alpha: .08)
                    : _focused
                    ? AppColors.accent.withValues(alpha: .12)
                    : _hovered
                    ? AppColors.accent.withValues(alpha: .04)
                    : Colors.transparent,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    ),
  );
}
