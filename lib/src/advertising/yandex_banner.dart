import 'package:atta/src/performance/feed_performance.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:yandex_mobileads/mobile_ads.dart';
import 'ad_config.dart';
import 'ad_diagnostics.dart';
import '../widgets/feed_ad_banner.dart';

Future<void> initializeYandex() {
  final active = _Banner.init;
  if (active != null) return active;
  // Share initialization, but don't cache a transient failure forever.
  late final Future<void> attempt;
  final finish = performance.start('Инициализация Яндекса');
  attempt = _Banner.initialize()
      .whenComplete(() => finish?.call())
      .catchError((Object error, StackTrace stack) {
    if (identical(_Banner.init, attempt)) _Banner.init = null;
    Error.throwWithStackTrace(error, stack);
  });
  return _Banner.init = attempt;
}

class YandexBanner extends StatefulWidget {
  const YandexBanner(
      {super.key,
      required this.unit,
      required this.width,
      required this.height,
      required this.fallback,
      this.refresh = 0,
      this.active = true,
      this.onImpression,
      this.onFailure,
      this.onSize,
      required this.config});
  final VoidCallback? onImpression, onFailure;
  final void Function(int width, int height)? onSize;
  final int refresh;
  final bool active;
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
  bool loaded = false;
  VoidCallback? finish;
  void request(bool refresh) {
    performance
        .event(refresh ? 'Баннер · запросы обновления' : 'Баннер · запросы');
    finish =
        performance.start(refresh ? 'Обновление баннера' : 'Загрузка баннера');
  }

  AdDiagnostics? get stats =>
      AdDiagnostics.enabled ? AdDiagnostics.instance : null;
  @override
  void initState() {
    super.initState();
    if (widget.active) load();
  }

