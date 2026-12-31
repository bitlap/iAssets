import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The platform channel is shared with the existing maturity reminder bridge.
abstract final class NotificationAccess {
  static const channel = MethodChannel('org.bitlap.assets/deposit-reminders');

  static Future<bool> allowed() async =>
      await channel.invokeMethod<bool>('authorized') ?? false;

  /// Reading a default never prompts and cannot block offline setup.
  static Future<bool> defaultAlerts() async {
    if (!Platform.isIOS && !Platform.isAndroid) return false;
    try {
      return await allowed().timeout(
        const Duration(seconds: 2),
        onTimeout: () => false,
      );
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  // Only call from an explicit reminder action.
  // null means the system can no longer prompt. A fresh refusal ends the
  // interaction without immediately presenting a second settings alert.
  static Future<bool?> requestForReminder() async {
    if (await allowed()) return true;
    return channel.invokeMethod<bool>('request');
  }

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
