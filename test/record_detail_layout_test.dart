import 'package:assets/widgets/common/form_sheet.dart';

import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/records/records_op_tab.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'corporate_action_test.dart' as fixture;
import 'records_sheet_test.dart' show recordHost;
import 'support/core_fixtures.dart';

void main() {
  late Directory storage;
  setUpAll(() async => storage = await initializeTestStorage());
  tearDownAll(() => storage.deleteSync(recursive: true));
  for (final brightness in Brightness.values) {
    testWidgets('交易、校正与拆合股卡片保留时间，点击不叠加详情弹窗：$brightness', (tester) async {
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
        tester.view.display.size = tester.view.physicalSize;
        addTearDown(tester.view.display.resetSize);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        for (final language in ['zh', 'en', 'de', 'ar']) {
          L10n.applyLanguage(language);
          for (final record in [
            trade(),
            trade(fee: 1245.6789),
            fixture.apply(fixture.event()),
            fixture.apply(fixture.event(), applied: false),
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
            final card = find.byType(OperationRecordCard);
            await tester.tap(card);
            await tester.pumpAndSettle();

            final tablet = size.shortestSide >= 600;
            final modal = tablet
                ? find.byType(AppSheetDialog)
                : find.byType(BottomSheet);
            expect(tester.getSize(modal).width, tablet ? 560 : size.width);
            expect(
              find.text(AppDateTime.timestamp(record.operationTime)),
              findsOneWidget,
            );
            expect(
              find.textContaining(L10n.t('sectionFee')),
              record.fee == 0 ? findsNothing : findsOneWidget,
            );
            if (record.corporateAction case final action?) {
              expect(
                find.text(
                  L10n.t(
                    action.applied ? 'operationCompleted' : 'corporateHandled',
                  ),
                ),
                findsOneWidget,
              );
            }
            expect(find.byType(TextField), findsNothing);
            expect(
              tester.takeException(),
              isNull,
              reason: '$size/$language/${record.type}',
            );
            Navigator.pop(tester.element(card));
            await tester.pumpAndSettle();
          }
        }
      }
    });
  }
}
