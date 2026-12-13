import 'dart:io';

import 'package:atta/src/services/auth/token_storage.dart';
import 'package:atta/src/utils/media_url.dart';
import 'package:atta/src/features/listings/desktop_web_photo_navigation.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

class PhotoViewerScreen extends StatefulWidget {
  final List<String> photoUrls;
  final int initialIndex;
  final bool? desktopWebNavigationOverride;

  const PhotoViewerScreen({
    super.key,
    required this.photoUrls,
    this.initialIndex = 0,
    this.desktopWebNavigationOverride,
  });

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  static const Alignment _photoAlignment = Alignment(0, -0.65);

  late final PageController _controller;
  late int _page;

  @override
  void initState() {
    super.initState();
    _page = widget.initialIndex.clamp(0, widget.photoUrls.length - 1);
    _controller = PageController(initialPage: _page);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_page + 1}/${widget.photoUrls.length}'),
      ),
      body: DesktopWebPhotoNavigation(
        currentIndex: _page,
        photoCount: widget.photoUrls.length,
        enabledOverride: widget.desktopWebNavigationOverride,
        onPrevious: () => _controller.previousPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        ),
        onNext: () => _controller.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        ),
        child: PageView.builder(
          controller: _controller,
          itemCount: widget.photoUrls.length,
          onPageChanged: (index) => setState(() => _page = index),
          itemBuilder: (_, i) {
            final rawUrl = widget.photoUrls[i];
            final url = resolvePublicMediaUrl(rawUrl);
            final localPath = url.startsWith('file://')
                ? url.replaceFirst('file://', '')
                : (rawUrl.startsWith('/') ? rawUrl : null);
            return Padding(
              padding: widget.photoUrls.length > 1
                  ? const EdgeInsets.symmetric(horizontal: 4)
                  : EdgeInsets.zero,
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: SizedBox.expand(
                  key: const ValueKey('photo_viewer_image_viewport'),
                  child: localPath != null
                      ? Image.file(
                          File(localPath),
                          fit: BoxFit.contain,
                          alignment: _photoAlignment,
                          errorBuilder: (_, __, ___) => const Center(
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white70,
                              size: 52,
                            ),
                          ),
                        )
                      : _networkPhoto(url),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _networkPhoto(String url) {
    if (!_isProtectedMedia(url)) {
      return CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.contain,
        alignment: _photoAlignment,
        placeholder: (_, __) => const Center(
          child: CircularProgressIndicator(),
        ),
        errorWidget: (_, __, ___) => const Center(
          child: Icon(
            Icons.broken_image_outlined,
            color: Colors.white70,
            size: 52,
          ),
        ),
      );
    }

    return FutureBuilder<String?>(
      future: TokenStorage().readAccessToken(),
      builder: (context, snapshot) {
        final token = snapshot.data?.trim() ?? '';
        return CachedNetworkImage(
          imageUrl: url,
          httpHeaders: token.isEmpty
              ? null
              : <String, String>{
                  'Authorization': 'Bearer $token',
          },
          fit: BoxFit.contain,
          alignment: _photoAlignment,
          placeholder: (_, __) => const Center(
            child: CircularProgressIndicator(),
          ),
          errorWidget: (_, __, ___) => const Center(
            child: Icon(
              Icons.broken_image_outlined,
              color: Colors.white70,
              size: 52,
            ),
          ),
        );
      },
    );
  }

  bool _isProtectedMedia(String resolvedUrl) {
    final uri = Uri.tryParse(resolvedUrl);
    final path = uri?.path ?? resolvedUrl;
    return path.startsWith('/media/support/') ||
        path.startsWith('/media/reports/');
  }
}
