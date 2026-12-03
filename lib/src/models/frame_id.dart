import '../core/read_each_once.dart';
import '../core/run_count.dart';

/// A drawing's id: a number of the run's count for every drawing the app
/// makes, a spelling for one named after another's (a mirror, a span, a
/// page of ink) — and at run time nothing around either.
///
/// ↩️It was a `StringId` from the first model (06-02): an object around a
/// 43-character string, so every drawing held three objects for its id —
/// 277,125 drawings in the 1500-cut file (card
/// a-drawing-is-three-objects-on-the-dart-heap; 유저 2026-12-03, -Q1 「B+C
/// 한 라운드」). As an extension type it is its number or its string while
/// the app runs, and equality is theirs.
///
/// ⚠️What the wrapper's runtime type also said — `FrameId('a') !=
/// LayerId('a')` — still holds (a `StringId` equals only a `StringId`, a
/// String only a String), but a spelled drawing id now equals a plain String
/// of its spelling. Kept apart by the static types only: a table keyed by
/// `Object` that held both would take them for one key — only the one
/// read's set does ([theOne]), where one spelling is one string anyway
/// (12-03).
extension type const FrameId._(Object value) implements Object {
  /// A drawing named by [spelling] — after another's, or by a test.
  const FrameId(String spelling) : this._(spelling);

  /// The next drawing id of the run ([countInRun]) — one no project open
  /// in it holds, and none an undo hands back.
  FrameId.minted() : this._(countInRun());

  /// [read] as a file holds a drawing's id: a number, which the run then
  /// counts past ([countedPast]), or a spelling, held once by the read
  /// under way ([theOne]).
  factory FrameId.read(Object? read) => switch (read) {
    final int count => FrameId._(countedPast(count)),
    final String spelling => FrameId(theOne(spelling)),
    _ => throw const FormatException(
      'A drawing id is a number or a spelling.',
    ),
  };

  factory FrameId.fromJson(Map<String, dynamic> json) =>
      FrameId.read(json['value']);

  /// The id spelled back from [spelling] ([FrameId.spelling]).
  factory FrameId.ofSpelling(String spelling) =>
      spelling.startsWith(_countMark)
      ? FrameId.read(int.parse(spelling.substring(_countMark.length)))
      : FrameId.read(spelling);

  Map<String, dynamic> toJson() => {'value': value};

  /// The id as one string that spells it back ([FrameId.ofSpelling]): where
  /// ids are joined into one name — a cel's entry and its head, a mirror's
  /// and a movie cel's id. A number is marked ([_countMark]), so `3` and a
  /// drawing someone spelled `3` are two names.
  String get spelling => switch (value) {
    final int count => '$_countMark$count',
    final String spelled => spelled,
    _ => throw StateError('A drawing id is a number or a spelling.'),
  };
}

/// What begins a counted id's [FrameId.spelling]: a character no spelled
/// id holds.
const String _countMark = '\u0001';
