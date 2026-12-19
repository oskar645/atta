import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:atta/src/services/api/api_exception.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:mime/mime.dart';

class PreparedImage {
  const PreparedImage({
    required this.bytes,
    required this.fileName,
    required this.contentType,
    required this.originalBytes,
    required this.compressedBytes,
  });

  final Uint8List bytes;
  final String fileName;
  final String contentType;
  final int originalBytes;
  final int compressedBytes;
}

class ImagePreparationService {
  static const int chatMaxBytes = 2 * 1024 * 1024;
  static const int listingTargetBytes = 500 * 1024;
  static const int listingHardMaxBytes = 800 * 1024;
  static const int avatarMaxBytes = 500 * 1024;
  static const int avatarTargetBytes = 300 * 1024;
  static const Set<String> _supportedMimeTypes = <String>{
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/heic',
    'image/heif',
  };
  static const Set<String> _supportedExtensions = <String>{
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'heif',
  };

  Future<PreparedImage> prepareChatImage(File file) {
    return _prepareImageFile(
      file,
      targetBytes: chatMaxBytes,
      maxBytes: chatMaxBytes,
      maxDimension: 1600,
      minQuality: 75,
      maxQuality: 85,
      squareCrop: false,
      tooLargeMessage: 'Файл слишком большой. Выберите другое фото.',
      debugLabel: 'chat',
    );
  }

  static Future<void> _listingQueue = Future<void>.value();

  Future<PreparedImage> prepareListingImage(File file) {
    final work = _listingQueue.then((_) => _prepareListing(file));
    _listingQueue = work.then<void>((_) {}, onError: (Object _) {});
    return work;
  }

