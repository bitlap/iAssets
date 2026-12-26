import 'atomic_document.dart';

const syncAccountBindingFile = 'sync_account_binding.json';

/// 仅保存在本机的账号边界，不导出账号标识，也不随云副本传播。
class SyncAccountBinding {
  SyncAccountBinding(String directory)
    : _file = AtomicDocument(directory, syncAccountBindingFile);
  final AtomicDocument _file;
  Future<bool> isBound() =>
      _file.locked(() async => await _file.read() != null);

  Future<bool> checkOrBind(String identity) => _file.locked(() async {
    final value = await _file.read();
    if (value != null &&
        (value['identity'] is! String ||
            (value['identity'] as String).isEmpty)) {
      throw const FormatException('Invalid sync account binding');
    }
    if (value == null) {
      await _file.write({'identity': identity});
      return true;
    }
    return value['identity'] == identity;
  });
  Future<void> accept(String identity) =>
      _file.locked(() => _file.write({'identity': identity}));
}
