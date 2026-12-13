// ONE HEAD RING, ROUND ITS NUMBER ON EVERY SURFACE (I-185).
//
// 🗣️유저 2026-12-01: 「원화에서 원화넘버엔 이름에 동그라미 치고, 원화에서
// 참고 … 넘버엔 삼각형을 침. … 이름 전체에 걸쳐 동그라미 삼각형 치기때문에
// 이름이 길어지면 동그라미도 맞춰서 길어져서 제대로 감싸도록」 — and Q1
// 「그림마다」: the ring is the drawing's, so every block of it wears it.
//
// These pins look at what each surface lays round a ringed head: the row
// (its tile, and the classic pass where the tile is not up), the flip
// window, the folded strip and the sheet. What the drawing's head IS is
// pinned in `cel_number_of_test`, the sheet's cells in
// `timesheet_document_test`, the XDTS file in `xdts_builder_test`.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart' show FlipHudAxis;
import 'package:anicel/src/ui/canvas/flip_hud_model.dart';
import 'package:anicel/src/ui/canvas/flip_hud_overlay.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart' show sizeAlong;
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/head_ring.dart'
    show headRingBoxSize, headRingWordAt, headRingWordRoom;
import 'package:anicel/src/ui/timeline/inbetween_mark_painter.dart'
    show inbetweenMarkRingWidth;
import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';

