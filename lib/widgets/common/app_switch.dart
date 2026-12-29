import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_option_tile.dart';

/// Settings switches keep the same track and thumb on iOS and Android.
Color get _activeTrack => AppColors.accent.withValues(alpha: .45);

Switch appSwitch({
  Key? key,
  required bool value,
  required ValueChanged<bool>? onChanged,
}) => Switch(
  key: key,
  value: value,
  onChanged: onChanged,
  activeTrackColor: _activeTrack,
  activeThumbColor: AppColors.accent,
  inactiveTrackColor: AppColors.switchInactiveTrack,
  inactiveThumbColor: AppColors.switchInactiveThumb,
);

SwitchListTile appSwitchTile({
  Key? key,
  required bool value,
  required ValueChanged<bool>? onChanged,
  required Widget title,
  Widget? subtitle,
  Widget? secondary,
  EdgeInsetsGeometry? contentPadding,
}) => SwitchListTile(
  key: key,
  value: value,
  onChanged: onChanged,
  title: title,
  subtitle: subtitle,
  secondary: secondary,
  contentPadding: contentPadding,
  minTileHeight: AppOptionSpacing.height,
  activeTrackColor: _activeTrack,
  activeThumbColor: AppColors.accent,
  inactiveTrackColor: AppColors.switchInactiveTrack,
  inactiveThumbColor: AppColors.switchInactiveThumb,
);
