import 'package:material_ui/material_ui.dart';

/// 文字操作菜单按最长文案确定宽度，避免系统按固定档位扩宽后右侧留白。
BoxConstraints appTextMenuConstraints(
  BuildContext context,
  Iterable<String> labels,
  TextStyle style, {
  double trailingWidth = 0,
}) {
  var textWidth = 0.0;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout();
    if (painter.width > textWidth) textWidth = painter.width;
    painter.dispose();
  }
  // 两侧各 12 点。带尾部图标时只加图标及其与文字的间距。
  final width = (textWidth.ceilToDouble() + 24 + trailingWidth).clamp(
    0.0,
    (MediaQuery.sizeOf(context).width - 32).clamp(0.0, double.infinity),
  );
  return BoxConstraints(
    minWidth: width,
    maxWidth: width,
    maxHeight: MediaQuery.sizeOf(context).height * .65,
  );
}

/// 表单选项菜单与触发输入框等宽；长文案换行，高度受屏幕限制。
BoxConstraints appFieldMenuConstraints(BuildContext context, double width) =>
    BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: MediaQuery.sizeOf(context).height * .45,
    );
