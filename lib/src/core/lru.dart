import 'dart:collection';

/// THE ORDER A BOUNDED CACHE LETS GO BY: what was used longest ago goes
/// first, never what was used last, until what it holds is within its
/// limit.
///
/// 🚨ONE SPELLING (card every-bounded-cache-is-one-lru, 2026-10-16). Stores
/// wrote it out by hand — a map kept in use order, taken out and put back
/// on every use, and a loop letting go of its first key past a bound —
/// some counting entries, some bytes. Same algorithm, so copies by
/// connascence (CLAUDE.md absolute command 1), whatever each one called it.
///
/// What each store still says for itself: what an entry costs ([costOf] —
/// one each when it counts entries), how much it may hold ([limit], asked
/// every time it fits — budgets move with the memory tab's allowance and
/// with a memory warning — and for a store bounded both ways how many too,
/// [entryCap]), what it is still reading ([inUse]), and what letting go of
/// an entry does besides forgetting it ([letGo] — a value owning a native
/// handle disposes it).
///
/// 🧮A STORE BOUNDED BY HOW MANY STILL SAYS WHAT IT WEIGHS (card
/// census-misses-bake-once-images, 2026-10-17): its [entryCap] bounds it,
/// with no [limit], and [held] is what [costOf] counts — the memory census
/// reads the baked words' and the timeline tiles' pictures by the same
/// [held] it reads the byte-bounded stores' by.
///
/// ⛔Not a memo: a value that owns nothing and is cheap to build again goes
/// in `BoundedMemo`, which starts over rather than reshuffle on every hit.
/// ⛔Not a cache a playhead reads, where what it wants latest goes first
/// (`letGoWantedLatest`). ⛔Nor one that pays once for a value several keys
/// share, or that must wait before it lets go — the brush frame store's
/// movie pictures and its cooling (🗣️저장, 2026-10-16): [costOf] is read
/// when an entry comes and when it goes, and [letGo] runs at once.
///
/// 🔬A USE MOVES ITS ENTRY IN PLACE (F-658, 2026-12-09 — Surface Pro 11, the
/// user's OP, the conte zoomed a notch at a time, profile). The entries
/// stand in use order on a chain of their own, beside the map that finds
/// them: a hit is one lookup and a few links changed. ↩️The map kept the
/// order itself, and a use took its entry out and put it back — its key
/// asked twice, and the map grown by a slot each time till it rehashed.
/// Once the glyph cache stopped hashing its styles whole, that was the
/// largest piece of a row's words left: 2.1% of the UI thread across a
/// step, the taking out 0.8% and the putting back 0.9%.
final class Lru<K, V> {
  Lru({
    this.limit,
    int Function(V value)? costOf,
    this.entryCap,
    this.inUse,
    this.letGo,
    bool byIdentity = false,
  }) : assert(limit != null || entryCap != null, 'an Lru with no bound'),
       _costOf = costOf ?? _one,
       _entries = byIdentity
           ? LinkedHashMap<K, _Entry<K, V>>.identity()
           : LinkedHashMap<K, _Entry<K, V>>();

  /// How much it may hold — entries, or whatever [costOf] counts. Asked
  /// each time it fits, never kept. Null: [entryCap] alone.
  final int Function()? limit;

  /// How many entries it may hold whatever they cost — beside [limit] for
  /// a store bounded both ways (a few big copies and never more than a
  /// few), or alone for one whose [costOf] is told and not bounded. Asked
  /// each time it fits, as [limit] is. Null: [limit] alone.
  final int Function()? entryCap;

  /// Whether [K]'s entry is still being read: passed over as the newest
  /// is, and the next least recently used goes in its place — a picture a
  /// render is reading (a numbered run's pages). Null: none is.
  final bool Function(K key)? inUse;

  /// What letting go of an entry does besides forgetting it. Never called
  /// for one [take]n, replaced by [keep] or [clear]ed: those stay the
  /// caller's.
  final void Function(K key, V value)? letGo;

  final int Function(V value) _costOf;

  /// Each entry by its key — what finds it, in no order that matters.
  final LinkedHashMap<K, _Entry<K, V>> _entries;

  /// The ends of the use order: the least recently used, and the most.
  _Entry<K, V>? _oldest;
  _Entry<K, V>? _newest;

  int _held = 0;

  static int _one(Object? _) => 1;

  /// What the entries cost together.
  int get held => _held;

  int get length => _entries.length;

  bool get isEmpty => _entries.isEmpty;

  bool get isNotEmpty => _entries.isNotEmpty;

  bool containsKey(K key) => _entries.containsKey(key);

  /// [key]'s value as it stands — NOT a use: it keeps its place.
  V? peek(K key) => _entries[key]?.value;

