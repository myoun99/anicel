import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_marker.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart' show rederiveRunBehaviors;
import 'package:anicel/src/ui/layout/device_grid.dart';
import 'package:anicel/src/ui/panel_picture_paint.dart'
    show panelBandHeight, panelPartingWidth, panelStripBandOf;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show partAcross, partAlong, sizeAlong;
import 'package:anicel/src/ui/timeline/block_hover_region.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart'
    show timelineRowPaperExtent;
import 'package:anicel/src/ui/timeline/timeline_block_markers.dart'
    show BlockMarkerRibbonPainter;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineBigRowRows;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show storyboardCutBlockBackgroundColor;
import 'package:anicel/src/ui/timeline/timeline_frame_cells_row.dart';
import 'package:anicel/src/ui/timeline/timeline_row_block_pictures.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_exposure_comma_drag_policy.dart'
    show TimelineCommaDragCallbacks;
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart'
    show TimelineRowEditChromeLayer, TimelineRowGripTarget;

import '../../helpers/exposure_of.dart';
import '../../helpers/run_edge_fixtures.dart' show holdMark;
import 'timeline_frame_geometry_probe.dart';

/// 🗣️I-187 (유저 2026-12-02) 걸음 3 — 「블록 그림(컷 블록과 같은 코드)」: a
/// big drawing row's frame blocks in thumbnail mode — Q4 「컷 블록과 완벽히
/// 같은 상태」, 「프레임은 왼쪽에 딱붙게」, Q11 E1 「캔버스 크기
/// 체크무늬(TVP 처럼)」. Each block's strip is a plate with the cel the
/// block shows held to its left, standing in from the block's ends by the
/// cut block's parting; the bands are the block's paper, under it.
///
/// 🗣️I-187-Q13 (M1 「위 띠에 쓴다」 · 유지선 없음): 「마크는 이름이랑 위치
/// 통일인건 알고있을거임. 물을것도없이 이름이랑 위치같음」 — its names and
/// marks in the band above the strip, no hold line. 🗣️I-187-Q14 (X1 「X시트도
/// 썸네일 모드」): down an X-sheet's big column by the same code.
void main() {
  const cell = 24.0;
  const row = 84.0;
  // The cut block's plate, by its one colour law (F-667).
  const scheme = ColorScheme.dark();
  final plate = storyboardCutBlockBackgroundColor(scheme, hovered: false);
  final hoveredPlate = storyboardCutBlockBackgroundColor(
    scheme,
    hovered: true,
  );
  final noHover = ValueNotifier<int?>(null);
  tearDownAll(noHover.dispose);
  const red = Color(0xFFFF0000);

  /// f1 over [0, 3), f2 over [3, 5), a gap over [5, 8), f3 over [8, 12).
  final layer = Layer(
    id: const LayerId('a'),
    name: 'A',
    kind: LayerKind.animation,
    frames: [
      for (final id in ['f1', 'f2', 'f3'])
        Frame(id: FrameId(id), duration: 1),
    ],
    timeline: const {
      0: TimelineExposure.drawing(FrameId('f1'), length: 3),
      3: TimelineExposure.drawing(FrameId('f2'), length: 2),
      8: TimelineExposure.drawing(FrameId('f3'), length: 4),
    },
  );

  Future<ui.Image> solidImage(int width, int height, Color color) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = color,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  /// A row of 16:9 cels: f1's picture in hand, f2 with no pixels, f3's
  /// still to come — noting each frame asked, and at what height.
  ({RowPictures pictures, List<(int, double)> asked}) cels(ui.Image f1) {
    final asked = <(int, double)>[];
    return (
      pictures: (
        standsAt: (_) => 0,
        at: (_, frame, {required shownHeight}) {
          asked.add((frame, shownHeight));
          return switch (frame) {
            0 => (canvas: const ui.Size(16, 9), image: f1, drawn: true),
            3 => (canvas: const ui.Size(16, 9), image: null, drawn: false),
            _ => (canvas: const ui.Size(16, 9), image: null, drawn: true),
          };
        },
        noticesFor: (_) => const _Silent(),
        cursor: const _Silent(),
      ),
      asked: asked,
    );
  }

  group('what a big row\'s blocks show', () {
    final boundary = GlobalKey();

    Future<ui.Image> shot(WidgetTester tester) async {
      return (await tester.runAsync(
        () =>
            (boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(),
      ))!;
    }

    Future<ui.Image> painted(
      WidgetTester tester,
      RowPictures pictures, {
      Layer? of,
      double devicePixelRatio = 1,
      Axis axis = Axis.horizontal,
      ValueListenable<int?>? hovered,
    }) async {
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox.fromSize(
              size: sizeAlong(axis, along: 16 * cell, across: row),
              child: CustomPaint(
                painter: TimelineRowBlockPicturesPainter(
                  layer: of ?? layer,
                  geometry: testFrameGeometry(
                    frameCellExtent: cell,
                    frameEndIndexExclusive: 16,
                  ),
                  crossAxisExtent: row,
                  axis: axis,
                  pictures: pictures,
                  colorScheme: scheme,
                  hovered: hovered ?? noHover,
                  devicePixelRatio: devicePixelRatio,
                ),
              ),
            ),
          ),
        ),
      );
      return shot(tester);
    }

    Future<Color> pixel(
      WidgetTester tester,
      ui.Image image,
      double x,
      double y,
    ) async {
      final bytes = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      final at = (y.toInt() * image.width + x.toInt()) * 4;
      return Color.fromARGB(
        bytes.getUint8(at + 3),
        bytes.getUint8(at),
        bytes.getUint8(at + 1),
        bytes.getUint8(at + 2),
      );
    }

    // On the grid of 1 — at 2, where one test paints, it is the same.
    final strip = panelStripBandOf(
      timelineRowPaperExtent(row),
      grid: const DeviceGrid(1),
    );
    final stripTop = strip.top;
    final stripBottom = strip.top + strip.height;
    const nothing = Color(0x00000000);

    testWidgets('🚨each block asks for the cel at the frame it starts on, '
        'as many device pixels tall as its strip', (tester) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final (:pictures, :asked) = cels(f1);
      await painted(tester, pictures, devicePixelRatio: 2);
      expect(asked.map((ask) => ask.$1).toSet(), {0, 3, 8});
      expect(asked.map((ask) => ask.$2).toSet(), {strip.height * 2});
    });

    test('a paint asks for the blocks its window reaches, and none past it',
        () {
      final long = Layer(
        id: const LayerId('long'),
        name: 'long',
        kind: LayerKind.animation,
        frames: [Frame(id: const FrameId('f'), duration: 1)],
        timeline: {
          for (var block = 0; block < 300; block += 1)
            block * 4: const TimelineExposure.drawing(FrameId('f'), length: 4),
        },
      );
      final geometry = testFrameGeometry(
        viewExtentPx: 480,
        frameCellExtent: cell,
        frameEndIndexExclusive: 1200,
      );
      final window = ValueNotifier<int>(0);
      addTearDown(window.dispose);
      final asked = <int>[];
      final painter = TimelineRowBlockPicturesPainter(
        layer: long,
        geometry: geometry,
        crossAxisExtent: row,
        axis: Axis.horizontal,
        pictures: (
          standsAt: (_) => 0,
          at: (_, frame, {required shownHeight}) {
            asked.add(frame);
            return null;
          },
          noticesFor: (_) => const _Silent(),
          cursor: const _Silent(),
        ),
        colorScheme: scheme,
        hovered: noHover,
        devicePixelRatio: 1,
        windowBucket: window,
      );
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), const Size(1200 * cell, row));
      recorder.endRecording().dispose();
      final reach = geometry.value.rowDrawnFrames(window);
      expect(asked, isNotEmpty, reason: '⛔전제: the window holds blocks');
      expect(asked.where((frame) => frame >= reach.endIndexExclusive), isEmpty);
      expect(asked.length, lessThan(300));
    });

    testWidgets('a notice of its row paints its blocks again, with what the '
        'pictures say then', (tester) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final notice = ValueNotifier(0);
      addTearDown(notice.dispose);
      var landed = false;
      final image = await painted(tester, (
        standsAt: (_) => 0,
        at: (_, _, {required shownHeight}) =>
            (canvas: const ui.Size(16, 9), image: f1, drawn: landed),
        noticesFor: (_) => notice,
        cursor: const _Silent(),
      ));
      const at = Offset(panelPartingWidth + 1, 0);
      expect(
        await pixel(tester, image, at.dx, stripTop + 1),
        isNot(red),
        reason: '⛔전제: no pixels yet',
      );

      landed = true;
      notice.value += 1;
      await tester.pump();
      expect(await pixel(tester, await shot(tester), at.dx, stripTop + 1), red);
    });

    test('turned the other way, it paints again', () {
      final RowPictures quiet = (
        standsAt: (_) => 0,
        at: (_, _, {required shownHeight}) => null,
        noticesFor: (_) => const _Silent(),
        cursor: const _Silent(),
      );
      TimelineRowBlockPicturesPainter turned(Axis axis) =>
          TimelineRowBlockPicturesPainter(
            layer: layer,
            geometry: testFrameGeometry(
              frameCellExtent: cell,
              frameEndIndexExclusive: 16,
            ),
            crossAxisExtent: row,
            axis: axis,
            pictures: quiet,
            colorScheme: scheme,
            hovered: noHover,
            devicePixelRatio: 1,
          );
      expect(
        turned(Axis.horizontal).shouldRepaint(turned(Axis.horizontal)),
        isFalse,
        reason: '⛔전제: the same painter paints nothing again',
      );
      expect(
        turned(Axis.vertical).shouldRepaint(turned(Axis.horizontal)),
        isTrue,
      );
    });

    testWidgets('handed another layer, it paints that layer\'s blocks', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final (:pictures, :asked) = cels(f1);
      await painted(tester, pictures);
      asked.clear();
      await painted(
        tester,
        pictures,
        of: Layer(
          id: const LayerId('b'),
          name: 'B',
          kind: LayerKind.animation,
          frames: [
            Frame(id: const FrameId('g'), duration: 1),
          ],
          timeline: const {
            5: TimelineExposure.drawing(FrameId('g'), length: 2),
          },
        ),
      );
      expect(asked.map((ask) => ask.$1).toSet(), {5});
    });

    testWidgets('🚨its cel on the plate, held to the block\'s left past the '
        'parting; the bands, the partings and the gaps are the paper\'s', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final image = await painted(tester, cels(f1).pictures);
      const left = panelPartingWidth;
      // f1's slot is 70 wide: its 16:9 canvas stands as tall as the strip
      // and runs past the slot's end, which crops it (F-639).
      expect(await pixel(tester, image, left + 1, stripTop + 1), red);
      expect(await pixel(tester, image, 3 * cell - 2, stripTop + 1), red);
      expect(
        await pixel(tester, image, left + 1, stripBottom - 2),
        red,
        reason: '「세로길이 유지한채로 가로만 잘리도록」 — not made smaller',
      );
      expect(await pixel(tester, image, 3 * cell - 2, stripBottom - 2), red);
      expect(
        await pixel(tester, image, 0, stripTop + 1),
        nothing,
        reason: 'the parting at the block\'s start',
      );
      expect(
        await pixel(tester, image, 3 * cell - 1, stripTop + 1),
        nothing,
        reason: 'the parting at its end',
      );
      expect(
        await pixel(tester, image, left + 1, stripTop - 2),
        nothing,
        reason: 'the top band',
      );
      expect(
        await pixel(tester, image, left + 1, stripBottom + 2),
        nothing,
        reason: 'the bottom band',
      );
      expect(
        await pixel(tester, image, 6 * cell, row / 2),
        nothing,
        reason: 'a gap is no block',
      );
    });

    testWidgets('a cel with no pixels shows its canvas\'s checker on the '
        'plate; one still to come, the checker too', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final image = await painted(tester, cels(f1).pictures);
      final empty = await pixel(tester, image, 3 * cell + 3, stripTop + 1);
      expect(empty.a, 1.0, reason: 'the checker is opaque');
      expect(empty, isNot(anyOf(plate, red)));
      final low = await pixel(tester, image, 3 * cell + 3, stripBottom - 2);
      expect(low.a, 1.0);
      expect(
        low,
        isNot(anyOf(plate, red)),
        reason: 'its canvas as tall as the strip, cropped at the block\'s '
            'end — not 46 × 26 of it (F-639)',
      );
      final waiting = await pixel(tester, image, 8 * cell + 3, stripTop + 1);
      expect(waiting.a, 1.0);
      expect(
        waiting,
        isNot(anyOf(plate, red, AppColors.washUp)),
        reason: '「회색? … 안생기도록」 — the checker as before it was '
            'drawn, not the wash (F-639)',
      );
    });

    testWidgets('🚨the block the pointer is over wears a hovered cut '
        'block\'s plate, and every other block the resting one (F-667)', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final hovered = ValueNotifier<int?>(null);
      addTearDown(hovered.dispose);
      // Down a column, where the plate shows past a 16:9 picture — as
      // the device pixel holds it.
      Future<int> underF1() async => (await pixel(
        tester,
        await shot(tester),
        stripTop + 1,
        3 * cell - 4,
      )).toARGB32();
      await painted(
        tester,
        cels(f1).pictures,
        axis: Axis.vertical,
        hovered: hovered,
      );
      expect(await underF1(), plate.toARGB32());

      hovered.value = 0;
      await tester.pump();
      expect(
        hoveredPlate.toARGB32(),
        isNot(plate.toARGB32()),
        reason: 'premise: two plates',
      );
      expect(await underF1(), hoveredPlate.toARGB32());

      hovered.value = 8;
      await tester.pump();
      expect(
        await underF1(),
        plate.toARGB32(),
        reason: 'another block is hovered',
      );
    });

    testWidgets('🚨down an x-sheet column, the same: its cel held to the '
        'block\'s top past the parting, the bands to its two sides', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final image = await painted(
        tester,
        cels(f1).pictures,
        axis: Axis.vertical,
      );
      const top = panelPartingWidth;
      // f1's slot is 70 tall and as wide as the strip: its 16:9 canvas
      // fills it across, held to the top, and the plate shows under it.
      expect(await pixel(tester, image, stripTop + 1, top + 1), red);
      expect(await pixel(tester, image, stripBottom - 2, top + 1), red);
      expect(
        await pixel(tester, image, stripTop + 1, 3 * cell - 4),
        plate,
        reason: 'the plate, under the picture held to the top',
      );
      expect(
        await pixel(tester, image, stripTop + 1, 0),
        nothing,
        reason: 'the parting at the block\'s start',
      );
      expect(
        await pixel(tester, image, stripTop + 1, 3 * cell - 1),
        nothing,
        reason: 'the parting at its end',
      );
      expect(
        await pixel(tester, image, stripTop - 2, top + 1),
        nothing,
        reason: 'the band before the strip',
      );
      expect(
        await pixel(tester, image, stripBottom + 2, top + 1),
        nothing,
        reason: 'the band after it',
      );
    });

    testWidgets('down an x-sheet column, a block too short for its cel '
        'keeps the column\'s width and crops its length (F-639, turned)', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final image = await painted(
        tester,
        cels(f1).pictures,
        of: Layer(
          id: const LayerId('one'),
          name: 'one',
          kind: LayerKind.animation,
          frames: [
            Frame(id: const FrameId('f1'), duration: 1),
          ],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('f1'), length: 1),
          },
        ),
        axis: Axis.vertical,
      );
      const top = panelPartingWidth;
      // The slot is 22 long; the 16:9 canvas as wide as the strip runs 32.
      expect(await pixel(tester, image, stripTop + 1, top + 1), red);
      expect(await pixel(tester, image, stripBottom - 2, top + 1), red);
      expect(
        await pixel(tester, image, stripBottom - 2, cell - 1),
        nothing,
        reason: 'cropped at the block\'s end',
      );
    });

    testWidgets('down an x-sheet column, a standing canvas too keeps the '
        'column\'s width and crops its length', (tester) async {
      final tall = (await tester.runAsync(() => solidImage(9, 16, red)))!;
      addTearDown(tall.dispose);
      final image = await painted(
        tester,
        (
          standsAt: (_) => 0,
          at: (_, _, {required shownHeight}) =>
              (canvas: const ui.Size(9, 16), image: tall, drawn: true),
          noticesFor: (_) => const _Silent(),
          cursor: const _Silent(),
        ),
        of: Layer(
          id: const LayerId('two'),
          name: 'two',
          kind: LayerKind.animation,
          frames: [
            Frame(id: const FrameId('f1'), duration: 1),
          ],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('f1'), length: 2),
          },
        ),
        axis: Axis.vertical,
      );
      const top = panelPartingWidth;
      // The slot is 46 long; the 9:16 canvas as wide as the strip runs 101.
      expect(await pixel(tester, image, stripBottom - 2, top + 1), red);
      expect(await pixel(tester, image, stripBottom - 2, 2 * cell - 2), red);
      expect(
        await pixel(tester, image, stripBottom - 2, 2 * cell - 1),
        nothing,
        reason: 'cropped at the block\'s end',
      );
    });
  });

  group('where a big row writes (I-187-Q13 M1)', () {
    const style = TextStyle(fontSize: 11);
    final paper = timelineRowPaperExtent(row);
    final band = panelStripBandOf(paper, grid: const DeviceGrid(1)).top;

    TimelineRowCellsPainter cellsOf(
      Layer of, {
      required bool blockPictures,
      Axis axis = Axis.horizontal,
    }) => TimelineRowCellsPainter(
      layer: of,
      geometry: testFrameGeometry(
        frameCellExtent: cell,
        frameEndIndexExclusive: 16,
      ),
      crossAxisExtent: row,
      exposureStateForLayer: exposureOf,
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: style,
      axis: axis,
      blockPictures: blockPictures,
    );

    for (final axis in Axis.values) {
      test('🚨${axis.name}: where its blocks show their pictures, a row '
          'writes in the band before the strip — a name and a mark alike, '
          'each where it stands along; elsewhere on its paper', () {
        final above = cellsOf(layer, blockPictures: true, axis: axis);
        final onPaper = cellsOf(layer, blockPictures: false, axis: axis);
        expect(above.writingAcross, (from: 0.0, to: band));
        expect(onPaper.writingAcross, (from: 0.0, to: paper));

        final mark = above.inbetweenMarkLayoutFor(4).center;
        final markOnPaper = onPaper.inbetweenMarkLayoutFor(4).center;
        expect(partAcross(axis, mark), band / 2);
        expect(partAcross(axis, markOnPaper), paper / 2);
        expect(partAlong(axis, mark), partAlong(axis, markOnPaper));

        final name = above.cellWordSetFor(0, '1', style).origin;
        final nameOnPaper = onPaper.cellWordSetFor(0, '1', style).origin;
        expect(partAcross(axis, name), lessThan(band / 2));
        expect(partAcross(axis, nameOnPaper), greaterThan(band));
        expect(partAlong(axis, name), partAlong(axis, nameOnPaper));
      });
    }

    // F-639 ④ (12-03): the band ends on the device row its pictures begin on
    // ([panelStripBandOf] on the grid), and the words end there with it.
    for (final ratio in [1.25, 1.5, 1.75]) {
      test('at $ratio it writes down to the device row its pictures begin '
          'on', () {
        final to = TimelineRowCellsPainter(
          layer: layer,
          geometry: testFrameGeometry(
            frameCellExtent: cell,
            frameEndIndexExclusive: 16,
          ),
          crossAxisExtent: row,
          exposureStateForLayer: exposureOf,
          colorScheme: const ColorScheme.dark(),
          baseTextStyle: style,
          blockPictures: true,
          devicePixelRatio: ratio,
        ).writingAcross.to;
        expect(to * ratio, closeTo((to * ratio).roundToDouble(), 1e-9));
        expect(to, panelStripBandOf(paper, grid: DeviceGrid(ratio)).top);
      });
    }

    test('🚨and draws no hold line there (「유지선 없음」)', () {
      final held = rederiveRunBehaviors(
        Layer(
          id: const LayerId('held'),
          name: 'H',
          kind: LayerKind.animation,
          frames: [
            Frame(id: const FrameId('f1'), duration: 1),
          ],
          timeline: const {
            2: TimelineExposure.drawing(
              FrameId('f1'),
              length: 3,
              endEdge: holdMark,
            ),
          },
        ),
        drawnFrameCount: 12,
      );
      expect(
        cellsOf(held, blockPictures: false).holdLinesIn(0, 12),
        isNotEmpty,
        reason: '⛔전제: the row holds',
      );
      expect(cellsOf(held, blockPictures: true).holdLinesIn(0, 12), isEmpty);
    });
  });

  group('a big row\'s cells row', () {
    Widget host({
      required RowPictures? pictures,
      required ValueChanged<int> onSelectFrame,
      Axis axis = Axis.horizontal,
      TimelineCommaDragCallbacks? commaDrag,
      Layer? shows,
      double across = row,
    }) => MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: sizeAlong(axis, along: 16 * cell, across: across),
            child: TimelineFrameCellsRow(
              axis: axis,
              layer: shows ?? layer,
              drawnFrameCount: 16,
              geometry: testFrameGeometry(
                frameCellExtent: cell,
                frameEndIndexExclusive: 16,
              ),
              crossAxisExtent: across,
              exposureStateForLayer: exposureOf,
              onSelectLayer: (_) {},
              onSelectFrame: onSelectFrame,
              pictures: pictures,
              commaDrag: commaDrag,
            ),
          ),
        ),
      ),
    );

    Finder blockPictures() => find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter is TimelineRowBlockPicturesPainter,
    );

    TimelineRowCellsPainter cells(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<TimelineRowCellsPainter>()
        .single;

    testWidgets('🚨a row handed pictures lays its blocks\' over its cells, of '
        'the layer it shows; a row handed none lays none', (tester) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final (:pictures, asked: _) = cels(f1);
      await tester.pumpWidget(host(pictures: pictures, onSelectFrame: (_) {}));
      expect(blockPictures(), findsOneWidget);
      final painter =
          tester.widget<CustomPaint>(blockPictures()).painter!
              as TimelineRowBlockPicturesPainter;
      expect(painter.layer.id, layer.id);
      expect(painter.pictures, pictures);
      expect(cells(tester).blockPictures, isTrue, reason: 'it writes above');

      await tester.pumpWidget(host(pictures: null, onSelectFrame: (_) {}));
      expect(blockPictures(), findsNothing);
      expect(cells(tester).blockPictures, isFalse);
    });

    testWidgets('🚨an x-sheet column lays its blocks\' too, by the same '
        'painter turned down it, and writes above them (I-187-Q14 X1)', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final (:pictures, asked: _) = cels(f1);
      await tester.pumpWidget(
        host(pictures: pictures, onSelectFrame: (_) {}, axis: Axis.vertical),
      );
      expect(blockPictures(), findsOneWidget);
      final painter =
          tester.widget<CustomPaint>(blockPictures()).painter!
              as TimelineRowBlockPicturesPainter;
      expect(painter.axis, Axis.vertical);
      expect(painter.pictures, pictures);
      expect(cells(tester).blockPictures, isTrue);
    });

    testWidgets('🚨the pointer over a block hovers its plate, the cut '
        'block\'s way — and a row handed no pictures follows nothing '
        '(F-667)', (tester) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      await tester.pumpWidget(
        host(pictures: cels(f1).pictures, onSelectFrame: (_) {}),
      );
      final hovered =
          (tester.widget<CustomPaint>(blockPictures()).painter!
                  as TimelineRowBlockPicturesPainter)
              .hovered;
      final rowRect = tester.getRect(find.byType(TimelineFrameCellsRow));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: rowRect.bottomRight + const Offset(9, 9));
      await mouse.moveTo(rowRect.topLeft + const Offset(cell * 9.5, row / 2));
      await tester.pump();
      expect(hovered.value, 8, reason: 'f3\'s block, from frame 8');
      await mouse.moveTo(rowRect.topLeft + const Offset(cell * 4.5, 4));
      await tester.pump();
      expect(hovered.value, 3, reason: 'over its band too, as a cut\'s');
      await mouse.moveTo(rowRect.topLeft + const Offset(cell * 6.5, row / 2));
      await tester.pump();
      expect(hovered.value, isNull, reason: 'a gap is no block');
      await mouse.moveTo(rowRect.topLeft + const Offset(cell * 1.5, row / 2));
      await tester.pump();
      expect(hovered.value, 0);
      await mouse.moveTo(rowRect.bottomRight + const Offset(9, 9));
      await tester.pump();
      expect(hovered.value, isNull, reason: 'gone off the row');

      await tester.pumpWidget(host(pictures: null, onSelectFrame: (_) {}));
      final region = tester.widget<BlockHoverRegion<int>>(
        find.byType(BlockHoverRegion<int>),
      );
      expect(region.blockAt, isNull);
    });

    testWidgets('🚨its edges keep to its bands, as a cut block\'s do — a '
        'row with no pictures takes half its paper (F-667, I-52)', (
      tester,
    ) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final drags = TimelineCommaDragCallbacks(
        onBegin: (_, _, _) => true,
        onUpdate: (_) {},
        onEnd: () {},
        onCancel: () {},
      );
      List<Rect> grips() {
        final chrome = tester.widget<TimelineRowEditChromeLayer>(
          find.byType(TimelineRowEditChromeLayer),
        );
        return [
          for (final target in chrome.resolver
              .modelOf(
                testFrameGeometry(
                  frameCellExtent: cell,
                  frameEndIndexExclusive: 16,
                ).value,
                drawn: (startIndex: 0, endIndexExclusive: 16),
              )
              .targets)
            if (target is TimelineRowGripTarget) target.rect,
        ];
      }

      final paper = timelineRowPaperExtent(row);
      await tester.pumpWidget(
        host(
          pictures: cels(f1).pictures,
          onSelectFrame: (_) {},
          commaDrag: drags,
        ),
      );
      final inBands = grips();
      expect(inBands, isNotEmpty, reason: 'premise: the blocks have edges');
      for (final grip in inBands) {
        expect(grip.height, panelBandHeight);
        expect(
          grip.top == 0 || grip.bottom == paper,
          isTrue,
          reason: 'one band whole, never the strip: $grip',
        );
      }

      await tester.pumpWidget(
        host(pictures: null, onSelectFrame: (_) {}, commaDrag: drags),
      );
      expect(grips().first.height, greaterThan(panelBandHeight));
    });

    testWidgets('🚨a press on a block\'s picture is a press on its cell — '
        'the picture is something to look at', (tester) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final picked = <int>[];
      await tester.pumpWidget(
        host(pictures: cels(f1).pictures, onSelectFrame: picked.add),
      );
      final rowRect = tester.getRect(find.byType(TimelineFrameCellsRow));
      await tester.tapAt(rowRect.topLeft + const Offset(cell * 1.5, row / 2));
      await tester.pumpAndSettle();
      expect(picked, [1]);
    });

    // 🗣️I-186 (유저 2026-12-08, on the latest code): 「레이어 펼쳐서
    // 썸네일모드시 마커 작아지는데 마커 크기는 유지」.
    testWidgets('🚨a marker on a big row is as big as on the row at its own '
        'height (I-186)', (tester) async {
      final f1 = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(f1.dispose);
      final marked = layer.copyWith(
        timeline: {
          ...layer.timeline,
          0: const TimelineExposure.drawing(
            FrameId('f1'),
            length: 3,
            markers: {0: BlockMarker()},
          ),
        },
      );
      ({double from, double to}) ribbonAcross() =>
          (tester
                      .widget<CustomPaint>(
                        find.byWidgetPredicate(
                          (widget) =>
                              widget is CustomPaint &&
                              widget.painter is BlockMarkerRibbonPainter,
                        ),
                      )
                      .painter!
                  as BlockMarkerRibbonPainter)
              .across;
      await tester.pumpWidget(
        host(
          pictures: null,
          onSelectFrame: (_) {},
          shows: marked,
          across: row / timelineBigRowRows,
        ),
      );
      final ownHeight = ribbonAcross();
      expect(ownHeight.to, greaterThan(4), reason: '⛔premise: a marker');

      await tester.pumpWidget(
        host(
          pictures: cels(f1).pictures,
          onSelectFrame: (_) {},
          shows: marked,
        ),
      );

      expect(ribbonAcross(), ownHeight);
    });
  });
}

/// A notice no one gives.
class _Silent implements Listenable {
  const _Silent();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
