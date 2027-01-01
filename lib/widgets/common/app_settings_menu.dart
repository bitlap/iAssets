import 'app_press_motion.dart';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import 'app_colors.dart';
import 'app_glass.dart';
import 'app_popup_menu.dart';
import 'app_ui.dart';

typedef SettingsMenuEntry = (IconData, String, VoidCallback);

/// 主导航与独立投研页共用齿轮及菜单。独立页的导航栏已提供玻璃背景。
class AppSettingsMenu extends StatelessWidget {
  const AppSettingsMenu({
    super.key,
    required this.entries,
    this.inGlassGroup = false,
  });

  final List<SettingsMenuEntry> entries;
  final bool inGlassGroup;

  @override
  Widget build(BuildContext context) {
    const inset = 12.0, icon = 20.0, gap = 8.0;
    final screen = MediaQuery.sizeOf(context);
    final style = DefaultTextStyle.of(context).style
        .merge(TextStyles.bodyRegular)
        .copyWith(fontWeight: FontWeight.w400);
    var widest = 0.0;
    for (final (_, label, _) in entries) {
      final width = TextPainter.computeWidth(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      );
      if (width > widest) widest = width;
    }
    final width = (widest.ceilToDouble() + inset * 2 + icon + gap).clamp(
      0.0,
      (screen.width - 32).clamp(0.0, 320.0),
    );
    final button = AppPopupMenuButton<VoidCallback>(
      tooltip: L10n.t('settingsTitle'),
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: screen.height * .65,
      ),
      icon: Icon(
        Icons.settings_outlined,
        color: AppColors.headerAction,
        size: 24,
      ),
      onSelected: (open) => open(),
      itemBuilder: (_) => [
        for (final (symbol, label, open) in entries)
          PopupMenuItem(
            value: open,
            height: 48,
            padding: const EdgeInsets.symmetric(
              horizontal: inset,
              vertical: 10,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: gap,
              children: [
                Icon(symbol, color: AppColors.textPrimary, size: icon),
                Flexible(child: Text(label, style: style)),
              ],
            ),
          ),
      ],
    );
    if (inGlassGroup) return button;
    return AppPressMotion(
      effect: AppPress.icon,
      child: AppGlass(borderRadius: BorderRadius.circular(24), child: button),
    );
  }
}
