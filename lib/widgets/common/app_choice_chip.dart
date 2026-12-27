import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_borders.dart';
import 'app_action_button.dart';
import 'app_button_style.dart';
import 'app_ui.dart';

/// 设置、筛选和账户表单共用选中配色，避免 Material 默认色混入主题。
Widget appChoiceChip({
  Key? key,
  required Widget label,
  required bool selected,
  required ValueChanged<bool>? onSelected,
  Widget? avatar,
  bool showCheckmark = true,
  bool embedded = false,
  MaterialTapTargetSize materialTapTargetSize = MaterialTapTargetSize.padded,
  EdgeInsetsGeometry? padding,
}) => Builder(
  // 触控热区包含透明留白，填充与边框只由同一个胶囊绘制。
  builder: (context) => ChoiceChip(
    chipAnimationStyle: ChipAnimationStyle(
      selectAnimation: AnimationStyle(
        duration: AppButtonStyle.duration(context),
      ),
      enableAnimation: AnimationStyle(
        duration: AppButtonStyle.duration(context),
      ),
    ),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    materialTapTargetSize: materialTapTargetSize,
    padding: padding,
    key: key,
    label: label,
    selected: selected,
    onSelected: onSelected == null
        ? null
        : (value) {
            if (value != selected) appSelectionFeedback();
            onSelected(value);
          },
    avatar: avatar == null
        ? null
        : IconTheme.merge(
            data: IconThemeData(
              color: selected ? AppColors.onAccent : AppColors.textSecondary,
            ),
            child: avatar,
          ),
    showCheckmark: showCheckmark,
    selectedColor: AppColors.primaryButton,
    backgroundColor: embedded ? Colors.transparent : AppColors.surfaceMuted,
    surfaceTintColor: Colors.transparent,
    checkmarkColor: AppColors.onAccent,
    labelStyle: TextStyles.filterLabel.copyWith(
      color: selected
          ? AppColors.onAccent
          : embedded
          ? AppColors.accent
          : AppColors.textPrimary,
    ),
    side: embedded
        ? BorderSide.none
        : AppBorders.side(
            color: selected ? AppColors.primaryButton : AppColors.controlBorder,
          ),
  ),
);
