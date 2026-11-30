import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused, debugWaitsHere;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/viewport_transform_matrix.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/brush_canvas_fixture.dart';
import '../helpers/device_viewport.dart';
import '../helpers/poll_until.dart';
import '../helpers/transform_tool_on_canvas.dart';

/// 🚨★A NEW SELECTION'S ANTS WAIT FOR NO GPU HERE (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3 「선택 런」, -Q1 ·
/// -Q3 = A): its outline is walked from its runs once they are told, and
/// till then the last one told stays up — 🗣️I-69-Q4ⓒ, a late one, never
/// one waited for. ↩️The ants walked it in the frame it stood in, before its
/// runs were told, waiting on the UI's thread for the GPU.
void main() {
  opensTheEnginesScreens();

  CanvasSelectionRegion aRect(double left) => CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(
      left: left,
      top: 5,
      right: left + 30,
      bottom: 25,
    ),
  );

  AntsOnceTold antsTold(Future<void> Function(CanvasSelectionRegion) asks) {
    final told = AntsOnceTold(asks);
    addTearDown(told.dispose);
    return told;
  }

  SelectionAntsPainter antsOf(
    CanvasSelectionRegion? region,
    AntsOnceTold told, {
    bool throughTheBox = false,
  }) => SelectionAntsPainter(
    repaint: const AlwaysStoppedAnimation<double>(0),
    viewport: CanvasViewport(),
    committed: (
      shape: switch (region) {
        null => null,
        final region when throughTheBox => AntsThroughTheBox(region),
        final region => AntsStanding(region),
      },
      told: told,
    ),
    screenOffset: Offset.zero,
    marqueeShapes: const [],
    openTrails: const [],
  );

  /// The bounds of every outline a frame of [ants] lays its white
  /// under-stroke along (`paintCutOutline`), in turn — the box's chrome,
  /// drawn in the session's colour, is none of them.
  List<Rect> pathsPainted(SelectionAntsPainter ants) {
    final paths = <Rect>[];
    expect(
      (Canvas canvas) => ants.paint(canvas, const Size(200, 200)),
      paints..everything((method, arguments) {
        final paint = arguments.length > 1 ? arguments[1] : null;
        if (method == #drawPath &&
            paint is Paint &&
            paint.style == PaintingStyle.stroke &&
            paint.color == const Color(0xFFFFFFFF)) {
          paths.add((arguments.first as Path).getBounds());
        }
        return true;
      }),
    );
    return paths;
  }

  /// What a frame of [ants] goes round — the bounds of the outline it
  /// strokes first, its white under-stroke —, null for none.
  Rect? antsPainted(SelectionAntsPainter ants) =>
      pathsPainted(ants).firstOrNull;

  const first = Rect.fromLTRB(10, 5, 40, 25);
  const second = Rect.fromLTRB(50, 5, 80, 25);

  test('🚨a new selection\'s ants ask the GPU nothing in the frame it '
      'stands in, and go round it the frame after its runs are told', () async {
    final told = antsTold((region) => region.askRunsAhead());
    var heard = false;
    told.addListener(() => heard = true);
    final region = aRect(10);
    liveShapeOf(region);
    final waits = debugWaitsHere;

    expect(antsPainted(antsOf(region, told)), isNull, reason: 'none was up');
    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');

    await patiently(region.debugRunsTold!);
    expect(await pollUntil(() => heard), isTrue, reason: 'a frame is asked');
    final waitsTold = debugWaitsHere;
    expect(antsPainted(antsOf(region, told)), first);
    expect(debugWaitsHere, waitsTold, reason: 'read off the runs told');
  });

  group('runs asked by hand', () {
    late Map<CanvasSelectionRegion, Completer<void>> asked;
    late AntsOnceTold told;
    late List<int> heard;

    setUp(() {
      asked = Map.identity();
      told = antsTold((region) => (asked[region] = Completer<void>()).future);
      heard = [];
      told.addListener(() => heard.add(heard.length));
    });

    Future<void> tell(CanvasSelectionRegion region) async {
      asked[region]!.complete();
      await Future<void>.value();
    }

    test('while a new one\'s runs are untold the last one told stays up, '
        'and the frame after they are told the new one is', () async {
      final a = aRect(10);
      final b = aRect(50);
      expect(antsPainted(antsOf(a, told)), isNull);
      await tell(a);
      expect(heard, hasLength(1), reason: 'a frame is asked');
      expect(antsPainted(antsOf(a, told)), first);

      expect(antsPainted(antsOf(b, told)), first, reason: 'late, not none');
      expect(antsPainted(antsOf(b, told)), first);
      await tell(b);
      expect(heard, hasLength(2));
      expect(antsPainted(antsOf(b, told)), second);
    });

    test('a selection moved on before its runs were told comes up as each '
        'is told, none older than the one up', () async {
      final a = aRect(10);
      final b = aRect(30);
      final c = aRect(50);
      antsPainted(antsOf(a, told));
      await tell(a);
      antsPainted(antsOf(b, told));
      expect(antsPainted(antsOf(c, told)), first, reason: 'none told past a');

      await tell(c);
      expect(antsPainted(antsOf(c, told)), second);
      await tell(b);
      expect(heard, hasLength(2), reason: 'b came after c: never up');
      expect(antsPainted(antsOf(c, told)), second);
    });

    test('one handed back while another was asked stays up, whatever that '
        'one is told', () async {
      final a = aRect(10);
      final b = aRect(50);
      antsPainted(antsOf(a, told));
      await tell(a);
      antsPainted(antsOf(b, told));
      expect(antsPainted(antsOf(a, told)), first);

      await tell(b);
      expect(antsPainted(antsOf(a, told)), first);
    });

    // ⛔H84 (관제 2026-11-26): the box and what it moves, in one frame.
    test('🚨a selection through an open box is up in the frame the box '
        'moves it, walked as it stands — waited for, as it was', () async {
      final standing = aRect(10);
      antsPainted(antsOf(standing, told));
      await tell(standing);
      final moved = aRect(50);
      final waits = debugWaitsHere;

      expect(antsPainted(antsOf(moved, told, throughTheBox: true)), second);
      expect(debugWaitsHere, waits + 1, reason: 'walked here, as it was');
      expect(asked.containsKey(moved), isFalse, reason: 'asked nothing');
    });

    test('a box\'s shape landed stays up till the landing\'s runs are '
        'told; taken back, the standing one is up at once', () async {
      final standing = aRect(10);
      antsPainted(antsOf(standing, told));
      await tell(standing);
      antsPainted(antsOf(aRect(50), told, throughTheBox: true));
      expect(
        antsPainted(antsOf(standing, told)),
        first,
        reason: 'taken back: its runs were told',
      );

      antsPainted(antsOf(aRect(50), told, throughTheBox: true));
      final landed = aRect(50);
      expect(antsPainted(antsOf(landed, told)), second, reason: 'the box\'s');
      await tell(landed);
      expect(heard, hasLength(2), reason: 'the landing told');
      expect(antsPainted(antsOf(landed, told)), second);
    });

    // 🗣️-Q5 (유저 2026-11-26, 「픽셀을 따른다(같이 세움)」): with the pixels.
    group('by the pixels on the screen', () {
      SelectionAntsPainter antsWith(AntsShape shape) => SelectionAntsPainter(
        repaint: const AlwaysStoppedAnimation<double>(0),
        viewport: CanvasViewport(),
        committed: (shape: shape, told: told),
        screenOffset: Offset.zero,
        marqueeShapes: const [],
        openTrails: const [],
      );

      test('🚨up once every float shows the one selection; what was up while '
          'one shows none yet, or they show the box\'s steps apart', () async {
        final standing = aRect(10);
        antsPainted(antsOf(standing, told));
        await tell(standing);
        final b = aRect(50);
        AntsWithThePixels pixels(List<CanvasSelectionRegion?> shown) =>
            AntsWithThePixels(region: b, shown: shown, standing: standing);

        expect(antsPainted(antsWith(pixels([b, null]))), first);
        expect(antsPainted(antsWith(pixels([b, aRect(30)]))), first);
        expect(antsPainted(antsWith(pixels([b, b]))), second);
      });

      test('floats drawn as their own pixels move the standing ants by where '
          'they are drawn — once told; till then, what was up', () async {
        final standing = aRect(10);
        final shape = AntsWithThePixels(
          region: aRect(50),
          shown: const [null],
          standing: standing,
          by: CanvasPoint(x: 5, y: 0),
        );
        expect(antsPainted(antsWith(shape)), isNull, reason: 'untold: none');

        antsPainted(antsOf(standing, told));
        await tell(standing);
        expect(antsPainted(antsWith(shape)), first.shift(const Offset(5, 0)));
      });

      // 🗣️공통 2026-11-26: -Q5 read for a box with no pixels.
      test('nothing floating: the box\'s shape asked ahead and up once told, '
          'the standing one still told', () async {
        final standing = aRect(10);
        antsPainted(antsOf(standing, told));
        await tell(standing);
        final moved = aRect(50);
        final shape = AntsWithThePixels(
          region: moved,
          shown: const [],
          standing: standing,
        );

        expect(antsPainted(antsWith(shape)), first, reason: 'a beat late');
        expect(asked.containsKey(moved), isTrue, reason: 'asked ahead');
        await tell(moved);
        expect(heard, hasLength(2), reason: 'a frame is asked');
        expect(antsPainted(antsWith(shape)), second);
        expect(
          antsPainted(antsOf(standing, told)),
          first,
          reason: 'taken back: the standing one at once',
        );
      });
    });

    test('a selection gone takes its ants at once, and none asked before '
        'comes back up', () async {
      final a = aRect(10);
      final b = aRect(50);
      antsPainted(antsOf(a, told));
      await tell(a);
      antsPainted(antsOf(b, told));

      expect(antsPainted(antsOf(null, told)), isNull, reason: 'at once');
      await tell(b);
      expect(heard, hasLength(1), reason: 'b was asked before it went');
      expect(
        antsPainted(antsOf(aRect(30), told)),
        isNull,
        reason: '⛔neither the one gone nor the one asked before it',
      );
    });
  });

  test('runs refused ahead put the ants up all the same, answered as they '
      'were: waited for', () async {
    final told = antsTold(
      (_) => Future<void>.error(StateError('refused')),
    );
    final region = aRect(10);
    expect(antsPainted(antsOf(region, told)), isNull);
    await Future<void>.value();
    final waits = debugWaitsHere;

    expect(antsPainted(antsOf(region, told)), first);
    expect(debugWaitsHere, waits + 1, reason: 'asked here, as it was');
  });

  test('and refused as they were', () async {
    final told = antsTold((region) => region.askRunsAhead());
    // A point out past the reach: the engine spells no such selection.
    final past = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 2, top: 2, right: 65536, bottom: 6),
    );
    var heard = false;
    told.addListener(() => heard = true);
    expect(antsPainted(antsOf(past, told)), isNull);
    expect(await pollUntil(() => heard), isTrue, reason: 'told: refused');

    expect(
      () => antsOf(past, told).paint(
        Canvas(ui.PictureRecorder()),
        const Size(200, 200),
      ),
      throwsA(isA<GpuRefused>()),
    );
  });

  // ⛔H84 (관제 2026-11-26): a box's drag moves the selection's ants with the
  // pixels, tick by tick — nothing of the session waits for runs told.
  testWidgets('🚨a session\'s ants go round each tick\'s own region, in that '
      'tick\'s frame', (tester) async {
    await pumpTransformTool(tester);
    final gesture = await pressOnTransformLayer(
      tester,
      const Offset(330, 230),
    );
    final origin = tester.getTopLeft(find.byKey(transformToolLayerKey));
    for (final to in const [Offset(337, 236), Offset(345, 241)]) {
      await gesture.moveTo(origin + to);
      await tester.pump();
      final ants = antsOnScreen(tester);
      final region = ants.committedRegion!;
      expect(region, isNot(same(transformToolSquare)), reason: '⛔premise');
      final shown = region.pixelContours.path
          .transform(viewportTransformMatrix(ants.viewport).storage)
          .getBounds();
      final painted = pathsPainted(ants);

      expect(
        painted.any(
          (bounds) =>
              (bounds.left - shown.left).abs() < 0.01 &&
              (bounds.top - shown.top).abs() < 0.01 &&
              (bounds.right - shown.right).abs() < 0.01 &&
              (bounds.bottom - shown.bottom).abs() < 0.01,
        ),
        isTrue,
        reason: 'the tick\'s region $shown among $painted',
      );
    }
    await gesture.up();
    await tester.pump();
  });

  // The panel's ants — the idle ones under a painting tool, the selection
  // layer's under a selecting one — are up by the one it holds.
  for (final tool in [CanvasTool.brush, CanvasTool.select]) {
    testWidgets('${tool.name}: the panel\'s ants come up once the '
        'selection\'s runs are told, and go at once with it', (tester) async {
      final runs = Completer<void>();
      final commands = CanvasSelectionCommands();
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      final brush = ValueNotifier(
        BrushToolState.defaults.copyWith(tool: tool),
      );
      addTearDown(brush.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: BrushCanvasFixture.createCoordinator(
                frameKeys: frameKeys,
              ),
              canvasSize: BrushCanvasFixture.canvasSize,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              historyManager: HistoryManager(),
              brushToolState: brush,
              selectionCommands: commands,
              viewport: seedFromRender(tester, CanvasViewport()),
              // Time stands still here: the engine's answer never comes.
              runsAskedAhead: (_) => runs.future,
            ),
          ),
        ),
      );
      await tester.pump();
      SelectionAntsPainter ants() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<SelectionAntsPainter>()
          .where((ants) => ants.committed != null)
          .single;

      commands.setRegion(aRect(10));
      await tester.pump();
      await tester.pump();
      expect(ants().committedRegion, isNotNull, reason: '⛔premise');
      expect(antsPainted(ants()), isNull, reason: 'untold');

      runs.complete();
      await tester.pump();
      expect(antsPainted(ants()), isNotNull, reason: 'told');

      commands.setRegion(null);
      await tester.pump();
      await tester.pump();
      expect(antsPainted(ants()), isNull, reason: 'gone at once');
    });
  }
}
