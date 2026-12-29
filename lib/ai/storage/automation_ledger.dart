import '../core/report_schedule.dart';
import 'research_database.dart';

/// Local wall-clock occurrences and opaque input IDs only. No key or content.
class AutomationLedger {
  const AutomationLedger(this.db, this.agent, this.kind);
  final ResearchDatabase db;
  final String agent;
  final ReportKind kind;

  Future<Map<String, String>?> claim(int slot) => db.run((d) {
    final params = [agent, kind.name];
    d.execute(
      """INSERT INTO report_jobs(agent,kind,scope,slot,digest) VALUES(?,?,'',?,'')
      ON CONFLICT(agent,kind,scope) DO UPDATE SET slot=excluded.slot WHERE slot<excluded.slot""",
      [...params, slot],
    );
    if (d.updatedRows == 0) return null;
    return {
      for (final r in d.select(
        "SELECT scope,digest FROM report_jobs WHERE agent=? AND kind=? AND scope<>''",
        params,
      ))
        r['scope'] as String: r['digest'] as String,
    };
  });

  Future<void> success(int slot, String scope, String digest) => db.run((d) {
    d.execute(
      '''INSERT INTO report_jobs VALUES(?,?,?,?,?)
      ON CONFLICT(agent,kind,scope) DO UPDATE SET slot=excluded.slot,digest=excluded.digest WHERE slot<=excluded.slot''',
      [agent, kind.name, scope, slot, digest],
    );
  });

  Future<void> release(int slot) => db.run((d) {
    d.execute(
      "DELETE FROM report_jobs WHERE agent=? AND kind=? AND scope='' AND slot=?",
      [agent, kind.name, slot],
    );
  });
}
