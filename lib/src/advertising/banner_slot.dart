import 'dart:async';
import 'package:flutter/material.dart';

import 'package:visibility_detector/visibility_detector.dart';
import '../models/feed_ad.dart';

import '../widgets/feed_ad_banner.dart';
import 'ad_config.dart';
import 'house_video.dart';
import 'yandex_banner.dart';

class BannerSlot extends StatefulWidget {
  const BannerSlot(
      {super.key,
      required this.policy,
      required this.ad,
      required this.active,
      required this.open,
      required this.fit});
  final AdConfig policy;
  final FeedAd? ad;
  final bool active;
  final ValueChanged<FeedAd> open;
  final BoxFit fit;
  @override
  State<BannerSlot> createState() => _Slot();
}

class _Slot extends State<BannerSlot> with WidgetsBindingObserver {
  String? selected;
  bool? network;
  bool noFill = false;
  Timer? timer;
  bool visible = false;
  final detector = UniqueKey();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(BannerSlot old) {
    super.didUpdateWidget(old);
    if (old.ad?.id != widget.ad?.id) selected = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Object? mode;
  @override
  Widget build(BuildContext context) {
    final policy = widget.policy;
    final slides = policy.slides;
    final index = slides.indexWhere((s) => s.id == (selected ?? widget.ad?.id));
    final ad = index >= 0
        ? slides[index]
        : policy.source(widget.ad?.id ?? '') == 'off' && slides.isNotEmpty
            ? slides.first
            : widget.ad;
    final active = widget.active &&
        ModalRoute.isCurrentOf(context) != false &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (ad == null) {
      final unit = policy.carouselUnit;
      if (!active || unit == null) return const SizedBox.shrink();
      return LayoutBuilder(
          builder: (_, bounds) => YandexBanner(
              key: ValueKey((unit, bounds.maxWidth)),
              unit: unit,
              width: bounds.maxWidth.floor(),
              height: (bounds.maxWidth / feedAdBannerAspectRatio).floor(),
              config: policy,
              fallback: const SizedBox.shrink(),
              onImpression: () => policy.networkViews++));
    }
    final video = policy.video(ad.id);
    final mixed = policy.carouselUnit;
    network ??= policy.wantsNetwork;
    final unit = mixed != null
        ? (network! && !noFill ? mixed : null)
        : policy.source(ad.id) == 'yandex'
            ? policy.unit('carousel')
            : null;
    final rotate = active &&
        visible &&
        unit == null &&
        policy.config['rotate'] == true &&
        (slides.length > 1 ||
            (mixed != null && !noFill && policy.config['houseShare'] != 100));
    final next = (ad.id, rotate, video);
    if (mode != next) {
      mode = next;
      timer?.cancel();
      if (rotate) {
        timer = Timer(Duration(seconds: video == null ? 6 : 16), () {
          if (mounted) {
            setState(() {
              if (slides.isNotEmpty) {
                selected = slides[(index + 1) % slides.length].id;
              }
              network = policy.wantsNetwork;
              if (slides.length > 1 || network == true) mode = null;
            });
          }
        });
      }
    }
    final house = FeedAdBanner(
        ad: ad,
        imageFit: widget.fit,
        onTapAd: widget.open,
        visibleImage: (displayed, child) => VisibleImpression(
            key: ValueKey(displayed.id),
            active: active,
            onSeen: () {
              if (mixed != null) policy.houseViews++;
              policy.events.add(displayed.id, 'shows');
            },
            child: child),
        video: video != null && active
            ? HouseVideo(video,
                key: ValueKey((video, policy.loop)),
                loop: policy.loop,
                event: (kind) => policy.events.add(ad.id, kind))
            : null);
    return VisibilityDetector(
        key: detector,
        onVisibilityChanged: (info) {
          final now = info.visibleFraction >= .5;
          if (mounted && visible != now) setState(() => visible = now);
        },
        child: unit == null || !active
            ? house
            : LayoutBuilder(builder: (_, constraints) {
                final w = constraints.maxWidth.floor();
                final h = (w / feedAdBannerAspectRatio).floor();
                return YandexBanner(
                    unit: unit,
                    key: ValueKey((ad.id, w, unit)),
                    width: w,
                    height: h,
                    onImpression: () {
                      policy.networkViews++;
                      if (mixed == null ||
                          policy.config['rotate'] != true ||
                          policy.wantsNetwork ||
                          timer?.isActive == true) {
                        return;
                      }
                      timer = Timer(const Duration(seconds: 60), () {
                        if (mounted && !policy.wantsNetwork) {
                          setState(() => network = false);
                        }
                      });
                    },
                    onFailure: () {
                      if (mixed != null && mounted) {
                        setState(() => noFill = true);
                      }
                    },
                    fallback: house,
                    config: policy);
              }));
  }
}

class VisibleImpression extends StatefulWidget {
  const VisibleImpression(
      {super.key,
      required this.active,
      required this.onSeen,
      required this.child});
  final bool active;
  final VoidCallback onSeen;
  final Widget child;
  @override
  State<VisibleImpression> createState() => _Impression();
}

class _Impression extends State<VisibleImpression> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => update();

  final detector = UniqueKey();
  Timer? timer;
  bool visible = false;
  void update() {
    if (!visible ||
        !widget.active ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      timer?.cancel();
      timer = null;
    } else {
      timer ??= Timer(const Duration(seconds: 1), () {
        if (mounted && visible && widget.active) widget.onSeen();
      });
    }
  }

  @override
  void didUpdateWidget(VisibleImpression old) {
    super.didUpdateWidget(old);
    update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VisibilityDetector(
      key: detector,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        visible = info.visibleFraction >= .5;
        update();
      },
      child: widget.child);
}
