import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart';
import 'package:anicel/src/ui/timeline/timeline_block_look.dart'
    show timelineEmptyBlockGrey;
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineBlockCornerRadiusAt, timelineDrawingHeldColor;
import 'package:anicel/src/ui/timeline/timeline_cel_content_source.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_handle.dart'
    show blockEdgeGripCornerRadius, timelineBlockEdgeGripPlacement;
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart'
    show timelineFrameSpanRect;
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/grid_shapes_drawn.dart';
import '../../helpers/run_edge_fixtures.dart';
import 'timeline_cell_probe.dart' show isInbetweenMarkShape;
import 'timeline_frame_geometry_probe.dart';

/// 🚨I-44 (유저 2026-09-23 → 09-24): 「가로선이랑 세로선이 2개 중복해서있고 …
/// 블록에도 세로선 3번째중복인데 이거 하나로 못합치나? 그리드오버레이위에
/// 행바닥 뭐지?」 → 「합친다 — 그리드 한 장」.
///
/// The lines came from four places: the overlay under the rows (drawn on
/// every paint, seen nowhere — each row's opaque ground covered it), each row
/// redrawing its empty cells' lines and seams on that ground (D43-2), each
/// block drawing seams on its paper, and each fx band's own grid (F-7).
/// ⇒ ONE SHEET under the rows paints their grounds, every frame line and
/// every row seam; a row paints its paper and nothing else.
///
/// ⛔The fix D43-2 rejected stays rejected (`layer_timeline_grid_test`):
/// stretching the content to the viewport put a grid where no row is —
/// 「레이어가 없는곳에 그리드를 만들란게아니야」.
void main() {
  final scheme = buildAppTheme().colorScheme;
  final host = scheme.surfaceContainerHighest;

  TimelineGridSheetPainter sheet({
    List<TimelineGridRow> rows = const [],
    List<TimelineGridDash> dashes = const [],
    double cell = 24,
    Color? ground,
    bool noGround = false,
  }) => TimelineGridSheetPainter(
    frameCellExtent: cell,
    framesPerSecond: 24,
    colorScheme: scheme,
    ground: noGround ? null : (ground ?? host),
    rows: TimelineGridRows(rows, dashes: dashes),
  );

  // Colours are compared as the 32-bit pixels they land as: a `Paint`
  // round-trips its colour through float32, so a recomputed float64
  // expectation is never `==` even when the two print identically.
  bool same(Color a, Color b) => a.toARGB32() == b.toARGB32();

  ({Color color, double strokeWidth}) inkAt(int frame, {double cell = 24}) =>
      timelineFrameBoundaryLineInk(
        frameIndex: frame,
        frameCellExtent: cell,
        framesPerSecond: 24,
        colorScheme: scheme,
      )!;

  group('the sheet', () {
    test('a row on the host ground takes the law\'s line in the host\'s ink; '
        'a row on its own ground is painted and lined in THAT ground\'s', () {
      final lane = timelineLaneGround(host);
      final spy = _PaintSpy();
      sheet(
        rows: [(extent: 28, ground: host), (extent: 28, ground: lane)],
      ).paint(spy, const Size(120, 56));

      // Frame 1's boundary: once the whole height on the host, then again
      // across the lane row, each in the ink its ground asks for.
      final atOne = spy.lines.where((l) => l.from.dx == 24.5).toList();
      expect(atOne.map((l) => (l.from.dy, l.to.dy)), [(0, 56), (28, 56)]);
      expect(
        same(atOne[0].color, timelineGridLineInkOnGround(inkAt(1), host)),
        isTrue,
      );
      expect(
        same(atOne[1].color, timelineGridLineInkOnGround(inkAt(1), lane)),
        isTrue,
      );
      expect(
        atOne[1].color.toARGB32(),
        isNot(atOne[0].color.toARGB32()),
        reason: 'fixture premise: two grounds, two results — the RULE is '
            'what must match, and it is the one law function',
      );
      // The lane's ground is the sheet's to paint (it was the band's own
      // wash, F-7) — and the host rows get none: the panel paints that.
      expect(
        spy.fills.where((f) => same(f.color, lane)).map((f) => f.rect),
        [const Rect.fromLTRB(0, 28, 120, 56)],
      );
      expect(spy.fills.where((f) => same(f.color, host)), isEmpty);
    });

    test('🚨a ROOM — no row stands there — is ruled by nothing: no line '
        'crosses it and no seam closes it, as nothing is drawn past the last '
        'row (유저 12-14 「이런 빈공간은 안그리는게 지금까지 규칙」)', () {
      final spy = _PaintSpy();
      sheet(
        rows: [
          (extent: 28, ground: host),
          (extent: 100, ground: null),
          (extent: 28, ground: host),
        ],
      ).paint(spy, const Size(120, 156));
      final atOne = spy.lines.where((l) => l.from.dx == 24.5).toList();
      expect(
        atOne.map((l) => (l.from.dy, l.to.dy)),
        [(0, 28), (128, 156)],
        reason: 'the rows over and under it lined, the room not',
      );
      final seam = timelineGridRowSeamInk(scheme);
      expect(
        [
          for (final fill in spy.fills)
            if (same(fill.color, seam.color)) fill.rect.bottom,
        ],
        [28, 156],
        reason: 'the row over it closed, the room not',
      );
    });

    test('every row is ruled at its LAST pixel, flat, over the lines', () {
      final spy = _PaintSpy();
      sheet(
        rows: [
          (extent: 28, ground: host),
          (extent: 28, ground: host),
        ],
      ).paint(spy, const Size(120, 56));
      final seam = timelineGridRowSeamInk(scheme);
      final seams = spy.fills.where((f) => same(f.color, seam.color)).toList();
      // F-3: the rail's divider continued into the cells — never multiplied
      // onto a ground. At each row's last pixel, so the next row's first is
      // untouched — the pixel a row's paper stops short of.
      expect(seams.map((f) => f.rect), [
        const Rect.fromLTRB(0, 27, 120, 28),
        const Rect.fromLTRB(0, 55, 120, 56),
      ]);
      expect(
        spy.order.lastIndexWhere((op) => op == 'line'),
        lessThan(spy.order.indexWhere((op) => op == 'fill')),
        reason: 'the seam crosses the frame lines, as it did on the rows',
      );
    });

    test('no ground = the ARTWORK: raw ink, no row painted, no seam ruled', () {
      final spy = _PaintSpy();
      sheet(noGround: true).paint(spy, const Size(120, 28));
      expect(spy.fills, isEmpty);
      expect(
        spy.lines.firstWhere((l) => l.from.dx == 24.5).color.toARGB32(),
        inkAt(1).color.toARGB32(),
        reason: 'nothing to multiply against — the folded row\'s lines stay '
            'the law\'s own ink, source-over',
      );
    });

    test('the cadence thins lines at small zooms, and the beats stay', () {
      // 10% (2.4px): a base line and its ground need three frames there
      // (I-22), so frame 5 thins out while frame 6's beat stays.
      final spy = _PaintSpy();
      sheet(
        cell: 2.4,
        rows: [(extent: 28, ground: host)],
      ).paint(spy, const Size(40, 28));
      bool lined(int frame) => spy.lines.any(
        (l) =>
            (l.from.dx - timelineFrameBoundaryLinePosition(frame, 2.4)).abs() <
            1e-6,
      );
      expect(lined(5), isFalse);
      expect(lined(6), isTrue);
    });

    group('a row that strokes its own dash (F-347)', () {
      /// Frame [frame]'s line, as the stretches it is drawn in.
      List<(double, double)> spansAt(_PaintSpy spy, int frame) => [
        for (final l in spy.lines)
          if (l.from.dx == timelineFrameBoundaryLinePosition(frame, 24))
            (l.from.dy, l.to.dy),
      ];

      final threeRows = <TimelineGridRow>[
        (extent: 28, ground: host),
        (extent: 28, ground: host),
        (extent: 28, ground: host),
      ];

      test('leaves that boundary unruled across that row alone', () {
        final spy = _PaintSpy();
        sheet(
          rows: threeRows,
          dashes: [(frame: 1, from: 28, to: 56)],
        ).paint(spy, const Size(120, 84));
        expect(spansAt(spy, 1), [(0, 28), (56, 84)]);
        expect(
          spansAt(spy, 2),
          [(0, 84)],
          reason: 'the row\'s other boundaries stay the sheet\'s',
        );
      });

      test('rows side by side leave one gap, and a gap at the end leaves '
          'the start alone', () {
        final spy = _PaintSpy();
        sheet(
          rows: threeRows,
          dashes: [
            (frame: 1, from: 56, to: 84),
            (frame: 1, from: 28, to: 56),
          ],
        ).paint(spy, const Size(120, 84));
        expect(spansAt(spy, 1), [(0, 28)]);
      });

      test('a row on its own ground yields its own line AND the host\'s '
          'under it', () {
        final spy = _PaintSpy();
        sheet(
          rows: [
            (extent: 28, ground: host),
            (extent: 28, ground: timelineLaneGround(host)),
          ],
          dashes: [(frame: 1, from: 28, to: 56)],
        ).paint(spy, const Size(120, 56));
        expect(spansAt(spy, 1), [(0, 28)]);
      });

      test('a stretch the yield lies outside of keeps its line whole', () {
        final lane = timelineLaneGround(host);
        final after = _PaintSpy();
        sheet(
          rows: [
            (extent: 28, ground: lane),
            (extent: 28, ground: host),
            (extent: 28, ground: host),
          ],
          dashes: [(frame: 1, from: 56, to: 84)],
        ).paint(after, const Size(120, 84));
        expect(
          spansAt(after, 1),
          [(0, 56), (0, 28)],
          reason: 'the host\'s line stops at the dashed row, and the lane\'s '
              'before it is ruled to its own end',
        );

        final before = _PaintSpy();
        sheet(
          rows: [
            (extent: 28, ground: host),
            (extent: 28, ground: host),
            (extent: 28, ground: lane),
          ],
          dashes: [(frame: 1, from: 0, to: 28)],
        ).paint(before, const Size(120, 84));
        expect(spansAt(before, 1), [(28, 84), (56, 84)]);
      });

      test('every row dashing it rules nothing there', () {
        final spy = _PaintSpy();
        sheet(
          rows: threeRows,
          dashes: [
            for (final top in [0.0, 28.0, 56.0])
              (frame: 1, from: top, to: top + 28),
          ],
        ).paint(spy, const Size(120, 84));
        expect(spansAt(spy, 1), isEmpty);
        expect(spansAt(spy, 2), [(0, 84)]);
      });

      test('the dashes are part of the value — a sheet whose dashes moved '
          'repaints', () {
        TimelineGridRows at(int frame) => TimelineGridRows(
          threeRows,
          dashes: [(frame: frame, from: 0, to: 28)],
        );
        expect(at(1), at(1));
        expect(at(1).hashCode, at(1).hashCode);
        expect(at(1), isNot(at(2)));
        expect(
          sheet(
            rows: threeRows,
            dashes: [(frame: 1, from: 0, to: 28)],
          ).shouldRepaint(sheet(rows: threeRows)),
          isTrue,
        );
      });
    });
  });

  group('the rows', () {
    TimelineCellExposureState stateFor(Layer layer, int frameIndex) {
      if (layer.timeline[frameIndex]?.isDrawing ?? false) {
        return TimelineCellExposureState.drawingStart;
      }
      if (coveringDrawingBlockAt(layer.timeline, frameIndex) != null) {
        return TimelineCellExposureState.held;
      }
      return TimelineCellExposureState.uncovered;
    }

    /// A block over 10..13 and empty everywhere else.
    final layer = Layer(
      id: const LayerId('draw'),
      name: 'A',
      frames: [Frame(id: const FrameId('f1'), duration: 1)],
      timeline: {
        10: const TimelineExposure.drawing(FrameId('f1'), length: 4),
      },
    );

    TimelineRowCellsPainter painterFor({
      Color? paperGround,
      bool celHasContent = true,
      bool blockFrameLines = false,
    }) => TimelineRowCellsPainter(
      layer: layer,
      geometry: testFrameGeometry(
        frameCellExtent: 24,
        frameEndIndexExclusive: 40,
      ),
      crossAxisExtent: 28,
      exposureStateForLayer: stateFor,
      colorScheme: scheme,
      baseTextStyle: const TextStyle(fontSize: 11),
      celContent: TimelineCelContentSource(
        hasContent: (_, _) => celHasContent,
        cannotRead: (_, _) => false,
        revision: CelContentRevision.everyRow(ValueNotifier<int>(0)),
      ),
      paperGround: paperGround,
      blockFrameLines: blockFrameLines,
      framesPerSecond: 24,
    );

    // 🗣️유저 2026-09-24: the lines on a block are a switch, on by default.
    // OFF is I-44's row exactly — paper and nothing else; ON puts the
    // sheet's own lines on that paper, and still no ground and no seam.
    test('switched off, a row fills its PAPER and nothing else — one box per '
        'block, no line, no ground', () {
      final painter = painterFor(paperGround: host);
      final spy = _PaintSpy();
      painter.paint(spy, const Size(960, 28));
      expect(spy.lines, isEmpty, reason: 'a hold\'s line aside, no line');
      expect(
        spy.fills.map((f) => f.rect).toList(),
        [painter.paperRectFor(10).expandToInclude(painter.paperRectFor(13))],
        reason: 'an empty cell paints nothing (UI-R21 #2) — its ground is '
            'the sheet\'s — and a block paints its paper as ONE box, not a '
            'box per cell',
      );
    });

    test('switched on, the block carries the sheet\'s own lines on its '
        'paper — at its inner boundaries, and no ground, no seam', () {
      final painter = painterFor(paperGround: host, blockFrameLines: true);
      final spy = _PaintSpy();
      painter.paint(spy, const Size(960, 28));
      final paper = painter.resolvedCellStyleFor(11).background;
      expect(
        spy.fills.first.rect,
        painter.paperRectFor(10).expandToInclude(painter.paperRectFor(13)),
      );
      // The canvas keeps a paint's colour in 8 bits a channel.
      ({Rect rect, int argb}) lawLineAt(int frame) {
        final line = timelineBlockFrameLine(
          axis: Axis.horizontal,
          frameIndex: frame,
          boundary: painter.cellRectFor(frame).left,
          across: (from: 0, to: timelineRowPaperExtent(28)),
          frameCellExtent: 24,
          framesPerSecond: 24,
          colorScheme: scheme,
          paper: paper,
        )!;
        return (rect: line.rect, argb: line.color.toARGB32());
      }

      expect(
        [
          for (final fill in spy.fills.skip(1))
            (rect: fill.rect, argb: fill.color.toARGB32()),
        ],
        [for (var frame = 11; frame < 14; frame += 1) lawLineAt(frame)],
        reason: 'the line the sheet rules at each inner boundary, inked '
            'onto the paper — 12 a beat, the rest base lines',
      );
      expect(spy.lines, isEmpty, reason: 'no stroke of a grid of its own');
    });

    test('the paper stops a seam short of the row\'s trailing edge', () {
      final painter = painterFor(paperGround: host);
      final cell = painter.cellRectFor(11);
      final paper = painter.paperRectFor(11);
      expect(paper.top, cell.top);
      expect(paper.left, cell.left);
      expect(paper.width, cell.width);
      expect(
        paper.bottom,
        cell.bottom - timelineGridRowSeamStroke,
        reason: '「세로선 지움(가로선 남김)」 — the seam is under the row now, '
            'so paper over the last pixel would hide the one line kept',
      );
    });

    // The corner is measured on the PAPER too, and the edge triangle reads
    // it back off its own box — so the two agree on every row height. On a
    // full-height row the cap (6) hides the difference; a squeezed row
    // (the folded one) is where a corner measured on the row would part
    // from its paper.
    test('the paper\'s corner is measured on the paper, and the triangle '
        'reads back the same corner', () {
      const row = 10.0;
      final squeezed = TimelineRowCellsPainter(
        layer: layer,
        geometry: testFrameGeometry(
          frameCellExtent: 24,
          frameEndIndexExclusive: 40,
        ),
        crossAxisExtent: row,
        exposureStateForLayer: stateFor,
        colorScheme: scheme,
        baseTextStyle: const TextStyle(fontSize: 11),
        paperGround: host,
      );
      final paper = timelineRowPaperExtent(row);
      final corner = timelineBlockCornerRadiusAt(
        cellExtent: 24,
        crossExtent: paper,
      );
      expect(
        corner,
        isNot(timelineBlockCornerRadiusAt(cellExtent: 24, crossExtent: row)),
        reason: 'fixture premise: the squeeze reaches below the cap',
      );
      expect(squeezed.resolvedCellStyleFor(10).radius!.topLeft, corner);
      final box = timelineFrameSpanRect(
        timelineBlockEdgeGripPlacement(
          edge: TimelineBlockEdge.start,
          block: (startIndex: 10, endIndexExclusive: 14),
          crossAxisExtent: paper,
        ),
        const TimelineFrameGeometry(
          frameCellExtent: 24,
          frameStartIndex: 0,
          frameEndIndexExclusive: 40,
        ),
        crossAxisExtent: row,
        axis: Axis.horizontal,
      );
      expect(
        blockEdgeGripCornerRadius(
          box,
          axis: Axis.horizontal,
          frameCellExtent: 24,
        ),
        corner.x,
      );
    });

    /// 🚨F-3 (유저 2026-08-24): 「프레임 그리드가 아예 안 그려지는 레이어가
    /// 있다(확인된 것 = 이미지 레이어)」 — the row's own line skipped ghost
    /// cells, and an IMAGE row is one real cell plus hold ghosts to the cut
    /// end (D22). A ghost carries no block CHROME; it does not stand on
    /// different frames. ⇒ It paints no paper, so the sheet's lines run
    /// through it like through any empty cell.
    test('a hold GHOST paints no paper — the sheet rules it like empty '
        'space', () {
      final ghosted = TimelineRowCellsPainter(
        layer: Layer(
          id: const LayerId('image'),
          name: 'I',
          frames: [
            Frame(id: const FrameId('f1'), duration: 1),
          ],
          timeline: {
            0: const TimelineExposure.drawing(FrameId('f1'), length: 4),
            6: const TimelineExposure.drawing(
              FrameId('f1'),
              length: 4,
              ghostOf: endHoldGhost,
            ),
          },
        ),
        geometry: testFrameGeometry(
          frameCellExtent: 24,
          frameEndIndexExclusive: 40,
        ),
        crossAxisExtent: 28,
        exposureStateForLayer: stateFor,
        colorScheme: scheme,
        baseTextStyle: const TextStyle(fontSize: 11),
        paperGround: host,
      );
      final spy = _PaintSpy();
      ghosted.paint(spy, const Size(960, 28));
      expect(
        spy.fills.map((f) => f.rect).toList(),
        [ghosted.paperRectFor(0).expandToInclude(ghosted.paperRectFor(3))],
        reason: 'the real block\'s paper, and nothing under the ghosts',
      );
    });

    test('an UNWORKED block is laid in the host\'s own colour, so the sheet '
        'cannot show through it', () {
      final onHost = painterFor(paperGround: host, celHasContent: false);
      expect(
        onHost.resolvedCellStyleFor(11).background,
        host,
        reason:
            'I-129: 「투명말고 뒤의 바탕색으로 칠함」 — ↩️R26 #44 blended a '
            'paler paper onto it',
      );
      expect(onHost.resolvedCellStyleFor(11).background.a, 1.0);

      // Over the ARTWORK there is no colour to lay: the block is its
      // outline alone, and the lines show through it there (the cost the
      // user took with I-44).
      final overArt = painterFor(celHasContent: false);
      expect(
        overArt.resolvedCellStyleFor(11).background,
        Colors.transparent,
      );
      expect(overArt.resolvedCellStyleFor(11).border, timelineEmptyBlockGrey);
    });
  });

  _grid43Round();
}

