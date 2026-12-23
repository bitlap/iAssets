import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../utils/date_time_util.dart';
import '../common/app_colors.dart';
import '../common/app_ui.dart';
import '../common/dialog_utils.dart';
import '../common/form_sheet.dart';

/// 开仓和加减仓共用的可选交易时间字段。
class TradeExecutionTimeField extends StatelessWidget {
  const TradeExecutionTimeField({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final DateTime? value;
  final ValueChanged<DateTime?>? onChanged;

  Future<void> _selectExecutionTime(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final initial = value?.toLocal() ?? DateTime.now();
    final date = await showDatePickerDialog(context, initialDate: initial);
    if (!context.mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(alwaysUse24HourFormat: AppDateTime.uses24HourFormat),
        child: child!,
      ),
    );
    if (!context.mounted || time == null) return;
    onChanged?.call(
      DateTime(date.year, date.month, date.day, time.hour, time.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    final onChanged = this.onChanged;
    return AppFormFieldGroup(
      label: L10n.t('entryExecutionTimeOptional'),
      action: AppFormFieldAction(
        key: const ValueKey('trade-clear-execution-time'),
        label: L10n.t('clearInstitution'),
        visible: value != null,
        onTap: onChanged == null || value == null
            ? null
            : () => onChanged(null),
      ),
      child: InkWell(
        key: const ValueKey('trade-execution-time'),
        borderRadius: BorderRadius.circular(16),
        onTap: onChanged == null ? null : () => _selectExecutionTime(context),
        child: InputDecorator(
          decoration: appInputDecoration().copyWith(
            suffixIcon: Icon(
              Icons.event_outlined,
              size: 20,
              color: AppColors.textSecondary,
            ),
          ),
          child: Text(
            value == null
                ? L10n.t('entryExecutionTimePlaceholder')
                : AppDateTime.timestamp(value),
            style: value == null
                ? TextStyles.hintText.copyWith(
                    fontSize: 13,
                    color: AppColors.textTertiary,
                  )
                : TextStyles.inputText,
          ),
        ),
      ),
    );
  }
}
