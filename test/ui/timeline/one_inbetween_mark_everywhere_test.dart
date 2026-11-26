// ONE IN-BETWEEN MARK, DRAWN ONE WAY ON EVERY SURFACE.
//
// 🗣️유저 2026-09-24: 「지금 블록 이름 없을때의 헤드에 있는 점이랑 노출부분에
// 넣는 중간나누기 점이랑 다른게 느껴지거든? 타임시트에 점 마크는 작고 헤드 점
// 마크는 크단말야. 그래서 같은취급으로 통일하고싶고, 지금 타임시트패널에서
// 동그라미는 작은걸로 통일하고, 타임라인쪽 점 마크도 지금 너무 크니까
// 작게하고싶어. 지금의 절반?」 — then 「데이터적으로도 같은 취급시키는거
// 맞지? 중간나누기 마크1로서 작동했으면」.
//
// An unnamed drawing's head printed ● as TEXT — in its cel number's type,
// twice the sheet's dot, at a size and a baseline of the face's own — while
// the dot inside a block was a mark. These pins look at what each surface
// lays down: the same circle for both, one size per surface. (A storyboard
// panel draws no mark at all since 2026-09-26 — 「콘티레이어는 이름 없으면
// 진짜 이름 없도록」 — pinned in `storyboard_cut_block_bands_test`.)
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_frame_grid_settings.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart' show FlipHudAxis;
import 'package:anicel/src/ui/canvas/flip_hud_model.dart';
import 'package:anicel/src/ui/canvas/flip_hud_overlay.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/inbetween_mark_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge;
import 'package:anicel/src/ui/text/word_condensation.dart' show WordFit;
import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';

