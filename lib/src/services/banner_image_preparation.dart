import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:mime/mime.dart';

typedef BannerUpload = ({Uint8List bytes, String type, String extension});

Future<BannerUpload> prepareBannerUpload(Uint8List original) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(original);
  late final int width;
  late final int height;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      width = descriptor.width;
      height = descriptor.height;
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
  final targetWidth = math.min(width, 1920);
  final targetHeight = math.max(1, (height * targetWidth / width).round());
  final mime = lookupMimeType('', headerBytes: original.take(16).toList());
  const extensions = {
    'image/jpeg': 'jpg',
    'image/png': 'png',
    'image/webp': 'webp'
  };
  final ext = extensions[mime];
  if (width <= 1920 && original.length <= 400 * 1024 && ext != null) {
    return (bytes: original, type: mime!, extension: ext);
  }
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    try {
      for (final quality in [90, 86]) {
        final bytes = await FlutterImageCompress.compressWithList(original,
            minWidth: targetWidth,
            minHeight: targetHeight,
            quality: quality,
            format: CompressFormat.webp);
        if (lookupMimeType('', headerBytes: bytes.take(16).toList()) !=
            'image/webp') {
          break;
        }
        if (bytes.length <= 400 * 1024 || quality == 86) {
          if (width <= 1920 && ext != null && bytes.length >= original.length) {
            return (bytes: original, type: mime!, extension: ext);
          }
          return (bytes: bytes, type: 'image/webp', extension: 'webp');
        }
      }
    } on UnsupportedError {
      // Use the portable encoder on platforms without a WebP encoder.
    } on Exception {
      // A platform codec can reject a supported input format.
    }
  }
  return compute(_portableBanner, original);
}

BannerUpload _portableBanner(Uint8List bytes) {
  final source = img.decodeImage(bytes);
  if (source == null) {
    throw const FormatException('Не удалось обработать баннер');
  }
  final oriented = img.bakeOrientation(source);
  final photo = oriented.width > 1920
      ? img.copyResize(oriented,
          width: 1920, interpolation: img.Interpolation.average)
      : oriented;
  if (photo.hasAlpha && photo.any((pixel) => pixel.a < pixel.maxChannelValue)) {
    return (bytes: img.encodePng(photo), type: 'image/png', extension: 'png');
  }
  final jpeg = img.encodeJpg(photo, quality: 90);
  return (
    bytes: jpeg.length <= 400 * 1024 ? jpeg : img.encodeJpg(photo, quality: 86),
    type: 'image/jpeg',
    extension: 'jpg'
  );
}
