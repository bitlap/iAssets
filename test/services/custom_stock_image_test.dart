import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:assets/services/serde/converters.dart';
import 'package:assets/services/serde/reliable_stock_store.dart';
import 'package:assets/utils/custom_stock_image.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/core_fixtures.dart';
import '../support/image_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root, aDir, bDir, cloud;
  late String red, blue;
  setUpAll(() async {
    red = await CustomStockImage.encode(await coloredImage(2, 2, 0xffff0000));
    blue = await CustomStockImage.encode(await coloredImage(2, 2, 0xff0000ff));
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('stock-image-');
    aDir = await Directory('${root.path}/a').create();
    bDir = await Directory('${root.path}/b').create();
    cloud = await Directory('${root.path}/cloud').create();
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'normalization preserves aspect ratio, caps size and survives model copies/JSON',
    () async {
      final encoded = await CustomStockImage.encode(
        await coloredImage(1024, 512, 0xff008080),
      );
      final bytes = CustomStockImage.decode(encoded);
      final header = ByteData.sublistView(bytes);
      expect(header.getUint32(16), 256);
      expect(header.getUint32(20), 128);
      expect(bytes.length, lessThanOrEqualTo(CustomStockImage.maxBytes));
      final original = stock(custom: true).copyWith(customLogo: encoded);
      final copy = stocksFromJson(
        stocksToJson([original.copyWith(shares: 12)]),
      ).single;
      expect(copy.customLogo, encoded);
      expect(copy.shares, 12);
      final small = CustomStockImage.decode(red);
      expect(ByteData.sublistView(small).getUint32(16), 2);
    },
  );

  test(
    'bad, oversized and non-custom image data is rejected before persistence',
    () async {
      await expectLater(
        CustomStockImage.encode(Uint8List(0)),
        throwsFormatException,
      );
      await expectLater(
        CustomStockImage.encode(Uint8List(CustomStockImage.maxSourceBytes + 1)),
        throwsFormatException,
      );
      expect(() => CustomStockImage.decode('bad!'), throwsFormatException);
      final oversized = CustomStockImage.decode(red);
      ByteData.sublistView(oversized).setUint32(16, 257);
      expect(
        () => CustomStockImage.decode(base64Encode(oversized)),
        throwsFormatException,
      );
      final raw = stocksToJson([stock(custom: true)]).single;
      for (final invalid in [
        123,
        'bad!',
        base64Encode([1, 2, 3]),
      ]) {
        expect(
          () => stocksFromJson([
            {...raw, 'customLogo': invalid},
          ]),
          throwsFormatException,
        );
      }
      expect(
        () => stocksFromJson([
          {...raw, 'isCustom': false, 'customLogo': red},
        ]),
        throwsFormatException,
      );
      final store = ReliableStockStore(aDir.path);
      await store.save([stock(custom: true).copyWith(customLogo: red)], {}, {});
      final before = await File('${aDir.path}/$stockStateFile').readAsString();
      await expectLater(
        store.save([stock(custom: true).copyWith(customLogo: 'bad!')], {}, {}),
        throwsFormatException,
      );
      expect(await File('${aDir.path}/$stockStateFile').readAsString(), before);
    },
  );

  test(
    'existing local custom images migrate once, sync and work on a fresh device',
    () async {
      final a = ReliableStockStore(aDir.path, cloudDirectory: cloud.path);
      await a.save([stock(custom: true), stock(symbol: 'ONLINE')], {}, {});
      final logos = await Directory('${aDir.path}/logos').create();
      final custom = File('${logos.path}/TEST.png');
      await custom.writeAsBytes(CustomStockImage.decode(red));
      await File(
        '${logos.path}/ONLINE.png',
      ).writeAsBytes(CustomStockImage.decode(blue));
      final migrated = await a.read();
      expect(migrated.stocks.first.customLogo, red);
      expect(migrated.stocks.last.customLogo, isNull);
      final b = ReliableStockStore(bDir.path, cloudDirectory: cloud.path);
      expect((await b.read()).stocks.first.customLogo, red);
      expect(await Directory('${bDir.path}/logos').exists(), isFalse);
      // 本机残留的旧缓存不能覆盖已经同步/恢复的图片。
      await custom.writeAsBytes(CustomStockImage.decode(blue));
      expect((await a.read()).stocks.first.customLogo, red);
      // 真正删除缓存之后，图片仍在权威文档中。
      await logos.delete(recursive: true);
      expect((await a.read()).stocks.first.customLogo, red);
    },
  );

  test(
    'explicit absence is preserved and never migrates an old symbol cache',
    () async {
      final a = ReliableStockStore(aDir.path);
      final plain = stock(custom: true).copyWith(customLogoSpecified: true);
      await a.save([plain], {}, {});
      await Directory('${aDir.path}/logos').create();
      await File(
        '${aDir.path}/logos/TEST.png',
      ).writeAsBytes(CustomStockImage.decode(red));
      final saved = (await a.read()).stocks.single;
      expect(saved.customLogo, isNull);
      expect(saved.customLogoSpecified, isTrue);
      expect(stocksToJson([saved]).single, containsPair('customLogo', null));
      final fresh = ReliableStockStore(bDir.path);
      await fresh.save(stocksFromJson(stocksToJson([saved])), {}, {});
      expect((await fresh.read()).stocks.single.customLogoSpecified, isTrue);
      // 旧备份不含字段仍保留这个明确选择，避免再次补入旧缓存。
      await a.save([stock(custom: true)], {}, {});
      expect((await a.read()).stocks.single.customLogoSpecified, isTrue);
      expect((await a.read()).stocks.single.customLogo, isNull);
    },
  );

  test(
    'old backups keep an existing image; corrupt legacy images do not hide holdings',
    () async {
      final a = ReliableStockStore(aDir.path);
      await a.save([stock(custom: true).copyWith(customLogo: red)], {}, {});
      await a.read();
      await a.save(
        [stock(custom: true).copyWith(companyName: 'restored')],
        {},
        {},
      );
      expect((await a.read()).stocks.single.customLogo, red);
      final b = ReliableStockStore(bDir.path);
      await b.save([stock(custom: true)], {}, {});
      await Directory('${bDir.path}/logos').create();
      final bad = File('${bDir.path}/logos/TEST.png');
      await bad.writeAsString('not an image');
      final result = await b.read();
      expect(result.stocks.single.shares, 10);
      expect(result.stocks.single.customLogo, isNull);
      expect(await bad.readAsString(), 'not an image');
    },
  );
}
