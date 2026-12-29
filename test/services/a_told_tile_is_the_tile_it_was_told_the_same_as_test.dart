import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_tile_cache_key.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/cache_invalidation_executor.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/commands/brush_stroke_history_command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/undo_surface_snapshot.dart';

import '../helpers/poll_until.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🚨★A TILE TOLD THE SAME AS THE ONE IT LANDED ON IS THAT ONE (관제
/// 2026-11-24, card the-start-of-every-stroke-stalls-on-the-galaxy-tab ③-1):
/// pen-up hands the cel the tiles the stroke's steps put, their ink to be
/// told (③-2). Told, one the same as the tile under it is that tile's pixels
/// held twice, and one with no ink left is a tile of nothing — so the cel
/// takes the picture a compared landing would have left (「Same → 원래 객체 ·
/// Cleared → 버림」), and the step whose after it was takes it with the cel:
/// the bill drops by what the two share again, and the handed tile is held
/// by nobody. ㉠ No step is made of it, and only the top step, with nothing
/// undone above it, takes it — the one place its after is nobody else's
/// before.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvasSize = CanvasSize(width: 384, height: 256);
  const tileSize = 128;
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );
  final wall = canvasSize.pasteboardAt(PasteboardReach.whole);

  /// Inked, its ink's box not known yet — a stroke's not told; the eraser
  /// takes a bare part of it: told the same as it was. ⚠️Known, it would
  /// not be handed over (🗣️F-666 ③: the eraser meets none of its ink).
  final bare = TileCoord(x: 0, y: 0);

  /// Inked; the eraser takes part of the ink: ink of its own.
  final cut = TileCoord(x: 1, y: 0);

  /// One dot; the eraser takes all of it: no ink left.
  final wiped = TileCoord(x: 2, y: 0);

  /// Nothing under; the eraser crosses it and hands nothing over there —
  /// an eraser adds no ink, so where the cel holds no tile it leaves the
  /// cel as it was (🗣️F-666). ↩️It was handed over and told the same as
  /// none.
  final paper = TileCoord(x: 1, y: 1);

  BrushDab dab(
    double x,
    double y, {
    required int sequence,
    double size = 20,
    double hardness = 1,
    int color = 0xD0994411,
  }) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: color,
    size: size,
    opacity: 1,
    flow: 1,
    hardness: hardness,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: sequence,
  );

  /// A band of ink across [bare] and [cut], and a dot on [wiped] — [bare]'s
  /// box not said.
  BitmapSurface painted() {
    final surface = materializeBrushDabSequenceOnBitmapSurface(
      surface: BitmapSurface(canvasSize: canvasSize, tileSize: tileSize),
      sequence: BrushDabSequence([
        for (var i = 0; i < 9; i += 1)
          dab(18.5 + i * 22.0, 40.5, size: 34, hardness: 0.45, sequence: i),
        dab(300.5, 60.5, size: 10, sequence: 9),
      ]),
    ).surface;
    final pixels = surface.tileAt(bare)!.pixels;
    return surface.putTiles([
      (coord: bare, tile: BitmapTile(size: tileSize, pixels: pixels)),
    ]);
  }

  /// Whole strength: an eraser takes as much as its colour's alpha says.
  List<BrushDab> eraser() => [
    dab(60.5, 110.5, sequence: 1, color: 0xFF000000),
    dab(150.5, 40.5, sequence: 2, color: 0xFF000000),
    dab(300.5, 60.5, size: 40, sequence: 3, color: 0xFF000000),
    dab(200.5, 200.5, sequence: 4, color: 0xFF000000),
  ];

  /// An eraser over part of [cut]'s ink alone: every tile it hands over is
  /// told ink of its own.
  List<BrushDab> nibble() => [dab(150.5, 40.5, sequence: 1, color: 0xFF000000)];

  /// An eraser over all the ink there is: nothing is left of the cel.
  List<BrushDab> wipe() => [
    dab(192.5, 64.5, size: 600, sequence: 1, color: 0xFF000000),
  ];

  /// An eraser over [bare]'s bare part alone: each tile it hands over is
  /// told the same.
  List<BrushDab> miss() => [dab(60.5, 110.5, sequence: 1, color: 0xFF000000)];

  /// A dot in the colour of the dot on [wiped], within it.
  List<BrushDab> again() => [
    dab(300.5, 60.5, size: 4, sequence: 1, color: 0xFF994411),
  ];

  /// [dabs] laid over [base] as the canvas draws them, and the tiles
  /// pen-up hands over — each the one its step put, or, where no step was
  /// [everShown] (a stroke over before its first frame), the one pen-up puts
  /// as its last.
  List<PromotedStrokeTile> laidOver(
    BitmapSurface base,
    List<BrushDab> dabs, {
    required bool everShown,
    required BrushBlendMode mode,
  }) {
    final erase = mode == BrushBlendMode.erase;
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: wall,
      tileSize: tileSize,
    );
    final region = stroke.blendFrom(dabs, from: 0);
    final shown = <TileCoord, ({BitmapTile tile, int revision})>{};
    for (final coord in everShown
        ? region?.toTileCoords(tileSize: tileSize) ?? const <TileCoord>{}
        : const <TileCoord>{}) {
      final tile = stroke.preBlendedOverlayTile(
        tileX: coord.x,
        tileY: coord.y,
        base: base,
        mode: mode,
        erase: erase,
      );
      if (tile != null) {
        shown[coord] = (tile: tile.landed, revision: tile.revision);
      }
    }
    final promoted = stroke.promoteStrokeTiles(
      base: base,
      mode: mode,
      erase: erase,
      dabs: dabs,
      shown: shown,
    );
    stroke.clear();
    return promoted;
  }

  /// A cel standing at [painted], with its history; [dabs]' tiles handed
  /// over, and its step made — not yet taken.
  ({
    BrushFrameEditingCoordinator coordinator,
    BrushFrameStore store,
    HistoryManager history,
    BitmapSurface base,
    Map<TileCoord, BitmapTile> handed,
    BrushStrokeHistoryCommand stroke,
    _Invalidations invalidated,
  })
  scene({
    List<BrushDab> Function()? dabs,
    bool everShown = true,
    BrushBlendMode mode = BrushBlendMode.erase,
    BitmapSurface? over,
  }) {
    final store = BrushFrameStore();
    final coordinator = BrushFrameEditingCoordinator(
      initialFrameKey: key,
      frameStore: store,
      sessionStore: BrushFrameEditSessionStore(canvasSize: canvasSize),
      historyPolicy: const BrushHistoryPolicy(),
    );
    final base = over ?? painted();
    // Its bytes here: what the bill weighs (`BitmapTile.ownBytes`).
    theCopiesComeOf([base]);
    coordinator.restoreSurfaceSnapshot(key, base);
    final laid = (dabs ?? eraser)();
    final promoted = laidOver(base, laid, everShown: everShown, mode: mode);
    final invalidated = _Invalidations();
    final stroke = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      cacheInvalidationSink: invalidated,
      strokeData: BrushStrokeCommitData(
        sourceDabs: laid,
        blendMode: mode,
        promotedBase: base,
        promotedTiles: [
          for (final one in promoted) (coord: one.coord, tile: one.tile),
        ],
      ),
    )!;
    return (
      coordinator: coordinator,
      store: store,
      history: HistoryManager(),
      base: base,
      handed: {for (final one in promoted) one.coord: one.tile},
      stroke: stroke,
      invalidated: invalidated,
    );
  }

  /// Every tile handed over, told.
  Future<void> told(Map<TileCoord, BitmapTile> handed) async {
    await patiently(
      Future.wait([for (final tile in handed.values) ?tile.inkTold]),
    );
    // What waited on the same answer has heard it.
    await pumpEventQueue();
  }

  /// How many of the cel's and its step's holds have [tile] at [at]: the
  /// session as it is kept — its picture and the last edit's two —, the
  /// baked truth, its display cache, and the two halves of the step.
  ///
  /// ⚠️The session read as kept, not asked for: asked, a session that
  /// still held the handed tiles would be seeded again from the store
  /// (`BrushFrameEditingCoordinator._storeMovedPast`) and hide them.
  int holdersOf(
    BitmapTile tile,
    TileCoord at, {
    required BrushFrameEditingCoordinator coordinator,
    required BrushFrameStore store,
    required BrushStrokeHistoryCommand stroke,
  }) {
    final session = coordinator.sessionStore.sessionOrNull(key)?.canvasState;
    return [
          session?.currentSurface.tileAt(at),
          session?.lastEdit?.beforeSurface.tileAt(at),
          session?.lastEdit?.afterSurface.tileAt(at),
          store.displayCacheOrNull(key)?.previewSurface.tileAt(at),
          stroke.surfaces?.before.heldHere?.tileAt(at),
          stroke.surfaces?.after.heldHere?.tileAt(at),
        ].where((held) => identical(held, tile)).length +
        (store.holdsTile(at, tile) ? 1 : 0);
  }

  Map<TileCoord, Uint8List> bytesOf(BitmapSurface surface) => {
    for (final MapEntry(:key, :value) in surface.tiles.entries)
      key: value.pixels,
  };

  // 🗣️브러시/렌더링 2026-12-19 (card the-ui-isolate-still-waits-for-the-
  // gpu-in-places ②b): what no step showed is handed over as what one did —
  // and is so from the moment the pen is up, before the GPU has told.
  for (final (name, dabs) in [('a part', eraser), ('all of it', wipe)]) {
    test('🚨before it is told, a stroke no step of which was shown weighs in '
        'the history and shows on its cel as one whose steps were — and the '
        'same once told: an eraser over $name of the ink', () async {
      final met = <bool, List<Object>>{};
      for (final everShown in [true, false]) {
        final (
          :coordinator,
          store: _,
          :history,
          base: _,
          :handed,
          :stroke,
          invalidated: _,
        ) = scene(dabs: dabs, everShown: everShown);
        history.execute(stroke);
        expect(
          handed.values.map((tile) => tile.inkTold),
          everyElement(isNotNull),
          reason: '⛔premise: not told yet (shown: $everShown)',
        );
        List<Object> standing() => [
          history.retainedBytes,
          coordinator.currentSurfaceOf(key).showsSomethingNow,
          [for (final at in handed.keys) '$at']..sort(),
        ];
        final before = standing();
        await told(handed);
        met[everShown] = [before, standing()];
      }
      expect(met[false], met[true]);
      final [before as List, after as List] = met[false]!;
      expect(before[1], isTrue, reason: 'till told, as under the pen');
      expect(after[1], dabs != wipe, reason: 'LIVENESS: told, none is left');
    });
  }

  for (final (inOneStep, everShown) in [
    (false, true),
    (true, true),
    (false, false),
  ]) {
    test('told, the cel and its step take the picture a compared landing '
        'would have left: the same bytes, the bill down by the tile shared '
        'again, and each handed tile it let go of held by nobody'
        '${inOneStep ? ' — the stroke the second write of its step' : ''}'
        '${everShown ? '' : ' — of a stroke no step of which was shown'}',
        () async {
      final (
        :coordinator,
        :store,
        :history,
        :base,
        :handed,
        :stroke,
        :invalidated,
      ) = scene(everShown: everShown);
      expect(
        handed.keys.toSet(),
        {bare, cut, wiped},
        reason: '⛔premise: each answer is asked of a tile handed over',
      );
      expect(handed, isNot(contains(paper)), reason: 'F-666: none there');
      if (inOneStep) {
        history.executeAsOneStep('Draw on a new frame', [_Mark(), stroke]);
      } else {
        history.execute(stroke);
      }
      final taken = coordinator.currentSurfaceOf(key);
      for (final MapEntry(key: at, value: tile) in handed.entries) {
        expect(
          identical(taken.tileAt(at), tile),
          isTrue,
          reason: '⛔premise: $at is the tile handed over',
        );
      }
      final billed = history.retainedBytes;
      for (final at in [bare, wiped]) {
        expect(
          holdersOf(
            handed[at]!,
            at,
            coordinator: coordinator,
            store: store,
            stroke: stroke,
          ),
          greaterThan(0),
          reason: '⛔premise: $at is held before it is told',
        );
      }
      invalidated.clear();

      await told(handed);

      // Read before anything asks the cel: asked, a session left on the
      // handed tiles would be seeded again and hide them ([holdersOf]).
      final kept = coordinator.sessionStore.sessionOrNull(key)?.canvasState;
      final heldStill = {
        for (final at in [bare, wiped])
          at: holdersOf(
            handed[at]!,
            at,
            coordinator: coordinator,
            store: store,
            stroke: stroke,
          ),
      };

      final now = coordinator.currentSurfaceOf(key);
      expect(identical(now, taken), isFalse, reason: 'the cel took another');
      expect(
        identical(kept?.currentSurface, now),
        isTrue,
        reason: 'the session took it with them, not at the next ask',
      );
      expect(
        identical(now.tileAt(bare), base.tileAt(bare)),
        isTrue,
        reason: 'told the same as the tile it landed on: that tile',
      );
      expect(now.tileAt(wiped), isNull, reason: 'told no ink is left: none');
      expect(now.tileAt(paper), isNull, reason: 'handed nothing: none');
      expect(
        identical(now.tileAt(cut), handed[cut]),
        isTrue,
        reason: 'told ink of its own: it stays',
      );
      expect(
        identical(stroke.surfaces!.after.heldHere, now),
        isTrue,
        reason: 'the step took what the cel took',
      );
      expect(
        identical(store.displayCacheOrNull(key)?.previewSurface, now),
        isTrue,
        reason: 'the display cache with it',
      );
      final fresh = BrushFrameStore()..storeBakedSurface(key, now);
      expect(
        store.hotBakedBytes,
        fresh.hotBakedBytes,
        reason: 'the hot cels weighed as what they hold now',
      );
      final door = invalidated.frames.single;
      expect(
        (door.frameKey, door.wholeFrame),
        (key, false),
        reason: 'through the one door, once',
      );
      expect(
        door.dirtyTiles?.coords,
        {bare, wiped},
        reason: 'the tiles it put and no others',
      );
      expect(history.undoCount, 1, reason: '㉠ no step is made of it');

      // ② The same pixels: what the cel took, byte for byte what it held.
      final held = bytesOf(taken);
      final holds = bytesOf(now);
      for (final at in {...held.keys, ...holds.keys}) {
        final one = held[at];
        final other = holds[at];
        if (one == null || other == null) {
          expect(
            (one ?? other!).every((byte) => byte == 0),
            isTrue,
            reason: '$at holds ink on one side alone',
          );
          continue;
        }
        expect(one, other, reason: '$at: the same bytes');
      }

      // ④ What it let go of is held by nobody, and the bill says so.
      expect(
        heldStill,
        {bare: 0, wiped: 0},
        reason: 'each handed tile is held by nobody',
      );
      expect(
        billed - history.retainedBytes,
        base.tileAt(bare)!.ownBytes,
        reason: 'the before shares the tile under [bare] with the after again',
      );

      history.undo();
      expect(
        identical(coordinator.currentSurfaceOf(key), base),
        isTrue,
        reason: 'undo puts back what the cel stood at',
      );
      history.redo();
      expect(
        identical(coordinator.currentSurfaceOf(key), now),
        isTrue,
        reason: 'and redo what it took',
      );
    });
  }

  // 🗣️F-666 (card a-stroke-told-the-same-keeps-its-undo-step).
  for (final everShown in [true, false]) {
    for (final (name, dabs, mode) in [
      ('erased a bare part alone', miss, BrushBlendMode.erase),
      ('laid the colour that was there', again, BrushBlendMode.color),
    ]) {
      test('🚨told the same all over, a stroke that $name leaves no step: the '
          'cel at the tiles it stood at, and the redo before it back'
          '${everShown ? '' : ' — no step of it shown'}', () async {
        final opaque = materializeBrushDabSequenceOnBitmapSurface(
          surface: painted(),
          sequence: BrushDabSequence([
            dab(300.5, 60.5, size: 30, sequence: 1, color: 0xFF994411),
          ]),
        ).surface;
        final (
          :coordinator,
          store: _,
          :history,
          :base,
          :handed,
          :stroke,
          invalidated: _,
        ) = scene(dabs: dabs, everShown: everShown, mode: mode, over: opaque);
        expect(handed, hasLength(1), reason: '⛔premise: handed over');
        final before = _Mark();
        history
          ..execute(before)
          ..undo()
          ..execute(stroke);
        expect(
          (history.undoCount, history.redoCount),
          (1, 0),
          reason: '⛔premise: pen-up waits for no answer, and files it',
        );

        await told(handed);

        expect((history.undoCount, history.redoCount), (0, 1));
        final now = coordinator.currentSurfaceOf(key);
        expect(now.tiles.keys.toSet(), base.tiles.keys.toSet());
        for (final MapEntry(key: at, value: tile) in base.tiles.entries) {
          expect(identical(now.tileAt(at), tile), isTrue, reason: '$at');
        }
      });
    }
  }

  test('a stroke told ink of its own on one tile and the same on another '
      'keeps its step', () async {
    final (
      coordinator: _,
      store: _,
      :history,
      :base,
      :handed,
      :stroke,
      invalidated: _,
    ) = scene(dabs: () => [...miss(), ...nibble()]);
    history.execute(stroke);

    await told(handed);

    expect(
      identical(
        EngineTileLedger.instance.toldInPlaceOf(handed[bare]!),
        base.tileAt(bare),
      ),
      isTrue,
      reason: '⛔premise: told the same there',
    );
    expect(history.undoCount, 1);
  });

  group('⛔not taken — the cel and every step as they were', () {
    /// [before] the tiles are told, a scene whose step was taken — then,
    /// told, the cel's picture, the step's halves, and the bill all as they
    /// were.
    Future<void> keeps(
      String why, {
      required FutureOr<void> Function(
        HistoryManager history,
        BrushStrokeHistoryCommand stroke,
        BrushFrameEditingCoordinator coordinator,
        BrushFrameStore store,
      )
      before,
    }) async {
      final (
        :coordinator,
        :store,
        :history,
        :base,
        :handed,
        :stroke,
        invalidated: _,
      ) = scene();
      history.execute(stroke);
      await before(history, stroke, coordinator, store);
      final cel = coordinator.currentSurfaceOf(key);
      final halves = (stroke.surfaces!.before, stroke.surfaces!.after);
      final billed = history.retainedBytes;

      await told(handed);

      expect(
        identical(
          EngineTileLedger.instance.toldInPlaceOf(handed[bare]!),
          base.tileAt(bare),
        ),
        isTrue,
        reason: '⛔premise ($why): told the same as the tile under it',
      );
      expect(
        identical(coordinator.currentSurfaceOf(key), cel),
        isTrue,
        reason: '$why: the cel keeps its picture',
      );
      expect(
        identical(stroke.surfaces!.before, halves.$1) &&
            identical(stroke.surfaces!.after, halves.$2),
        isTrue,
        reason: '$why: the step keeps its halves',
      );
      expect(history.retainedBytes, billed, reason: '$why: and its bill');
    }

    /// [surface] with [cut]'s tile put on a coordinate of nothing as well —
    /// a picture the cel moved on to.
    BitmapSurface movedOn(BitmapSurface surface) => surface.putTiles([
      (coord: TileCoord(x: 0, y: 1), tile: surface.tileAt(cut)!),
    ]);

    test('a step above it', () => keeps(
      'a step above it',
      before: (history, stroke, coordinator, store) =>
          history.execute(_Mark()),
    ));

    test('a step undone above it', () => keeps(
      'a step undone above it',
      before: (history, stroke, coordinator, store) {
        history.execute(_Mark());
        history.undo();
      },
    ));

    test("a gesture's line written above it", () => keeps(
      "a gesture's line above it",
      before: (history, stroke, coordinator, store) {
        history.gestures.open('a gesture');
        history.execute(_Mark());
        expect(history.gestures.heldSteps, 1, reason: '⛔premise: held');
      },
    ));

    test('its before let go to the room', () => keeps(
      'its before parked',
      before: (history, stroke, coordinator, store) async => expect(
        await stroke.surfaces!.before.park(),
        isTrue,
        reason: '⛔premise: the room took it',
      ),
    ));

    test('its baked truth moved on alone', () => keeps(
      'its baked truth moved on',
      before: (history, stroke, coordinator, store) => store
          .storeBakedSurface(key, movedOn(coordinator.currentSurfaceOf(key))),
    ));
  });

  test('a stroke whose tiles are each told ink of their own leaves the cel '
      'as it took it, and invalidates nothing more', () async {
    final (
      :coordinator,
      store: _,
      :history,
      base: _,
      :handed,
      :stroke,
      :invalidated,
    ) = scene(dabs: nibble);
    expect(handed.keys, [cut], reason: '⛔premise: the one tile it reaches');
    history.execute(stroke);
    final cel = coordinator.currentSurfaceOf(key);
    invalidated.clear();

    await told(handed);

    expect(
      EngineTileLedger.instance.toldInPlaceOf(handed[cut]!),
      isNull,
      reason: '⛔premise: told ink of its own',
    );
    expect(identical(coordinator.currentSurfaceOf(key), cel), isTrue);
    expect(invalidated.frames, isEmpty);
  });

  test('a tile whose bytes came here stands for itself — whether they came '
      'while it was asked or after it was told', () async {
    final (
      :coordinator,
      store: _,
      :history,
      base: _,
      :handed,
      :stroke,
      invalidated: _,
    ) = scene();
    history.execute(stroke);
    // While it is asked.
    handed[bare]!.readPixels((_, _) {});

    await told(handed);

    final ledger = EngineTileLedger.instance;
    expect(ledger.toldInPlaceOf(handed[bare]!), isNull);
    final now = coordinator.currentSurfaceOf(key);
    expect(
      identical(now.tileAt(bare), handed[bare]),
      isTrue,
      reason: 'it stays, its ink with it',
    );
    expect(now.tileAt(wiped), isNull, reason: '⛔premise: the rest is taken');

    // After it is told.
    final after = scene();
    after.history.execute(after.stroke);
    await told(after.handed);
    final tile = after.handed[bare]!;
    expect(
      identical(ledger.toldInPlaceOf(tile), after.base.tileAt(bare)),
      isTrue,
      reason: '⛔premise: told the same as the tile under it',
    );
    tile.readPixels((_, _) {});
    expect(ledger.toldInPlaceOf(tile), isNull);
  });

  test('a pair takes no picture while a half is on its way to the room, or '
      'let go of', () async {
    final under = painted();
    theCopiesComeOf([under]);
    // The tile under [bare] the before's own: a park of it waits on the
    // room to write it.
    BitmapSurface over() => under.putTiles([
      (coord: bare, tile: under.tileAt(wiped)!),
    ]);

    final parking = UndoSurfacePair(key: key, before: under, after: over());
    expect(parking.afterHeldHere, isNotNull, reason: '⛔premise: here');
    final parked = parking.before.park();
    expect(
      parking.before.isParked,
      isFalse,
      reason: '⛔premise: on its way — it holds a tile to write',
    );
    expect(parking.afterHeldHere, isNull, reason: 'on its way');
    expect(await parked, isTrue);
    expect(parking.afterHeldHere, isNull, reason: 'gone');

    final dropped = UndoSurfacePair(key: key, before: under, after: over());
    dropped.after.drop();
    expect(dropped.afterHeldHere, isNull, reason: 'its after let go of');
  });
}

/// A step that holds no picture.
class _Mark implements Command {
  @override
  String get description => 'mark';

  @override
  void execute() {}

  @override
  void undo() {}
}

/// What a cel's caches were told.
class _Invalidations implements CacheInvalidationSink {
  final List<BrushFrameCacheInvalidation> frames = [];

  void clear() => frames.clear();

  @override
  void invalidateBrushFrame(BrushFrameCacheInvalidation invalidation) =>
      frames.add(invalidation);

  @override
  void invalidateLayerTile(LayerTileCacheKey key) {}
}
