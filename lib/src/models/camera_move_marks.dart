/// A camera's moves told along its trails: an arrowhead where each reaches
/// its key, and what it is called over the way it goes — `A→B PAN`.
///
/// 🗣️I-232 (유저 2026-12-20): 「카메라 움직이면 타임라인에 PAN이나 TU
/// 생기는데, 업계에선 이걸 캔버스쪽에도 그리는게 일반적임」, and I-232-Q1
/// (2026-12-22): 「궤도 위에. 다만 A->B PAN 이런식으로 적어줄것. 이어지면
/// 생략할때 A->C PAN 이런식으로. 그리고 글자 크기는 … 비슷한거에서 살짝 더
/// 큰정도? 그리고 궤도에 화살표같은 어디를 향하는건지 알려주는 방향도
/// 그려줄것. 꼭짓점의 궤도마다. 끝나는곳전부분에」.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../core/alike_maths.dart' show alikeCos, alikeSin;
import '../core/convex_clip.dart' show convexIntersection;
import '../core/neighbour_pairs.dart';
import '../core/point_bounds.dart' show pointsBounds;
import '../core/unit_direction.dart';
import 'camera_work_marks.dart';
import 'sheet_marks.dart';
import 'sheet_paint_layer.dart';

/// A stretch of a camera's trails, by the points it runs between: each
/// corner's trail is drawn through the same frames, so a stretch is the
/// same points of every one.
typedef CameraTrailStretch = ({int from, int to});

/// What is written over a stretch of the trails.
typedef CameraMoveWords = ({CameraTrailStretch over, String text});

/// A camera's moves as a surface tells them: along the [trails] of its
/// frame's four corners there, an arrowhead at the end of each of [moves]
/// and the words of [said].
typedef CameraMovesTold = ({
  List<List<Offset>> trails,
  Iterable<CameraTrailStretch> moves,
  Iterable<CameraMoveWords> said,
});

/// What a picture already holds where a camera's moves are told: the marks
/// [drawn] of the camera's work ([cameraWorkMarks]), and the corners of
/// each place taken by what is [worn] over it.
typedef CameraMovesAmong = ({
  Iterable<SheetMark> drawn,
  Iterable<List<Offset>> worn,
});

/// What is [told], in [layer], [among] what is on the picture already: the
/// words stand clear of its words, across as few of its frames' sides as
/// they can.
///
/// The words run along a trail, over its line, as the timeline writes a
/// move over the line between two keys. Which corner's, and where along it,
/// is whatever covers the least. Where no trail has room for them between
/// the keys they stand beside one.
///
/// 🗣️관제 · 검증/메인PC (2026-12-24, card I-232): every move is called. ↩️One
/// shorter than its words was not, nor one whose every place was written
/// on, and a short one had no arrowhead either — nobody had asked for that.
Iterable<SheetMark> cameraMoveMarks(
  CameraMovesTold told, {
  required CameraMarkSizes sizes,
  required SheetPaintLayer layer,
  CameraMovesAmong among = const (drawn: [], worn: []),
}) sync* {
  final (:trails, :moves, :said) = told;
  for (final move in moves) {
    for (final trail in trails) {
      final head = _arrowhead(_TrailWalk(trail, move), sizes.arrowHead);
      if (head != null) {
        yield SheetStroke(
          layer,
          points: head,
          argb: cameraArrowArgb,
          width: sizes.trailWidth,
        );
      }
    }
  }
  if (sizes.moveSize == 0) {
    return;
  }
  final covered = _Drawn(among);
  for (final (:over, :text) in said) {
    final place = _placeOf(
      text,
      [for (final trail in trails) _TrailWalk(trail, over)],
      sizes,
      covered,
    );
    covered.words.add(place.box);
    yield SheetWords(
      layer,
      text: text,
      slot: place.slot,
      size: sizes.moveSize,
      argb: cameraBetweenArgb,
      bold: true,
      h: SheetAlign.center,
      v: SheetAlign.end,
      fit: SheetWordsFit.oneLine,
      turn: place.turn,
    );
  }
}

/// How far each side of an arrowhead leans off the way it points, in
/// radians.
const double _arrowLean = 0.5;

/// The head of an arrow the walk's own line is the shaft of, just before
/// its end — clear of the frame that stands there by half its length: one
/// side, its tip, the other. As [long] as an arrowhead is, or half of a
/// walk with no room for one; none on a walk that goes nowhere.
List<Offset>? _arrowhead(_TrailWalk walk, double long) {
  final length = math.min(long, walk.length / 2);
  final end = walk.length - length / 2;
  final tip = walk.at(end);
  final way = tip - walk.at(end - length);
  final unit = unitDirection(way.dx, way.dy);
  if (unit == null) {
    return null;
  }
  final back = Offset(-unit.dx, -unit.dy) * (length * alikeCos(_arrowLean));
  final aside = Offset(unit.dy, -unit.dx) * (length * alikeSin(_arrowLean));
  return [tip + back - aside, tip, tip + back + aside];
}

