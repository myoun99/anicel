import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/fx_plugin_run.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart' show EnginePictures;
import 'package:anicel/src/native/engine_chain_holds.dart';
import 'package:anicel/src/native/engine_frame_tools.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/picture_writes.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/a_shown_surface.dart';
import '../../helpers/an_effect_sampled.dart';
import '../../helpers/engine_screen_pins.dart';
import '../../helpers/poll_until.dart';

/// 🚨★★★A FRAME'S ONE PICTURE ON THE ENGINE (flip lane ⓑ-1): the store lays
/// a frame as the engine's screen lays it, one picture a key however often
/// it is asked for, the frame on screen first and none its askers have
/// left; composes an edit into it where it changed and moves it to its new
/// key; lets go of what its budget says but what a screen pins, and frees
/// a picture once it is let go and no one showing it holds it — as the
/// engine's count of what it keeps says.
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 256, height: 128);
  const side = 128;
  const paper = ProjectBackground.color(0xFF30A060);
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );
  // A picture of the page's two tiles and the one left of it.
  const picture = 3 * side * side * 4;
  final engine = EngineScreenPins('the engine frame picture store');

  /// A cel of [seed]'s pixels — or [seedAt]'s of each tile's column — in
  /// the tiles of [over] — the one left of the page and the page's two —,
  /// [marked] green.
  BitmapSurface cel(
    int seed, {
    int Function(int column)? seedAt,
    (int, int, int, int)? marked,
    List<int> over = const [-1, 0, 1],
  }) {
    BitmapTile tile(int column) {
      final pixels = Uint8List(side * side * 4);
      final seeded = seedAt?.call(column) ?? seed;
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final worldX = x + column * side;
          final n = worldX * 7 + y * 13 + seeded * 101;
          final green = switch (marked) {
            (final l, final t, final r, final b) =>
              worldX >= l && worldX < r && y >= t && y < b,
            null => false,
          };
          pixels.setAll(
            (y * side + x) * 4,
            green
                ? const [0, 255, 0, 255]
                : [(n * 37) & 255, (n * 23 + 91) & 255, (n * 11) & 255, 255],
          );
        }
      }
      return BitmapTile(size: side, pixels: pixels);
    }

    return BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        for (final column in over) TileCoord(x: column, y: 0): tile(column),
      },
    );
  }

  StackedFrame frameOf(BitmapSurface surface) => stackedFrameOf(
    const [
      CompositeLeaf(CanvasLayerImageRequest(frameKey: key, opacity: 1)),
    ],
    page: (
      canvasSize: canvas,
      pasteboardReach: PasteboardReach.whole,
      paintPaper: true,
      paperBackground: paper,
      look: null,
    ),
    surfaceOf: (_) => surface,
  );

  /// What the engine's screen shows of [surface]'s frame, at rest.
  int laidBy(BitmapSurface surface) =>
      engine.shown(frameOf(surface), size: (256, 128));

  /// What [shown] shows at rest.
  int shownBy(EngineFramePicture shown) {
    final target = shownSurfaceOf(256, 128);
    addTearDown(target.free);
    shown.screen.show(
      target,
      (256, 128),
      viewport: CanvasViewport(),
      devicePixelRatio: 1,
      landing: PictureLanding.fitted,
    );
    return target.fingerprint();
  }

  EngineFramePictureStore<String> storeOf({
    Duration part = const Duration(milliseconds: 16),
  }) {
    final store = EngineFramePictureStore<String>(
      part: part,
      tools: () async => EngineFrameTools(
        composite: engine.composite,
        letters: engine.letters,
      ),
    );
    addTearDown(store.dispose);
    return store;
  }

  /// What the engine keeps past what it kept at [before].
  int keptSince(int before) => GpuScreen.liveBytes - before;

  test('🚨a frame laid is the frame the engine\'s screen lays', () async {
    final want = laidBy(cel(5));
    final store = storeOf();

    final laid = await store.lay('a', frameOf(cel(5)));

    expect(shownBy(laid!), want);
    expect(store.peek('a'), same(laid));
    expect(store.bytesOf('a'), picture);
    expect(store.holds('a'), isTrue);
    expect(store.holds('b'), isFalse);
  });

  test('a key asked for again is one picture, laid once', () async {
    final store = storeOf();
    final before = GpuScreen.liveBytes;

    final first = store.lay('a', frameOf(cel(5)));
    final again = store.lay('a', frameOf(cel(6)));

    expect(await again, same(await first));
    expect(await store.lay('a', frameOf(cel(7))), same(await first));
    expect(keptSince(before), picture, reason: 'one picture');
  });

  test('a picture there is answered at once, not behind the lays '
      'waiting', () async {
    final store = storeOf();
    await store.lay('there', frameOf(cel(5)));
    final answered = <String>[];

    await Future.wait([
      store
          .lay('waiting', frameOf(cel(6)))
          .then((_) => answered.add('waiting')),
      store.lay('there', frameOf(cel(5))).then((_) => answered.add('there')),
    ]);

    expect(answered, ['there', 'waiting']);
  });

  /// The keys [store] lays as [asked] for them, in the order they are laid.
  Future<List<String>> laidInTurn(
    EngineFramePictureStore<String> store,
    List<(String, {bool shownNow})> asked,
  ) async {
    final laid = <String>[];
    await Future.wait([
      for (final (key, :shownNow) in asked)
        store
            .lay(key, frameOf(cel(5)), shownNow: shownNow)
            .then((_) => laid.add(key)),
    ]);
    return laid;
  }

  test('the frame on screen is laid before the ones made ahead', () async {
    final laid = await laidInTurn(storeOf(), [
      ('ahead', shownNow: false),
      ('shown', shownNow: true),
    ]);

    expect(laid, ['shown', 'ahead']);
  });

  test('a frame waiting its turn goes to the front once the screen asks for '
      'it', () async {
    final laid = await laidInTurn(storeOf(), [
      ('ahead', shownNow: false),
      ('shown', shownNow: false),
      ('shown', shownNow: true),
    ]);

    expect(laid, ['shown', 'shown', 'ahead']);
  });

  test('🗣️F-529: a lay every asker has left is not made', () async {
    final store = storeOf();
    final before = GpuScreen.liveBytes;

    final laid = await store.lay('a', frameOf(cel(5)), gone: () => true);

    expect(laid, isNull);
    expect(store.holds('a'), isFalse);
    expect(keptSince(before), 0);
  });

  test('🗣️F-529: a lay one of its askers still wants is made', () async {
    final store = storeOf();

    final left = store.lay('a', frameOf(cel(5)), gone: () => true);
    final stays = store.lay('a', frameOf(cel(5)));

    expect(await stays, isNotNull);
    expect(await left, same(await stays));
  });

  // 🔬F-620 (S5_BA cut 352, Surface Pro 11, 2026-11-20): a lay the screen
  // asked for went past the one on its way and was laid beside it — a
  // blur's value dragged laid the frame at each value, about six at once,
  // none given up.
  test('🚨a lay the screen asks for while one is on its way waits for it '
      '— and is given up there, where its asker left it meanwhile', () async {
    final store = storeOf();
    final ahead = store.lay('ahead', frameOf(cel(5)));
    await store.tools;
    var left = false;
    final passed = store.lay(
      'passed',
      frameOf(cel(6)),
      shownNow: true,
      gone: () => left,
    );
    for (var hop = 0; hop < 8; hop += 1) {
      await Future<void>.value();
    }
    expect(store.holds('ahead'), isFalse, reason: '⛔premise: on its way');

    left = true;
    final latest = store.lay('latest', frameOf(cel(7)), shownNow: true);

    expect(await passed, isNull);
    expect(store.holds('passed'), isFalse);
    expect(shownBy((await latest)!), laidBy(cel(7)));
    expect(await ahead, isNotNull);
  });

  // Card on-the-tablet-a-stroke-soon-after-another-waits-behind-a-blurred-
  // cuts-frames (2026-12-29): what the GPU was handed it runs to its end.
  group('🚨a frame no screen waits for goes to the engine a chain at a '
      'time', () {
    /// The frame of [seed]'s cel under another, each blurred [by] — of
    /// tiles [over] ([cel]).
    StackedFrame blurred(
      int seed, {
      List<int> over = const [-1, 0, 1],
      double by = 24,
    }) {
      BrushFrameKey row(String layer) => BrushFrameKey(
        projectId: const ProjectId('p'),
        trackId: const TrackId('t'),
        cutId: const CutId('c'),
        layerId: LayerId(layer),
        pictureId: PictureId.first(FrameId('$seed')),
      );
      return stackedFrameOf(
        [
          for (final layer in const ['under', 'over'])
            CompositeLeaf(
              CanvasLayerImageRequest(
                frameKey: row(layer),
                opacity: 1,
                effects: [
                  fx(EffectKind.blur, {'blurriness': by}),
                ],
              ),
            ),
        ],
        page: (
          canvasSize: canvas,
          pasteboardReach: PasteboardReach.whole,
          paintPaper: true,
          paperBackground: paper,
          look: null,
        ),
        surfaceOf: (key) => cel(
          key.layerId == const LayerId('under') ? seed : 3,
          over: over,
        ),
        revisionOf: (_) => 1,
      );
    }

    /// A store that hands a step at a time, however quick the engine is.
    EngineFramePictureStore<String> aStepEach() =>
        storeOf(part: Duration.zero);

    EngineChainHolds holdsOf() {
      final holds = EngineChainHolds(
        room: () => 1 << 30,
        ofThePensFrame: false,
      );
      addTearDown(holds.free);
      return holds;
    }

    /// What a screen shows of [seed]'s frame laid whole.
    int whole(int seed) => engine.shown(blurred(seed), size: (256, 128));

    test('— one its askers leave between two is given up there, and laid '
        'again runs none of what it ran', () async {
      final store = aStepEach();
      final holds = holdsOf();
      final before = GpuHeldChains.liveBytes;

      final left = await store.lay(
        'a',
        blurred(5),
        holds: holds,
        gone: () => GpuHeldChains.liveBytes > before,
      );

      expect(left, isNull);
      expect(store.holds('a'), isFalse);
      final one = holds.heldBytes;
      expect(one, greaterThan(0), reason: 'the part it ran stays held');

      final ran = <int>[];
      final laid = await store.lay(
        'a',
        blurred(5),
        holds: holds,
        gone: () {
          ran.add(GpuHeldChains.liveBytes - before);
          return false;
        },
      );
      expect(shownBy(laid!), whole(5));
      expect(holds.heldBytes, 2 * one, reason: 'the other, and no third');
      expect(ran.last, 2 * one);
      expect(ran.first, one);
    });

    test('— one whose chains are held is asked for no more often than one '
        'that has none', () async {
      final store = aStepEach();
      final holds = holdsOf();
      Future<int> asksOf(String key, StackedFrame frame) async {
        var asks = 0;
        await store.lay(
          key,
          frame,
          holds: holds,
          gone: () {
            asks += 1;
            return false;
          },
        );
        return asks;
      }

      final plain = await asksOf('plain', frameOf(cel(5)));
      expect(await asksOf('a', blurred(5)), plain + 2);
      expect(await asksOf('again', blurred(5)), plain);
    });

    test('— as many of them at once as its pace says', () async {
      final holds = holdsOf();
      final screen = EngineStackScreen(engine.composite, engine.letters);
      addTearDown(screen.free);
      final before = GpuHeldChains.liveBytes;
      final held = <int>[];

      final isLaid = await screen.composeByParts(
        blurred(5),
        holds: holds,
        pace: PartsPace(part: const Duration(milliseconds: 16))
          ..took(1, const Duration(milliseconds: 8)),
        next: () {
          held.add(GpuHeldChains.liveBytes - before);
          return NextPart.one;
        },
      );

      expect(isLaid, isTrue);
      final both = GpuHeldChains.liveBytes - before;
      expect(both, greaterThan(0));
      expect(held, [0, both], reason: 'both of its two at once');
    });

    test('— and what a part took says how many go in the next', () async {
      // Whatever its first step took, all that is left goes in an hour.
      final store = storeOf(part: const Duration(hours: 1));
      var asks = 0;
      Future<int> asksOf(String key, StackedFrame frame) async {
        asks = 0;
        await store.lay(
          key,
          frame,
          holds: holdsOf(),
          gone: () {
            asks += 1;
            return false;
          },
        );
        return asks;
      }

      final first = await asksOf('a', blurred(5));
      expect(await asksOf('b', blurred(6)), first - 1);
    });

    test('— one laid over a film runs the chains its fresh pixels ask, and '
        'no other', () async {
      final store = aStepEach();
      final holds = holdsOf();
      // Of the same world: what the film has no tile of is laid as well.
      await store.lay('film', blurred(6, over: const [-1], by: 2));

      Future<int> heldAfter(String key, Rect fresh) async {
        await store.lay(
          key,
          // A tile past its own is as far as it reaches.
          blurred(5, over: const [-1], by: 2),
          holds: holds,
          over: (film: 'film', fresh: fresh),
        );
        return holds.heldBytes;
      }

      expect(await heldAfter('far', const Rect.fromLTRB(200, 0, 210, 9)), 0);
      expect(
        await heldAfter('on them', const Rect.fromLTRB(-90, 0, -80, 9)),
        greaterThan(0),
        reason: '⛔premise: their chains are held',
      );
    });

    test('— one a screen asks for goes before what is left of it, and it '
        'comes to its turn again', () async {
      final store = aStepEach();
      final holds = holdsOf();
      final before = GpuHeldChains.liveBytes;
      Future<EngineFramePicture?>? shown;
      final order = <String>[];

      final ahead = store.lay(
        'ahead',
        blurred(5),
        holds: holds,
        gone: () {
          if (GpuHeldChains.liveBytes > before) {
            final asked = shown ??= store.lay(
              'shown',
              frameOf(cel(6)),
              shownNow: true,
            );
            unawaited(asked.then((_) => order.add('shown')));
          }
          return false;
        },
      );
      unawaited(ahead.then((_) => order.add('ahead')));

      expect(shownBy((await ahead)!), whole(5));
      expect(shownBy((await shown)!), laidBy(cel(6)));
      expect(order.toSet().toList(), ['shown', 'ahead']);
    });

    test('— one a screen comes to wait for meanwhile goes whole from '
        'there', () async {
      final store = aStepEach();
      final before = GpuHeldChains.liveBytes;
      final asked = <int>[];
      Future<EngineFramePicture?>? shown;
      final frame = blurred(5);

      final ahead = store.lay(
        'a',
        frame,
        holds: holdsOf(),
        gone: () {
          final ran = GpuHeldChains.liveBytes - before;
          asked.add(ran);
          if (ran > 0) {
            shown ??= store.lay('a', frame, shownNow: true);
          }
          return false;
        },
      );

      final laid = await ahead;
      expect(await shown, same(laid));
      expect(shownBy(laid!), whole(5));
      expect(
        asked.where((ran) => ran > 0).toSet(),
        hasLength(1),
        reason: 'asked after the first part, and no more',
      );
    });
  });

  test('🚨a part is as many steps as the engine is through with in the time a '
      'part may take, as the last ones took — one at the least', () {
    final pace = PartsPace(part: const Duration(milliseconds: 16));
    expect(pace.atOnce, 1, reason: 'nothing known of it yet');
    pace.took(1, const Duration(milliseconds: 4));
    expect(pace.atOnce, 4);
    pace.took(4, const Duration(milliseconds: 48));
    expect(pace.atOnce, 2, reason: '4 and 12 ms each, 8 between them');
    pace.took(1, const Duration(milliseconds: 90));
    expect(pace.atOnce, 1);
  });

  test('a frame the engine refuses is answered with its reason, and the lays '
      'after it are laid', () async {
    final store = storeOf();
    final refused = stackedFrameOf(
      const [
        CompositeOpaque(
          CompositeLeaf(CanvasLayerImageRequest(frameKey: key, opacity: 1)),
        ),
      ],
      page: (
        canvasSize: canvas,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: true,
        paperBackground: paper,
        look: null,
      ),
      surfaceOf: (_) => cel(5),
    );

    final failing = store.lay('refused', refused);
    final next = store.lay('next', frameOf(cel(5)));

    await expectLater(failing, throwsStateError);
    expect(await next, isNotNull);
    expect(store.holds('refused'), isFalse);
  });

  // 🗣️the-screen-shows-a-frame-the-green-band-leaves-empty (유저
  // 2026-11-15): a frame a canvas made was on the screen, and the green
  // band filled there only once the walk moved on — it heard the pictures
  // the walk laid, and no other.
  test('🚨a picture laid, let go of, or let go with the tools is told — '
      'once the code on its way is through; ⛔not one moved to another key '
      'or patched there: a stroke would tell it at every step', () async {
    final store = storeOf();
    var told = 0;
    store.laidOrLetGo.addListener(() => told += 1);
    Future<void> through() => Future<void>.delayed(Duration.zero);

    await store.lay('a', frameOf(cel(5)));
    await through();
    expect(told, 1, reason: 'laid');

    told = 0;
    expect(store.move(from: 'a', to: 'b'), isTrue, reason: '⛔premise');
    expect(
      store.patch(
        from: 'b',
        to: 'c',
        rect: const Rect.fromLTRB(-20, 10, 40, 50),
        frame: frameOf(cel(5, marked: (-20, 10, 40, 50))),
      ),
      isTrue,
      reason: '⛔premise',
    );
    await through();
    expect(told, 0, reason: 'moved, and patched');

    store.letGo('c');
    expect(told, 0, reason: 'a view may let go of it as it paints');
    await through();
    expect(told, 1, reason: 'let go of');

    await store.lay('d', frameOf(cel(6)));
    await through();
    told = 0;
    store.letGoWithItsTools();
    await through();
    expect(told, 1, reason: 'let go with the tools');
    store.letGoWithItsTools();
    await through();
    expect(told, 1, reason: 'nothing held, nothing let go of');
  });

  test('a key a picture moves to while its lay waits answers with that '
      'picture', () async {
    final store = storeOf();
    final before = GpuScreen.liveBytes;
    final moved = await store.lay('a', frameOf(cel(5)));
    final waiting = store.lay('b', frameOf(cel(6)));

    store.move(from: 'a', to: 'b');

    expect(await waiting, same(moved));
    expect(keptSince(before), picture, reason: 'one picture');
  });

  test('🚨a key a picture moves to while it is being laid answers with that '
      'picture, and what was laid is let go of', () async {
    final store = storeOf();
    final before = GpuScreen.liveBytes;
    final moved = await store.lay('a', frameOf(cel(5)));
    final made = GpuScreen.debugMade;
    final laying = store.lay('b', frameOf(cel(6)));
    await store.tools;
    expect(GpuScreen.debugMade - made, 1, reason: '⛔premise: on its way');
    expect(store.holds('b'), isFalse, reason: '⛔premise: on its way');

    store.move(from: 'a', to: 'b');

    expect(await laying, same(moved));
    expect(store.peek('b'), same(moved));
    await engine.composite.engine.done();
    expect(keptSince(before), picture, reason: 'one picture');
    store.letGo('b');
    await engine.composite.engine.done();
    expect(keptSince(before), 0, reason: 'none kept that no key answers with');
  });

  test('🚨a patch composes the frame where it changed, and moves the picture '
      'to its key', () async {
    final store = storeOf();
    final laid = await store.lay('a', frameOf(cel(5)));
    const marked = (-20, 10, 40, 50);
    final changed = cel(5, marked: marked);
    var told = 0;
    laid!.addListener(() => told += 1);

    expect(
      store.patch(
        from: 'a',
        to: 'b',
        rect: const Rect.fromLTRB(-20, 10, 40, 50),
        frame: frameOf(changed),
      ),
      isTrue,
    );

    expect(store.holds('a'), isFalse);
    expect(store.peek('b'), same(laid));
    expect(shownBy(laid), laidBy(changed));
    expect(told, 1, reason: 'what it shows changed');
  });

  group('a step on its way to another key', () {
    // How each went, as the frame statistics count it (PictureWrites, H67).
    setUp(() => MeasurementMode.debugWindow.value = true);
    tearDown(MeasurementMode.reset);
    PictureWritesCounted since(PictureWritesCounted before) {
      final now = PictureWrites.counted;
      return (
        inPlace: now.inPlace - before.inPlace,
        copied: now.copied - before.copied,
        whole: now.whole - before.whole,
      );
    }

    const marked = (-20, 10, 40, 50);
    const rect = Rect.fromLTRB(-20, 10, 40, 50);
    final routes = <String, Future<bool> Function(
      EngineFramePictureStore<String> store,
      StackedFrame frame,
    )>{
      'patch': (store, frame) async =>
          store.patch(from: 'a', to: 'b', rect: rect, frame: frame),
      'patchThrough': (store, frame) async =>
          await store.patchThrough(
            into: () => (
              from: 'a',
              to: 'b',
              frame: frame,
              rect: rect,
            ),
          ) ==
          'b',
    };

    for (final MapEntry(key: route, value: write) in routes.entries) {
      test('🚨through $route, leaves a picture another screen shows as it '
          'was, and the step is in a copy under the key', () async {
        final store = storeOf();
        final want = laidBy(cel(5));
        final laid = (await store.lay('a', frameOf(cel(5))))!
          ..hold()
          ..hold();
        var told = 0;
        laid.addListener(() => told += 1);
        final changed = cel(5, marked: marked);
        final before = PictureWrites.counted;

        expect(await write(store, frameOf(changed)), isTrue);

        expect(since(before), (inPlace: 0, copied: 1, whole: 0));
        expect(store.peek('a'), same(laid), reason: 'the other screen\'s');
        expect(shownBy(laid), want);
        expect(told, 0, reason: 'what it shows did not change');
        final copy = store.peek('b')!;
        expect(copy, isNot(same(laid)));
        expect(shownBy(copy), laidBy(changed));
        laid
          ..release()
          ..release();
      });

      test('through $route, goes into a picture only its writer shows',
          () async {
        final store = storeOf();
        final laid = (await store.lay('a', frameOf(cel(5))))!..hold();
        var told = 0;
        laid.addListener(() => told += 1);
        final changed = cel(5, marked: marked);
        final before = PictureWrites.counted;

        expect(await write(store, frameOf(changed)), isTrue);

        expect(since(before), (inPlace: 1, copied: 0, whole: 0));
        expect(store.holds('a'), isFalse);
        expect(store.peek('b'), same(laid));
        expect(shownBy(laid), laidBy(changed));
        expect(told, 1);
        laid.release();
      });
    }

    test('under the one key, is written in for every screen showing it — '
        'a picture under a key is that key\'s', () async {
      final store = storeOf();
      final laid = (await store.lay('a', frameOf(cel(5))))!
        ..hold()
        ..hold();
      var told = 0;
      laid.addListener(() => told += 1);
      final changed = cel(5, marked: marked);

      store.patch(from: 'a', to: 'a', rect: rect, frame: frameOf(changed));

      expect(store.peek('a'), same(laid));
      expect(shownBy(laid), laidBy(changed));
      expect(told, 1);
      laid
        ..release()
        ..release();
    });
  });

  group('🚨what its plug-ins\' steps told, a picture tells again each time '
      'it is shown, as the frame it is shown for (EngineFramePicture.tellAs)',
      () {
    const rect = Rect.fromLTRB(-20, 10, 40, 50);
    const far = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('far'),
      pictureId: PictureId.first(FrameId('far')),
    );

    /// A row of [cel] at [at], run through [runner] — telling [told] how
    /// it went.
    CompositeLeaf<CanvasStackRow> runOf(
      BrushFrameKey at,
      FxPluginRunner runner,
      FxPluginTold told,
    ) => CompositeLeaf(
      CanvasLayerImageRequest(
        frameKey: at,
        opacity: 1,
        effects: [
          ResolvedLayerEffect(
            kind: EffectKind.plugin,
            plugin: shiftingFxPluginDescription,
            values: const [],
            worn: (
              owner: at.layerId,
              effect: const EffectId('shift'),
              wearer: at.layerId,
            ),
            run: fxPluginRunOf(runner, told: told),
          ),
        ],
      ),
    );

    StackedFrame frameOfRows(
      List<CompositeNode<CanvasStackRow>> rows,
      BitmapSurface Function(BrushFrameKey key) surfaceOf,
    ) => stackedFrameOf(
      rows,
      page: (
        canvasSize: canvas,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: true,
        paperBackground: paper,
        look: null,
      ),
      surfaceOf: surfaceOf,
    );

    test('a patch through steps that drew, into a picture they failed on, '
        'leaves it telling that they drew — to the frame it is shown for, '
        'another of its key\'s as well', () async {
      final heard = <bool>[];
      void told({required bool failed}) => heard.add(failed);
      final drew = ShiftingFxPlugin(by: 1, readsTheMoment: false);
      final store = storeOf();
      final laid = (await store.lay(
        'a',
        frameOfRows([
          runOf(key, ShiftingFxPlugin(by: 1, fails: true), told),
        ], (_) => cel(5)),
      ))!..hold();
      expect(heard.last, isTrue, reason: '⛔fixture: it failed');

      expect(
        await store.patchThrough(
          into: () => (
            from: 'a',
            to: 'b',
            frame: frameOfRows([
              runOf(key, drew, told),
            ], (_) => cel(5, marked: (-20, 10, 40, 50))),
            rect: rect,
          ),
        ),
        'b',
      );
      expect(store.peek('b'), same(laid), reason: '⛔premise: written in');
      expect(heard.last, isFalse, reason: '⛔premise: the step drew');

      heard.clear();
      final atAnother = <bool>[];
      laid.tellAs(
        pluginStepsOf([
          runOf(key, drew, ({required failed}) => atAnother.add(failed)),
        ]),
      );
      expect(heard, isEmpty, reason: 'not the frame it was made for');
      expect(atAnother, [false], reason: 'shown again, it tells what it '
          'holds — to the one it is shown for');
      laid.release();
    });

    test('a step another screen\'s picture is copied for tells, held, what '
        'that picture told — of a row the step did not meet as well',
        () async {
      final heard = <String, bool>{};
      void near({required bool failed}) => heard['near'] = failed;
      void farOff({required bool failed}) => heard['far'] = failed;
      // The far row's cel lies on the page's last tile alone, away from
      // where the step changes it.
      BitmapSurface surfaceOf(BrushFrameKey at, BitmapSurface nearOne) =>
          at == far ? cel(7, over: const [1]) : nearOne;
      final rows = [
        runOf(key, ShiftingFxPlugin(by: 1), near),
        runOf(far, ShiftingFxPlugin(by: 1, fails: true), farOff),
      ];
      final store = storeOf();
      final laid = (await store.lay(
        'a',
        frameOfRows(
          rows,
          (at) => surfaceOf(at, cel(5, over: const [-1, 0])),
        ),
      ))!
        ..hold()
        ..hold();
      expect(heard, {'near': false, 'far': true}, reason: '⛔fixture');

      heard.clear();
      expect(
        await store.patchThrough(
          into: () => (
            from: 'a',
            to: 'b',
            frame: frameOfRows(
              rows,
              (at) => surfaceOf(
                at,
                cel(5, marked: (-20, 10, 40, 50), over: const [-1, 0]),
              ),
            ),
            rect: rect,
          ),
        ),
        'b',
      );
      final copy = store.peek('b')!;
      expect(copy, isNot(same(laid)), reason: '⛔premise: a copy');
      final metFar = heard.containsKey('far');

      heard.clear();
      copy
        ..hold()
        ..tellAs(pluginStepsOf(rows));
      expect(
        heard,
        {'near': false, 'far': true},
        reason: 'the far row ${metFar ? 'was' : 'was not'} met by the step',
      );
      copy.release();
      laid
        ..release()
        ..release();
    });

    test('a lay that waits for its plug-in makes no screen but its '
        'picture\'s, and a patch through one in place none — the round that '
        'meets the step runs its chains alone', () async {
      void told({required bool failed}) {}
      final runner = ShiftingFxPlugin(by: 1);
      final store = storeOf();
      final before = GpuScreen.debugMade;
      final laid = (await store.lay(
        'a',
        frameOfRows([runOf(key, runner, told)], (_) => cel(5)),
      ))!..hold();
      expect(runner.renders, 1, reason: '⛔premise: a round met the step');
      expect(GpuScreen.debugMade - before, 1, reason: 'its picture\'s');

      final patched = GpuScreen.debugMade;
      expect(
        await store.patchThrough(
          into: () => (
            from: 'a',
            to: 'b',
            frame: frameOfRows([
              runOf(key, runner, told),
            ], (_) => cel(5, marked: (-20, 10, 40, 50))),
            rect: rect,
          ),
        ),
        'b',
      );
      expect(store.peek('b'), same(laid), reason: '⛔premise: in place');
      expect(runner.renders, 2, reason: '⛔premise: met again');
      expect(GpuScreen.debugMade - patched, 0);
      laid.release();
    });

    // Card a-tamabokes-radius-dragged-shows-its-last-picture-seconds-late.
    test('🎯a lay on its way that nobody waits for any more is given up as '
        'asked — nothing is made or told of it, the next begins, and the same '
        'asked for again is laid; one waited for runs to its end', () async {
      final heard = <bool>[];
      void told({required bool failed}) => heard.add(failed);
      final answers = <Completer<void>>[];
      final runner = ShiftingFxPlugin(
        by: 1,
        answersOnce: () => (answers..add(Completer<void>())).last.future,
      );
      StackedFrame through(int seed) =>
          frameOfRows([runOf(key, runner, told)], (_) => cel(seed));
      final store = storeOf();
      final before = GpuScreen.liveBytes;
      var left = false;
      final one = store.lay('one', through(5), gone: () => left);
      await pollUntil(() => answers.length == 1);

      // Waited for still.
      store.giveUpTheUnwanted();
      answers[0].complete();
      expect(await one, isNotNull);
      final step = keptSince(before) - picture;
      expect(runner.givenUp, 0);
      expect(heard, [false]);

      heard.clear();
      final two = store.lay('two', through(6), gone: () => left);
      await pollUntil(() => answers.length == 2);
      left = true;
      store.giveUpTheUnwanted();
      final again = store.lay('two', through(6));
      final three = store.lay('three', frameOf(cel(7)));
      answers[1].complete();
      expect(await two, isNull);
      expect(runner.givenUp, 1);
      expect(heard, isEmpty);
      expect(store.holds('two'), isFalse);

      await pollUntil(() => answers.length == 3);
      answers[2].complete();
      expect(await again, isNotNull);
      expect(await three, isNotNull);
      expect(runner.renders, 3);
      expect(heard, [false]);
      expect(
        keptSince(before),
        3 * picture + 2 * step,
        reason: 'none kept of the one given up',
      );
    });

    // 🚨관제 12-19 03:2x: a write whose steps have run goes in though the
    // frame moved on meanwhile — a stroke that landed moves the picture
    // shown to the key it lands as. ↩️It went in nowhere where the picture
    // was no more under the key it was asked from.
    test('a patch through a step goes in from the key its picture moved to '
        'while the step ran, where the writer says so then', () async {
      void told({required bool failed}) {}
      final runner = ShiftingFxPlugin(by: 1);
      final store = storeOf();
      final laid = (await store.lay(
        'a',
        frameOfRows([runOf(key, runner, told)], (_) => cel(5)),
      ))!..hold();
      var from = 'a';
      var rounds = 0;

      final went = await store.patchThrough(
        into: () {
          if (rounds++ == 1) {
            // The step has run: the picture moved meanwhile.
            expect(store.move(from: 'a', to: 'c'), isTrue);
            from = 'c';
          }
          return (
            from: from,
            to: 'b',
            frame: frameOfRows([
              runOf(key, runner, told),
            ], (_) => cel(5, marked: (-20, 10, 40, 50))),
            rect: rect,
          );
        },
      );
      expect(rounds, 2, reason: '⛔premise: a round met the step, one ran it');
      expect(went, 'b');
      expect(store.peek('b'), same(laid));
      final whole = (await store.lay(
        'd',
        frameOfRows([
          runOf(key, runner, told),
        ], (_) => cel(5, marked: (-20, 10, 40, 50))),
      ))!;
      expect(shownBy(laid), shownBy(whole), reason: 'the step in it');
      laid.release();
    });
  });

  test('🚨a frame laid over a film is the film\'s picture where it is not '
      'fresh, and its own frame where it is', () async {
    final store = storeOf();
    await store.lay('film', frameOf(cel(5)));

    // Fresh over the page's first tile alone.
    final laid = await store.lay(
      'ghosts',
      frameOf(cel(6)),
      over: (film: 'film', fresh: const Rect.fromLTRB(10, 10, 20, 20)),
    );

    final mixed = cel(5, seedAt: (column) => column == 0 ? 6 : 5);
    expect(shownBy(laid!), laidBy(mixed));
    // A tile is weighed once (F-610): the film's two it holds are the
    // film's to weigh — ↩️counted in both till 2026-11-18.
    expect(store.bytesOf('ghosts'), picture ~/ 3, reason: 'its fresh tile');
    expect(store.bytesOf('film'), picture);
  });

  // 🗣️유저 2026-11-18 (F-610-Q2 「같은 타일은 한 벌만」): pictures made of the
  // same hold one tile. Each weighing every tile it held, a cut's forty
  // pictures read forty times what the GPU kept, and the line let go of
  // pictures that cost next to nothing.
  test('🚨a tile pictures of one frame hold is weighed once — by the '
      'picture that made it, and by the line still once that one is let '
      'go', () async {
    final store = storeOf();
    final frame = frameOf(cel(5));
    final unowned = EnginePictures.unownedPictureBytes;
    await store.lay('made', frame);
    final holding = await store.lay('holding', frame);

    expect(store.bytesOf('made'), picture);
    expect(store.bytesOf('holding'), 0, reason: 'every tile of it is held');
    expect(shownBy(holding!), laidBy(cel(5)));
    expect(store.estimatedBytes - unowned, picture);

    store.letGo('made');
    expect(
      await pollUntil(
        () => EnginePictures.unownedPictureBytes - unowned == picture,
      ),
      isTrue,
      reason: 'the engine lets go of it behind what it was handed',
    );
    expect(store.madeBytes, 0, reason: 'no picture weighs them');
    expect(
      store.estimatedBytes - unowned,
      picture,
      reason: 'held still: the line counts them',
    );
    expect(shownBy(holding), laidBy(cel(5)));
  });

  test('a frame laid over a film not there is laid whole', () async {
    final store = storeOf();

    final laid = await store.lay(
      'ghosts',
      frameOf(cel(6)),
      over: (film: 'gone', fresh: const Rect.fromLTRB(10, 10, 20, 20)),
    );

    expect(shownBy(laid!), laidBy(cel(6)));
  });

  test('a patch composes nothing where it is not told the frame '
      'changed', () async {
    final store = storeOf();
    final laid = await store.lay('a', frameOf(cel(5)));

    store.patch(
      from: 'a',
      to: 'a',
      rect: const Rect.fromLTRB(10, 10, 20, 20),
      frame: frameOf(cel(5, marked: (200, 60, 220, 80))),
    );

    expect(shownBy(laid!), laidBy(cel(5)));
  });

  test('a patch of a frame over another world composes it whole', () async {
    final store = storeOf();
    final laid = await store.lay('a', frameOf(cel(5)));
    final within = cel(5, over: const [0, 1]);

    store.patch(
      from: 'a',
      to: 'a',
      rect: const Rect.fromLTRB(10, 10, 20, 20),
      frame: frameOf(within),
    );

    expect(shownBy(laid!), laidBy(within));
    expect(store.bytesOf('a'), 2 * side * side * 4, reason: 'its world');
  });

  test('a patch or a move from a key that holds nothing answers false', () {
    final store = storeOf();

    expect(
      store.patch(
        from: 'none',
        to: 'b',
        rect: const Rect.fromLTRB(0, 0, 1, 1),
        frame: frameOf(cel(5)),
      ),
      isFalse,
    );
    expect(store.move(from: 'none', to: 'b'), isFalse);
    expect(store.holds('b'), isFalse);
  });

  test('a move gives the picture to its key, and lets go of the one that '
      'answered to it', () async {
    final store = storeOf();
    final before = GpuScreen.liveBytes;
    final moving = await store.lay('a', frameOf(cel(5)));
    await store.lay('b', frameOf(cel(6)));

    expect(store.move(from: 'a', to: 'b'), isTrue);

    expect(store.holds('a'), isFalse);
    expect(store.peek('b'), same(moving));
    expect(keptSince(before), picture, reason: 'the one there let go');
  });

  test('the budget lets go of what it must but a picture a screen '
      'pins', () async {
    final store = storeOf();
    await store.lay('pinned', frameOf(cel(5)));
    await store.lay('ahead', frameOf(cel(6)));
    store.retainPin('pinned');
    addTearDown(() => store.releasePin('pinned'));

    store.enforceBudget(maxBytes: 0);

    expect(store.holds('pinned'), isTrue);
    expect(store.holds('ahead'), isFalse);
    expect(store.pinnedBytes, picture);
    expect(store.estimatedBytes, picture);
  });

  test('the budget lets go of the picture wanted latest first, the one '
      'shown least lately among equals, and none wanted that soon', () async {
    final store = storeOf();
    for (final (key, seed) in [('a', 5), ('b', 6), ('c', 7)]) {
      await store.lay(key, frameOf(cel(seed)));
    }
    store.peek('a');

    store.enforceBudget(maxBytes: 2 * picture);
    expect([for (final key in 'abc'.split('')) store.holds(key)], [
      true,
      false,
      true,
    ], reason: 'b shown least lately');

    store.enforceBudget(
      maxBytes: picture,
      wantedAt: (key) => key == 'a' ? 9 : 1,
    );
    expect(store.holds('a'), isFalse, reason: 'a wanted latest');

    expect(
      store.enforceBudget(maxBytes: 0, wantedAt: (_) => 1, laterThan: 1),
      isFalse,
    );
    expect(store.holds('c'), isTrue, reason: 'c wanted that soon');
  });

  test('a picture a screen pins is let go of only once no screen '
      'does', () async {
    final store = storeOf();
    for (final (key, seed) in [('pinned', 5), ('dead', 6), ('alive', 7)]) {
      await store.lay(key, frameOf(cel(seed)));
    }
    store.retainPin('pinned');

    store
      ..letGoUnpinned('pinned')
      ..letGoUnpinnedWhere((key) => key != 'alive');

    expect(store.holds('pinned'), isTrue);
    expect(store.holds('dead'), isFalse);
    expect(store.holds('alive'), isTrue);
    store
      ..releasePin('pinned')
      ..letGoUnpinned('pinned');
    expect(store.holds('pinned'), isFalse);
  });

  test('🚨a picture let go while a screen holds it stays to be shown, and '
      'goes at the last release', () async {
    final store = storeOf();
    final want = laidBy(cel(5));
    final before = GpuScreen.liveBytes;
    final laid = (await store.lay('a', frameOf(cel(5))))!..hold();

    store.letGo('a');

    expect(laid.gone, isTrue);
    expect(store.holds('a'), isFalse);
    expect(shownBy(laid), want);
    expect(keptSince(before), picture, reason: 'held');
    laid.release();
    expect(keptSince(before), 0, reason: 'released');
    expect(
      () => laid.addListener(() {}),
      throwsFlutterError,
      reason: 'a picture freed is told to no one',
    );
  });

  test('a store let go of keeps nothing, and answers the lays waiting with '
      'none', () async {
    final before = GpuScreen.liveBytes;
    final store = EngineFramePictureStore<String>(
      tools: () async => EngineFrameTools(
        composite: engine.composite,
        letters: engine.letters,
      ),
    );
    await store.lay('a', frameOf(cel(5)));
    await store.lay('b', frameOf(cel(6)));
    final waiting = store.lay('c', frameOf(cel(7)));

    store.dispose();

    expect(await waiting, isNull);
    expect(keptSince(before), 0);
    expect(store.holds('a'), isFalse);
  });

  // 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  // 않고 새 장치를 열어 사본으로 되살린다」.
  group('a store whose tools went with their engine', () {
    late int opened;

    /// A store that counts each time its tools are asked for.
    EngineFramePictureStore<String> storeCountingItsTools() {
      opened = 0;
      final store = EngineFramePictureStore<String>(
        tools: () async {
          opened += 1;
          return EngineFrameTools(
            composite: engine.composite,
            letters: engine.letters,
          );
        },
      );
      addTearDown(store.dispose);
      return store;
    }

    test('keeps no picture, answers the lays waiting with none and tells '
        'who shows one — and lays with the tools it asks for '
        'anew', () async {
      final before = GpuScreen.liveBytes;
      final store = storeCountingItsTools();
      await store.lay('a', frameOf(cel(5)));
      await store.lay('b', frameOf(cel(6)));
      final shown = store.peek('a')!.hold();
      final waiting = store.lay('c', frameOf(cel(7)));
      var went = 0;
      var waits = 0;
      store.wentWithItsTools.addListener(() => went += 1);
      store.waits.addListener(() => waits += 1);
      expect(opened, 1, reason: '⛔premise');
      expect(store.toolsAreToCome, isFalse, reason: '⛔premise');

      store.letGoWithItsTools();

      expect(await waiting, isNull);
      expect(store.holds('a'), isFalse);
      expect(store.holds('b'), isFalse);
      expect(went, 1);
      expect(waits, 1);
      expect(store.toolsOpen, isNull);
      expect(store.toolsAreToCome, isTrue);
      expect(keptSince(before), picture, reason: 'the one a screen holds');
      shown.release();
      expect(keptSince(before), 0);

      final again = await patiently(store.lay('a', frameOf(cel(5))));

      expect(opened, 2);
      expect(store.toolsAreToCome, isFalse);
      expect(shownBy(again!), laidBy(cel(5)));
    });

    test('lets go of what a lay on its way laid, answered with '
        'none', () async {
      final before = GpuScreen.liveBytes;
      final store = storeCountingItsTools();
      final laying = store.lay('a', frameOf(cel(5)));
      // Its turn comes with the tools, ahead of this: handed to the engine,
      // and answered once the GPU has laid it (`GpuScreen.compose`).
      await store.tools;
      expect(store.holds('a'), isFalse, reason: '⛔premise: on its way');

      store.letGoWithItsTools();

      expect(await laying, isNull);
      // Asked after its own: told once it is laid, and it has come.
      await engine.composite.engine.done();
      expect(store.holds('a'), isFalse);
      expect(keptSince(before), 0);
    });

    test('lays what is asked right after with the next tools, whatever '
        'turn of the last ones comes meanwhile', () async {
      final opening = <Completer<EngineFrameTools>>[];
      final store = EngineFramePictureStore<String>(
        tools: () {
          opening.add(Completer<EngineFrameTools>());
          return opening.last.future;
        },
      );
      addTearDown(store.dispose);
      final tools = EngineFrameTools(
        composite: engine.composite,
        letters: engine.letters,
      );
      // A turn asked of tools still to come ...
      final first = store.lay('a', frameOf(cel(5)));
      store.letGoWithItsTools();
      final second = store.lay('b', frameOf(cel(6)));
      expect(opening, hasLength(2), reason: '⛔premise: asked for anew');

      // ... comes with this one in the line, the next tools not there yet.
      opening.first.complete(tools);
      await pumpEventQueue();
      opening.last.complete(tools);

      expect(await first, isNull);
      expect(shownBy((await patiently(second))!), laidBy(cel(6)));
    });

    test('why the last ones would not open is no word on what is asked '
        'right after: that is laid with the next', () async {
      final opening = <Completer<EngineFrameTools>>[];
      final store = EngineFramePictureStore<String>(
        tools: () {
          opening.add(Completer<EngineFrameTools>());
          return opening.last.future;
        },
      );
      addTearDown(store.dispose);
      final first = store.lay('a', frameOf(cel(5)));
      store.letGoWithItsTools();
      final second = store.lay('b', frameOf(cel(6)));
      expect(opening, hasLength(2), reason: '⛔premise: asked for anew');

      opening.first.completeError(StateError('the engine let go'));
      await pumpEventQueue();
      opening.last.complete(
        EngineFrameTools(composite: engine.composite, letters: engine.letters),
      );

      expect(await first, isNull);
      expect(shownBy((await patiently(second))!), laidBy(cel(6)));
    });
  });
}
