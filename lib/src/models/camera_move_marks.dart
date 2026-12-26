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

/// Where words stand by the trails: by the one of [corner], over the point
/// [along] their stretch of it by the share of its length, on the side of it
/// [toward] lies.
typedef CameraWordsPlace = ({int corner, double along, Offset toward});

/// A camera's moves as a surface tells them: along the [trails] of its
/// frame's four corners there, an arrowhead at the end of each of [moves]
/// and what is [said], each words where they have their place
/// ([cameraWordsPlaces]).
typedef CameraMovesTold = ({
  List<List<Offset>> trails,
  Iterable<CameraTrailStretch> moves,
  Iterable<({CameraMoveWords words, CameraWordsPlace place})> said,
});

/// What is [told], in [layer], as large as the frame drawn has it.
///
/// 🗣️관제 · 검증/메인PC (2026-12-24, card I-232): every move is called. ↩️One
/// shorter than its words was not, nor one whose every place was written
/// on, and a short one had no arrowhead either — nobody had asked for that.
Iterable<SheetMark> cameraMoveMarks(
  CameraMovesTold told, {
  required CameraMarkSizes sizes,
  required SheetPaintLayer layer,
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
  for (final (words: (:over, :text), :place) in said) {
    final (:slot, :turn, stand: _) = _laidAt(
      place,
      _TrailWalk(trails[place.corner], over),
      text,
      sizes,
    );
    yield SheetWords(
      layer,
      text: text,
      slot: slot,
      size: sizes.moveSize,
      argb: cameraBetweenArgb,
      bold: true,
      h: SheetAlign.center,
      v: SheetAlign.end,
      fit: SheetWordsFit.oneLine,
      turn: turn,
    );
  }
}

/// A frame of a film the camera takes, on the canvas: the corners of the
/// [frame] it stands at, at which [scale], and of the place taken by what is
/// [worn] over its picture — none where nothing is.
typedef CameraPicture = ({
  List<Offset> frame,
  double scale,
  List<Offset> worn,
});

/// Words on the canvas and the point [at] which they stand, the one about
/// which they grow and shrink.
typedef CameraWordsAt = ({Offset at, SheetWords words});

/// What there already is where a camera's moves are told: what is [written],
/// and every picture of the [film] it is told of.
typedef CameraMovesAmong = ({
  Iterable<CameraWordsAt> written,
  Iterable<CameraPicture> film,
});

/// Where each of what is [said] stands, [among] what is on the canvas
/// already: over the middle of its stretch of the trail a key's name stands
/// by ([_cornerOf]), along it and clear of what is written there
/// ([_placesTried]).
///
/// One place for the canvas and for every frame of a film, asked of the
/// canvas and the whole of the film ([_Drawn]) in a camera's [sizes] at 1 —
/// ⛔never of the frame drawn: a film that pulls in writes words smaller and
/// smaller on its canvas, and a place chosen by the letters of one frame was
/// another in the next. 🔬검증/서피스 (2026-12-26): through a zoom's ten
/// frames the second T.U of an exported film stood at 75, 55, 50, 50, 95, 85,
/// 75, 60, 50 and 50 % of its trail, and at 75 on the canvas.
///
/// ↩️Whichever corner's trail left them the least covered had them, and
/// where none had room for them between the keys they stood beside one.
List<CameraWordsPlace> cameraWordsPlaces(
  Iterable<CameraMoveWords> said, {
  required List<List<Offset>> trails,
  required CameraMarkSizes sizes,
  required CameraMovesAmong among,
}) {
  final drawn = _Drawn(among);
  return [
    for (final (:over, :text) in said)
      () {
        final corner = _cornerOf(trails, over, sizes);
        final (:along, :stand) = _chosenFor(
          text,
          _TrailWalk(trails[corner], over),
          sizes,
          drawn,
        );
        drawn.write(stand);
        return (
          corner: corner,
          along: along,
          toward: (stand.box[0] + stand.box[2]) / 2,
        );
      }(),
  ];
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

/// The corner by whose trail the words of its stretch [over] are written: the
/// one a key's name stands at, the top left — 🗣️「이름 쓰는곳의 궤도에」 (유저
/// 2026-12-25). Where that corner stands still, as it does in a zoom into it,
/// the next one's round that has a trail to be seen (the same day, 「그렇게
/// 하자」, to 「시계 방향으로 다음 모서리의 궤도에 같은 법으로」).
int _cornerOf(
  List<List<Offset>> trails,
  CameraTrailStretch over,
  CameraMarkSizes sizes,
) {
  final seen = trails.indexWhere(
    (trail) => _TrailWalk(trail, over).length > sizes.trailWidth,
  );
  return math.max(0, seen);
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

/// Words as a camera at 1 writes them: the point [at] which they stand, and
/// the four corners of what they cover, which come nearer it and go farther
/// off as they are written smaller and larger ([_writtenAt]).
typedef _Stand = ({Offset at, List<Offset> box});

/// Words set on the surface: where they [stand], and the slot and turn they
/// are written with ([SheetWords.slot]).
typedef _Place = ({_Stand stand, Rect slot, double turn});

/// The corners of what [stand] covers, written [scale] times over.
List<Offset> _writtenAt(_Stand stand, double scale) => [
  for (final corner in stand.box) _cornerAt(stand, corner, scale),
];

Offset _cornerAt(_Stand stand, Offset corner, double scale) =>
    stand.at + (corner - stand.at) * scale;

/// Where [text] stands by [walk], and how far [along] it: the first of
/// [_placesTried] that covers nothing, or the one that covers the least
/// ([_Drawn.costOf]).
({double along, _Stand stand}) _chosenFor(
  String text,
  _TrailWalk walk,
  CameraMarkSizes sizes,
  _Drawn among,
) {
  late ({double along, _Stand stand}) best;
  var least = double.infinity;
  for (final tried in _placesTried) {
    final stand = _placeBy(walk, tried, text, sizes).stand;
    final cost = among.costOf(stand);
    if (cost < least) {
      (best, least) = ((along: tried.middle, stand: stand), cost);
    }
    if (least == 0) {
      break;
    }
  }
  return best;
}

/// [text] by [walk] where it has its [place]: on the side of it that is over
/// it as the words read there, or under it.
_Place _laidAt(
  CameraWordsPlace place,
  _TrailWalk walk,
  String text,
  CameraMarkSizes sizes,
) {
  final over = _placeBy(
    walk,
    (middle: place.along, under: false),
    text,
    sizes,
  );
  final [top, _, _, foot] = over.stand.box;
  return _dot(place.toward - over.stand.at, top - foot) >= 0
      ? over
      : _placeBy(walk, (middle: place.along, under: true), text, sizes);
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
/// reading [right], by the point [at] of their trail.
_Place _placeAt(
  Offset at,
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
    stand: (
      at: at,
      box: [top, top + right * width, foot + right * width, foot],
    ),
    slot: Rect.fromLTWH(corner.dx, corner.dy, width + 2 * spare, height),
    turn: math.atan2(right.dy, right.dx),
  );
}

/// [text] by [walk], where [tried] has it: along the line
/// between the walk's points under their two ends, off the farthest it bends
/// over that line, or under it — read left to right, and up a trail that runs
/// straight up or down. A walk shorter than they are is under the middle of
/// them.
_Place _placeBy(
  _TrailWalk walk,
  _Tried tried,
  String text,
  CameraMarkSizes sizes,
) {
  final width = _widthOf(text, sizes.moveSize);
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
  final at = walk.at(middle);
  final along = _dot(at - start, right) - width / 2;
  return _placeAt(at, start + right * along + up * foot, right, width, sizes);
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

/// A [CameraPicture] with what its places lie within.
typedef _Pictured = ({_Placed frame, double scale, _Placed? worn});

/// What there already is where the words go, on both of what they are read
/// on: a film of the camera's pictures, which writes them one size on each —
/// as large on the canvas as the camera's scale has it there — and the
/// canvas, which writes them as a camera at 1 does. The words stand in one
/// place on the two (🗣️유저 2026-10-11, of the canvas and what is exported:
/// 「위치도 다 통일」).
class _Drawn {
  _Drawn(CameraMovesAmong among)
    : _film = [
        for (final (:frame, :scale, :worn) in among.film)
          (
            frame: _placed(frame),
            scale: scale,
            worn: worn.isEmpty ? null : _placed(worn),
          ),
      ] {
    _largest = _film.fold(1, (most, shown) => math.max(most, shown.scale));
    for (final (:at, :words) in among.written) {
      write((at: at, box: _boxOf(words)));
    }
  }

  final List<_Pictured> _film;

  /// The most times over any frame of the film or the canvas writes words.
  /// Clear of each other there they are clear at every size: each shrinks
  /// toward the point it stands at.
  late final double _largest;

  /// The boxes written on, at their [_largest].
  final List<List<Offset>> _words = [];

  static _Placed _placed(List<Offset> box) =>
      (box: box, bounds: pointsBounds(box));

  /// Has words at [stand] written on.
  void write(_Stand stand) => _words.add(_writtenAt(stand, _largest));

  /// What is wrong with words at [stand], the worst first: they cover other
  /// words, no frame of the film has them to be read, as much of them as no
  /// frame shows, and what is worn over the picture hides them for a time, on
  /// the canvas or in the film ([_hiddenAway]). ↩️And the frames' sides,
  /// which kept the words off the middle of their trail.
  double costOf(_Stand stand) {
    final box = _writtenAt(stand, _largest);
    return 1e12 * _words.where((other) => _meet(box, other)).length +
        1e8 * stand.box.where((corner) => !_isShown(stand, corner)).length +
        math.max(
          _hiddenAway(stand, inTheFilm: true),
          _hiddenAway(stand, inTheFilm: false),
        );
  }

  /// How much of the film — or of the canvas as it plays — has words at
  /// [stand] hidden by what is worn over the picture: 0 for none of it, 1
  /// where they are read in as many frames at least, 2 in fewer. Read in
  /// none, they stand better off the film, where the canvas has them to be
  /// read.
  ///
  /// 🔬검증/서피스 (2026-12-26): what the camera carries over the picture
  /// sweeps the whole of a trail in a zoom into the top left corner. A place
  /// it ever passed was worse than one off the film, and words stood there,
  /// in no picture exported.
  ///
  /// ⚠️Mine: by halves, not by the frame — the fewest frames hide words at
  /// the end of their trail, half over the next.
  double _hiddenAway(_Stand stand, {required bool inTheFilm}) {
    final about = pointsBounds(stand.box).shift(-stand.at);
    var hidden = 0;
    var read = 0;
    for (final (:frame, :scale, :worn) in _film) {
      if (worn == null) {
        continue;
      }
      final by = inTheFilm ? scale : 1.0;
      final bounds = Rect.fromLTRB(
        about.left * by,
        about.top * by,
        about.right * by,
        about.bottom * by,
      ).shift(stand.at);
      if (worn.bounds.overlaps(bounds) &&
          _meet(_writtenAt(stand, by), worn.box)) {
        hidden += 1;
      } else if (!inTheFilm ||
          _writtenAt(stand, by).every((corner) => _shows(frame, corner))) {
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

  /// Whether a frame of the film shows the [corner] of what [stand] covers.
  bool _isShown(_Stand stand, Offset corner) => _film.any(
    (shown) => _shows(shown.frame, _cornerAt(stand, corner, shown.scale)),
  );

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
