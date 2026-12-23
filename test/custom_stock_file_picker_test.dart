import 'package:flutter/services.dart';

import 'dart:async';
import 'dart:convert';

import 'package:assets/config/stock_config.dart';
import 'package:assets/widgets/common/app_action_button.dart';
import 'package:assets/utils/custom_stock_image.dart';
import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _FilePicker extends FilePickerPlatform {
  final types = <FileType>[];
  List<String>? extensions;
  List<PlatformFile> files = [];
  Object? failure;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (failure != null) throw failure!;
    types.add(type);
    extensions = allowedExtensions;
    return files;
  }
}

final class _PickedImage extends PlatformFile {
  _PickedImage(this.pending, this.size);
  final Future<Uint8List> pending;
  final int size;
  @override
  String get name => 'photo.png';
  @override
  Uri get uri => Uri.parse('file:///photo.png');
  @override
  Never get xFile => throw UnsupportedError('not used');
  @override
  int? lengthSync() => size;
  @override
  Future<int?> length() async => size;
  @override
  Future<Uint8List> readAsBytes() => pending;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.fromFuture(pending);
}

void main() {
  testWidgets(
    'file image stays in the draft and save waits for image loading',
    (tester) async {
      L10n.applyLanguage('zh');
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      final original = FilePickerPlatform.instance;
      final picker = _FilePicker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = original);
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8Dwn4GBgYGJAQoAHxcCAk+Uzr4AAAAASUVORK5CYII=',
      );
      final loading = Completer<Uint8List>();
      picker.files = [_PickedImage(loading.future, png.length)];
      CustomStockDraft? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showCustomStockSheet(
                  context,
                  initialCurrency: 'USD',
                  existingSymbols: {},
                  onSave: (draft) async {
                    saved = draft;
                  },
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      for (final pair in [
        (StockConfig.customStockNameHint, 'Custom'),
        (StockConfig.customStockCodeHint, 'PIC'),
        (StockConfig.customStockSharesHint, '10'),
        (StockConfig.customStockPriceHint, '12'),
      ]) {
        final input = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == pair.$1,
        );
        await tester.ensureVisible(input);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.enterText(input, pair.$2);
        await tester.pump();
      }
      final save = find.byType(AppActionButton);
      expect(tester.widget<AppActionButton>(save).onTap, isNotNull);
      final file = find.byIcon(Icons.folder_open_outlined);
      await tester.ensureVisible(file);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(file);
      await tester.pump();
      expect(tester.widget<AppActionButton>(save).onTap, isNull);
      loading.complete(png);
      for (var i = 0; i < 50 && find.byType(Image).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byType(Image), findsOneWidget);
      expect(tester.widget<AppActionButton>(save).onTap, isNotNull);
      await tester.ensureVisible(save);
      await tester.pump(const Duration(milliseconds: 200));
      final executedAt = DateTime(2024, 6, 4, 9, 45);
      final field = find.byKey(const ValueKey('trade-execution-time'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(DatePickerDialog)))
          .pop(DateUtils.dateOnly(executedAt));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(TimePickerDialog)))
          .pop(TimeOfDay.fromDateTime(executedAt));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(saved!.executedAt, executedAt);
      expect(saved!.imageBytes, isNotNull);
      expect(
        CustomStockImage.decode(base64Encode(saved!.imageBytes!)),
        saved!.imageBytes,
      );
      expect(saved!.stockCode, 'PIC');
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'file selection explains size, invalid data and permission: $brightness',
      (tester) async {
        L10n.applyLanguage('en');
        final original = FilePickerPlatform.instance;
        final picker = _FilePicker();
        FilePickerPlatform.instance = picker;
        addTearDown(() => FilePickerPlatform.instance = original);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showCustomStockSheet(
                    context,
                    initialCurrency: 'USD',
                    existingSymbols: {},
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final file = find.byIcon(Icons.folder_open_outlined);
        for (final entry in [
          (
            'imageTooLarge',
            _PickedImage(
              Future.value(Uint8List(0)),
              CustomStockImage.maxSourceBytes + 1,
            ),
            null,
          ),
          ('imageInvalid', _PickedImage(Future.value(Uint8List(0)), 0), null),
          (
            'operationPermission',
            null,
            PlatformException(
              code: 'photo_access_denied',
              message: 'private path',
            ),
          ),
        ]) {
          picker.files = [if (entry.$2 != null) entry.$2!];
          picker.failure = entry.$3;
          await tester.ensureVisible(file);
          await tester.pump(const Duration(milliseconds: 300));
          await tester.tap(file);
          await tester.pumpAndSettle();
          expect(find.text(L10n.t(entry.$1)), findsOneWidget);
          expect(find.byType(Image), findsNothing);
          expect(find.textContaining('private path'), findsNothing);
          await tester.pump(const Duration(seconds: 3));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('从文件选择使用文档筛选，取消后可以重新选择', (tester) async {
    L10n.applyLanguage('zh');
    final original = FilePickerPlatform.instance;
    final picker = _FilePicker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = original);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: TextButton(
                onPressed: () => showCustomStockSheet(
                  context,
                  initialCurrency: 'USD',
                  existingSymbols: {},
                ),
                child: const Text('打开'),
              ),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final button = find.byIcon(Icons.folder_open_outlined);
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(picker.types, List.filled(i + 1, FileType.custom));
      expect(picker.extensions, containsAll(['png', 'jpg', 'jpeg', 'heic']));
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });
}
