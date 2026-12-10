import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart' show ColorScheme;
import 'package:flutter/widgets.dart';

import '../../models/layer.dart';
import '../../models/track_frame_range.dart' show frameRangesOverlap;
import '../layout/device_grid.dart';
import '../panel_picture_paint.dart' show panelSlotIn, panelStripBandOf;
import 'axis_turn.dart'
    show
        endAcross,
        extentAcross,
        extentAlong,
        rectAlong,
        startAcross,
        startAlong;
import 'memo_token.dart' show ByMap;
import 'row_picture.dart';
import 'timeline_beat_lines.dart' show timelineRowPaperExtent;
import 'timeline_cell_style.dart' show storyboardCutBlockBackgroundColor;
import 'timeline_frame_geometry.dart';
import 'timeline_row_run_labels_painter.dart' show timelineRowBlocks;

/// A big drawing row's frame blocks in THUMBNAIL MODE: each block's strip —
/// what its two bands leave, as a cut block's
/// ([panelStripBandOf]) — a plate with the cel the
/// block shows in it, held to its start, as the row's rail shows the cel it
/// stands on ([paintRowPicture]), as tall as the strip and cropped where the
/// block ends ([_roomHeldAcross]).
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
    required this.colorScheme,
    required this.hovered,
    required this.devicePixelRatio,
    this.windowBucket,
  }) : super(
         repaint: Listenable.merge([
           timelineFrameDrawing(geometry),
           ?windowBucket,
           pictures.noticesFor(layer.id),
           hovered,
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

  /// What the strip's plate is coloured from — a cut block's, by the one
  /// colour law (`StoryboardCutBlocksPainter`,
  /// [storyboardCutBlockBackgroundColor]).
  final ColorScheme colorScheme;

  /// The block the pointer is over, by its start (`BlockHoverRegion`): its
  /// plate is a hovered cut block's (F-667).
  final ValueListenable<int?> hovered;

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
    final hoveredStart = hovered.value;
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
      final plate = Paint()
        ..color = storyboardCutBlockBackgroundColor(
          colorScheme,
          hovered: start == hoveredStart,
        );
      canvas
        ..drawRect(slot, plate)
        ..save()
        ..clipRect(slot);
      paintRowPicture(
        canvas,
        now,
        _roomHeldAcross(now.canvas, slot, axis),
        screen: screen,
      );
      canvas.restore();
    }
  }

  /// The room a block's picture fills: its [slot] across, and along as far
  /// as the picture of [canvas]'s shape runs at that size — the slot crops
  /// what runs past its end.
  ///
  /// 🗣️F-639 (유저 2026-12-03): 「블록의 썸네일은 코마 줄여서 공간없을때
  /// 비율유지하면서 같이 줄이지말고, 세로길이 유지한채로 가로만 잘리도록.
  /// 이부분은 컷블록이랑 다른규칙.」 ↩️It was the slot itself, the whole
  /// picture made smaller in a short block as a cut block's is
  /// ([panelPictureIn], F-356) — I-187-Q4 「컷 블록과 완벽히 같은 상태」.
  ///
  /// ⚠️Down an X-sheet's column the same, turned by [axis]: the column's
  /// width held and its length cropped — my reading of the user's words,
  /// said of the timeline's row.
  static Rect _roomHeldAcross(Size canvas, Rect slot, Axis axis) {
    if (canvas.width <= 0 || canvas.height <= 0) {
      return slot;
    }
    final across = extentAcross(axis, slot.size);
    final runs = switch (axis) {
      Axis.horizontal => across * canvas.width / canvas.height,
      Axis.vertical => across * canvas.height / canvas.width,
    };
    final start = startAlong(axis, slot);
    return rectAlong(
      axis,
      along: (
        from: start,
        to: start + math.max(extentAlong(axis, slot.size), runs),
      ),
      across: (from: startAcross(axis, slot), to: endAcross(axis, slot)),
    );
  }

  // Something to look at, not to press: a press on a block goes on to the
  // cells and the gestures it lies over.
  @override
  bool? hitTest(Offset position) => false;

  @override
  // Geometry, the window, a landed picture and the hover are absent on
  // purpose — they arrive through `repaint`. The layer by what this reads of it: which
  // blocks it holds and which cel each shows ([timelineRowBlocks]).
  bool shouldRepaint(TimelineRowBlockPicturesPainter old) =>
      old.layer.id != layer.id ||
      ByMap(old.layer.timeline) != ByMap(layer.timeline) ||
      old.crossAxisExtent != crossAxisExtent ||
      old.axis != axis ||
      old.pictures != pictures ||
      old.colorScheme != colorScheme ||
      old.hovered != hovered ||
      old.devicePixelRatio != devicePixelRatio ||
      old.windowBucket?.value != windowBucket?.value;
}