import '../../helpers/exposure_of.dart';
import '../../helpers/grid_shapes_drawn.dart';
import '../../helpers/grid_tile_drawn.dart';
import '../../helpers/run_edge_fixtures.dart';
import 'timeline_frame_geometry_probe.dart';
import '../../helpers/dots_at.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 14.0;
  const rowExtent = 28.0;
  const frames = 8;

  // An UNNAMED block over 0-3 with a dot at 2, then a named one over 4-7 —
  // on the layer, which is where a row reads where its cells change (I-22).
  final cels = [
    Frame(id: const FrameId('unnamed'), duration: 1, strokes: const []),
    Frame(id: const FrameId('named'), duration: 1, strokes: const []),
  ];
  const blocks = {
    0: TimelineExposure.drawing(
      FrameId('unnamed'),
      length: 4,
      breakdownMarks: {2: InbetweenMark.two},
    ),
    4: TimelineExposure.drawing(FrameId('named'), length: 4),
  };
  const stateFor = exposureOf;

  final layer = Layer(
    id: const LayerId('row'),
    name: 'A',
    frames: cels,
    timeline: blocks,
  );

  /// The row with its dot wearing [mark] — mark 1, the ring, or mark 2
  /// (I-130).
  Layer dottedWith(InbetweenMark mark) => layer.copyWith(
    timeline: {
      ...blocks,
      0: blocks[0]!.copyWith(breakdownMarks: {2: mark}),
    },
  );

  /// The named block's name — one function for every row [rowPainter]
  /// makes, so two of them differ only where a test says.
  String? namedAtFour(Layer _, int frame) => frame == 4 ? 'A1' : null;

  TimelineRowCellsPainter rowPainter(
    Axis axis, {
    double cell = 24,
    double crossExtent = rowExtent,
    Layer? row,
    InbetweenMark unnamedMark = defaultUnnamedDrawingMark,
  }) => TimelineRowCellsPainter(
        unnamedMark: unnamedMark,
        layer: row ?? layer,
        geometry: testFrameGeometry(
          frameCellExtent: cell,
          frameEndIndexExclusive: frames,
        ),
        crossAxisExtent: crossExtent,
        exposureStateForLayer: stateFor,
        frameNameForLayer: namedAtFour,
        colorScheme: const ColorScheme.dark(),
        baseTextStyle: const TextStyle(fontSize: font),
        axis: axis,
      );

  Size rowSize(Axis axis, {double cell = 24}) =>
      sizeAlong(axis, along: cell * frames, across: rowExtent);

  final roomy = timelineInbetweenMarkSize(font, cell: const Size(100, 100));

  for (final axis in Axis.values) {
    test('the row draws an unnamed head and a block\'s dot as ONE circle — '
        'one size, one ink, at the centre of the cell\'s paper ($axis)', () {
      final painter = rowPainter(axis);
      final laid = _Laid();
      painter.paint(laid, rowSize(axis));

      expect(laid.marks, hasLength(2));
      final [head, dot] = laid.marks;
      expect(head.center, _offsetNear(painter.paperRectFor(0).center));
      expect(dot.center, _offsetNear(painter.paperRectFor(2).center));
      expect(head.size, _sizeNear(dot.size), reason: 'one mark, one size');
      expect(head.color, dot.color, reason: 'one mark, one ink');
      expect(
        head.size,
        _sizeNear(roomy, within: _q8),
        reason: 'a disc, not narrowed',
      );
      expect(
        head.size.width,
        closeTo(font * 0.45, _q8),
        reason:
            '🗣️「지금의 절반?」 — half the ● a 14px cell word inked '
            '(0.89em, measured in the app\'s face)',
      );
      for (var frame = 0; frame < 4; frame += 1) {
        final cell = painter.cellRectFor(frame);
        expect(
          laid.paragraphs.where((box) => box.overlaps(cell)),
          isEmpty,
          reason: 'frame $frame: no text stands in for the mark',
        );
      }
      expect(
        laid.paragraphs,
        isNotEmpty,
        reason: '⛔전제: the named block still writes its name',
      );
    });
  }

  for (final dotMark in InbetweenMark.values) {
  // The head wears the other mark from its dot, so neither can pass for
  // the other — the head's is the one picked for it (F-489).
  final headMark = InbetweenMark.values.firstWhere((mark) => mark != dotMark);
  test('a repeat GHOST wears the same marks — its unnamed head and its '
      'dot, text-only like every ghost (UI-R10 #11) — whichever mark the '
      'dot wears, and the head the one picked for it ($dotMark)', () {
    final repeated = rederiveRunBehaviors(
      Layer(
        id: const LayerId('ghosts'),
        name: 'G',
        frames: [
          Frame(id: const FrameId('g1'), duration: 1, strokes: const []),
        ],
        timeline: const {
          0: TimelineExposure.drawing(
            FrameId('g1'),
            length: 2,
            endEdge: repeatMark,
          ),
        },
      ),
      drawnFrameCount: 8,
    );
    final painter = TimelineRowCellsPainter(
      layer: repeated,
      geometry: testFrameGeometry(
        frameCellExtent: 24,
        frameEndIndexExclusive: frames,
      ),
      crossAxisExtent: rowExtent,
      // The ghost chain restarts the block at 2; its dot rides at 3.
      exposureStateForLayer: (_, frame) => switch (frame) {
        0 || 2 => TimelineCellExposureState.drawingStart,
        3 => TimelineCellExposureState.markHeld(dotMark),
        _ => TimelineCellExposureState.held,
      },
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: const TextStyle(fontSize: font),
      unnamedMark: headMark,
    );

    final head = painter.cellModelAt(2);
    final dot = painter.cellModelAt(3);
    expect(head.ghost && dot.ghost, isTrue, reason: '⛔전제: ghost cells');
    expect(head.mark, headMark);
    expect(dot.mark, dotMark);
    expect(head.glyph, isEmpty);
    expect(dot.glyph, isEmpty);
  });
  }

  // 🚨F-297 (유저 2026-10-05): 「점 지금 줌 낮아지면 크기 자체가 작아지는데
  // 그게아니라 글자랑 똑같이 법 통일해서 가로가 작아지도록」. ↩️This pinned
  // 「the mark shrinks with a tight cell or a squeezed row as every mark
  // does (D39-2)」: under every cell narrower than 14px the dot was smaller
  // on BOTH axes, long before the cell was narrower than the dot.
  test('the mark keeps its size and narrows as a word does — along the '
      'frames by a cell narrower than it, across by a row lower than it, '
      'each on its own — and never leaves its cell: the tile that holds the '
      'cell is the only one that draws it', () {
    for (final crossExtent in [rowExtent, 12.0, 8.0, 5.0]) {
      for (
        var cell = TimelineZoomLimits.minPixelsPerFrameAt(24);
        cell <= TimelineZoomLimits.maxPixelsPerFrame;
        cell += 0.6
      ) {
        for (final axis in Axis.values) {
          final painter = rowPainter(
            axis,
            cell: cell,
            crossExtent: crossExtent,
          );
          for (final frame in [0, 2]) {
            final place = painter.inbetweenMarkLayoutFor(frame);
            final disc = Rect.fromCenter(
              center: place.center,
              width: place.size.width,
              height: place.size.height,
            );
            final paper = painter.paperRectFor(frame);
            final where = 'cell $cell, row $crossExtent, $axis, frame $frame';
            expect(
              paper.inflate(1e-9).contains(disc.topLeft) &&
                  paper.inflate(1e-9).contains(disc.bottomRight),
              isTrue,
              reason: '$where: $disc leaves $paper',
            );
            // The cell the law laid (F-220), and the paper across it.
            final laid =
                timelineFrameEdge(frame + 1, cell) -
                timelineFrameEdge(frame, cell);
            final across = extentAcross(axis, paper.size);
            expect(
              extentAlong(axis, place.size),
              closeTo(math.min(roomy.width, laid), 1e-9),
              reason: '$where: along the frames, the cell\'s own narrowing',
            );
            expect(
              extentAcross(axis, place.size),
              closeTo(math.min(roomy.width, across), 1e-9),
              reason: '$where: across them, untouched by the zoom',
            );
          }
        }
      }
    }
  });

  test('a tile bakes each mark where the row draws it — a disc in the '
      'cell\'s ink, in the tile\'s own pixels, ringed for mark 1 — and no '
      'glyph for it', () async {
    for (final axis in Axis.values) {
     // A roomy cell, and one narrower than the dot: the stadium.
     for (final cell in [24.0, 3.0]) {
     for (final dotMark in InbetweenMark.values) {
      final painter = rowPainter(axis, cell: cell, row: dottedWith(dotMark));
      for (final dpr in [1.0, 1.5, 2.0]) {
        for (final (start, end) in [(0, 4), (1, 4)]) {
          final ops = await TimelineGridTileStore.instance.debugForegroundOps(
            painter: painter,
            spanStartIndex: start,
            spanEndIndexExclusive: end,
            devicePixelRatio: dpr,
          );
          // The tile starts at its first cell, along the frame axis.
          final first = painter.cellRectFor(start);
          final origin = offsetAlong(
            axis,
            along: startAlong(axis, first),
            across: 0,
          );
          final expected = TimelineGridTileOpWriter();
          for (final frame in [0, 2]) {
            if (frame < start) {
              continue;
            }
            final place = painter.inbetweenMarkLayoutFor(frame);
            // The box as the painter lays it, in the tile's own pixels — and
            // as round as it is narrow, said here and not asked of the code.
            final disc = Rect.fromCenter(
              center: (place.center - origin) * dpr,
              width: place.size.width * dpr,
              height: place.size.height * dpr,
            );
            const round =
                TimelineGridTileOp.cornerTopLeft |
                TimelineGridTileOp.cornerTopRight |
                TimelineGridTileOp.cornerBottomLeft |
                TimelineGridTileOp.cornerBottomRight;
            final ink = timelineGridPackRgba(
              painter.foregroundInkFor(painter.cellModelAt(frame)),
            );
            switch (frame == 0 ? unnamedDrawingMark : dotMark) {
              case InbetweenMark.one:
                expected.rrectRing(
                  (
                    x: disc.left,
                    y: disc.top,
                    width: disc.width,
                    height: disc.height,
                    radius: disc.shortestSide / 2,
                    cornerMask: round,
                  ),
                  lineWidth: inbetweenMarkRingWidth * dpr,
                  openMask: 0,
                  rgba: ink,
                );
              case InbetweenMark.two:
                expected.rrectFill(
                  disc.left,
                  disc.top,
                  disc.width,
                  disc.height,
                  disc.shortestSide / 2,
                  round,
                  ink,
                );
            }
          }
          expect(
            ops,
            expected.build(),
            reason: '$axis, cell $cell, $dotMark, span [$start, $end) at $dpr',
          );
        }
      }
     }
     }
    }
  });

  test('a row draws a mark where its tile is not up as the tile bakes it — '
      'the same ops, counted from the start of the span it stands in', () async {
    // Cells of 200px make spans of four frames: the dot at 6 stands in the
    // second, the head's mark at 0 in the first.
    for (final axis in Axis.values) {
      for (final dotMark in InbetweenMark.values) {
        final painter = TimelineRowCellsPainter(
          layer: layer.copyWith(
            timeline: {
              0: TimelineExposure.drawing(
                const FrameId('unnamed'),
                length: frames,
                breakdownMarks: {6: dotMark},
              ),
            },
          ),
          geometry: testFrameGeometry(
            frameCellExtent: 200,
            frameEndIndexExclusive: frames,
          ),
          crossAxisExtent: rowExtent,
          exposureStateForLayer: stateFor,
          colorScheme: const ColorScheme.dark(),
          baseTextStyle: const TextStyle(fontSize: font),
          axis: axis,
          devicePixelRatio: 1.5,
        );
        final drawn = listenToGridShapes();
        painter.paint(Canvas(ui.PictureRecorder()), rowSize(axis, cell: 200));
        final marks = [
          for (var at = 0; at < drawn.streams.length; at += 1)
            if (drawn.shapesOf(at) case [final only]
                when (only.radius * 2 - only.rect.shortestSide).abs() <= _q8)
              drawn.streams[at],
        ];
        final where = '$axis, $dotMark';
        expect(marks, hasLength(2), reason: '⛔전제: $where — two marks');
        for (final (index, (start, end)) in [(0, (0, 4)), (1, (4, 8))]) {
          expect(
            marks[index].pixels.origin,
            timelineSpanOrigin(painter, start),
            reason: '$where: counted from its span\'s start',
          );
          expect(
            marks[index].ops,
            await TimelineGridTileStore.instance.debugForegroundOps(
              painter: painter,
              spanStartIndex: start,
              spanEndIndexExclusive: end,
              devicePixelRatio: 1.5,
            ),
            reason: '$where: the ops its tile bakes of span [$start, $end)',
          );
        }
      }
    }
  });

  for (final axis in Axis.values) {
    test('🗣️I-130: mark 1 is mark 2\'s box ringed — 「속이 빈 그냥 선으로 된 '
        '원」 — at the same place, size and ink ($axis)', () {
      Iterable<_LaidMark> marksOf(InbetweenMark dotMark) {
        final laid = _Laid();
        rowPainter(axis, row: dottedWith(dotMark)).paint(laid, rowSize(axis));
        return laid.marks;
      }

      final [head, ring] = marksOf(InbetweenMark.one).toList();
      final [_, disc] = marksOf(InbetweenMark.two).toList();
      expect(ring.line, closeTo(inbetweenMarkRingWidth, _q8));
      expect(disc.line, isNull, reason: 'mark 2 is filled');
      expect(
        head.line,
        isNull,
        reason:
            'the unnamed head wears mark 2 until another is picked (F-489; '
            '↩️mark 1 from F-469)',
      );
      expect(ring.center, disc.center);
      expect(ring.size, _sizeNear(disc.size));
      expect(ring.color, disc.color);
    });
  }

  test('a box its ring\'s line fills is all line — filled where it is drawn '
      'by hand, and the grid\'s ring the same pixels as its disc', () {
    // A cell of 2px narrows the mark to 2px: two 1px lines meet, the edge
    // where a hole stops being one.
    final laid = _Laid();
    rowPainter(Axis.horizontal, cell: 2, row: dottedWith(InbetweenMark.one))
        .paint(laid, rowSize(Axis.horizontal, cell: 2));
    final [_, dot] = laid.marks;
    expect(
      dot.size.width,
      closeTo(2 * inbetweenMarkRingWidth, _q8),
      reason: '⛔전제: narrowed',
    );
    expect(
      dot.line,
      closeTo(inbetweenMarkRingWidth, _q8),
      reason: 'a row\'s mark is the grid\'s ring, as its tile\'s',
    );
    final byHand = _Laid();
    paintInbetweenMark(byHand, InbetweenMark.one, (
      center: dot.center,
      size: Size(2 * inbetweenMarkRingWidth, dot.size.height),
    ), dot.color);
    expect(byHand.marks.single.line, isNull);

    Uint8List raster(void Function(TimelineGridTileOpWriter) lay) {
      final writer = TimelineGridTileOpWriter();
      lay(writer);
      return gridTileDrawn(8, 8, writer.build());
    }

    const box = (
      x: 2.0,
      y: 1.0,
      width: 2 * inbetweenMarkRingWidth,
      height: 6.0,
      radius: inbetweenMarkRingWidth,
      cornerMask: 15,
    );
    expect(
      raster(
        (writer) => writer.rrectRing(
          box,
          lineWidth: inbetweenMarkRingWidth,
          openMask: 0,
          rgba: 0xFF000000,
        ),
      ),
      raster(
        (writer) => writer.rrectFill(
          box.x,
          box.y,
          box.width,
          box.height,
          box.radius,
          box.cornerMask,
          0xFF000000,
        ),
      ),
    );
  });

  test('a narrowed mark is the stadium of its box — as round as it is '
      'narrow, whichever way it was narrowed — and a disc in a square one',
      () {
    for (final size in const [Size(2, 6.3), Size(6.3, 2), Size(6.3, 6.3)]) {
      final shape = inbetweenMarkShape((
        center: const Offset(10, 20),
        size: size,
      ));
      expect(shape.center, const Offset(10, 20));
      expect(shape.width, closeTo(size.width, 1e-9));
      expect(shape.height, closeTo(size.height, 1e-9));
      for (final radius in [
        shape.tlRadius,
        shape.trRadius,
        shape.blRadius,
        shape.brRadius,
      ]) {
        expect(
          radius,
          Radius.circular(size.shortestSide / 2),
          reason: '$size: the one shape a tile bakes it as',
        );
      }
    }
  });

  test('a mark is a letter of its block: a name wider than its cell '
      'narrows before the dot beside it, where it used to be written over '
      'the dot', () {
    Layer named({required List<int> dots}) => Layer(
      id: const LayerId('row'),
      name: 'A',
      frames: cels,
      timeline: {
        4: TimelineExposure.drawing(
          const FrameId('named'),
          length: 4,
          breakdownMarks: dotsAt(dots),
        ),
      },
    );
    const style = TextStyle(fontSize: font);
    for (final axis in Axis.values) {
      // 8px cells: the two letters of 「A1」 want more than one of them.
      final open = rowPainter(axis, cell: 8, row: named(dots: const []));
      final dotted = rowPainter(axis, cell: 8, row: named(dots: const [1]));
      expect(
        dotted.cellModelAt(5).mark,
        isNotNull,
        reason: '⛔전제: the cell after the head wears the dot',
      );
      final free = open.cellWordSetFor(4, 'A1', style);
      final kept = dotted.cellWordSetFor(4, 'A1', style);
      final horizontal = axis == Axis.horizontal;
      double along(WordFit fit) => horizontal ? fit.x : fit.y;
      expect(
        along(kept.fit),
        lessThan(along(free.fit)),
        reason: '$axis: 「중간나누기 점도 하나의 글자로 인식해서 헤드의 '
            '프레임이름 작아진다거나 할것」',
      );
      final head = dotted.cellRectFor(4);
      final dot = dotted.cellRectFor(5);
      expect(
        partAlong(axis, kept.origin),
        greaterThanOrEqualTo(startAlong(axis, head) - 1e-9),
      );
      // The room it was narrowed into ends where the dot's cell begins.
      expect(
        along(kept.fit) * (horizontal ? font * 2 : font),
        lessThanOrEqualTo(
          startAlong(axis, dot) - startAlong(axis, head) + 1e-9,
        ),
        reason: '$axis: the name keeps to the cells before the dot',
      );
    }
  });

  FlipHudPainter flipWindow(
    String label, {
    LayerKind kind = LayerKind.animation,
    InbetweenMark unnamedMark = defaultUnnamedDrawingMark,
    FlipHudSnapshot? snapshot,
  }) => FlipHudPainter(
    unnamedMark: unnamedMark,
    snapshot: snapshot ?? FlipHudSnapshot(
      rows: [
        FlipHudRow(
          name: 'A',
          kind: kind,
          runs: [FlipHudRun(startIndex: 0, length: 2, label: label)],
        ),
      ],
      rowIndex: 0,
      frameIndex: 0,
      frameCount: 8,
    ),
    axis: FlipHudAxis.frame,
    frameStep: true,
    colorScheme: const ColorScheme.dark(),
    baseTextStyle: const TextStyle(fontSize: font),
  );

  test('the flip window wears the mark on an unnamed block — drawn where '
      'its name would stand, at the size of that name', () {
    final size = FlipHudMetrics.sizeFor(FlipHudAxis.frame);
    final unnamed = _Laid();
    flipWindow('').paint(unnamed, size);
    final named = _Laid();
    flipWindow('A1').paint(named, size);

    expect(named.marks, isEmpty, reason: 'a name is written, not marked');
    expect(unnamed.marks, hasLength(1));
    final mark = unnamed.marks.single;
    expect(
      mark.size,
      _sizeNear(roomy),
      reason: 'the head word\'s 14px, the row\'s mark at the row\'s type',
    );
    final name = named.paragraphs.where(
      (box) => (box.height - font).abs() < 1e-6,
    );
    expect(name, hasLength(1), reason: '⛔전제: the name is in the slot');
    expect(
      (mark.center - name.single.center).distance,
      lessThan(1e-6),
      reason: 'the mark stands at the slot\'s centre, where the name is set',
    );
  });

  Future<_Laid> foldedStrip(
    WidgetTester tester,
    String label, {
    LayerKind kind = LayerKind.animation,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            child: CollapsedRowOverlay(
              snapshot: FlipHudSnapshot(
                rows: [
                  FlipHudRow(
                    name: 'A',
                    kind: kind,
                    runs: [FlipHudRun(startIndex: 0, length: 2, label: label)],
                  ),
                ],
                rowIndex: 0,
                frameIndex: 5,
                frameCount: 40,
              ),
              rail: null,
              naturalRailWidth: 100,
              pixelsPerFrame: 12,
              framesPerSecond: 24,
            ),
          ),
        ),
      ),
    );
    final strip = find.byKey(const ValueKey<String>('collapsed-strip'));
    final laid = _Laid()..size = tester.getSize(strip);
    tester.widget<CustomPaint>(strip).painter!.paint(laid, laid.size!);
    return laid;
  }

  testWidgets('the folded row\'s strip wears the mark on an unnamed block, '
      'in its first cell, at the size of the strip\'s type', (tester) async {
    final named = await foldedStrip(tester, 'A1');
    expect(named.marks, isEmpty, reason: 'a name is written, not marked');

    final unnamed = await foldedStrip(tester, '');
    expect(unnamed.marks, hasLength(1));
    final mark = unnamed.marks.single;
    // The block's room: frames 0-1 at 12px, inset 1 along and 4 across.
    final room = Rect.fromLTRB(1, 4, 24 - 1, unnamed.size!.height - 4);
    expect(mark.center, Offset(room.left + 12 / 2, room.center.dy));
    expect(
      mark.size,
      _sizeNear(timelineInbetweenMarkSize(9.5, cell: Size(12, room.height))),
      reason: 'the strip\'s 9.5px type, in its 12px cell',
    );
  });

  // 🗣️유저 2026-09-25: 「이미지레이어는 프레임 이름 없으면 중간나누기 마크가
  // 아니라 이름을 안보이게 하는 상태로」 — the layer IS the picture there,
  // so its unnamed head is neither a mark nor a word, on every surface.
  group('an IMAGE row\'s unnamed head wears NOTHING', () {
    final image = Layer(
      id: const LayerId('bg'),
      name: 'BG',
      kind: LayerKind.image,
      frames: cels,
      timeline: blocks,
    );

    for (final axis in Axis.values) {
      test('on its row: no mark and no word — a dot INSIDE the block is '
          'still a mark ($axis)', () {
        final painter = rowPainter(axis, row: image);
        final laid = _Laid();
        painter.paint(laid, rowSize(axis));

        expect(
          laid.marks.map((mark) => mark.center),
          [_offsetNear(painter.paperRectFor(2).center)],
          reason: 'the dot at 2 is the only circle',
        );
        expect(
          laid.paragraphs.where(
            (box) => box.overlaps(painter.cellRectFor(0)),
          ),
          isEmpty,
        );
      });
    }

    test('in the flip window', () {
      final size = FlipHudMetrics.sizeFor(FlipHudAxis.frame);
      final unnamed = _Laid();
      flipWindow('', kind: LayerKind.image).paint(unnamed, size);
      expect(unnamed.marks, isEmpty);
      final named = _Laid();
      flipWindow('BG1', kind: LayerKind.image).paint(named, size);
      expect(
        named.paragraphs.where((box) => (box.height - font).abs() < 1e-6),
        hasLength(1),
        reason: '⛔전제: a NAMED image cel still writes its name',
      );
      expect(
        unnamed.paragraphs.where((box) => (box.height - font).abs() < 1e-6),
        isEmpty,
      );
    });

    testWidgets('on the folded row\'s strip', (tester) async {
      final unnamed = await foldedStrip(tester, '', kind: LayerKind.image);
      expect(unnamed.marks, isEmpty);
      // The block holds frames 0-1 at 12px: no word of any width there.
      expect(
        unnamed.paragraphs.where((box) => box.center.dx < 24),
        isEmpty,
      );
    });
  });

  for (final dotMark in InbetweenMark.values) {
  test('the sheet draws an unnamed head and a block\'s dot as ONE small '
      'circle — 「타임시트패널에서 동그라미는 작은걸로 통일」 — the dot ringed '
      'where it wears mark 1 ($dotMark)', () {
    final document = TimesheetDocument.fromCut(
      cut: Cut(
        id: const CutId('cut-1'),
        name: '1',
        duration: 12,
        canvasSize: const CanvasSize(width: 1920, height: 1080),
        layers: [
          Layer(
            id: const LayerId('a'),
            name: 'A',
            frames: [
              Frame(id: const FrameId('f1'), duration: 1, strokes: const []),
            ],
            timeline: {
              0: TimelineExposure.drawing(
                const FrameId('f1'),
                length: 3,
                breakdownMarks: {1: dotMark},
              ),
            },
          ),
        ],
      ),
      projectName: 'P',
      fps: 24,
    );
    final layout = TimesheetDocumentLayout(document: document);
    final laid = _Laid();
    TimesheetDocumentPainter(
      words: timesheetWordsIn(AppLanguage.en),
      face: const TextStyle(),
      document: document,
      layout: layout,
      layers: const {SheetPaintLayer.content},
    ).paint(laid, layout.documentSize);

    final left = layout.halfLeft(0, 0) + layout.columnLeftInHalf(0);
    final width = layout.columnWidthFor(document.columns[0].kind);
    Rect cellAt(int row) => Rect.fromLTWH(
      left,
      layout.halfRowsTop(0) + row * TimesheetDocumentLayout.rowHeight,
      width,
      TimesheetDocumentLayout.rowHeight,
    );
    final marks = laid.marks
        .where((circle) => cellAt(0).contains(circle.center) ||
            cellAt(1).contains(circle.center))
        .toList();
    expect(marks, hasLength(2));
    final [head, dot] = marks;
    expect(head.center, cellAt(0).center);
    expect(dot.center, cellAt(1).center);
    expect(
      head.size,
      _sizeNear(const Size.square(5.6)),
      reason: 'the small one — the sheet\'s dot',
    );
    expect(dot.size, _sizeNear(head.size));
    expect(
      head.line,
      isNull,
      reason:
          'the unnamed head wears mark 2 until another is picked (F-489; '
          '↩️mark 1 from F-469)',
    );
    expect(
      dot.line,
      dotMark == InbetweenMark.one
          ? closeTo(inbetweenMarkRingWidth, 1e-9)
          : isNull,
    );
    expect(
      laid.paragraphs.where((box) => box.overlaps(cellAt(0))),
      isEmpty,
      reason: '↩️the head printed ● as its 10px cel number',
    );
  });
  }

  // 🗣️F-489 (유저 2026-10-27): 「이름 없는 블록의 기본 마크1,2인지
  // 설정할수있게 … 기본값은 마크2로 둠」 — the unnamed head wears the mark
  // Preferences ▸ Display picks on every surface that draws it, and a pick
  // anew draws it again where it stands.
  group('the unnamed head wears the mark picked for it (F-489)', () {
    tearDown(
      () => AppFrameGridSettings.settings.value = const AppFrameGridSettings(),
    );
    // To a step of the grid's ops: a row's mark is read back off them.
    final ringed = closeTo(inbetweenMarkRingWidth, _q8);

    for (final mark in InbetweenMark.values) {
      final line = mark == InbetweenMark.one ? ringed : isNull;
      test('the row, the flip window and the sheet draw $mark', () {
        final row = _Laid();
        rowPainter(
          Axis.horizontal,
          unnamedMark: mark,
        ).paint(row, rowSize(Axis.horizontal));
        expect(row.marks.first.line, line, reason: 'the row\'s head');

        final flip = _Laid();
        flipWindow(
          '',
          unnamedMark: mark,
        ).paint(flip, FlipHudMetrics.sizeFor(FlipHudAxis.frame));
        expect(flip.marks.single.line, line, reason: 'the flip window');

        final sheet = TimesheetDocument.fromCut(
          cut: Cut(
            id: const CutId('cut-1'),
            name: '1',
            duration: 12,
            canvasSize: const CanvasSize(width: 1920, height: 1080),
            // The 動画 row prints in the CELL block, the other in ACTION.
            layers: [
              layer,
              layer.copyWith(
                id: const LayerId('douga'),
                mark: const LayerMark(process: LayerProcess.inbetween),
              ),
            ],
          ),
          projectName: 'P',
          fps: 24,
          unnamedMark: mark,
        );
        TimesheetColumn block(TimesheetColumnKind kind) =>
            sheet.columns.firstWhere((column) => column.kind == kind);
        for (final kind in [
          TimesheetColumnKind.action,
          TimesheetColumnKind.cel,
        ]) {
          expect(block(kind).cells[0].mark, mark, reason: 'the sheet, $kind');
        }
      });
    }

    test('a pick anew repaints the row and the flip window', () {
      expect(
        rowPainter(Axis.horizontal).shouldRepaint(rowPainter(Axis.horizontal)),
        isFalse,
        reason: '⛔premise: nothing else moved between the two',
      );
      expect(
        rowPainter(
          Axis.horizontal,
          unnamedMark: InbetweenMark.one,
        ).shouldRepaint(rowPainter(Axis.horizontal)),
        isTrue,
      );
      final snapshot = flipWindow('').snapshot;
      expect(
        flipWindow(
          '',
          snapshot: snapshot,
        ).shouldRepaint(flipWindow('', snapshot: snapshot)),
        isFalse,
        reason: '⛔premise: nothing else moved between the two',
      );
      expect(
        flipWindow(
          '',
          snapshot: snapshot,
          unnamedMark: InbetweenMark.one,
        ).shouldRepaint(flipWindow('', snapshot: snapshot)),
        isTrue,
      );
    });

    testWidgets('the folded row\'s strip hears the pick where it stands', (
      tester,
    ) async {
      final strip = find.byKey(const ValueKey<String>('collapsed-strip'));
      final before = await foldedStrip(tester, '');
      expect(before.marks.single.line, isNull, reason: 'mark 2 to begin');
      final painted = tester.widget<CustomPaint>(strip).painter!;

      AppFrameGridSettings.settings.value = const AppFrameGridSettings(
        unnamedMark: InbetweenMark.one,
      );
      await tester.pump();
      final painter = tester.widget<CustomPaint>(strip).painter!;
      expect(painter.shouldRepaint(painted), isTrue);
      final after = _Laid()..size = tester.getSize(strip);
      painter.paint(after, after.size!);
      expect(after.marks.single.line, ringed);
    });
  });
}

