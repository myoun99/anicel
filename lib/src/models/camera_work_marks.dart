/// A camera's work written as MARKS ([SheetMark]) — the one drawing every
/// surface writes it with: the conte's pictures (its panel, PNG and PDF),
/// the canvas, and the export (I-89 ④⑥).
///
/// 🗣️유저 2026-09-30, of the conte's corner trails: 「이 꼭짓점 궤도
/// 그리는건 카메라레이어에서도 나중에 쓸거니까 공용화 잘 해주고」. A surface
/// says WHICH marks it writes — whose frame is drawn — and how large, in its
/// own units; how a frame, a cross and a label are drawn, where they stand
/// and what a label says are decided here, once.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show mergeSort;

import 'sheet_marks.dart';
import 'sheet_paint_layer.dart';

/// Where a key stands among the keys a surface writes — the colour it
/// wears.
enum CameraKeyRole {
  /// The first: IN's green.
  first,

  /// One between the first and the last: the sheet's black.
  between,

  /// The last: OUT's red.
  last;

  /// The role of the key at [index] among [count] keys, first to last.
  static CameraKeyRole at(int index, int count) => index == 0
      ? first
      : index == count - 1
      ? last
      : between;
}

/// A camera's first key, frame and label — Storyboard Pro's IN green; its
/// last key wears OUT's red (유저 2026-09-29: 「스토리보드 프로는 인을
/// 초록색으로 실루엣이나 텍스트 그리고, 아웃을 빨간색이야」).
const int cameraInArgb = 0xFF3B6D11;
const int cameraOutArgb = 0xFFA32D2D;

/// A key between the first and the last: its name and its cross, in the
/// sheet's own black (유저 2026-10-01, H55: 「작고 검정색으로? 그리고 그
/// 색으로 키 색도 바꾸고」) — the canvas's 먹색 too (유저 2026-10-11).
/// ↩️The name was 0xFF5F5E5A, the grey the trails still wear.
const int cameraBetweenArgb = 0xFF101010;

/// The trail a camera draws: a grey at half its strength (유저 2026-09-30,
/// H47: 「꼭짓점 궤도 좀 더 연하게.(불투명도 낮추는방식)」) — every printer
/// keeps the alpha, the PDF's too. ⚠️Its own grey, no longer a key
/// between's ink at half strength: that ink went black (H55), and the
/// trails stay as light as H47 made them.
const int cameraTrailArgb = 0x805F5E5A;

/// The arrowheads on a camera's trails (I-232): the trail's grey, whole —
/// they are small, and say which way.
const int cameraArrowArgb = 0xFF5F5E5A;

/// The crosses a camera's path wears in time on the canvas (I-89 ④, the
/// confirmed spec of 2026-10-10 and its mock, 5판): grey where the playhead
/// has passed, blue where it is yet to go — the one it stands on wears a
/// key between's ink.
const int cameraTickPastArgb = 0xFF8E9093;
const int cameraTickAheadArgb = 0xFF3A78C8;

/// How a path over the canvas is told from another shown with it: what its
/// crosses in time wear where the playhead has passed and where it is yet
/// to go, and whether its keys' crosses stand in a ring.
///
/// 🗣️every-path-is-bent-where-its-key-stands (유저 2026-12-20 「머리줄엔
/// 조작가능한게 전부 나오니까 기준점의 길과 손잡이도 보여야하는거아닌가?」):
/// a Transform header shows its position's path and its anchor point's at
/// once, and both were drawn alike. Neither After Effects nor Clip Studio
/// Paint shows the two in one view — After Effects keeps the anchor's to
/// the Layer panel, Clip Studio draws the picked row's one path — so there
/// was none to follow.
enum CameraPathLook {
  /// A camera's, a row's position's, an effect's first point's: a path that
  /// stands alone, or the one another is told from.
  own(cameraTickPastArgb, cameraTickAheadArgb),

  /// The one after it on one header — an effect's second point's: violet,
  /// as light as the blue, so it reads on a dark picture and a pale one as
  /// that does, and none of the onion skin's red and green, IN's green or
  /// OUT's red.
  next(0xFFA58DB0, 0xFFA94FCB),

