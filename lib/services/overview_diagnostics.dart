import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'asset_history.dart';
import 'serde/atomic_document.dart';

/// Device-only troubleshooting. No balances, tickers, identifiers or errors.
class OverviewDiagnostics {
  static Future<AtomicDocument> _file() async => AtomicDocument(
    (await getApplicationSupportDirectory()).path,
    'overview_sampling.json',
  );

  static Future<void> record(String reason, {bool background = false}) async {
    final now = DateTime.now();
    debugPrint(
      '[Overview] ${background ? 'background' : 'foreground'}: $reason',
    );
    try {
      final file = await _file();
      await file.locked(() async {
        final rows = await file.read() ?? {};
        final day = localPortfolioDay(now);
        final list = [
          ...(rows[day] as List? ?? const []),
          {
            'time': now.toUtc().toIso8601String(),
            'reason': reason,
            'background': background,
          },
        ];
        rows[day] = list.skip(list.length > 64 ? list.length - 64 : 0).toList();
        final oldest = localPortfolioDay(
          DateTime(now.year, now.month, now.day - 29),
        );
        rows.removeWhere(
          (key, _) => key.compareTo(oldest) < 0 || key.compareTo(day) > 0,
        );
        await file.write(rows);
      });
    } catch (_) {
      /* Diagnostics must never interrupt sampling. */
    }
  }
}
