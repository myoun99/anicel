import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:gpu_engine/gpu_engine.dart' show gpuGridDrawnOnCpu;

import '../../core/lru.dart';
import '../../core/sync_image_upload.dart';
import '../../native/lost_screen.dart' show ScreenStandsSeen;
import '../layout/device_grid.dart';
import 'axis_turn.dart'
    show endAcross, endAlong, rectAlong, startAcross, startAlong;
import 'timeline_frame_coordinate_policy.dart' show timelineFrameEdgeOnTheGrid;
import 'timeline_grid_tile_ops.dart';

/// The device pixels a grid op stream is written in: [devicePixelRatio] to
/// a logical pixel, counted from [origin] on the canvas — a tile's from its
/// span's start ([timelineGridPixelsFrom] for a shape of its own).
typedef TimelineGridPixels = ({Offset origin, double devicePixelRatio});

/// The device pixels a shape in [box] is counted on when no paper tells
/// them: from the device pixel its box starts in.
TimelineGridPixels timelineGridPixelsFrom(Rect box, double devicePixelRatio) {
  final dpr = devicePixelRatio;
  return (
    origin: Offset(
      (box.left * dpr).floorToDouble() / dpr,
      (box.top * dpr).floorToDouble() / dpr,
    ),
    devicePixelRatio: dpr,
  );
}

/// [rect] in a shape's own pixels ([TimelineGridPixels]), with its edges
/// along the frames on those device pixels as every block's edge is painted
/// ([timelineFrameEdgeOnTheGrid]): two blocks that meet meet on one column
/// of them, where a key block's B5FDB0 was parted by C3FBBF · C8FCC4
/// (measured 12-03 at 1.25 and 1.5). Across the frames nothing meets it,
/// and it is left as it was laid.
///
/// A block's paper and its grips alike: 🗣️F-604, a grip is its paper's
/// corner, inked, 「by one coordinate and one rounding」. ↩️The paper alone
/// stood on the grid, and where a block's edge fell between two device
/// pixels its grip stood half of one off it, a column of ink half over the
/// next block's paper (cut-blocks-need-a-line-between-them ②, 검증/서피스
/// 12-03: 「391% 에서는 FDFBF5 + CECDC8 두 픽셀」).
Rect timelineTileBoxOnTheGrid(
  Rect rect,
  DeviceGrid grid, {
  required Axis axis,
  required double cellExtent,
}) {
  double along(double edge) =>
      timelineFrameEdgeOnTheGrid(edge, cellExtent, grid);
  return rectAlong(
    axis,
    along: (
      from: along(startAlong(axis, rect)),
      to: along(endAlong(axis, rect)),
    ),
    across: (from: startAcross(axis, rect), to: endAcross(axis, rect)),
  );
}

/// 🚨THE ONE WAY A FRAME DRAWS THE GRID'S SHAPES ITSELF — a block's paper
/// while its tile is not up, and a grip: [write]'s op stream, in the device
/// [pixels], drawn on the engine's CPU over the pixels [box] reaches and
/// laid there in this frame. The stream and the bytes
/// are those the grid's pass draws a tile of
/// (rust/src/kernels/timeline/grid/cpu.rs, held to the pass over 600 random
/// tiles), so a stand-in drawn from its span's start is its tile, pixel for
/// pixel.
///
/// 🗣️Card a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-
/// behind-their-labels, Q1 「블록 꼴의 래스터를 엔진의 CPU 한 벌로」 (유저
/// 2026-11-25) and Q3 「타일은 GPU 셰이더로 되돌리고, CPU 판은 그 프레임에
/// 그려야 하는 것(대신 그리기 · 손잡이)만 — 두 쪽을 같은 바이트로 핀」
/// (2026-11-26). ↩️Dart's Path and drawRRect drew these, a second rounding
/// of every corner the pass rounds, and the two parted at the edges (F-604).
void paintTimelineGridShapes(
  Canvas canvas, {
  required Rect box,
  required TimelineGridPixels pixels,
  required void Function(TimelineGridTileOpWriter writer) write,
}) {
  final (:origin, devicePixelRatio: dpr) = pixels;
  final left = ((box.left - origin.dx) * dpr).floor();
  final top = ((box.top - origin.dy) * dpr).floor();
  final width = ((box.right - origin.dx) * dpr).ceil() - left;
  final height = ((box.bottom - origin.dy) * dpr).ceil() - top;
  if (width <= 0 || height <= 0) {
    return;
  }
  final writer = TimelineGridTileOpWriter();
  write(writer);
  if (writer.wordCount == 0) {
    return;
  }
  final ops = writer.build();
  debugGridShapesWritten?.add((ops: ops, pixels: pixels));
  // With its clear rim ([_rim]) round it.
  _drawn.lay(
    canvas,
    _Asked(left, top, width, height, ops),
    onto: Rect.fromLTWH(
      origin.dx + (left - _rim) / dpr,
      origin.dy + (top - _rim) / dpr,
      (width + 2 * _rim) / dpr,
      (height + 2 * _rim) / dpr,
    ),
  );
}

