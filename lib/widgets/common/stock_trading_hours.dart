import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../../models/stock_model.dart';
import '../../utils/date_time_util.dart';
import '../../utils/exchange_session.dart';
import '../../utils/market_hours.dart';
import 'app_colors.dart';
import 'app_ui.dart';
import 'scroll_edges.dart';
import 'settings_expansion_card.dart';
import 'market_time_display.dart';

/// Use the same exchange calendar as the P&L calculation, including half days.
/// A date range describes the session boundaries, not continuous trading hours.
class StockTradingHours extends StatelessWidget {
  const StockTradingHours(this.stocks, {super.key, this.now});

  final List<StockModel> stocks;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final zones = stocks
        .where((s) => s.shares > 0)
        .map(ExchangeSession.exchangeZone)
        .whereType<String>()
        .toSet();
    if (zones.isEmpty) return const SizedBox.shrink();
    final instant = now ?? DateTime.now();
    // Leave room for the help text and fixed close action at larger font sizes.
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final fraction = (.32 * scale).clamp(.32, .45);
    final listHeight = (MediaQuery.sizeOf(context).height * fraction).clamp(
      148.0,
      360.0,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SettingsExpansionCard(
        initiallyExpanded: false,
        title: Wrap(
          spacing: 8,
          runSpacing: 3,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(L10n.t('stockTradingHours'), style: TextStyles.body13Bold),
            Text(
              MarketTimeDisplay.offset(instant.toLocal().timeZoneOffset),
              style: TextStyles.body13Grey,
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
        children: [
          if (zones.length == 1)
            _market(zones.single, instant)
          else
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listHeight),
              child: SingleChildScrollView(
                key: const ValueKey('trading-hours-markets'),
                primary: false,
                physics: const ClampingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final zone in MarketHours.presets.keys)
                      if (zones.contains(zone)) _market(zone, instant),
                  ],
                ),
              ).withScrollEdges(footer: true),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
            child: Text(
              [
                'settingsTitle',
                'sectionStock',
                'marketHours',
              ].map((key) => L10n.t(key)).join(' › '),
              style: TextStyles.body13Grey,
            ),
          ),
        ],
      ),
    );
  }

  Widget _market(String zone, DateTime instant) {
    final session = StockSession.at(zone, instant);
    final localOffset = instant.toLocal().timeZoneOffset;
    String at(DateTime time) {
      final offset = time.toLocal().timeZoneOffset;
      return [
        AppDateTime.timestamp(time),
        if (offset != localOffset) MarketTimeDisplay.offset(offset),
      ].join(' ');
    }

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 8),
          Text(
            L10n.t(MarketHours.presets[zone]!.label),
            style: TextStyles.body13Bold.copyWith(color: AppColors.accent),
          ),
          for (final (key, time) in [
            ('marketOpenTime', session.open),
            ('marketCloseTime', session.close),
            ('stockNextOpen', session.nextOpen),
          ]) ...[
            const SizedBox(height: 3),
            MarketTimeRow(L10n.t(key), at(time)),
          ],
        ],
      ),
    );
  }
}