/// What a painter lays down — its marks, and the boxes of its paragraphs —
/// following the transforms.
///
/// A mark is drawn as the rounded rect that is as round as it is narrow
/// ([inbetweenMarkShape]): a disc, or a disc narrowed. No paper is that
/// round, so that is how one is told from the other here. Mark 1 is that
/// shape ringed (I-130), its [_LaidMark.line] the ring's width — null for a
/// filled one.
/// What a surface lays on a canvas: its marks — drawn by hand where no tile
/// shows the surface ([paintInbetweenMark]), and by the grid's CPU raster on
/// a row ([writeInbetweenMark]), there to a q8 step ([_q8]) — and the
/// boxes of its words.
class _Laid implements Canvas {
  _Laid() : _grid = listenToGridShapes();

  final GridShapesDrawn _grid;
  final _byHand = <_LaidMark>[];

  List<_LaidMark> get marks => [
    ..._byHand,
    for (final shape in _grid.shapes)
      if ((shape.op == TimelineGridTileOp.rrectFill ||
              shape.op == TimelineGridTileOp.rrectRing) &&
          (shape.radius * 2 - shape.rect.shortestSide).abs() <= _q8)
        (
          center: shape.rect.center,
          size: shape.rect.size,
          color: shape.color,
          line: shape.line,
        ),
  ];

