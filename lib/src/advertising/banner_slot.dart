import 'package:atta/src/performance/feed_performance.dart';
import 'dart:async';
import 'package:flutter/material.dart';

import 'package:visibility_detector/visibility_detector.dart';
import '../models/feed_ad.dart';

import '../widgets/feed_ad_banner.dart';
import 'ad_config.dart';
import 'house_video.dart';
import 'yandex_banner.dart';

// Only compact network creatives reduce the slot. House slides have their
// own aspect ratio and never use the last network measurement.
double networkBannerHeight(double width, (int, int)? measured) {
  final full = width / feedAdBannerAspectRatio;
  if (measured == null || measured.$1 != width.floor()) return full;
  final height = measured.$2;
  return height > 0 && height < full * .75 ? height.toDouble() : full;
}

class BannerSlot extends StatefulWidget {
  const BannerSlot(
      {super.key,
      this.refresh = 0,
      required this.policy,
      required this.ad,
      required this.active,
      required this.open,
      required this.fit});
  final int refresh;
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
  DateTime? lastNoFill;
  bool get noFill => lastNoFill != null;
  Timer? timer;
  bool visible = false;
  bool started = false;
  int retry = 0;
  (int, int)? _networkSize;
  ScrollPosition? _wait;
  (int, int)? _pendingSize;
  void _cancelWait() {
    _wait?.removeListener(_applySize);
    _wait?.isScrollingNotifier.removeListener(_applySize);
    _wait = null;
  }

  void _applySize() {
    final pos = _wait;
    if (pos == null ||
        !pos.hasPixels ||
        pos.isScrollingNotifier.value ||
        pos.pixels > pos.minScrollExtent) {
      return;
    }
    _cancelWait();
    final pending = _pendingSize;
    if (pending != null && mounted) setState(() => _networkSize = pending);
  }

  void _measure(int width, int height) {
    _cancelWait();
    if (!mounted || _networkSize == (width, height)) return;
    final delta = networkBannerHeight(width.toDouble(), (width, height)) -
        slotHeight(width.toDouble());
    final pos = Scrollable.maybeOf(context)?.position;
    // Keep an already reserved slot while the user is reading below it.
    // Always expand immediately if needed to fit the full creative.
    if (delta < 0 &&
        pos != null &&
        pos.hasPixels &&
        (pos.isScrollingNotifier.value || pos.pixels > pos.minScrollExtent)) {
      _pendingSize = (width, height);
      _wait = pos;
      pos.addListener(_applySize);
      pos.isScrollingNotifier.addListener(_applySize);
      performance.event('Баннер · уменьшение отложено');
      return;
    }
    if (delta != 0) {
      performance.event('Баннер · высота ${delta.round()} лог. пикс.',
          mark: 'баннер');
    }
    setState(() => _networkSize = (width, height));
  }

