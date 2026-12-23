import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/se_dialogue_spacing.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show sizeAlong, sizedAlong;
import 'package:anicel/src/ui/timeline/dialogue_fit_text.dart';
import 'package:anicel/src/ui/timeline/se_crossing_mark_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_handle.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_shapes.dart'
    show timelineGridPixelsFrom;
import 'package:anicel/src/ui/timeline/timeline_instruction_row_visual.dart';
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

/// Every painter that serves both orientations is pinned on BOTH — the
/// characterisation the round-8 clone audit (C9) wrote before the
/// main/cross projection moved into `axis_turn.dart`.
///
/// 🚨The x-sheet is the timeline turned on its side, and the turn used to be
/// spelled by hand at the top of every `paint` (`horizontal ? size.width :
/// size.height`) — a fork per painter, each a place for one orientation to
/// lag the other. The horizontal side was pinned by the painters' own tests;
/// the VERTICAL side of most of them was not, which is how a projection
/// swapped in one painter would have shipped. These read the geometry off a
/// spy canvas where the drawing is lines and rects, and off pixels where it
/// is a filled path — a test on the painter's fields would pass while the
/// drawing moved.
class _CanvasSpy implements Canvas {
  final lines = <({Offset from, Offset to})>[];
  final rects = <Rect>[];
  final rrects = <Rect>[];
  final paths = <Path>[];
  final pathInks = <int>[];

  /// What a fill was cut to, and the shapes filled under each cut
  /// ([SuperellipseCut.drawRSuperellipseCut]).
  final cuts = <Rect>[];
  final shapes = <ui.RSuperellipse>[];

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) => cuts.add(rect);

  @override
  void drawRSuperellipse(ui.RSuperellipse rsuperellipse, Paint paint) =>
      shapes.add(rsuperellipse);

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      lines.add((from: p1, to: p2));

  @override
  void drawRect(Rect rect, Paint paint) => rects.add(rect);

  @override
  void drawRRect(RRect rrect, Paint paint) => rrects.add(rrect.outerRect);

  @override
  void drawPath(Path path, Paint paint) {
    paths.add(path);
    pathInks.add(paint.color.toARGB32());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The [edge] grip of a block of 24px cells, filling its box
/// ([paintBlockEdgeGrip]).
class _OneGrip extends CustomPainter {
  const _OneGrip(this.edge, this.axis);

  final TimelineBlockEdge edge;
  final Axis axis;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    paintBlockEdgeGrip(
      canvas,
      (
        box: box,
        edge: edge,
        paperCorner: blockEdgeGripCornerRadius(
          box,
          axis: axis,
          frameCellExtent: 24,
        ),
        color: const Color(0xFF000000),
        cellExtent: 24,
      ),
      axis: axis,
      pixels: timelineGridPixelsFrom(box, 1),
    );
  }

  @override
  bool shouldRepaint(_OneGrip oldDelegate) => false;
}

