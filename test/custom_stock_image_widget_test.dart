import 'dart:convert';
import 'dart:io';
import 'package:assets/utils/custom_stock_image.dart';
import 'package:assets/utils/logo_cacher.dart';
import 'package:assets/widgets/stock/stock_logo.dart';
import 'package:assets/widgets/common/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/core_fixtures.dart';

void main() {
  late Directory directory;
  late String image;
  setUpAll(() async {
    directory = await initializeTestStorage();
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP8z8Dwn4GBgYGJAQoAHxcCAk+Uzr4AAAAASUVORK5CYII=',
    );
    image = await CustomStockImage.encode(png);
    await LogoCacher.cacheLocalImageBytes('TEST', png);
  });
  tearDownAll(() => directory.delete(recursive: true));
  for (final brightness in Brightness.values) {
    testWidgets('synced image takes precedence over old cache in $brightness', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: SizedBox(
              width: 48,
              height: 48,
              child: StockLogo(
                stock: stock(custom: true).copyWith(customLogo: image),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      final rendered = tester.widget<Image>(find.byType(Image));
      expect(rendered.image, isA<MemoryImage>());
      expect(
        (rendered.image as MemoryImage).bytes,
        CustomStockImage.decode(image),
      );
      expect(rendered.fit, BoxFit.cover);
      // 普通重建/行情更新不重新创建图片字节，避免图标闪烁和反复解码。
      final previousBytes = (rendered.image as MemoryImage).bytes;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.data(brightness),
          home: Scaffold(
            body: SizedBox(
              width: 48,
              height: 48,
              child: StockLogo(
                stock: stock(
                  custom: true,
                ).copyWith(customLogo: image, currentPrice: 20),
              ),
            ),
          ),
        ),
      );
      final rebuilt = tester.widget<Image>(find.byType(Image));
      expect(
        identical((rebuilt.image as MemoryImage).bytes, previousBytes),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('explicit no image uses text instead of an old local logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StockLogo(
          stock: stock(custom: true).copyWith(customLogoSpecified: true),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byType(Text), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'bad embedded data falls back safely instead of using a stale image',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: StockLogo(
            stock: stock(custom: true).copyWith(customLogo: 'bad!'),
          ),
        ),
      );
      expect(find.byType(Image), findsNothing);
      expect(find.byType(Text), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
