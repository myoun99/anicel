import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Rect;

import '../../core/argb_channels.dart';

/// The grid-tile op stream (UI-R18 O7 / R18-T T1): the timeline frame
/// grids describe a tile's contents as a flat int32 word list — flat
/// rect fills, hairlines, rounded boxes and A8-atlas glyph blits, which
/// is the WHOLE post-O1 cell visual language — and the GPU engine's grid
/// pass draws it (packages/gpu_engine/rust/src/kernels/timeline/grid),
/// whose shader is the one source of truth for the semantics.
/// ↩️The C `qa_grid_raster_tile` rastered it, pinned byte for byte to a
/// Dart reference, until grid-on-the-engine ⑥.
///
/// OP colors pack as memory-order RGBA words (r | g<<8 | b<<16 | a<<24),
/// STRAIGHT alpha. A tile is drawn over clear, and kept straight
/// (`GpuGridPicture`).
abstract final class TimelineGridTileOp {
  static const int fillRect = 1;
  static const int hline = 2;
  static const int vline = 3;
  static const int glyph = 4;

  /// The rounded-rect fill (T2, the cell BLOCK chrome): every geometry field
  /// is 24.8 fixed point (pixels * 256 — [q8]) so fractional-zoom cell
  /// rects ride sub-pixel; corner mask bit0=TL, bit1=TR, bit2=BL,
  /// bit3=BR (unset corners square). AA from the rounded-box SDF.
  static const int rrectFill = 5;

  /// The rounded-rect RING (I-129, 2026-10-25: an EMPTY block's outline —
  /// the export Cels tab's hollow block, on the timeline's blocks): the
  /// [rrectFill] coverage of the box less that of the box a line width in
  /// from each side, its corners that much tighter. Its open mask names
  /// the sides it leaves OPEN ([sideLeft]…): a block a tile's span cuts
  /// runs on into the next tile, which must not see a seam there.
  ///
  /// ↩️6 was the per-cell block border's STROKE once: D32/D38 (2026-08-18)
  /// made that border transparent for good, and the op left the writer,
  /// the Dart reference and the C engine together with the substrate
  /// rewrite of 2026-09-24.
  static const int rrectRing = 6;

  /// A block's edge GRIP (F-604, 2026-11-17): the right triangle in one
  /// corner of its box — [cornerMask] names that corner by one bit — its legs
  /// on the box's sides there, that corner cut by the paper's own circle
  /// (`writeBlockEdgeGrip`, `timeline_exposure_comma_drag_handle.dart`).
  /// x, y, w, h, the paper's corner and the round end's bleed are 24.8 fixed
  /// point, as [rrectFill]'s.
  ///
  /// 🗣️F-604 (유저 2026-11-16): 「밑의 블록의 오른쪽위 엣지 위에 블록 공간이
  /// 보임 … 근본/구조적으로해결」. The grip was the chrome's, drawn by Flutter
  /// where the block stands, and its paper the tile's, laid on whole device
  /// pixels: two roundings of one corner, a pixel apart at a fractional
  /// ratio, and apart again while a zoom stretched the tiles. Baked with its
  /// paper, it is laid as its paper is.
  static const int grip = 7;

  /// A head's TRIANGLE RING (I-185, 2026-12-04: a reference drawing's mark 2
  /// round its cel number): the triangle standing in its box — its tip at
  /// the middle of the box's top, its foot the box's bottom — less the one
  /// its three sides make a line width in. x, y, w, h and the line are 24.8
  /// fixed point, as [rrectFill]'s.
  static const int triangleRing = 8;

  static const int cornerTopLeft = 1;
  static const int cornerTopRight = 2;
  static const int cornerBottomLeft = 4;
  static const int cornerBottomRight = 8;

  static const int sideLeft = 1;
  static const int sideTop = 2;
  static const int sideRight = 4;
  static const int sideBottom = 8;
}

/// A rounded rect in PIXELS as the op stream states it: [cornerMask] picks
/// which corners take [radius] (bit0=TL, bit1=TR, bit2=BL, bit3=BR).
typedef TimelineGridRRect = ({
  double x,
  double y,
  double width,
  double height,
  double radius,
  int cornerMask,
});

