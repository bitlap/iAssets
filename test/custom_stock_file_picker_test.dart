import 'package:assets/l10n/l10n.dart';
import 'package:assets/widgets/stock/add_stock_sheet.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FilePicker extends FilePickerPlatform {
  final types = <FileType>[];
  List<String>? extensions;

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
    types.add(type);
    extensions = allowedExtensions;
    return [];
  }
}

void main() {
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
