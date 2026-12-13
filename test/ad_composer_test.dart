import 'package:atta/src/advertising/feed_composer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<int> slots(int n,
          {Set<int> paid = const {},
          int pinned = -1,
          int first = 0,
          int previous = -1}) =>
      adPositions(
          count: n,
          protected: paid.contains,
          lastPinned: pinned,
          firstSafe: first,
          previous: previous,
          limit: 10);
  test('fifth cell is inserted, never replaces a listing', () {
    expect(slots(4), isEmpty);
    expect(slots(5), [4]);
    expect(slots(15), [4, 8, 12]);
  });
  test('VIP, bump, runs and exhaustion', () {
    expect(slots(10, paid: {4}), [5, 9]);
    expect(slots(12, paid: {4, 5, 6}), [7, 11]);
    expect(slots(6, paid: {4, 5}), isEmpty);
    expect(slots(13, pinned: 8), [12]);
  });
  test('append with a continuous counter, fresh context on reset', () {
    final before = slots(15);
    expect(
        [...before, ...slots(30, first: 15, previous: before.last)], slots(30));
    expect(slots(5), [4]);
    expect(slots(10, first: 6), [9]);
  });
  test('invalid intervals are suppressed', () {
    for (final interval in [0, 1, 4, 51]) {
      expect(
          adPositions(count: 100, protected: (_) => false, interval: interval),
          isEmpty);
    }
  });
}
