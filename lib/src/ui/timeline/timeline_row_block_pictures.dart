import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../models/layer.dart';
import '../../models/track_frame_range.dart' show frameRangesOverlap;
import '../layout/device_grid.dart';
import '../panel_picture_paint.dart' show panelSlotIn, panelStripBandOf;
import 'axis_turn.dart' show extentAlong, rectAlong;
import 'memo_token.dart' show ByMap;
import 'row_picture.dart';
import 'timeline_beat_lines.dart' show timelineRowPaperExtent;
import 'timeline_frame_geometry.dart';
import 'timeline_row_run_labels_painter.dart' show timelineRowBlocks;

/// A big drawing row's frame blocks in THUMBNAIL MODE: each block's strip —
/// what its two bands leave, as a cut block's
/// ([panelStripBandOf]) — a plate with the cel the
/// block shows in it, held to its start, as the row's rail shows the cel it
/// stands on ([paintRowPicture]).
///
/// 🗣️I-187-Q14 (유저 2026-12-02, X1 「X시트도 썸네일 모드」): down an
/// X-sheet's big column by the same code, turned by its [axis] — the strip
/// between the column's two bands, each block held to its top.
///
/// 🗣️I-187 (유저 2026-12-02): 걸음 3 「블록 그림(컷 블록과 같은 코드)」 —
/// Q4 「컷 블록과 완벽히 같은 상태」 · 「프레임은 왼쪽에 딱붙게」 · Q11 E1
/// 「캔버스 크기 체크무늬(TVP 처럼)」. The strip stands in from the block's
/// two ends by the cut block's parting ([panelSlotIn]): there the block's
/// paper, laid under it with the rest of the row, shows as the cut block's
/// band does — one panel, the whole block.
///
/// Laid over the row's cells rather than baked with them: a picture lands
/// when it is drawn, long after the tiles are (the panels' store,
/// [RowPictures.noticesFor]).
///
/// A block shows the cel its layer shows where the block starts
/// ([RowPictures.at]) — the one cel a block holds — and so never waits on
/// the cursor ([RowPictures.cursor]). A row that shows no cel draws
/// nothing here.
class TimelineRowBlockPicturesPainter extends CustomPainter {
  TimelineRowBlockPicturesPainter({
    required this.layer,
    required this.geometry,
    required this.crossAxisExtent,
    required this.axis,
    required this.pictures,
    required this.plate,
    required this.devicePixelRatio,
    this.windowBucket,
  }) : super(
         repaint: Listenable.merge([
           timelineFrameDrawing(geometry),
           ?windowBucket,
           pictures.noticesFor(layer.id),
         ]),
       );

  /// The layer the row shows — its blocks, and whose cels they show.
  final Layer layer;

  /// The LIVE frame-axis geometry: a zoom step repaints this painter.
  final TimelineFrameGeometryHandle geometry;

  final double crossAxisExtent;

  /// The axis the row's frames run along: across a timeline's row, down an
  /// X-sheet's column.
  final Axis axis;
  final RowPictures pictures;

  /// The strip's plate — a cut block's (`StoryboardCutBlocksPainter`).
  final Color plate;

  final double devicePixelRatio;

  /// The row's scroll window, as its cells take it: a paint draws the
  /// blocks the window can show.
  final ValueListenable<int>? windowBucket;

  @override
  void paint(Canvas canvas, Size size) {
    final screen = canvas.getTransform();
    final grid = DeviceGrid(devicePixelRatio);
    final band = panelStripBandOf(
      timelineRowPaperExtent(crossAxisExtent),
      grid: grid,
    );
    if (band.height <= 0) {
      return;
    }
    final across = (from: band.top, to: band.top + band.height);
    final frames = geometry.value;
    final window = frames.rowDrawnFrames(windowBucket);
    final shownHeight = band.height * devicePixelRatio;
    final platePaint = Paint()..color = plate;
    for (final (start, length) in timelineRowBlocks(layer)) {
      final end = start + length;
      if (!frameRangesOverlap(
        start,
        end,
        window.startIndex,
        window.endIndexExclusive,
      )) {
        continue;
      }
      final now = pictures.at(layer.id, start, shownHeight: shownHeight);
      if (now == null) {
        continue;
      }
      final span = (from: frames.edgeAt(start), to: frames.edgeAt(end));
      final slot = panelSlotIn(
        rectAlong(axis, along: span, across: across),
        span,
        axis: axis,
        grid: grid,
      );
      if (extentAlong(axis, slot.size) <= 0) {
        continue;
      }
      canvas.drawRect(slot, platePaint);
      paintRowPicture(canvas, now, slot, screen: screen);
    }
  }

  // Something to look at, not to press: a press on a block goes on to the
  // cells and the gestures it lies over.
  @override
  bool? hitTest(Offset position) => false;

  @override
  // Geometry, the window and a landed picture are absent on purpose — they
  // arrive through `repaint`. The layer by what this reads of it: which
  // blocks it holds and which cel each shows ([timelineRowBlocks]).
  bool shouldRepaint(TimelineRowBlockPicturesPainter old) =>
      old.layer.id != layer.id ||
      ByMap(old.layer.timeline) != ByMap(layer.timeline) ||
      old.crossAxisExtent != crossAxisExtent ||
      old.axis != axis ||
      old.pictures != pictures ||
      old.plate != plate ||
      old.devicePixelRatio != devicePixelRatio ||
      old.windowBucket?.value != windowBucket?.value;
}