  double slotHeight(double width) => networkBannerHeight(width, _networkSize);
  bool switchToHouse = false;
  final detector = UniqueKey();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(BannerSlot old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) {
      selected = null;
      final failed = lastNoFill;
      if (failed != null && widget.policy.budgetWait <= Duration.zero) {
        lastNoFill = null;
        retry++;
      }
      if (widget.policy.budgetWait <= Duration.zero && !noFill) {
        network = widget.policy.wantsNetwork;
      }
    }
    if (old.ad?.id != widget.ad?.id && network != true) {
      selected = null;
      network = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() {
      final failedAt = lastNoFill;
      // Do not retry in a loop after no-fill. A subsequent foreground
      // visit can try again after a cooldown, under the same request cap.
      if (state == AppLifecycleState.resumed &&
          failedAt != null &&
          DateTime.now().difference(failedAt) >= const Duration(minutes: 1)) {
        lastNoFill = null;
        retry++;
      }
    });
  }

  @override
  void dispose() {
    _cancelWait();
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Object? mode;
  void failed() {
    if (!mounted) return;
    setState(() {
      switchToHouse = false;
      lastNoFill = DateTime.now();
    });
  }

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
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final current = widget.active && ModalRoute.isCurrentOf(context) != false;
    final active = current && lifecycle == AppLifecycleState.resumed;
    if (active) started = true;
    final hidden = !current ||
        (lifecycle != AppLifecycleState.resumed &&
            lifecycle != AppLifecycleState.inactive);
    Widget frame(int width, Widget child) => SizedBox(
        height: slotHeight(width.toDouble()),
        child: ClipRect(child: Offstage(offstage: hidden, child: child)));
    if (ad == null) {
      final unit = policy.carouselUnit;
      timer?.cancel();
      mode = null;
      if (!started || unit == null || policy.config['houseShare'] == 100) {
        return const SizedBox.shrink();
      }
      return LayoutBuilder(builder: (_, bounds) {
        final width = bounds.maxWidth;
        if (width <= 30) return const SizedBox.shrink();
        return AnimatedContainer(
            height: noFill ? 0 : slotHeight(width),
            duration:
                noFill ? const Duration(milliseconds: 180) : Duration.zero,
            curve: Curves.easeOut,
            child: ClipRect(
                child: Offstage(
                    offstage: hidden,
                    child: YandexBanner(
                        active: active,
                        refresh: widget.refresh,
                        onSize: _measure,
                        onFailure: failed,
                        key: ValueKey((unit, bounds.maxWidth, retry)),
                        unit: unit,
                        width: width.floor(),
                        height: (width / feedAdBannerAspectRatio).floor(),
                        config: policy,
                        fallback: const SizedBox.shrink(),
                        onImpression: () => policy.networkViews++))));
      });
    }
    final video = policy.video(ad.id);
    final mixed = policy.carouselUnit;
    network ??= policy.wantsNetwork;
    if (policy.config['houseShare'] == 100) network = false;
    if (policy.config['houseShare'] == 0) network = true;
    final unit = mixed != null
        ? (network! && !noFill ? mixed : null)
        : !noFill && policy.source(ad.id) == 'yandex'
            ? policy.unit('carousel')
            : null;
    final rotate = active &&
        visible &&
        unit == null &&
        policy.config['rotate'] == true &&
        (slides.length > 1 ||
            (mixed != null && !noFill && policy.config['houseShare'] != 100));
    final returnToHouse = active &&
        visible &&
        unit != null &&
        mixed != null &&
        switchToHouse &&
        policy.config['rotate'] == true;
    final next = (ad.id, rotate, video, returnToHouse);
    if (mode != next) {
      mode = next;
      timer?.cancel();
      if (returnToHouse) {
        timer = Timer(const Duration(seconds: 60), () {
          if (!mounted) return;
          setState(() {
            switchToHouse = false;
            if (!policy.wantsNetwork) network = false;
          });
        });
      } else if (rotate) {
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
              performance.event('Баннер ATTA · показы', mark: 'баннер');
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
          if (!mounted || visible == now) return;
          visible = now;
          // Only rotation depends on visibility. The SDK tracks its own impressions.
          if (policy.config['rotate'] == true &&
              (unit == null || switchToHouse)) {
            setState(() {});
          }
        },
        child: unit == null || !started
            ? house
            : LayoutBuilder(builder: (_, constraints) {
                final w = constraints.maxWidth.floor();
                if (w <= 30) return house;
                final h = (w / feedAdBannerAspectRatio).floor();
                return frame(
                    w,
                    YandexBanner(
                        active: active,
                        unit: unit,
                        key: ValueKey((w, unit)),
                        refresh: widget.refresh,
                        onSize: _measure,
                        width: w,
                        height: h,
                        onImpression: () {
                          policy.networkViews++;
                          if (mounted &&
                              mixed != null &&
                              switchToHouse == policy.wantsNetwork) {
                            setState(
                                () => switchToHouse = !policy.wantsNetwork);
                          }
                        },
                        onFailure: failed,
                        fallback: house,
                        config: policy));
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
