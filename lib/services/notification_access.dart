import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The platform channel is shared with the existing maturity reminder bridge.
abstract final class NotificationAccess {
  static const channel = MethodChannel('org.bitlap.assets/deposit-reminders');

  static Future<bool> allowed() async =>
      await channel.invokeMethod<bool>('authorized') ?? false;

  // Called only by first-run setup. Individual features never request again.
  static Future<bool> requestAtStartup() async =>
      await allowed() || (await channel.invokeMethod<bool>('request') ?? false);

  static Future<bool> openSettings() async {
    final returned = Completer<void>();
    void finish() {
      if (!returned.isCompleted) returned.complete();
    }

    final listener = AppLifecycleListener(onResume: finish);
    try {
      // iOS returns a success flag. Android returns null after starting settings.
      if (await channel.invokeMethod<bool>('settings') == false) {
        throw StateError('Unable to open notification settings');
      }
      // Opening settings may complete before the app becomes inactive.
      final fallback = Timer(const Duration(seconds: 2), () {
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          finish();
        }
      });
      try {
        await returned.future;
      } finally {
        fallback.cancel();
      }
      return await allowed();
    } finally {
      listener.dispose();
    }
  }
}
