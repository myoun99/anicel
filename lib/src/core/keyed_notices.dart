import 'package:flutter/foundation.dart' show Listenable, VoidCallback;

/// Listeners held by what they show: a painter that shows a [K] hears the
/// changes that name it ([notice]), never another's — each key's listeners
/// come as its painters are attached and go as they are detached, so a key
/// nothing shows is not held.
///
/// 🚨Written once (conte-one-eye-repaints-every-track, 2026-11-08). It was
/// written out by hand twice — the timeline tiles' landings by row (I-22 ③)
/// and the rows' cel answers by row (one-cel-turning-white-repaints-every-
/// row) — and the panel pictures' landings by cut were the third.
final class KeyedNotices<K extends Object> {
  KeyedNotices({void Function(K key)? unheard}) : _unheard = unheard;

  final Map<K, List<VoidCallback>> _listeners = {};

  /// Who listens for many keys at once ([ofAll]), each by the many it
  /// listens for.
  final List<({_HeardOfAll<K> side, VoidCallback listener})> _ofMany = [];

  /// Told when the last listener of a key goes — what the owner kept for a
  /// key only while something shows it goes with it.
  final void Function(K key)? _unheard;

  /// What a painter showing [key] listens to.
  Listenable of(K key) => _Heard(this, key);

  /// What a painter showing every one of [keys] listens to: ONE listening,
  /// however many they are — whether a key told is among them is asked as it
  /// is told.
  ///
  /// 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28): the
  /// painter of a film's row shows a key a cut, and a drag builds it anew at
  /// every step. ↩️It took up and let go a listening for each cut — 1.5 of
  /// the 15 ms a step took at 1500 cuts (the Surface, profile).
  ///
  /// ⚠️[keys] are read as they are told, so they are to be the same then.
  Listenable ofAll(Iterable<K> keys) => _HeardOfAll(this, keys);

  /// Whether something shows [key] now.
  bool isHeard(K key) =>
      _listeners.containsKey(key) ||
      _ofMany.any((heard) => heard.side._keys.contains(key));

  /// Tells whatever shows any of [keys] — each listener once, though it
  /// shows several of them.
  void notice(Iterable<K> keys) {
    final told = keys.toSet();
    _tell({
      for (final key in told) ...?_listeners[key],
      for (final (:side, :listener) in _ofMany)
        if (side._keys.any(told.contains)) listener,
    });
  }

  /// Tells whatever shows anything.
  void noticeAll() => _tell({
    for (final listeners in _listeners.values) ...listeners,
    for (final (side: _, :listener) in _ofMany) listener,
  });

  /// Forgets every listener.
  void clear() {
    _listeners.clear();
    _ofMany.clear();
  }

  /// Says of [key] that its last listener went, if it did.
  void _left(K key) {
    if (!isHeard(key)) {
      _unheard?.call(key);
    }
  }

  /// [listeners] are a copy: a listener may come or go while the others are
  /// told.
  static void _tell(Set<VoidCallback> listeners) {
    for (final listener in listeners) {
      listener();
    }
  }
}

/// A key's side of a [KeyedNotices].
final class _Heard<K extends Object> implements Listenable {
  const _Heard(this._notices, this._key);

  final KeyedNotices<K> _notices;
  final K _key;

  @override
  void addListener(VoidCallback listener) => _notices._listeners
      .putIfAbsent(_key, () => <VoidCallback>[])
      .add(listener);

  @override
  void removeListener(VoidCallback listener) {
    final listeners = _notices._listeners[_key];
    if (listeners == null) {
      return;
    }
    listeners.remove(listener);
    if (listeners.isEmpty) {
      _notices._listeners.remove(_key);
      _notices._left(_key);
    }
  }
}

/// Many keys' side of a [KeyedNotices] ([KeyedNotices.ofAll]).
final class _HeardOfAll<K extends Object> implements Listenable {
  const _HeardOfAll(this._notices, this._keys);

  final KeyedNotices<K> _notices;
  final Iterable<K> _keys;

  @override
  void addListener(VoidCallback listener) =>
      _notices._ofMany.add((side: this, listener: listener));

  @override
  void removeListener(VoidCallback listener) {
    final at = _notices._ofMany.indexWhere(
      (heard) => identical(heard.side, this) && heard.listener == listener,
    );
    if (at < 0) {
      return;
    }
    _notices._ofMany.removeAt(at);
    if (_notices._unheard != null) {
      _keys.forEach(_notices._left);
    }
  }
}
