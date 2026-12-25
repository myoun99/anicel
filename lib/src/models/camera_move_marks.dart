/// A camera's moves told along its trails: an arrowhead where each reaches
/// its key, and what it is called over the way it goes — `PAN`.
///
/// 🗣️I-232 (유저 2026-12-20): 「카메라 움직이면 타임라인에 PAN이나 TU
/// 생기는데, 업계에선 이걸 캔버스쪽에도 그리는게 일반적임」, and I-232-Q1
/// (2026-12-22): 「궤도 위에. 다만 A->B PAN 이런식으로 적어줄것. 이어지면
/// 생략할때 A->C PAN 이런식으로. 그리고 글자 크기는 … 비슷한거에서 살짝 더
/// 큰정도? 그리고 궤도에 화살표같은 어디를 향하는건지 알려주는 방향도
/// 그려줄것. 꼭짓점의 궤도마다. 끝나는곳전부분에」.
///
/// ↩️Of the words, 유저 2026-12-25 (card
/// each-path-of-the-camera-says-its-own-word): 「일단 스샷처럼 이름 쓰는곳의
/// 궤도에 적어주기 바라는거랑, 그냥 키의 궤도마다 적어주도록. 같은 T.U라면
/// 생략하는거 이제 안하고. 하나하나 궤도마다. 그러고 1f->10f 이런
/// 이름적어주는건 해당 이름의 궤도에 지시명을 쓰니까 중복되니까 생략. 글자
/// 크기도 너무크면 겹칠때 힘드니까 내가 스샷에 그린정도로?」 — over the
/// middle of the trail of the corner a key's name stands at, and smaller than
/// the name.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../core/alike_maths.dart' show alikeCos, alikeSin;
import '../core/convex_clip.dart' show convexContains, convexIntersection;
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
/// [drawn] of the camera's work ([cameraWorkMarks]), and the corners of the
/// place taken by what is [worn] over it at each point of the trails — none
/// where nothing is.
typedef CameraMovesAmong = ({
  Iterable<SheetMark> drawn,
  Iterable<List<Offset>> worn,
});

