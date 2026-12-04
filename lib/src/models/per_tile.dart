import 'package:flutter/foundation.dart';

import '../core/frozen_collections.dart';

/// A value each TILE of the tool rail keeps for itself, by [K] — the tile's
/// key — and [fresh] for a tile that has kept none.
///
/// 🗣️I-190-Q8 (유저 2026-12-04): 「타일(서브도구)마다 전부 따로 — 클립
/// 스튜디오식」 — the rectangle selection and the lasso selection, the
/// rectangle cut and the lasso cut, each of the shape tool's tiles, keep
/// their own settings. ↩️The settings were the TOOL's, one set for every
/// tile under its rail button (유저 08-13 「채우기 툴 하나로 공유」 for the
/// bucket and the shape fill).
///
/// Generic in its key because the key is the rail's tile, which this layer
/// cannot name: the tool and the shape it drags.
@immutable
class PerTile<K, T> {
  const PerTile(this.fresh) : _kept = const {};

  const PerTile._(this.fresh, this._kept);

  /// What a tile that has kept nothing holds.
  final T fresh;

  /// What the tiles kept — none that hold [fresh].
  final Map<K, T> _kept;

  /// What [tile] holds.
  T of(K tile) => _kept[tile] ?? fresh;

  /// [tile] holding [value], every other tile as it was.
  ///
  /// ⛔SECOND (I-190-Q8, 2026-12-04): `ExportCelNaming.withPrefix` writes
  /// its map the same way — only what differs from the default, so the
  /// default has one spelling. Two maps, each with its own default (one
  /// value for every tile here, each kind's own there) — the third such
  /// map is the one that makes them one writer.
  PerTile<K, T> withTile(K tile, T value) => PerTile._(
    fresh,
    frozenMap({
      for (final entry in _kept.entries)
        if (entry.key != tile) entry.key: entry.value,
      if (value != fresh) tile: value,
    }),
  );

  /// What the tiles kept, each that holds other than [fresh] — what is
  /// written down of them.
  Map<K, T> get kept => _kept;

  /// [kept] laid over the tiles, each as it says.
  PerTile<K, T> keeping(Map<K, T> kept) {
    var next = this;
    for (final entry in kept.entries) {
      next = next.withTile(entry.key, entry.value);
    }
    return next;
  }

  @override
  bool operator ==(Object other) =>
      other is PerTile<K, T> &&
      other.fresh == fresh &&
      mapEquals(other._kept, _kept);

  @override
  int get hashCode => Object.hash(
    fresh,
    Object.hashAllUnordered([
      for (final entry in _kept.entries) Object.hash(entry.key, entry.value),
    ]),
  );
}
