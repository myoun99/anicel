import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/line_arrowheads.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_commit_builder.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/plain_line_region.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_tile_image_cache.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';

import '../helpers/brush_canvas_fixture.dart';
import '../helpers/device_viewport.dart';
import '../helpers/settle_async.dart';
import '../helpers/shown_on_the_overlay.dart';
import '../helpers/surface_rgba_in_place.dart';
import '../helpers/the_tree_goes_first.dart';

/// 🗣️I-69-Q4ⓒ (유저 2026-10-08): 「윤곽선은 손을 따라오고, 실제 결과는 따라
/// 그린다」 — while the shape tool's 「일반」 line or its fill is dragged, its
/// ACTUAL result comes up under the outline, laid a few pieces a frame and
/// shown whole or not at all; let go, and what showed is what lands.
///
/// The overlay is the host's here (the panel's merged mode), so what the
/// screen is given to draw can be read without capturing pixels.
void main() {
  const layerKey = ValueKey<String>('canvas-selection-layer');
  const size = CanvasSize(width: 400, height: 300);
  const plain = ShapeToolOptions(
    type: ShapeLineType.plain,
    size: 6,
    antiAlias: false,
  );

  const colorBehind = 0xFF00FF00;

  tearDown(() => shapeShowFrameShare = const Duration(microseconds: 4000));

  Future<
    ({
      BrushFrameEditingCoordinator coordinator,
      HistoryManager history,
      ActiveStrokeOverlayModel overlay,
      ValueNotifier<BrushToolState> brush,
      ValueNotifier<double> opacity,
      CanvasSelectionCommands selection,
    })
  >
  pumpPanel(
    WidgetTester tester, {
    ShapeToolOptions options = plain,
    Future<void>? told,
    int? behind = colorBehind,
  }) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: keys,
      canvasSize: size,
    );
    final history = HistoryManager();
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    final brush = ValueNotifier(
      BrushToolState.defaults.copyWith(
        tool: CanvasTool.shape,
        drawShape: CanvasShapeKind.rect,
        shapeOptions: options,
      ),
    );
    // The active row's opacity, as the editor hands it to the panel.
    final opacity = ValueNotifier(1.0);
    addTearDown(opacity.dispose);
    // The rail swatch's back slot (I-190-Q4), [behind].
    final colorBackground = behind == null ? null : ValueNotifier(behind);
    addTearDown(() => colorBackground?.dispose());
    theTreeGoesFirst(tester);
    final sink = BrushEditCacheInvalidationSink();
    final selection = CanvasSelectionCommands();
    final viewport = seedFromRender(tester, CanvasViewport());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<double>(
            valueListenable: opacity,
            builder: (context, contentOpacity, _) => BrushCanvasPanel(
              coordinator: coordinator,
              canvasSize: size,
              availableFrameKeys: keys,
              cacheInvalidationSink: sink,
              historyManager: history,
              colorBackground: colorBackground,
              brushToolState: brush,
              selectionCommands: selection,
              viewport: viewport,
              activeStrokeOverlayModel: overlay,
              interactiveContentOpacity: contentOpacity,
              // A region's runs told once [told] is, or at once: time
              // stands still here, and the engine's answer never comes.
              runsAskedAhead: (_) => told ?? Future<void>.value(),
              viewportUnderlayBuilder: (context, viewport, painter, float) =>
                  painter == null
                  ? const SizedBox.shrink()
                  : CustomPaint(
                      painter: painter,
                      size: Size(
                        size.width.toDouble(),
                        size.height.toDouble(),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (
      coordinator: coordinator,
      history: history,
      overlay: overlay,
      brush: brush,
      opacity: opacity,
      selection: selection,
    );
  }

  Future<TestGesture> press(WidgetTester tester, Offset at) async {
    final gesture = await tester.startGesture(
      tester.getTopLeft(find.byKey(layerKey)) + at,
    );
    await tester.pump();
    return gesture;
  }

  Future<void> moveTo(WidgetTester tester, TestGesture gesture, Offset to) =>
      gesture.moveTo(tester.getTopLeft(find.byKey(layerKey)) + to);

  BitmapSurface celOf(BrushFrameEditingCoordinator coordinator) =>
      coordinator.currentSurfaceOf(coordinator.activeFrameKey);

  int alphaAt(BrushFrameEditingCoordinator coordinator, int x, int y) =>
      (surfaceRgbaInPlace(celOf(coordinator), x, y) ?? 0) & 0xFF;

  /// What laying the traced rectangle straight onto [base] lands — the
  /// shape tool's own area, by the builder and the commit, with nothing
  /// shown first: [plain]'s, or a line [width] across at [opacity].
  BitmapSurface laidStraight(
    BitmapSurface base,
    double right,
    double bottom, {
    double? width,
    double? opacity,
    bool antiAlias = false,
  }) {
    final region = plainLineRegion(
      points: CanvasSelectionShape.rect(
        left: 50,
        top: 50,
        right: right,
        bottom: bottom,
      ).points,
      closed: true,
      width: width ?? plain.size,
      corners: plain.corners,
    )!;
    return brushCommitResultForBrushDabSequenceOnBitmapSurface(
      surface: base,
      sequence: BrushDabSequence(
        buildRegionFillDabs(
          region: region,
          color: BrushToolState.defaults.color,
          opacity: opacity ?? plain.opacity,
          antiAlias: antiAlias,
        ),
      ),
      layerId: const LayerId('oracle'),
      pictureId: const PictureId.first(FrameId('oracle')),
      blendMode: BrushBlendMode.color,
    ).afterSurface;
  }

  /// The first tile where [a] and [b] part, or null.
  TileCoord? firstDifference(BitmapSurface a, BitmapSurface b) {
    for (final coord in {...a.tiles.keys, ...b.tiles.keys}) {
      final ta = a.tileAt(coord)?.pixels;
      final tb = b.tileAt(coord)?.pixels;
      if (ta == null || tb == null) {
        if ((ta ?? tb)!.any((byte) => byte != 0)) {
          return coord;
        }
        continue;
      }
      for (var i = 0; i < ta.length; i += 1) {
        if (ta[i] != tb[i]) {
          return coord;
        }
      }
    }
    return null;
  }

  testWidgets('while it is dragged the shape comes up under its outline, '
      'and nothing lands until it is let go — then it lands as shown, one '
      'step back', (tester) async {
    final env = await pumpPanel(tester);
    final before = celOf(env.coordinator);
    final steps = env.history.undoCount;

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    expect(env.overlay.hasStrokeContent, isTrue, reason: 'the result shows');
    expect(alphaAt(env.coordinator, 50, 50), 0, reason: 'nothing landed');
    expect(env.history.undoCount, steps);

    await gesture.up();
    await tester.pump();
    expect(env.overlay.hasStrokeContent, isFalse, reason: 'it has landed');
    expect(env.history.undoCount, steps + 1, reason: 'one step back');
    expect(
      firstDifference(celOf(env.coordinator), laidStraight(before, 330, 250)),
      isNull,
      reason: 'what landed is the shape tool\'s own area, exactly',
    );
  });

  // 🗣️I-190-Q5 (유저 2026-12-04): 「뗀 뒤 회전 한 번(클립 스튜디오식) —
  // 스위치로 켬」 — let go, the shape waits for its angle where it shows.
  // The box (50,50)–(330,250) let go at (330,250): its middle is
  // (190,150), and a hand at (90,290) has gone a quarter round it — the
  // box then stands from (90,10) to (290,290).
  group('「확정 후 각도 조정」', () {
    final turnsAfter = plain.copyWith(turnsAfter: true);

    Future<void> showsUntil(
      WidgetTester tester,
      Future<bool> Function() shown,
    ) => settleAsync(tester, shown);

    testWidgets('let go, it stays shown and nothing lands — dropped, it '
        'goes from the screen', (tester) async {
      final env = await pumpPanel(tester, options: turnsAfter);
      final steps = env.history.undoCount;
      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await showsUntil(tester, () async => env.overlay.hasStrokeContent);
      await gesture.up();
      await tester.pump();
      expect(env.overlay.hasStrokeContent, isTrue, reason: 'it waits, shown');
      expect(alphaAt(env.coordinator, 50, 50), 0, reason: 'nothing landed');
      expect(env.history.undoCount, steps);

      env.selection.abandonTrace();
      await tester.pump();
      await tester.pump();
      expect(env.overlay.hasStrokeContent, isFalse, reason: 'dropped, gone');
      expect(env.history.undoCount, steps);
    });

    testWidgets('🚨a hand going round turns what is shown, and the press '
        'lays it as it shows', (tester) async {
      final env = await pumpPanel(tester, options: turnsAfter);
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: origin);
      addTearDown(mouse.removePointer);
      await mouse.down(origin + const Offset(50, 50));
      await tester.pump();
      await mouse.moveTo(origin + const Offset(330, 250));
      await showsUntil(tester, () async => env.overlay.hasStrokeContent);
      await mouse.up();
      await tester.pump();
      Future<int> shownAt(int x, int y) =>
          shownAlphaAt(tester, env.overlay, x, y);
      expect(await shownAt(330, 150), isNonZero, reason: '⛔premise: let go');

      await mouse.moveTo(origin + const Offset(90, 290));
      await showsUntil(tester, () async => await shownAt(190, 10) != 0);
      expect(await shownAt(190, 10), isNonZero, reason: 'its top, turned');
      expect(await shownAt(330, 150), 0, reason: 'where its side stood');
      expect(alphaAt(env.coordinator, 190, 10), 0, reason: 'nothing landed');

      await mouse.down(origin + const Offset(90, 290));
      await tester.pump();
      await mouse.moveTo(origin + const Offset(300, 120));
      await tester.pump();
      await mouse.up();
      await tester.pump();
      expect(alphaAt(env.coordinator, 190, 10), isNonZero, reason: 'landed');
      expect(alphaAt(env.coordinator, 330, 150), 0, reason: 'as shown');
      expect(
        env.selection.turningShape,
        isNull,
        reason: 'the press is spent on it: what the hand did after begins '
            'nothing',
      );
    });
  });

  // 🚨card the-ui-isolate-still-waits-for-the-gpu-in-places-Q4 = A: the
  // dragged area asks its runs ahead, and no frame lays it — nor waits for
  // the GPU for them — till they are told.
  testWidgets('🚨a dragged area comes up once its runs are told, none of it '
      'before; let go before, it lands as it would have', (tester) async {
    final told = Completer<void>();
    final env = await pumpPanel(tester, told: told.future);
    final before = celOf(env.coordinator);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    for (var frame = 0; frame < 40; frame++) {
      await tester.pump();
    }
    expect(env.overlay.hasStrokeContent, isFalse, reason: 'laid untold');

    told.complete();
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    expect(env.overlay.hasStrokeContent, isTrue, reason: 'up once told');
    await gesture.up();
    await tester.pump();
    expect(
      firstDifference(celOf(env.coordinator), laidStraight(before, 330, 250)),
      isNull,
      reason: 'what landed is the shape tool\'s own area, exactly',
    );
  });

  testWidgets('let go before its runs are told, a dragged area lands then, '
      'as it would have', (tester) async {
    final env = await pumpPanel(tester, told: Completer<void>().future);
    final before = celOf(env.coordinator);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(
      firstDifference(celOf(env.coordinator), laidStraight(before, 330, 250)),
      isNull,
      reason: 'it landed whole',
    );
  });

  // R26 #18 (「선택하고 그리면 선택 내부만 그려진다」) while it is dragged
  // too: the maker cuts its pieces at the marquee, and the view lays what it
  // is handed (brush-fidelity-Q9's round took the cut out of the view, which
  // would have cut a held picture twice).
  // 🗣️I-190-Q7 (유저 2026-12-04): 「직선에 화살촉」 — shown with the line as
  // it will land: the line from (100, 200) to (220, 200), a head 40 long at
  // its end — its base at x = 180, and (200, 200) inside it.
  testWidgets('a line\'s heads come up with it while it is dragged, as they '
      'will land', (tester) async {
    final env = await pumpPanel(tester);
    env.brush.value = env.brush.value.copyWith(
      drawShape: CanvasShapeKind.line,
      shapeOptions: plain.copyWith(
        arrowheads: const LineArrowheads(ends: ArrowEnds.end, size: 40),
      ),
    );
    await tester.pump();

    final gesture = await press(tester, const Offset(100, 200));
    await moveTo(tester, gesture, const Offset(220, 200));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    expect(env.overlay.hasStrokeContent, isTrue, reason: '⛔premise: shown');
    Future<int> shownAt(int x, int y) =>
        shownAlphaAt(tester, env.overlay, x, y);

    expect(await shownAt(180, 215), isNonZero, reason: 'the head\'s base');
    expect(await shownAt(200, 211), isNonZero, reason: 'a side');
    expect(await shownAt(140, 200), isNonZero, reason: 'the line');
    expect(await shownAt(200, 200), 0, reason: 'nothing inside the head');
    await gesture.up();
    await tester.pump();
    expect(alphaAt(env.coordinator, 180, 215), isNonZero, reason: 'landed');
    expect(alphaAt(env.coordinator, 200, 200), 0, reason: 'as shown');
  });

  testWidgets('under a marquee the dragged shape shows only what lands '
      'inside it', (tester) async {
    final env = await pumpPanel(tester);
    env.selection.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 100, top: 0, right: 200, bottom: 300),
      ),
    );
    await tester.pump();

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    expect(env.overlay.hasStrokeContent, isTrue, reason: '⛔premise: shown');
    Future<int> shownAt(int x, int y) =>
        shownAlphaAt(tester, env.overlay, x, y);

    expect(await shownAt(150, 50), isNonZero, reason: 'its top, inside');
    expect(await shownAt(50, 150), 0, reason: 'its left side, outside');
    await gesture.up();
    await tester.pump();
    expect(alphaAt(env.coordinator, 150, 50), isNonZero, reason: 'landed');
    expect(alphaAt(env.coordinator, 50, 150), 0, reason: 'as shown');
  });

  // 🗣️F-419 (유저 2026-10-21): 「현재 선 레이어 불투명도 100에서 80정도로
  // 내렷다가 100으로 올리니 안그려지기 시작했어」 — the drawing view is built
  // anew each time the row's opacity crosses 1, and the shape it shows and
  // lands is the new view's, whichever way it crossed.
  for (final crossings in [
    [0.8],
    [0.8, 1.0],
  ]) {
    testWidgets('with the row\'s opacity taken through $crossings, a dragged '
        'shape still shows under its outline and lands', (tester) async {
      final env = await pumpPanel(tester);
      final before = celOf(env.coordinator);
      State<StatefulWidget> view() =>
          tester.state(find.byType(InteractiveBrushEditCanvasView));
      final viewBefore = view();
      for (final opacity in crossings) {
        env.opacity.value = opacity;
        await tester.pump();
      }
      expect(view(), same(viewBefore), reason: 'the view is not built anew');

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await settleAsync(tester, () => env.overlay.hasStrokeContent);
      expect(env.overlay.hasStrokeContent, isTrue, reason: 'it shows');
      await gesture.up();
      await tester.pump();
      expect(
        firstDifference(
          celOf(env.coordinator),
          laidStraight(before, 330, 250),
        ),
        isNull,
        reason: 'it lands as on a view never built anew',
      );
    });
  }

  // 🗣️size-rack-0-7-under-the-brush-floor (유저 2026-10-17 「다른부분
  // 발견되는거있으면 법 통일」): a line under a pixel lands as the brush's
  // does — a pixel across, lighter by the width it lacks (`markUnderAPixel`).
  for (final antiAlias in [true, false]) {
    final how = antiAlias
        ? 'lighter by its width'
        : 'whole with anti-aliasing off (H39)';
    testWidgets('a plain line under a pixel lands as the one-pixel line, '
        '$how', (tester) async {
      final env = await pumpPanel(
        tester,
        options: plain.copyWith(size: 0.3, antiAlias: antiAlias),
      );
      final before = celOf(env.coordinator);

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await gesture.up();
      await tester.pump();

      expect(
        firstDifference(
          celOf(env.coordinator),
          laidStraight(
            before,
            330,
            250,
            width: 1,
            opacity: antiAlias ? plain.opacity * 0.3 : plain.opacity,
            antiAlias: antiAlias,
          ),
        ),
        isNull,
        reason: '↩️a 0.3px band landed whole where it crossed a pixel '
            'centre and nothing where it did not',
      );
    });
  }

  // 🗣️the-stamp-cursor-rebuilds-on-every-hover-move-Q1 = a (유저
  // 2026-12-10): an area's pieces are laid with no wait for the GPU, one
  // asked once the one before it is told. ↩️A frame laid one for its share,
  // and this pinned 「one piece a frame」.
  testWidgets('a shape is shown WHOLE or not at all: the overlay stays as it '
      'was until the last piece is told', (tester) async {
    final env = await pumpPanel(tester);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 290));
    // The rectangle's outline crosses three rows of tiles: a piece for the
    // top row, one for each side in the middle row, one for the bottom.
    final seen = <Set<TileCoord>>[];
    expect(
      await settleAsync(
        tester,
        () => env.overlay.hasStrokeContent,
        everyFrame: () => seen.add(env.overlay.tileImages.keys.toSet()),
      ),
      isTrue,
      reason: 'it comes up',
    );
    final shown = env.overlay.tileImages.keys.toSet();
    expect(shown.length, greaterThan(3), reason: '⛔premise: four pieces');
    expect(
      seen.where((tiles) => tiles.isNotEmpty && !setEquals(tiles, shown)),
      isEmpty,
      reason: 'no frame showed part of it',
    );
    await tester.pump();
    expect(
      env.overlay.tileImages.keys.toSet(),
      shown,
      reason: 'nothing more comes: it came up whole',
    );
    await gesture.up();
    await tester.pump();
  });

  // 🗣️F-783 (유저 2027-01-02): 「변형도구 느린데 gpu극한으로 사용하고있는거
  // 맞는지? … 변형이나 직선도형같은것도」. ↩️Told, it waited for the app's
  // next frame to go up in.
  testWidgets('🚨a shape is up as its last piece is told, in no frame of the '
      'app\'s — in place of the one before it, never with none between', (
    tester,
  ) async {
    final env = await pumpPanel(tester);
    final came = <(SchedulerPhase, bool)>[];
    void hears() => came.add((
      SchedulerBinding.instance.schedulerPhase,
      env.overlay.strokeInHand,
    ));
    env.overlay.addListener(hears);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 290));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    final first = env.overlay.tileImages.keys.toSet();
    await moveTo(tester, gesture, const Offset(100, 100));
    await settleAsync(
      tester,
      () => !setEquals(env.overlay.tileImages.keys.toSet(), first),
    );

    expect(came, [
      (SchedulerPhase.idle, true),
      (SchedulerPhase.idle, true),
    ]);
    env.overlay.removeListener(hears);
    await gesture.up();
    await tester.pump();
  });

  testWidgets('the hand moved on while a shape was being laid: that one '
      'comes up whole, then the newest', (tester) async {
    final env = await pumpPanel(tester);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await tester.pump(); // the big one asked, none of it told
    await moveTo(tester, gesture, const Offset(100, 100));
    expect(
      await settleAsync(tester, () => env.overlay.hasStrokeContent),
      isTrue,
    );
    expect(
      env.overlay.tileImages.keys,
      contains(TileCoord(x: 2, y: 1)),
      reason: 'the big one came up first, whole — its far corner too',
    );
    expect(
      await settleAsync(
        tester,
        () => !env.overlay.tileImages.containsKey(TileCoord(x: 2, y: 1)),
      ),
      isTrue,
    );
    expect(
      env.overlay.tileImages.keys.toSet(),
      {TileCoord(x: 0, y: 0)},
      reason: 'then the newest, 50..100, in the first tile alone',
    );
    await gesture.up();
    await tester.pump();
    expect(alphaAt(env.coordinator, 75, 50), isNonZero);
    expect(alphaAt(env.coordinator, 300, 50), 0, reason: 'the old one left');
  });

  testWidgets('let go before the shape is whole: it is finished then, and '
      'lands whole', (tester) async {
    final env = await pumpPanel(tester);
    final before = celOf(env.coordinator);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 290));
    await tester.pump(); // its pieces asked, none told
    expect(env.overlay.hasStrokeContent, isFalse, reason: '⛔premise');
    await gesture.up();
    await tester.pump();

    expect(
      firstDifference(celOf(env.coordinator), laidStraight(before, 330, 290)),
      isNull,
    );
    expect(env.overlay.hasStrokeContent, isFalse);
  });

  testWidgets('a cancelled drag takes what it showed back and lands '
      'nothing', (tester) async {
    final env = await pumpPanel(tester);
    final steps = env.history.undoCount;

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    expect(env.overlay.hasStrokeContent, isTrue, reason: '⛔premise');
    await gesture.cancel();
    await tester.pump();

    expect(env.overlay.hasStrokeContent, isFalse);
    expect(alphaAt(env.coordinator, 50, 50), 0);
    expect(env.history.undoCount, steps);
  });

  testWidgets('dragged back onto its press, the shape is no shape: what '
      'showed goes', (tester) async {
    final env = await pumpPanel(tester);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    expect(env.overlay.hasStrokeContent, isTrue, reason: '⛔premise');
    await moveTo(tester, gesture, const Offset(50.5, 50.5));
    await tester.pump();
    expect(env.overlay.hasStrokeContent, isFalse);
    await gesture.up();
    await tester.pump();
    expect(alphaAt(env.coordinator, 50, 50), 0);
  });

  // 🔬F-642: what the app did while a shape was dragged and held is what
  // the debug window's spans say (StrokeByTheSpan) — counted from the
  // shape's press, as from a hand stroke's, its lift told.
  testWidgets('a dragged shape is counted by the span from its press, and '
      'its lift is told', (tester) async {
    var now = 1000000;
    StrokeByTheSpan.debugMicros = () => now;
    StrokeByTheSpan.forget();
    addTearDown(() {
      StrokeByTheSpan.debugMicros = null;
      StrokeByTheSpan.forget();
    });
    await pumpPanel(tester);

    final gesture = await press(tester, const Offset(50, 50));
    now += 120000;
    StrokeByTheSpan.did(StrokeDid.up);
    await moveTo(tester, gesture, const Offset(330, 250));
    await tester.pump();
    now += 200000;
    await gesture.up();
    await tester.pump();

    expect(
      StrokeByTheSpan.counted(StrokeDid.up)[2],
      greaterThanOrEqualTo(1),
      reason: 'a frame up 120 ms after the press is in its third span',
    );
    expect(StrokeByTheSpan.lines().first, contains('lift 320 ms'));
  });

  testWidgets('the hand resting on the shape it shows lays nothing again', (
    tester,
  ) async {
    final env = await pumpPanel(tester);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    final shown = Map.of(env.overlay.tileImages);
    expect(shown, isNotEmpty, reason: '⛔premise');
    await moveTo(tester, gesture, const Offset(330, 250));
    await lendBothClocks(tester, rounds: 10);
    expect(env.overlay.tileImages, shown, reason: 'the very same pictures');
    await gesture.up();
    await tester.pump();
  });

  testWidgets('let go on a shape the hand reached after the one on screen, '
      'its tiles are pictured as themselves — never as the old shape', (
    tester,
  ) async {
    final env = await pumpPanel(tester);

    final gesture = await press(tester, const Offset(50, 50));
    await moveTo(tester, gesture, const Offset(330, 250));
    await settleAsync(tester, () => env.overlay.hasStrokeContent);
    final oldPicture = env.overlay.tileImages[TileCoord(x: 0, y: 0)];
    expect(oldPicture, isNotNull, reason: '⛔premise');
    await moveTo(tester, gesture, const Offset(100, 100));
    await gesture.up();
    await tester.pump();

    // A fill's result tiles all wear one revision, so only the landing
    // showing ITS tiles first keeps the old shape's picture from being
    // handed to the new shape's tile.
    final landed = celOf(env.coordinator).tileAt(TileCoord(x: 0, y: 0))!;
    expect(
      BitmapTileImageCache.instance.heldFor(landed)?.image,
      isNot(same(oldPicture)),
    );
  });

  // The brush takes the selection layer away; the move tool keeps it.
  for (final tool in [CanvasTool.brush, CanvasTool.move]) {
    testWidgets('a tool switched away mid-drag (${tool.name}) takes back '
        'what it showed', (tester) async {
      final env = await pumpPanel(tester);

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await settleAsync(tester, () => env.overlay.hasStrokeContent);
      expect(env.overlay.hasStrokeContent, isTrue, reason: '⛔premise');
      env.brush.value = env.brush.value.copyWith(tool: tool);
      await tester.pump();
      await tester.pump();

      expect(env.overlay.hasStrokeContent, isFalse);
      await gesture.up();
      await tester.pump();
      expect(alphaAt(env.coordinator, 50, 50), 0);
    });
  }

  /// A line of the BRUSH type is THE stroke of the brush in hand (I-69), so
  /// what comes up under its outline is that stroke, laid by the stroke's
  /// own code, and what lands is it.
  group('a line of the brush type', () {
    const brushLine = ShapeToolOptions(type: ShapeLineType.brush);

    Future<void> untilShown(
      WidgetTester tester,
      ActiveStrokeOverlayModel overlay,
    ) => settleAsync(tester, () => overlay.hasStrokeContent);

    /// What the drag from (50,50) to (330,250) lands let go before a frame
    /// could lay any of it — the stroke laid in one go — on a panel of its
    /// own (the one before goes).
    Future<BitmapSurface> laidInOneGo(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      final env = await pumpPanel(tester, options: brushLine);
      final quick = await press(tester, const Offset(50, 50));
      await moveTo(tester, quick, const Offset(330, 250));
      await quick.up();
      await tester.pump();
      return celOf(env.coordinator);
    }

    testWidgets('comes up as the stroke itself while it is dragged, and '
        'lands as the same drag let go at once lands', (tester) async {
      final env = await pumpPanel(tester, options: brushLine);
      final steps = env.history.undoCount;

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await untilShown(tester, env.overlay);
      expect(env.overlay.hasStrokeContent, isTrue, reason: 'the stroke shows');
      expect(alphaAt(env.coordinator, 50, 50), 0, reason: 'nothing landed');
      expect(env.history.undoCount, steps);

      await gesture.up();
      await tester.pump();
      expect(env.overlay.hasStrokeContent, isFalse, reason: 'it has landed');
      expect(env.history.undoCount, steps + 1, reason: 'one step back');
      expect(alphaAt(env.coordinator, 50, 50), isNonZero, reason: 'fixture');
      final shownThenLanded = celOf(env.coordinator);

      expect(
        firstDifference(await laidInOneGo(tester), shownThenLanded),
        isNull,
      );
    });

    testWidgets('the hand resting on the stroke it shows lays nothing '
        'again', (tester) async {
      final env = await pumpPanel(tester, options: brushLine);

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await untilShown(tester, env.overlay);
      final shown = Map.of(env.overlay.tileImages);
      expect(shown, isNotEmpty, reason: '⛔premise');
      final laid = debugStrokeDabsLaid = <BrushDab>[];
      addTearDown(() => debugStrokeDabsLaid = null);
      await moveTo(tester, gesture, const Offset(330, 250));
      for (var frame = 0; frame < 10; frame += 1) {
        await tester.pump();
      }
      expect(laid, isEmpty, reason: 'nothing laid again');
      expect(env.overlay.tileImages, shown, reason: 'the very same pictures');
      await gesture.up();
      await tester.pump();
    });

    testWidgets('a cancelled drag takes back what it showed and lands '
        'nothing', (tester) async {
      final env = await pumpPanel(tester, options: brushLine);
      final steps = env.history.undoCount;

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await untilShown(tester, env.overlay);
      expect(env.overlay.hasStrokeContent, isTrue, reason: '⛔premise');
      await gesture.cancel();
      await tester.pump();

      expect(env.overlay.hasStrokeContent, isFalse);
      expect(alphaAt(env.coordinator, 50, 50), 0);
      expect(env.history.undoCount, steps);
    });

    // The overlay shows ONE shape. A stroke shown leaves its dabs on it and
    // an area shown leaves none, which is how the two pins below tell what
    // came up.

    testWidgets('turned 「일반」 mid-drag, the stroke being laid goes and the '
        'line\'s own area comes up, and lands', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final env = await pumpPanel(tester, options: brushLine);
      final before = celOf(env.coordinator);

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await tester.pump(); // the stroke started, none of it shown
      expect(env.overlay.hasStrokeContent, isFalse, reason: '⛔premise');
      env.brush.value = env.brush.value.copyWith(shapeOptions: plain);
      await tester.pump();
      var strokeShown = false;
      void watch() => strokeShown |= env.overlay.dabs.isNotEmpty;
      env.overlay.addListener(watch);
      addTearDown(() => env.overlay.removeListener(watch));
      await moveTo(tester, gesture, const Offset(330.25, 250.25));
      await moveTo(tester, gesture, const Offset(330, 250));
      await settleAsync(tester, () => env.overlay.hasStrokeContent);
      expect(strokeShown, isFalse, reason: 'the stroke went');
      expect(env.overlay.hasStrokeContent, isTrue, reason: 'the area shows');

      await gesture.up();
      await tester.pump();
      expect(
        firstDifference(
          celOf(env.coordinator),
          laidStraight(before, 330, 250),
        ),
        isNull,
        reason: 'the plain line alone — nothing of the stroke landed',
      );
    });

    testWidgets('turned to the brush mid-drag, the area being laid goes and '
        'the stroke comes up, and lands', (tester) async {
      shapeShowFrameShare = Duration.zero;
      final env = await pumpPanel(tester);

      final gesture = await press(tester, const Offset(50, 50));
      await moveTo(tester, gesture, const Offset(330, 250));
      await tester.pump(); // the area asked, none of it told
      expect(env.overlay.hasStrokeContent, isFalse, reason: '⛔premise');
      env.brush.value = env.brush.value.copyWith(shapeOptions: brushLine);
      await tester.pump();
      var areaShown = false;
      void watch() => areaShown |=
          env.overlay.hasStrokeContent && env.overlay.dabs.isEmpty;
      env.overlay.addListener(watch);
      addTearDown(() => env.overlay.removeListener(watch));
      await moveTo(tester, gesture, const Offset(330.25, 250.25));
      await moveTo(tester, gesture, const Offset(330, 250));
      await untilShown(tester, env.overlay);
      expect(areaShown, isFalse, reason: 'the area went');
      expect(env.overlay.dabs, isNotEmpty, reason: 'the stroke shows');

      await gesture.up();
      await tester.pump();
      final shownThenLanded = celOf(env.coordinator);
      expect(
        firstDifference(await laidInOneGo(tester), shownThenLanded),
        isNull,
      );
    });
  });

  // 🗣️I-190-Q4 (유저 답 2026-12-04): 「선 + 채움 — 선은 주색, 채움은
  // 보조색」 — the inside in the colour behind, first; the line in the
  // colour in hand, over it; one undo. The box (50,50)–(330,250): its
  // middle is the inside's alone, its left edge the line's.
  group('「선과 채움」', () {
    int rgbAt(BrushFrameEditingCoordinator coordinator, int x, int y) =>
        (surfaceRgbaInPlace(celOf(coordinator), x, y) ?? 0) >> 8;
    const behindRgb = colorBehind & 0xFFFFFF;
    final inHandRgb = BrushToolState.defaults.color & 0xFFFFFF;

    Future<void> dragTheBox(WidgetTester tester, TestGesture gesture) async {
      await moveTo(tester, gesture, const Offset(330, 250));
    }

    testWidgets('「일반」: the inside, then the line over it — one area, as '
        'it showed, one step back', (tester) async {
      final env = await pumpPanel(
        tester,
        options: const ShapeToolOptions(
          part: ShapePart.lineAndFill,
          type: ShapeLineType.plain,
          size: 6,
          antiAlias: false,
        ),
      );
      final steps = env.history.undoCount;

      final gesture = await press(tester, const Offset(50, 50));
      await dragTheBox(tester, gesture);
      await settleAsync(tester, () => env.overlay.hasStrokeContent);
      expect(
        await shownAlphaAt(tester, env.overlay, 190, 150),
        255,
        reason: 'the inside shows',
      );
      await gesture.up();
      await tester.pump();

      expect(env.history.undoCount, steps + 1, reason: 'one step back');
      expect(rgbAt(env.coordinator, 190, 150), behindRgb);
      expect(
        rgbAt(env.coordinator, 51, 150),
        inHandRgb,
        reason: 'the line over the inside, where both lie',
      );
      env.history.undo();
      expect(alphaAt(env.coordinator, 190, 150), 0);
      expect(alphaAt(env.coordinator, 51, 150), 0);
    });

    testWidgets('the brush type: the inside comes up under the stroke '
        'while dragged, and lands under it as it showed — one step back', (
      tester,
    ) async {
      final env = await pumpPanel(
        tester,
        options: const ShapeToolOptions(part: ShapePart.lineAndFill),
      );
      final steps = env.history.undoCount;

      final gesture = await press(tester, const Offset(50, 50));
      await dragTheBox(tester, gesture);
      await settleAsync(tester, () => env.overlay.dabs.isNotEmpty);
      expect(env.overlay.dabs, isNotEmpty, reason: 'the stroke shows');
      expect(
        await shownAlphaAt(tester, env.overlay, 190, 150),
        255,
        reason: 'and the inside under it',
      );
      expect(alphaAt(env.coordinator, 190, 150), 0, reason: 'nothing landed');
      await gesture.up();
      await tester.pump();

      expect(env.history.undoCount, steps + 1, reason: 'one step back');
      expect(rgbAt(env.coordinator, 190, 150), behindRgb);
      expect(
        (rgbAt(env.coordinator, 50, 150) >> 8) & 0xFF,
        lessThan(0x80),
        reason: 'the stroke over the inside, not under it',
      );
      final shownThenLanded = celOf(env.coordinator);
      env.history.undo();
      expect(alphaAt(env.coordinator, 190, 150), 0);
      expect(alphaAt(env.coordinator, 50, 150), 0);

      // The same drag let go before a frame laid any of it.
      await tester.pumpWidget(const SizedBox());
      final quick = await pumpPanel(
        tester,
        options: const ShapeToolOptions(part: ShapePart.lineAndFill),
      );
      final atOnce = await press(tester, const Offset(50, 50));
      await dragTheBox(tester, atOnce);
      await atOnce.up();
      await tester.pump();
      expect(
        firstDifference(celOf(quick.coordinator), shownThenLanded),
        isNull,
      );
    });

    // 🗣️I-69-Q9: 「채움은 타입과 무관하다」 — the inside is the tool's own
    // whatever lays the line.
    testWidgets('the brush type: the inside is laid at the tool\'s own '
        'opacity, not the brush\'s', (tester) async {
      final env = await pumpPanel(
        tester,
        options: const ShapeToolOptions(part: ShapePart.lineAndFill),
      );
      env.brush.value = env.brush.value.copyWith(opacity: 0.5);

      final gesture = await press(tester, const Offset(50, 50));
      await dragTheBox(tester, gesture);
      await gesture.up();
      await tester.pump();

      expect(alphaAt(env.coordinator, 190, 150), 255);
    });

    testWidgets('⛔no colour behind, no inside: the line alone', (
      tester,
    ) async {
      final env = await pumpPanel(
        tester,
        options: const ShapeToolOptions(
          part: ShapePart.lineAndFill,
          type: ShapeLineType.plain,
          size: 6,
          antiAlias: false,
        ),
        behind: null,
      );
      final before = celOf(env.coordinator);

      final gesture = await press(tester, const Offset(50, 50));
      await dragTheBox(tester, gesture);
      await gesture.up();
      await tester.pump();

      expect(
        firstDifference(celOf(env.coordinator), laidStraight(before, 330, 250)),
        isNull,
      );
    });
  });
}
