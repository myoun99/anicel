import 'dart:math' as math;
import 'dart:ui';

import '../../models/frame.dart' show InbetweenMark;
import '../text/word_condensation.dart' show WordFit, wordFit;
import 'inbetween_mark_painter.dart' show inbetweenMarkRingWidth;
import 'timeline_cell_style.dart'
    show TimelineBlockWordSlot, timelineBlockWordLayout;
import 'timeline_grid_shapes.dart' show TimelineGridPixels;
import 'timeline_grid_tile_ops.dart';

/// THE HEAD RING (I-185): a named drawing's head mark worn round its cel
/// number — mark 1 a ring as round as it is high (원화), mark 2 a triangle
/// standing on its foot (참고), on every surface that writes the number.
///
/// 🗣️유저 2026-12-01: 「원화에서 원화넘버엔 이름에 동그라미 치고, 원화에서
/// 참고 … 넘버엔 삼각형을 침. 점은 방금말한대로 삼각형. 이름 전체에 걸쳐
/// 동그라미 삼각형 치기때문에 이름이 길어지면 동그라미도 맞춰서 길어져서
/// 제대로 감싸도록」.
///
/// The ring is a part of the word: the box it closes is what the word takes
/// ([headRingBoxSize]), laid by the surface's own word law as a word is, and
/// narrowed with it where the room runs short.
///
/// It closes round the word's BOX, set so its ink stands in the middle of
/// it ([timelineWordInkCentred]): a cel number's letters and digits fill
/// that box from its top to its foot, so a ring as high as the box ran
/// through them (the first draw, 2026-12-05) — it keeps a [_gap] off them
/// all round, past its own line.
///
/// 🚨THE WORD STANDS AS IT STANDS IN MARK 1'S RING, WHICHEVER MARK (F-669):
/// the box a word takes, where it stands in it and how far it narrows are
/// the stadium's ([headRingBoxSize], [headRingWordAt], [headRingWordRoom]),
/// none of them asks which mark — and mark 2's triangle stands in that same
/// box, over the word's corners where its sides cross them, under the word:
/// every surface draws the ring, then the word. 🗣️유저 2026-12-08:
/// 「동그라미 넣었을때랑 같은위치에 두는걸 목표로하고, 거기서 삼각형은
/// 어떻게 잘 넣는걸로 할수있나. 글자랑 겹쳐도됨. 혹시나 위아래 층이
/// 나뉜다면 글자가 우선이니까 도형은 아래」, and of the sheet 「지금 동그라미
/// 상태에서 삼각형걸면 숫자가 크게 바뀌니」. ↩️The triangle took a box of its
/// own (2026-12-05): 1.8 times as tall as the word's top over its foot, wide
/// enough that its sides kept the word's top corners a line in — the word
/// stood low on its foot, and in a short room narrowed past mark 1's.
/// ⛔Not the ideal F-669's mock drew beside this (12-08): 🗣️유저 「이상은
/// 블록에서 도형 잘리는게 맘에안들어. 타임시트는 일부는 맘에들긴하는데. 암튼
/// 이상은 기각하고 지금 하던대로만 하자」 — in a block, its shape was cut.

/// How far inside its ring's line a word keeps, all round — a share of its
/// line: room for the eye between the letters and the ring.
const double _gap = 0.15;

/// The box a word of [word] takes inside its head ring — however long the
/// word is, and whichever mark the ring is: a ring a [_gap] higher than the
/// word all round, its round ends clear of the word's corners by as much.
Size headRingBoxSize(Size word) {
  final line = word.height;
  final (:high, :reach) = _stadiumOver(line);
  return Size(
    math.max(high, word.width + 2 * line * _gap + high - 2 * reach),
    high,
  );
}

/// How wide a word may be to fit, in its head ring, a box [room] wide — its
/// line [line] high: [headRingBoxSize] the other way, none where the ring
/// alone fills the room.
double headRingWordRoom(double room, double line) {
  final (:high, :reach) = _stadiumOver(line);
  return math.max(0, room - 2 * line * _gap - high + 2 * reach);
}

/// Where a word of [word] stands in its head ring's [box], from the box's
/// corner: in its middle.
Offset headRingWordAt(Size box, Size word) =>
    Offset((box.width - word.width) / 2, (box.height - word.height) / 2);

/// The ring round a word [line] high: how [high] it stands, and how far
/// past its straight run the word's corner may [reach] into a round end
/// and still keep its [_gap] off the line.
({double high, double reach}) _stadiumOver(double line) {
  final high = line + 2 * (line * _gap + inbetweenMarkRingWidth);
  final inner = high / 2 - inbetweenMarkRingWidth;
  return (high: high, reach: math.sqrt(inner * inner - line * line / 4));
}