/// The clear device pixels a picture of [paintTimelineGridShapes] is laid
/// with round what its box reaches.
///
/// 🚨SO WHERE A FRAME LAYS IT, NO PIXEL OF ITS IS COVERED IN PART (card
/// a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-behind-their-
/// labels, 검증 t12 at 0.9: a stand-in's block parted from its tile by
/// 8–31/255 down its left column and along its bottom row, nothing moved).
/// A picture stands on the canvas a fraction of a device pixel off the
/// view's wherever a span's start is — and moves with its row's layer on a
/// scroll it is not painted again for — so its edge cuts a pixel, and the
/// compositor covers that pixel in part and mixes it with what lies under.
/// The screen lays a tile on the pixels whose centres it holds, each one
/// wholly (lay.wgsl). Rimmed, every pixel of the box's is wholly in the
/// picture wherever it stands, sampled as the screen samples it, and the
/// pixel its edge cuts is of the rim — clear, so mixing it changes nothing.
const _rim = 1;

/// Each stream [paintTimelineGridShapes] drew and the pixels it was written
/// in, in order, while a test holds a list here: what a painter asked the
/// raster for.
@visibleForTesting
List<({Int32List ops, TimelineGridPixels pixels})>? debugGridShapesWritten;

final _drawn = _CpuPictures();

/// What the shapes a frame draws itself keep ([paintTimelineGridShapes]),
/// for the memory census.
abstract final class TimelineGridShapes {
  /// The bytes of the pictures kept to be laid again.
  static int get keptShapeBytes => _drawn.bytes;

  /// How many pictures have been drawn on the CPU — the work [_drawn]
  /// saves, read by the test that pins it.
  @visibleForTesting
  static int get debugPicturesDrawn => _CpuPictures._drawnCount;
}

/// What a picture was drawn of: its window of the stream's pixels and the
/// stream — all its bytes are of these.
final class _Asked {
  _Asked(this.x, this.y, this.width, this.height, this.ops)
    : hashCode = Object.hash(x, y, width, height, Object.hashAll(ops));

  final int x;
  final int y;
  final int width;
  final int height;
  final Int32List ops;

  @override
  final int hashCode;

  int get size => (width + 2 * _rim) * (height + 2 * _rim) * 4;

  @override
  bool operator ==(Object other) {
    if (other is! _Asked ||
        other.hashCode != hashCode ||
        other.x != x ||
        other.y != y ||
        other.width != width ||
        other.height != height ||
        other.ops.length != ops.length) {
      return false;
    }
    for (var at = 0; at < ops.length; at += 1) {
      if (other.ops[at] != ops[at]) {
        return false;
      }
    }
    return true;
  }
}

/// The pictures drawn last, by what they were drawn of ([_Asked]): a grip
/// the storyboard's chrome lays at every scroll step stands where it stood
/// against its own device pixels, the same words a cell along, and is the
/// picture drawn before.
///
/// ⚠️Mine: [_mostBytes] — a grip is a kilobyte; a stand-in, a span's
/// width, is drawn once while its tile is cold and kept only while it fits.
/// A screen that stands again in a context made anew lets every one go, as
/// the door asks again then ([pictureOf]).
final class _CpuPictures {
  static const _mostBytes = 1 << 20;

  /// The bounded cache's one order ([Lru]), by the bytes of what it keeps.
  /// ↩️A map written out as one, taken out and put back on every lay
  /// (F-658, 2026-12-09).
  final _kept = Lru<_Asked, ui.Image>(
    limit: () => _mostBytes,
    costOf: (image) => image.width * image.height * 4,
    letGo: (_, image) => image.dispose(),
  );
  final _stands = ScreenStandsSeen();

  /// The bytes of the pictures kept.
  int get bytes => _kept.held;

  void lay(Canvas canvas, _Asked asked, {required Rect onto}) {
    if (_stands.stoodSince) {
      for (final image in _kept.values) {
        image.dispose();
      }
      _kept.clear();
    }
    final kept = _kept.use(asked);
    final image = kept ?? _pictureOf(asked);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      onto,
      // A 1:1 blit: a picture's pixel is a device pixel where it is laid.
      Paint()..filterQuality = FilterQuality.none,
    );
    if (kept != null) {
      return;
    }
    if (asked.size > _mostBytes) {
      image.dispose();
      return;
    }
    _kept.keep(asked, image);
  }

  static int _drawnCount = 0;

  /// The raster's pixels of [asked], with its clear rim round them — made a
  /// picture from the bytes the engine drew them in, rim and all.
  static ui.Image _pictureOf(_Asked asked) {
    _drawnCount += 1;
    return gpuGridDrawnOnCpu(
      asked.ops,
      x: asked.x,
      y: asked.y,
      width: asked.width,
      height: asked.height,
      rim: _rim,
      read: (rimmed) => pictureOf(
        StraightRgbaRows.given(
          rimmed,
          asked.width + 2 * _rim,
          asked.height + 2 * _rim,
        ),
      ),
    );
  }
}
