import 'dart:collection';

/// THE NEWEST [room] OF WHAT IS ADDED, the oldest first: a record of the last
/// few, which lets its oldest go as one more is added past its room — the
/// debug window's records, a text field's steps back, a screen's lays.
///
/// 🚨THE OLDEST IS WRITTEN OVER, AND NOTHING IS MOVED (card a-strokes-steps-
/// are-made-off-the-screens-thread, 2026-12-29). ↩️They were lists cut at
/// their front, which moves every value down one: a write into a `List<T>`
/// asks each value whether it is a `T`, and of a RECORD that is a walk over
/// what its fields are. 🔬Compiled, main PC, one more kept past 240: 1 µs
/// of numbers, 99 of flat records, 319 of the ones a screen's frames are kept
/// in — and a step of a stroke kept one of each, 0.3 ms of the thread that
/// draws the line, whether or not anyone ever read them.
///
/// The one place a bounded record is cut (card
/// push-every-hot-path-to-the-gpus-limit, 12-03): twelve records each cut
/// itself so, a line or two apiece.
final class TheNewest<T extends Object> extends ListBase<T> {
  TheNewest(this.room) : assert(room > 0, 'a record of nothing');

  /// How many are kept.
  final int room;

  /// Where they are kept, the oldest at [_oldest] and on around the end —
  /// made as the first is added.
  late final List<T?> _ring = List<T?>.filled(room, null);
  int _oldest = 0;
  int _length = 0;

  @override
  int get length => _length;

  /// The newest are let go of, down to [to] — how a list is cleared, and its
  /// last taken: none is added so.
  @override
  set length(int to) {
    RangeError.checkValueInInterval(to, 0, _length, 'length');
    while (_length > to) {
      _length -= 1;
      _ring[_at(_length)] = null;
    }
  }

  int _at(int index) => (_oldest + index) % room;

  @override
  void add(T element) {
    if (_length == room) {
      _ring[_oldest] = element;
      _oldest = _at(1);
      return;
    }
    _ring[_at(_length)] = element;
    _length += 1;
  }

  /// Each in its turn. ↩️[ListBase]'s own holds that every one added makes
  /// the list one longer, and here one past the room does not.
  @override
  void addAll(Iterable<T> iterable) => iterable.forEach(add);

  @override
  T operator [](int index) =>
      _ring[_at(RangeError.checkValidIndex(index, this))]!;

  @override
  void operator []=(int index, T value) =>
      _ring[_at(RangeError.checkValidIndex(index, this))] = value;
}