import '../../helpers/canvas_transforms.dart';
import '../../helpers/cel_of.dart' show celNamed;
import '../../helpers/exposure_of.dart';
import '../../helpers/grid_shapes_drawn.dart';
import 'timeline_frame_geometry_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const font = 14.0;
  const rowExtent = 28.0;
  const frames = 8;

  /// A row of one drawing, [name], ringed [ring] by hand, over [blocks].
  TimelineRowCellsPainter rowPainter(
    Axis axis, {
    required String name,
    required InbetweenMark? ring,
    Map<int, TimelineExposure> blocks = const {
      0: TimelineExposure.drawing(FrameId('key'), length: frames),
    },
    double cell = 24,
    double devicePixelRatio = 1,
  }) => TimelineRowCellsPainter(
    layer: Layer(
      id: const LayerId('row'),
      name: 'A',
      frames: [Frame(id: const FrameId('key'), duration: 1)],
      timeline: blocks,
    ),
    geometry: testFrameGeometry(
      frameCellExtent: cell,
      frameEndIndexExclusive: frames,
    ),
    crossAxisExtent: rowExtent,
    exposureStateForLayer: exposureOf,
    celForLayer: (layer, frame) => celNamed(name, headMark: ring),
    colorScheme: const ColorScheme.dark(),
    baseTextStyle: const TextStyle(fontSize: font),
    axis: axis,
    devicePixelRatio: devicePixelRatio,
  );

  int opOf(InbetweenMark ring) => switch (ring) {
    InbetweenMark.one => TimelineGridTileOp.rrectRing,
    InbetweenMark.two => TimelineGridTileOp.triangleRing,
  };

  // The ring's own law, the cheapest place to say it: what each surface
  // lays it by is pinned below. None of it asks which mark the ring is
  // (F-669): mark 2's triangle stands in mark 1's box.
  group('the ring keeps its word clear of its line, however long', () {
    const ringLine = inbetweenMarkRingWidth;
    final words = [
      const Size(8, 14),
      const Size(15, 14),
      const Size(64, 14),
      const Size(120, 10),
    ];

    test('the word stands 0.15 of its line in from the stadium\'s line — '
        'over and under it, and along it from each corner into the round '
        'ends', () {
      for (final word in words) {
        final box = headRingBoxSize(word);
        final at = headRingWordAt(box, word);
        final laid = at & word;
        final gap = word.height * 0.15;
        // The stadium's spine — its straight run — and how far round it
        // its line's inside stands.
        final inner = box.height / 2 - ringLine;
        final run = (box.width - box.height) / 2;
        final middle = (Offset.zero & box).center;
        expect(
          inner - word.height / 2,
          closeTo(gap, 1e-9),
          reason: '$word: over and under it',
        );
        for (final corner in [
          Offset(laid.left - gap, laid.top),
          Offset(laid.right + gap, laid.top),
          Offset(laid.left - gap, laid.bottom),
          Offset(laid.right + gap, laid.bottom),
        ]) {
          final onSpine = Offset(
            (corner.dx - middle.dx).clamp(-run, run) + middle.dx,
            middle.dy,
          );
          expect(
            (corner - onSpine).distance,
            lessThanOrEqualTo(inner + 1e-9),
            reason: '$word: a gap along from its corner, $corner',
          );
        }
      }
    });

    test('the word a box makes room for rings to that box', () {
      for (final room in [60.0, 100.0, 300.0]) {
        final word = headRingWordRoom(room, 14);
        expect(
          headRingBoxSize(Size(word, 14)).width,
          closeTo(room, 1e-6),
          reason: 'in $room',
        );
      }
    });
  });

  test('a tile rings its head\'s number in the cell\'s ink — round for mark '
      '1, a triangle for mark 2 in the same box, the word where it stands '
      'in either (F-669) — round the whole word, however long, and nothing '
      'round an unringed one', () async {
    for (final axis in Axis.values) {
      for (final dpr in [1.0, 1.5, 2.0]) {
        Future<({List<DrawnGridShape> rings, Rect word})> tile(
          String name,
          InbetweenMark? ring,
        ) async {
          final painter = rowPainter(
            axis,
            name: name,
            ring: ring,
            devicePixelRatio: dpr,
          );
          final ops = await TimelineGridTileStore.instance.debugForegroundOps(
            painter: painter,
            spanStartIndex: 0,
            spanEndIndexExclusive: frames,
            devicePixelRatio: dpr,
          );
          final shapes = gridShapesIn(ops, (
            origin: timelineSpanOrigin(painter, 0),
            devicePixelRatio: dpr,
          ));
          final glyphs = [
            for (final shape in shapes)
              if (shape.op == TimelineGridTileOp.glyph) shape.rect,
          ];
          expect(glyphs, isNotEmpty, reason: '⛔전제: the word is written');
          final ink = timelineGridPackRgba(
            painter.foregroundInkFor(painter.cellModelAt(0)),
          );
          final rings = [
            for (final shape in shapes)
              if (shape.op != TimelineGridTileOp.glyph) shape,
          ];
          for (final drawn in rings) {
            expect(timelineGridPackRgba(drawn.color), ink);
            expect(drawn.line, closeTo(inbetweenMarkRingWidth, _q8));
          }
          return (
            rings: rings,
            word: glyphs.reduce((a, b) => a.expandToInclude(b)),
          );
        }

        expect(
          (await tile('A1', null)).rings,
          isEmpty,
          reason: '$axis at $dpr: a number no hand ringed',
        );
        final laid = <InbetweenMark, List<({Rect ring, Rect word})>>{};
        for (final ring in InbetweenMark.values) {
          final where = '$axis, $ring at $dpr';
          final short = await tile('A1', ring);
          final long = await tile('A1234567', ring);
          laid[ring] = [
            for (final (:rings, :word) in [short, long])
              (ring: rings.single.rect, word: word),
          ];
          for (final (:rings, :word) in [short, long]) {
            expect(rings, hasLength(1), reason: where);
            final drawn = rings.single;
            expect(drawn.op, opOf(ring), reason: where);
            if (ring == InbetweenMark.one) {
              expect(
                drawn.radius * 2,
                closeTo(drawn.rect.shortestSide, 2 * _q8),
                reason: '$where: as round as it is high',
              );
            }
            // The word's bake bleeds a pixel round it (`word_bake`): held
            // whole all the same, the ring keeping a gap off it.
            expect(
              drawn.rect.inflate(_q8),
              _holds(word),
              reason: '$where: 「이름 전체에 걸쳐」',
            );
            expect(
              drawn.rect.center.dx,
              closeTo(word.center.dx, 1),
              reason: '$where: centred on its word',
            );
            expect(
              word.center.dy - drawn.rect.center.dy,
              closeTo(0, 1),
              reason: '$where: in the ring\'s middle',
            );
          }
          // Along a row the block takes the longer word on; across a
          // standing row both fill its width, the longer narrowed more.
          if (axis == Axis.horizontal) {
            expect(
              long.rings.single.rect.width - short.rings.single.rect.width,
              greaterThanOrEqualTo(long.word.width - short.word.width - 1),
              reason: '$where: 「이름이 길어지면 동그라미도 맞춰서 길어져서」',
            );
          }
        }
        expect(
          laid[InbetweenMark.two],
          laid[InbetweenMark.one],
          reason:
              '$axis at $dpr: 「동그라미 넣었을때랑 같은위치」 — the word as '
              'it stands in mark 1\'s ring, and the triangle in that box',
        );
      }
    }
  });

  test('a row draws a ring where its tile is not up as the tile bakes it — '
      'the same ops, counted from the start of the span it stands in, on '
      'every block of the drawing', () async {
    // Cells of 200px make spans of four frames: the drawing's first block
    // heads the first, its second the second.
    const blocks = {
      0: TimelineExposure.drawing(FrameId('key'), length: 4),
      6: TimelineExposure.drawing(FrameId('key'), length: 2),
    };
    for (final axis in Axis.values) {
      for (final ring in InbetweenMark.values) {
        final painter = rowPainter(
          axis,
          name: 'A1',
          ring: ring,
          blocks: blocks,
          cell: 200,
          devicePixelRatio: 1.5,
        );
        final drawn = listenToGridShapes();
        painter.paint(
          Canvas(ui.PictureRecorder()),
          sizeAlong(axis, along: 200.0 * frames, across: rowExtent),
        );
        final rings = [
          for (var at = 0; at < drawn.streams.length; at += 1)
            if (drawn.shapesOf(at) case [final only]
                when only.op == opOf(ring))
              drawn.streams[at],
        ];
        final where = '$axis, $ring';
        expect(rings, hasLength(2), reason: '$where: 「그림마다」 — both blocks');
        for (final (index, (start, end)) in [(0, (0, 4)), (1, (4, 8))]) {
          expect(
            rings[index].pixels.origin,
            timelineSpanOrigin(painter, start),
            reason: '$where: counted from its span\'s start',
          );
          final tile = await TimelineGridTileStore.instance.debugForegroundOps(
            painter: painter,
            spanStartIndex: start,
            spanEndIndexExclusive: end,
            devicePixelRatio: 1.5,
          );
          expect(
            _runIn(tile, rings[index].ops),
            isTrue,
            reason: '$where: the ops its tile bakes of span [$start, $end)',
          );
        }
      }
    }
  });

  test('🚨a row lays its word over its ring where its tile is not up, as '
      'its tile lays its words over its marks (F-669: 「글자가 우선이니까 '
      '도형은 아래」)', () {
    const blocks = {
      0: TimelineExposure.drawing(FrameId('key'), length: 4),
      6: TimelineExposure.drawing(FrameId('key'), length: 2),
    };
    for (final axis in Axis.values) {
      for (final ring in InbetweenMark.values) {
        final drawn = listenToGridShapes();
        List<Rect> ringsSoFar() => [
          for (var at = 0; at < drawn.streams.length; at += 1)
            if (drawn.shapesOf(at) case [final only]
                when only.op == opOf(ring))
              only.rect,
        ];
        final canvas = _WordsOverRings(ringsSoFar);
        rowPainter(
          axis,
          name: 'A1',
          ring: ring,
          blocks: blocks,
          cell: 200,
          devicePixelRatio: 1.5,
        ).paint(
          canvas,
          sizeAlong(axis, along: 200.0 * frames, across: rowExtent),
        );
        final rings = ringsSoFar();
        expect(rings, hasLength(2), reason: '⛔전제: $axis, $ring — 「그림마다」');
        // Each block's word, the one its ring stands round — and the rings
        // drawn by the time it was.
        final ringed = [
          for (final (:word, :under) in canvas.words)
            if (rings.indexWhere((ring) => ring.contains(word.center))
                case final at when at >= 0)
              (ring: at, under: under),
        ];
        expect(
          ringed,
          [(ring: 0, under: 1), (ring: 1, under: 2)],
          reason: '$axis, $ring: each block\'s ring drawn before its word',
        );
      }
    }
  });

  FlipHudSnapshot oneRun(InbetweenMark? ring, {int frameIndex = 0}) =>
      FlipHudSnapshot(
        rows: [
          FlipHudRow(
            name: 'A',
            kind: LayerKind.animation,
            runs: [
              FlipHudRun(
                startIndex: 0,
                length: 2,
                label: 'A1',
                headMark: ring,
              ),
            ],
          ),
        ],
        rowIndex: 0,
        frameIndex: frameIndex,
        frameCount: frames,
      );

  /// What [paint] lays with the head ringed [ring] that it lays with none:
  /// the ring, one shape — and the word it stands round.
  void expectRingedWord(
    void Function(Canvas canvas, InbetweenMark? ring) paint,
    InbetweenMark ring, {
    required String where,
    Rect? within,
  }) {
    final plain = _Rings();
    paint(plain, null);
    final ringed = _Rings();
    paint(ringed, ring);
    final added = [
      for (final shape in ringed.rings)
        if (!plain.rings.contains(shape)) shape,
    ];
    expect(added, hasLength(1), reason: '$where: one ring');
    final (kind, box) = added.single;
    expect(kind, ring, reason: where);
    if (within != null) {
      expect(
        within.inflate(_single),
        _holds(box),
        reason: '$where: in its room',
      );
    }
    final words = [
      for (final word in ringed.words)
        if (box.contains(word.center)) word,
    ];
    expect(words, hasLength(1), reason: '⛔전제: $where — its word');
    expect(box.inflate(_single), _holds(words.single), reason: where);
    expect(
      box.center.dx,
      closeTo(words.single.center.dx, _single),
      reason: '$where: centred on its word',
    );
    expect(
      ringed.drawn.indexOf(box) < ringed.drawn.indexOf(words.single),
      isTrue,
      reason: '$where: the ring under its word (F-669)',
    );
    if (ring == InbetweenMark.two) {
      final round = _Rings();
      paint(round, InbetweenMark.one);
      final (_, roundBox) = [
        for (final shape in round.rings)
          if (!plain.rings.contains(shape)) shape,
      ].single;
      expect(
        ringed.words,
        round.words,
        reason:
            '$where: 「동그라미 넣었을때랑 같은위치」 — every word where '
            'it stands with mark 1',
      );
      // A path's bounds are read back in single precision ([_single]).
      expect(
        [box.left, box.top, box.right, box.bottom],
        [
          for (final edge in [
            roundBox.left,
            roundBox.top,
            roundBox.right,
            roundBox.bottom,
          ])
            closeTo(edge, _single),
        ],
        reason: '$where: the triangle in mark 1\'s box',
      );
    }
  }

  test('the flip window rings the head\'s number in its slot', () {
    final size = FlipHudMetrics.sizeFor(FlipHudAxis.frame);
    for (final ring in InbetweenMark.values) {
      expectRingedWord(
        (canvas, ring) => FlipHudPainter(
          snapshot: oneRun(ring),
          axis: FlipHudAxis.frame,
          frameStep: true,
          colorScheme: const ColorScheme.dark(),
          baseTextStyle: const TextStyle(fontSize: font),
        ).paint(canvas, size),
        ring,
        where: 'the flip window, $ring',
      );
    }
  });

  testWidgets('the folded row\'s strip rings the head\'s number in its '
      'block', (tester) async {
    for (final ring in InbetweenMark.values) {
      final painters = <InbetweenMark?, CustomPainter>{};
      late Size size;
      for (final drawn in [null, ...InbetweenMark.values]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 600,
                child: CollapsedRowOverlay(
                  snapshot: oneRun(drawn, frameIndex: 5),
                  rail: null,
                  naturalRailWidth: 100,
                  // Wide enough a block for its ringed word to stand whole.
                  pixelsPerFrame: 40,
                  framesPerSecond: 24,
                  seLinesRead: true,
                ),
              ),
            ),
          ),
        );
        final strip = find.byKey(const ValueKey<String>('collapsed-strip'));
        size = tester.getSize(strip);
        painters[drawn] = tester.widget<CustomPaint>(strip).painter!;
      }
      expectRingedWord(
        (canvas, drawn) => painters[drawn]!.paint(canvas, size),
        ring,
        where: 'the folded strip, $ring',
        // The block's room: frames 0-1 at 40px, inset 1 along, 4 across.
        within: Rect.fromLTRB(1, 4, 80 - 1, size.height - 4),
      );
    }
  });

  test('the sheet rings the head\'s number in its cell', () {
    TimesheetDocument documentOf(InbetweenMark? ring) =>
        TimesheetDocument.fromCut(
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
                  Frame(
                    id: const FrameId('key'),
                    duration: 1,
                    name: 'A1',
                    headMark: ring,
                  ),
                ],
                timeline: {
                  0: const TimelineExposure.drawing(FrameId('key'), length: 3),
                },
              ),
            ],
          ),
          projectName: 'P',
          fps: 24,
        );
    final document = documentOf(null);
    final layout = TimesheetDocumentLayout(document: document);
    final left = layout.halfLeft(0, 0) + layout.columnLeftInHalf(0);
    final cell = Rect.fromLTWH(
      left,
      layout.halfRowsTop(0),
      layout.columnWidthFor(document.columns[0].kind),
      TimesheetDocumentLayout.rowHeight,
    );
    for (final ring in InbetweenMark.values) {
      expectRingedWord(
        (canvas, drawn) {
          final document = documentOf(drawn);
          final layout = TimesheetDocumentLayout(document: document);
          TimesheetDocumentPainter(
            words: timesheetWordsIn(AppLanguage.en),
            face: const TextStyle(),
            document: document,
            layout: layout,
            layers: const {SheetPaintLayer.content},
          ).paint(canvas, layout.documentSize);
        },
        ring,
        where: 'the sheet, $ring',
        within: cell,
      );
    }
  });
}

