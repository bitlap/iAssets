import 'dart:io';

import 'package:assets/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('源码版本与 App 默认值、说明文档及更新日志一致', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+',
      multiLine: true,
    ).firstMatch(pubspec)![1]!;
    expect(AppConfig.appVersion, version);
    for (final path in ['README.md', 'README.zh-CN.md']) {
      final readme = File(path).readAsStringSync();
      expect(readme, contains('changelog/$version.md'), reason: path);
      expect(readme, contains('-$version-'), reason: path);
    }
    expect(
      File('changelog/$version.md').readAsStringSync(),
      startsWith('# $version\n'),
    );
  });
}
