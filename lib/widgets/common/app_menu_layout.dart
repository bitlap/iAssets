import 'package:flutter/material.dart';

/// 菜单按最长文案与系统字号定宽，避免跟随整行表单或原生宽度步长。
BoxConstraints appMenuConstraints(
  BuildContext context,
  Iterable<String> labels, {
  required TextStyle style,
  double extraWidth = 32,
}) {
  var width = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    if (painter.width > width) width = painter.width;
    painter.dispose();
  }
  final available = (MediaQuery.sizeOf(context).width - 32).clamp(0.0, 360.0);
  final menuWidth = (width.ceilToDouble() + extraWidth).clamp(0.0, available);
  return BoxConstraints(
    minWidth: menuWidth,
    maxWidth: menuWidth,
    maxHeight: MediaQuery.sizeOf(context).height * .45,
  );
}
