import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// 中性轮廓共用股息卡片的半点细线；交互状态通过颜色区分，不加粗。
class AppBorders {
  AppBorders._();

  static const double width = .5;

  static Color colorFor(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0xFF1C1C1E)
      : AppColors.lightBorder;

  static Color dividerColorFor(Brightness brightness) =>
      brightness == Brightness.dark
      ? AppColors.darkPanelBorder
      : AppColors.lightBorder;

  static BorderSide side({Color? color, Brightness? brightness}) => BorderSide(
    color:
        color ?? (brightness == null ? AppColors.border : colorFor(brightness)),
    width: width,
  );
}
