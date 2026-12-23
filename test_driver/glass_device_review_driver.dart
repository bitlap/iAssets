import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final folder = Directory(
    Platform.environment['GLASS_REVIEW_OUTPUT'] ??
        'output/liquid-glass-platform-review/device',
  )..createSync(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      await File('${folder.path}/$name.png').writeAsBytes(bytes);
      return true;
    },
    responseDataCallback: (data) async {
      final report = Map<String, dynamic>.from(data ?? {})
        ..remove('screenshots');
      await File('${folder.path}/runtime.json')
          .writeAsString(const JsonEncoder.withIndent('  ').convert(report));
    },
  );
}
