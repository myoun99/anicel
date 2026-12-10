import '../core/frozen_collections.dart';

/// What a block holds by the cell — [cells], each by its offset from the
/// block's head — on a block [length] long: ascending, the ones before
/// [firstCell] or past the end gone. What every holder of cells keeps of
/// them when its length is written: a drawing block's dots and markers
/// (`TimelineExposure`), a stored span's markers (`InstructionEvent`).
///
/// ↩️It was the drawing block's own; the transition row's spans hold
/// markers too (I-186-Q2 「블록이 있는 모든 행」), by this same keeping.
Map<int, T> cellsOnBlock<T>(
  Map<int, T> cells,
  int length, {
  required int firstCell,
}) {
  if (cells.isEmpty) {
    return const {};
  }
  final kept = [
    for (final offset in cells.keys)
      if (offset >= firstCell && offset < length) offset,
  ]..sort();
  return frozenMapOrSame(cells, {
    for (final offset in kept) offset: cells[offset] as T,
  });
}

/// [cells] as they stand on a block that starts [cut] cells into it: each
/// moved back [cut], and the ones that land before [firstCell] gone. A
/// negative [cut] is a head that grew.
///
/// THE one shift for every block that loses its head: the tail a band's X
/// leaves and the back half of a split, a repeat's part a wall cuts into,
/// a length re-laid with its cells kept to its end. ↩️Each of the three
/// spelled it (I-130 found them carrying the mark).
Map<int, T> cellsPastCut<T>(
  Map<int, T> cells,
  int cut, {
  required int firstCell,
}) => {
  for (final MapEntry(key: offset, value: held) in cells.entries)
    if (offset - cut >= firstCell) offset - cut: held,
};
