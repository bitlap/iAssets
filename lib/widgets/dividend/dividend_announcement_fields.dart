import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/dividend_announcement.dart';
import '../../utils/date_time_util.dart';
import '../../utils/dividend_analysis.dart';
import '../common/app_colors.dart';
import '../common/detail_panel.dart';

/// 详情与收益日历按数据源字段提示。持仓、税率等本地估算条件不参与此判断。
extension DividendAnnouncementFields on DividendAnnouncement {
  List<Widget> get scheduleRows => [
    _dateRow('analysisExDate', exDate, 'analysisNoExDate'),
    _dateRow('analysisPaymentDate', paymentDate, 'analysisNoPaymentDate'),
  ];

  Widget get declarationRow => _dateRow(
    'analysisDeclaredDate',
    declaredDate,
    'analysisNoDeclaredDate',
    review: declaredDate?.isAfter(fetchedAt) ?? false,
  );

  Widget _dateRow(
    String label,
    DateTime? date,
    String missing, {
    bool review = false,
  }) {
    final text = date == null ? L10n.t(missing) : AppDateTime.date(date);
    return DetailRow(
      L10n.t(label),
      review ? "$text · ${L10n.t('incomeReview')}" : text,
      color: date == null || review ? AppColors.warningText : null,
    );
  }
}

extension DividendAmountStatus on DividendProjection {
  String? get amountNotice {
    if (needsAmountReview) return L10n.t('analysisAmountReview');
    if (amount == null) return L10n.t('analysisNoDividendAmount');
    return null;
  }
}
