import 'package:atta/src/performance/feed_performance.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import '../advertising/banner_slot.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/top_banner.dart';
import '../services/top_banners_service.dart';
import '../utils/media_url.dart';

class TopBannerHeaderBackground extends StatefulWidget {
  const TopBannerHeaderBackground(
      {super.key, required this.banner, required this.service, this.active});
  final TopBanner? banner;
  final bool? active;
  final TopBannersService service;

  @visibleForTesting
  static ImageProvider<Object> Function(String imageUrl)? debugImageProvider;

  @override
  State<TopBannerHeaderBackground> createState() => _State();
}

const _topBannerBottomRadius = BorderRadius.only(
  bottomLeft: Radius.circular(8),
  bottomRight: Radius.circular(8),
);

class _State extends State<TopBannerHeaderBackground> {
  bool shown = false;
  VoidCallback? ready;

  @override
  void initState() {
    super.initState();
    _markVisibleAfterFrame();
  }

  @override
  void didUpdateWidget(covariant TopBannerHeaderBackground old) {
    super.didUpdateWidget(old);
    if (old.banner?.id != widget.banner?.id) {
      shown = false;
      _markVisibleAfterFrame();
    }
  }

  void _markVisibleAfterFrame() {
    final banner = widget.banner;
    ready = banner == null
        ? null
        : performance.start('Шапка · первый кадр изображения');
    if (banner == null || shown || widget.active != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || shown || widget.banner?.id != banner.id) return;
      shown = true;
      unawaited(widget.service.impression(banner));
    });
  }

  Future<void> open() async {
    final b = widget.banner;
    if (b == null || !b.hasLink) return;
    final uri = Uri.tryParse(b.targetUrl);
    if (uri == null || uri.scheme != 'https') return;
    if (widget.active == null || kReleaseMode) {
      unawaited(widget.service.click(b));
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.banner;
    if (b == null || b.imageUrl.isEmpty) {
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }
    final imageUrl = resolvePublicMediaUrl(
      b.imageUrl,
      categoryHint: 'top-banners',
    );
    return ClipRRect(
      key: const Key('home_top_banner_bottom_corners'),
      borderRadius: _topBannerBottomRadius,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: b.hasLink ? open : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(
              image: TopBannerHeaderBackground.debugImageProvider
                      ?.call(imageUrl) ??
                  CachedNetworkImageProvider(imageUrl),
              frameBuilder: widget.active == null
                  ? null
                  : (context, child, frame, sync) {
                      if (frame != null && ready != null) {
                        ready?.call();
                        ready = null;
                        performance.event('Шапка · изображение готово',
                            mark: 'шапка');
                      }
                      return frame == null
                          ? child
                          : VisibleImpression(
                              key: ValueKey(b.id),
                              active: kReleaseMode &&
                                  widget.active! &&
                                  ModalRoute.isCurrentOf(context) != false,
                              onSeen: () =>
                                  unawaited(widget.service.impression(b)),
                              child: child);
                    },
              fit: BoxFit.cover,
              alignment: Alignment(0, b.imageAlignmentY),
              errorBuilder: (_, __, ___) => ColoredBox(
                color: Theme.of(context).colorScheme.surface,
              ),
            ),
            IgnorePointer(
              child: ColoredBox(
                color: Theme.of(context).brightness == Brightness.light
                    ? const Color(0x0FFFFFFF)
                    : const Color(0x16000000),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: Theme.of(context).brightness == Brightness.light
                          ? const [
                              Color(0xA6FFFFFF),
                              Color(0x3DFFFFFF),
                              Color(0x00FFFFFF),
                            ]
                          : const [
                              Color(0xA6000000),
                              Color(0x3D000000),
                              Color(0x00000000),
                            ],
                      stops: const [0, 0.38, 1],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
