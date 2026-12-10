import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/records/records_op_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'records_sheet_test.dart' show recordHost;
import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  for (final brightness in Brightness.values) {
    testWidgets('只读详情小屏大字体可滚动，平板全宽，时间始终最后：$brightness', (tester) async {
      final previous = AppColors.isDark ? Brightness.dark : Brightness.light;
      AppColors.applyBrightness(brightness);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        AppColors.applyBrightness(previous);
        L10n.applyLanguage('zh');
      });
      for (final size in [const Size(320, 568), const Size(1024, 768)]) {
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        for (final language in ['zh', 'en', 'de', 'ar']) {
          L10n.applyLanguage(language);
          for (final record in [
            trade(),
            OperationRecord(
              date: DateTime(2026, 12, 10),
              type: 'positionAdjustment',
              description: '',
              action: TradeAction.adjust,
              amount: 0,
              shares: 0,
              adjustment: const PositionAdjustment(
                beforeShares: 10,
                beforeCost: 2000,
                shares: 12,
                cost: 2340,
                referencePrice: 225,
              ),
            ),
          ]) {
            await tester.pumpWidget(
              recordHost(
                brightness,
                OperationRecordsTab(stock: stock(), operationRecords: [record]),
              ),
            );
            await tester.tap(find.text('Open'));
            await tester.pumpAndSettle();
            await tester.tap(find.byType(InkWell).last);
            await tester.pumpAndSettle();
            expect(
              tester.getSize(find.byType(BottomSheet).last).width,
              size.width,
            );
            final scroll = tester.state<ScrollableState>(
              find.byType(Scrollable).last,
            );
            scroll.position.jumpTo(scroll.position.maxScrollExtent);
            await tester.pumpAndSettle();
            final time = tester.getRect(
              find.byKey(const ValueKey('record-detail-time')),
            );
            final hint = tester.getRect(
              find.byKey(const ValueKey('record-detail-hint')),
            );
            expect(time.top, closeTo(hint.bottom + 6, .01));
            expect(time.bottom, lessThanOrEqualTo(size.height - 12));
            expect(find.byType(TextField), findsNothing);
            expect(
              tester.takeException(),
              isNull,
              reason: '$size/$language/${record.type}',
            );
            await tester.tap(find.byIcon(Icons.close).last);
            await tester.pumpAndSettle();
          }
        }
      }
    });
  }
}