/// The triangle a mark 2 ring draws in [box]: its tip at the middle of the
/// box's top, its foot the box's bottom.
({Offset tip, Offset left, Offset right}) headTriangleIn(Rect box) => (
  tip: box.topCenter,
  left: box.bottomLeft,
  right: box.bottomRight,
);

/// [ring] in [box] on a surface no tile shows (the flip window, the folded
/// strip, the sheet), its line [inbetweenMarkRingWidth] wide, in [color].
///
/// The ring is the stadium an in-between mark 1 is ([inbetweenMarkRingWidth]
/// wide, as round as the box is narrow); the triangle its three sides, each
/// that far in from the triangle's edge.
void paintHeadRing(Canvas canvas, InbetweenMark ring, Rect box, Color color) {
  final paint = Paint()..color = color;
  switch (ring) {
    case InbetweenMark.one:
      final shape = RRect.fromRectAndRadius(
        box,
        Radius.circular(box.shortestSide / 2),
      );
      final hole = shape.deflate(inbetweenMarkRingWidth);
      if (hole.width > 0 && hole.height > 0) {
        canvas.drawDRRect(shape, hole, paint);
      } else {
        canvas.drawRRect(shape, paint);
      }
    case InbetweenMark.two:
      final outer = Path()..addPolygon(_cornersOf(headTriangleIn(box)), true);
      final inner = _triangleIn(box, inbetweenMarkRingWidth);
      canvas.drawPath(
        inner == null
            ? outer
            : (Path()
                ..fillType = PathFillType.evenOdd
                ..addPath(outer, Offset.zero)
                ..addPolygon(_cornersOf(inner), true)),
        paint,
      );
  }
}

/// [triangle]'s corners from its tip, round the way a box's run.
List<Offset> _cornersOf(({Offset tip, Offset left, Offset right}) triangle) =>
    [triangle.tip, triangle.right, triangle.left];

/// The triangle [box]'s mark 2 ring leaves inside its line: each side
/// [line] in, the one triangle the three sides moved in make — or null
/// where the line fills it.
({Offset tip, Offset left, Offset right})? _triangleIn(Rect box, double line) {
  final half = box.width / 2;
  final high = box.height;
  // The circle the three sides touch: the inner triangle is the outer one
  // drawn toward its centre, as much smaller as [line] is of its radius.
  final inradius = half * high / (half + math.sqrt(half * half + high * high));
  if (inradius <= line) {
    return null;
  }
  final centre = Offset(box.center.dx, box.bottom - inradius);
  final scale = (inradius - line) / inradius;
  Offset toward(Offset corner) => centre + (corner - centre) * scale;
  final (:tip, :left, :right) = headTriangleIn(box);
  return (tip: toward(tip), left: toward(left), right: toward(right));
}

/// The line of the head ring a word of [line] wears where it is set at a
/// size of its own — a cel number's letters on the canvas (F-735): the
/// share of its word's line the ring's is on the timeline,
/// [inbetweenMarkRingWidth] round a word of 12 px (`timelineBlockNameFontSize`),
/// so the ring is the timeline's ring scaled with its word.
double headRingLineFor(double line) => line * inbetweenMarkRingWidth / 12;

/// The box a word of [word] takes inside its head ring where it is set at
/// a size of its own ([headRingLineFor]): [headRingBoxSize]'s, scaled with
/// its word.
Size headRingBoxScaledTo(Size word) {
  final scale = headRingLineFor(word.height) / inbetweenMarkRingWidth;
  return headRingBoxSize(word / scale) * scale;
}

/// How many sides a quarter of a round end takes as a polygon
/// ([headRingContours]): a ring 200 px high stands under a 20th of a pixel
/// off its round.
const int _quarterSides = 24;

/// [ring] in [box], its line [line] wide, as closed contours of corners —
/// its outside the way a box runs, and its inside the other way, so that
/// what they wind round is the line alone: the shapes [paintHeadRing]
/// draws, for an engine that covers shapes by their winding (a cel
/// number's letters, F-735). A round end is a polygon of [_quarterSides]
/// sides a quarter.
List<List<Offset>> headRingContours(
  InbetweenMark ring,
  Rect box,
  double line,
) {
  switch (ring) {
    case InbetweenMark.one:
      final radius = box.shortestSide / 2;
      final hole = box.deflate(line);
      return [
        _stadiumCorners(box, radius),
        if (hole.width > 0 && hole.height > 0)
          _stadiumCorners(hole, radius - line).reversed.toList(),
      ];
    case InbetweenMark.two:
      return [
        _cornersOf(headTriangleIn(box)),
        if (_triangleIn(box, line) case final inner?)
          _cornersOf(inner).reversed.toList(),
      ];
  }
}

