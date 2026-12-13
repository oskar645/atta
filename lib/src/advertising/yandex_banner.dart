import 'dart:async';
import 'package:flutter/material.dart';
import 'package:yandex_mobileads/mobile_ads.dart';
import 'ad_config.dart';

Future<void> initializeYandex() => _Banner.init ??= _Banner.initialize();

class YandexBanner extends StatefulWidget {
  const YandexBanner(
      {super.key,
      required this.unit,
      required this.width,
      required this.height,
      required this.fallback,
      this.onImpression,
      this.onFailure,
      required this.config});
  final VoidCallback? onImpression, onFailure;
  final String unit;
  final int width, height;
  final Widget fallback;
  final AdConfig config;
  @override
  State<YandexBanner> createState() => _Banner();
}

class _Banner extends State<YandexBanner> {
  static Future<void>? init;
  BannerAd? banner;
  StreamSubscription<BannerAdLoadState>? subscription;
  StreamSubscription<BannerAdEvent>? events;
  Timer? timeout;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  static Future<void> initialize() async {
    await YandexAds.setLocationTracking(false);
    await YandexAds.setUserConsent(false);
    await YandexAds.initialize();
  }

  Future<void> load() async {
    if (!widget.config.reserve()) {
      failed = true;
      return;
    }
    timeout = Timer(const Duration(seconds: 8), fail);
    try {
      await initializeYandex();
      if (!mounted || failed) return;
      final ad = BannerAd(
          adSize: BannerAdSize.inline(
              width: widget.width, maxHeight: widget.height));
      banner = ad;
      events = ad.events.listen((event) {
        if (mounted && !failed && event is BannerAdImpressionEvent) {
          widget.onImpression?.call();
        }
      });
      subscription = ad.loadStateStream.listen((s) {
        if (s is BannerAdLoadStateError) fail();
        if (s is BannerAdLoadStateLoaded) {
          timeout?.cancel();
          if (s.height > widget.height || s.width > widget.width) fail();
        }
      });
      await ad.load(AdRequest(adUnitId: widget.unit));
      if (mounted && !failed) setState(() {});
    } catch (_) {
      fail();
    }
  }

  void release() {
    timeout?.cancel();
    events?.cancel();
    subscription?.cancel();
    banner?.destroy().catchError((Object _) {});
    banner = null;
  }

  void fail() {
    if (!mounted || failed) return;
    widget.onFailure?.call();
    release();
    setState(() => failed = true);
  }

  @override
  void dispose() {
    release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => failed
      ? widget.fallback
      : SizedBox(
          width: widget.width.toDouble(),
          height: widget.height.toDouble(),
          child: banner == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : Center(child: AdWidget(bannerAd: banner!)));
}
