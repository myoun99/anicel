/// [kept] with [key] holding [value], every other key as it was — and [key]
/// written down not at all where [value] is null: a SPARSE map, which
/// writes down only what differs from what a missing key reads as, so that
/// answer has one spelling (none).
///
/// The one writer of such a map. A caller whose missing key reads as a
/// value of its own (a kind's default prefix, a tile's fresh state) hands
/// null for that value. ↩️Four wrote this walk out by hand — the export
/// naming's prefixes, a per-tile map, and a block's dots and markers — and
/// the first two carried a ⛔SECOND comment saying the third would make
/// them one writer (I-190-Q8 · I-186, 2026-12-05).
Map<K, V> sparseMapWith<K, V>(
  Map<K, V> kept,
  K key,
  V? value,
) => {
  for (final MapEntry(key: other, value: held) in kept.entries)
    if (other != key) other: held,
  key: ?value,
};
