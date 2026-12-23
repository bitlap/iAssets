import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:assets/main.dart' as app;
import 'package:assets/l10n/l10n.dart';
import 'package:assets/services/demo/demo_portfolio.dart';
import 'package:assets/services/deposit_reminders.dart';
import 'package:assets/services/settings_service.dart';
import 'package:assets/widgets/asset/asset_dialogs.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:assets/widgets/common/confirm_delete_dialog.dart';
import 'package:assets/widgets/common/demo_scope.dart';
import 'package:assets/widgets/common/floating_bottom_bar.dart';
import 'package:assets/widgets/common/form_sheet.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// 手动设备验收入口，只允许在专用模拟器使用虚构组合。
/// 命令和实际设备信息记录在 docs/implementation-checks/2026-12-23-liquid-glass.md。
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android / iPhone / iPad 玻璃导航、菜单、键盘与旋转', (tester) async {
    expect(
      const bool.fromEnvironment('GLASS_DEVICE_REVIEW'),
      isTrue,
      reason: '仅在专用 review 模拟器手动运行',
    );
    expect(Platform.isIOS || Platform.isAndroid, isTrue);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      DepositReminders.channel,
      (call) async => switch (call.method) {
        'read' => (ReminderSettings()..enabled = false).encode(),
        'authorized' || 'request' => false,
        _ => null,
      },
    );
    await SettingsService.setSyncSettings(false);
    await SettingsService.setPreferredLanguage('zh');
    await SettingsService.setDefaultCurrency('USD');
    L10n.applyLanguage('zh');
    final directory = await getApplicationDocumentsDirectory();
    await File('${directory.path}/exchange_rates.json').writeAsString(
      jsonEncode({'USD': 1, 'CNY': 7.12, 'HKD': 7.78, 'GBP': .78, 'EUR': .92}),
    );
    final demo = DemoPortfolio(DateTime.now(), seed: 20261223);
    final boundaryKey = GlobalKey();
    final metrics = <Map<String, dynamic>>[];
    binding.reportData = {'screenshots': <dynamic>[], 'metrics': metrics};
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: DemoScope(portfolio: demo, child: const app.MyApp()),
      ),
    );
    Future<void> settle() async {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 30),
      );
      expect(tester.takeException(), isNull);
    }

    await settle();
    Future<void> capture(String name) async {
      await settle();
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.5);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      (binding.reportData!['screenshots'] as List<dynamic>).add({
        'screenshotName': name,
        'bytes': png!.buffer.asUint8List().toList(),
      });
      metrics.add({
        'name': name,
        'physicalWidth': tester.view.physicalSize.width,
        'physicalHeight': tester.view.physicalSize.height,
        'devicePixelRatio': tester.view.devicePixelRatio,
        'keyboardPhysicalInset': tester.view.viewInsets.bottom,
        'keyboardResizedViewport': tester.view.viewInsets.bottom > 0,
        'platform': Platform.operatingSystem,
        'renderWidth': image.width,
        'renderHeight': image.height,
      });
      if (const bool.fromEnvironment('GLASS_NATIVE_REVIEW') &&
          (name.endsWith('home-3') || name.endsWith('keyboard-request'))) {
        final nativeName = name
            .replaceAll('home-3', 'assets')
            .replaceAll('keyboard-request', 'keyboard');
        final request = File('${directory.path}/ui-capture-request.json');
        final ack = File('${directory.path}/ui-capture-ack-$nativeName');
        if (ack.existsSync()) await ack.delete();
        await request.writeAsString(
          jsonEncode({'name': nativeName, 'ackPrefix': 'ui-capture-ack-'}),
        );
        final deadline = DateTime.now().add(const Duration(seconds: 40));
        while (!ack.existsSync() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(ack.existsSync(), isTrue, reason: '原生截图确认超时');
        await ack.delete();
        await request.delete();
      }
      image.dispose();
    }

    try {
      for (final (orientation, orientations) in [
        ('portrait', [DeviceOrientation.portraitUp]),
        ('landscape', [DeviceOrientation.landscapeLeft]),
      ]) {
        await SystemChrome.setPreferredOrientations(orientations);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        await settle();
        final actual =
            tester.view.physicalSize.width > tester.view.physicalSize.height
            ? 'landscape'
            : 'portrait';
        final stage = '$orientation-request-$actual';
        for (final theme in ['light', 'dark']) {
          AppTheme.apply(theme);
          await SettingsService.setThemeMode(theme);
          await settle();
          for (var page = 0; page < 4; page++) {
            tester
                .widget<FloatingBottomBar>(find.byType(FloatingBottomBar))
                .onSelected(page);
            await settle();
            await capture('$stage-$theme-home-$page');
          }
          await tester.tap(find.byKey(const ValueKey('home-actions-menu')));
          await settle();
          await tester.tap(find.text('显示币种'));
          await settle();
          await capture('$stage-$theme-currency');
          final root = tester.element(find.byType(FloatingBottomBar));
          Navigator.of(root).pop();
          await settle();
          var saves = 0;
          showCashAssetDialog(
            root,
            defaultCurrency: 'USD',
            assetCount: 0,
            onSave: (_) async {
              saves++;
              return true;
            },
          );
          await settle();
          final fields = find.descendant(
            of: find.byType(AppSheetForm),
            matching: find.byType(TextField),
          );
          tester.widget<TextField>(fields.first).controller!.text = '设备检查示例';
          tester.widget<TextField>(fields.last).controller!.text = '123.45';
          await tester.pump();
          await capture('$stage-$theme-form');
          await tester.ensureVisible(fields.last);
          await tester.tap(fields.last);
          await SystemChannels.textInput.invokeMethod<void>('TextInput.show');
          await Future<void>.delayed(const Duration(milliseconds: 800));
          await settle();
          // 等系统键盘及窗口尺寸稳定后，再验证滚动能完整露出输入行。
          await tester.ensureVisible(fields.last);
          await settle();
          final input = tester.getRect(fields.last);
          final body = find
              .ancestor(
                of: fields.last,
                matching: find.byType(SingleChildScrollView),
              )
              .first;
          final viewport = tester.getRect(body);
          expect(input.top, greaterThanOrEqualTo(viewport.top - .1));
          expect(input.bottom, lessThanOrEqualTo(viewport.bottom + .1));
          await capture('$stage-$theme-keyboard-request');
          final save = find.byType(FilledButton).last;
          await tester.ensureVisible(save);
          await settle();
          final keyboard =
              tester.view.viewInsets.bottom / tester.view.devicePixelRatio;
          if (keyboard > 0) {
            expect(
              tester.getRect(save).bottom,
              lessThanOrEqualTo(
                tester.view.physicalSize.height / tester.view.devicePixelRatio -
                    keyboard +
                    1,
              ),
            );
          }
          await tester.tap(save);
          await settle();
          expect(saves, 1);
          expect(find.byType(AppSheetForm), findsNothing);
          ConfirmDeleteDialog.show(
            root,
            title: '确认操作',
            content: '仅用于界面检查，不会修改真实资产。',
          );
          await settle();
          await capture('$stage-$theme-confirm');
          Navigator.of(root).pop();
          await settle();
        }
      }
    } finally {
      await SystemChrome.setPreferredOrientations([]);
      await tester.pumpWidget(const SizedBox.shrink());
      demo.crypto.dispose();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        DepositReminders.channel,
        null,
      );
    }
  });
}
