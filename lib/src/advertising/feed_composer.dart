import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Zero-based listing anchors. Count inserted ads in the display cadence.
/// A missed opportunity consumes a target, but never a display cell.
List<int> adPositions({
  required int count,
  required bool Function(int) protected,
  int interval = 5,
  int firstSafe = 0,
  int inserted = 0,
  int previous = -1,
  int limit = 1,
  Set<int> attempted = const {},
}) {
  if (interval < 5 || interval > 50 || limit < 1) return const [];
  final result = <int>[];
  final lower = firstSafe > previous + 1 ? firstSafe : previous + 1;
  var position = ((lower + inserted) ~/ interval + 1) * interval;
  for (; result.length < limit; position += interval) {
    var anchor = position - 1 - inserted - result.length;
    if (anchor >= count) break;
    if (attempted.contains(anchor)) continue;
    while (anchor < count && protected(anchor)) {
      anchor++;
    }
    if (anchor >= count) break;
    if (attempted.contains(anchor)) {
      position = ((anchor + inserted + result.length) ~/ interval) * interval;
      continue;
    }
    result.add(anchor);
    // A long run of promotions may span multiple targets. Never catch up
    // by placing multiple ads at the first available anchor.
    final displayed = anchor + inserted + result.length;
    position = ((displayed + 1) ~/ interval) * interval;
  }
  return result;
}

/// At rest at the beginning there are no earlier rows to displace.
/// While scrolling, never move a listing currently under the user's finger.
bool canInsertNative(
        {required double top,
        required double bottom,
        required bool atStart,
        required bool first}) =>
    top >= bottom || (atStart && first && top >= 0);

/// The SDK can hold only two decoded ads waiting for a platform view,
/// independently of the Flutter limit on retained cards.
bool nativeCacheAtCapacity({
  required int retained,
  required int awaitingMount,
  int maxRetained = 4,
}) =>
    retained >= maxRetained || awaitingMount >= 2;

/// Removing exactly two cells above the viewport removes one complete row.
/// Correct the viewport during layout, not after painting or via jumpTo().
class AdGridOffset {
  AdGridOffset(this._delta);
  double _delta;
  double take() {
    final delta = _delta;
    _delta = 0;
    return delta;
  }
}

class AdGridScrollCorrection extends LeafRenderObjectWidget {
  const AdGridScrollCorrection({required this.offset, super.key});
  final AdGridOffset? offset;

  @override
  RenderSliver createRenderObject(BuildContext context) =>
      _RenderAdGridCorrection(offset);

  @override
  void updateRenderObject(
      BuildContext context, covariant RenderSliver renderObject) {
    (renderObject as _RenderAdGridCorrection).offset = offset;
  }
}

class _RenderAdGridCorrection extends RenderSliver {
  _RenderAdGridCorrection(this._offset);
  AdGridOffset? _offset;

  set offset(AdGridOffset? value) {
    if (identical(value, _offset)) return;
    _offset = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final delta = _offset?.take() ?? 0;
    geometry = delta != 0
        ? SliverGeometry(scrollOffsetCorrection: delta)
        : SliverGeometry.zero;
  }
}
