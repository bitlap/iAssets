import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'form_sheet.dart';

/// 将不同小数键盘的输入统一为表单可解析的标准数字文本。
class LocalizedDecimalInputFormatter extends TextInputFormatter {
  final bool allowNegative;
  const LocalizedDecimalInputFormatter({this.allowNegative = false});

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    final digits = String.fromCharCodes(
      newValue.text.runes.map((rune) {
        for (final zero in [0x0660, 0x06f0, 0x0966, 0x09e6, 0x0e50, 0xff10]) {
          if (rune >= zero && rune <= zero + 9) return rune - zero + 0x30;
        }
        return rune == 0x066b ? 0x2e : rune;
      }),
    );
    // 部分数字键盘只有逗号键。只转换单键输入，避免把粘贴的 1,234 误读为 1.234。
    if (digits.contains(',')) {
      final selection = oldValue.selection;
      final start = selection.isValid ? selection.start : oldValue.text.length;
      final end = selection.isValid ? selection.end : start;
      if (newValue.text != oldValue.text.replaceRange(start, end, ',')) {
        return oldValue;
      }
    }
    final normalized = digits.replaceAll(',', '.');
    return RegExp(
          allowNegative ? r'^-?\d*\.?\d*$' : r'^\d*\.?\d*$',
        ).hasMatch(normalized)
        ? newValue.copyWith(text: normalized)
        : oldValue;
  }
}

/// 通用数字输入框 - 统一项目中所有数字输入框的样式
class AppNumberField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final String? label;
  final bool autoFocus;
  final bool allowNegative;

  const AppNumberField({
    super.key,
    required this.controller,
    required this.hintText,
    this.label,
    this.autoFocus = false,
    this.allowNegative = false,
  });

  /// 统一的输入框装饰
  static InputDecoration _decoration(String hintText) {
    return appInputDecoration(hintText: hintText).copyWith(
      hintStyle: TextStyles.hintText.copyWith(
        fontSize: 13,
        color: AppColors.textTertiary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(label!, style: TextStyles.body13Grey),
          const SizedBox(height: AppFormSpacing.label),
        ],
        TextField(
          controller: controller,
          keyboardType: TextInputType.numberWithOptions(
            decimal: true,
            signed: allowNegative,
          ),
          inputFormatters: [
            LocalizedDecimalInputFormatter(allowNegative: allowNegative),
          ],
          style: TextStyles.inputText,
          decoration: _decoration(hintText),
        ),
      ],
    );
  }
}
