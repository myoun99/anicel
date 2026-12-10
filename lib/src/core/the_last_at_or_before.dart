/// Where [value] falls in [sorted], which ascends: the index of the last
/// element at or before it — 0 where every one is past it, as a frame
/// before the first page's head lies in the first page.
///
/// 🚨ONE SPELLING (F-658, 2026-12-09). The ruler found the page a frame
/// lies in with it (`timelinePageAt`, its first spelling), and the cells
/// painter found the stretch a frame paints as with `package:collection`'s
/// `lowerBound` — a key function and a compare closure called at every
/// halving: 1.4% of the UI thread across a step of the user's OP's conte
/// zoom on the Surface Pro 11, where each tile's substrate asks it of every
/// stretch it lays. Ints compared as ints.
int lastAtOrBefore(List<int> sorted, int value) {
  var first = 0;
  var last = sorted.length - 1;
  while (first < last) {
    final middle = (first + last + 1) ~/ 2;
    if (sorted[middle] <= value) {
      first = middle;
    } else {
      last = middle - 1;
    }
  }
  return first;
}
