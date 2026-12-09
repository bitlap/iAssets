import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_ui.dart';

/// 设置、筛选和账户表单共用选中配色，避免 Material 默认色混入主题。
ChoiceChip appChoiceChip({
  Key? key,
  required Widget label,
  required bool selected,
  required ValueChanged<bool>? onSelected,
  Widget? avatar,
  bool showCheckmark = true,
}) => ChoiceChip(
  key: key,
  label: label,
  selected: selected,
  onSelected: onSelected,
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
  backgroundColor: AppColors.surface,
  surfaceTintColor: Colors.transparent,
  checkmarkColor: AppColors.onAccent,
  labelStyle: TextStyles.body13.copyWith(
    color: selected ? AppColors.onAccent : AppColors.textPrimary,
  ),
  side: BorderSide(
    color: selected ? AppColors.primaryButton : AppColors.controlBorder,
  ),
);
