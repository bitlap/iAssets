import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';
import '../utils/center_toast.dart';
import '../widgets/common/demo_scope.dart';
import 'icloud_storage.dart';
import 'platform/platform_services.dart';

/// No balances, account identifiers or feedback are stored. A request is
/// counted even when the system chooses not to display its review sheet.
class AppReview {
  static final instance = AppReview();
  static const _channel = MethodChannel('org.bitlap.assets/review');
  File? _file;
  DateTime? _first, _last;
  String? _version;
  int _launches = 0;
  bool _started = false;
  int _generation = 0;
  Timer? _timer;

  Future<void> start({File? file, DateTime? now}) async {
    if (PlatformServices.isInternal) return;
    if (_started || (file == null && !Platform.isIOS && !Platform.isAndroid)) {
      return;
    }
    _started = true;
    try {
      final local =
          file ??
          File('${(await getApplicationSupportDirectory()).path}/review.json');
      final state = await local.exists()
          ? jsonDecode(await local.readAsString()) as Map<String, dynamic>
          : <String, dynamic>{};
      _first = state['first'] == null
          ? (now ?? DateTime.now())
          : DateTime.parse(state['first']);
      _last = state['last'] == null ? null : DateTime.parse(state['last']);
      _version = state['version'] as String?;
      _launches = (state['launches'] as int? ?? 0) + 1;
      await _write(local);
      _file = local;
    } catch (_) {
      // A missing or corrupt preference must never interfere with a save.
    }
  }

  Future<void> _write(File file) async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({
        'first': _first!.toUtc().toIso8601String(),
        'launches': _launches,
        'last': _last?.toUtc().toIso8601String(),
        'version': _version,
      }),
      flush: true,
    );
    await temp.rename(file.path);
  }

  bool eligible(DateTime now, String version) =>
      _file != null &&
      _launches >= 6 &&
      now.difference(_first!) >= const Duration(days: 5) &&
      version.isNotEmpty &&
      version != _version &&
      (_last == null || now.difference(_last!) >= const Duration(days: 120));

  void cancel() {
    _generation++;
    _timer?.cancel();
    _timer = null;
  }

  void afterSave(BuildContext context, {required int entries}) {
    if (entries < 3 ||
        DemoScope.read(context) != null ||
        !eligible(DateTime.now(), AppConfig.appVersion) ||
        IcloudStorage.pendingCloudError != null) {
      return;
    }
    final notice = CenterToast.revision;
    schedule(
      idle: () =>
          context.mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true &&
          MediaQuery.viewInsetsOf(context).bottom == 0 &&
          notice == CenterToast.revision &&
          IcloudStorage.pendingCloudError == null &&
          !IcloudStorage.accountChangePending,
      ready: () async => (await IcloudStorage.syncConflicts()).isEmpty,
      request: () => _channel.invokeMethod<void>('request'),
    );
  }

  @visibleForTesting
  void schedule({
    required bool Function() idle,
    required Future<bool> Function() ready,
    required Future<void> Function() request,
  }) {
    cancel();
    final token = _generation;
    final version = AppConfig.appVersion;
    bool active() => token == _generation && idle();
    _timer = Timer(CenterToast.duration + const Duration(seconds: 1), () async {
      try {
        if (!eligible(DateTime.now(), version) ||
            !active() ||
            !await ready() ||
            !active()) {
          return;
        }
        _version = version;
        _last = DateTime.now();
        await _write(_file!);
        if (active()) await request();
      } catch (_) {
        // Reviews are optional. Do not retry or show an error to the user.
      }
    });
  }
}
