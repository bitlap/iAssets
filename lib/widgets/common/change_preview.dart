import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../utils/currency_util.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'sensitive_text.dart';

/// 编辑预览共用字段；金额继续遵守应用的隐私隐藏设置。
class ChangePreviewRow {
  final String id;
  final String label;
  final String before;
  final String after;
  final bool sensitive;
  final bool summary;
  const ChangePreviewRow({
    required this.id,
    required this.label,
    required this.before,
    required this.after,
    this.sensitive = true,
    this.summary = false,
  });
}

/// 交易、股息及资产编辑共用三列对照，仅展示发生变化的字段。
class ChangePreview extends StatelessWidget {
  final String namespace;
  final List<ChangePreviewRow> rows;
  const ChangePreview({super.key, required this.namespace, required this.rows});

  @override
  Widget build(BuildContext context) {
    final changedRows = rows.where((row) => row.before != row.after).toList();
    if (changedRows.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(child: SizedBox()),
              Expanded(
                child: Text(
                  L10n.t('activityBefore'),
                  textAlign: TextAlign.end,
                  style: TextStyles.caption,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  L10n.t('activityAfter'),
                  textAlign: TextAlign.end,
                  style: TextStyles.caption,
                ),
              ),
            ],
          ),
          for (final row in changedRows) ...[
            if (row.summary)
              const AppDivider(height: 24)
            else
              const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(row.label, style: TextStyles.body13Grey)),
                Expanded(child: _value(row, false)),
                const SizedBox(width: 12),
                Expanded(child: _value(row, true)),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _value(ChangePreviewRow row, bool after) {
    final key = ValueKey('$namespace-${after ? 'after' : 'before'}-${row.id}');
    final text = after ? row.after : row.before;
    final style = after ? TextStyles.body13 : TextStyles.body13Grey;
    return row.sensitive
        ? SensitiveText(text, key: key, textAlign: TextAlign.end, style: style)
        : Text(text, key: key, textAlign: TextAlign.end, style: style);
  }
}

/// 零值可合法展示；无效的表单输入由调用处传入 null，统一显示占位符。
String changePreviewNumber(double? value, {String? currency, int digits = 4}) =>
    value == null || !value.isFinite
    ? '—'
    : currency == null
    ? CurrencyUtil.formatDecimal(value, digits: digits)
    : CurrencyUtil.formatMoney(value, currency, digits: digits);
