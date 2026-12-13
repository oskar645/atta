import 'dart:typed_data';
import 'dart:io';
import 'dart:math';

import 'package:atta/src/services/image_preparation_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('listing keeps a small supported image without recompression', () async {
    final directory = await Directory.systemTemp.createTemp('atta-photo-test-');
    try {
      final source = img.Image(width: 320, height: 240);
      final bytes = Uint8List.fromList(img.encodePng(source));
      final file = File('${directory.path}/small.png');
      await file.writeAsBytes(bytes);
      final prepared =
          await ImagePreparationService().prepareListingImage(file);
      expect(prepared.bytes, bytes);
      expect(prepared.contentType, 'image/png');
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('listing reduces oversized bytes while preserving aspect ratio',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('atta-listing-limit-');
    try {
      final image = img.Image(width: 1920, height: 1280);
      final random = Random(42);
      for (final pixel in image) {
        pixel.setRgb(
            random.nextInt(256), random.nextInt(256), random.nextInt(256));
      }
      final bytes = img.encodeJpg(image, quality: 98);
      expect(bytes.length, greaterThan(1024 * 1024));
      final file =
          await File('${directory.path}/listing.jpg').writeAsBytes(bytes);
      final result = await ImagePreparationService().prepareListingImage(file);
      final decoded = img.decodeJpg(result.bytes)!;
      expect(result.bytes.length, lessThanOrEqualTo(800 * 1024));
      expect(decoded.width, lessThanOrEqualTo(1920));
      expect(decoded.width / decoded.height, closeTo(1.5, 0.002));
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('listing reduces a long edge even when the file is small', () async {
    final dir = await Directory.systemTemp.createTemp('atta-listing-edge-');
    try {
      final bytes = img.encodePng(img.Image(width: 3000, height: 900));
      final file = await File('${dir.path}/wide.png').writeAsBytes(bytes);
      final result = await ImagePreparationService().prepareListingImage(file);
      final decoded = img.decodeImage(result.bytes)!;
      expect(decoded.width, 1920);
      expect(decoded.height, 576);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('avatar is square and compact', () async {
    final source = img.Image(width: 1200, height: 900);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgb(x, y, x % 255, y % 255, (x + y) % 255);
      }
    }
    final prepared = await ImagePreparationService().prepareAvatarBytes(
      Uint8List.fromList(img.encodePng(source)),
    );
    final decoded = img.decodeImage(prepared.bytes)!;
    expect(decoded.width, decoded.height);
    expect(decoded.width, lessThanOrEqualTo(640));
    expect(prepared.bytes.length, lessThanOrEqualTo(300 * 1024));
  });

  test('prepareListingShareImageBytes downsizes image to share-safe bounds',
      () async {
    final source = img.Image(width: 1600, height: 1200);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgb(x, y, x % 255, y % 255, (x + y) % 255);
      }
    }

    final originalBytes = Uint8List.fromList(img.encodePng(source));
    final prepared =
        await ImagePreparationService().prepareListingShareImageBytes(
      originalBytes,
      fileName: 'source.png',
    );
    final decoded = img.decodeImage(prepared.bytes);

    expect(decoded, isNotNull);
    expect(decoded!.width, lessThanOrEqualTo(800));
    expect(decoded.height, lessThanOrEqualTo(800));
    expect(prepared.contentType, 'image/jpeg');
    expect(prepared.fileName, 'listing_share.jpg');
  });
}