/// The step the grid's ops write a length in, a pixel's 256th.
const _q8 = 1 / 256;

/// What a drawn path's bounds are read back to: the engine keeps them in
/// single precision.
const _single = 1e-4;

/// A box that holds [inner] whole, edges included.
Matcher _holds(Rect inner) => predicate<Rect>(
  (box) =>
      box.left <= inner.left &&
      inner.right <= box.right &&
      box.top <= inner.top &&
      inner.bottom <= box.bottom,
  'a box holding $inner',
);

/// Whether [run] stands in [all] as one stretch of its words.
bool _runIn(Int32List all, Int32List run) {
  for (var from = 0; from + run.length <= all.length; from += 1) {
    var at = 0;
    while (at < run.length && all[from + at] == run[at]) {
      at += 1;
    }
    if (at == run.length) {
      return true;
    }
  }
  return false;
}

/// What a surface draws by hand round its words: a head's ring — a
/// stadium ([Canvas.drawDRRect]) or a triangle ([Canvas.drawPath]) — and
/// the boxes of its words, where each was painted.
class _Rings extends CanvasTransforms {
  final rings = <(InbetweenMark, Rect)>[];
  final words = <Rect>[];

  /// Every ring's box and word's box, in the order they were drawn.
  final drawn = <Rect>[];

