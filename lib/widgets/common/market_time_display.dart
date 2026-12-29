import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../l10n/l10n.dart';
import '../../models/corporate_action.dart';
import '../../utils/date_time_util.dart';
import '../../utils/market_hours.dart';
import 'app_ui.dart';

abstract final class MarketTimeDisplay {
  static String range(Hours hours) =>
      '${AppDateTime.timeOfDay(hours.open)} – ${AppDateTime.timeOfDay(hours.close)}';

  static String offset(Duration value) {
    final minutes = value.inMinutes;
    return 'UTC${minutes < 0 ? "−" : "+"}${MarketHours.format(minutes.abs())}';
  }

  static String exchange(String zone, DateTime instant) {
    final local = tz.TZDateTime.from(instant, CorporateAction.location(zone));
    return '${L10n.t(MarketHours.presets[zone]!.city)} · \u2066${offset(local.timeZoneOffset)}\u2069';
  }

  // Preview regular hours on today's exchange date, without changing the draft.
  static String preview(String zone, Hours hours, DateTime instant) {
    final location = CorporateAction.location(zone);
    final day = tz.TZDateTime.from(instant, location);
    DateTime device(int minutes) => DateTime.fromMillisecondsSinceEpoch(
      tz.TZDateTime(
        location,
        day.year,
        day.month,
        day.day,
        minutes ~/ 60,
        minutes % 60,
      ).millisecondsSinceEpoch,
    );
    final start = device(hours.open), end = device(hours.close);
    final last = DateUtils.isSameDay(start, end)
        ? AppDateTime.time(end)
        : AppDateTime.timestamp(end);
    return '${AppDateTime.timestamp(start)} – $last';
  }
}

class MarketTimeRow extends StatelessWidget {
  const MarketTimeRow(
    this.label,
    this.value, {
    super.key,
    this.emphasize = false,
  });
  final String label, value;
  final bool emphasize;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 3,
    children: [
      Text(
        label,
        style: emphasize ? TextStyles.bodyMedium : TextStyles.body13Grey,
      ),
      Text(
        value,
        style: emphasize ? TextStyles.bodyMedium : TextStyles.body13,
        textDirection: TextDirection.ltr,
      ),
    ],
  );
}
