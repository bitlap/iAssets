import 'package:flutter/material.dart';

/// 选项行统一最小高度与留白，长文案按需增高，不裁切大字体。
class AppOptionSpacing {
  AppOptionSpacing._();
  static const double height = 72;
  static const double vertical = 12;
  static const double gap = 12;
}

ListTile appOptionTile({
  Key? key,
  required Widget title,
  Widget? subtitle,
  Widget? leading,
  Widget? trailing,
  VoidCallback? onTap,
  bool enabled = true,
  EdgeInsetsGeometry contentPadding = const EdgeInsets.symmetric(horizontal: 4),
}) => ListTile(
  key: key,
  title: title,
  subtitle: subtitle,
  leading: leading,
  trailing: trailing,
  onTap: onTap,
  enabled: enabled,
  contentPadding: contentPadding,
  minTileHeight: AppOptionSpacing.height,
  minVerticalPadding: AppOptionSpacing.vertical,
  horizontalTitleGap: AppOptionSpacing.gap,
  minLeadingWidth: 40,
  titleAlignment: ListTileTitleAlignment.center,
  visualDensity: VisualDensity.standard,
);