  final paragraphs = <Rect>[];
  Size? size;
  final _saved = <Matrix4>[];
  var _transform = Matrix4.identity();

  @override
  void save() => _saved.add(_transform.clone());

  @override
  void saveLayer(Rect? bounds, Paint paint) => save();

  @override
  void restore() => _transform = _saved.removeLast();

  @override
  void translate(double dx, double dy) =>
      _transform = _transform.multiplied(Matrix4.translationValues(dx, dy, 0));

  @override
  void rotate(double radians) =>
      _transform = _transform.multiplied(Matrix4.rotationZ(radians));

  @override
  void scale(double sx, [double? sy]) => _transform = _transform.multiplied(
    Matrix4.diagonal3Values(sx, sy ?? sx, 1),
  );

  @override
  void drawRRect(RRect rrect, Paint paint) => _lay(rrect, paint, line: null);

  @override
  void drawDRRect(RRect outer, RRect inner, Paint paint) {
    final across = (outer.width - inner.width) / 2;
    final along = (outer.height - inner.height) / 2;
    // A band of one width on every side, or nothing a mark would draw.
    _lay(outer, paint, line: (across - along).abs() < 1e-9 ? across : -1);
  }

  void _lay(RRect rrect, Paint paint, {required double? line}) {
    if ((rrect.tlRadiusX * 2 - rrect.shortestSide).abs() > 1e-9) {
      return;
    }
    _byHand.add((
      center: MatrixUtils.transformPoint(_transform, rrect.center),
      size: Size(rrect.width, rrect.height),
      color: paint.color,
      line: line,
    ));
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => paragraphs.add(
    MatrixUtils.transformRect(
      _transform,
      offset & Size(paragraph.maxIntrinsicWidth, paragraph.height),
    ),
  );

  @override
  int getSaveCount() => _saved.length + 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

typedef _LaidMark = ({Offset center, Size size, Color color, double? line});

/// [expected] to the billionth of a pixel — or to [within]: a mark's box is
/// read back off the shape it was drawn as, which is laid about its centre.
Matcher _sizeNear(Size expected, {double within = 1e-9}) => isA<Size>()
    .having((size) => size.width, 'width', closeTo(expected.width, within))
    .having((size) => size.height, 'height', closeTo(expected.height, within));

/// [expected] to a step of the grid's ops ([_q8]).
Matcher _offsetNear(Offset expected) => isA<Offset>()
    .having((at) => at.dx, 'dx', closeTo(expected.dx, _q8))
    .having((at) => at.dy, 'dy', closeTo(expected.dy, _q8));

/// The step the grid's ops write a length in, a pixel's 256th — what a mark
/// the row draws through the grid's raster is read back to.
const _q8 = 1 / 256;
