import '../../utils/currency_util.dart';
import 'app_popup_menu.dart';
import 'app_borders.dart';
import 'app_tap_surface.dart';

import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_menu_selection.dart';
import 'app_ui.dart';
import 'app_menu_layout.dart';

Widget buildPercentSelector(
  BuildContext context,
  double selected,
  ValueChanged<double> onChanged,
) {
  final values = List.generate(21, (i) => i * 5.0);
  return Builder(
    builder: (btnCtx) {
      return AppTapSurface(
        onTap: () async {
          final RenderBox button = btnCtx.findRenderObject() as RenderBox;
          final result = await showAppMenu<double>(
            context: btnCtx,
            constraints: appFieldMenuConstraints(context, button.size.width),
            items: values.map((v) {
              final isSel = v == selected;
              return PopupMenuItem<double>(
                value: v,
                height: 48,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: AppMenuSelection(
                  selected: isSel,
                  child: Text(
                    '${CurrencyUtil.formatDecimal(v)}%',
                    style: TextStyles.body13.copyWith(
                      fontWeight: isSel ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ),
              );
            }).toList(),
          );
          if (btnCtx.mounted && result != null) onChanged(result);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.controlBorder,
              width: AppBorders.width,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${CurrencyUtil.formatDecimal(selected)}%',
                style: TextStyles.bodyMedium,
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down,
                size: 18,
                color: AppColors.textTertiary,
              ),
            ],
          ),
        ),
      );
    },
  );
}
