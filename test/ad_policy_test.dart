import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:atta/src/advertising/ad_config.dart';
import 'package:atta/src/advertising/banner_slot.dart';
import 'package:atta/src/advertising/house_video.dart';
import 'package:atta/src/advertising/yandex_banner.dart';

void main() {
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
