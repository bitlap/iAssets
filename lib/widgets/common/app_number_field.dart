import 'package:intl/intl.dart';
import '../../l10n/l10n.dart';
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
    final symbols = NumberFormat.decimalPattern(L10n.intlLocale).symbols;
    final digits = String.fromCharCodes(
      newValue.text.runes.map((rune) {
        for (final zero in [0x0660, 0x06f0, 0x0966, 0x09e6, 0x0e50, 0xff10]) {
          if (rune >= zero && rune <= zero + 9) return rune - zero + 0x30;
        }
        return rune == 0x066b ? 0x2e : rune;
      }),
    );
    // 不移除千位分隔符，避免粘贴金额时误改数量级。
    if (digits.contains(',') && symbols.DECIMAL_SEP != ',') return oldValue;
    final normalized = digits.replaceAll(',', '.');
    final inserted = newValue.text.length - oldValue.text.length;
    final replacesSelection = !oldValue.selection.isCollapsed;
    if (symbols.GROUP_SEP == '.' &&
        (oldValue.text.isEmpty || inserted > 1 || replacesSelection) &&
        RegExp(
          r'^\d{1,3}(?:\.\d{3})+$',
        ).hasMatch(digits.replaceFirst(RegExp(r'^-'), ''))) {
      return oldValue;
    }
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
    return InputDecoration(
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.controlBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.controlBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.accent),
      ),
      hintText: hintText,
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
