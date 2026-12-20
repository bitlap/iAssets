import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../services/exchange_rate_service.dart';
import 'app_colors.dart';
import 'app_ui.dart';

String _rateStatus(ExchangeRateFreshness freshness) {
  final status = switch (freshness) {
    ExchangeRateFreshness.live ||
    ExchangeRateFreshness.cached => L10n.t('widgetUpdated'),
    ExchangeRateFreshness.stale => L10n.t('exchangeRateStale'),
    ExchangeRateFreshness.missing => L10n.t('exchangeRateMissing'),
  };
  final separator = L10n.currentLocale.languageCode == 'zh' ? '' : ' · ';
  return '${L10n.t('exchangeRateStatus')}$separator$status';
}

/// 设置中整张汇率表共用一次成功请求的时间，读取缓存不会改变它。
class ExchangeRateUpdate extends StatelessWidget {
  final ExchangeRateFreshness freshness;
  final DateTime? requestedAt;

  const ExchangeRateUpdate({
    super.key,
    required this.freshness,
    required this.requestedAt,
  });

  @override
  Widget build(BuildContext context) {
    final missing = freshness == ExchangeRateFreshness.missing;
    final stale = freshness == ExchangeRateFreshness.stale;
    final time = requestedAt == null ? '—' : formatRefreshTime(requestedAt!);
    final status = _rateStatus(freshness);
    return Text(
      missing ? status : '$status${stale ? ' · ' : ' '}$time',
      style: TextStyles.body13.copyWith(
        color: missing || stale ? AppColors.warningText : AppColors.grey500,
      ),
    );
  }
}

/// 首页只提示影响本页折算的异常。报价不全等其他原因也须保留估值提示。
class ExchangeRateNotice extends StatelessWidget {
  final bool incomplete;
  final bool usesExchangeRates;

  const ExchangeRateNotice({
    super.key,
    required this.incomplete,
    required this.usesExchangeRates,
  });

  @override
  Widget build(BuildContext context) {
    final freshness = usesExchangeRates
        ? ExchangeRateService().freshness
        : null;
    final messages = [
      if (freshness == ExchangeRateFreshness.stale ||
          freshness == ExchangeRateFreshness.missing)
        _rateStatus(freshness!),
      if (incomplete) L10n.t('exchangeRateIncomplete'),
    ];
    if (messages.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppLayout.sectionGap),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 14,
            color: AppColors.warningText,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              messages.join(' · '),
              textAlign: TextAlign.center,
              style: TextStyles.caption.copyWith(color: AppColors.warningText),
            ),
          ),
        ],
      ),
    );
  }
}
