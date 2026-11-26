import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:gpu_engine/gpu_engine.dart' show gpuGridDrawnOnCpu;

import '../../core/sync_image_upload.dart';
import '../../native/lost_screen.dart' show ScreenStandsSeen;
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
  _drawn.lay(
    canvas,
    _Asked(left, top, width, height, ops),
    onto: Rect.fromLTWH(
      origin.dx + left / dpr,
      origin.dy + top / dpr,
      width / dpr,
      height / dpr,
    ),
  );
}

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
  static int get keptShapeBytes => _drawn._bytes;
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

  int get size => width * height * 4;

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

  final _kept = <_Asked, ui.Image>{};
  var _bytes = 0;
  final _stands = ScreenStandsSeen();

  void lay(Canvas canvas, _Asked asked, {required Rect onto}) {
    if (_stands.stoodSince) {
      _letGoOf(_kept.length);
    }
    final kept = _kept.remove(asked);
    if (kept != null) {
      _bytes -= asked.size;
    }
    final image =
        kept ??
        pictureOf(
          StraightRgbaRows(
            gpuGridDrawnOnCpu(
              asked.ops,
              x: asked.x,
              y: asked.y,
              width: asked.width,
              height: asked.height,
            ),
            asked.width,
            asked.height,
          ),
        );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, asked.width.toDouble(), asked.height.toDouble()),
      onto,
      // A 1:1 blit: a picture's pixel is a device pixel where it is laid.
      Paint()..filterQuality = FilterQuality.none,
    );
    if (asked.size > _mostBytes) {
      image.dispose();
      return;
    }
    _kept[asked] = image;
    _bytes += asked.size;
    while (_bytes > _mostBytes) {
      _letGoOf(1);
    }
  }

  /// The [count] kept longest unasked, let go of.
  void _letGoOf(int count) {
    for (final asked in _kept.keys.take(count).toList()) {
      _kept.remove(asked)!.dispose();
      _bytes -= asked.size;
    }
  }
}
