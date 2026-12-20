import 'package:material_ui/material_ui.dart';

import '../../services/privacy_service.dart';

/// 金额隐藏时，不构建原始数值，也不向无障碍服务暴露该数值。
class SensitiveText extends StatelessWidget {
  const SensitiveText(
    this.value, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.fitWidth = false,
  });

  final String value;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;
  final bool fitWidth;

  static TextStyle numberStyle(TextStyle style) =>
      style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: PrivacyService.instance.hideAmounts,
    builder: (context, hidden, _) {
      final text = Text(
        hidden ? '••••' : value,
        style: style == null ? null : numberStyle(style!),
        maxLines: fitWidth ? 1 : maxLines,
        overflow: overflow,
        textAlign: textAlign,
        softWrap: fitWidth ? false : softWrap,
      );
      // 汇总金额保留完整数值，空间不足时整体缩放，不拆开末尾数字。
      return fitWidth
          ? FittedBox(
              fit: BoxFit.scaleDown,
              alignment: textAlign == TextAlign.end
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: text,
            )
          : text;
    },
  );
}
