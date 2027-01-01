import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/l10n.dart';
import '../core/research_limits.dart';
import 'research_channel.dart';

/// A single Dart pipeline owns each request. The mobile host only extends its
/// execution time and mirrors non-sensitive, localized progress.
class ManualReportSession {
  ManualReportSession._(
    this._channel,
    this._id,
    this._hasProgress,
    this._pauseDeadline, {
    this.continued = false,
  });

  final MethodChannel _channel;
  final String? _id;
  final bool _hasProgress;
  final bool _pauseDeadline;
  final bool continued;
  bool _finished = false;
  final _pending = <Completer<String>>{};

  static Future<bool?> systemProgress({bool? enabled}) async {
    try {
      return await exploreChannel.invokeMethod<bool>('reportProgressMode', {
        'system': ?enabled,
      });
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<ManualReportSession> begin({
    required String requestId,
    required String title,
    String? shortTitle,
    bool android = false,
  }) async {
    final channel = android ? androidReportChannel : exploreChannel;
    String? id;
    try {
      id = await channel.invokeMethod<String>('beginManualReport', {
        'id': requestId,
        if (android) 'channel': L10n.t('reportDisplay'),
        'title': title,
        'shortTitle': shortTitle ?? title,
        'locale': L10n.currentLocale.toLanguageTag(),
        'cancel': L10n.t('btnCancel'),
        'subtitle': L10n.t(android ? 'aiGenerating' : 'progressPreparing'),
      });
    } on PlatformException {
      // The report can still run in the foreground.
    } on MissingPluginException {
      // A host without background execution support.
    }
    final continued = !android && id == 'continued:$requestId';
    if (continued) id = requestId;
    return ManualReportSession._(
      channel,
      id,
      id == requestId,
      !android,
      continued: continued,
    );
  }

  ManualReportSession.local() : this._(exploreChannel, null, false, false);

  int get units => _units;
  int _start = 0, _end = 1000, _units = 0;
  String? _lastSubtitle;
  String _counter = '';

  /// Divide a phase among real batches or sources. Index is zero-based.
  void segment(int from, int to, {int index = 0, int total = 1}) {
    if (total <= 0) return;
    final format = NumberFormat.decimalPattern(L10n.intlLocale);
    _counter = total > 1
        ? ' · ${format.format(index + 1)}/${format.format(total)}'
        : '';
    _start = from + (to - from) * index ~/ total;
    _end = from + (to - from) * (index + 1) ~/ total;
  }

  /// Only localized aggregate counts are safe to mirror on a locked device.
  void progress(
    String key, {
    double? fraction,
    String counts = '',
    String? compactCounts,
  }) {
    if (_finished) return;
    final part =
        fraction ??
        switch (key) {
          'reportReading' => .30,
          'reportWriting' || 'reportTrending' || 'reportCombining' => .55,
          'reportSaving' => .95,
          _ => 0.0,
        };
    final value = (_start + (_end - _start) * part).floor().clamp(_units, 999);
    if (!_hasProgress) {
      _units = value;
      return;
    }
    final ios = _channel == exploreChannel;
    final stage = ios
        ? switch (key) {
            'reportScreening' => 'progressScreening',
            'reportReading' => 'progressReading',
            'reportWriting' => 'progressWriting',
            'reportCombining' => 'progressCombining',
            'reportTrending' => 'progressTrending',
            'reportSaving' => 'progressSaving',
            _ => key,
          }
        : key;
    final detail = ios ? compactCounts ?? counts : counts;
    final subtitle = [
      '${L10n.t(stage)}$_counter',
      if (detail.isNotEmpty) detail,
    ].join(continued || _channel == androidReportChannel ? ' · ' : '\n');
    if (value == _units && subtitle == _lastSubtitle) return;
    _units = value;
    _lastSubtitle = subtitle;
    unawaited(
      _signal('manualReportProgress', {'units': value, 'subtitle': subtitle}),
    );
  }

  Future<void> _signal(String name, Map<String, Object> fields) async {
    if (_id == null) return;
    try {
      await _channel.invokeMethod<void>(name, {'id': _id, ...fields});
    } on PlatformException {
      // A system UI update must not fail the model request.
    } on MissingPluginException {
      // The host detached.
    }
  }

  Future<void> finish({
    bool success = false,
    bool reused = false,
    String? failureKey,
  }) async {
    if (_finished) return;
    _finished = true;
    for (final pending in _pending) {
      if (!pending.isCompleted) {
        pending.completeError(StateError('Report stopped'));
      }
    }
    // System tasks update their subtitle. Only custom activities linger after completion.
    final showResult =
        _hasProgress && !continued && _channel == exploreChannel && !reused;
    await _signal('endManualReport', {
      'success': success,
      if (continued && (success || failureKey != null))
        'subtitle': L10n.t(
          success
              ? (reused ? 'operationCompleted' : 'reportCreated')
              : failureKey!,
        ),
      if (showResult && (success || failureKey != null))
        'message': L10n.t(success ? 'reportCreated' : failureKey!),
    });
  }

  /// Keep receiving data in the background. Only iOS suspends the local deadline,
  /// retaining the foreground time already spent across multiple app switches.
  Future<String> waitForModel(Future<String> response) {
    const budget = ResearchLimits.modelTimeout;
    final elapsed = Stopwatch();
    final result = Completer<String>();
    _pending.add(result);
    Timer? timer;
    void update(AppLifecycleState? state) {
      if (_pauseDeadline &&
          (state == AppLifecycleState.hidden ||
              state == AppLifecycleState.paused)) {
        elapsed.stop();
        timer?.cancel();
        timer = null;
      } else {
        elapsed.start();
        timer ??= Timer(budget - elapsed.elapsed, () {
          if (!result.isCompleted) {
            result.completeError(TimeoutException('Model request', budget));
          }
        });
      }
    }

    final listener = AppLifecycleListener(onStateChange: update);
    update(WidgetsBinding.instance.lifecycleState);
    response.then(
      (value) {
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (!result.isCompleted) result.completeError(error, stack);
      },
    );
    if (_finished) result.completeError(StateError('Report stopped'));
    return result.future.whenComplete(() {
      timer?.cancel();
      _pending.remove(result);
      listener.dispose();
    });
  }
}
