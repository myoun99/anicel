import 'dart:ui' show Offset, Size;

/// WHERE MARKS THAT MEET ON SCREEN ARE DRAWN: each at its own place while
/// nothing stands there, else as far along the way it [gives] as leaves the
/// two apart — so a shape shrunk to nothing, or a view far out, still shows
/// every one of its marks and lets the hand take each.
///
/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29), over the
/// mock-up's 「작아서 붐빌 때」: the earlier in the list keeps its place, and
/// what has no way to give — a point's cross, which says which pixel it is
/// on — never leaves it.
///
/// [marks] by their places, what each is taken in, and which way it gives (a
/// step of length 1, or [Offset.zero] for none). Answers how far each is
/// drawn from its place.
List<Offset> marksKeptApart(
  List<({Offset at, Size size, Offset gives})> marks,
) {
  final drawn = <({Offset at, Size size})>[];
  final aside = <Offset>[];
  for (final (:at, :size, :gives) in marks) {
    bool meets(Offset here) => drawn.any(
      (other) =>
          (other.at.dx - here.dx).abs() * 2 < other.size.width + size.width &&
          (other.at.dy - here.dy).abs() * 2 < other.size.height + size.height,
    );
    var by = Offset.zero;
    for (
      var step = 1;
      gives != Offset.zero && step <= _steps && meets(at + by);
      step += 1
    ) {
      by = gives * (step * _stride);
    }
    drawn.add((at: at + by, size: size));
    aside.add(by);
  }
  return aside;
}

/// How far a mark gives at a time, and how many times at the most: past ten
/// marks' length it is no longer beside what it is of.
const double _stride = 3;
const int _steps = 60;
