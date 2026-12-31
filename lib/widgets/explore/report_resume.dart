import 'dart:async';

import 'package:flutter/widgets.dart';

/// Only a real background round trip counts. Notification and widget links
/// can arrive on either side of resumed and take priority over auto-routing.
class ReportResume {
  bool _paused = false;
  Timer? _timer;
  bool _canOpen = false;
  bool get canOpen => _canOpen;

  void overrideDestination() {
    _canOpen = false;
    _paused = false;
    _timer?.cancel();
  }

  void transition(AppLifecycleState state, VoidCallback onReturn) {
    if (state == AppLifecycleState.paused) {
      overrideDestination();
      _paused = true;
    } else if (_paused && state == AppLifecycleState.resumed) {
      _paused = false;
      _canOpen = true;
      _timer = Timer(const Duration(milliseconds: 300), onReturn);
    }
  }
}
