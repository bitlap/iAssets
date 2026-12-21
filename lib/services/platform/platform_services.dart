import 'dart:io';

import 'package:flutter/services.dart' show appFlavor;

/// 平台差异集中管理，界面及资产计算保持共用。
class PlatformServices {
  PlatformServices._();

  static bool get isAndroid => Platform.isAndroid;
  static bool get isInternal => isAndroid && appFlavor == 'internal';
  static String get subscriptionUrl => isAndroid
      ? 'https://play.google.com/store/account/subscriptions'
      : 'https://apps.apple.com/account/subscriptions';
  static String get termsUrl => isAndroid
      ? 'https://play.google.com/intl/en_us/about/play-terms/'
      : 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/';
  static String get reviewUrl => isAndroid
      ? 'https://play.google.com/store/apps/details?id=org.bitlap.assets'
      : 'https://apps.apple.com/app/id6790114856?action=write-review';
}
