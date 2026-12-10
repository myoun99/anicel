import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show gpuGridDrawnOnCpu;
import 'package:anicel/src/core/rgba_premultiply.dart'
    show premultipliedRgbaCopy;
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show timelineRowPaperExtent;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_handle.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineLayerRowHeight;
import 'package:anicel/src/ui/timeline/timeline_grid_shapes.dart'
    show TimelineGridShapes, paintTimelineGridShapes, timelineGridPixelsFrom;
import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart'
    show
        TimelineRowChromeResolver,
        TimelineRowEditChromePainter,
        TimelineRowGripTarget,
        timelineRowEditChromeModel;

import '../../helpers/grid_shapes_drawn.dart';

/// 🚨I-43 (유저 2026-09-23): the edge is a triangle in the block's corner —
/// 「프레임이름이랑 엣지 겹치는거나, 엣지끼리 겹치는거나, 코마텍스트랑 엣지랑
/// 겹치는 등의 문제 … 엣지를 삼각형으로 바꿔서 왼쪽아래, 오른쪽위에 두는것임.
/// 그러면 안겹치니까」.
///
/// The three non-collisions the user named are pinned here as geometry, on
/// every rung of the zoom ladder, together with 「보이는 것 = 잡는 것」: the
/// drawn triangle is its own hit box (유저 답 09-23, (가)).
void main() {
  const cross = timelineLayerRowHeight;
  // I-44: the grips sit on the PAPER, which stops short of the row seam the
  // grid sheet draws under the row.
  final paper = timelineRowPaperExtent(cross);
  const cells = [2.4, 3.0, 4.0, 8.0, 12.0, 14.0, 24.0, 48.0, 96.0];
  const blockLengths = [1, 2, 5, 20];
  const start = 3;

  TimelineFrameGeometry frames(double cell) => TimelineFrameGeometry(
    frameCellExtent: cell,
    frameStartIndex: 0,
    frameEndIndexExclusive: 1000,
  );

  Rect gripBox(
    TimelineBlockEdge edge, {
    required int length,
    required double cell,
    int from = start,
    Axis axis = Axis.horizontal,
  }) => timelineFrameSpanRect(
    timelineBlockEdgeGripPlacement(
      edge: edge,
      block: (startIndex: from, endIndexExclusive: from + length),
      // The rows hand the grip their PAPER (I-44).
      crossAxisExtent: paper,
    ),
    frames(cell),
    crossAxisExtent: cross,
    axis: axis,
  );

  // 🚨유저 2026-09-26: 「블록 이름 텍스트가 칸 넘어서 크기 지키는거마냥 크기
  // 최대한 지키게 … 1코마처럼 공간 부족하면 … 그냥 가로 1칸」 — the length
  // along the frame axis is 100%'s third of a cell (24px / 3) at every zoom.
  //
  // 🚨F-295 (유저 2026-10-05): 「지금 엄청 작은거있는데 최대한 크기
  // 유지하도록. 띠의 앞부분/끝부분 닿아도 아무문제없으니 그냥 닿게해서
  // 최대한 크기 유지하도록. 이는 프레임블록도 똑같이 법 통일」 — and as much
  // of that as the block has, in a block shorter than it. ↩️ONE CELL, until
  // then: of a block three cells long, a third of what it could have had.
  const grip = 8.0;
  double at(double cell, int frame) => timelineFrameEdge(frame, cell);
  // 🚨F-220: the block is the law's span.
  double alongFor(double cell, int length) {
    final block = at(cell, start + length) - at(cell, start);
    return block >= grip ? grip : block;
  }

  // Whether [p] is inside the right triangle a grip's op draws in [box],
  // before its round end: the legs on the box's sides at the block's corner
  // ([blockEdgeGripRightAngle]). The round only takes ink away (the grid's
  // own cases in rust/src/kernels/timeline/grid/tests.rs pin the shape).
  bool inTriangle(
    TimelineBlockEdge edge,
    Rect box,
    Offset p, {
    Axis axis = Axis.horizontal,
  }) {
    final corner = blockEdgeGripRightAngle(box, edge: edge, axis: axis);
    final u = (partAlong(axis, p) - partAlong(axis, corner)).abs();
    final v = (partAcross(axis, p) - partAcross(axis, corner)).abs();
    return box.contains(p) &&
        u / extentAlong(axis, box.size) + v / extentAcross(axis, box.size) <=
            1;
  }

  // The one grip op [write] wrote, as words.
  List<int> gripWritten(
    void Function(TimelineGridTileOpWriter writer) write,
  ) {
    final writer = TimelineGridTileOpWriter();
    write(writer);
    final ops = writer.build();
    expect(ops, hasLength(9));
    expect(ops[0], TimelineGridTileOp.grip);
    return ops;
  }

  bool apart(Rect a, Rect b) {
    final overlap = a.intersect(b);
    return overlap.width <= 0 || overlap.height <= 0;
  }

  test('the box is 100%\'s size along — the whole block in a block shorter '
      'than it — and half the row across, in the block corner — the start '
      'edge far, the end edge near, on both axes', () {
    for (final cell in cells) {
      for (final length in blockLengths) {
        final blockStart = at(cell, start);
        final blockEnd = at(cell, start + length);
        final alongLead = alongFor(cell, length);
        final alongTail = alongFor(cell, length);
        final why = 'cell $cell × $length frames';
        final lead = gripBox(
          TimelineBlockEdge.start,
          length: length,
          cell: cell,
        );
        final tail = gripBox(
          TimelineBlockEdge.end,
          length: length,
          cell: cell,
        );
        expect(lead.width, moreOrLessEquals(alongLead), reason: why);
        expect(lead.height, moreOrLessEquals(paper / 2), reason: why);
        expect(lead.left, moreOrLessEquals(blockStart), reason: why);
        expect(lead.bottom, moreOrLessEquals(paper), reason: why);
        expect(tail.width, moreOrLessEquals(alongTail), reason: why);
        expect(tail.height, moreOrLessEquals(paper / 2), reason: why);
        expect(tail.right, moreOrLessEquals(blockEnd), reason: why);
        expect(tail.top, 0, reason: why);

        // The X-sheet turns it on its side: the start edge's box sits on the
        // column's far (right) side of the first cell, the end edge's on the
        // near (left) side of the last.
        final leadV = gripBox(
          TimelineBlockEdge.start,
          length: length,
          cell: cell,
          axis: Axis.vertical,
        );
        final tailV = gripBox(
          TimelineBlockEdge.end,
          length: length,
          cell: cell,
          axis: Axis.vertical,
        );
        expect(leadV.top, moreOrLessEquals(blockStart), reason: why);
        expect(leadV.right, moreOrLessEquals(paper), reason: why);
        expect(leadV.width, moreOrLessEquals(paper / 2), reason: why);
        expect(leadV.height, moreOrLessEquals(alongLead), reason: why);
        expect(tailV.bottom, moreOrLessEquals(blockEnd), reason: why);
        expect(tailV.left, 0, reason: why);
      }
    }
  });

  test('a block of another length is another placement — a grip laid out '
      'as a widget is laid out again when its block grows to hold it', () {
    TimelineFrameSpanPlacement placed(int length) =>
        timelineBlockEdgeGripPlacement(
          edge: TimelineBlockEdge.start,
          block: (startIndex: start, endIndexExclusive: start + length),
          crossAxisExtent: paper,
        );

    expect(placed(5), placed(5));
    expect(
      placed(1),
      isNot(placed(5)),
      reason: 'the start edge\'s anchor and size are the same for both: '
          'what differs is how much of that size the block has (F-295), '
          'and a placement that compared equal would keep the old box',
    );
  });

  test('the grip is written in its box\'s device pixels, its right angle in '
      'its block\'s corner — the start edge\'s far, the end edge\'s near, on '
      'both axes — the mark IS the grip, so it cannot overhang it (B5②/B6)',
      () {
    // The op's one-bit corner: bit0 top left, bit1 top right, bit2 bottom
    // left, bit3 bottom right.
    const corners = {
      (Axis.horizontal, TimelineBlockEdge.start): 4,
      (Axis.horizontal, TimelineBlockEdge.end): 2,
      (Axis.vertical, TimelineBlockEdge.start): 2,
      (Axis.vertical, TimelineBlockEdge.end): 4,
    };
    for (final cell in cells) {
      for (final axis in Axis.values) {
        for (final edge in TimelineBlockEdge.values) {
          for (final ratio in const [1.0, 1.5, 2.0]) {
            final box = gripBox(edge, length: 5, cell: cell, axis: axis);
            final corner = blockEdgeGripCornerRadius(
              box,
              axis: axis,
              frameCellExtent: cell,
            );
            final origin = Offset(box.left - 3, box.top - 2);
            final words = gripWritten(
              (writer) => writeBlockEdgeGrip(
                writer,
                (
                  box: box,
                  edge: edge,
                  paperCorner: corner,
                  color: const Color(0xff112233),
                  cellExtent: cell,
                ),
                axis: axis,
                pixels: (origin: origin, devicePixelRatio: ratio),
              ),
            );
            final why = 'cell $cell, $axis, ${edge.name}, ${ratio}x';
            // Along the frames its edges stand on the device pixels, as its
            // paper's do (F-604); across them, as they were laid.
            final along = axis == Axis.horizontal;
            double device(double edge, {required bool onTheGrid}) =>
                onTheGrid ? (edge * ratio).roundToDouble() : edge * ratio;
            final left = device(3, onTheGrid: along);
            final top = device(2, onTheGrid: !along);
            expect(
              words.sublist(1, 5),
              [
                timelineGridQ8(left),
                timelineGridQ8(top),
                timelineGridQ8(device(3 + box.width, onTheGrid: along) - left),
                timelineGridQ8(device(2 + box.height, onTheGrid: !along) - top),
              ],
              reason: '$why: the box, from the origin, in device pixels',
            );
            expect(words[5], timelineGridQ8(corner * ratio), reason: why);
            expect(words[6], 256, reason: '$why: one device pixel of bleed');
            expect(words[7], corners[(axis, edge)], reason: why);
            expect(
              words[8],
              // A stream's word is signed.
              timelineGridPackRgba(const Color(0xff112233)).toSigned(32),
              reason: why,
            );
          }
        }
      }
    }
  });

  test('a grip painted in the frame is the grid\'s raster of its op, laid on '
      'the device pixels it was counted on — its paper\'s, where it is told '
      'them, else those its box starts in', () async {
    const ratio = 1.5;
    const box = Rect.fromLTWH(10.3, 4.2, 8, 13);
    const color = Color(0xc0204060);
    const grip = (
      box: box,
      edge: TimelineBlockEdge.end,
      paperCorner: 6.0,
      color: color,
      cellExtent: 24.0,
    );
    // The device pixels of the canvas the grip is drawn on, from its origin.
    Future<Uint8List> painted(Offset? origin) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(ratio);
      paintBlockEdgeGrip(
        canvas,
        grip,
        axis: Axis.horizontal,
        pixels: origin == null
            ? timelineGridPixelsFrom(box, ratio)
            : (origin: origin, devicePixelRatio: ratio),
      );
      final image = recorder.endRecording().toImageSync(30, 30);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    // What the raster draws of the op over the canvas's pixels, counted
    // from [from] in device pixels — premultiplied, as the canvas holds it.
    Uint8List drawn(Offset from) {
      final writer = TimelineGridTileOpWriter();
      writeBlockEdgeGrip(
        writer,
        grip,
        axis: Axis.horizontal,
        pixels: (origin: from, devicePixelRatio: ratio),
      );
      final at = from * ratio;
      return gpuGridDrawnOnCpu(
        writer.build(),
        x: -at.dx.round(),
        y: -at.dy.round(),
        width: 30,
        height: 30,
        read: premultipliedRgbaCopy,
      );
    }

    // Its box starts in device pixel (15, 6) — 15.45 and 6.3.
    final own = await painted(null);
    expect(own, drawn(const Offset(10, 4)));
    expect(own.any((byte) => byte != 0), isTrue);
    // Told its paper's pixels — a tile's, from a span's start a fifth of a
    // logical pixel along — it is written from them: its edge 15.15 device
    // pixels along them, on the one its paper's stands on there.
    final written = listenToGridShapes().streams;
    await painted(const Offset(0.2, 0));
    expect(written.single.ops[1], timelineGridQ8(15));
    expect(written.single.ops[2], timelineGridQ8(box.top * ratio));
  });

  test('shapes drawn in the frame standing a fraction of a device pixel off '
      'the canvas\'s are laid as the screen lays a tile — every pixel the '
      'pixel its centre is on, none of theirs covered in part', () async {
    // The canvas's device pixels are the shapes' moved by a fraction along
    // each axis, as a row's layer is moved by a scroll.
    const dx = 10.4;
    const dy = 10.7;
    const red = Color(0xffff0000);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..translate(dx, dy);
    paintTimelineGridShapes(
      canvas,
      box: const Rect.fromLTWH(2, 3, 6, 5),
      pixels: (origin: Offset.zero, devicePixelRatio: 1),
      write: (writer) => writer.fillRect(2, 3, 6, 5, timelineGridPackRgba(red)),
    );
    final image = recorder.endRecording().toImageSync(30, 30);
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    // The screen's nearest pixel: the shapes' one under the centre.
    bool inside(int pixel, double moved, int from, int to) {
      final under = (pixel + 0.5 - moved).floor();
      return under >= from && under < to;
    }

    for (var y = 0; y < 30; y += 1) {
      for (var x = 0; x < 30; x += 1) {
        final at = (y * 30 + x) * 4;
        final filled = inside(x, dx, 2, 8) && inside(y, dy, 3, 8);
        expect(
          bytes.sublist(at, at + 4),
          filled ? [255, 0, 0, 255] : [0, 0, 0, 0],
          reason: '($x, $y)',
        );
      }
    }
  });

  test('a picture the raster keeps is laid again only for the stream it was '
      'drawn of — the same grip on the same pixels in another colour is '
      'drawn anew', () async {
    const ratio = 1.5;
    const box = Rect.fromLTWH(10.3, 4.2, 8, 13);
    Future<Uint8List> painted(Color color) async {
      final recorder = ui.PictureRecorder();
      paintBlockEdgeGrip(
        Canvas(recorder)..scale(ratio),
        (
          box: box,
          edge: TimelineBlockEdge.end,
          paperCorner: 6.0,
          color: color,
          cellExtent: 24,
        ),
        axis: Axis.horizontal,
        pixels: timelineGridPixelsFrom(box, ratio),
      );
      final image = recorder.endRecording().toImageSync(30, 30);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    const rest = Color(0xffc02020);
    final atRest = await painted(rest);
    expect(atRest.any((byte) => byte != 0), isTrue, reason: '⛔premise');
    // A hover inks the grip it rests on: its stream is another colour on
    // the very pixels the one at rest was drawn on.
    final hovered = await painted(const Color(0xff2020c0));
    expect(
      hovered,
      isNot(atRest),
      reason: 'a grip that changed its colour is laid in it — not as the '
          'picture kept of its pixels',
    );
    expect(await painted(rest), atRest, reason: 'and back at rest, as it was');
  });

  // 🔬F-658 (2026-12-09): the pictures kept are the bounded cache's one
  // order (Lru) — and no pin said they were kept at all, nor bounded.
  test('a picture drawn once is laid again from what is kept; past their '
      'bytes the one laid longest ago is let go, never the newest', () {
    void lay(Color color, {int side = 8}) => paintTimelineGridShapes(
      Canvas(ui.PictureRecorder()),
      box: Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      pixels: (origin: Offset.zero, devicePixelRatio: 1),
      write: (writer) =>
          writer.fillRect(0, 0, side, side, timelineGridPackRgba(color)),
    );
    final drawn = TimelineGridShapes.debugPicturesDrawn;
    const once = Color(0xff123456);
    lay(once);
    lay(once);
    expect(
      TimelineGridShapes.debugPicturesDrawn - drawn,
      1,
      reason: 'the same stream on the same pixels: drawn once',
    );

    // Big enough that a handful pass what is kept: 200 px a side, a
    // sixth of it each.
    final big = TimelineGridShapes.debugPicturesDrawn;
    final colours = [for (var at = 0; at < 10; at += 1) Color(0xff400000 + at)];
    for (final colour in colours) {
      lay(colour, side: 200);
    }
    expect(TimelineGridShapes.debugPicturesDrawn - big, colours.length);
    expect(TimelineGridShapes.keptShapeBytes, greaterThan(0));
    expect(
      TimelineGridShapes.keptShapeBytes,
      lessThanOrEqualTo(1 << 20),
      reason: 'kept within its bytes',
    );
    final again = TimelineGridShapes.debugPicturesDrawn;
    lay(colours.last, side: 200);
    expect(
      TimelineGridShapes.debugPicturesDrawn,
      again,
      reason: 'the newest is kept',
    );
    lay(colours.first, side: 200);
    expect(
      TimelineGridShapes.debugPicturesDrawn,
      again + 1,
      reason: 'the one laid longest ago went',
    );
  });

  test('the dense rows answer a press in the box and ONLY in the box — the '
      'rest of the edge cell stays the cell\'s (유저 답 (가))', () {
    const cell = 24.0;
    final model = timelineRowEditChromeModel(
      gripBlocks: const [
        (
          ordinal: 0,
          startIndex: start,
          endIndexExclusive: start + 4,
          startGrip: true,
          endGrip: true,
        ),
      ],
      gripIdScope: 'probe',
      geometry: frames(cell),
      drawn: frames(cell).rowDrawnFrames(null),
      // As the cells row hands its chrome: the paper (I-44).
      crossAxisExtent: paper,
      axis: Axis.horizontal,
      includeRunEdges: false,
    );
    String? hit(Offset point) {
      for (final target in model.targets) {
        if (target.rect.contains(point)) {
          return target.id;
        }
      }
      return null;
    }

    const blockStart = start * cell;
    const blockEnd = (start + 4) * cell;
    // The boxes themselves: the start edge low in the first cell, the end
    // edge high in the last — on the PAPER (I-44).
    expect(
      hit(Offset(blockStart + cell / 4, paper - paper / 6)),
      'block-edge-grip-start-probe-0',
    );
    expect(
      hit(Offset(blockEnd - cell / 4, paper / 6)),
      'block-edge-grip-end-probe-0',
    );
    // The same edge cells anywhere else — just above the start box and just
    // below the end box right by the edge, just past each box along the
    // frame axis, the opposite corners, and the row seam's own pixel under
    // the start box — belong to the cell: a press there selects or moves.
    for (final point in [
      Offset(blockStart + 1, paper / 2 - 1),
      const Offset(blockStart + 1, 1),
      Offset(blockStart + grip + 1, paper - 1),
      Offset(blockStart + grip / 2, paper + 0.5),
      Offset(blockEnd - 1, paper / 2 + 1),
      Offset(blockEnd - 1, paper - 1),
      const Offset(blockEnd - grip - 1, 1),
    ]) {
      expect(hit(point), isNull, reason: 'a press at $point is the cell\'s');
    }
  });

  test('a one-frame block\'s two triangles never meet, and neither do the '
      'end of one block and the start of the next — 「엣지끼리 겹치는거」', () {
    for (final cell in cells) {
      final lead = gripBox(TimelineBlockEdge.start, length: 1, cell: cell);
      final tail = gripBox(TimelineBlockEdge.end, length: 1, cell: cell);
      expect(apart(lead, tail), isTrue, reason: 'cell $cell: $lead · $tail');
      final next = gripBox(
        TimelineBlockEdge.start,
        length: 1,
        cell: cell,
        from: start + 1,
      );
      expect(apart(tail, next), isTrue, reason: 'cell $cell: $tail · $next');
    }
  });

  // Sample a glyph box's edges against [edge]'s triangle in [box]: no sample
  // may be inside it.
  bool touches(TimelineBlockEdge edge, Rect box, Rect glyph) {
    for (var i = 0; i <= 8; i += 1) {
      final t = i / 8;
      for (final point in [
        Offset(glyph.left + glyph.width * t, glyph.bottom),
        Offset(glyph.left + glyph.width * t, glyph.top),
        Offset(glyph.left, glyph.top + glyph.height * t),
        Offset(glyph.right, glyph.top + glyph.height * t),
      ]) {
        if (inTriangle(edge, box, point)) {
          return true;
        }
      }
    }
    return false;
  }

  // Where the cells painter puts a word of [extent] in [cellStart]'s cell:
  // along by the block-word law, centred across.
  Rect name(double cellStart, double cell, double size, double extent) =>
      Rect.fromLTWH(
        timelineBlockWordStart(
          cellStart: cellStart,
          cellExtent: cell,
          wordExtent: extent,
          growth: TimelineBlockWordGrowth.towardBlockEnd,
        ),
        (cross - size) / 2,
        extent,
        size,
      );

  test('the name stays off the start triangle from 100% up, and the 코마 '
      'number off the end triangle at every zoom — 「프레임이름이랑 엣지 · '
      '코마텍스트랑 엣지」', () {
    for (final cell in cells) {
      final lead = gripBox(TimelineBlockEdge.start, length: 4, cell: cell);
      final tail = gripBox(TimelineBlockEdge.end, length: 4, cell: cell);
      final firstCell = at(cell, start);
      final nameSize = timelineFittedGlyphFontSize(
        14,
        cell,
        crossExtent: cross,
      );
      // A one-digit name — the common case — at a digit's advance. Under
      // 100% the 8px triangle reaches it at most rungs, and that is decided
      // (grip-keeps-its-size-Q1, 유저 2026-09-26: 「겹쳐도 전혀 문제없어」):
      // the size holds (the first test), and the clearance is 100%'s and up.
      if (cell >= 24) {
        final digit = name(firstCell, cell, nameSize, nameSize * 0.6);
        expect(
          touches(TimelineBlockEdge.start, lead, digit),
          isFalse,
          reason: 'cell $cell: the name $digit meets the start triangle',
        );
      }

      // The 코마 number: at the far end of the last cell, 1px in.
      final komaSize = timelineFittedGlyphFontSize(
        9,
        cell,
        crossExtent: cross,
      );
      final komaHeight = komaSize * 1.25;
      final koma = Rect.fromLTWH(
        at(cell, start + 4) - cell * 2,
        cross - 1 - komaHeight,
        cell * 2,
        komaHeight,
      );
      expect(
        touches(TimelineBlockEdge.end, tail, koma),
        isFalse,
        reason: 'cell $cell: the 코마 number $koma meets the end triangle',
      );
    }
  });

  test('both painters draw the round end grown by ONE DEVICE PIXEL — the dense '
      'rows\' chrome and the widget grip alike, so the paper\'s edge never '
      'shows past a hovered mark', () {
    const cell = 24.0;
    const r = 6.0;
    for (final ratio in const [1.0, 2.0]) {
      // The widget grip paints into its own box, at its own origin.
      final widgetBox = gripBox(TimelineBlockEdge.end, length: 5, cell: cell);
      final widget = listenToGridShapes().streams;
      BlockEdgeGripPainter(
        edge: TimelineBlockEdge.end,
        axis: Axis.horizontal,
        ink: BlockEdgeGripInk.hovered,
        devicePixelRatio: ratio,
        geometry: ValueNotifier(frames(cell)),
      ).paint(_canvas(), widgetBox.size);
      final widgetGrip = widget.single.ops;
      expect(widgetGrip[6], 256, reason: 'the widget grip at ${ratio}x');
      expect(widgetGrip[5], timelineGridQ8(r * ratio));

      final geometry = ValueNotifier(frames(cell));
      addTearDown(geometry.dispose);
      final chrome = listenToGridShapes().streams;
      TimelineRowEditChromePainter(
        resolver: TimelineRowChromeResolver(
          gripBlocks: const [
            (
              ordinal: 0,
              startIndex: start,
              endIndexExclusive: start + 5,
              startGrip: false,
              endGrip: true,
            ),
          ],
          gripIdScope: 'probe',
          layer: null,
          baseLayer: null,
          crossAxisExtent: paper,
          axis: Axis.horizontal,
          includeRunEdges: false,
        ),
        geometry: geometry,
        colorScheme: const ColorScheme.dark(),
        face: const TextStyle(),
        hoveredId: null,
        operatingId: null,
        draggingGripId: null,
        devicePixelRatio: ratio,
      ).paint(_canvas(), const Size(1000, cross));
      final chromeGrip = chrome.single.ops;
      expect(chromeGrip[6], 256, reason: 'the dense rows\' chrome at ${ratio}x');
      expect(
        chromeGrip[5],
        timelineGridQ8(r * ratio),
        reason:
            'a layer row stands on no plate: the tip follows its own '
            'block\'s round (r $r), not a square corner — ${ratio}x',
      );
    }
  });

  // 🗣️F-604: a grip is its paper's corner, inked, by one coordinate and one
  // rounding. Where a block's edge falls between two device pixels, the
  // painters that draw a grip themselves stand it where its paper's edge
  // stands — on the nearest one — not half of one off it, inking two
  // columns (cut-blocks-need-a-line-between-them ②, 검증/서피스 12-03).
  test('the chrome and the widget grip stand a grip\'s ends along the frames '
      'on whole device pixels where its block\'s edge falls between two', () {
    const ratio = 1.5;
    // The grip's ends in device pixels from the pixels it was written in.
    (double, double) ends(Int32List grip) =>
        (grip[1] / 256, (grip[1] + grip[3]) / 256);

    // An end grip of a block ending at frame 9 of 17.2: on logical pixel
    // 155 (timelineFrameEdge), 232.5 device pixels, its box from 220.5 —
    // counted from device pixel 220.
    final geometry = ValueNotifier(frames(17.2));
    addTearDown(geometry.dispose);
    final chrome = listenToGridShapes().streams;
    TimelineRowEditChromePainter(
      resolver: TimelineRowChromeResolver(
        gripBlocks: const [
          (
            ordinal: 0,
            startIndex: start,
            endIndexExclusive: start + 6,
            startGrip: false,
            endGrip: true,
          ),
        ],
        gripIdScope: 'probe',
        layer: null,
        baseLayer: null,
        crossAxisExtent: paper,
        axis: Axis.horizontal,
        includeRunEdges: false,
      ),
      geometry: geometry,
      colorScheme: const ColorScheme.dark(),
      face: const TextStyle(),
      hoveredId: null,
      operatingId: null,
      draggingGripId: null,
      devicePixelRatio: ratio,
    ).paint(_canvas(), const Size(1000, cross));
    expect(
      ends(chrome.single.ops),
      (1.0, 13.0),
      reason: 'the chrome\'s grip from 221 to 233, the device pixel its '
          'paper\'s edge stands on',
    );

    // A one-frame block of 5.3, from logical pixel 16 to 21: its grip the
    // block's whole length, 7.5 device pixels from the widget's own origin.
    final widget = listenToGridShapes().streams;
    BlockEdgeGripPainter(
      edge: TimelineBlockEdge.end,
      axis: Axis.horizontal,
      ink: BlockEdgeGripInk.rest,
      devicePixelRatio: ratio,
      geometry: ValueNotifier(frames(5.3)),
    ).paint(
      _canvas(),
      gripBox(TimelineBlockEdge.end, length: 1, cell: 5.3).size,
    );
    expect(
      ends(widget.single.ops),
      (0.0, 8.0),
      reason: 'the widget grip\'s far end on the device pixel nearest it',
    );
  });

  test('the dense rows hand every triangle its own block\'s corner AT THIS '
      'ZOOM — the box no longer says what the cell is', () {
    for (final cell in cells) {
      final model = timelineRowEditChromeModel(
        gripBlocks: const [
          (
            ordinal: 0,
            startIndex: start,
            endIndexExclusive: start + 5,
            startGrip: true,
            endGrip: true,
          ),
        ],
        gripIdScope: 'probe',
        geometry: frames(cell),
        drawn: frames(cell).rowDrawnFrames(null),
        crossAxisExtent: paper,
        axis: Axis.horizontal,
        includeRunEdges: false,
      );
      final corner = timelineBlockCornerRadiusAt(
        cellExtent: cell,
        crossExtent: paper,
      ).x;
      for (final target in model.targets.whereType<TimelineRowGripTarget>()) {
        expect(target.paperCorner, corner, reason: 'cell $cell, ${target.id}');
      }
    }
  });

  test('the widget grip rounds its end by THIS zoom\'s block corner — at 25% '
      'half a cell, not 100%\'s 6', () {
    const cell = 6.0;
    final r = timelineBlockCornerRadiusAt(
      cellExtent: cell,
      crossExtent: paper,
    ).x;
    expect(r, lessThan(6), reason: 'the rung must round less than 100%');
    final box = gripBox(TimelineBlockEdge.end, length: 5, cell: cell);
    final geometry = ValueNotifier(frames(cell));
    addTearDown(geometry.dispose);
    final written = listenToGridShapes().streams;
    BlockEdgeGripPainter(
      edge: TimelineBlockEdge.end,
      axis: Axis.horizontal,
      ink: BlockEdgeGripInk.rest,
      devicePixelRatio: 1,
      geometry: geometry,
    ).paint(_canvas(), box.size);
    expect(
      written.single.ops[5],
      timelineGridQ8(r),
      reason: 'the round end is the block\'s at this zoom (r $r)',
    );
  });

  test('a rebuild that hands the widget grip a fresh handle repaints it at '
      'ANOTHER zoom and not at the same one — the cell is compared by value',
      () {
    BlockEdgeGripPainter at(double cell) {
      final geometry = ValueNotifier(frames(cell));
      addTearDown(geometry.dispose);
      return BlockEdgeGripPainter(
        edge: TimelineBlockEdge.end,
        axis: Axis.horizontal,
        ink: BlockEdgeGripInk.rest,
        devicePixelRatio: 1,
        geometry: geometry,
      );
    }

    final at100 = at(24);
    expect(
      at(6).shouldRepaint(at100),
      isTrue,
      reason: 'the box is 100%\'s size at both — only the cell says the '
          'round end changed',
    );
    expect(
      at(24).shouldRepaint(at100),
      isFalse,
      reason: 'a fresh handle at the same zoom is the same picture',
    );
  });

  testWidgets('the widget grip repaints its round end on a zoom step that '
      'leaves its box as it was — the box is 100%\'s size, the corner is the '
      'cell\'s', (tester) async {
    final geometry = ValueNotifier(frames(24));
    addTearDown(geometry.dispose);
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: grip,
          height: 13,
          child: CustomPaint(
            painter: BlockEdgeGripPainter(
              edge: TimelineBlockEdge.end,
              axis: Axis.horizontal,
              ink: BlockEdgeGripInk.rest,
              devicePixelRatio: 1,
              geometry: geometry,
            ),
          ),
        ),
      ),
    );
    final mark = tester.renderObject<RenderCustomPaint>(
      find.byType(CustomPaint),
    );
    expect(mark.debugNeedsPaint, isFalse);
    // 100% → 25%: the block keeps its 8px box, its corner goes from 6 to 3.
    geometry.value = frames(6);
    expect(
      mark.debugNeedsPaint,
      isTrue,
      reason: 'a zoom step must repaint the round end without a rebuild',
    );
  });
}

Canvas _canvas() => Canvas(ui.PictureRecorder());
