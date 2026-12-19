import 'package:atta/src/features/admin/performance_screen.dart';
import 'dart:developer';
import 'dart:ui' show FrameTiming;
import 'package:atta/src/performance/feed_performance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('budget uses the slower pipeline stage and display rate', () {
    final frames = FrameStats();
    expect(frames.add(8000, 8000, 120, 0), isFalse);
    expect(frames.add(9000, 2000, 120, 8333), isTrue);
    expect(frames.add(9000, 2000, 60, 16667), isFalse);
    expect(frames.add(5000, 35000, 60, 500000), isTrue);
    expect(frames.percentile(.99), 35);
    expect(frames.intervals, 2);
    expect(frames.slow, 2);
  });
  testWidgets(
      'only admin feed routes contribute and settings freeze the report',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final p = FeedPerformance();
    final key = GlobalKey<NavigatorState>();
    Widget screen(FeedPage page) => Builder(builder: (context) {
          p.screen(context, page);
          return const SizedBox();
        });
    await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        navigatorObservers: [p],
        home: screen(FeedPage.home)));
    expect(p.active, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    p.admin('admin');
    expect(p.page, FeedPage.home);
    p.event('feed-event');
    final homeTime = Timeline.now;
    FrameTiming frame(int t) => FrameTiming(
        vsyncStart: t,
        buildStart: t,
        buildFinish: t + 3000,
        rasterStart: t + 3000,
        rasterFinish: t + 5000,
        rasterFinishWallTime: 0);
    key.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => screen(FeedPage.detail)));
    await tester.pumpAndSettle();
    expect(p.page, FeedPage.detail);
    key.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(p.active, isFalse);
    // The engine delivers batches after navigation. Classify by timestamp.
    tester.binding.platformDispatcher
        .onReportTimings!([frame(homeTime), frame(Timeline.now)]);
    expect(p.sections['Главная'], contains('кадров 1'));
    expect(p.sections['Объявление'], 'Нет кадров');
    final snapshot = p.report;
    p.event('hidden');
    expect(p.report, snapshot);
    p.control(pause: true);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(p.active, isFalse);
    p.control(pause: false);
    expect(p.page, FeedPage.detail);
    p.control(pause: false, reset: true);
    expect(p.report, isNot(contains('feed-event')));
    p.admin(null);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('dashboard holds a snapshot and offers pause, resume and reset',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    performance.admin('local-admin');
    await tester.pumpWidget(const MaterialApp(home: PerformanceScreen()));
    expect(find.text('Скопировать отчёт'), findsOneWidget);
    await tester.tap(find.text('Остановить'));
    await tester.pump();
    expect(performance.paused, isTrue);
    await tester.tap(find.text('Продолжить'));
    await tester.pump();
    expect(performance.paused, isFalse);
    await tester.tap(find.text('Новый замер'));
    await tester.pump();
    expect(performance.active, isFalse);
    expect(tester.takeException(), isNull);
    performance.admin(null);
  });
}
