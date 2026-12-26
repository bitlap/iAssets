import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/models/stock_model.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/utils/date_time_util.dart';
import 'package:assets/utils/trading_day_util.dart';
import 'package:assets/widgets/common/app_colors.dart';
import 'package:assets/widgets/common/profit_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.deleteSync(recursive: true));
  tearDown(() => AppColors.applyMarketColorPreference(true));

  for (final redUp in [true, false]) {
    for (final dailyProfit in [-10.0, 10.0, 0.0]) {
      testWidgets(
        'chart color uses displayed profit $dailyProfit with redUp=$redUp',
        (tester) async {
          L10n.applyLanguage(L10n.langZh);
          AppColors.applyMarketColorPreference(redUp);
          final now = DateTime.now();
          final baseline = dailyProfit > 0 ? -100.0 : 100.0;
          await tester.runAsync(() async {
            await IcloudStorage.saveDailyProfitHistory([
              for (final days in [800, 300, 140, 60])
                ProfitSnapshot(
                  time: now.subtract(Duration(days: days)),
                  totalProfit: 5,
                ),
              ProfitSnapshot(
                time: now.subtract(const Duration(days: 3)),
                totalProfit: 10,
              ),
              ProfitSnapshot(
                time: now.subtract(const Duration(days: 2)),
                totalProfit: -25,
              ),
            ]);
          });
          await tester.runAsync(() async {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: ProfitChartWidget(
                    totalProfit: baseline + dailyProfit,
                    targetCurrency: 'USD',
                    todaySeries: (
                      day: TradingDayUtil.tradingDayKey(now),
                      baseline: baseline,
                      latest: null,
                      points: [
                        ProfitSnapshot(
                          time: now.subtract(const Duration(seconds: 1)),
                          totalProfit: baseline,
                        ),
                        ProfitSnapshot(
                          time: now,
                          totalProfit: baseline + dailyProfit,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await Future<void>.delayed(const Duration(milliseconds: 30));
          });
          await tester.pumpAndSettle();

          Future<Color> chartColor(String painterName) async {
            final finder = find.byWidgetPredicate(
              (widget) =>
                  widget is CustomPaint &&
                  widget.painter.runtimeType.toString() == painterName,
            );
            // 快照加载会异步读取测试文件，应等待图表实际出现，
            // 不能假设等待 30 毫秒就足够。
            for (
              var attempt = 0;
              attempt < 40 && finder.evaluate().isEmpty;
              attempt++
            ) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)),
              );
              await tester.pump();
            }
            final paint = tester.widget<CustomPaint>(finder);
            final dynamic painter = paint.painter;
            return painter.color as Color;
          }

          final expected = dailyProfit == 0
              ? AppColors.textTertiary
              : dailyProfit > 0
              ? AppColors.rise
              : AppColors.fall;
          expect(await chartColor('_MiniChartPainter'), expected);
          await tester.runAsync(() async {
            await tester.tap(find.byType(TextButton));
            await Future<void>.delayed(const Duration(milliseconds: 30));
          });
          await tester.pumpAndSettle();
          expect(await chartColor('_ProfitChartPainter'), expected);
          for (final (months, count) in [
            (1, 2),
            (3, 3),
            (6, 4),
            (12, 5),
            (0, 6),
          ]) {
            await tester.tap(
              find.text(
                months == 0
                    ? L10n.t('marketAll')
                    : AssetConfig.monthDuration(months),
              ),
            );
            await tester.pumpAndSettle();
            expect(await chartColor('_ProfitChartPainter'), AppColors.fall);
            final dynamic painter = tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) =>
                        w is CustomPaint &&
                        w.painter.runtimeType.toString() ==
                            '_ProfitChartPainter',
                  ),
                )
                .painter;
            final snapshots = List<ProfitSnapshot>.from(painter.snapshots);
            expect(snapshots, hasLength(count));
            expect(
              find.text(AppDateTime.date(snapshots.first.time.toLocal())),
              findsOneWidget,
            );
            expect(
              find.text(AppDateTime.date(snapshots.last.time.toLocal())),
              findsOneWidget,
            );
          }
          await tester.tap(find.text(StockConfig.profitRangeToday));
          await tester.pumpAndSettle();
          expect(await chartColor('_ProfitChartPainter'), expected);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await drainTestStorage(tester);
        },
      );
    }
  }
}
