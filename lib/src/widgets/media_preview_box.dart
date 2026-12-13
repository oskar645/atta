import 'dart:collection';

import 'package:atta/src/utils/media_url.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class MediaPreviewBox extends StatelessWidget {
  const MediaPreviewBox({
    super.key,
    required this.imageUrl,
    this.fallbackUrl,
    this.categoryHint,
    this.borderRadius = 12,
    this.aspectRatio,
    this.width,
    this.height,
    this.emptyLabel = 'Нет фото',
    this.errorLabel = 'Фото недоступно',
    this.placeholderLabel,
    this.icon = Icons.image_outlined,
    this.errorIcon = Icons.broken_image_outlined,
    this.alignment = Alignment.center,
    this.backgroundColor,
    this.listingLoadingPlaceholder = false,
    @visibleForTesting this.debugImageProvider,
  });

  final String imageUrl;
  final String? fallbackUrl;

  Widget _failedPreview(BuildContext context) {
    final original = fallbackUrl;
    if (original == null || original == imageUrl) {
      return _fallback(context, errorLabel, errorIcon);
    }
    return MediaPreviewBox(
        imageUrl: original,
        categoryHint: categoryHint,
        borderRadius: borderRadius,
        backgroundColor: backgroundColor,
        listingLoadingPlaceholder: listingLoadingPlaceholder);
  }

  final String? categoryHint;
  final double borderRadius;
  final double? aspectRatio;
  final double? width;
  final double? height;
  final String emptyLabel;
  final String errorLabel;
  final String? placeholderLabel;
  final IconData icon;
  final IconData errorIcon;
  final Alignment alignment;
  final Color? backgroundColor;
  final bool listingLoadingPlaceholder;
  final ImageProvider? debugImageProvider;

  static final LinkedHashSet<String> _renderedUrls = LinkedHashSet<String>();
  static const int _renderedUrlLimit = 400;

  static void _markRendered(String url) {
    _renderedUrls
      ..remove(url)
      ..add(url);
    if (_renderedUrls.length > _renderedUrlLimit) {
      _renderedUrls.remove(_renderedUrls.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget content = _buildContent(context);
    if (aspectRatio != null) {
      content = AspectRatio(
        aspectRatio: aspectRatio!,
        child: content,
      );
    }
    if (width != null || height != null) {
      content = SizedBox(
        width: width,
        height: height,
        child: content,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: content,
    );
  }

  Widget _buildContent(BuildContext context) {
    final resolution = resolveMediaUrl(
      imageUrl,
      categoryHint: categoryHint,
    );
    final resolvedUrl = resolution.resolvedUrl.trim();
    if (resolvedUrl.isEmpty) {
      return _fallback(context, emptyLabel, icon);
    }

    final protectedMedia = _isProtectedMedia(resolvedUrl);
    if (protectedMedia) {
      return FutureBuilder<String?>(
        future: TokenStorage().readAccessToken(),
        builder: (context, snapshot) => _networkImage(
          context,
          resolution,
          resolvedUrl,
          token: snapshot.data,
        ),
      );
    }

    return _networkImage(context, resolution, resolvedUrl);
  }

  Widget _networkImage(
    BuildContext context,
    MediaUrlResolution resolution,
    String resolvedUrl, {
    String? token,
  }) {
    final authToken = token?.trim() ?? '';
    final wasRendered = _renderedUrls.contains(resolvedUrl);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cacheSize = _cacheSizeFor(context, constraints);
        return SizedBox.expand(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: backgroundColor ??
                  Theme.of(context).colorScheme.surfaceContainerHighest,
            ),
            child: debugImageProvider != null
                ? _coverImage(debugImageProvider!)
                : kIsWeb && authToken.isEmpty
                    ? Image.network(
                        resolvedUrl,
                        fit: BoxFit.cover,
                        alignment: alignment,
                        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;
                          return _loadingPlaceholder(context);
                        },
                        errorBuilder: (_, __, ___) {
                          if (kDebugMode) {
                            debugPrint(
                              'Media render failed category=${resolution.category} provider=${resolution.provider} original=${resolution.originalUrl} resolved=${resolution.resolvedUrl}',
                            );
                          }
                          return _failedPreview(context);
                        },
                      )
                    : CachedNetworkImage(
                        imageUrl: resolvedUrl,
                        cacheKey: resolvedUrl,
                        httpHeaders: authToken.isEmpty
                            ? null
                            : <String, String>{
                                'Authorization': 'Bearer $authToken',
                              },
                        memCacheWidth: cacheSize.$1,
                        memCacheHeight: cacheSize.$2,
                        fadeInDuration: wasRendered
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        fadeOutDuration: wasRendered
                            ? Duration.zero
                            : const Duration(milliseconds: 80),
                        imageBuilder: (_, imageProvider) {
                          _markRendered(resolvedUrl);
                          return _coverImage(imageProvider);
                        },
                        fit: BoxFit.cover,
                        alignment: alignment,
                        placeholder: (_, __) => _loadingPlaceholder(context),
                        errorWidget: (_, __, ___) {
                          if (kDebugMode) {
                            debugPrint(
                              'Media render failed category=${resolution.category} provider=${resolution.provider} original=${resolution.originalUrl} resolved=${resolution.resolvedUrl}',
                            );
                          }
                          return _failedPreview(context);
                        },
                      ),
          ),
        );
      },
    );
  }

  (int?, int?) _cacheSizeFor(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    int? pixels(double value) {
      if (!value.isFinite || value <= 0) return null;
      final pixelCount = (value * pixelRatio).ceil();
      if (pixelCount > 4096) return 4096;
      return pixelCount < 1 ? 1 : pixelCount;
    }

    return (
      pixels(constraints.maxWidth),
      pixels(constraints.maxHeight),
    );
  }

  bool _isProtectedMedia(String resolvedUrl) {
    final uri = Uri.tryParse(resolvedUrl);
    final path = uri?.path ?? resolvedUrl;
    return path.startsWith('/media/support/') ||
        path.startsWith('/media/reports/');
  }

  Widget _coverImage(ImageProvider imageProvider) {
    return SizedBox.expand(
      child: Image(
        image: imageProvider,
        fit: BoxFit.cover,
        alignment: alignment,
      ),
    );
  }

  Widget _loadingPlaceholder(BuildContext context) {
    if (!listingLoadingPlaceholder) {
      return _fallback(context, placeholderLabel ?? 'Загрузка фото...', icon);
    }
    return PhotoLoadingPlaceholder(
      key: const ValueKey('listing_photo_loading_placeholder'),
      backgroundColor: backgroundColor,
    );
  }

  Widget _fallback(BuildContext context, String label, IconData iconData) {
    final outline = Theme.of(context).colorScheme.outline;
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: backgroundColor ??
          Theme.of(context).colorScheme.surfaceContainerHighest,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact =
              constraints.maxHeight <= 60 || constraints.maxWidth <= 72;
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                iconData,
                size: compact ? 20 : 28,
                color: outline,
              ),
              SizedBox(height: compact ? 4 : 8),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: compact ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 10 : 12,
                    height: 1.1,
                    color: outline,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class PhotoLoadingPlaceholder extends StatelessWidget {
  const PhotoLoadingPlaceholder({super.key, this.backgroundColor});

  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = backgroundColor ?? scheme.surfaceContainerHighest;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base,
            Color.lerp(base, scheme.outlineVariant, 0.30) ?? base,
            base,
          ],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}