  /// [key]'s value, made the most recently used; null when there is none.
  /// ⚠️A store that keeps nulls asks [containsKey] first.
  V? use(K key) {
    final entry = _entries[key];
    if (entry == null) {
      return null;
    }
    if (!identical(entry, _newest)) {
      _unchain(entry);
      _chainAsNewest(entry);
    }
    return entry.value;
  }

  /// [key]'s value made the most recently used — or, with none, the one
  /// [build] builds, kept as it: what `BoundedMemo.resolve` is to a memo.
  /// ⚠️As [use]: a store that keeps nulls builds them again.
  ///
  /// 🔬INLINED, SO A HIT MAKES NO CLOSURE (2026-10-17 — AOT on the Surface
  /// Pro 11, the tip masks' key run, 30 rotated rounds). A caller's [build]
  /// holds what a miss needs — seven values for a tip mask — and a call
  /// made it on every dab, hit or not: 1.156 of the landed use-then-keep
  /// with every mask kept, 1.032 letting go all along. Inlined, it is made
  /// only where a miss calls it: 1.016 and 1.000.
  @pragma('vm:prefer-inline')
  V resolve(K key, V Function() build) {
    final held = use(key);
    if (held != null) {
      return held;
    }
    final built = build();
    keep(key, built);
    return built;
  }

  /// Keeps [value] for [key] as the most recently used, then lets go of
  /// what no longer fits. The value it replaced comes back NOT let go — a
  /// result re-blended into its old buffer still needs that buffer.
  V? keep(K key, V value) {
    final replaced = take(key);
    final entry = _Entry<K, V>(key, value);
    _entries[key] = entry;
    _chainAsNewest(entry);
    _held += _costOf(value);
    fit();
    return replaced;
  }

  /// Forgets [key]'s value without letting go of it — the caller has taken
  /// it over.
  V? take(K key) {
    final entry = _entries.remove(key);
    if (entry == null) {
      return null;
    }
    _unchain(entry);
    _held -= _costOf(entry.value);
    return entry.value;
  }

  /// Lets go of the least recently used until what is held is within
  /// [limit] and [entryCap] — never the most recently used: it is what was
  /// just asked for, and what is about to be drawn; nor one still being
  /// read ([inUse]).
  void fit() {
    while (_overLimit()) {
      if (!_letGoOfTheOldest()) {
        return;
      }
    }
  }

  bool _overLimit() {
    final limit = this.limit;
    final cap = entryCap;
    return (limit != null && _held > limit()) ||
        (cap != null && _entries.length > cap());
  }

  /// Lets go of the least recently used entry that may go — false when
  /// none may: what is left is the newest and what is still being read.
  bool _letGoOfTheOldest() {
    final inUse = this.inUse;
    for (
      var entry = _oldest;
      entry != null && !identical(entry, _newest);
      entry = entry.newer
    ) {
      if (inUse == null || !inUse(entry.key)) {
        _entries.remove(entry.key);
        _unchain(entry);
        _held -= _costOf(entry.value);
        letGo?.call(entry.key, entry.value);
        return true;
      }
    }
    return false;
  }

  void _chainAsNewest(_Entry<K, V> entry) {
    final newest = _newest;
    entry.older = newest;
    if (newest == null) {
      _oldest = entry;
    } else {
      newest.newer = entry;
    }
    _newest = entry;
  }

  void _unchain(_Entry<K, V> entry) {
    final older = entry.older;
    final newer = entry.newer;
    if (older == null) {
      _oldest = newer;
    } else {
      older.newer = newer;
    }
    if (newer == null) {
      _newest = older;
    } else {
      newer.older = older;
    }
    entry
      ..older = null
      ..newer = null;
  }

  /// The entries in use order, least recently used first — taken as they
  /// stand, so what is done to the store while they are walked walks no
  /// chain it changes.
  List<_Entry<K, V>> get _inUseOrder => [
    for (var entry = _oldest; entry != null; entry = entry.newer) entry,
  ];

  /// Least recently used first.
  Iterable<K> get keys => [for (final entry in _inUseOrder) entry.key];

  /// Least recently used first.
  Iterable<V> get values => [for (final entry in _inUseOrder) entry.value];

  /// Least recently used first.
  Iterable<MapEntry<K, V>> get entries => [
    for (final entry in _inUseOrder) MapEntry(entry.key, entry.value),
  ];

  /// Forgets every entry and lets go of none — a teardown lets go of what
  /// it must by walking [values] first.
  void clear() {
    _entries.clear();
    _oldest = null;
    _newest = null;
    _held = 0;
  }
}

/// One entry of an [Lru], on its chain of use.
final class _Entry<K, V> {
  _Entry(this.key, this.value);

  final K key;
  final V value;
  _Entry<K, V>? older;
  _Entry<K, V>? newer;
}