  @override
  void saveLayer(Rect? bounds, Paint paint) => save();

  @override
  void drawDRRect(RRect outer, RRect inner, Paint paint) =>
      _ring(InbetweenMark.one, outer.outerRect);

  @override
  void drawPath(Path path, Paint paint) =>
      _ring(InbetweenMark.two, path.getBounds());

  void _ring(InbetweenMark ring, Rect bounds) {
    final box = MatrixUtils.transformRect(current, bounds);
    rings.add((ring, box));
    drawn.add(box);
  }

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) {
    final box = MatrixUtils.transformRect(
      current,
      offset & Size(paragraph.maxIntrinsicWidth, paragraph.height),
    );
    words.add(box);
    drawn.add(box);
  }
}

/// Each word painted, and how many rings the grid's raster had drawn
/// ([ringsSoFar]) by then.
class _WordsOverRings extends CanvasTransforms {
  _WordsOverRings(this.ringsSoFar);

  final List<Rect> Function() ringsSoFar;
  final words = <({Rect word, int under})>[];

  @override
  void saveLayer(Rect? bounds, Paint paint) => save();

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) => words.add((
    word: MatrixUtils.transformRect(
      current,
      offset & Size(paragraph.maxIntrinsicWidth, paragraph.height),
    ),
    under: ringsSoFar().length,
  ));
}
