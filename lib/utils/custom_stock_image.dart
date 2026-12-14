import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

enum CustomStockImageFailure { tooLarge, invalid }

class CustomStockImageException extends FormatException {
  const CustomStockImageException(this.reason)
    : super('Invalid custom stock image');
  final CustomStockImageFailure reason;
}

/// 用户图片随股票资料保存；下载的公司 logo 不写进同步文档。
class CustomStockImage {
  CustomStockImage._();
  static const maxDimension = 256;
  static const maxBytes = 512 * 1024;
  static const maxSourceBytes = 20 * 1024 * 1024;

  static Future<Uint8List> normalize(Uint8List bytes) async {
    if (bytes.length > maxSourceBytes) {
      throw const CustomStockImageException(CustomStockImageFailure.tooLarge);
    }
    if (bytes.isEmpty) {
      throw const CustomStockImageException(CustomStockImageFailure.invalid);
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width <= 0 ||
          descriptor.height <= 0 ||
          descriptor.width * descriptor.height > 100000000) {
        throw const FormatException('Invalid custom stock image dimensions');
      }
      final ratio = math.min(
        1.0,
        maxDimension / math.max(descriptor.width, descriptor.height),
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * ratio).round()),
        targetHeight: math.max(1, (descriptor.height * ratio).round()),
      );
      image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('Unable to encode custom stock image');
      }
      final result = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      _validatePng(result);
      return result;
    } catch (_) {
      throw const CustomStockImageException(CustomStockImageFailure.invalid);
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<String> encode(Uint8List bytes) async =>
      base64Encode(await normalize(bytes));

  static Uint8List decode(String value) {
    if (value.isEmpty || value.length > ((maxBytes + 2) ~/ 3) * 4) {
      throw const FormatException('Invalid custom stock image size');
    }
    final bytes = base64Decode(value);
    _validatePng(bytes);
    return bytes;
  }

  static void _validatePng(Uint8List bytes) {
    const signature = [137, 80, 78, 71, 13, 10, 26, 10];
    if (bytes.length < 45 ||
        bytes.length > maxBytes ||
        !List.generate(8, (i) => bytes[i] == signature[i]).every((v) => v) ||
        ascii.decode(bytes.sublist(12, 16), allowInvalid: true) != 'IHDR' ||
        ascii.decode(
              bytes.sublist(bytes.length - 8, bytes.length - 4),
              allowInvalid: true,
            ) !=
            'IEND') {
      throw const FormatException('Invalid custom stock PNG');
    }
    final header = ByteData.sublistView(bytes);
    final width = header.getUint32(16), height = header.getUint32(20);
    if (header.getUint32(8) != 13 ||
        width == 0 ||
        height == 0 ||
        width > maxDimension ||
        height > maxDimension) {
      throw const FormatException('Invalid custom stock image dimensions');
    }
  }
}
