import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/atomic_document.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:assets/utils/custom_stock_image.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
import 'package:assets/widgets/sync_recovery_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';
import 'support/image_fixtures.dart';

void main() {
  late Directory dir;
  late String red, blue;
  setUpAll(() async {
    dir = await initializeTestStorage();
    red = await CustomStockImage.encode(await coloredImage(2, 2, 0xffff0000));
    blue = await CustomStockImage.encode(await coloredImage(2, 2, 0xff0000ff));
  });
  tearDownAll(() => dir.delete(recursive: true));
  for (final brightness in Brightness.values) {
    testWidgets(
      'custom image choices are visible and disappear after restoration: $brightness',
      (tester) async {
        L10n.applyLanguage('zh');
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearTextScaleFactorTestValue();
        });
        await tester.runAsync(() async {
          for (final file in dir.listSync()) {
            await file.delete(recursive: true);
          }
          await IcloudStorage.saveStocks(
            [stock(custom: true).copyWith(customLogoSpecified: true)],
            {},
            {},
          );
          final file = AtomicDocument(dir.path, 'stock_state.json');
          final base = ReplicatedDocument.fromJson((await file.read())!);
          // 两台设备从已交付的共同基线分叉，不能把基线再当作未提交修改。
          base.pending.clear();
          const id = 'stock/TEST';
          Map<String, Object?> variant(String image) => {
            ...base.visible,
            id: {
              ...(base.visible[id] as Map).cast<String, Object?>(),
              'data': {
                ...((base.visible[id] as Map)['data'] as Map)
                    .cast<String, Object?>(),
                'customLogo': image,
              },
            },
          };
          await file.locked(
            () => file.write(
              base
                  .apply('deviceA', base.visible, variant(red))
                  .merge(base.apply('deviceB', base.visible, variant(blue)))
                  .toJson(),
            ),
          );
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: const SyncRecoveryPage(),
          ),
        );
        await drainTestStorage(tester, waitForSpinner: true);
        final group = find.byKey(const ValueKey('sync-conflict-group-stock'));
        await tester.ensureVisible(group);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(group);
        await tester.pump();
        expect(find.byType(StockLogo), findsNWidgets(2));
        expect(find.text(L10n.t('customStockImage')), findsNWidgets(2));
        final images = tester
            .widgetList<StockLogo>(find.byType(StockLogo))
            .map((w) => w.stock.customLogo)
            .toSet();
        expect(images, {red, blue});
        final restore = find.text(L10n.t('syncRestoreAction')).first;
        await tester.ensureVisible(restore);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(restore);
        await tester.pumpAndSettle();
        final confirm = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.text(L10n.t('syncRestoreAction')),
            )
            .last;
        await tester.ensureVisible(confirm);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(confirm);
        await drainTestStorage(tester, waitForSpinner: true);
        expect(group, findsNothing);
        await tester.runAsync(() async {
          expect(
            (await IcloudStorage.loadStocks()).$1.single.customLogo,
            anyOf(red, blue),
          );
          expect(await IcloudStorage.syncConflicts(), isEmpty);
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await drainTestStorage(tester);
      },
    );
  }
}