/// [box] rounded by [radius] at its four corners, as the corners of a
/// polygon run as a box's: from its top's left, right, down and back.
List<Offset> _stadiumCorners(Rect box, double radius) {
  final round = math.max(0.0, math.min(radius, box.shortestSide / 2));
  final centres = [
    Offset(box.right - round, box.top + round),
    Offset(box.right - round, box.bottom - round),
    Offset(box.left + round, box.bottom - round),
    Offset(box.left + round, box.top + round),
  ];
  return [
    for (var corner = 0; corner < 4; corner += 1)
      for (var side = 0; side <= _quarterSides; side += 1)
        centres[corner] +
            Offset.fromDirection(
              (corner - 1 + side / _quarterSides) * math.pi / 2,
              round,
            ),
  ];
}

/// A word of [word] in its head ring, the two centred in [room] and
/// narrowed into it together as one word is ([wordFit]) — a word that owns
/// a box of its own: a flip slot, a sheet's head row. The answer
/// [headRingLaid] gives, read the same way: [box] is where the ring is
/// drawn, [word] where the word's corner is laid.
({Rect box, Offset word, WordFit fit}) headRingCentredIn(Size word, Rect room) {
  final box = headRingBoxSize(word);
  final fit = wordFit(box, room.size);
  final laid = Rect.fromCenter(
    center: room.center,
    width: box.width * fit.x,
    height: box.height * fit.y,
  );
  final at = headRingWordAt(box, word);
  return (
    box: laid,
    word: laid.topLeft + Offset(at.dx * fit.x, at.dy * fit.y),
    fit: fit,
  );
}

/// The roundest corner the grid draws, in device pixels
/// ([TimelineGridTileOpWriter.rrectRing]): a ring higher than twice this is
/// a long box rounded at its ends.
const double _mostRingRadius = 64;

/// A word of [word] in its head ring, laid by the block-word law as ONE
/// word ([timelineBlockWordLayout]) in [slot]: the ring's box centred on its
/// cell while it fits, growing on into its block past that, narrowed past
/// the block — and the word inside it, narrowed with it ([fit]). [box] is
/// where the ring is drawn, [word] where the word's corner is laid.
({Rect box, Offset word, WordFit fit}) headRingLaid(
  Size word,
  TimelineBlockWordSlot slot,
) {
  final box = headRingBoxSize(word);
  final (:origin, :fit) = timelineBlockWordLayout(box, slot);
  final at = headRingWordAt(box, word);
  return (
    box: Rect.fromLTWH(
      origin.dx,
      origin.dy,
      box.width * fit.x,
      box.height * fit.y,
    ),
    word: origin + Offset(at.dx * fit.x, at.dy * fit.y),
    fit: fit,
  );
}

/// The head ring's ops ([HeadRingOps.headRing]).
extension HeadRingOps on TimelineGridTileOpWriter {
  /// [ring] in [box] as the grid's ops, in [color], written in the device
  /// [pixels] — what a tile bakes round a head's word, and what a row draws
  /// where its tile is not up, from the same span's start: the same bytes.
  /// The ring is [rrectRing]'s stadium, the triangle [triangleRing]'s, each
  /// [inbetweenMarkRingWidth] wide.
  ///
  /// ⛔SECOND: [InbetweenMarkOps.inbetweenMark] writes its mark the same
  /// way — a box carried into the device pixels, mark 1 the grid's stadium
  /// ring — and differs in what mark 2 draws (a filled disc, not a triangle
  /// round a word) and in how round a stadium may go (a word's ring is
  /// longer than the grid rounds a corner). Two, so not merged (3의 규칙,
  /// CLAUDE.md 절대명령 1); a third mark written so merges the three.
  void headRing(
    InbetweenMark ring,
    Rect box, {
    required Color color,
    required TimelineGridPixels pixels,
  }) {
    final (:origin, devicePixelRatio: dpr) = pixels;
    final device = Rect.fromLTWH(
      (box.left - origin.dx) * dpr,
      (box.top - origin.dy) * dpr,
      box.width * dpr,
      box.height * dpr,
    );
    final rgba = timelineGridPackRgba(color);
    switch (ring) {
      case InbetweenMark.one:
        rrectRing(
          (
            x: device.left,
            y: device.top,
            width: device.width,
            height: device.height,
            // As round as it is high, to the most the grid rounds a corner.
            radius: math.min(device.shortestSide / 2, _mostRingRadius),
            cornerMask: 15,
          ),
          lineWidth: inbetweenMarkRingWidth * dpr,
          openMask: 0,
          rgba: rgba,
        );
      case InbetweenMark.two:
        triangleRing(
          device,
          lineWidth: inbetweenMarkRingWidth * dpr,
          rgba: rgba,
        );
    }
  }
}
