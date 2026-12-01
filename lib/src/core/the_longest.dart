/// THE [kept] LONGEST OF WHAT IT IS TOLD, the longest first: what an
/// instrument keeps of the frames since it was last forgotten, where the
/// newest few say nothing of one that stalled a while back.
///
/// 🗣️관제 2026-12-01 (card the-first-stroke-on-a-cel-just-moved-to-stalls-
/// a-fifth-of-a-second): 「릴리스 · 창 없이 가를 숫자」 — a stall that comes
/// only with the debug window shut is read once it is over, the window
/// opened after: by then the newest frames kept are none of it.
final class TheLongest<T> {
  TheLongest(this.kept);

  /// How many are kept.
  final int kept;

  final List<({int micros, T what})> _longest = [];

  /// The longest told since [forget], the longest first.
  List<({int micros, T what})> get all => List.unmodifiable(_longest);

  /// One of [micros] is told: kept where it is among the [kept] longest,
  /// and [what] it was asked only then — what costs to read is read of
  /// the few kept. One as long as a kept one stands behind it.
  void tell(int micros, T Function() what) {
    if (_longest.length == kept && micros <= _longest.last.micros) {
      return;
    }
    var at = _longest.length;
    while (at > 0 && _longest[at - 1].micros < micros) {
      at -= 1;
    }
    _longest.insert(at, (micros: micros, what: what()));
    if (_longest.length > kept) {
      _longest.removeLast();
    }
  }

  /// None told yet.
  void forget() => _longest.clear();
}
