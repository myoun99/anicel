import 'dart:math' as math;
import 'dart:ui';

import '../../models/frame.dart' show InbetweenMark;
import 'timeline_grid_shapes.dart' show TimelineGridPixels;
import 'timeline_grid_tile_ops.dart';

/// The box the timeline family draws an in-between mark in, in a [cell]
/// whose word is set at [fontSize] — the rows, the flip window, the folded
/// strip, the storyboard's panels: HALF the ● that word used to print, on
/// each axis as much of that as the cell has.
///
/// 🗣️유저 2026-09-24: 「타임라인쪽 점 마크도 지금 너무 크니까 작게하고싶어.
/// 지금의 절반?」. 🔬Measured in the app's face: the ● a 14px bold cell word
/// printed inked 12–13px across (0.89em), so the mark is 0.45em across.
///
/// 🚨★★★IT KEEPS ITS SIZE AND NARROWS, AS A WORD DOES (F-297, 유저
/// 2026-10-05): 「점 지금 줌 낮아지면 크기 자체가 작아지는데 그게아니라
/// 글자랑 똑같이 법 통일해서 가로가 작아지도록」. ↩️It shrank WHOLE with a
/// tight cell — the type fitted to the cell, under every cell narrower
/// than 14px, times 0.225 — on the reading that 「a circle cannot narrow on
/// one axis the way a word does」 (D39-2). It can: narrowed, a disc is the
/// stadium [inbetweenMarkShape] draws.
///
/// It keeps to its cell at every zoom (I-22: the ten-minute floor's cells
/// are an eighth of a pixel) — it is what lets the tile that holds the cell
/// be the only one that draws it.
Size timelineInbetweenMarkSize(double fontSize, {required Size cell}) {
  final across = fontSize * 0.45;
  return Size(math.min(across, cell.width), math.min(across, cell.height));
}

/// The timesheet's in-between mark: the small dot the sheet already drew
/// inside blocks, now on an unnamed drawing's head too (유저 2026-09-24:
/// 「타임시트패널에서 동그라미는 작은걸로 통일」). ↩️The head printed the mark as
/// its 10px cel-number text, about twice across.
const double timesheetInbetweenMarkRadius = 2.8;

/// How wide the line of mark 1, the hollow ○ (I-130: 「속이 빈 그냥 선으로
/// 된 원」), is drawn inside its box — on every surface, as its box is.
const double inbetweenMarkRingWidth = 1.0;

/// Where an in-between mark stands and the box it fills.
typedef InbetweenMarkPlace = ({Offset center, Size size});

/// The shape of a mark that fills [place]: a disc in a square box, and in a
/// box narrowed on one axis the stadium a rounded rect as round as it is
/// narrow makes — the one shape the tiles bake, filled for mark 2
/// (`TimelineGridTileOpWriter.rrectFill`) and ringed for mark 1 (its
/// `rrectRing`), so a tile and the classic pass draw one mark.
RRect inbetweenMarkShape(InbetweenMarkPlace place) => RRect.fromRectAndRadius(
  Rect.fromCenter(
    center: place.center,
    width: place.size.width,
    height: place.size.height,
  ),
  Radius.circular(place.size.shortestSide / 2),
);

/// The in-between mark's ops ([InbetweenMarkOps.inbetweenMark]).
extension InbetweenMarkOps on TimelineGridTileOpWriter {
  /// ⛔SECOND: `HeadRingOps.headRing` (`head_ring.dart`, I-185) writes a
  /// head's ring the same way — see there. Two, so not merged.
  ///
  /// [mark] in [place] as the grid's ops, in [color], written in the device
  /// [pixels] — the mark a tile bakes, and the one a row draws where its tile
  /// is not up ([paintTimelineGridShapes]), from the same span's start: the
  /// same bytes. The shape is [inbetweenMarkShape]'s, a rounded rect as round
  /// as it is narrow — mark 1 ringed [inbetweenMarkRingWidth] wide, mark 2
  /// filled.
  ///
  /// 🗣️Card a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-
  /// behind-their-labels Q3 「CPU 판은 그 프레임에 그려야 하는 것(대신 그리기 ·
  /// 손잡이)만 — 두 쪽을 같은 바이트로 핀」 (유저 2026-11-26). ↩️A row's untiled
  /// stretch drew its marks with [paintInbetweenMark], a second rounding of
  /// the disc its tile rounds.
  void inbetweenMark(
    InbetweenMark mark,
    InbetweenMarkPlace place, {
    required Color color,
    required TimelineGridPixels pixels,
  }) {
    final (:origin, devicePixelRatio: dpr) = pixels;
    final disc = Rect.fromCenter(
      center: (place.center - origin) * dpr,
      width: place.size.width * dpr,
      height: place.size.height * dpr,
    );
    final rgba = timelineGridPackRgba(color);
    switch (mark) {
      case InbetweenMark.one:
        rrectRing(
          (
            x: disc.left,
            y: disc.top,
            width: disc.width,
            height: disc.height,
            radius: disc.shortestSide / 2,
            cornerMask: 15,
          ),
          lineWidth: inbetweenMarkRingWidth * dpr,
          openMask: 0,
          rgba: rgba,
        );
      case InbetweenMark.two:
        rrectFill(
          disc.left,
          disc.top,
          disc.width,
          disc.height,
          disc.shortestSide / 2,
          15,
          rgba,
        );
    }
  }
}

/// The drawer of an in-between mark on a surface no tile shows (the flip
/// window, the folded strip, the sheet) — a mark is one shape wherever it
/// stands and whatever put it there (a dot inside a block, a drawing with
/// no cel number: one kind of mark, 유저 2026-09-24): mark 1 its ring
/// [inbetweenMarkRingWidth] wide, mark 2 filled. A row's marks are the
/// grid's ([InbetweenMarkOps.inbetweenMark]): Q3 keeps the CPU raster to what stands in
/// for a tile and to the grips.
///
/// It is drawn, not printed: a font's ● sits where the face puts it — BIZ's
/// was a size and a baseline of its own — and a circle is where its centre is.
void paintInbetweenMark(
  Canvas canvas,
  InbetweenMark mark,
  InbetweenMarkPlace place,
  Color color,
) {
  final shape = inbetweenMarkShape(place);
  final paint = Paint()..color = color;
  final hole = shape.deflate(inbetweenMarkRingWidth);
  switch (mark) {
    // A box no wider than its line twice over is all line: the tile's ring
    // leaves it no hole either (`_ringHoleOf`), and a hole past its own
    // edges is no shape to cut.
    case InbetweenMark.one when hole.width > 0 && hole.height > 0:
      canvas.drawDRRect(shape, hole, paint);
    case InbetweenMark.one || InbetweenMark.two:
      canvas.drawRRect(shape, paint);
  }
}