  @override
  void didUpdateWidget(YandexBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      _queued = false;
      _retry?.cancel();
    } else if (widget.refresh != oldWidget.refresh) {
      _queued = true;
      _tryRefresh();
    }
    if (!oldWidget.active &&
        widget.active &&
        banner == null &&
        timeout == null &&
        !failed) {
      load();
    }
  }

  bool _queued = false;
  Timer? _retry;
  void _tryRefresh() {
    if (!mounted || !_queued || !widget.active || failed) return;
    final current = banner;
    if (!loaded || current == null || timeout?.isActive == true) {
      performance.event('Баннер · обновление ожидает загрузки');
      return;
    }
    if (widget.config.unit('carousel') != widget.unit) return;
    if (!widget.config.reserveBanner()) {
      final wait = widget.config.budgetWait;
      performance.event('Баннер · лимит запросов');
      if (wait > Duration.zero && _retry?.isActive != true) {
        _retry = Timer(wait + const Duration(milliseconds: 20), _tryRefresh);
      }
      return;
    }
    _queued = false;
    _retry?.cancel();
    request(true);
    stats?.manualRequests++;
    stats?.bannerStatus = 'Запрошена смена баннера';
    timeout = Timer(const Duration(seconds: 12), () => fail('refresh timeout'));
    unawaited(current
        .load(AdRequest(adUnitId: widget.unit))
        .catchError((Object _) => fail('refresh error')));
  }

  void _drainRefresh() {
    if (!_queued) return;
    _retry?.cancel();
    _retry = Timer(const Duration(milliseconds: 350), _tryRefresh);
  }

  static Future<void> initialize() async {
    await YandexAds.setLocationTracking(false);
    await YandexAds.setUserConsent(false);
    await YandexAds.initialize();
  }

  void trace(String message) {
    if (const bool.fromEnvironment('ATTA_ADS_DIAGNOSTICS')) {
      debugPrint('ATTA banner: config ${widget.config.revision}, '
          'test=${widget.config.config['test']}, unit=${widget.unit}; $message');
    }
  }

  Future<void> load() async {
    if (!widget.active) return;
    if (widget.config.budgetWait > Duration.zero) {
      stats?.bannerStatus = "Достигнут лимит запросов";
      stats?.snapshot();
      failed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFailure?.call();
      });
      return;
    }
    timeout = Timer(const Duration(seconds: 8), () => fail('load timeout'));
    try {
      await initializeYandex().timeout(const Duration(seconds: 5));
      if (!mounted || failed) return;
      if (!widget.active) {
        timeout?.cancel();
        timeout = null;
        return;
      }
      if (!widget.config.reserveBanner()) {
        fail('request budget exhausted');
        return;
      }
      if (widget.config.unit('carousel') != widget.unit) {
        fail('unit no longer allowed');
        return;
      }
      final ad = BannerAd(
          adSize: BannerAdSize.inline(
              width: widget.width, maxHeight: widget.height));
      banner = ad;
      events = ad.events.listen((event) {
        if (mounted &&
            widget.active &&
            !failed &&
            event is BannerAdImpressionEvent) {
          performance.event('Баннер · показы SDK', mark: 'баннер');
          unawaited(stats?.count('banner'));
          trace('impression');
          widget.onImpression?.call();
        } else if (mounted && !failed && event is BannerAdClickedEvent) {
          unawaited(stats?.count('bannerClick'));
        }
      });
      subscription = ad.loadStateStream.listen((s) {
        if (s is BannerAdLoadStateError) fail('SDK error ${s.error.code}');
        if (s is BannerAdLoadStateLoaded) {
          timeout?.cancel();
          if (s.height <= 0 ||
              s.width <= 0 ||
              s.height > widget.height ||
              s.width > widget.width) {
            fail('SDK size outside slot');
          } else {
            if (!mounted || failed) return;
            finish?.call();
            performance.event('Баннер · получен', mark: 'баннер');
            widget.onSize?.call(widget.width, s.height);
            stats?.received(s.width, s.height, widget.width, widget.height,
                View.of(context).devicePixelRatio);
            if (mounted && !failed && !loaded) setState(() => loaded = true);
            _drainRefresh();
            trace(
                'SDK loaded ${s.width}x${s.height} in ${widget.width}x${widget.height}');
          }
        }
      });
      stats?.bannerStatus = "Запрос отправлен";
      request(false);
      trace('SDK request');
      await ad.load(AdRequest(adUnitId: widget.unit));
      // SDK 8.7 starts the native request when AdWidget attaches its view.
      // Do not wait for the loaded callback before mounting the widget.
      if (mounted && !failed) setState(() {});
    } catch (error) {
      fail('exception ${error.runtimeType}');
    }
  }

  void release() {
    _retry?.cancel();
    _queued = false;
    timeout?.cancel();
    events?.cancel();
    subscription?.cancel();
    banner?.destroy().catchError((Object _) {});
    banner = null;
  }

  void fail(String reason) {
    if (!mounted || failed) return;
    performance.event(
        reason == 'SDK error 3' ? 'Баннер · нет рекламы' : 'Баннер · ошибки');
    if (loaded && reason.startsWith('SDK error ')) {
      performance.event('Баннер · сохранён предыдущий');
    }
    // An unsuccessful refresh does not invalidate the mounted SDK view.
    if (loaded &&
        (reason.startsWith('SDK error ') || reason.startsWith('refresh '))) {
      timeout?.cancel();
      _drainRefresh();
      stats?.bannerStatus = reason == 'SDK error 3'
          ? 'Яндекс не нашёл замену баннеру'
          : 'Не удалось обновить баннер · $reason';
      stats?.snapshot();
      trace(reason);
      return;
    }
    stats?.bannerStatus =
        reason == 'SDK error 3' && widget.config.iosSpacingPreview
            ? 'Яндекс не нашёл подходящего баннера'
            : "Баннер недоступен · $reason";
    stats?.snapshot();
    trace(reason);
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
  Widget build(BuildContext context) {
    if (failed) return widget.fallback;
    // Keep the entire creative visible. Clipping SDK corners can hide controls.
    return AspectRatio(
        aspectRatio: feedAdBannerAspectRatio,
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16)),
          child: banner == null
              ? const SizedBox.expand()
              : Center(child: AdWidget(bannerAd: banner!)),
        ));
  }
}