/// Pixels → the op stream's 24.8 fixed-point word.
int timelineGridQ8(double pixels) => (pixels * 256).round();

/// A rounded box's [width], [height] and [radius] as the stream's q8 words.
///
/// ⛔A CORNER THE GPU ENGINE'S GRID PASS REFUSES IS REFUSED HERE, where the
/// op is written — the corner the box takes, its radius or half its
/// narrower side where that is less, past 64 pixels or below square
/// (`kernels/timeline/grid/mod.rs`, `MOST_RADIUS_Q9`: the pass refuses the
/// whole stream rather than draw a smaller corner, and asks the writer to
/// refuse first). Throws [ArgumentError].
(int, int, int) _cornered(double width, double height, double radius) {
  final (w, h, r) = (
    timelineGridQ8(width),
    timelineGridQ8(height),
    timelineGridQ8(radius),
  );
  // In q9, as the pass reads it.
  final corner = math.min(2 * r, math.min(w, h));
  if (r < 0 || corner > _mostCornerQ9) {
    throw ArgumentError(
      'a corner of $radius px on a box $width px wide and $height px high: '
      'the grid takes none below square and none past 64 px',
    );
  }
  return (w, h, r);
}

const int _mostCornerQ9 = 1 << 15;

/// The longest side a grip's box may have, in q9 (8192 pixels) — the grid
/// pass's own bound (`MOST_GRIP_SIDE_Q9`, `kernels/timeline/grid/mod.rs`).
const int _mostGripSideQ9 = 1 << 22;

/// The widest line a triangle ring may draw, in q9 (64 pixels) — the grid
/// pass's own bound (`MOST_LINE_Q9`, `kernels/timeline/grid/mod.rs`).
const int _mostLineQ9 = 1 << 15;

/// Packs a straight-alpha color into the op stream's RGBA word.
int timelineGridPackRgba(Color color) {
  final argb = color.toARGB32();
  return argbRed(argb) |
      (argbGreen(argb) << 8) |
      (argbBlue(argb) << 16) |
      (argbAlpha(argb) << 24);
}

/// Grow-only builder for one tile's op stream.
class TimelineGridTileOpWriter {
  final List<int> _words = <int>[];

  int get wordCount => _words.length;

  void fillRect(int x, int y, int width, int height, int rgba) {
    _words
      ..add(TimelineGridTileOp.fillRect)
      ..add(x)
      ..add(y)
      ..add(width)
      ..add(height)
      ..add(rgba);
  }

  /// A horizontal line [length] long, [thickness] tall.
  void hline(int x, int y, int length, int thickness, int rgba) {
    _words
      ..add(TimelineGridTileOp.hline)
      ..add(x)
      ..add(y)
      ..add(length)
      ..add(thickness)
      ..add(rgba);
  }

  /// A vertical line [length] tall, [thickness] wide.
  void vline(int x, int y, int length, int thickness, int rgba) {
    _words
      ..add(TimelineGridTileOp.vline)
      ..add(x)
      ..add(y)
      ..add(length)
      ..add(thickness)
      ..add(rgba);
  }

  /// A filled rounded rect; geometry in PIXELS (converted to q8 here),
  /// [cornerMask] picks which corners round.
  void rrectFill(
    double x,
    double y,
    double width,
    double height,
    double radius,
    int cornerMask,
    int rgba,
  ) {
    final (w, h, r) = _cornered(width, height, radius);
    _words
      ..add(TimelineGridTileOp.rrectFill)
      ..add(timelineGridQ8(x))
      ..add(timelineGridQ8(y))
      ..add(w)
      ..add(h)
      ..add(r)
      ..add(cornerMask)
      ..add(rgba);
  }

  /// [box]'s ring [lineWidth] wide inside it (converted to q8 here),
  /// leaving open the sides [openMask] names
  /// ([TimelineGridTileOp.rrectRing]).
  void rrectRing(
    TimelineGridRRect box, {
    required double lineWidth,
    required int openMask,
    required int rgba,
  }) {
    final (w, h, r) = _cornered(box.width, box.height, box.radius);
    _words
      ..add(TimelineGridTileOp.rrectRing)
      ..add(timelineGridQ8(box.x))
      ..add(timelineGridQ8(box.y))
      ..add(w)
      ..add(h)
      ..add(r)
      ..add(box.cornerMask)
      ..add(timelineGridQ8(lineWidth))
      ..add(openMask)
      ..add(rgba);
  }

