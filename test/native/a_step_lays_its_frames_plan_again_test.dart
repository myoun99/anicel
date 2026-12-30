import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/engine_chain_holds.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart'
    show FillRange, FloodFillRegion;
import 'package:anicel/src/services/guide_geometry.dart' show GuideTransform;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/fill_range_mark.dart';
import 'package:anicel/src/ui/canvas/fx_plugin_stages.dart';
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../helpers/a_plugin_that_shifts.dart';
import '../helpers/a_shown_surface.dart';
import '../helpers/an_effect_sampled.dart';
import '../helpers/engine_screen_pins.dart';

/// What a test moves between two steps: the cels the frame shows, where its
/// chains' puts are held, if anywhere, what the pen draws on, and what a
/// hand holds over it — and the frame that stands, with one planned [anew].
typedef InHand = ({
  StackedFrame standing,
  StackedFrame Function() anew,
  Map<BrushFrameKey, BitmapSurface> cels,
  EngineChainHolds? holds,
  ActiveStrokeOverlayModel overlay,
  SelectionFloatOverlay float,
});

/// 🚨A STEP LAYS ITS FRAME'S PLAN AGAIN — AND SHOWS WHAT A FRAME PLANNED
/// THERE AND THEN SHOWS (card a-stroke-trails-three-times-tvpaints,
/// 2026-12-24; 관제 04:32 ②: 「처음부터 짠 그림과 화소가 같은지를 시험으로
/// 못 박는다」). A stroke's step moves the pixels of the row it is drawn on
/// and nothing else of the frame, so the plan the frame was laid by is laid
/// again over that row's tiles as they are (`_FramePlan`) — whatever that
/// row stands in, and whoever else shows or reads its cel —, and the frame
/// is planned anew only where the plan was made of something that moved:
/// how far the row reaches, a hold let go of, the fonts there are.
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 512, height: 128);
  const side = 128;
  TileCoord at(int column) => TileCoord(x: column, y: 0);
  final engine = EngineScreenPins('a step lays its frame\'s plan again');
  BrushFrameKey celOf(String layer) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    pictureId: const PictureId.first(FrameId('f')),
  );
  final drawn = celOf('drawn');
  final below = celOf('below');
  final above = celOf('above');
  final blur = fx(EffectKind.blur, {'blurriness': 12});
  // What it puts lies all but everywhere past what shows: its chain runs over
  // no more than that. At part strength, so that what a step moves shows.
  final tall = fx(EffectKind.waveWarp, {
    'waveHeight': 14000,
    'effectOpacity': 50,
  });

  /// A cel of [seed]'s pixels in the tiles of [columns], alphas of every
  /// kind.
  BitmapSurface cel(int seed, {List<int> columns = const [0, 1, 2, 3]}) {
    BitmapTile tile(int column) {
      final pixels = Uint8List(side * side * 4);
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final n = (x + column * side) * 7 + y * 13 + seed * 101;
          final alpha = switch ((x ~/ 16 + y ~/ 32 + seed) % 4) {
            0 => 0,
            1 => 255,
            2 => 96 + (n & 63),
            _ => 200 + (n & 31),
          };
          if (alpha > 0) {
            pixels.setAll((y * side + x) * 4, [
              (n * 37) & 255,
              (n * 23 + 91) & 255,
              (n * 11) & 255,
              alpha,
            ]);
          }
        }
      }
      return BitmapTile(size: side, pixels: pixels);
    }

    return BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {for (final column in columns) at(column): tile(column)},
    );
  }

  const pen = CompositeLeaf<CanvasStackRow>(CanvasActiveLayerRow(opacity: 1));
  CompositeLeaf<CanvasStackRow> rowOf(
    BrushFrameKey key, {
    List<ResolvedLayerEffect> effects = const [],
  }) => CompositeLeaf(
    CanvasLayerImageRequest(frameKey: key, opacity: 0.8, effects: effects),
  );

  /// Between two rows of its own, whatever [node] the pen's row stands in.
  List<CompositeNode<CanvasStackRow>> between(
    CompositeNode<CanvasStackRow> node,
  ) => [rowOf(below), node, rowOf(above)];

  /// A stroke on [base] in the row [tree] gives the pen, dab by dab, on a
  /// frame that stands from its first to its last: what a screen shows of
  /// it after each step, and which plan it was laid by.
  ///
  /// [steps]: each the dabs' middles across the canvas; [anew], which of
  /// them the frame is planned anew for. [holding] keeps the chains' puts,
  /// as the pen's screen does, beside what [ahead] keeps; [meanwhile] is run
  /// before the step of its number, and the frame handed anew there of what
  /// [handedAnew] says its rows are from then on, where it says any.
  Future<void> expectEachStepAsPlannedAnew(
    List<CompositeNode<CanvasStackRow>> tree, {
    required BitmapSurface base,
    required List<List<double>> steps,
    required List<bool> anew,
    bool erase = false,
    bool holding = false,
    EngineChainHolds? ahead,
    FutureOr<void> Function(int step, InHand hand)? meanwhile,
    List<CompositeNode<CanvasStackRow>>? Function(int step)? handedAnew,
  }) async {
    var rows = tree;
    final overlay = ActiveStrokeOverlayModel(tileSize: side)
      ..erase = erase
      ..blendMode = BrushBlendMode.color
      ..preBlendBase = base;
    addTearDown(overlay.dispose);
    final float = SelectionFloatOverlay(null);
    addTearDown(float.dispose);
    final rasterizer = BrushLiveStrokeRasterizer(
      pasteboard: canvas.pasteboardAt(PasteboardReach.whole),
      tileSize: side,
    );
    final cels = {
      below: cel(3),
      above: cel(5, columns: const [1, 2]),
      drawn: base,
    };
    StackedFrame frameOf() => stackedFrameOf(
      rows,
      page: (
        canvasSize: canvas,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: true,
        paperBackground: const ProjectBackground.color(0xFF30A060),
        look: null,
      ),
      surfaceOf: (key) => cels[key],
      revisionOf: (_) => 1,
      live: (
        rows: (
          activeSurfacePainter: BitmapSurfacePainter(
            surface: base,
            overlayModel: overlay,
            lineage: drawn.cel,
          ),
          floatOverlay: float,
          liftedRows: const {},
        ),
        painters: LiftedRowPainters(),
      ),
    );
    EngineChainHolds? holdsOf([EngineChainHolds? besides]) {
      if (!holding) {
        return null;
      }
      final holds = EngineChainHolds(
        room: () => 1 << 30,
        ofThePensFrame: true,
        besides: besides,
      );
      addTearDown(holds.free);
      return holds;
    }

    EngineStackScreen screenOf() {
      final screen = EngineStackScreen(engine.composite, engine.letters);
      addTearDown(screen.free);
      return screen;
    }

    Future<int> shown(
      EngineStackScreen screen,
      StackedFrame frame,
      EngineChainHolds? holds,
    ) async {
      await screen.compose(frame, holds: holds);
      const size = (512, 128);
      final target = shownSurfaceOf(size.$1, size.$2);
      addTearDown(target.free);
      EngineStackScreen.showStack(
        [
          StackedScreen(
            screen,
            viewport: CanvasViewport(),
            landing: PictureLanding.fitted,
          ),
        ],
        target,
        size,
        devicePixelRatio: 1,
      );
      return target.fingerprint();
    }

    var standing = frameOf();
    final screen = screenOf();
    final holds = holdsOf(ahead);
    final seen = <int>{await shown(screen, standing, holds)};
    var plan = standing.debugPlan;
    expect(plan, isNotNull, reason: 'the pen may come');
    final dabs = <BrushDab>[];
    for (final (step, middles) in steps.indexed) {
      await meanwhile?.call(
        step,
        (
          standing: standing,
          anew: frameOf,
          cels: cels,
          holds: holds,
          overlay: overlay,
          float: float,
        ),
      );
      if (handedAnew?.call(step) case final now?) {
        rows = now;
        standing = frameOf();
      }
      final from = dabs.length;
      for (final x in middles) {
        dabs.add(
          BrushDab(
            center: CanvasPoint(x: x, y: 60 + dabs.length * 3),
            color: 0xC0204080,
            size: 18,
            opacity: 1,
            flow: 0.7,
            hardness: 0.6,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: dabs.length,
          ),
        );
      }
      final region = rasterizer.blendFrom(dabs, from: from)!;
      overlay.dabs.addAll(dabs.skip(from));
      overlay.updateRegion(source: rasterizer, region: region);

      final now = await shown(screen, standing, holds);
      expect(
        now,
        await shown(screenOf(), frameOf(), holdsOf()),
        reason: 'step $step shows what a frame planned there shows',
      );
      expect(seen.add(now), isTrue, reason: '⛔premise: step $step shows');
      expect(
        plan != null && identical(standing.debugPlan, plan),
        !anew[step],
        reason: 'step $step is laid by ${anew[step] ? 'another' : 'the same'} '
            'plan',
      );
      plan = standing.debugPlan;
    }
  }

  /// Three steps in the row's own tiles, one into a tile past them, and one
  /// more there.
  const steps = [
    [30.0, 40.0],
    [60.0, 70.0],
    [90.0],
    [240.0, 300.0],
    [310.0],
  ];
  const grows = [false, false, false, true, false];

  final stands = <String, CompositeNode<CanvasStackRow>>{
    'by itself': pen,
    'in a blurred folder': CompositeGroup(
      children: [rowOf(below), pen],
      opacity: 0.7,
      blendMode: LayerBlendMode.multiply,
      effects: [blur],
    ),
    'under an adjustment that blurs at part mix': CompositeAdjustment(
      children: const [pen],
      effects: [blur],
      mix: 0.4,
    ),
    'in a folder a wave far past the pasteboard runs over': CompositeGroup(
      children: [rowOf(below), pen],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
      effects: [tall, blur],
    ),
    'waved as far itself, on a pose': CompositeLeaf(
      CanvasActiveLayerRow(
        opacity: 1,
        placement: const GuideTransform(0.9, 0.2, -0.2, 0.9, 30, -10),
        effects: [tall],
      ),
    ),
    'as the map a lens beside it reads': CompositeGroup(
      children: [
        pen,
        CompositeReadsRows(
          node: rowOf(
            above,
            effects: [
              fx(
                EffectKind.cameraLensBlur,
                {'blurRadius': 6, 'blurFocalDistance': 128},
                layers: {'blurMapLayer': drawn.layerId},
              ),
            ],
          ),
          rows: {
            drawn.layerId: [pen],
          },
        ),
      ],
      opacity: 1,
      blendMode: LayerBlendMode.normal,
    ),
  };
  for (final MapEntry(key: where, value: node) in stands.entries) {
    for (final holding in [false, true]) {
      test('🚨a stroke on a row $where, ${holding ? 'its' : 'no'} chains\' '
          'puts held', () async {
        await expectEachStepAsPlannedAnew(
          between(node),
          base: cel(1, columns: const [0]),
          steps: steps,
          anew: grows,
          holding: holding,
        );
      });
    }
  }

  test('what may be seen of a still row\'s put is the pasteboard\'s, however '
      'far the stroke has the frame reach: held as it was', () async {
    EngineChainHolds? holds;
    await expectEachStepAsPlannedAnew(
      [rowOf(below, effects: [tall]), pen],
      base: cel(1, columns: const [0]),
      steps: const [
        [30, 40],
        [500, 540],
        [60],
      ],
      // Its put is held since the frame, and then the row reaches further.
      anew: const [true, true, false],
      holding: true,
      meanwhile: (_, hand) => holds = hand.holds,
    );
    expect(holds!.idOf(Object()), 1, reason: 'one picture named so far');
  });

  test('🚨a stroke that erases', () async {
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1),
      steps: steps,
      // It goes nowhere the row had no tile.
      anew: const [false, false, false, false, false],
      erase: true,
    );
  });

  test('🚨a cel\'s first stroke: nothing till its first dab', () async {
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1, columns: const []),
      steps: steps,
      anew: const [true, false, false, true, false],
    );
  });

  test('🚨a cel\'s first stroke over all its canvas: it held nothing there, '
      'and holds all of it', () async {
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1, columns: const []),
      steps: const [
        [60, 190, 320, 450],
        [90],
      ],
      anew: const [true, false],
    );
  });

  test('🚨an onion ghost of the cel drawn on shows it as it was: the row\'s '
      'tiles were the ghost\'s own till the pen came', () async {
    await expectEachStepAsPlannedAnew(
      between(
        CompositeGroup(
          children: [
            CompositeLeaf(
              CanvasGhostImageRequest(
                frameKey: drawn,
                opacity: 0.5,
                tint: 0xFF20C040,
              ),
            ),
            pen,
          ],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
        ),
      ),
      base: cel(1),
      steps: steps,
      anew: const [false, false, false, false, false],
    );
  });

  test('🚨rows whose tiles the engine let go of between two steps, others '
      'in their slots', () async {
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1, columns: const [0]),
      steps: steps,
      anew: grows,
      meanwhile: (step, hand) {
        final ledger = EngineTileLedger.instance;
        final had = ledger.slotCount;
        hand.cels[below]!.tiles.values.forEach(ledger.retire);
        expect(ledger.slotCount, had - 4, reason: '⛔premise');
        // In the slots the rows had.
        ledger.lay(cel(20 + step), cel: celOf('other $step').cel);
      },
    );
  });

  // An undo of another hand's, an eye, a row taken out: the frame is handed
  // anew, and nothing the old one was answered is the new one's (관제
  // 2026-12-29).
  for (final holding in [false, true]) {
    test('🚨rows changed under a stroke as it goes, ${holding ? 'its' : 'no'} '
        'chains\' puts held: each step shows them as they are now', () async {
      final blurred = CompositeGroup<CanvasStackRow>(
        children: [rowOf(below, effects: [blur]), pen],
        opacity: 0.7,
        blendMode: LayerBlendMode.multiply,
        effects: [blur],
      );
      await expectEachStepAsPlannedAnew(
        between(pen),
        base: cel(1),
        steps: [
          for (var step = 0; step < 12; step += 1) [30.0 + step * 30],
        ],
        // Two steps on each: the first plans the frame, and the second is
        // laid by that plan again.
        handedAnew: (step) => switch (step) {
          // An eye off, and another; both on again, the other way about; a
          // folder made of what was under the pen; undone.
          2 => [pen, rowOf(above)],
          4 => [pen],
          6 => [rowOf(above), pen, rowOf(below)],
          8 => [blurred, rowOf(above)],
          10 => between(pen),
          _ => null,
        },
        anew: [
          for (var step = 0; step < 12; step += 1)
            // The folder's put is held since the step before.
            step > 0 && step.isEven || holding && step == 9,
        ],
        holding: holding,
      );
    });

    test('🚨another row\'s cel changed under a stroke as it goes, '
        '${holding ? 'its' : 'no'} chains\' puts held: the step after shows '
        'the cel as it is', () async {
      await expectEachStepAsPlannedAnew(
        between(pen),
        base: cel(1),
        steps: const [
          [30, 40],
          [60],
          [90],
          [120],
        ],
        meanwhile: (step, hand) {
          if (step == 2) {
            hand.cels[below] = cel(9);
          }
        },
        // The frame handed anew by that change, of the same rows.
        handedAnew: (step) => step == 2 ? between(pen) : null,
        anew: const [false, false, true, false],
        holding: holding,
      );
    });
  }

  test('🚨what holds its chain\'s put is asked again each step: held since '
      'the step before, it lays what it put and the row in it names no hold; '
      'let go of, it runs again, under another number', () async {
    await expectEachStepAsPlannedAnew(
      [
        CompositeGroup(
          children: [
            rowOf(below, effects: [blur]),
          ],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: [blur],
        ),
        pen,
      ],
      base: cel(1),
      steps: steps,
      // Held by the frame laid before the first step, let go of before the
      // third and held again by it.
      anew: const [true, false, true, true, false],
      holding: true,
      meanwhile: (step, hand) {
        if (step == 2) {
          hand.holds!.clear();
        }
      },
    );
  });

  test('🚨what is held no more before it was laid from is asked its number '
      'again: let go of before two steps, the second names the one it has '
      'now', () async {
    await expectEachStepAsPlannedAnew(
      [
        rowOf(below, effects: [blur]),
        pen,
      ],
      base: cel(1),
      steps: steps,
      // Not held as the third was planned, nor at the fourth.
      anew: const [true, false, true, true, true],
      holding: true,
      meanwhile: (step, hand) {
        if (step == 2 || step == 3) {
          hand.holds!.clear();
        }
      },
    );
  });

  // Each hold numbers its own from nothing (card the-first-stroke-on-a-
  // stepped-frame-runs-its-folders-again).
  test('🚨what was laid from the canvas\'s own hold, kept by the frames\' '
      'made ahead alone since, is laid from theirs — under the same number '
      'of another hold', () async {
    final ahead = EngineChainHolds(room: () => 1 << 30, ofThePensFrame: false);
    addTearDown(ahead.free);
    await expectEachStepAsPlannedAnew(
      [
        rowOf(below, effects: [blur]),
        pen,
      ],
      base: cel(1),
      steps: steps,
      // Held by the frame laid before the first step; theirs from the third.
      anew: const [true, false, true, false, false],
      holding: true,
      ahead: ahead,
      meanwhile: (step, hand) async {
        if (step == 2) {
          final screen = EngineStackScreen(engine.composite, engine.letters);
          addTearDown(screen.free);
          await screen.compose(hand.anew(), holds: ahead);
          expect(ahead.heldBytes, greaterThan(0), reason: '⛔premise: kept');
          hand.holds!.clear();
        }
        if (step > 2) {
          expect(hand.holds!.heldBytes, 0, reason: 'none of its own run');
        }
      },
    );
  });

  test('🚨a range a fill marks on the row is laid over it, and gone, is not',
      () async {
    final cover = FloodFillRegion(
      left: 10,
      top: 20,
      width: 100,
      height: 60,
      mask: Uint8List(100 * 60)..fillRange(0, 100 * 60, 255),
    );
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1),
      steps: steps,
      // Marked, no plan is kept.
      anew: const [false, true, true, true, false],
      meanwhile: (step, hand) {
        if (step == 1) {
          hand.overlay.showFillRange(
            FillRangeMark(FillRange.over(cover).coveredWithin(null)),
          );
        }
        if (step == 3) {
          hand.overlay.showFillRange(null);
        }
      },
    );
  });

  test('🚨a float held over the row is laid over it where it is, and gone, is '
      'not', () async {
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1),
      steps: steps,
      // Held over the row, no plan is kept.
      anew: const [false, true, true, true, false],
      meanwhile: (step, hand) {
        hand.float.value = switch (step) {
          1 || 2 => SelectionFloatPaint(
            surface: floatPainter(cel(7, columns: const [1])),
            surfaceOffset: CanvasPoint(x: step * 20, y: 0),
            clip: canvas.pasteboardAt(PasteboardReach.whole).rect,
          ),
          _ => null,
        };
      },
    );
  });

  // The plan a screen laid runs its chains over what shows, and a fill reads
  // on past that: each is another's.
  test('🚨a fill that reads past the pasteboard between two steps reads what '
      'is drawn there', () async {
    final wall = canvas.pasteboardAt(PasteboardReach.whole).rect;
    final past = DirtyRegion.wholePixelsOf(wall.inflate(128));
    final floods = GpuFloods(engine.composite.engine);
    addTearDown(floods.free);
    Future<GpuFilled> fillOf(StackedFrame frame) async {
      final picture = fillPictureOf(
        frame,
        engine.composite,
        engine.letters,
        past,
      );
      try {
        return await floods.filled(
          picture,
          past.left,
          past.top,
          tolerance: 0,
          gap: 0,
          expand: 0,
          antiAlias: false,
        );
      } finally {
        picture.free();
      }
    }

    await expectEachStepAsPlannedAnew(
      between(
        CompositeGroup(
          children: [pen],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: [
            fx(EffectKind.waveWarp, {
              'waveHeight': 400,
              'waveWidth': 200,
              'effectOpacity': 50,
            }),
          ],
        ),
      ),
      base: cel(1),
      steps: steps,
      // The fill's own plan is kept from there, read for what it reads.
      anew: const [false, false, true, false, false],
      meanwhile: (step, hand) async {
        if (step != 2) {
          return;
        }
        final had = await fillOf(hand.standing);
        final due = await fillOf(hand.anew());
        expect(
          (had.left, had.top, had.width, had.height),
          (due.left, due.top, due.width, due.height),
        );
        expect(had.mask, due.mask);
        final above = (wall.top - had.top).floor() * had.width;
        expect(above, greaterThan(0), reason: '⛔premise');
        expect(
          had.mask.take(above),
          contains(0),
          reason: '⛔premise: something is drawn past the pasteboard',
        );
      },
    );
  });

  test('a plan laid again names the chains it named, and is refused over '
      'another number of tile sets', () {
    final plan = GpuPlan(engine.composite.engine);
    addTearDown(plan.free);
    plan
      ..set(0, 0, 1, 1, const [null])
      ..chain(0, 0, 1, 1);
    expect(() => plan.again(const []), throwsA(isA<GpuRefused>()));

    final set = GpuTileSet(0, 0, 1, 1, const [null]);
    final again = plan.again([set]);
    addTearDown(again.free);
    expect(again.namesAChain, isTrue);
  });

  test('no plan is kept of a frame nothing is drawn live in, nor of one a '
      'plug-in\'s steps are recorded in', () async {
    final screen = EngineStackScreen(engine.composite, engine.letters);
    addTearDown(screen.free);
    final shift = ShiftingFxPlugin(by: 1);
    final shifted = ResolvedLayerEffect(
      kind: EffectKind.plugin,
      plugin: shiftingFxPluginDescription,
      values: const [],
      run: fxPluginRunOf(shift),
    );
    StackedFrame frameOf(BitmapSurfacePainter? pen) => stackedFrameOf(
      [
        CompositeLeaf(CanvasActiveLayerRow(opacity: 1, effects: [shifted])),
      ],
      page: (
        canvasSize: canvas,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: true,
        paperBackground: const ProjectBackground.color(0xFF30A060),
        look: null,
      ),
      surfaceOf: (_) => null,
      live: pen == null
          ? null
          : (
              rows: (
                activeSurfacePainter: pen,
                floatOverlay: null,
                liftedRows: const {},
              ),
              painters: LiftedRowPainters(),
            ),
    );
    final live = frameOf(BitmapSurfacePainter(surface: cel(1)));
    final still = frameOf(null);

    await screen.compose(still);
    expect(still.debugPlan, isNull);

    await screen.compose(live);
    expect(live.debugPlan, isNotNull, reason: '⛔premise');
    expect(shift.renders, 0, reason: '⛔premise: laid as if it were off');
    late Future<void> laid;
    await FxPluginStages.recordedThrough<void>(
      () => laid = screen.compose(live),
      discard: (_) {},
    );
    await laid;
    // Not laid by the plan that was kept, which has no step of it.
    expect(shift.renders, 1);
    expect(live.debugPlan, isNull);
  });

  test('fonts there are more of plan the frame anew: a plate\'s letters '
      'were set in those there were', () async {
    await expectEachStepAsPlannedAnew(
      between(pen),
      base: cel(1),
      steps: steps,
      anew: const [false, true, false, false, false],
      meanwhile: (step, _) async {
        if (step == 1) {
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          await messenger.handlePlatformMessage(
            SystemChannels.system.name,
            SystemChannels.system.codec.encodeMessage(<String, Object?>{
              'type': 'fontsChange',
            }),
            (_) {},
          );
        }
      },
    );
  });
}
