import 'package:atta/src/advertising/feed_composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('preview keeps mounted cards but limits staged ads', () {
    bool full(int retained, int waiting) => nativeCacheAtCapacity(
        retained: retained, awaitingMount: waiting, maxRetained: 10);
    expect(full(4, 0), isFalse);
    expect(full(9, 2), isTrue);
    expect(full(10, 0), isTrue);
  });

  List<int> slots(int n,
          {Set<int> paid = const {},
          Set<int> attempted = const {},
          int inserted = 0,
          int first = 0,
          int previous = -1}) =>
      adPositions(
          count: n,
          protected: paid.contains,
          attempted: attempted,
          inserted: inserted,
          firstSafe: first,
          previous: previous,
          limit: 30);

  test('every fifth displayed cell including ads, with an ordinary neighbour',
      () {
    expect(slots(4), isEmpty);
    expect(slots(5), [4]);
    final anchors = slots(16);
    expect(anchors, [4, 8, 12]);
    expect([for (var i = 0; i < anchors.length; i++) anchors[i] + i + 1],
        [5, 10, 15]);
  });
  test('moves past promotions and resumes cadence after a missed request', () {
    expect(slots(16, paid: {4, 5, 12}), [6, 8, 13]);
    expect(slots(16, attempted: {4}), [9, 13]);
    expect(slots(16, paid: {4, 5, 6, 7, 8}), [9, 13]);
    expect(slots(5, paid: {4}), isEmpty);
  });
  test('pagination and eviction preserve cadence without re-requesting slots',
      () {
    final before = slots(16);
    final after = slots(40, previous: before.last, inserted: before.length);
    expect([...before, ...after], slots(40));
    expect(slots(19, previous: 4), [9, 13, 17]);
    expect(slots(19, first: 10), [14, 18]);
  });
  test('positions through 50 survive pair eviction at the VIP boundary', () {
    var previous = -1;
    for (var inserted = 0; inserted < 10; inserted++) {
      final index = slots(60, previous: previous, inserted: inserted).first;
      expect(index + inserted + 1, (inserted + 1) * 5);
      previous = index;
    }
  });
  test('long VIP runs shift the first ad without catch-up duplicates', () {
    expect(slots(20, paid: {4, 5, 6, 7, 8, 9, 10}), [11, 13, 17]);
    expect(slots(18, paid: {4, 5, 6, 7}), [8, 13, 17]);
    expect(slots(15, paid: {4}), [5, 8, 12]);
  });
  test('first visible opportunity is allowed at rest, not during scrolling',
      () {
    for (final first in [true, false]) {
      for (final start in [true, false]) {
        expect(
            canInsertNative(
                top: 640, bottom: 850, atStart: start, first: first),
            first && start);
        expect(
            canInsertNative(
                top: 900, bottom: 850, atStart: start, first: first),
            isTrue);
      }
    }
  });
  test('two staged ads are capacity even when only two tickets are retained',
      () {
    expect(nativeCacheAtCapacity(retained: 2, awaitingMount: 2), isTrue);
    expect(nativeCacheAtCapacity(retained: 2, awaitingMount: 1), isFalse);
    expect(nativeCacheAtCapacity(retained: 3, awaitingMount: 0), isFalse);
    expect(nativeCacheAtCapacity(retained: 4, awaitingMount: 0), isTrue);
  });
  test('invalid intervals are suppressed', () {
    for (final interval in [0, 1, 4, 51]) {
      expect(
          adPositions(count: 100, protected: (_) => false, interval: interval),
          isEmpty);
    }
  });
  testWidgets('evicting a complete row preserves the visible scroll anchor',
      (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget feed(bool evicted, AdGridOffset? offset) => MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              AdGridScrollCorrection(offset: offset),
              SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2, mainAxisExtent: 100),
                delegate: SliverChildBuilderDelegate(
                    (context, index) =>
                        Text('item ${index + (evicted ? 2 : 0)}'),
                    childCount: evicted ? 38 : 40),
              ),
            ],
          ),
        );
    await tester.pumpWidget(feed(false, null));
    controller.jumpTo(500);
    await tester.pump();
    final offsetBefore = tester.getTopLeft(find.text('item 12')).dy;
    final correction = AdGridOffset(-100);
    await tester.pumpWidget(feed(true, correction));
    expect(controller.offset, 400);
    expect(tester.getTopLeft(find.text('item 12')).dy, offsetBefore);
    await tester.pumpWidget(feed(true, correction));
    expect(controller.offset, 400);
  });
}