/// The corners whose trails words are tried on, in turn: a key's label
/// stands at its frame's top-left, so the right side's come first.
const List<int> _cornersTried = [1, 2, 0, 3];

/// Where along a trail their middle is tried, in turn: the halfway point,
/// then a little to either side of it.
const List<double> _middlesTried = [0.5, 0.4, 0.6, 0.3, 0.7];

/// Words set on the surface: the four corners of what they cover, and the
/// slot and turn they are written with ([SheetWords.slot]).
typedef _Place = ({List<Offset> box, Rect slot, double turn});

/// Where [text] stands: of every place along [walks], the one that covers
/// the least ([_Drawn.costOf]) — over a trail before beside one — and of
/// those the nearest the middle.
_Place _placeOf(
  String text,
  List<_TrailWalk> walks,
  CameraMarkSizes sizes,
  _Drawn among,
) {
  final width = _widthOf(text, sizes.moveSize);
  late _Place best;
  var least = double.infinity;
  for (final (turn, corner) in _cornersTried.indexed) {
    for (final (:place, :off) in _placesBy(walks[corner], width, sizes)) {
      final own = off + 0.01 * turn;
      if (own >= least) {
        continue;
      }
      final cost = own + among.costOf(place.box);
      if (cost < least) {
        (best, least) = (place, cost);
      }
    }
  }
  return best;
}

/// Every place words [width] wide may stand by [walk], and how far [off]
/// the best of them it is: over the walk's line, then beside it.
Iterable<({_Place place, double off})> _placesBy(
  _TrailWalk walk,
  double width,
  CameraMarkSizes sizes,
) sync* {
  for (final middle in _middlesTried) {
    final place = _placeOver(walk, middle, width, sizes);
    if (place != null) {
      yield (place: place, off: 10 * (middle - 0.5).abs());
    }
  }
  for (var line = 0; line < _linesTried; line += 1) {
    for (final (turn, place) in _placesBeside(
      walk,
      width,
      sizes,
      line: line,
    ).indexed) {
      yield (place: place, off: 1e4 + 2e3 * line + 0.1 * turn);
    }
  }
}

/// How many lines of words are tried on each side of a trail.
const int _linesTried = 3;

/// Words [width] wide beside all of [walk], [line] lines of them off it:
/// over it and under it, their middle at its middle, then either end of
/// them just inside its own, then just past it.
Iterable<_Place> _placesBeside(
  _TrailWalk walk,
  double width,
  CameraMarkSizes sizes, {
  required int line,
}) sync* {
  final start = walk.at(0);
  final chord = walk.at(walk.length) - start;
  final right = _readAlong(chord) ?? const Offset(1, 0);
  final up = Offset(right.dy, -right.dx);
  final points = [
    for (final point in walk.points) point - start,
  ];
  final along = [for (final point in points) _dot(point, right)];
  final (first, last) = (along.reduce(math.min), along.reduce(math.max));
  final bends = [for (final point in points) _dot(point, up)];
  final height = sizes.moveSize * _lineHeight;
  final inset = sizes.labelInset;
  final clear = inset + line * height;
  for (final foot in [
    bends.reduce(math.max) + clear,
    bends.reduce(math.min) - clear - height,
  ]) {
    for (final from in [
      (first + last - width) / 2,
      last - inset - width,
      first + inset,
      first - inset - width,
      last + inset,
    ]) {
      yield _placeAt(start + right * from + up * foot, right, width, sizes);
    }
  }
}

/// The way words along [chord] read: left to right, and up a trail that
/// runs straight up or down. Null along none.
Offset? _readAlong(Offset chord) {
  final unit = unitDirection(chord.dx, chord.dy);
  if (unit == null) {
    return null;
  }
  // A hair off upright is upright: a trail straight up and one straight
  // down differ by rounding alone, and both read the one way.
  const hair = 1e-6;
  final backward = unit.dx < -hair || (unit.dx <= hair && unit.dy > 0);
  return Offset(unit.dx, unit.dy) * (backward ? -1 : 1);
}

/// Words [width] wide from [foot], the start of the line they stand on,
/// reading [right].
_Place _placeAt(
  Offset foot,
  Offset right,
  double width,
  CameraMarkSizes sizes,
) {
  final height = sizes.moveSize * _lineHeight;
  final top = foot + Offset(right.dy, -right.dx) * height;
  // A letter wider than it was taken for is written, not cut: the slot
  // runs past the words on both sides.
  final spare = width / 4;
  final corner = top - right * spare;
  return (
    box: [top, top + right * width, foot + right * width, foot],
    slot: Rect.fromLTWH(corner.dx, corner.dy, width + 2 * spare, height),
    turn: math.atan2(right.dy, right.dx),
  );
}