/// 🚨D43-2 재개 b (유저 2026-08-22) — **ONE GRID LAW, AND IT RESOLVES ITS
/// GROUND FIRST.**
///
/// > 「왜 아직 **블록이 회색일때 그리드선이 흰색**인거지? 안보일까봐 같은
/// > 이유라면 **코마텍스트도 흰색으로 했을 상황**일텐데」
///
/// An UNWORKED block is 43%-alpha paper, and the multiply was handed that
/// translucent colour as if it were opaque — `lerp` climbs the ALPHA too,
/// so the line came out MORE opaque than its surroundings and read white.
/// A line crosses a block only where the user's switch shows it (I-44 took
/// them off, 유저 2026-09-24 made them a switch), but every ground a line is
/// drawn on still goes through [timelineGridGroundOver] first — the lane
/// wash is exactly such a translucent colour.
void _grid43Round() {
  final scheme = buildAppTheme().colorScheme;
  double lum(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

  test('a TRANSLUCENT ground is composited before the multiply — the line is '
      'darker than what the eye actually sees there', () {
    final row = scheme.surface;
    final unworked = timelineDrawingHeldColor.withValues(alpha: 0.43);
    final seen = Color.alphaBlend(unworked, row);
    final ink = timelineGridBaseLineInk(scheme);

    final resolved = timelineGridLineInkOnGround(ink, seen);
    final onScreen = Color.alphaBlend(resolved, row);
    expect(
      lum(onScreen),
      lessThan(lum(seen)),
      reason:
          '⛔the pre-fix path multiplied against the 43% colour and came '
          'out LIGHTER than its ground (measured: 0.471 vs 0.461) — that is '
          'the white line on the grey block',
    );

    // And the un-composited form is the bug, kept here so the difference is
    // a fact in the file rather than a claim in a commit message.
    final naive = timelineGridLineInkOnGround(ink, unworked);
    expect(
      lum(Color.alphaBlend(naive, row)),
      greaterThan(lum(seen)),
      reason:
          'fixture premise: multiplying the translucent colour really '
          'does produce a lighter line',
    );
  });
}

/// Every line and every filled box a painter asks for, with its colour and
/// in the order asked — a mark aside ([isInbetweenMarkShape]) — the boxes a
/// row draws through the grid's raster after those of the canvas
/// ([listenToGridShapes]); [order] is the canvas's alone.
class _PaintSpy implements Canvas {
  _PaintSpy() : _drawn = listenToGridShapes();

  final GridShapesDrawn _drawn;
  final lines = <({Offset from, Offset to, Color color})>[];
  final _fills = <({Rect rect, Color color})>[];
  final order = <String>[];

  List<({Rect rect, Color color})> get fills => [
    ..._fills,
    for (final shape in _drawn.fills) (rect: shape.rect, color: shape.color),
  ];

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) {
    lines.add((from: p1, to: p2, color: paint.color));
    order.add('line');
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    _fills.add((rect: rect, color: paint.color));
    order.add('fill');
  }

  @override
  void drawRRect(RRect rrect, Paint paint) {
    if (isInbetweenMarkShape(rrect)) {
      return;
    }
    _fills.add((rect: rrect.outerRect, color: paint.color));
    order.add('fill');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