  /// An anchor point's: told as [next] is, its keys ringed as the anchor's
  /// own cross is.
  anchor(0xFFA58DB0, 0xFFA94FCB, ringed: true);

  const CameraPathLook(
    this.tickPastArgb,
    this.tickAheadArgb, {
    this.ringed = false,
  });

  final int tickPastArgb;
  final int tickAheadArgb;
  final bool ringed;

  /// What the cross at [frame] wears while the playhead stands at
  /// [playhead]: the ink of a key between where it stands.
  int tickArgbAt(int frame, {required int playhead}) => frame < playhead
      ? tickPastArgb
      : frame > playhead
      ? tickAheadArgb
      : cameraBetweenArgb;
}

/// The colour [role] wears: its frame, its cross and its label.
int cameraKeyArgb(CameraKeyRole role) => switch (role) {
  CameraKeyRole.first => cameraInArgb,
  CameraKeyRole.between => cameraBetweenArgb,
  CameraKeyRole.last => cameraOutArgb,
};

/// What a key is called on every surface — the canvas, the export and the
/// conte (유저 2026-10-12: 「카메라 출력궤도랑 완전통일해서 이름없으면
/// 프레임이름+f. 즉 1f 12f 이런식으로」): its [name], else the frame it
/// stands on ([cameraFrameLabel]). ↩️The conte called an unnamed first IN
/// and an unnamed last OUT, the Storyboard Pro rule, and left an unnamed
/// key between bare.
String cameraKeyLabel(String? name, int frameIndex) =>
    name ?? cameraFrameLabel(frameIndex);

/// A frame as a camera's marks write it — as the frame cursor counts it:
/// 1f, 12f.
String cameraFrameLabel(int frameIndex) => '${frameIndex + 1}f';

/// One key as a surface writes it: its cross at its frame's centre, where
/// the camera is, and its [label] at the frame's top-left corner — on every
/// surface alike (유저 2026-10-12: 「아까처럼 중앙에 두자 … 이 궤도 시스템은
/// 콘티용지패널이랑 정확히 동일. 즉 법 통일」). ↩️The conte crossed a named
/// key between alone, at its corner (H55), and its ends not at all. A cross
/// on every key's corner, to stand with its label, was asked for and taken
/// back the same day (「그냥 일단 십자가쪽 왼쪽위로 옮기자」 → 「취소할게」).
class CameraMarkedKey {
  const CameraMarkedKey({
    required this.corners,
    required this.role,
    required this.label,
    this.beside = const [],
  });

  /// The camera's frame at the key, on the surface: top-left first — or
  /// the one point a layer's position stands at, which has no frame to
  /// draw (I-89-Q9).
  final List<Offset> corners;

  final CameraKeyRole role;

  /// What is written at its frame's top-left corner, inside it and turned
  /// with it ([cameraKeyLabel]) — or, a point having no corner to write it
  /// in, beside its cross off the path [beside] it ([cameraCrossLabel]:
  /// I-89-Q9, 유저 2026-10-12 「이름 내가 카메라에서 말한대로
  /// 오른쪽아래,왼쪽아래 이런순으로 두려고 시도」).
  final String label;

  /// Where the path runs either side of a point's cross.
  final List<Offset> beside;
}

/// How large a surface writes a camera's marks, in its own units.
class CameraMarkSizes {
  const CameraMarkSizes({
    required this.frameWidth,
    required this.trailWidth,
    required this.labelSize,
    required this.crossArm,
    required this.crossWidth,
    required this.labelInset,
    this.crossRing = 0,
    this.arrowHead = 0,
    this.moveSize = 0,
  });

  final double frameWidth;
  final double trailWidth;
  final double labelSize;

  /// How far each arm of a key's cross reaches from where it stands.
  final double crossArm;
  final double crossWidth;

  /// How far a label sits inside its frame's corner, along both sides — and
  /// off a point's cross.
  final double labelInset;

  /// How far the ring round a key's cross stands from where it crosses —
  /// none at 0.
  final double crossRing;