/// What is [told], in [layer], [among] what is on the picture already: the
/// words over the middle of their stretch of the trail a key's name stands
/// by ([_walkOf]), along it and clear of what is written there
/// ([_placesTried]).
///
/// ↩️Whichever corner's trail left them the least covered had them, and
/// where none had room for them between the keys they stood beside one.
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
  final covered = _Drawn(among, trails);
  for (final (:over, :text) in said) {
    final place = _placeOf(text, _walkOf(trails, over, sizes), sizes, covered);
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

/// The stretch [over] of the trail its words are written by: of the corner
/// a key's name stands at, the top left — 🗣️「이름 쓰는곳의 궤도에」 (유저
/// 2026-12-25). Where that corner stands still, as it does in a zoom into it,
/// the next one's round that has a trail to be seen (the same day, 「그렇게
/// 하자」, to 「시계 방향으로 다음 모서리의 궤도에 같은 법으로」).
_TrailWalk _walkOf(
  List<List<Offset>> trails,
  CameraTrailStretch over,
  CameraMarkSizes sizes,
) {
  final walks = [for (final trail in trails) _TrailWalk(trail, over)];
  return walks.firstWhere(
    (walk) => walk.length > sizes.trailWidth,
    orElse: () => walks.first,
  );
}

/// Where by a trail words are tried, the first that covers nothing taken:
/// their [middle] by the share of its length, over its line or [under] it.
typedef _Tried = ({double middle, bool under});

/// How finely a trail is tried either side of its middle.
const int _stepsEitherSide = 10;

/// How many of those steps words go along over the line before they are
/// tried under it.
const int _stepsBeforeUnder = 4;

/// Over the middle of the trail, as the user drew them (2026-12-25), then
/// farther and farther from there — along the same trail alone (the same day,
/// 「그렇게 하자」, to 「그 궤도 위에서만 비켜 선다. 다른 모서리로 가지 않는다」).
///
/// ⚠️Mine: and under its line, where over it is taken — or shown by no frame
/// of the film, as over the top edge a pan goes along, where a picture
/// written through the camera would not have them.
Iterable<_Tried> get _placesTried sync* {
  for (var step = 0; step <= _stepsEitherSide + _stepsBeforeUnder; step += 1) {
    for (final (:under, :along) in [
      (under: false, along: step),
      (under: true, along: step - _stepsBeforeUnder),
    ]) {
      if (along < 0 || along > _stepsEitherSide) {
        continue;
      }
      final off = along / _stepsEitherSide / 2;
      yield (middle: 0.5 - off, under: under);
      if (along > 0) {
        yield (middle: 0.5 + off, under: under);
      }
    }
  }
}

/// Words set on the surface: the four corners of what they cover, and the
/// slot and turn they are written with ([SheetWords.slot]).
typedef _Place = ({List<Offset> box, Rect slot, double turn});

/// Where [text] stands by [walk]: the first of [_placesTried] that covers
/// nothing, or the one that covers the least ([_Drawn.costOf]).
_Place _placeOf(
  String text,
  _TrailWalk walk,
  CameraMarkSizes sizes,
  _Drawn among,
) {
  final width = _widthOf(text, sizes.moveSize);
  late _Place best;
  var least = double.infinity;
  for (final tried in _placesTried) {
    final place = _placeBy(walk, tried, width, sizes);
    final cost = among.costOf(place.box);
    if (cost < least) {
      (best, least) = (place, cost);
    }
    if (least == 0) {
      break;
    }
  }
  return best;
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

/// Words [width] wide by [walk], where [tried] has them: along the line
/// between the walk's points under their two ends, off the farthest it bends
/// over that line, or under it — read left to right, and up a trail that runs
/// straight up or down. A walk shorter than they are is under the middle of
/// them.
_Place _placeBy(
  _TrailWalk walk,
  _Tried tried,
  double width,
  CameraMarkSizes sizes,
) {
  final middle = walk.length * tried.middle;
  final from = math.max(0.0, middle - width / 2);
  final to = math.min(walk.length, middle + width / 2);
  final start = walk.at(from);
  final right = _readAlong(walk.at(to) - start) ?? const Offset(1, 0);
  final up = Offset(right.dy, -right.dx);
  final bends = [
    0.0,
    for (final point in walk.pointsWithin(from, to)) _dot(point - start, up),
  ];
  final foot = tried.under
      ? bends.reduce(math.min) -
            sizes.labelInset -
            sizes.moveSize * _lineHeight
      : bends.reduce(math.max) + sizes.labelInset;
  final along = _dot(walk.at(middle) - start, right) - width / 2;
  return _placeAt(start + right * along + up * foot, right, width, sizes);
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

/// The corners of a place on the picture, with what it lies within: a film's
/// length of them is asked of at every place tried.
typedef _Placed = ({List<Offset> box, Rect bounds});

/// What is already on the picture where the words go.
class _Drawn {
  _Drawn(CameraMovesAmong among, List<List<Offset>> trails)
    : _worn = [for (final box in among.worn) _placed(box)],
      _film = [
        if (trails.isNotEmpty)
          for (var at = 0; at < trails.first.length; at += 1)
            _placed([for (final trail in trails) trail[at]]),
      ],
      words = [
        for (final mark in among.drawn)
          if (mark is SheetWords) _boxOf(mark),
      ];

  /// The camera's frame at every point of its trails.
  final List<_Placed> _film;

  /// The boxes written on.
  final List<List<Offset>> words;

  /// The place taken by what is worn over the picture at each of [_film].
  final List<_Placed> _worn;

  static _Placed _placed(List<Offset> box) =>
      (box: box, bounds: pointsBounds(box));

  /// What is wrong with words over [box], the worst first: they cover other
  /// words, no frame of the film has them to be read, as much of them as no
  /// frame shows, and what is worn over the picture hides them for a time
  /// ([_hiddenAway]). ↩️And the frames' sides, which kept the words off the
  /// middle of their trail.
  double costOf(List<Offset> box) =>
      1e12 * words.where((other) => _meet(box, other)).length +
      1e8 * box.where((corner) => !_isShown(corner)).length +
      _hiddenAway(box);

  /// How much of the film has words over [box] hidden by what is worn over
  /// the picture: 0 for none of it, 1 where they are read in as many frames
  /// at least, 2 in fewer. Read in none, they stand better off the film,
  /// where the canvas has them to be read.
  ///
  /// 🔬검증/서피스 (2026-12-26): what the camera carries over the picture
  /// sweeps the whole of a trail in a zoom into the top left corner. A place
  /// it ever passed was worse than one off the film, and words stood there,
  /// in no picture exported.
  ///
  /// ⚠️Mine: by halves, not by the frame — the fewest frames hide words at
  /// the end of their trail, half over the next.
  double _hiddenAway(List<Offset> box) {
    final bounds = pointsBounds(box);
    var hidden = 0;
    var read = 0;
    for (final (at, worn) in _worn.indexed) {
      if (worn.bounds.overlaps(bounds) && _meet(box, worn.box)) {
        hidden += 1;
      } else if (box.every((corner) => _shows(_film[at], corner))) {
        read += 1;
      }
    }
    if (hidden == 0) {
      return 0;
    }
    return read == 0
        ? 1e10
        : hidden <= read
        ? 1
        : 2;
  }

  /// Whether a frame of the film shows [point].
  bool _isShown(Offset point) => _film.any((frame) => _shows(frame, point));

  static bool _shows(_Placed frame, Offset point) =>
      frame.bounds.contains(point) && convexContains(frame.box, point);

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
