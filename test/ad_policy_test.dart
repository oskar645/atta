import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:atta/src/advertising/ad_config.dart';
import 'package:atta/src/advertising/ad_diagnostics.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:atta/src/widgets/feed_ad_banner.dart';
import 'package:atta/src/advertising/banner_slot.dart';
import 'package:atta/src/advertising/house_video.dart';
import 'package:atta/src/advertising/native_ad_card.dart';
import 'package:atta/src/advertising/yandex_banner.dart';

class _RoutePolicy extends AdConfig {
  _RoutePolicy()
      : super.preview({
          'config': {'requests': 1}
        });
  @override
  String? get carouselUnit => 'demo-banner-yandex';
}

void main() {
  test('banner refresh shares the cap and has one priority slot', () {
    final config = AdConfig.preview({
      'config': {'requests': 3}
    });
    addTearDown(config.dispose);
    expect(config.reserveBanner(), isTrue);
    expect(config.reserveNative(), isTrue);
    expect(config.reserveNative(), isFalse);
    expect(config.reserveBanner(), isTrue);
    expect(config.reserveBanner(), isFalse);
  });

  test('daily external counters persist separately and ignore past days',
      () async {
    SharedPreferences.setMockInitialValues({
      'atta.preview.ads.banner': ['2000-01-01', '40'],
    });
    final stats = AdDiagnostics();
    await stats.count('banner');
    await stats.count('native');
    await stats.count('nativeClick');
    expect(await AdDiagnostics().today(),
        'Баннеры · показы 1 · клики 0\nКарточки · показы 1 · клики 1');
  });

  testWidgets('banner state survives 20 routes, inactive and background',
      (tester) async {
    final policy = _RoutePolicy();
    addTearDown(policy.dispose);
    expect(policy.reserve(), isTrue); // No SDK or network in a widget test.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: BannerSlot(
          policy: policy,
          ad: null,
          active: true,
          open: (_) {},
          fit: BoxFit.cover),
    )));
    await tester.pumpAndSettle();
    final finder = find.byType(YandexBanner, skipOffstage: false);
    final initial = tester.state(finder);
    final bounds = tester.getRect(finder);
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    for (var i = 0; i < 20; i++) {
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      expect(tester.widget<YandexBanner>(finder).active, isFalse);
      expect(find.byType(YandexBanner), findsNothing);
      nav.pop();
      await tester.pumpAndSettle();
      expect(tester.state(finder), same(initial));
      expect(tester.getRect(finder), bounds);
      expect(tester.widget<YandexBanner>(finder).active, isTrue);
    }
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.paused,
      AppLifecycleState.resumed
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      // Flutter suspends normal frames while paused. Inspect the pending layout.
      if (state == AppLifecycleState.paused) {
        tester.binding.scheduleForcedFrame();
      }
      await tester.pump();
      expect(tester.state(finder), same(initial));
      expect(find.byType(YandexBanner),
          state == AppLifecycleState.paused ? findsNothing : findsOneWidget);
    }
    expect(policy.networkViews, 0);
  });

  testWidgets('no budget and no house ad leave no blank banner space',
      (tester) async {
    final policy = _RoutePolicy();
    addTearDown(policy.dispose);
    policy.reserve();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (var i = 0; i < 5; i++) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Column(children: [
        BannerSlot(
            policy: policy,
            ad: null,
            active: true,
            refresh: i,
            open: (_) {},
            fit: BoxFit.cover),
        const Text('feed')
      ]))));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('feed')).dy, 0);
    }
    expect(policy.networkViews, 0);
  });

  testWidgets('admin rotation toggles the visible house timer on and off',
      (tester) async {
    final control = VisibilityDetectorController.instance;
    final old = control.updateInterval;
    control.updateInterval = Duration.zero;
    FeedAdBanner.debugImageReadyResolver = (context, url) async {};
    FeedAdBanner.debugImageBuilder = (_, url) => Text(url);
    addTearDown(() {
      control.updateInterval = old;
      FeedAdBanner.debugImageReadyResolver = null;
      FeedAdBanner.debugImageBuilder = null;
    });
    final config = <String, dynamic>{
      'rotate': false,
      'slides': ['house', 'house', 'house'],
      'houseShare': 100,
    };
    final policy = AdConfig.preview({
      'config': config,
      'slides': [
        for (final id in ['a', 'b'])
          {
            'id': id,
            'is_active': true,
            'image_url': 'https://example.invalid/$id.jpg'
          }
      ]
    });
    addTearDown(policy.dispose);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    Widget screen() => MaterialApp(
        home: Scaffold(
            body: BannerSlot(
                active: true,
                ad: policy.slides.first,
                policy: policy,
                open: (_) {},
                fit: BoxFit.cover)));
    String current() =>
        tester.widget<FeedAdBanner>(find.byType(FeedAdBanner)).ad.id;
    await tester.pumpWidget(screen());
    control.notifyNow();
    await tester.pump();
    await tester.pump(const Duration(seconds: 10));
    expect(current(), 'a');
    config['rotate'] = true;
    await tester.pumpWidget(screen());
    await tester.pump(const Duration(seconds: 6));
    expect(current(), 'b');
    config['rotate'] = false;
    await tester.pumpWidget(screen());
    await tester.pump(const Duration(seconds: 20));
    expect(current(), 'b');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('preview separates SDK failures, rejected creatives and impressions',
      () {
    final stats = AdDiagnostics();
    stats.received(410, 100, 410, 141, 3);
    expect(stats.banner, contains('1230 × 300'));
    stats.home.event('SDK creative loaded');
    stats.home.event('layout: CTA too wide');
    stats.category.event('SDK load failed (code 1)');
    stats.category.event('SDK no fill');
    expect(stats.category.noFill, 1);
    expect(stats.home.received, 1);
    expect(stats.home.rejected, 1);
    expect(stats.home.impressions, 0);
    expect(stats.category.errors, 1);
    expect(stats.category.rejected, 0);
  });
  test('carousel balances confirmed impressions and supports both extremes',
      () {
    final config = {'houseShare': 30};
    final ads = AdConfig.preview({'config': config});
    addTearDown(ads.dispose);
    for (var i = 0; i < 10; i++) {
      final network = ads.wantsNetwork;
      expect(ads.wantsNetwork, network);
      if (network) {
        ads.networkViews++;
      } else {
        ads.houseViews++;
      }
    }
    expect(ads.houseViews, 3);
    expect(ads.networkViews, 7);
    config['houseShare'] = 100;
    expect(ads.wantsNetwork, isFalse);
    config['houseShare'] = 0;
    expect(ads.wantsNetwork, isTrue);
  });
  test('platform, test build, server kill and percentage gates', () {
    final settings = <String, dynamic>{
      'minBuild': 3,
      'test': true,
      'external': true,
      'yandex': true,
      'ios': {'enabled': true},
      'android': {'enabled': false}
    };
    String? select(TargetPlatform os,
            {bool demo = true,
            bool verified = false,
            int build = 3,
            int cohort = 1}) =>
        AdConfig.selectUnit(settings,
            slot: 'home',
            os: os,
            build: build,
            cohort: cohort,
            demo: demo,
            verified: verified);
    const ios = TargetPlatform.iOS, android = TargetPlatform.android;
    expect(select(ios), 'demo-native-content-yandex');
    expect(select(ios, build: 2), isNull);
    expect(select(ios, demo: false), isNull);
    expect(select(android), isNull);
    settings['android'] = {'enabled': true};
    settings['ios'] = {'enabled': false};
    expect(select(android), isNotNull);
    expect(select(ios), isNull);
    settings['external'] = false;
    expect(select(android), isNull);
    settings['external'] = true;
    settings['test'] = false;
    settings['rollout'] = 2;
    expect(select(android, verified: true), isNull);
    settings['android'] = {'enabled': true, 'home': 'invalid'};
    expect(select(android, verified: true), isNull);
    settings['android'] = {'enabled': true, 'home': 'R-M-123-1'};
    expect(select(android), isNull);
    expect(select(android, verified: true, cohort: 2), isNull);
    expect(select(android, verified: true), isNotNull);
    settings.clear();
    expect(select(android), isNull);
  });
  test('all six real units are remote-configured, never served by demo', () {
    final settings = <String, dynamic>{
      'external': true,
      'yandex': true,
      'test': false,
      'minBuild': 39,
      'rollout': 1,
      'ios': {
        'enabled': true,
        'carousel': 'R-M-20650548-1',
        'home': 'R-M-20650548-3',
        'category': 'R-M-20650548-5',
      },
      'android': {
        'enabled': true,
        'carousel': 'R-M-20660376-1',
        'home': 'R-M-20660376-2',
        'category': 'R-M-20660376-4',
      },
    };
    for (final (os, key) in [
      (TargetPlatform.iOS, 'ios'),
      (TargetPlatform.android, 'android'),
    ]) {
      for (final slot in ['carousel', 'home', 'category']) {
        String? unit({bool verified = true, int build = 39, int cohort = 0}) =>
            AdConfig.selectUnit(settings,
                slot: slot,
                os: os,
                build: build,
                cohort: cohort,
                demo: !verified,
                verified: verified);
        expect(unit(), (settings[key] as Map)[slot]);
        expect(unit(verified: false), isNull);
        expect(unit(build: 38), isNull);
        expect(unit(cohort: 1), isNull);
        settings['external'] = false;
        expect(unit(), isNull);
        settings['external'] = true;
        settings['test'] = true;
        expect(unit(), isNull);
        settings['test'] = false;
      }
    }
  });

  test('native staging ends once the view mounts or the ticket is released',
      () {
    final mounted = NativeTicket();
    expect(mounted.awaitingMount, isTrue);
    expect(mounted.markMounted(), isTrue);
    expect(mounted.awaitingMount, isFalse);
    expect(mounted.markMounted(), isFalse);
    final skipped = NativeTicket()..release();
    expect(skipped.awaitingMount, isFalse);
    expect(skipped.markMounted(), isFalse);
  });
  test('no config, disabled house, video fallback and bounded requests', () {
    final raw = <String, dynamic>{};
    final ads = AdConfig.preview(raw);
    addTearDown(ads.dispose);
    expect(ads.top, isTrue);
    expect(ads.source('a'), 'house');
    expect(ads.unit('home'), isNull);
    raw['config'] = {'house': false, 'requests': 1};
    expect(ads.top, isFalse);
    expect(ads.source('a'), 'off');
    expect(ads.reserve(), isTrue);
    expect(ads.reserve(), isFalse);
    raw['config'] = {
      'slides': ['video', 'house', 'off'],
      'video': true
    };
    raw['slides'] = [
      {'id': 'a', 'url': 'http://example.org/clip.mp4'}
    ];
    expect(ads.video('a'), isNull);
  });
  testWidgets(
      'one impression per visible second, inactive tab interrupts dwell',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final detector = VisibilityDetectorController.instance;
    final interval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = interval);
    int seen = 0;
    Widget view(bool active) => MaterialApp(
        home: VisibleImpression(
            active: active,
            onSeen: () => seen++,
            child: const ColoredBox(
                color: Colors.blue, child: SizedBox.expand())));
    await tester.pumpWidget(view(true));
    await tester.pump();
    detector.notifyNow();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpWidget(view(false));
    await tester.pump(const Duration(seconds: 2));
    expect(seen, 0);
    await tester.pumpWidget(view(true));
    await tester.pump();
    detector.notifyNow();
    await tester.pump(const Duration(seconds: 1));
    expect(seen, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(seen, 1);
  });

  testWidgets('a native remount invalidates only its owning insertion once',
      (tester) async {
    final ticket = NativeTicket();
    final other = NativeTicket();
    var invalidated = 0;
    var otherInvalidated = 0;
    ticket.onUnavailable(() => invalidated++);
    other.onUnavailable(() => otherInvalidated++);
    Future<void> signal(String id) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        NativeTicket.channel.name,
        const StandardMethodCodec()
            .encodeMethodCall(MethodCall('nativeUnavailable', id)),
        null,
      );
    }

    await tester.runAsync(() async {
      await signal('unknown');
      await signal(ticket.id);
      await signal(ticket.id);
      other.release();
      await signal(other.id);
    });
    expect(invalidated, 1);
    expect(otherInvalidated, 0);
    ticket.release();
  });

  testWidgets('exhausted network budget shows house fallback without SDK',
      (tester) async {
    final config = AdConfig.preview({
      'config': {'requests': 1}
    });
    addTearDown(config.dispose);
    expect(config.reserve(), isTrue);
    await tester.pumpWidget(MaterialApp(
        home: YandexBanner(
            unit: 'demo-banner-yandex',
            width: 300,
            height: 100,
            fallback: const Text('ATTA'),
            config: config)));
    expect(find.text('ATTA'), findsOneWidget);
    config.events.add('test', 'shows');
    expect(config.events.queue, isEmpty);
  });

  testWidgets('quick scroll, app pause and disposal cancel pending house video',
      (tester) async {
    final detector = VisibilityDetectorController.instance;
    final interval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = interval);
    final events = <String>[];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final view = MaterialApp(
        home: HouseVideo('https://example.invalid/a.mp4',
            loop: false, event: events.add));
    await tester.pumpWidget(view);
    await tester.pump();
    detector.notifyNow();
    await tester.pump(const Duration(milliseconds: 300));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 2));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
    expect(events, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
