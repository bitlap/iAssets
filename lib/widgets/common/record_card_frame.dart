import 'package:material_ui/material_ui.dart';

import 'app_borders.dart';
import 'app_colors.dart';
import 'app_ui.dart';

/// 交易、股息和钱包列表共用的记录外框。高度可由内容决定。
class RecordCardFrame extends StatelessWidget {
  static const padding = 12.0;
  static const logoSize = 36.0;
  static const logoGap = 10.0;
  static const columnGap = 12.0;

  const RecordCardFrame({
    super.key,
    required this.logo,
    required this.accent,
    required this.child,
    this.height,
    this.selected = false,
    this.bottomGap = AppLayout.listItemGap,
  });
  final Widget logo, child;

  /// A null accent leaves an interactive leading control unframed.
  final Color? accent;
  final double? height;
  final bool selected;
  final double bottomGap;

  static TextStyle get titleStyle =>
      TextStyles.body13.copyWith(fontWeight: FontWeight.w600);
  static TextStyle summaryStyle(Color accent) =>
      TextStyles.body13.copyWith(color: accent, fontWeight: FontWeight.bold);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      margin: EdgeInsets.only(bottom: bottomGap),
      padding: const EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: selected
            ? Color.alphaBlend(
                AppColors.accent.withValues(alpha: .1),
                AppColors.surface,
              )
            : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: selected ? AppColors.accent : AppColors.border,
          width: AppBorders.width,
        ),
      ),
      child: Row(
        children: [
          if (accent case final color?)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: color.withValues(alpha: .15),
                child: SizedBox.square(dimension: logoSize, child: logo),
              ),
            )
          else
            logo,
          const SizedBox(width: logoGap),
          Expanded(child: child),
        ],
      ),
    );
  }
}