Future<Uint32List> _rasterize(CustomPainter painter, Size size) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    try {
      final data = await image.toByteData();
      return data!.buffer.asUint32List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

bool _inked(Uint32List pixels, Size size, int x, int y) =>
    pixels[y * size.width.toInt() + x] != 0;

void main() {
  final scheme = buildAppTheme().colorScheme;

  group('TimelineGridSheetPainter', () {
    // 16px cells: cadence 1, so every frame boundary carries a line. Three
    // rows of 10, the middle one on a ground of its own (an fx lane).
    final host = scheme.surfaceContainerHighest;
    final lane = timelineLaneGround(host);
    _CanvasSpy paint(Axis axis, Size size) {
      final spy = _CanvasSpy();
      TimelineGridSheetPainter(
        frameCellExtent: 16,
        framesPerSecond: 24,
        colorScheme: scheme,
        ground: host,
        axis: axis,
        rows: TimelineGridRows([
          (extent: 10, ground: host),
          (extent: 10, ground: lane),
          (extent: 10, ground: host),
        ]),
      ).paint(spy, size);
      return spy;
    }

    test('horizontal: frame lines stand up the height, the lane stretch and '
        'the seams lie across the width', () {
      final spy = paint(Axis.horizontal, const Size(48, 30));
      // The host pass the whole height, then the lane's stretch again.
      expect(spy.lines.map((l) => (l.from, l.to)), [
        (const Offset(16.5, 0), const Offset(16.5, 30)),
        (const Offset(32.5, 0), const Offset(32.5, 30)),
        (const Offset(48.5, 0), const Offset(48.5, 30)),
        (const Offset(16.5, 10), const Offset(16.5, 20)),
        (const Offset(32.5, 10), const Offset(32.5, 20)),
        (const Offset(48.5, 10), const Offset(48.5, 20)),
      ]);
      // The lane's ground, then every row's LAST pixel ruled.
      expect(spy.rects, [
        const Rect.fromLTRB(0, 10, 48, 20),
        const Rect.fromLTRB(0, 9, 48, 10),
        const Rect.fromLTRB(0, 19, 48, 20),
        const Rect.fromLTRB(0, 29, 48, 30),
      ]);
    });

    test('vertical: frame lines lie across the width, the lane stretch and '
        'the seams stand up the height', () {
      final spy = paint(Axis.vertical, const Size(30, 48));
      expect(spy.lines.map((l) => (l.from, l.to)), [
        (const Offset(0, 16.5), const Offset(30, 16.5)),
        (const Offset(0, 32.5), const Offset(30, 32.5)),
        (const Offset(0, 48.5), const Offset(30, 48.5)),
        (const Offset(10, 16.5), const Offset(20, 16.5)),
        (const Offset(10, 32.5), const Offset(20, 32.5)),
        (const Offset(10, 48.5), const Offset(20, 48.5)),
      ]);
      expect(spy.rects, [
        const Rect.fromLTRB(10, 0, 20, 48),
        const Rect.fromLTRB(9, 0, 10, 48),
        const Rect.fromLTRB(19, 0, 20, 48),
        const Rect.fromLTRB(29, 0, 30, 48),
      ]);
    });
  });

  // The wash is a box of its own size now (F-244-drag-start ③), not a
  // painter over the whole grid — its turn is read off where the box lands.
  group('TimelineOutsideCutWash', () {
    Future<Rect> washed(
      WidgetTester tester,
      Axis axis,
      Size size,
      double outsideStart,
    ) async {
      await tester.pumpWidget(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: Stack(
              textDirection: TextDirection.ltr,
              children: [
                TimelineOutsideCutWash(outsideStart: outsideStart, axis: axis),
              ],
            ),
          ),
        ),
      );
      return tester.getRect(find.byType(ColoredBox));
    }

    testWidgets('horizontal: the wash covers from the cut end to the right '
        'edge', (tester) async {
      expect(
        await washed(tester, Axis.horizontal, const Size(40, 24), 20),
        const Rect.fromLTWH(20, 0, 20, 24),
      );
    });

    testWidgets('vertical: the wash covers from the cut end to the bottom '
        'edge, and a cut end past the HEIGHT (not the width) covers '
        'nothing', (tester) async {
      expect(
        await washed(tester, Axis.vertical, const Size(24, 40), 20),
        const Rect.fromLTWH(0, 20, 24, 20),
      );
      expect(
        (await washed(tester, Axis.vertical, const Size(24, 40), 30)).height,
        10,
      );
      expect(
        (await washed(tester, Axis.vertical, const Size(24, 40), 40)).isEmpty,
        isTrue,
      );
    });
  });

  group('the instruction marks', () {
    const cellExtent = 48.0;
    const crossExtent = 30.0;
    const spanCells = 5;
    const mainExtent = cellExtent * spanCells;
    const midCross = 15;

    Layer layerWith(String instructionId, {String? valueA, String? valueB}) =>
        Layer(
          id: const LayerId('cam-1'),
          name: 'CAM 1',
          kind: LayerKind.instruction,
          frames: const [],
          timeline: const {},
          instructions: {
            0: InstructionEvent(
              instructionId: instructionId,
              length: spanCells,
              valueA: valueA,
              valueB: valueB,
            ),
          },
        );

    Size sizeFor(Axis axis) =>
        sizeAlong(axis, along: mainExtent, across: crossExtent);

    /// The pixel at [along] the axis and [across] it.
    bool inkAt(Uint32List pixels, Axis axis, int along, int across) =>
        axis == Axis.horizontal
        ? _inked(pixels, sizeFor(axis), along, across)
        : _inked(pixels, sizeFor(axis), across, along);

    Future<Uint32List> markPixels(
      WidgetTester tester,
      Axis axis,
      String instructionId, {
      String? valueA,
      String? valueB,
    }) async {
      final size = sizeFor(axis);
      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            width: size.width,
            height: size.height,
            child: TimelineFixedFrameSpanLayer(
              geometry: const TimelineFrameGeometry(
                frameCellExtent: cellExtent,
                frameStartIndex: 0,
                frameEndIndexExclusive: spanCells,
              ),
              crossAxisExtent: crossExtent,
              axis: axis,
              children: timelineRowInstructionOverlays(
                layer: layerWith(instructionId, valueA: valueA, valueB: valueB),
                frameStartIndex: 0,
                frameEndIndexExclusive: spanCells,
                axis: axis,
                defById: CameraInstructionSet.standard.defById,
              ),
            ),
          ),
        ),
      );
      // Down a column the writing paints through its own CustomPaint, so
      // the mark's painter is picked by type rather than by position.
      final painter = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byKey(
                const ValueKey<String>('timeline-instruction-cam-1-0'),
              ),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((p) => p.painter)
          .singleWhere(
            (p) => p.runtimeType.toString() == '_InstructionMarkPainter',
          );
      final pixels = await tester.runAsync(() => _rasterize(painter!, size));
      return pixels!;
    }

    for (final axis in Axis.values) {
      testWidgets('$axis: a nameless bar wears caps wide on the span edges '
          'and tapered inward, with the line between', (tester) async {
        final pixels = await markPixels(tester, axis, 'pan');
        expect(inkAt(pixels, axis, 4, midCross), isTrue);
        expect(inkAt(pixels, axis, mainExtent ~/ 2, midCross), isTrue);
        expect(inkAt(pixels, axis, mainExtent.toInt() - 4, midCross), isTrue);
        expect(inkAt(pixels, axis, 2, midCross - 5), isTrue);
        expect(inkAt(pixels, axis, 22, midCross - 5), isFalse);
        expect(
          inkAt(pixels, axis, mainExtent.toInt() - 2, midCross - 5),
          isTrue,
        );
        expect(
          inkAt(pixels, axis, mainExtent.toInt() - 22, midCross - 5),
          isFalse,
        );
      });

      testWidgets('$axis: a named bar keeps the endpoint cells empty', (
        tester,
      ) async {
        final pixels = await markPixels(
          tester,
          axis,
          'pan',
          valueA: 'A',
          valueB: 'B',
        );
        expect(inkAt(pixels, axis, 4, midCross), isFalse);
        expect(inkAt(pixels, axis, mainExtent.toInt() - 4, midCross), isFalse);
        expect(inkAt(pixels, axis, mainExtent ~/ 2, midCross), isTrue);
      });

      testWidgets('$axis: FI opens narrow → wide, FO wide → narrow', (
        tester,
      ) async {
        final fi = await markPixels(tester, axis, 'fi');
        expect(inkAt(fi, axis, 10, midCross - 8), isFalse);
        expect(inkAt(fi, axis, mainExtent.toInt() - 10, midCross - 8), isTrue);
        final fo = await markPixels(tester, axis, 'fo');
        expect(inkAt(fo, axis, 10, midCross - 8), isTrue);
        expect(inkAt(fo, axis, mainExtent.toInt() - 10, midCross - 8), isFalse);
      });

      testWidgets('$axis: O.L is two triangles meeting at the span centre', (
        tester,
      ) async {
        final ol = await markPixels(tester, axis, 'ol');
        // Bases span the whole cross extent on both span edges…
        expect(inkAt(ol, axis, 3, 2), isTrue);
        expect(inkAt(ol, axis, mainExtent.toInt() - 3, 2), isTrue);
        // …and taper to the centre: a quarter of the way in, the triangle
        // is half its base, so the row's edge is bare and its middle inked.
        expect(inkAt(ol, axis, 60, 2), isFalse);
        expect(inkAt(ol, axis, 60, midCross), isTrue);
        expect(inkAt(ol, axis, mainExtent.toInt() - 60, 2), isFalse);
      });
    }
  });

  // 🗣️F-358 (유저 2026-10-14): 「~ 제대로 보이게 … 빨간색으로 … 세로적으로
  // 중앙도아니고 중앙 살짝 위인것도 이상하고 … 방향을 세로로 해야지 지금
  // 가로로되있음. 이는 x시트도 마찬가지」.
  group('the SE crossing ~', () {
    const cellExtent = 48.0;
    const crossExtent = 30.0;
    const frames = 6;
    const mainExtent = cellExtent * frames;

    Future<({Rect wave, Offset hump, Size strip, List<int> inks})> painted(
      WidgetTester tester,
      Axis axis,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: sizedAlong(
            axis,
            along: mainExtent,
            across: crossExtent,
            child: TimelineFixedFrameSpanLayer(
              geometry: const TimelineFrameGeometry(
                frameCellExtent: cellExtent,
                frameStartIndex: 0,
                frameEndIndexExclusive: frames,
              ),
              crossAxisExtent: crossExtent,
              axis: axis,
              children: timelineRowSeContinuationMarks(
                layer: Layer(
                  id: const LayerId('se-1'),
                  name: 'S1',
                  kind: LayerKind.se,
                  frames: const [],
                  timeline: {
                    1: const TimelineExposure.drawing(
                      FrameId('f1'),
                      length: 8,
                    ),
                  },
                ),
                drawnFrameCount: 4,
                spillsInAtStart: false,
                frameStartIndex: 0,
                frameEndIndexExclusive: frames,
                axis: axis,
              ),
            ),
          ),
        ),
      );
      final mark = find.byKey(
        const ValueKey<String>('timeline-se-crossing-se-1-end'),
      );
      final paint = tester.widget<CustomPaint>(
        find.descendant(of: mark, matching: find.byType(CustomPaint)),
      );
      final strip = tester.getSize(mark);
      final spy = _CanvasSpy();
      paint.painter!.paint(spy, strip);
      final wave = spy.paths.single;
      // A quarter of the way along: the top of the first hump.
      final metric = wave.computeMetrics().single;
      return (
        wave: wave.getBounds(),
        hump: metric.getTangentForOffset(metric.length / 4)!.position,
        strip: strip,
        inks: spy.pathInks,
      );
    }

    for (final axis in Axis.values) {
      testWidgets('$axis: a red wave running ALONG the flow, in the middle '
          'of its strip across the row', (tester) async {
        final (:wave, :strip, :inks, hump: _) = await painted(tester, axis);
        expect(inks, [AppColors.danger.toARGB32()]);
        expect(wave.center.dx, closeTo(strip.width / 2, 0.01));
        expect(wave.center.dy, closeTo(strip.height / 2, 0.01));
        final (along, across) = axis == Axis.horizontal
            ? (wave.width, wave.height)
            : (wave.height, wave.width);
        expect(along, closeTo(seCrossingMarkLength, 0.01));
        expect(across, closeTo(2 * seCrossingMarkSwing, 0.01));
      });

      testWidgets('$axis: its first hump stands up out of a row, as the '
          'glyph\'s does — turned a quarter, to the right of a column', (
        tester,
      ) async {
        final (:wave, :hump, strip: _, inks: _) = await painted(tester, axis);
        final out = axis == Axis.horizontal
            ? wave.center.dy - hump.dy
            : hump.dx - wave.center.dx;
        expect(out, closeTo(seCrossingMarkSwing, 0.01));
      });
    }
  });

  group('SePaperSpan paper', () {
    Future<_CanvasSpy> paint(WidgetTester tester, Axis axis, Size size) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: SePaperSpan(
                axis: axis,
                frameCellExtent: 20,
                startFrame: 0,
              ),
            ),
          ),
        ),
      );
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(SePaperSpan),
          matching: find.byType(CustomPaint),
        ),
      );
      final spy = _CanvasSpy();
      paint.painter!.paint(spy, size);
      return spy;
    }

    // I-44: no line crosses the paper, and the paper stops a seam short of
    // the row's trailing cross edge — the bottom here, the right there.
    testWidgets('horizontal: the paper stops above the seam, no line on it', (
      tester,
    ) async {
      final spy = await paint(tester, Axis.horizontal, const Size(80, 24));
      expect(spy.lines, isEmpty);
      expect(spy.rrects, everyElement(const Rect.fromLTWH(0, 0, 80, 23)));
    });

    testWidgets('vertical: the paper stops left of the seam, no line on it', (
      tester,
    ) async {
      final spy = await paint(tester, Axis.vertical, const Size(24, 80));
      expect(spy.lines, isEmpty);
      expect(spy.rrects, everyElement(const Rect.fromLTWH(0, 0, 23, 80)));
    });
  });

  group('a grip', () {
    // Whether the grip inks each probe — off its pixels: a grip is drawn
    // by the grid's raster, a picture of its own.
    Future<bool Function(Offset)> painted(
      TimelineBlockEdge edge,
      Axis axis,
      Size size,
    ) async {
      final pixels = await _rasterize(
        _OneGrip(edge, axis),
        size,
      );
      return (Offset p) => _inked(pixels, size, p.dx.floor(), p.dy.floor());
    }

    // A box a third of a 24px cell along and half a 30px row across.
    const along = 8.0;
    const across = 15.0;

    test('the triangle sits in the corner the axis turns to: the end edge '
        'top-right on the timeline, bottom-left on the X-sheet', () async {
      final h = await painted(
        TimelineBlockEdge.end,
        Axis.horizontal,
        const Size(along, across),
      );
      expect(h(const Offset(along * 0.8, across * 0.2)), isTrue);
      expect(h(const Offset(along * 0.2, across * 0.8)), isFalse);

      final v = await painted(
        TimelineBlockEdge.end,
        Axis.vertical,
        const Size(across, along),
      );
      expect(v(const Offset(across * 0.2, along * 0.8)), isTrue);
      expect(v(const Offset(across * 0.8, along * 0.2)), isFalse);
    });

    test('the start edge bottom-left on the timeline, top-right on the '
        'X-sheet', () async {
      final h = await painted(
        TimelineBlockEdge.start,
        Axis.horizontal,
        const Size(along, across),
      );
      expect(h(const Offset(along * 0.2, across * 0.8)), isTrue);
      expect(h(const Offset(along * 0.8, across * 0.2)), isFalse);

      final v = await painted(
        TimelineBlockEdge.start,
        Axis.vertical,
        const Size(across, along),
      );
      expect(v(const Offset(across * 0.8, along * 0.2)), isTrue);
      expect(v(const Offset(across * 0.2, along * 0.8)), isFalse);
    });
  });

  group('DialogueFitText', () {
    Future<Uint32List> glyphs(WidgetTester tester, Axis axis, Size size) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: DialogueFitText(
                text: 'あいう',
                axis: axis,
                color: const Color(0xFF000000),
                frames: 9,
                spacing: SeDialogueSpacing.standard,
              ),
            ),
          ),
        ),
      );
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(DialogueFitText),
          matching: find.byType(CustomPaint),
        ),
      );
      final pixels = await tester.runAsync(
        () => _rasterize(paint.painter!, size),
      );
      return pixels!;
    }

    testWidgets('horizontal: the glyphs are spread over the WIDTH', (
      tester,
    ) async {
      const size = Size(120, 20);
      final pixels = await glyphs(tester, Axis.horizontal, size);
      var farInk = 0;
      for (var x = 80; x < 120; x += 1) {
        for (var y = 0; y < 20; y += 1) {
          if (_inked(pixels, size, x, y)) farInk += 1;
        }
      }
      expect(farInk, greaterThan(0), reason: 'the last glyph sits past 2/3');
    });

    testWidgets('vertical: the glyphs are spread over the HEIGHT', (
      tester,
    ) async {
      const size = Size(20, 120);
      final pixels = await glyphs(tester, Axis.vertical, size);
      var farInk = 0;
      for (var y = 80; y < 120; y += 1) {
        for (var x = 0; x < 20; x += 1) {
          if (_inked(pixels, size, x, y)) farInk += 1;
        }
      }
      expect(farInk, greaterThan(0), reason: 'the last glyph sits past 2/3');
    });
  });

  group('the FieldSlider track', () {
    Future<_CanvasSpy> track(WidgetTester tester, Axis axis, Size size) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: FieldSlider(
                  value: 0.5,
                  min: 0,
                  max: 1,
                  axis: axis,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final painter = tester
          .widget<FieldSliderTrack>(find.byType(FieldSliderTrack))
          .fill;
      expect(
        painter.runtimeType.toString(),
        '_FieldSliderTrackPainter',
        reason: 'fixture: the track fills with the bar painter',
      );
      final spy = _CanvasSpy();
      painter.paint(spy, size);
      return spy;
    }

    testWidgets('horizontal: the fill grows rightward from the left, and it '
        'is the ONLY mark of the value', (tester) async {
      final spy = await track(tester, Axis.horizontal, const Size(100, 20));
      // The track's shape, cut where the fill lies (Q10).
      expect(spy.cuts, [const Rect.fromLTWH(0, 0, 50, 20)]);
      expect(spy.shapes, hasLength(1));
      expect(spy.rects, isEmpty);
    });

    testWidgets('vertical: the fill grows upward from the bottom, and it is '
        'the ONLY mark of the value', (tester) async {
      final spy = await track(tester, Axis.vertical, const Size(20, 100));
      expect(spy.cuts, [const Rect.fromLTWH(0, 50, 20, 50)]);
      expect(spy.shapes, hasLength(1));
      expect(spy.rects, isEmpty);
    });
  });

  group('TimelineFrameAxisBox', () {
    const childKey = ValueKey('child');
    const boxKey = ValueKey('box');

    Future<Offset> childOffset(WidgetTester tester, Axis axis) async {
      final geometry = TimelineFrameGeometryHandle(
        const TimelineFrameGeometry(
          frameCellExtent: 10,
          frameStartIndex: 0,
          frameEndIndexExclusive: 20,
        ).windowed(originPx: 30, extentPx: 100),
      );
      addTearDown(geometry.dispose);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: TimelineFrameAxisBox(
              key: boxKey,
              geometry: geometry,
              crossAxisExtent: 24,
              axis: axis,
              child: const SizedBox(key: childKey),
            ),
          ),
        ),
      );
      return tester.getTopLeft(find.byKey(childKey)) -
          tester.getTopLeft(find.byKey(boxKey));
    }

    testWidgets('a windowed child sits at its origin ALONG the axis', (
      tester,
    ) async {
      expect(await childOffset(tester, Axis.horizontal), const Offset(30, 0));
      expect(await childOffset(tester, Axis.vertical), const Offset(0, 30));
    });
  });
}