  /// How long each side of an arrowhead on a trail is (I-232).
  final double arrowHead;

  /// The letters a move is called in over its trail (I-232) — none where
  /// the surface calls it elsewhere: the conte, in its cell's ACTION words.
  final double moveSize;

  /// These sizes with every key's cross in a ring.
  CameraMarkSizes get ringed => CameraMarkSizes(
    frameWidth: frameWidth,
    trailWidth: trailWidth,
    labelSize: labelSize,
    crossArm: crossArm,
    crossWidth: crossWidth,
    labelInset: labelInset,
    crossRing: crossArm + crossWidth,
    arrowHead: arrowHead,
    moveSize: moveSize,
  );

  /// These sizes [factor] times over — one surface's in another's units.
  CameraMarkSizes scaledBy(double factor) => CameraMarkSizes(
    frameWidth: frameWidth * factor,
    trailWidth: trailWidth * factor,
    labelSize: labelSize * factor,
    crossArm: crossArm * factor,
    crossWidth: crossWidth * factor,
    labelInset: labelInset * factor,
    crossRing: crossRing * factor,
    arrowHead: arrowHead * factor,
    moveSize: moveSize * factor,
  );

  /// These sizes as a surface has them [printed].
  CameraMarkSizes asPrinted(CameraMarksPrinted printed) =>
      scaledBy(printed.lines).withWordsOf(scaledBy(printed.words));

  /// These sizes with [other]'s words: its labels' size and its moves', and
  /// how far they sit in from where they stand.
  CameraMarkSizes withWordsOf(CameraMarkSizes other) => CameraMarkSizes(
    frameWidth: frameWidth,
    trailWidth: trailWidth,
    labelSize: other.labelSize,
    crossArm: crossArm,
    crossWidth: crossWidth,
    labelInset: other.labelInset,
    crossRing: crossRing,
    arrowHead: arrowHead,
    moveSize: other.moveSize,
  );
}

/// How many times over its [CameraMarkSizes] a surface prints a camera's
/// marks, at the one frame it shows: its [lines], and its [words] — what a
/// label and a move's words are written with ([CameraMarkSizes.withWordsOf]).
typedef CameraMarksPrinted = ({double lines, double words});

/// [CameraMarkSizes] as they are.
const CameraMarksPrinted cameraMarksAsTheyAre = (lines: 1, words: 1);

/// [trails], and over them each of [keys]: its frame, its cross where
/// [crossed] and its label — at [sizes], in [layer]. A key's frame and
/// label are on every surface (I-82), so no surface can write one without
/// its frame. A point's label keeps clear of the words already [written]
/// ([cameraCrossLabel]).
///
/// 🗣️F-622 (유저 2026-11-19): 「콘티용지패널만 예외로 카메라 오버레이
/// 중앙의 십자사각형 없도록. 혹시나 궤도가 온다면 궤도도 중앙에 없도록」 —
/// the conte's paper alone writes no cross; its trails are the corners'
/// already (「궤도는 중앙이아니라 각 꼭짓점 4개 전부야」). ↩️Every surface
/// crossed every key at its centre (유저 2026-10-12: 「아까처럼 중앙에
/// 두자 … 즉 법 통일」).
Iterable<SheetMark> cameraWorkMarks({
  required Iterable<List<Offset>> trails,
  required Iterable<CameraMarkedKey> keys,
  required CameraMarkSizes sizes,
  required SheetPaintLayer layer,
  required bool crossed,
  Iterable<Rect> written = const [],
}) sync* {
  for (final trail in trails) {
    yield SheetStroke(
      layer,
      points: trail,
      argb: cameraTrailArgb,
      width: sizes.trailWidth,
    );
  }
  for (final key in keys) {
    final argb = cameraKeyArgb(key.role);
    if (!cameraPlaceIsAPoint(key.corners)) {
      yield SheetStroke(
        layer,
        points: key.corners,
        argb: argb,
        width: sizes.frameWidth,
        closed: true,
      );
    }
    final at = cameraFrameCentre(key.corners);
    if (crossed) {
      yield* cameraCrossMarks(
        key.corners,
        at: at,
        argb: argb,
        arm: sizes.crossArm,
        width: sizes.crossWidth,
        layer: layer,
      );
      if (sizes.crossRing > 0) {
        yield _ring(at, argb, sizes, layer);
      }
    }
    yield cameraPlaceIsAPoint(key.corners)
        ? cameraCrossLabel(
            key.label,
            key.corners,
            at: at,
            taken: key.beside,
            written: written,
            argb: argb,
            size: sizes.labelSize,
            gap: sizes.labelInset,
            layer: layer,
          )
        : cameraCornerLabel(key, sizes, layer);
  }
}

