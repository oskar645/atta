/// Indices refer to the unmodified, accumulated listing response. An insertion
/// before i never consumes i. Pinned indices cannot move even by one cell.
List<int> adPositions({
  required int count,
  required bool Function(int) protected,
  int interval = 5,
  int firstSafe = 0,
  int lastPinned = -1,
  int previous = -1,
  int limit = 1,
}) {
  if (interval < 5 || interval > 50 || limit < 1) return const [];
  final result = <int>[];
  var due = previous < 0 ? interval - 1 : previous + interval - 1;
  while (due < count && result.length < limit) {
    if (due < firstSafe || due <= lastPinned) {
      due += interval;
      continue;
    }
    if (protected(due)) {
      due++;
      continue;
    }
    result.add(due);
    due += interval - 1;
  }
  return result;
}
