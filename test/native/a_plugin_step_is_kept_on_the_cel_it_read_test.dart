import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/models/fx_plugin_run.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/composite_tree_plan.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/gpu_fx_plugin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/pixel_marks.dart' show keysKeeping;
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/a_plugin_that_shifts.dart';
import '../helpers/a_row_laid_on_the_engine.dart';
import '../helpers/fx_plugin_file.dart';

/// 🚨★A PLUG-IN'S STEP IS KEPT ON THE CEL IT READ, where the cel is all it
/// read (float-warp-resamples-in-the-c-engine (2) ⓒ, 관제 2026-11-11):
/// what it made lies in the engine's pool, counted with every tile there
/// (the memory census's `tileImages`; ↩️a picture the app held till
/// 2026-11-15, a census row of its own) — and what a hand holds over the
/// cel goes into what it reads, so the cel alone is not that input.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const side = 128;
  const canvas = CanvasSize(width: side, height: side);
  final origin = TileCoord(x: 0, y: 0);
  late GpuComposite composite;
  late EngineLetters letters;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
  });
  tearDownAll(() {
    composite.free();
  });

  /// A surface of one tile, [rgba] at [at] and clear elsewhere.
  BitmapSurface oneTile((int, int) at, List<int> rgba) {
    final pixels = Uint8List(side * side * 4)
      ..setAll((at.$2 * side + at.$1) * 4, rgba);
    return BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {origin: BitmapTile(size: side, pixels: pixels)},
    );
  }

  ResolvedLayerEffect through(ShiftingFxPlugin runner) => ResolvedLayerEffect(
    kind: EffectKind.plugin,
    plugin: shiftingFxPluginDescription,
    values: const [],
    run: fxPluginRunOf(runner),
  );

  test("what a step kept lies in the engine's pool: a slot a tile it "
      'made', () async {
    final cel = oneTile((3, 3), const [200, 10, 10, 255]);
    final ledger = EngineTileLedger(appGpuEngine);
    addTearDown(ledger.pool.free);
    expect(ledger.slotCount, 0, reason: '⛔premise: a ledger of no tile');

    await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      [through(ShiftingFxPlugin(by: 0))],
      ledger: ledger,
    );

    expect(
      ledger.slotCount,
      2,
      reason: "the cel's one tile, and the one its step made",
    );
    // Held to here: what its step kept goes when it does.
    expect(cel.tiles, hasLength(1));
  });

  test('what a hand holds over the cel is read too: the step runs again '
      'over it', () async {
    final cel = oneTile((3, 3), const [200, 10, 10, 255]);
    final runner = ShiftingFxPlugin(by: 0);
    final effects = [through(runner)];
    await aRowLaidOnTheEngine(composite, letters, cel, effects);
    expect(runner.renders, 1, reason: '⛔premise: run over the cel');

    final float = oneTile((9, 9), const [10, 200, 10, 255]);
    await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      effects,
      held: [EngineHeld(lineage: float, tiles: float.tiles)],
    );

    expect(runner.renders, 2);
    expect(
      runner.lastInput.sublist((9 * side + 9) * 4, (9 * side + 9) * 4 + 4),
      [10, 200, 10, 255],
      reason: 'what the hand holds, read',
    );
  });

  // 🗣️I-213 ⑦: the colours a screen keeps of the cel are keyed before the
  // step reads it (`EngineTiles.keyedBy`) — another input than the cel's.
  test('what a screen keys the cel by first is read too: the step runs '
      'again over it', () async {
    final cel = oneTile((3, 3), const [200, 10, 10, 255]);
    final runner = ShiftingFxPlugin(by: 0);
    final effects = [through(runner)];
    await aRowLaidOnTheEngine(composite, letters, cel, effects);
    expect(runner.renders, 1, reason: '⛔premise: run over the cel');

    await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      effects,
      keyedBy: keysKeeping(const [0x00FF00]),
    );

    expect(runner.renders, 2);
    expect(
      runner.lastInput[(3 * side + 3) * 4 + 3],
      0,
      reason: 'the red the screen keeps none of, read emptied',
    );
  });

  test('a step kept on the cel is laid as it was made', () async {
    final cel = oneTile((3, 3), const [200, 10, 10, 255]);
    final runner = ShiftingFxPlugin(by: 1);
    final effects = [through(runner)];
    final made = await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      effects,
    );
    expect(
      made,
      isNot(await aRowLaidOnTheEngine(composite, letters, cel, const [])),
      reason: '⛔liveness: the plugin moves the cel',
    );

    final kept = await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      effects,
    );

    expect(runner.renders, 1, reason: '⛔premise: kept, not run again');
    expect(kept, made);
  });

  // 🚨THE PLACE IS THE PEN'S FRAME'S, AND WHAT IS IN IT ANY RECORDING'S TO
  // READ (`FxPluginStages._keptSteps`; card a-stroke-step-reads-back-and-
  // pictures-each-tile-it-moved, 2026-11-13). One that asks under another
  // sample runs its own and takes nothing — pinned where the routes are
  // (`a_frame_that_waits_for_its_plugins_holds_its_picture_test`).
  test('a recording that is not of the pen\'s frame reads the step kept '
      'under the sample it asks with: it runs none', () async {
    final cel = oneTile((3, 3), const [200, 10, 10, 255]);
    final runner = ShiftingFxPlugin(by: 1);
    final effects = [through(runner)];
    final made = await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      effects,
    );
    expect(runner.renders, 1, reason: '⛔premise: run, and kept');

    final ahead = await aRowLaidOnTheEngine(
      composite,
      letters,
      cel,
      effects,
      ofThePensFrame: false,
    );

    expect(runner.renders, 1);
    expect(ahead, made);
  });

  // 🚨Card the-first-stroke-on-a-frame-come-to-runs-its-plugins-once ②
  // (관제 2026-11-25 07:3x · 07:4x): a write of a stroke asks the pen's
  // frame's step of a cel no step is kept on — run since the last, over
  // what changed alone, its picture held to a whole run's.
  group("a write on the pen's frame runs its device plug-in since the "
      'last (FxPluginStages._sinceTheLast)', () {
    const across = 3;
    const down = 2;
    const wide = CanvasSize(width: across * side, height: down * side);
    final blur = fxPluginDescriptionOf(
      'a.blur',
      params: [
        {
          'id': 'radius',
          'kind': 'number',
          'label': 'radius',
          'default': 0,
          'min': 0,
          'max': 64,
        },
      ],
    );
    final invert = fxPluginDescriptionOf('a.invert');

    /// A tile each pixel of which is its own, by [seed] — half-seen at
    /// the least.
    BitmapTile tileOf(int seed) => BitmapTile(
      size: side,
      pixels: Uint8List.fromList([
        for (var i = 0; i < side * side * 4; i += 1)
          if (i % 4 == 3)
            128 | (i * 7 + seed) & 127
          else
            (i * 31 + seed * 97) & 255,
      ]),
    );
    final first = {
      for (var y = 0; y < down; y += 1)
        for (var x = 0; x < across; x += 1)
          TileCoord(x: x, y: y): tileOf(x + y * across),
    };
    BitmapSurface celOf(Map<TileCoord, BitmapTile> tiles) =>
        BitmapSurface(canvasSize: wide, tileSize: side, tiles: tiles);

    /// The fixture [name]'s plug-in on this device as [description] has
    /// it, at [values], worn at a place of its own, [at].
    ({_Told runner, ResolvedLayerEffect effect}) wearing(
      String name,
      FxPluginDescription description,
      List<double> values,
      String at,
    ) {
      final (:plugin, :refusal) = GpuFxPlugin.open(
        fxPluginExample(name),
        description,
        cut: true,
      );
      expect(refusal, isNull);
      addTearDown(plugin!.close);
      final runner = _Told(plugin);
      return (
        runner: runner,
        effect: ResolvedLayerEffect(
          kind: EffectKind.plugin,
          plugin: description,
          values: values,
          worn: (
            owner: const LayerId('row'),
            effect: EffectId(at),
            wearer: const LayerId('row'),
          ),
          run: fxPluginRunOf(runner),
        ),
      );
    }

    test('over the tiles the write changed, within its reach of them — '
        "laid over what the last made, a whole run's picture", () async {
      final (:runner, :effect) = wearing('blur', blur, [3], 'blur');
      final last = celOf(first);
      final before = await aRowLaidOnTheEngine(
        composite,
        letters,
        last,
        [effect],
      );
      expect(runner.told, [null], reason: '⛔premise: the first run, whole');

      // Beside the tile laid (0, 0): the blur reads it across their seam.
      final written = {...first, TileCoord(x: 1, y: 0): tileOf(40)};
      final made = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [effect],
      );

      expect(runner.told, [
        null,
        (changed: (firstX: 1, lastX: 1, firstY: 0, lastY: 0), far: 3),
      ]);
      expect(
        runner.made.last,
        hasLength(lessThan(runner.made.first.length)),
        reason: 'run over what changed alone',
      );
      expect(last.tiles, first, reason: '⛔premise: the last is held');
      expect(made, isNot(before), reason: '⛔liveness: the write is seen');
      final (runner: _, effect: anew) = wearing('blur', blur, [3], 'anew');
      final whole = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [anew],
      );
      expect(made, whole);
    });

    test('the tiles it does not draw again are what the last made',
        () async {
      final (:runner, :effect) = wearing('blur', blur, [3], 'blur');
      final last = celOf(first);
      await aRowLaidOnTheEngine(composite, letters, last, [effect]);

      // Far from the tile laid (0, 0): the blur does not reach it.
      final written = {...first, TileCoord(x: 2, y: 1): tileOf(40)};
      final made = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [effect],
      );

      expect(
        runner.made.last,
        isNot(contains(TileCoord(x: 0, y: 0))),
        reason: '⛔premise: the tile laid is not drawn again',
      );
      expect(last.tiles, first, reason: '⛔premise: the last is held');
      final (runner: _, effect: anew) = wearing('blur', blur, [3], 'anew');
      final whole = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [anew],
      );
      expect(made, whole);
    });

    test('as far round the tiles the write changed as the effects before '
        'it paint past them', () async {
      final blurred = ResolvedLayerEffect(
        kind: EffectKind.blur,
        values: [
          for (final spec in EffectKind.blur.parameters)
            switch (spec.id) {
              'blurriness' => 6,
              'blurDimensions' => 0,
              _ => spec.defaultValue,
            },
        ],
      );
      final (:runner, :effect) = wearing('invert', invert, [], 'invert');
      final last = celOf(first);
      await aRowLaidOnTheEngine(composite, letters, last, [blurred, effect]);

      final written = {...first, TileCoord(x: 1, y: 0): tileOf(40)};
      final made = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [blurred, effect],
      );

      expect(
        runner.told.last,
        (changed: (firstX: 0, lastX: 2, firstY: -1, lastY: 1), far: 0),
        reason: 'a tile round the one written: the blur paints past it',
      );
      expect(last.tiles, first, reason: '⛔premise: the last is held');
      final (runner: _, effect: anew) = wearing('invert', invert, [], 'anew');
      final whole = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [blurred, anew],
      );
      expect(made, whole);
    });

    test('a write after the pen came back to a cel its step was kept on — '
        'an undo — runs since that cel', () async {
      final (:runner, :effect) = wearing('blur', blur, [3], 'blur');
      final last = celOf(first);
      await aRowLaidOnTheEngine(composite, letters, last, [effect]);
      final undone = celOf({...first, TileCoord(x: 2, y: 1): tileOf(40)});
      await aRowLaidOnTheEngine(composite, letters, undone, [effect]);
      await aRowLaidOnTheEngine(composite, letters, last, [effect]);
      expect(runner.told, hasLength(2), reason: '⛔premise: back, not run');

      final written = {...first, TileCoord(x: 1, y: 0): tileOf(41)};
      final made = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [effect],
      );

      expect(
        runner.told.last,
        (changed: (firstX: 1, lastX: 1, firstY: 0, lastY: 0), far: 3),
        reason: 'what changed since the cel it came back to alone',
      );
      expect(last.tiles, first, reason: '⛔premise: the last is held');
      final (runner: _, effect: anew) = wearing('blur', blur, [3], 'anew');
      final whole = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [anew],
      );
      expect(made, whole);
    });

    test('a write that changes no tile takes what the last made: its '
        'plug-in is not run', () async {
      final (:runner, :effect) = wearing('invert', invert, [], 'invert');
      final last = celOf(first);
      final made = await aRowLaidOnTheEngine(
        composite,
        letters,
        last,
        [effect],
      );

      final again = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf({...first}),
        [effect],
      );

      expect(runner.told, [null]);
      expect(again, made);
      expect(last.tiles, first, reason: '⛔premise: the last is held');
    });

    test("a plug-in over another's picture is run since its last over the "
        'tiles that one drew again', () async {
      final (runner: blurs, effect: blurred) = wearing(
        'blur',
        blur,
        [3],
        'under',
      );
      final (runner: inverts, effect: inverted) = wearing(
        'invert',
        invert,
        [],
        'over',
      );
      final last = celOf(first);
      await aRowLaidOnTheEngine(composite, letters, last, [blurred, inverted]);
      expect(inverts.told, [null], reason: '⛔premise: the first run, whole');

      final written = {...first, TileCoord(x: 1, y: 0): tileOf(41)};
      final made = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [blurred, inverted],
      );

      expect(
        blurs.told.last,
        (changed: (firstX: 1, lastX: 1, firstY: 0, lastY: 0), far: 3),
      );
      expect(blurs.made.last, {
        for (var y = -1; y <= 1; y += 1)
          for (var x = 0; x <= 2; x += 1) TileCoord(x: x, y: y),
      }, reason: 'a tile round the one written, inside its picture');
      expect(last.tiles, first, reason: '⛔premise: the last is held');
      expect(
        inverts.told.last?.changed,
        (firstX: 0, lastX: 2, firstY: -1, lastY: 1),
        reason: 'the tiles the blur drew again',
      );
      final (runner: _, effect: blurredAnew) = wearing(
        'blur',
        blur,
        [3],
        'under anew',
      );
      final (runner: _, effect: invertedAnew) = wearing(
        'invert',
        invert,
        [],
        'over anew',
      );
      final whole = await aRowLaidOnTheEngine(
        composite,
        letters,
        celOf(written),
        [blurredAnew, invertedAnew],
      );
      expect(made, whole);
    });
  });
}

/// [build] as a row's chain runs it, what each of its runs was told
/// since ([FxPluginSince]) kept, and the tiles each made.
final class _Told implements FxPluginRunner {
  _Told(this.build);

  final FxPluginRunner build;
  final List<FxPluginSince?> told = [];
  final List<Set<TileCoord>> made = [];

  @override
  Future<void>? get toCome => build.toCome;

  @override
  bool get readsTheMoment => build.readsTheMoment;

  @override
  int? reach(Float64List values, FxPluginMoment moment) =>
      build.reach(values, moment);

  @override
  Future<FxPluginMade?> render({
    required FxPluginInput input,
    required Float64List values,
    required FxPluginMoment moment,
    FxPluginSince? since,
  }) async {
    told.add(since);
    final drawn = await build.render(
      input: input,
      values: values,
      moment: moment,
      since: since,
    );
    made.add({...?drawn?.tiles.keys});
    return drawn;
  }

  @override
  void close() => build.close();

  @override
  bool get closed => build.closed;
}