/// The ring round a key's cross [at] ([CameraMarkSizes.crossRing]), in as
/// many straight sides as look round at its few pixels.
SheetStroke _ring(
  Offset at,
  int argb,
  CameraMarkSizes sizes,
  SheetPaintLayer layer,
) {
  const sides = 24;
  return SheetStroke(
    layer,
    points: [
      for (var side = 0; side < sides; side += 1)
        at + Offset.fromDirection(side * 2 * math.pi / sides, sizes.crossRing),
    ],
    argb: argb,
    width: sizes.crossWidth,
    closed: true,
  );
}

/// Whether [corners] are one point — a layer's position, where a camera
/// has its frame (I-89-Q9).
bool cameraPlaceIsAPoint(List<Offset> corners) => corners.length == 1;

/// The middle of the frame [corners] draw — where the camera is — or the
/// point they are.
Offset cameraFrameCentre(List<Offset> corners) => cameraPlaceIsAPoint(corners)
    ? corners.single
    : (corners[0] + corners[2]) / 2;

/// A cross at [at], square to the frame [corners] draw — it turns with the
/// frame as the label does: two strokes, each reaching [arm] either way.
Iterable<SheetStroke> cameraCrossMarks(
  List<Offset> corners, {
  required Offset at,
  required int argb,
  required double arm,
  required double width,
  required SheetPaintLayer layer,
}) sync* {
  final (:right, :down, turn: _) = _frameAxes(corners);
  for (final axis in [right, down]) {
    yield SheetStroke(
      layer,
      points: [at - axis * arm, at + axis * arm],
      argb: argb,
      width: width,
    );
  }
}

/// The quarters about a cross a label may stand in, square to its frame,
/// in the order a label takes the first free one (유저 2026-10-12: 「십자가
/// 오른쪽아래,왼쪽아래,오른쪽위,왼쪽위 우선순위는 이 순서대로 빈공간에」).
const List<({bool left, bool above})> _labelQuarters = [
  (left: false, above: false),
  (left: true, above: false),
  (left: false, above: true),
  (left: true, above: true),
];

/// How wide a label's slot beside a cross is, in letters of its size: room
/// for a frame like 「120f」. Words that outrun it are clipped.
const double _crossLabelLetters = 4;