  Future<PreparedImage> _prepareListing(File file) async {
    var bytes = await file.readAsBytes();
    var name = file.path.split(Platform.pathSeparator).last;
    if (_looksLikeHeicOrHeif(bytes) ||
        RegExp(r'\.hei[cf]$', caseSensitive: false).hasMatch(name)) {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          final longest = math.max(descriptor.width, descriptor.height);
          if (longest <= 1920 && bytes.length <= listingHardMaxBytes) {
            final ext =
                _detectExtension(name, bytes) == 'heif' ? 'heif' : 'heic';
            return PreparedImage(
                bytes: bytes,
                fileName: _renameFile(name, ext),
                contentType: 'image/$ext',
                originalBytes: bytes.length,
                compressedBytes: bytes.length);
          }
          final codec = await descriptor.instantiateCodec(
            targetWidth: (descriptor.width * math.min(1, 1920 / longest))
                .round()
                .clamp(1, 1920),
          );
          try {
            final frame = await codec.getNextFrame();
            try {
              final png =
                  await frame.image.toByteData(format: ui.ImageByteFormat.png);
              if (png == null) {
                throw const ApiException('Не удалось обработать фото.');
              }
              bytes =
                  png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
              name = 'listing.png';
            } finally {
              frame.image.dispose();
            }
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    }
    return _prepareImageBytes(bytes,
        fileName: name,
        targetBytes: listingTargetBytes,
        maxBytes: listingHardMaxBytes,
        maxDimension: 1920,
        minQuality: 78,
        maxQuality: 94,
        squareCrop: false,
        tooLargeMessage: 'Фото слишком большое.',
        debugLabel: 'listing');
  }

  Future<PreparedImage> prepareNotificationImage(File file) {
    return _prepareImageFile(
      file,
      targetBytes: 2200 * 1024,
      maxBytes: 5 * 1024 * 1024,
      maxDimension: 1800,
      minQuality: 74,
      maxQuality: 84,
      squareCrop: false,
      tooLargeMessage:
          'Фото для уведомления слишком большое. Попробуйте другое фото.',
      debugLabel: 'notification',
    );
  }

  Future<PreparedImage> prepareAvatar(File file) {
    return _prepareImageFile(
      file,
      targetBytes: avatarTargetBytes,
      maxBytes: avatarMaxBytes,
      maxDimension: 640,
      minQuality: 78,
      maxQuality: 86,
      squareCrop: true,
      tooLargeMessage: 'Файл слишком большой. Выберите другое фото.',
      debugLabel: 'avatar',
    );
  }

  Future<PreparedImage> prepareAvatarBytes(
    Uint8List bytes, {
    String fileName = 'avatar.jpg',
  }) {
    return _prepareImageBytes(
      bytes,
      fileName: fileName,
      targetBytes: avatarTargetBytes,
      maxBytes: avatarMaxBytes,
      maxDimension: 640,
      minQuality: 78,
      maxQuality: 86,
      squareCrop: true,
      tooLargeMessage: 'Фото слишком большое. Попробуйте выбрать другое фото.',
      debugLabel: 'avatar',
    );
  }

  Future<PreparedImage> prepareListingShareImageBytes(
    Uint8List bytes, {
    String fileName = 'listing-share.jpg',
  }) {
    return _prepareImageBytes(
      bytes,
      fileName: fileName,
      targetBytes: 350 * 1024,
      maxBytes: 500 * 1024,
      maxDimension: 800,
      minQuality: 70,
      maxQuality: 75,
      squareCrop: false,
      tooLargeMessage: 'Не удалось подготовить фото для отправки.',
      debugLabel: 'listing_share',
    );
  }

  Future<PreparedImage> _prepareImageFile(
    File file, {
    required int targetBytes,
    required int maxBytes,
    required int maxDimension,
    required int minQuality,
    required int maxQuality,
    required bool squareCrop,
    required String tooLargeMessage,
    required String debugLabel,
  }) async {
    final originalBytes = await file.readAsBytes();
    return _prepareImageBytes(
      originalBytes,
      fileName: file.path.split(Platform.pathSeparator).last,
      targetBytes: targetBytes,
      maxBytes: maxBytes,
      maxDimension: maxDimension,
      minQuality: minQuality,
      maxQuality: maxQuality,
      squareCrop: squareCrop,
      tooLargeMessage: tooLargeMessage,
      debugLabel: debugLabel,
    );
  }

  Future<PreparedImage> _prepareImageBytes(
    Uint8List originalBytes, {
    required String fileName,
    required int targetBytes,
    required int maxBytes,
    required int maxDimension,
    required int minQuality,
    required int maxQuality,
    required bool squareCrop,
    required String tooLargeMessage,
    required String debugLabel,
  }) {
    PreparedImage prepare() => _prepareImageBytesSync(
          originalBytes,
          fileName: fileName,
          targetBytes: targetBytes,
          maxBytes: maxBytes,
          maxDimension: maxDimension,
          minQuality: minQuality,
          maxQuality: maxQuality,
          squareCrop: squareCrop,
          tooLargeMessage: tooLargeMessage,
          debugLabel: debugLabel,
        );

    if (kIsWeb) {
      return Future<PreparedImage>.value(prepare());
    }
    return Isolate.run(prepare);
  }

  PreparedImage _prepareImageBytesSync(
    Uint8List originalBytes, {
    required String fileName,
    required int targetBytes,
    required int maxBytes,
    required int maxDimension,
    required int minQuality,
    required int maxQuality,
    required bool squareCrop,
    required String tooLargeMessage,
    required String debugLabel,
  }) {
    final extension = _detectExtension(fileName, originalBytes);
    final mimeType = lookupMimeType(
          fileName,
          headerBytes: originalBytes.take(16).toList(),
        )?.toLowerCase() ??
        '';
    if (!_supportedExtensions.contains(extension) &&
        !_supportedMimeTypes.contains(mimeType)) {
      throw const ApiException(
        'Поддерживаются только JPEG, PNG, WEBP и HEIC/HEIF фото.',
      );
    }
    if (debugLabel == 'listing' &&
        originalBytes.length <= maxBytes &&
        _supportedMimeTypes.contains(mimeType)) {
      final info =
          img.findDecoderForData(originalBytes)?.startDecode(originalBytes);
      if (info != null &&
          info.width > 0 &&
          info.height > 0 &&
          info.width <= maxDimension &&
          info.height <= maxDimension) {
        return PreparedImage(
            bytes: originalBytes,
            fileName: fileName,
            contentType: mimeType,
            originalBytes: originalBytes.length,
            compressedBytes: originalBytes.length);
      }
    }
    img.Image? decoded;
    try {
      decoded = img.decodeImage(originalBytes);
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) {
      if (debugLabel != 'listing' &&
          (extension == 'heic' || extension == 'heif') &&
          _looksLikeHeicOrHeif(originalBytes)) {
        if (originalBytes.length > maxBytes) {
          throw ApiException(
            tooLargeMessage,
            statusCode: 413,
            code: 'payload_too_large',
          );
        }
        return PreparedImage(
          bytes: originalBytes,
          fileName: _renameFile(fileName, extension),
          contentType: extension == 'heif' ? 'image/heif' : 'image/heic',
          originalBytes: originalBytes.length,
          compressedBytes: originalBytes.length,
        );
      }
      throw const ApiException(
        'Не удалось обработать фото. Попробуйте выбрать другое фото.',
      );
    }

    if (!squareCrop &&
        originalBytes.length <= targetBytes &&
        decoded.width <= maxDimension &&
        decoded.height <= maxDimension &&
        _supportedMimeTypes.contains(mimeType)) {
      return PreparedImage(
        bytes: originalBytes,
        fileName: fileName,
        contentType: mimeType,
        originalBytes: originalBytes.length,
        compressedBytes: originalBytes.length,
      );
    }

    if (debugLabel == 'listing') decoded = img.bakeOrientation(decoded);
    var working = squareCrop ? _squareCrop(decoded) : decoded;
    working = _resizeIfNeeded(working, maxDimension);

    Uint8List bestBytes = Uint8List.fromList(
      img.encodeJpg(working, quality: maxQuality),
    );

    if (bestBytes.length > targetBytes) {
      for (var quality = maxQuality - 4;
          quality >= minQuality && bestBytes.length > targetBytes;
          quality -= 4) {
        bestBytes =
            Uint8List.fromList(img.encodeJpg(working, quality: quality));
      }
    }

    var resizeDimension = maxDimension;
    final minimumDimension = squareCrop
        ? 320
        : debugLabel == 'listing'
            ? 640
            : 1280;
    final resizeThreshold = debugLabel == 'listing' ? maxBytes : targetBytes;
    while (bestBytes.length > resizeThreshold &&
        resizeDimension > minimumDimension) {
      resizeDimension = math.max(minimumDimension, resizeDimension - 160);
      working = _resizeIfNeeded(
        squareCrop ? _squareCrop(decoded) : decoded,
        resizeDimension,
      );
      bestBytes = Uint8List.fromList(
        img.encodeJpg(working, quality: minQuality),
      );
    }

    if (kDebugMode) {
      debugPrint(
        'Image prepare [$debugLabel]: before=${originalBytes.length} after=${bestBytes.length}',
      );
    }

    if (bestBytes.length > maxBytes) {
      throw ApiException(
        tooLargeMessage,
        statusCode: 413,
        code: 'payload_too_large',
      );
    }

    return PreparedImage(
      bytes: bestBytes,
      fileName: '$debugLabel.jpg',
      contentType: 'image/jpeg',
      originalBytes: originalBytes.length,
      compressedBytes: bestBytes.length,
    );
  }

  img.Image _resizeIfNeeded(img.Image source, int maxDimension) {
    if (source.width <= maxDimension && source.height <= maxDimension) {
      return source;
    }
    if (source.width >= source.height) {
      return img.copyResize(source, width: maxDimension);
    }
    return img.copyResize(source, height: maxDimension);
  }

  img.Image _squareCrop(img.Image source) {
    final size = math.min(source.width, source.height);
    final x = ((source.width - size) / 2).round();
    final y = ((source.height - size) / 2).round();
    return img.copyCrop(source, x: x, y: y, width: size, height: size);
  }

  String _detectExtension(String fileName, Uint8List bytes) {
    final sanitized = fileName.trim().toLowerCase();
    final dot = sanitized.lastIndexOf('.');
    if (dot != -1 && dot + 1 < sanitized.length) {
      return sanitized.substring(dot + 1);
    }
    if (bytes.length >= 12 &&
        bytes[4] == 0x66 &&
        bytes[5] == 0x74 &&
        bytes[6] == 0x79 &&
        bytes[7] == 0x70) {
      final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
      if (brand.contains('heic') || brand.contains('heix')) return 'heic';
      if (brand.contains('heif') || brand.contains('hevx')) return 'heif';
    }
    return '';
  }

  bool _looksLikeHeicOrHeif(Uint8List bytes) {
    if (bytes.length < 12) {
      return false;
    }
    if (bytes[4] != 0x66 ||
        bytes[5] != 0x74 ||
        bytes[6] != 0x79 ||
        bytes[7] != 0x70) {
      return false;
    }
    final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
    return brand.contains('heic') ||
        brand.contains('heix') ||
        brand.contains('heif') ||
        brand.contains('hevx');
  }

  String _renameFile(String fileName, String extension) {
    final dot = fileName.lastIndexOf('.');
    final base = dot == -1 ? fileName : fileName.substring(0, dot);
    return '$base.$extension';
  }
}
