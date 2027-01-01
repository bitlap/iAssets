import 'app_press_motion.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_borders.dart';

/// 按钮共用的尺寸、状态和动效；最小高度不限制大字体自然增高。
class AppButtonStyle {
  AppButtonStyle._();

  static ButtonStyle inlineAction(TextStyle textStyle) => TextButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size.square(44),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: textStyle,
  );

  static Duration duration(BuildContext context, [int milliseconds = 160]) =>
      Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context)
            ? 0
            : milliseconds,
      );

  static Widget pressedContent(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => _content(context, states, child, AppPress.primary);

  static Widget pressedIcon(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => _content(context, states, child, AppPress.icon);

  static Widget _content(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
    AppPress effect,
  ) {
    if (child == null) return const SizedBox.shrink();
    if (context.findAncestorWidgetOfExactType<AppPressMotion>() != null) {
      return child;
    }
    return AppPressMotion(
      effect: effect,
      foreground: true,
      enabled: !states.contains(WidgetState.disabled),
      highlighted: states.contains(WidgetState.pressed),
      child: child,
    );
  }

  static ButtonStyle base({bool compact = false}) => ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(44, compact ? 44 : 48)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: compact ? 8 : 16, vertical: 12),
    ),
    textStyle: const WidgetStatePropertyAll(
      TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    elevation: const WidgetStatePropertyAll(0),
    animationDuration: const Duration(milliseconds: 140),
    splashFactory: NoSplash.splashFactory,
    foregroundBuilder: pressedContent,
    tapTargetSize: MaterialTapTargetSize.padded,
  );

  static ButtonStyle filled({
    Color? background,
    bool? dark,
    bool busy = false,
  }) {
    final isDark = dark ?? AppColors.isDark;
    final color = background ?? AppColors.primaryButton;
    // While processing, taps are disabled but the action remains active.
    if (busy) {
      return base().copyWith(
        backgroundColor: WidgetStatePropertyAll(color),
        foregroundColor: const WidgetStatePropertyAll(AppColors.onAccent),
      );
    }
    return base().copyWith(
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return isDark ? const Color(0xFF252731) : const Color(0xFFE9E9EF);
        }
        if (states.contains(WidgetState.pressed)) {
          return Color.alphaBlend(Colors.black.withValues(alpha: .12), color);
        }
        return color;
      }),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? (isDark ? const Color(0xFFA0A1AC) : const Color(0xFF767680))
            : Colors.white,
      ),
      overlayColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.focused) ||
                states.contains(WidgetState.hovered)
            ? Colors.white.withValues(alpha: .10)
            : Colors.transparent,
      ),
    );
  }

  static ButtonStyle outlined({bool? dark, Color? borderColor}) {
    final isDark = dark ?? AppColors.isDark;
    final color = isDark ? Colors.white : const Color(0xFF111111);
    return base().copyWith(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? color.withValues(alpha: .45)
            : color,
      ),
      side: WidgetStatePropertyAll(
        AppBorders.side(
          color: borderColor,
          brightness: isDark ? Brightness.dark : Brightness.light,
        ),
      ),
      overlayColor: WidgetStatePropertyAll(color.withValues(alpha: .06)),
    );
  }

  static ButtonStyle text({bool? dark}) => base(compact: true).copyWith(
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? (dark ?? AppColors.isDark
                ? const Color(0xFF8E8E93)
                : const Color(0xFF767680))
          : (dark ?? AppColors.isDark
                ? const Color(0xFF5B9CF6)
                : const Color(0xFF007AFF)),
    ),
    overlayColor: WidgetStatePropertyAll(
      AppColors.primaryButton.withValues(alpha: .08),
    ),
  );
}
