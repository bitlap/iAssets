import 'atomic_document.dart';

const syncRequestHistoryFile = 'sync_request_history.json';

/// 本机手动重新同步的历史，不参与资产备份或设备间同步。
class SyncRequestHistory {
  final DateTime? attemptedAt, completedAt;
  const SyncRequestHistory({this.attemptedAt, this.completedAt});

  factory SyncRequestHistory.fromJson(Map<String, dynamic> data) {
    DateTime? timestamp(String key) {
      final value = data[key];
      if (value == null) return null;
      if (value is! String || DateTime.tryParse(value) == null) {
        throw const FormatException('Invalid sync request timestamp');
      }
      return DateTime.parse(value).toUtc();
    }

    if (data['version'] != 1) {
      throw const FormatException('Invalid sync request history');
    }
    return SyncRequestHistory(
      attemptedAt: timestamp('attemptedAt'),
      completedAt: timestamp('completedAt'),
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'attemptedAt': attemptedAt?.toUtc().toIso8601String(),
    'completedAt': completedAt?.toUtc().toIso8601String(),
  };
}

class SyncRequestHistoryStore {
  SyncRequestHistoryStore(String directory)
    : _file = AtomicDocument(
        directory,
        syncRequestHistoryFile,
        validate: SyncRequestHistory.fromJson,
      );
  final AtomicDocument _file;

  Future<SyncRequestHistory> read() async {
    final data = await _file.read();
    return data == null
        ? const SyncRequestHistory()
        : SyncRequestHistory.fromJson(data);
  }

  Future<void> record(
    DateTime time, {
    bool completed = false,
    DateTime? attemptedAt,
  }) async {
    await _file.file.parent.create(recursive: true);
    await _file.locked(() async {
      final previous = await read();
      await _file.write(
        SyncRequestHistory(
          attemptedAt: completed ? attemptedAt ?? previous.attemptedAt : time,
          completedAt: completed ? time : previous.completedAt,
        ).toJson(),
      );
    });
  }
}