/// [label] beside the cross at [at], square to the frame [corners] draw
/// and turned with it, in the first quarter about the cross where none of
/// [taken] lies — the crosses either side of it along the camera's path,
/// so the label stands off the way the path runs ([_labelQuarters]). With
/// every quarter taken, it stands below and right. [gap] keeps it off the
/// cross's arms. [after] labels already stand beside the cross, in the
/// first quarters this order gives: this one takes the quarter after
/// theirs, a taken one once the free run out (a named point's frame,
/// beside its name — I-89-Q9).
///
/// [written] are the words another path shown with this one wrote first: a
/// label covers as little of them as it can, and beside a cross where one
/// already stands it goes across from it — not on its line, where the two
/// read as one word (「1f 1f」, two paths that set out from one point).
SheetWords cameraCrossLabel(
  String label,
  List<Offset> corners, {
  required Offset at,
  required Iterable<Offset> taken,
  required int argb,
  required double size,
  required double gap,
  required SheetPaintLayer layer,
  int after = 0,
  Iterable<Rect> written = const [],
}) {
  final (:right, :down, :turn) = _frameAxes(corners);
  final standing = [
    for (final words in written)
      if (words.inflate(words.height).contains(at)) words.center,
  ];
  bool holds(({bool left, bool above}) quarter, Offset point) {
    final x = _dot(point - at, right);
    final y = _dot(point - at, down);
    return (quarter.left ? x < 0 : x > 0) && (quarter.above ? y < 0 : y > 0);
  }

  final width = size * _crossLabelLetters;
  final height = size * 1.25;
  Rect slotIn(({bool left, bool above}) quarter) {
    final origin =
        at +
        right * (quarter.left ? -(gap + width) : gap) +
        down * (quarter.above ? -(gap + height) : gap);
    return Rect.fromLTWH(origin.dx, origin.dy, width, height);
  }

  // How much is in a quarter's way: the words its slot would cover, by how
  // much of it they take — all of it outweighs the rest together; the path
  // through it, words on its line, and — the least — words on its side of
  // the cross.
  // 🔬Weighed by line and side alone, two words near one cross — the other
  // path's frame and its key's name — tied the quarter the frame stood in
  // with the one across, and 「8f」 was written on 「8f」 (12-20).
  double inTheWayOf(({bool left, bool above}) quarter) =>
      [
        for (final words in written) 10 * _shareOf(slotIn(quarter), words),
        if (taken.any((point) => holds(quarter, point))) 2,
        for (final words in standing) ...[
          if ((_dot(words - at, down) < 0) == quarter.above) 2,
          if ((_dot(words - at, right) < 0) == quarter.left) 1,
        ],
      ].fold(0, (all, one) => all + one);
  // The free quarters in turn, then the taken ones: a label after others
  // never stands on theirs.
  final quarters = [..._labelQuarters];
  mergeSort(
    quarters,
    compare: (a, b) => inTheWayOf(a).compareTo(inTheWayOf(b)),
  );
  final quarter = quarters[after % quarters.length];
  return SheetWords(
    layer,
    text: label,
    slot: slotIn(quarter),
    size: size,
    argb: argb,
    bold: true,
    h: quarter.left ? SheetAlign.end : SheetAlign.start,
    v: quarter.above ? SheetAlign.end : SheetAlign.start,
    fit: SheetWordsFit.oneLine,
    turn: turn,
  );
}

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// How much of [slot] lies under [words], 0 to 1.
double _shareOf(Rect slot, Rect words) {
  final under = slot.intersect(words);
  return under.isEmpty
      ? 0
      : under.width * under.height / (slot.width * slot.height);
}

/// Which way the frame [corners] draw runs from its top-left corner —
/// along its top side ([right]) and down its left ([down]), at [turn]
/// radians — for what stands square to a turned frame. A point stands
/// square to the surface, as After Effects marks a motion path's keys.
({Offset right, Offset down, double turn}) _frameAxes(List<Offset> corners) {
  if (cameraPlaceIsAPoint(corners)) {
    return (right: const Offset(1, 0), down: const Offset(0, 1), turn: 0);
  }
  final along = corners[1] - corners[0];
  final turn = math.atan2(along.dy, along.dx);
  return (
    right: Offset(math.cos(turn), math.sin(turn)),
    down: Offset(-math.sin(turn), math.cos(turn)),
    turn: turn,
  );
}

/// The label of [key] at the top-left corner of its frame, inside it and
/// turned with it — on the trail that corner draws.
SheetWords cameraCornerLabel(
  CameraMarkedKey key,
  CameraMarkSizes sizes,
  SheetPaintLayer layer,
) {
  final corners = key.corners;
  final along = corners[1] - corners[0];
  final (:right, :down, :turn) = _frameAxes(corners);
  final at = corners[0] + (right + down) * sizes.labelInset;
  return SheetWords(
    layer,
    text: key.label,
    slot: Rect.fromLTWH(
      at.dx,
      at.dy,
      math.max(0, along.distance - 2 * sizes.labelInset),
      sizes.labelSize * 1.25,
    ),
    size: sizes.labelSize,
    argb: cameraKeyArgb(key.role),
    bold: true,
    fit: SheetWordsFit.oneLine,
    turn: turn,
  );
}
