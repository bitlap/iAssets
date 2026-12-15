import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/services/app_review.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _ReviewSpy extends AppReview {
  int attempts = 0;

  @override
  bool eligible(DateTime now, String version) => true;

  @override
  void schedule({
    required bool Function() idle,
    required Future<bool> Function() ready,
    required Future<void> Function() request,
  }) {
    attempts++;
  }
}

void main() {
  late File file;
  final now = DateTime.utc(2026, 12, 15);
  setUp(() {
    final folder = Directory.systemTemp.createTempSync('review');
    addTearDown(() => folder.deleteSync(recursive: true));
    file = File('${folder.path}/review.json');
  });

  Future<AppReview> established() async {
    final past = DateTime.now().subtract(const Duration(days: 10));
    file.writeAsStringSync(
      jsonEncode({'first': past.toIso8601String(), 'launches': 5}),
    );
    final review = AppReview();
    await review.start(file: file);
    return review;
  }

  testWidgets('demo portfolios and small portfolios never schedule a review', (
    tester,
  ) async {
    final review = _ReviewSpy();
    const target = SizedBox(key: ValueKey('portfolio'));
    await tester.pumpWidget(
      DemoScope(portfolio: DemoPortfolio(now), child: target),
    );
    review.afterSave(tester.element(find.byWidget(target)), entries: 12);
    expect(review.attempts, 0);
    await tester.pumpWidget(target);
    review.afterSave(tester.element(find.byWidget(target)), entries: 2);
    expect(review.attempts, 0);
    review.afterSave(tester.element(find.byWidget(target)), entries: 3);
    expect(review.attempts, 1);
  });

  test('requires six distinct launches and five full days', () async {
    final threshold = now.add(const Duration(days: 5));
    for (var i = 1; i <= 6; i++) {
      final gate = AppReview();
      await gate.start(file: file, now: now);
      await gate.start(file: file, now: now);
      expect(
        gate.eligible(threshold.subtract(const Duration(seconds: 1)), '3.1.0'),
        isFalse,
      );
      expect(gate.eligible(threshold, '3.1.0'), i == 6);
    }
  });

  test(
    'request is remembered across launches, even if the OS ignores it',
    () async {
      final gate = await established();
      final called = Completer<void>();
      gate.schedule(
        idle: () => true,
        ready: () async => true,
        request: () async => called.complete(),
      );
      expect(called.isCompleted, isFalse);
      await called.future.timeout(const Duration(seconds: 8));
      final next = AppReview();
      await next.start(file: file);
      final last = DateTime.parse(jsonDecode(file.readAsStringSync())['last']);
      final threshold = last.add(const Duration(days: 120));
      expect(
        next.eligible(threshold.subtract(const Duration(seconds: 1)), 'future'),
        isFalse,
      );
      expect(next.eligible(threshold, AppConfig.appVersion), isFalse);
      expect(next.eligible(threshold, 'future'), isTrue);
    },
  );

  test(
    'new interactions, conflicts and inactivity suppress delayed reviews',
    () async {
      final gates = <AppReview>[];
      var requests = 0;
      for (final mode in ['cancel', 'inactive', 'conflict', 'interrupted']) {
        final gate = await established();
        gates.add(gate);
        gate.schedule(
          idle: () => mode != 'inactive',
          ready: () async {
            if (mode == 'interrupted') gate.cancel();
            return mode != 'conflict';
          },
          request: () async {
            requests++;
          },
        );
        if (mode == 'cancel') gate.cancel();
      }
      await Future<void>.delayed(const Duration(milliseconds: 3300));
      expect(requests, 0);
      expect(
        gates.every(
          (gate) => gate.eligible(DateTime.now(), AppConfig.appVersion),
        ),
        isTrue,
      );
    },
  );

  test('corrupt state disables requests without discarding data', () async {
    file.writeAsStringSync('broken');
    final gate = AppReview();
    await gate.start(file: file);
    expect(gate.eligible(now, '3.1.0'), isFalse);
    expect(file.readAsStringSync(), 'broken');
  });
}
