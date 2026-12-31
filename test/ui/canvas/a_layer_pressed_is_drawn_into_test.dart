import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuScreen;

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_layers.dart' show laidPlain;
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/fx_plugins/installed_fx_plugins.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/key_chords.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/panel_sill.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/test_window.dart';
import '../../helpers/wait_window.dart' show windowBehind;

/// 🚨A LAYER PRESSED IN THE LAYER PANEL IS THE ONE DRAWN INTO — the panel,
/// the canvas and the strokes stand on the one layer of the cel (card
/// a-cel-holds-layers-of-its-own; 검증/서피스 2026-12-31: a press on another
/// layer of the same cel lit nothing and the next strokes went into the
/// layer left, and the last stroke laid down again then took a piece out of
/// the picture).
///
/// The whole app: the panel alone wrote which layer was picked and read it
/// back, and was right by itself.
void main() {
  var drawn = 0;
  opensTheEnginesScreens();
  const cut = CutId('lp-cut');
  const row = LayerId('lp-row');
  const cel = FrameId('lp-cel');
  const next = FrameId('lp-next');
  // Another cut, with a row and a cel of its own.
  const otherCut = CutId('lp-other-cut');
  const otherRow = LayerId('lp-other-row');
  const otherCel = FrameId('lp-other-cel');
  const screen = GlobalObjectKey('lp-screen');

  Cut cutOf(
    CutId id,
    LayerId row,
    List<FrameId> cels, {
    List<LayerEffect> effects = const [],
  }) => Cut(
    id: id,
    name: '$id',
    duration: defaultCutDuration,
    canvasSize: defaultCutCanvasSize,
    layers: [
      Layer(
        id: row,
        name: 'A',
        effects: effects,
        frames: [
          for (final (at, cel) in cels.indexed)
            Frame(id: cel, name: '${at + 1}', duration: 1),
        ],
        timeline: {
          for (final (at, cel) in cels.indexed)
            at: TimelineExposure.drawing(cel, length: 1),
        },
      ),
    ],
  );

  Project project(List<LayerEffect> effects) => Project(
    id: const ProjectId('lp-project'),
    name: 'Layers',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('lp-track'),
        name: 'Video Track',
        cuts: [
          cutOf(cut, row, const [cel, next], effects: effects),
          cutOf(otherCut, otherRow, const [otherCel]),
        ],
      ),
    ],
  );

  EditorSessionManager sessionOf(WidgetTester tester) => tester
      .widget<EditorWorkspace>(find.byType(EditorWorkspace))
      .session;

  /// Where the picture [key] names holds ink, on a grid.
  Set<(int, int)> inkedIn(WidgetTester tester, BrushFrameKey key) {
    final coordinator = sessionOf(tester).pixelEditing.coordinator!;
    final surface = coordinator.shownSurfaceOf(key);
    final size = surface.canvasSize;
    return {
      for (var y = 0; y < size.height; y += 4)
        for (var x = 0; x < size.width; x += 4)
          if ((surfaceRgbaInPlace(surface, x, y) ?? 0) != 0) (x, y),
    };
  }

  /// The picture of the [nth] layer of [of], the lowest the first — by the
  /// number it wears, read off the cel: the run gives each number of a cel
  /// once, so the second layer made in one is a 2 in the first test alone.
  PictureId pictureOf(WidgetTester tester, int nth, FrameId of) {
    final cels = [
      for (final cut
          in sessionOf(tester).repository.requireProject().tracks.single.cuts)
        for (final row in cut.layers) ?row.frameById(of),
    ];
    return PictureId.at(
      of,
      cels.single.layers.layers.elementAt(nth - 1).number,
    );
  }

  /// Where the [nth] layer of [of] holds ink, on a grid.
  Set<(int, int)> inkedOn(
    WidgetTester tester,
    int nth, {
    FrameId of = cel,
  }) => inkedIn(
    tester,
    BrushFrameKey(
      projectId: const ProjectId('lp-project'),
      trackId: const TrackId('lp-track'),
      cutId: of == otherCel ? otherCut : cut,
      layerId: of == otherCel ? otherRow : row,
      pictureId: pictureOf(tester, nth, of),
    ),
  );

  /// The app put away, and the screens made since [made] freed: the engine
  /// lets one go in its own time.
  Future<void> theScreensGo(WidgetTester tester, int made) async {
    await tester.pumpWidget(const SizedBox());
    expect(
      await settleAsync(
        tester,
        () => GpuScreen.debugUnfreedSince(made).isEmpty,
      ),
      isTrue,
    );
  }

  int inkOn(WidgetTester tester, int nth, {FrameId of = cel}) =>
      inkedOn(tester, nth, of: of).length;

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 8; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// A stroke as far as where the pen would lift, the pen down yet.
  Future<TestGesture> strokeDown(
    WidgetTester tester,
    Offset from,
    Offset run,
  ) async {
    final gesture = await tester.startGesture(
      visibleCanvasPoint(tester, offset: from),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    for (var step = 0; step < 4; step += 1) {
      await gesture.moveBy(run / 4);
      await tester.pump();
    }
    return gesture;
  }

  Future<void> stroke(WidgetTester tester, Offset from, Offset run) async {
    final pen = await strokeDown(tester, from, run);
    await pen.up();
    await frames(tester);
  }

  /// The canvas as the screen shows it, about its middle — where the two
  /// strokes cross, clear of their ends: the brush's ring stands where the
  /// pen was lifted.
  Future<List<int>> shown(WidgetTester tester) async {
    await theFrameIsShown(tester);
    final shot = await shotOf(tester, screen);
    final seen = Rect.fromCenter(
      center: visibleCanvasPoint(tester) * tester.view.devicePixelRatio,
      width: 150 * tester.view.devicePixelRatio,
      height: 150 * tester.view.devicePixelRatio,
    );
    return [
      for (var y = seen.top.round(); y < seen.bottom.round(); y += 1)
        for (var x = seen.left.round(); x < seen.right.round(); x += 1)
          shot.rgba[(y * shot.width + x) * 4],
    ];
  }

  /// How many pixels [a] and [b] show apart.
  int apart(List<int> a, List<int> b) => [
    for (var at = 0; at < a.length; at += 1)
      if ((a[at] - b[at]).abs() > 2) at,
  ].length;

  /// A press on the line at [at] of [of], by [hand].
  Future<void> pressLine(
    WidgetTester tester,
    List<int> at, {
    FrameId of = cel,
    PointerDeviceKind hand = PointerDeviceKind.mouse,
  }) async {
    final held = of == otherCel ? otherRow : row;
    final line = find.named(['layers-cel-row-$held-$of', ...at].join('-'));
    await tester.ensureVisible(line);
    await frames(tester);
    await tester.tap(line, kind: hand);
    await frames(tester);
  }

  /// A stroke aside goes into the [nth] layer of [of] and into none of
  /// [others].
  Future<void> drawsInto(
    WidgetTester tester,
    int nth, {
    required List<int> others,
    FrameId of = cel,
  }) async {
    expect(
      sessionOf(tester).pixelEditing.coordinator!.activeFrameKey.pictureId,
      pictureOf(tester, nth, of),
      reason: 'the canvas stands where the panel does',
    );
    final was = inkOn(tester, nth, of: of);
    final left = [for (final other in others) inkOn(tester, other, of: of)];
    // Somewhere no stroke of this file was before.
    drawn += 1;
    await stroke(
      tester,
      Offset(-100 + 40.0 * (drawn % 5), 60 + 20.0 * (drawn ~/ 5)),
      const Offset(24, 10),
    );
    expect(inkOn(tester, nth, of: of), greaterThan(was));
    expect([for (final other in others) inkOn(tester, other, of: of)], left);
  }

  setUp(() => drawn = 0);

  const across = (from: Offset(-100, 0), run: Offset(200, 0));
  const down = (from: Offset(0, -100), run: Offset(0, 200));

  /// The app on the cel, its row under [effects], the layer panel up.
  Future<void> openOn(
    WidgetTester tester, {
    List<LayerEffect> effects = const [],
    InstalledFxPlugins? plugins,
  }) async {
    final made = GpuScreen.debugMade;
    addTearDown(() => theScreensGo(tester, made));
    openTestWindow(tester, const Size(1600, 1000));
    await tester.pumpWidget(
      RepaintBoundary(
        key: screen,
        child: MaterialApp(
          home: HomePage(
            initialProject: project(effects),
            fxPlugins: plugins,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(railGroupButton('rail-L4'));
    await tester.pumpAndSettle();
    expect(find.byType(LayersPanel), findsOneWidget, reason: '⛔CONTROL');
    await tester.tap(
      inMainCanvas(
        find.byKey(const ValueKey<String>('canvas-viewport-fit')),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The app with a stroke across on the cel's first layer and one down on
  /// its second, which is stood on.
  Future<EditorSessionManager> open(WidgetTester tester) async {
    await openOn(tester);
    await stroke(tester, across.from, across.run);
    final session = sessionOf(tester)..celLayers.add(row, cel);
    await frames(tester);
    await stroke(tester, down.from, down.run);
    expect(inkOn(tester, 1), greaterThan(0), reason: '⛔CONTROL');
    expect(inkOn(tester, 2), greaterThan(0), reason: '⛔CONTROL');
    return session;
  }

  // 🗣️The canvas handed its pen's painter to a row it was not of, and every
  // test of a row under a chain called the painter by hand: what the app
  // names it was asked by none (관제 2026-12-31).
  for (final (:under, :effects) in [
    (under: 'nothing', effects: const <LayerEffect>[]),
    (under: 'nothing, of a linked cut', effects: const <LayerEffect>[]),
    (
      under: 'a lens blur',
      effects: [
        LayerEffect.defaults(
          id: const EffectId('lens'),
          kind: EffectKind.cameraLensBlur,
        ).withParameter('blurRadius', EffectParameter(value: 6)),
      ],
    ),
    (under: 'a plugin', effects: [shiftingFxPluginLayerEffect()]),
  ]) {
    for (final layers in [1, 2]) {
      testWidgets('🎯a stroke shows before the pen lifts and stays as it '
          'lands: a row under $under, layers in its cel: $layers', (
        tester,
      ) async {
        await openOn(
          tester,
          effects: effects,
          plugins: await installedShiftingFxPlugin(tester),
        );
        final session = sessionOf(tester);
        if (layers == 2) {
          session.celLayers.add(row, cel);
          await frames(tester);
          await pressLine(tester, [0]);
        }
        final linked = under.endsWith('linked cut');
        if (linked) {
          session.cutVerbs
            ..duplicateActiveCut()
            ..convertActiveCutToLinked(cut);
          await tester.pumpAndSettle();
        }
        final into = session.pixelEditing.coordinator!.activeFrameKey;
        expect(
          (
            into.cutId == cut,
            session.layerVerbs.isLayerLinked(into.layerId),
            into.pictureId.number,
          ),
          (!linked, linked, 1),
          reason: '⛔CONTROL',
        );
        expect(
          theCanvasRowRunsAPlugin(tester),
          under == 'a plugin',
          reason: '⛔CONTROL',
        );
        final before = await shown(tester);

        final pen = await strokeDown(tester, across.from, across.run);
        // The engine puts a step up in its own time: seen as it comes, and
        // all of it once two looks are alike.
        var down = before;
        expect(
          await settleAsync(
            tester,
            step: const Duration(milliseconds: 16),
            () async {
              final was = down;
              down = await shown(tester);
              return apart(before, down) > 100 && apart(was, down) == 0;
            },
          ),
          isTrue,
          reason: 'the stroke is seen, the pen down yet',
        );

        await pen.up();
        await frames(tester);
        expect(apart(down, await shown(tester)), 0);
        expect(inkedIn(tester, into), isNotEmpty);
      });
    }
  }

  for (final hand in [
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.touch,
  ]) {
    testWidgets('🎯a press on another layer of the same cel is what the next '
        'stroke goes into, by ${hand.name}', (tester) async {
      await open(tester);
      await pressLine(tester, [0], hand: hand);
      await drawsInto(tester, 1, others: [2]);
      await pressLine(tester, [1], hand: hand);
      await drawsInto(tester, 2, others: [1]);
    });
  }

  for (final whole in [false, true]) {
    testWidgets('🎯a pen right behind the press, no frame between, goes into '
        'the layer pressed${whole ? ', up again before one' : ''}', (
      tester,
    ) async {
      await open(tester);
      for (final (nth, at, other) in [(1, 0, 2), (2, 1, 1)]) {
        final was = inkOn(tester, nth);
        final left = inkedOn(tester, other);
        await tester.tap(
          find.named('layers-cel-row-$row-$cel-$at'),
          kind: PointerDeviceKind.mouse,
        );
        final pen = await tester.startGesture(
          visibleCanvasPoint(tester, offset: Offset(-60 + 40.0 * at, 60)),
          kind: PointerDeviceKind.stylus,
        );
        for (var step = 0; step < 4; step += 1) {
          await pen.moveBy(const Offset(6, 4));
          if (!whole) {
            await tester.pump();
          }
        }
        await pen.up();
        await frames(tester);
        expect(inkOn(tester, nth), greaterThan(was), reason: '$nth');
        expect(inkedOn(tester, other), left, reason: 'not $other');
      }
    });
  }

  // 상담 2026-12-31: a box asks as it is confirmed which cels it lands on.
  // It goes along to the layer pressed as to any cel walked to, its numbers
  // kept and the one left as it was (F-164, 유저: 「편집중 그대로 유지」).
  testWidgets('🎯a box open as another layer is pressed goes along to it, and '
      'moves that one alone', (tester) async {
    await open(tester);
    await pressLine(tester, [0]);
    final one = inkedOn(tester, 1);
    final two = inkedOn(tester, 2);
    await pressCtrl(tester, LogicalKeyboardKey.keyT);
    final commands = tester
        .widget<CanvasSelectionLayer>(find.byType(CanvasSelectionLayer).first)
        .selectionCommands!;
    commands.beginTransform();
    await tester.pumpAndSettle();
    expect(commands.transformActive, isTrue, reason: '⛔CONTROL');
    commands.editTransformValues((now) => now.copyWith(tx: 20));
    await tester.pumpAndSettle();

    await pressLine(tester, [1]);
    expect(commands.transformActive, isTrue, reason: 'the box is kept');
    await windowBehind(tester, () async => commands.applyTransform());
    await tester.pumpAndSettle();
    await frames(tester);
    expect(inkedOn(tester, 1), one);
    expect(inkedOn(tester, 2), {for (final (x, y) in two) (x + 20, y)});
  });

  testWidgets('🎯and in a folder, and out of it', (tester) async {
    final session = await open(tester);
    session.celLayers.folder(
      (row: row, cel: cel, at: const [0]),
      laying: laidPlain,
    );
    await frames(tester);
    await pressLine(tester, [0, 0]);
    await drawsInto(tester, 1, others: [2]);
    await pressLine(tester, [1]);
    await drawsInto(tester, 2, others: [1]);
  });

  testWidgets('🎯and after another cel, and another cut, was gone to: each '
      'cel is stood on where it was pressed', (tester) async {
    final session = await open(tester);
    await pressLine(tester, [0]);

    session.selectFrameIndex(1);
    await frames(tester);
    session.celLayers.add(row, next);
    await frames(tester);
    await pressLine(tester, [0], of: next);
    await drawsInto(tester, 1, others: [2], of: next);
    await pressLine(tester, [1], of: next);
    await drawsInto(tester, 2, others: [1], of: next);

    session.selectFrameIndex(0);
    await frames(tester);
    await drawsInto(tester, 1, others: [2]);
    await pressLine(tester, [1]);
    await drawsInto(tester, 2, others: [1]);

    session.selectCut(otherCut);
    await frames(tester);
    session.celLayers.add(otherRow, otherCel);
    await frames(tester);
    await pressLine(tester, [0], of: otherCel);
    await drawsInto(tester, 1, others: [2], of: otherCel);

    session.selectCut(cut);
    await frames(tester);
    session.selectFrameIndex(0);
    await frames(tester);
    await drawsInto(tester, 2, others: [1]);
    await pressLine(tester, [0]);
    await drawsInto(tester, 1, others: [2]);
  });

  testWidgets('🎯and on a cel the playhead is not on, where every cel is '
      'listed', (tester) async {
    final session = await open(tester);
    session.selectFrameIndex(1);
    await frames(tester);
    session.celLayers.add(row, next);
    await frames(tester);
    await pickPanelSetting(tester, 'layers', 'layers-view');
    await pressLine(tester, [0]);
    await theMoveLands(tester, session);
    expect(session.currentFrameIndex, 0);
    await drawsInto(tester, 1, others: [2]);
    await pressLine(tester, [0], of: next);
    await theMoveLands(tester, session);
    await drawsInto(tester, 1, others: [2], of: next);
    await pressLine(tester, [1], of: next);
    await drawsInto(tester, 2, others: [1], of: next);
  });

  testWidgets('🎯the last stroke laid down again on the layer pressed takes '
      'nothing from the picture', (tester) async {
    await open(tester);
    final before = await shown(tester);
    final (one, two) = (inkedOn(tester, 1), inkedOn(tester, 2));
    await pressLine(tester, [0]);
    expect(apart(await shown(tester), before), 0);

    // The stroke down, laid on the layer across now: under itself.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await frames(tester);
    expect(inkedOn(tester, 2), two);
    expect(inkedOn(tester, 1), one.union(two), reason: 'both strokes, whole');
    // Its soft edges lie over their like and are darker for it; nothing is
    // lighter, as where ink is gone.
    final after = await shown(tester);
    expect(
      [
        for (final (at, was) in before.indexed)
          if (after[at] > was + 2) at,
      ],
      isEmpty,
    );
  });

  testWidgets('🎯a stroke taken back while another layer is stood on leaves '
      'that one whole, and comes back with it', (tester) async {
    final session = await open(tester);
    final two = inkOn(tester, 2);
    // A step lands once its pictures are read.
    Future<void> step(void Function() taken, {required int leaves}) async {
      taken();
      expect(await settleAsync(tester, () => inkOn(tester, 2) == leaves), true);
      await frames(tester);
    }

    final both = await shown(tester);
    await step(session.undo, leaves: 0);
    final across = await shown(tester);
    expect(apart(across, both), greaterThan(0), reason: '⛔CONTROL');
    await step(session.redo, leaves: two);
    expect(apart(await shown(tester), both), 0);

    await pressLine(tester, [0]);
    await step(session.undo, leaves: 0);
    expect(apart(await shown(tester), across), 0);
    await pressLine(tester, [0]);
    await step(session.redo, leaves: two);
    expect(apart(await shown(tester), both), 0);

  });
}
