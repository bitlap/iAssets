import 'package:assets/widgets/common/app_glass.dart';
import 'package:assets/utils/custom_stock_image.dart';
import 'package:assets/services/serde/replicated_document.dart';
import 'package:flutter/services.dart';
import 'package:assets/widgets/common/operation_feedback_anchor.dart';
import 'package:assets/widgets/common/form_sheet.dart';

import 'dart:async';
import 'dart:io';

import 'package:assets/l10n/l10n.dart';
import 'package:assets/utils/center_toast.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => L10n.applyLanguage('en'));
  tearDown(() => L10n.applyLanguage('zh'));

  for (final brightness in Brightness.values) {
    testWidgets(
      'bottom feedback lasts two seconds and replaces old results: $brightness',
      (tester) async {
        late BuildContext host;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (context) {
                host = context;
                return const Scaffold(body: SizedBox.expand());
              },
            ),
          ),
        );
        CenterToast.success(host, 'Saved');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        final toast = find.byKey(const ValueKey('operation-feedback'));
        expect(toast, findsOneWidget);
        expect(tester.getRect(toast).top, greaterThan(400));
        final glass = tester.widget<AppGlass>(toast);
        expect(glass.panel, isTrue);
        final text = tester.widget<Text>(find.text('Saved'));
        expect(ThemeData.estimateBrightnessForColor(glass.tint!), brightness);
        expect(
          ThemeData.estimateBrightnessForColor(text.style!.color!),
          brightness == Brightness.dark ? Brightness.light : Brightness.dark,
        );
        await tester.pump(const Duration(milliseconds: 700));
        CenterToast.error(host, 'Write permission denied');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.text('Saved'), findsNothing);
        expect(find.text('Write permission denied'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1000));
        expect(toast, findsOneWidget); // 旧提示的计时器不能移除新结果。
        await tester.pump(const Duration(milliseconds: 780));
        expect(toast, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'feedback survives closing its sheet and stays above keyboard with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              viewInsets: const EdgeInsets.only(bottom: 300),
            ),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (sheetContext) => TextButton(
                    onPressed: () {
                      CenterToast.error(
                        sheetContext,
                        'Unable to save. Check write permission and try again.',
                      );
                      Navigator.pop(sheetContext);
                    },
                    child: const Text('Save'),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final toast = find.byKey(const ValueKey('operation-feedback'));
      expect(toast, findsOneWidget);
      expect(tester.getRect(toast).bottom, lessThanOrEqualTo(500));
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(toast, findsNothing);
    },
  );

  for (final size in [const Size(320, 700), const Size(1024, 768)]) {
    testWidgets('feedback clears navigation and form actions at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late BuildContext host;
      final input = TextEditingController(text: 'Draft');
      addTearDown(input.dispose);
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              host = context;
              return Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    TextButton(
                      onPressed: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        builder: (sheet) => AppSheetForm(
                          title: 'Edit asset',
                          confirmText: 'Save',
                          fields: [TextField(controller: input)],
                          onConfirm: () async {
                            attempts++;
                            if (attempts == 1) {
                              // Failure is reported by the parent page, as asset persistence does.
                              CenterToast.failure(
                                host,
                                const FileSystemException(
                                  'fixture',
                                  '',
                                  OSError('fixture', 28),
                                ),
                              );
                              return;
                            }
                            CenterToast.success(sheet, 'Saved');
                            Navigator.pop(sheet);
                          },
                        ),
                      ),
                      child: const Text('Open'),
                    ),
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: OperationFeedbackAnchor(
                        child: SizedBox(
                          key: ValueKey('navigation'),
                          height: 84,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );
      CenterToast.success(host, 'Saved');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      final toast = find.byKey(const ValueKey('operation-feedback'));
      expect(tester.getRect(toast).width, lessThanOrEqualTo(560));
      expect(tester.getRect(toast).center.dx, closeTo(size.width / 2, .5));
      expect(
        tester.getRect(toast).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const ValueKey('navigation'))).top - 10,
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump();
      final reason = L10n.t('operationStorageFull');
      expect(
        find.text(reason),
        findsNWidgets(2),
      ); // short feedback and retained form error
      expect(
        tester.getRect(toast).bottom,
        lessThanOrEqualTo(
          tester
                  .getRect(find.byKey(const ValueKey('form-feedback-actions')))
                  .top -
              10,
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(toast, findsNothing);
      expect(find.text(reason), findsOneWidget);
      expect(input.text, 'Draft');
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(AppSheetForm), findsNothing);
      expect(attempts, 2);
      expect(
        tester.getRect(toast).bottom,
        lessThanOrEqualTo(
          tester.getRect(find.byKey(const ValueKey('navigation'))).top - 10,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 2));
    });
  }

  test(
    'image, account and trade-conflict causes stay specific in every language',
    () {
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        for (final pair in <(Object, String)>[
          (
            const CustomStockImageException(CustomStockImageFailure.tooLarge),
            'imageTooLarge',
          ),
          (
            const CustomStockImageException(CustomStockImageFailure.invalid),
            'imageInvalid',
          ),
          (
            PlatformException(code: 'photo_access_denied', message: 'secret'),
            'operationPermission',
          ),
          (
            PlatformException(code: 'cloud_account_changed', message: 'secret'),
            'syncAccountChanged',
          ),
          (const StockTradeConflictException(), 'syncTradeConflict'),
        ]) {
          expect(
            CenterToast.failureText(pair.$1, message: 'generic failure'),
            L10n.t(pair.$2),
          );
          expect(L10n.t(pair.$2), isNot(pair.$2));
          expect(L10n.t(pair.$2), isNot(contains('secret')));
        }
      }
    },
  );

  test('one localized failure message without repeated generic errors', () {
    for (final language in L10n.languages.keys) {
      L10n.applyLanguage(language);
      expect(
        CenterToast.failureText(
          const FormatException('raw'),
          message: L10n.t('backupImportFail'),
        ),
        L10n.t('backupImportFail'),
      );
      expect(
        CenterToast.failureText(
          const SocketException('raw'),
          message: L10n.t('assetSaveFailed'),
        ),
        L10n.t('operationNetwork'),
      );
      expect(
        CenterToast.reason(
          const FileSystemException('raw', '', OSError('raw', 30)),
        ),
        L10n.t('operationReadOnly'),
      );
      expect(
        CenterToast.reason(ArgumentError('programming error')),
        L10n.t('operationUnknownError'),
      );
      expect(L10n.t('operationCloudReason'), contains('{reason}'));
      expect(L10n.t('operationReadOnly'), isNot('operationReadOnly'));
    }
  });
  test(
    'failure reasons are localized and never expose raw exception details',
    () {
      const secret = '/private/secret/API_KEY';
      expect(
        CenterToast.reason(
          const FileSystemException(secret, secret, OSError(secret, 28)),
        ),
        L10n.t('operationStorageFull'),
      );
      expect(
        CenterToast.reason(
          const FileSystemException(secret, secret, OSError(secret, 13)),
        ),
        L10n.t('operationPermission'),
      );
      expect(
        CenterToast.reason(
          const FileSystemException(secret, secret, OSError(secret, 2)),
        ),
        L10n.t('operationFileMissing'),
      );
      expect(
        CenterToast.reason(const FormatException(secret)),
        L10n.t('operationInvalidData'),
      );
      expect(
        CenterToast.reason(TimeoutException(secret)),
        L10n.t('operationTimeout'),
      );
      expect(
        CenterToast.reason(StateError(secret)),
        L10n.t('operationUnknownError'),
      );
      for (final language in L10n.languages.keys) {
        L10n.applyLanguage(language);
        for (final error in [
          const FormatException(secret),
          const FileSystemException(secret, secret, OSError(secret, 28)),
          StateError(secret),
        ]) {
          final reason = CenterToast.reason(error);
          expect(reason, isNot(contains(secret)));
          expect(reason, isNot(startsWith('operation')));
        }
      }
    },
  );
}
