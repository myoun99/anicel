/// A memo of values built from their keys that holds at most [held] of
/// them, and starts over — lets every value go — when one more would pass
/// that.
///
/// ONE memo for the three that carried it by hand (2026-10-15, I-57): a
/// brush tip's levels (`brushTipMaskWithCachedLevels`), the dab's evening
/// tables (`eveningTableFor`) and a ruler's writing (`TimelineRulerScale
/// .writtenAt`) each looked a key up in a map of their own, cleared the map
/// once it held its bound and built the value on a miss. The fourth, a
/// scale's sampling phase (`samplingPhaseFor`), let only its oldest go
/// (card every-bounded-cache-is-one-lru, 2026-10-16) — and under a pinch,
/// a new scale every frame, the other canvas's went as often either way.
///
/// ⛔Not an LRU: a miss costs one build — what the call paid before it was
/// memoised — so the bound only limits what a long run leaves behind, and a
/// recency shuffle on every hit was most of what the dab's share cost a
/// stroke (2026-10-01, `eveningTableFor`).
final class BoundedMemo<K, V extends Object> {
  BoundedMemo(this.held);

  /// The most values the memo holds.
  final int held;

  final Map<K, V> _built = <K, V>{};

  /// Whether a value for [key] is held — built, and not let go since.
  bool holds(K key) => _built.containsKey(key);

  /// The value for [key] — built by [build] the first time it is asked, and
  /// again only once the memo has started over.
  ///
  /// Inlined as `Lru.resolve` is, for the reason measured there: a caller's
  /// [build] holds what a miss needs, and made at every call it was paid on
  /// every hit too.
  @pragma('vm:prefer-inline')
  V resolve(K key, V Function() build) {
    final kept = _built[key];
    if (kept != null) {
      return kept;
    }
    if (_built.length >= held) {
      _built.clear();
    }
    return _built[key] = build();
  }
}

/// A [BoundedMemo] of its own for each source object, kept on the source's
/// identity — weakly, so it goes when the source does: what is made of one
/// source by what else it is made with, at most [held] of them a source.
///
/// ★ONE spelling for the three that wrote it out (2026-12-09, F-658): a
/// brush tip's levels and its smoothings (`brush_tip_mask.dart`) each kept
/// an `Expando` of memos and the same line over it, and a word's look
/// (`styleInked`, `timelineBlockWordStyle`) came to be the third.
///
/// ⛔Not `SignedMemo`, which keeps ONE value a source, the newest: a row's
/// numbers inked in two inks would make both again at every word.
final class BoundedMemoOn<K, V extends Object> {
  BoundedMemoOn(String name, this.held) : _of = Expando(name);

  /// The most values the memo holds for one source.
  final int held;

  final Expando<BoundedMemo<K, V>> _of;

  /// What [build] makes of [source] under [key] — built the first time it is
  /// asked, and again only once [source]'s memo has started over.
  @pragma('vm:prefer-inline')
  V resolve(Object source, K key, V Function() build) =>
      (_of[source] ??= BoundedMemo(held)).resolve(key, build);
}