/// Words [width] wide over [walk], their middle at [middle] of its length:
/// along the line between the walk's points under their two ends, off the
/// highest it bends over that line — read left to right, and up a trail
/// that runs straight up or down. None where the walk is shorter there, or
/// bends too far for a straight line of words to lie along it.
_Place? _placeOver(
  _TrailWalk walk,
  double middle,
  double width,
  CameraMarkSizes sizes,
) {
  final from = walk.length * middle - width / 2;
  if (from < 0 || from + width > walk.length) {
    return null;
  }
  final start = walk.at(from);
  final chord = walk.at(from + width) - start;
  final right = _readAlong(chord);
  if (right == null || chord.distance < width * 0.9) {
    return null;
  }
  final up = Offset(right.dy, -right.dx);
  final bend = [
    for (final point in walk.pointsWithin(from, from + width))
      _dot(point - start, up),
  ].fold(0.0, math.max);
  return _placeAt(
    start + chord / 2 - right * (width / 2) + up * (bend + sizes.labelInset),
    right,
    width,
    sizes,
  );
}

/// A line of words' height, in letters of its size.
const double _lineHeight = 1.25;

/// About how wide [text] is written, bold, at [size]: a letter of an
/// alphabet or a digit narrower than it is tall, the rest — kana, hangul,
/// an arrow — square.
double _widthOf(String text, double size) =>
    size *
    text.runes.fold(0.0, (all, rune) => all + (rune < 0x2000 ? 0.7 : 1));

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// A stretch of one trail, walked by its length.
class _TrailWalk {
  _TrailWalk(List<Offset> trail, CameraTrailStretch over)
    : points = trail.sublist(over.from, over.to + 1) {
    for (final (from, to) in neighbourPairs(points)) {
      _reached.add(_reached.last + (to - from).distance);
    }
  }

  final List<Offset> points;

  /// How far along each of [points] stands.
  final List<double> _reached = [0];

  double get length => _reached.last;

  /// The point [along] the walk.
  Offset at(double along) {
    final next = _reached.indexWhere((reached) => reached >= along);
    if (next <= 0) {
      return next == 0 ? points.first : points.last;
    }
    final (from, to) = (_reached[next - 1], _reached[next]);
    return Offset.lerp(
      points[next - 1],
      points[next],
      (along - from) / (to - from),
    )!;
  }

  /// Its points between [from] and [to] along it.
  Iterable<Offset> pointsWithin(double from, double to) => [
    for (final (index, point) in points.indexed)
      if (_reached[index] > from && _reached[index] < to) point,
  ];
}

/// What is already on the picture where the words go.
class _Drawn {
  _Drawn(CameraMovesAmong among)
    : _worn = [
        for (final box in among.worn) (box: box, bounds: pointsBounds(box)),
      ],
      _sides = [
        for (final mark in among.drawn)
          if (mark is SheetStroke && mark.closed) ...[
            ...neighbourPairs(mark.points),
            (mark.points.last, mark.points.first),
          ],
      ],
      _field = pointsBounds([
        for (final mark in among.drawn)
          if (mark is SheetStroke) ...mark.points,
      ]),
      words = [
        for (final mark in among.drawn)
          if (mark is SheetWords) _boxOf(mark),
      ];

  /// The sides of the frames.
  final List<(Offset, Offset)> _sides;

  /// What the camera sweeps.
  final Rect _field;

  /// The boxes written on.
  final List<List<Offset>> words;

  /// The places taken by what is worn over the picture, each with what it
  /// lies within: a film's length of them, asked of at every place tried.
  final List<({List<Offset> box, Rect bounds})> _worn;

  /// What words over [box] cover, the worst first: other words, what is
  /// worn over the picture, a place no frame of the film shows — outside
  /// what the camera sweeps — and the frames' sides.
  double costOf(List<Offset> box) =>
      1e6 * words.where((other) => _meet(box, other)).length +
      (_isWornOver(box) ? 1e5 : 0) +
      (_shows(box) ? 0 : 1000) +
      10.0 * _sides.where((side) => _meet([side.$1, side.$2], box)).length;

  bool _isWornOver(List<Offset> box) {
    final bounds = pointsBounds(box);
    return _worn.any(
      (worn) => worn.bounds.overlaps(bounds) && _meet(box, worn.box),
    );
  }

  /// Whether all of [box] is where the camera goes.
  bool _shows(List<Offset> box) =>
      pointsBounds([...box, _field.topLeft, _field.bottomRight]) == _field;

  static bool _meet(List<Offset> one, List<Offset> other) =>
      convexIntersection(one, other).isNotEmpty;
}

/// The corners of what [words] cover, about ([_widthOf]).
List<Offset> _boxOf(SheetWords words) {
  final width = math.min(words.slot.width, _widthOf(words.text, words.size));
  final right = Offset.fromDirection(words.turn);
  final down = Offset(-right.dy, right.dx) * words.slot.height;
  final corner =
      words.slot.topLeft + right * words.h.place(0, words.slot.width, width);
  return [
    corner,
    corner + right * width,
    corner + right * width + down,
    corner + down,
  ];
}
