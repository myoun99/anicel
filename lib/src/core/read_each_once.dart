/// One read of a file: one object for each equal value it meets.
///
/// 🔬Card a-cut-holds-four-thousand-objects-on-the-dart-heap (2026-11-30).
/// A file names one drawing many times over — the drawing itself, each
/// block that shows it, the base drawing an attached row follows, its
/// cel's head — and every name read was an id of its own holding a string
/// of its own: 243,113 `FrameId`s for 73,910 drawings in a file of 400
/// cuts, and five ids more for each of its 50,173 cels. Read as ONE read,
/// the same file holds each id once.
///
/// ⛔Not a parameter handed down. A document's readers are `fromJson`
/// factories dozens deep, and one that forgot to hand it on would read ids
/// of its own with nothing to say so; a reader that asks [theOne] cannot
/// be outside the read it runs in.
final class OneRead {
  final Set<Object> _met = {};

  static OneRead? _underWay;

  /// What [read] answers, as part of this read: every value it asks
  /// [theOne] for is the one object this read holds for its equals —
  /// across every [reading] of it.
  ///
  /// ⛔[read] answers before it returns: what it leaves for later — a
  /// `Future`'s rest — reads outside it.
  T reading<T>(T Function() read) {
    final outer = _underWay;
    _underWay = this;
    try {
      final answer = read();
      assert(answer is! Future, 'a read answers before it returns');
      return answer;
    } finally {
      _underWay = outer;
    }
  }

  T _the<T extends Object>(T read) {
    final first = _met.lookup(read);
    if (first != null) {
      return first as T;
    }
    _met.add(read);
    return read;
  }
}

/// [read], or the value equal to it the read under way met first
/// ([OneRead.reading]) — [read] itself where none is under way.
///
/// For a value that never changes and is told from another by `==` alone:
/// an id, a size.
T theOne<T extends Object>(T read) => OneRead._underWay?._the(read) ?? read;
