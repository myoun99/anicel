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

/// How far inside its ring's line a word keeps, all round — a share of its
/// line: room for the eye between the letters and the ring.
const double _gap = 0.15;

/// How far over its triangle's foot a word stands, past the foot's line — a
/// share of its line.
const double _footGap = 0.1;

/// How tall the triangle stands over the top of the word on it. Taller is
/// narrower: its foot is the word's width over (1 - 1/this) — and a row's
/// room across is what the triangle must stand in.
const double _triangleOverTheWord = 1.8;

/// The box a word of [word] takes inside its head [ring] — however long the
/// word is: a ring a [_gap] higher than the word all round, its round ends
/// clear of the word's corners by as much; a triangle whose sides keep the
/// word's top corners a [_gap] in from their line.
Size headRingBoxSize(InbetweenMark ring, Size word) {
  final line = word.height;
  switch (ring) {
    case InbetweenMark.one:
      final (:high, :reach) = _stadiumOver(line);
      return Size(
        math.max(high, word.width + 2 * line * _gap + high - 2 * reach),
        high,
      );
    case InbetweenMark.two:
      final (:high, :top) = _triangleOver(line);
      return Size(
        2 * _halfFootHolding(word.width / 2 + line * _gap, top, high),
        high,
      );
  }
}

/// How wide a word may be to fit, in its [ring], a box [room] wide — its
/// line [line] high: [headRingBoxSize] the other way, none where the ring
/// alone fills the room.
double headRingWordRoom(InbetweenMark ring, double room, double line) {
  final gap = line * _gap;
  switch (ring) {
    case InbetweenMark.one:
      final (:high, :reach) = _stadiumOver(line);
      return math.max(0, room - 2 * gap - high + 2 * reach);
    case InbetweenMark.two:
      final (:high, :top) = _triangleOver(line);
      final half = room / 2;
      // The corner the half-foot [half] holds a line in from its side.
      final corner =
          half *
          (1 -
              top / high -
              inbetweenMarkRingWidth *
                  math.sqrt(1 / (half * half) + 1 / (high * high)));
      return math.max(0, 2 * (corner - gap));
  }
}

/// Where a word of [word] stands in its [ring]'s [box], from the box's
/// corner: centred along it, and across in the ring's middle, or a
/// [_footGap] over the triangle's foot.
Offset headRingWordAt(InbetweenMark ring, Size box, Size word) => Offset(
  (box.width - word.width) / 2,
  switch (ring) {
    InbetweenMark.one => (box.height - word.height) / 2,
    InbetweenMark.two =>
      box.height -
          inbetweenMarkRingWidth -
          word.height * _footGap -
          word.height,
  },
);

/// The ring round a word [line] high: how [high] it stands, and how far
/// past its straight run the word's corner may [reach] into a round end
/// and still keep its [_gap] off the line.
({double high, double reach}) _stadiumOver(double line) {
  final high = line + 2 * (line * _gap + inbetweenMarkRingWidth);
  final inner = high / 2 - inbetweenMarkRingWidth;
  return (high: high, reach: math.sqrt(inner * inner - line * line / 4));
}

/// The triangle round a word [line] high: how [high] it stands, and where
/// the word's [top] stands over its foot.
({double high, double top}) _triangleOver(double line) {
  final top = inbetweenMarkRingWidth + line * _footGap + line;
  return (high: top * _triangleOverTheWord, top: top);
}

/// The half-foot of a triangle [high] whose slanted sides keep a point
/// [corner] out from its middle and [top] over its foot a line in from
/// their own line: the side through (h, 0) and (0, high) lies a distance
/// (1 - corner/h - top/high) / √(1/h² + 1/high²) from the point.
double _halfFootHolding(double corner, double top, double high) {
  var half = corner / (1 - top / high);
  for (var step = 0; step < 8; step += 1) {
    final room =
        1 -
        top / high -
        inbetweenMarkRingWidth *
            math.sqrt(1 / (half * half) + 1 / (high * high));
    // A line as wide as the word is short leaves no room: as wide as the
    // tenth of the foot it does leave.
    half = corner / math.max(room, 0.1);
  }
  return half;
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
      final (:tip, :left, :right) = headTriangleIn(box);
      final outer = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(right.dx, right.dy)
        ..lineTo(left.dx, left.dy)
        ..close();
      final inner = _triangleIn(box, inbetweenMarkRingWidth);
      canvas.drawPath(
        inner == null
            ? outer
            : (Path()
                ..fillType = PathFillType.evenOdd
                ..addPath(outer, Offset.zero)
                ..addPath(inner, Offset.zero)),
        paint,
      );
  }
}

/// The triangle [box]'s mark 2 ring leaves inside its line: each side
/// [line] in, the one triangle the three sides moved in make — or null
/// where the line fills it.
Path? _triangleIn(Rect box, double line) {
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
  final (a, b, c) = (toward(tip), toward(right), toward(left));
  return Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy)
    ..lineTo(c.dx, c.dy)
    ..close();
}

/// A word of [word] in its head [ring], the two centred in [room] and
/// narrowed into it together as one word is ([wordFit]) — a word that owns
/// a box of its own: a flip slot, a sheet's head row. The answer
/// [headRingLaid] gives, read the same way: [box] is where the ring is
/// drawn, [word] where the word's corner is laid.
({Rect box, Offset word, WordFit fit}) headRingCentredIn(
  InbetweenMark ring,
  Size word,
  Rect room,
) {
  final box = headRingBoxSize(ring, word);
  final fit = wordFit(box, room.size);
  final laid = Rect.fromCenter(
    center: room.center,
    width: box.width * fit.x,
    height: box.height * fit.y,
  );
  final at = headRingWordAt(ring, box, word);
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

/// A word of [word] in its head [ring], laid by the block-word law as ONE
/// word ([timelineBlockWordLayout]) in [slot]: the ring's box centred on its
/// cell while it fits, growing on into its block past that, narrowed past
/// the block — and the word inside it, narrowed with it ([fit]). [box] is
/// where the ring is drawn, [word] where the word's corner is laid.
({Rect box, Offset word, WordFit fit}) headRingLaid(
  InbetweenMark ring,
  Size word,
  TimelineBlockWordSlot slot,
) {
  final box = headRingBoxSize(ring, word);
  final (:origin, :fit) = timelineBlockWordLayout(box, slot);
  final at = headRingWordAt(ring, box, word);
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