  /// A grip in [box] (PIXELS, converted to q8 here), its right angle in the
  /// corner [cornerMask] names, cut by the paper's corner and its round end
  /// the bleed wider ([round]; [TimelineGridTileOp.grip]).
  ///
  /// ⛔A GRIP THE GPU ENGINE'S GRID PASS REFUSES IS REFUSED HERE, as
  /// [rrectFill]'s corner is: a side of 8192 pixels or more, a corner below
  /// square or past 64, a bleed below none, or a mask naming no one corner.
  /// Throws [ArgumentError].
  void grip(
    Rect box, {
    required ({double paperCorner, double bleed}) round,
    required int cornerMask,
    required int rgba,
  }) {
    final (:paperCorner, :bleed) = round;
    final (w, h) = (timelineGridQ8(box.width), timelineGridQ8(box.height));
    final r = timelineGridQ8(paperCorner);
    final b = timelineGridQ8(bleed);
    if (2 * w >= _mostGripSideQ9 ||
        2 * h >= _mostGripSideQ9 ||
        r < 0 ||
        2 * r > _mostCornerQ9 ||
        b < 0 ||
        !const {1, 2, 4, 8}.contains(cornerMask)) {
      throw ArgumentError(
        'a grip $box with a corner of $paperCorner px, a bleed of $bleed '
        'px, in corner $cornerMask: the grid takes none of 8192 px or more '
        'across, no corner below square or past 64 px, no bleed below none, '
        'one corner',
      );
    }
    _words
      ..add(TimelineGridTileOp.grip)
      ..add(timelineGridQ8(box.left))
      ..add(timelineGridQ8(box.top))
      ..add(w)
      ..add(h)
      ..add(r)
      ..add(b)
      ..add(cornerMask)
      ..add(rgba);
  }

  /// The triangle ring in [box] (PIXELS, converted to q8 here), its sides
  /// [lineWidth] wide inside it ([TimelineGridTileOp.triangleRing]).
  ///
  /// ⛔A TRIANGLE THE GPU ENGINE'S GRID PASS REFUSES IS REFUSED HERE, as a
  /// grip is: a side of 8192 pixels or more, or a line below none or past
  /// 64 pixels (`MOST_LINE_Q9`, `kernels/timeline/grid/mod.rs`). Throws
  /// [ArgumentError].
  void triangleRing(
    Rect box, {
    required double lineWidth,
    required int rgba,
  }) {
    final (w, h) = (timelineGridQ8(box.width), timelineGridQ8(box.height));
    final line = timelineGridQ8(lineWidth);
    if (2 * w >= _mostGripSideQ9 ||
        2 * h >= _mostGripSideQ9 ||
        line < 0 ||
        2 * line > _mostLineQ9) {
      throw ArgumentError(
        'a triangle $box with a line of $lineWidth px: the grid takes none '
        'of 8192 px or more across, and no line below none or past 64 px',
      );
    }
    _words
      ..add(TimelineGridTileOp.triangleRing)
      ..add(timelineGridQ8(box.left))
      ..add(timelineGridQ8(box.top))
      ..add(w)
      ..add(h)
      ..add(line)
      ..add(rgba);
  }

  /// Blits a [width]x[height] window of the A8 atlas at (atlasX, atlasY)
  /// to (destX, destY), tinted by [rgba] (atlas coverage scales its
  /// alpha).
  void glyph(
    int destX,
    int destY,
    int atlasX,
    int atlasY,
    int width,
    int height,
    int rgba,
  ) {
    _words
      ..add(TimelineGridTileOp.glyph)
      ..add(destX)
      ..add(destY)
      ..add(atlasX)
      ..add(atlasY)
      ..add(width)
      ..add(height)
      ..add(rgba);
  }

  /// The ops another writer built, written on after these.
  void append(Int32List ops) => _words.addAll(ops);

  Int32List build() => Int32List.fromList(_words);
}
