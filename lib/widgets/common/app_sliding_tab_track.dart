import 'package:material_ui/material_ui.dart';

import 'app_button_style.dart';
import 'app_colors.dart';
import 'app_ui.dart';

/// 横向滑动标签共用轨道、滑块和分隔线。
class AppSlidingTabTrack extends StatelessWidget {
  const AppSlidingTabTrack({super.key, required this.child});

  static const inset = 3.0;
  static const minSelectionHeight = 38.0;
  static const animationMilliseconds = 240;

  /// 分析页和弹窗点按切页时，滑块与内容都由同一个分页位置驱动。
  static void animateTo(BuildContext context, PageController pages, int index) {
    final duration = AppButtonStyle.duration(context, animationMilliseconds);
    if (duration == Duration.zero) {
      pages.jumpToPage(index);
    } else {
      pages.animateToPage(
        index,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
  }

  static const trackRadius = BorderRadius.all(Radius.circular(16));
  static const selectionRadius = BorderRadius.all(Radius.circular(13));

  final Widget child;

  static BoxDecoration get nestedSelectionDecoration => BoxDecoration(
    color: AppColors.isDark ? AppColors.surfaceElevated : Colors.white,
    borderRadius: selectionRadius,
    boxShadow: const [
      BoxShadow(color: Color(0x20000000), blurRadius: 4, offset: Offset(0, 1)),
    ],
  );

  static BoxDecoration get selectionDecoration => BoxDecoration(
    color: AppColors.primaryButton,
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.alphaBlend(
          Colors.white.withValues(alpha: .09),
          AppColors.primaryButton,
        ),
        AppColors.primaryButton,
      ],
    ),
    borderRadius: selectionRadius,
    boxShadow: const [
      BoxShadow(color: Color(0x17000000), blurRadius: 5, offset: Offset(0, 1)),
    ],
  );

  static Widget slider(BuildContext context, double page, Key key) {
    final stretch = MediaQuery.disableAnimationsOf(context)
        ? 0.0
        : (page - page.round()).abs() * .08;
    return Transform.scale(
      scaleX: 1 + stretch,
      scaleY: 1 - stretch * .5,
      child: DecoratedBox(key: key, decoration: selectionDecoration),
    );
  }

  static TextStyle labelStyle(BuildContext context) =>
      DefaultTextStyle.of(context).style
          .merge(TextStyles.filterLabel)
          .copyWith(
            inherit: false,
            letterSpacing: 0,
            fontWeight: MediaQuery.boldTextOf(context)
                ? FontWeight.bold
                : FontWeight.w600,
          );

  static Color labelColor(double page, int index) => Color.lerp(
    AppColors.onAccent,
    AppColors.textSecondary,
    (page - index).abs().clamp(0, 1),
  )!;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.isDark ? AppColors.darkPanel : AppColors.surfaceMuted,
      borderRadius: trackRadius,
    ),
    child: ClipRRect(borderRadius: trackRadius, child: child),
  );
}

class AppSlidingTabDividers extends StatelessWidget {
  const AppSlidingTabDividers({
    super.key,
    required this.count,
    this.keyPrefix,
    this.starts,
  });

  final int count;
  final List<double>? starts;
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        const inset = AppSlidingTabTrack.inset;
        final width = (box.maxWidth - 2 * inset) / count;
        final side = (box.maxHeight - 2 * inset) * .28 + inset;
        return Stack(
          children: [
            for (var i = 1; i < count; i++)
              PositionedDirectional(
                start: inset + (starts?[i] ?? width * i) - .5,
                top: side,
                bottom: side,
                width: 1,
                child: ColoredBox(
                  key: keyPrefix == null ? null : ValueKey('$keyPrefix-$i'),
                  color: AppColors.textSecondary.withValues(alpha: .22),
                ),
              ),
          ],
        );
      },
    ),
  );
}
