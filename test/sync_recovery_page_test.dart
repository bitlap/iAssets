import 'package:assets/widgets/common/data_load_status.dart';

import 'dart:io';

import 'package:assets/config/institution.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/icloud_storage.dart';
import 'package:assets/services/serde/atomic_document.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/sync_recovery_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/core_fixtures.dart';

Future<void> settleStorage(WidgetTester tester) async {
  var idle = 0;
  for (var i = 0; i < 1000 && idle < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
    idle =
        IcloudStorage.hasPendingStorageWork ||
            find.byType(DataLoadStatus).evaluate().isNotEmpty
        ? 0
        : idle + 1;
  }
  await tester.pump(const Duration(seconds: 1));
}

Future<void> toggleGroup(WidgetTester tester, String kind) async {
  final header = find.byKey(ValueKey('sync-conflict-group-$kind'));
  await tester.ensureVisible(header);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(header);
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  late Directory directory;
  setUpAll(() async => directory = await initializeTestStorage());
  tearDownAll(() => directory.delete(recursive: true));
  for (final brightness in Brightness.values) {
    testWidgets(
      'profit histories are collapsed, currency labeled and restorable: $brightness',
      (tester) async {
        L10n.applyLanguage('zh');
        await tester.runAsync(() async {
          for (final file in directory.listSync()) {
            await file.delete(recursive: true);
          }
          await IcloudStorage.importProfitHistory({
            'daily': [
              {'time': '2026-12-12T14:00:00.000Z', 'totalProfit': 10},
            ],
            'intraday': [],
            'baselines': [],
          });
          final file = AtomicDocument(directory.path, 'profit_sync_state.json');
          final base = ReplicatedDocument.fromJson((await file.read())!);
          // 两台设备从已交付的共同基线分叉，不能把基线再当作未提交修改。
          base.pending.clear();
          final id = base.visible.keys.single;
          Map<String, Object?> variant(double amount) => {
            id: {
              ...(base.visible[id] as Map).cast<String, Object?>(),
              'totalProfit': amount,
            },
          };
          await file.locked(
            () => file.write(
              base
                  .apply('deviceA', base.visible, variant(-52.43))
                  .merge(
                    base.apply('deviceB', base.visible, variant(1298.67001)),
                  )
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
        await settleStorage(tester);
        expect(find.text('${L10n.t('syncProfitHistory')} (1)'), findsOneWidget);
        expect(find.text(r'-$52.43'), findsNothing);
        await toggleGroup(tester, 'profit');
        expect(find.text(L10n.t('syncDailyProfits')), findsOneWidget);
        expect(find.text(r'-$52.43'), findsOneWidget);
        expect(find.text(r'$1,298.67001'), findsOneWidget);
        expect(find.text(L10n.t('syncRestoreAction')), findsNWidgets(2));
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
        await settleStorage(tester);
        await tester.runAsync(() async {
          final data = await IcloudStorage.exportProfitHistory();
          expect(
            (data['daily'] as List).single['totalProfit'],
            anyOf(-52.43, 1298.67001),
          );
          expect(await IcloudStorage.syncConflicts(), isEmpty);
          expect(
            (await IcloudStorage.exportRecoveryArchive())['profits'],
            isNotEmpty,
          );
        });
        expect(
          find.byKey(const ValueKey('sync-conflict-group-profit')),
          findsNothing,
        );
        expect(find.text(L10n.t('syncVersions')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await settleStorage(tester);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: const SyncRecoveryPage(),
          ),
        );
        await settleStorage(tester);
        expect(
          find.byKey(const ValueKey('sync-conflict-group-profit')),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
        await settleStorage(tester);
      },
    );

    testWidgets(
      'explicit corrupt-data recovery preserves damaged original at large text: $brightness',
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
          await IcloudStorage.saveStocks([stock(price: 10)], {}, {});
          await IcloudStorage.saveStocks([stock(price: 20)], {}, {});
          await IcloudStorage.saveAssets([]);
          await IcloudStorage.saveSettings();
          await File('${directory.path}/stock_state.json')
              .writeAsString('{damaged');
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.data(brightness),
            home: const SyncRecoveryPage(),
          ),
        );
        await settleStorage(tester);
        expect(find.text(L10n.t('syncRecoverPrevious')), findsOneWidget);
        expect(
          await tester.runAsync(
            () => File('${directory.path}/stock_state.json').readAsString(),
          ),
          '{damaged',
        );
        await tester.ensureVisible(find.text(L10n.t('syncRecoverPrevious')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text(L10n.t('syncRecoverPrevious')));
        await tester.pump();
        expect(find.byType(Dialog), findsOneWidget);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final confirm = find
            .descendant(
              of: find.byType(Dialog),
              matching: find.text(L10n.t('syncRecoverPrevious')),
            )
            .last;
        await tester.ensureVisible(confirm);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(confirm);
        await settleStorage(tester);
        await tester.runAsync(() async {
          expect((await IcloudStorage.loadStocks()).$1.single.currentPrice, 10);
          final damaged = directory.listSync().whereType<File>().where(
            (f) => f.path.contains('stock_state.json.damaged.'),
          );
          expect(damaged, isNotEmpty);
          expect(damaged.last.readAsStringSync(), '{damaged');
        });
        expect(find.text(L10n.t('syncRecoverPrevious')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await settleStorage(tester);
      },
    );
  }

  testWidgets(
    'retained conflict can be reviewed and restored through the settings page',
    (tester) async {
      L10n.applyLanguage('en');
      await tester.runAsync(() async {
        final record = dividend(amount: 1, tax: .07);
        await IcloudStorage.saveStocks(
          [stock()],
          {},
          {
            'TEST': [record],
          },
        );
        final file = AtomicDocument(directory.path, 'stock_state.json');
        final base = ReplicatedDocument.fromJson((await file.read())!);
        // 两台设备从已交付的共同基线分叉，不能把基线再当作未提交修改。
        base.pending.clear();
        final id = base.visible.keys.singleWhere(
          (k) => k.startsWith('dividend/'),
        );
        Map<String, Object?> version(double amount) {
          final entity = (base.visible[id] as Map).cast<String, dynamic>();
          return {
            ...base.visible,
            id: {
              ...entity,
              'data': {
                ...(entity['data'] as Map).cast<String, dynamic>(),
                'amount': amount,
              },
            },
          };
        }

        await file.locked(
          () => file.write(
            base
                .apply('deviceA', base.visible, version(2))
                .merge(base.apply('deviceB', base.visible, version(3)))
                .toJson(),
          ),
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: const SyncRecoveryPage(),
        ),
      );
      await settleStorage(tester);
      expect(find.text(L10n.t('syncVersions')), findsOneWidget);
      expect(find.text(r'$2.00'), findsNothing);
      expect(find.text(L10n.t('syncRestoreAction')), findsNothing);
      await toggleGroup(tester, 'dividend');
      expect(find.text(r'$2.00'), findsOneWidget);
      await toggleGroup(tester, 'dividend');
      expect(find.text(r'$2.00'), findsNothing);
      await toggleGroup(tester, 'dividend');
      expect(
        find.text('${L10n.t('dividendOverviewTitle')} (1)'),
        findsOneWidget,
      );
      expect(find.text(L10n.t('syncHoldingDetails')), findsNothing);
      expect(find.text(L10n.t('syncRestoreAction')), findsNWidgets(2));
      expect(find.text(L10n.t('btnSave')), findsNothing);
      final amount = tester.getRect(find.text(r'$2.00'));
      final symbol = tester.getRect(find.text('TEST').last);
      expect(amount.right, closeTo(symbol.right, .01));
      expect(find.text('7.00%'), findsNWidgets(2));
      expect(find.text(r'$3.00'), findsOneWidget);
      final save = find
          .descendant(
            of: find
                .ancestor(
                  of: find.text(r'$2.00'),
                  matching: find.byType(Container),
                )
                .first,
            matching: find.byType(TextButton),
          )
          .first;
      await tester.ensureVisible(save);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(save);
      await tester.pump();
      expect(find.byType(Dialog), findsOneWidget);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final confirm = find
          .descendant(
            of: find.byType(Dialog),
            matching: find.text(L10n.t('syncRestoreAction')),
          )
          .last;
      await tester.ensureVisible(confirm);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(confirm);
      await settleStorage(tester);
      await tester.runAsync(() async {
        expect((await IcloudStorage.loadStocks()).$3['TEST']!.single.amount, 2);
        expect(await IcloudStorage.syncConflicts(), isEmpty);
        expect(
          (await IcloudStorage.exportRecoveryArchive())['stocks'],
          isNotEmpty,
        );
      });
      expect(
        find.byKey(const ValueKey('sync-conflict-group-dividend')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settleStorage(tester);
    },
  );
  testWidgets(
    'stock conflict preview recomputes shares from retained transactions',
    (tester) async {
      L10n.applyLanguage('en');
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.runAsync(() async {
        await IcloudStorage.saveStocks(
          [stock()],
          {
            'TEST': [trade()],
          },
          {},
        );
        final file = AtomicDocument(directory.path, 'stock_state.json');
        final base = ReplicatedDocument.fromJson((await file.read())!);
        // 两台设备从已交付的共同基线分叉，不能把基线再当作未提交修改。
        base.pending.clear();
        base.conflicts.clear();
        final id = 'stock/TEST';
        Map<String, Object?> changed(double shares, String account) {
          final entity = (base.visible[id] as Map).cast<String, dynamic>();
          return {
            ...base.visible,
            id: {
              ...entity,
              'data': {
                ...(entity['data'] as Map).cast<String, dynamic>(),
                'shares': shares,
                'institutionId': account,
              },
            },
          };
        }

        await file.locked(
          () => file.write(
            base
                .apply('deviceA', base.visible, changed(999, 'IBKR'))
                .merge(
                  base.apply('deviceB', base.visible, changed(888, 'FUTU')),
                )
                .toJson(),
          ),
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(Brightness.light),
          home: const SyncRecoveryPage(),
        ),
      );
      await settleStorage(tester);
      expect(find.text(L10n.t('syncStockRecoveryNotice')), findsNothing);
      await toggleGroup(tester, 'stock');
      expect(find.text(L10n.t('syncStockRecoveryNotice')), findsNWidgets(2));
      expect(find.text('999'), findsNothing);
      expect(find.text('888'), findsNothing);
      for (final id in ['IBKR', 'FUTU']) {
        expect(find.textContaining(Institution.label(id)), findsWidgets);
      }
      expect(find.text('10'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await settleStorage(tester);
    },
  );
  testWidgets(
    'settings enum previews use all app languages and custom names stay unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.runAsync(() async {
        await AtomicDocument(
          directory.path,
          'stock_state.json',
        ).write(ReplicatedDocument().toJson());
        final asset = {
          'data': {
            'id': 'sample',
            'type': 'cash',
            'balance': 1,
            'currency': 'USD',
            'name': 'cash',
          },
          'order': 0,
        };
        final changed = {
          'data': {...(asset['data'] as Map), 'name': 'other'},
          'order': 0,
        };
        await AtomicDocument(directory.path, 'asset_sync_state.json').write(
          ReplicatedDocument()
              .apply('a', {}, {'asset/sample': asset})
              .merge(
                ReplicatedDocument().apply('b', {}, {'asset/sample': changed}),
              )
              .toJson(),
        );
        await AtomicDocument(directory.path, 'settings_sync_state.json').write(
          ReplicatedDocument()
              .apply('a', {}, {'field/theme_mode': 'dark'})
              .merge(
                ReplicatedDocument().apply('b', {}, {
                  'field/theme_mode': 'light',
                }),
              )
              .toJson(),
        );
      });
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(language),
            theme: AppTheme.data(Brightness.light),
            home: const SyncRecoveryPage(),
          ),
        );
        await settleStorage(tester);
        expect(find.text('cash'), findsNothing, reason: language);
        expect(find.text(L10n.t('themeDark')), findsNothing, reason: language);
        await toggleGroup(tester, 'asset');
        expect(find.text('cash'), findsOneWidget, reason: language);
        expect(find.text(L10n.t('themeDark')), findsNothing, reason: language);
        await toggleGroup(tester, 'field');
        expect(
          find.text(L10n.t('themeDark')),
          findsOneWidget,
          reason: language,
        );
        expect(
          find.text(L10n.t('themeLight')),
          findsOneWidget,
          reason: language,
        );
        expect(find.text('cash'), findsOneWidget, reason: language);
        expect(tester.takeException(), isNull, reason: language);
      }
      await tester.pumpWidget(const SizedBox());
      await settleStorage(tester);
    },
  );
}
