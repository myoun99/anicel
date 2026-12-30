import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/cel_looks.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/playback_pictures.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart'
    show FramePictureKey;
import 'package:anicel/src/ui/quiet_turns.dart';

import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/os_file_modes.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/shells_with_no_bytes.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:ui' as ui;

/// one-picture-per-frame ②-2 (D7-2-Q3=a, 유저 10-24 「쓸데없는 소재를 만들고
/// 싶지 않은 것」): what the warmer makes ahead of a screen is the frame the
/// screen shows — one picture, kept under the key of the tree it stacks —
/// and nothing else.
void main() {
  opensTheEnginesScreens();
  // Two tiles across and two down, at the engine's side.
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: 2 * tileSize);

  final cut = Cut(
    id: const CutId('c'),
    name: 'c',
    duration: 4,
    canvasSize: canvasSize,
    layers: const [],
  );

  BrushFrameKey keyOf(String cel) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: cut.id,
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(cel)),
  );

  CompositeNode<CanvasStackRow> row(String cel) =>
      CompositeLeaf(CanvasLayerImageRequest(frameKey: keyOf(cel), opacity: 1));

  /// A store whose [cels] are inked in the top left corner — and, with
  /// [bothCorners], the bottom right too, every tile. [store] holds what it
  /// held besides.
  BrushFrameStore storeOf(
    List<String> cels, {
    BrushFrameStore? store,
    bool bothCorners = true,
  }) {
    store ??= BrushFrameStore();
    for (final cel in cels) {
      for (final corner in [
        CanvasPoint(x: 1, y: 1),
        if (bothCorners)
          CanvasPoint(x: canvasSize.width - 2.0, y: canvasSize.height - 2.0),
      ]) {
        inkCelIn(
          store,
          keyOf(cel),
          canvasSize: canvasSize,
          at: corner,
          size: 2,
          tipShape: BrushTipShape.square,
          tileSize: tileSize,
        );
      }
    }
    return store;
  }

  /// A store keeping [cel] as an opened project keeps one — a stretch of a
  /// file — and that file since gone: its bytes cannot be read. Kept [into]
  /// the store a test counts the readings of, where it gives one.
  BrushFrameStore storeWithGone(String cel, {BrushFrameStore? into}) {
    final store = into ?? BrushFrameStore();
    keepInAFileThatIsGone(store, {
      keyOf(cel): storeOf([cel]).bakedSurfaceOrNull(keyOf(cel))!,
    });
    return store;
  }

  /// Frames 0..1 show cel a, frames 2..3 cel b — and, in [both], frame 3
  /// shows a under b. [blank] shows a cel with nothing in it at every frame.
  FramePictures picturesOf(
    LayerFrameImageCache images, {
    bool both = false,
    String? blank,
    CanvasSize? drawnAt,
    QuietTurns? quietTurns,
    void Function()? onWalk,
  }) {
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    return FramePictures(
      store: store,
      layerImages: images,
      stackOf: (picture) {
        onWalk?.call();
        return [
          if (blank != null) row(blank),
          if (picture.frameIndex < 2 || (both && picture.frameIndex == 3))
            row('a'),
          if (picture.frameIndex >= 2) row('b'),
        ];
      },
      pageOf: (picture) => (
        canvasSize: drawnAt ?? picture.cut.canvasSize,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: picture.paintPaper,
        paperBackground: ProjectBackground.defaultBackground,
        look: null,
      ),
      quietTurns: quietTurns,
    );
  }

  DemandedPicture at(int frame, {bool paintPaper = true}) =>
      (cut: cut, frameIndex: frame, paintPaper: paintPaper, ghosts: FrameGhosts.none);

  /// [frame], of cel a and others, made while a would not read: thrown for
  /// a and noted as the walk notes it, and there without it — told so.
  Future<void> madeWithoutA(
    FramePictures pictures,
    DemandedPicture frame,
  ) async {
    final withA = pictures.keyOf(frame);
    await expectLater(
      pictures.make(frame, shouldAbort: () => false),
      throwsA(
        isA<CelUnreadableNow>().having((it) => it.cel, 'cel', keyOf('a')),
      ),
    );
    pictures.noteFailure(frame);
    expect(
      pictures.standingOf(frame),
      (state: PictureState.there, cannotRead: true),
    );
    expect(pictures.keyOf(frame), isNot(withA));
    expect(pictures.store.peek(pictures.keyOf(frame)), isNotNull);
    expect(pictures.store.holds(withA), isFalse, reason: 'never as a\'s');
  }

  /// [frame] made again, a in it, once a reads — whoever read it: no one
  /// takes its note back here.
  Future<void> madeWithAOnceItReads(
    FramePictures pictures,
    DemandedPicture frame, {
    bool inHand = false,
  }) async {
    final store = pictures.layerImages.frameStore;
    if (inHand) {
      expect(await store.readAgain(keyOf('a')), isTrue);
    } else {
      expect(store.bakedSurfaceOrNull(keyOf('a')), isNotNull);
    }
    await Future<void>.value();
    expect(
      pictures.standingOf(frame),
      (state: PictureState.toCome, cannotRead: false),
    );
    expect(await pictures.make(frame, shouldAbort: () => false), isTrue);
    expect(
      pictures.standingOf(frame),
      (state: PictureState.there, cannotRead: false),
    );
  }

  testWidgets('a frame is there once its picture is made — one picture for '
      'every frame that stacks the same, and nothing else is made', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);

      expect(pictures.has(at(0)), isFalse);
      expect(await pictures.make(at(0), shouldAbort: () => false), isTrue);

      expect(pictures.has(at(0)), isTrue);
      expect(pictures.has(at(1)), isTrue, reason: 'frame 1 stacks the same');
      expect(pictures.keyOf(at(1)), pictures.keyOf(at(0)));
      expect(pictures.has(at(2)), isFalse, reason: 'cel b is another frame');
      expect(
        pictures.store.peek(pictures.keyOf(at(0))),
        isNotNull,
        reason: 'the frame is its picture',
      );
      expect(
        pictures.has(at(0, paintPaper: false)),
        isFalse,
        reason: 'a screen that does not paint the paper shows another '
            'picture',
      );
    });
  });

  testWidgets('🚨a panel\'s picture is the frame\'s one picture: the one the '
      'warmer made where it stacks the same, else made once (F-533-Q8)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      expect(await pictures.make(at(0), shouldAbort: () => false), isTrue);
      final warmed = pictures.store.peek(pictures.keyOf(at(0)));
      expect(warmed, isNotNull, reason: 'LIVENESS: the warmer\'s picture');

      Future<EngineFramePicture?> handed(int frame) async {
        final picture = await pictures.pictureOf(
          pictures.stackOf(at(frame)),
          at(frame),
          shouldAbort: () => false,
        );
        picture?.release();
        return picture;
      }

      expect(
        await handed(1),
        same(warmed),
        reason: 'frame 1 stacks as frame 0 does: nothing made for it',
      );
      final bytes = pictures.store.estimatedBytes;
      final made = await handed(2);
      expect(made, isNotNull);
      expect(made, same(pictures.store.peek(pictures.keyOf(at(2)))));
      expect(pictures.store.estimatedBytes, greaterThan(bytes));
      expect(
        await handed(3),
        same(made),
        reason: 'made once, for every panel of the frame',
      );
    });
  });

  testWidgets('🚨a picture on screen now is laid before the ones made ahead, '
      'as the frame a screen stands on is — a big row\'s '
      '(a-row-picture-waits-for-the-bake-after-pen-up)', (tester) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images, both: true);
      final laid = <String>[];
      final ahead = [
        for (final (name, picture) in [
          ('a', at(0)),
          ('b', at(2)),
          ('a bare', at(0, paintPaper: false)),
          ('b bare', at(2, paintPaper: false)),
        ])
          pictures
              .make(picture, shouldAbort: () => false)
              .then((_) => laid.add(name)),
      ];

      final shown = await pictures.pictureOf(
        pictures.stackOf(at(3)),
        at(3),
        shouldAbort: () => false,
        shownNow: true,
      );
      laid.add('shown');
      shown?.release();
      await Future.wait(ahead);

      expect(shown, isNotNull, reason: 'LIVENESS: made');
      expect(
        laid.indexOf('shown'),
        lessThan(laid.indexOf('b bare')),
        reason: 'asked last, laid before the last made ahead: $laid',
      );
    });
  });

  testWidgets('🚨a panel\'s picture is held for it: let go of by the store '
      'on its way to the show, it stays until the panel releases it (the '
      'store\'s 「HELD BY WHOEVER SHOWS IT」)', (tester) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      final picture = (await pictures.pictureOf(
        pictures.stackOf(at(0)),
        at(0),
        shouldAbort: () => false,
      ))!;
      final kept = picture.bytes;
      expect(kept, greaterThan(0), reason: 'LIVENESS: a frame is kept');

      pictures.store.letGo(pictures.keyOf(at(0)));
      expect(picture.gone, isTrue, reason: 'LIVENESS: the store let it go');
      expect(picture.bytes, kept, reason: 'the panel still holds it');

      picture.release();
      expect(picture.bytes, 0, reason: 'freed once the panel lets go too');
    });
  });

  testWidgets('a panel\'s picture is none where a canvas holds the frame as '
      'its own, and none is made under the frame\'s key beside it (F-473 · '
      'F-533-Q8)', (tester) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      final nodes = pictures.stackOf(at(0));
      await pictures.readIn(at(0));
      final key = pictures.keyOf(at(0));
      final canvas = Object();
      expect(
        await pictures.store.lay(
          key.standingOn(canvas),
          pictures.drawingNow(nodes, at(0)).frame,
        ),
        isNotNull,
        reason: 'LIVENESS: lent to the canvas',
      );

      expect(
        await pictures.pictureOf(nodes, at(0), shouldAbort: () => false),
        isNull,
      );
      expect(pictures.store.holds(key), isFalse);
    });
  });

  testWidgets('a frame is there by a canvas\'s own picture only while one is '
      'held — let go of, given back under the frame\'s key, or gone with '
      'every picture (F-473)', (tester) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      final nodes = pictures.stackOf(at(0));
      await pictures.readIn(at(0));
      final key = pictures.keyOf(at(0));
      final lent = key.standingOn(Object());
      Future<void> lend() async => expect(
        await pictures.store.lay(lent, pictures.drawingNow(nodes, at(0)).frame),
        isNotNull,
        reason: 'LIVENESS: lent to the canvas',
      );

      await lend();
      expect(pictures.has(at(0)), isTrue, reason: '⛔premise: lent');
      pictures.store.letGo(lent);
      expect(pictures.has(at(0)), isFalse, reason: 'let go of');
      pictures.store.letGo(lent);
      expect(pictures.has(at(0)), isFalse, reason: 'let go of again');

      final another = key.standingOn(Object());
      await lend();
      expect(
        await pictures.store.lay(
          another,
          pictures.drawingNow(nodes, at(0)).frame,
        ),
        isNotNull,
        reason: 'LIVENESS: lent to another canvas',
      );
      pictures.store.move(from: another, to: lent);
      pictures.store.letGo(lent);
      expect(
        pictures.has(at(0)),
        isFalse,
        reason: "one canvas's handed onto the other's, then let go",
      );

      await lend();
      pictures.store.move(from: lent, to: key);
      expect(pictures.store.holds(key), isTrue, reason: '⛔premise: given back');
      expect(
        pictures.store.holdsOneStandingOn(key),
        isFalse,
        reason: "the frame's own picture stands for no canvas",
      );
      pictures.store.letGo(key);
      expect(pictures.has(at(0)), isFalse, reason: 'given back, then let go');

      await lend();
      pictures.store.letGoWithItsTools();
      expect(pictures.has(at(0)), isFalse, reason: 'gone with every picture');
    });
  });

  // 🗣️F-569: what an edit left is found wherever the cel stands in the
  // tree — S5_BA's rows are in folders, nested.
  testWidgets('a picture made of a revision an edit left is let go of, its '
      'cel in a folder in a folder', (tester) async {
    await tester.runAsync(() async {
      final cels = storeOf(['a', 'b']);
      final images = LayerFrameImageCache(frameStore: cels);
      addTearDown(images.dispose);
      CompositeNode<CanvasStackRow> folder(
        List<CompositeNode<CanvasStackRow>> children,
      ) => CompositeGroup(
        children: children,
        opacity: 1,
        blendMode: LayerBlendMode.normal,
      );
      final store = aStoreOfPictures();
      addTearDown(store.dispose);
      final pictures = FramePictures(
        store: store,
        layerImages: images,
        stackOf: (picture) => [
          if (picture.frameIndex < 2)
            folder([
              folder([row('a')]),
            ]),
          row('b'),
        ],
        pageOf: (picture) => (
          canvasSize: picture.cut.canvasSize,
          pasteboardReach: PasteboardReach.whole,
          paintPaper: picture.paintPaper,
          paperBackground: ProjectBackground.defaultBackground,
          look: null,
        ),
      );
      for (final frame in [0, 2]) {
        final made = await pictures.make(at(frame), shouldAbort: () => false);
        expect(made, isTrue, reason: 'LIVENESS: frame $frame');
      }
      final withA = pictures.keyOf(at(0));
      final withoutA = pictures.keyOf(at(2));

      cels.markCelEdited(keyOf('a'));
      pictures.letGoOfLeftRevisions();

      expect(store.holds(withA), isFalse);
      expect(store.holds(withoutA), isTrue);
    });
  });

  testWidgets('a screen stacking the frame asks the warmer\'s own key', (
    tester,
  ) async {
    final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
    addTearDown(images.dispose);
    final pictures = picturesOf(images, both: true);
    for (final frame in [0, 2, 3]) {
      expect(
        pictures.keyOfStack(pictures.stackOf(at(frame)), at(frame)),
        pictures.keyOf(at(frame)),
      );
    }
    expect(pictures.keyOf(at(3)), isNot(pictures.keyOf(at(2))));
  });

  testWidgets('a cel with nothing in it is no part of the picture — and a '
      'frame of nothing is there by definition, on its paper or not: its '
      'page is drawn as it stands', (tester) async {
    final images = LayerFrameImageCache(frameStore: storeOf(['a']));
    addTearDown(images.dispose);
    final pictures = picturesOf(images, blank: 'nothing-drawn');
    final plain = FramePictures(
      store: pictures.store,
      layerImages: images,
      stackOf: (picture) => [row('a')],
      pageOf: pictures.pageOf,
    );
    expect(pictures.keyOf(at(0)), plain.keyOf(at(0)));

    final nothing = FramePictures(
      store: pictures.store,
      layerImages: images,
      stackOf: (picture) => [row('nothing-drawn'), row('nothing-either')],
      pageOf: pictures.pageOf,
    );
    for (final paintPaper in [false, true]) {
      final frame = at(0, paintPaper: paintPaper);
      expect(
        nothing.drawsOnlyItsPage(nothing.keyOf(frame)),
        isTrue,
        reason: 'paper $paintPaper',
      );
      expect(nothing.has(frame), isTrue, reason: 'paper $paintPaper');
      expect(nothing.partsToMake(frame), isEmpty, reason: 'paper $paintPaper');
    }
    expect(
      pictures.drawsOnlyItsPage(pictures.keyOf(at(0))),
      isFalse,
      reason: '⛔premise: a frame with a row in it is a picture to make',
    );
  });

  /// A cel donated with no drawing state — a layer's cels forked by an
  /// unlink, an independent clip's copies — had its pixels and no picture
  /// while the drawing state was asked beside the content (2026-10-10).
  /// ↩️Pinned on the row images, until a frame's one picture was all a
  /// screen drew (one-picture-per-frame ②-5b-1).
  testWidgets('🚨a cel donated without a drawing state is in the picture — '
      'the content alone says whether a cel has one', (tester) async {
    await tester.runAsync(() async {
      final store = BrushFrameStore()
        ..storeBakedSurface(
          keyOf('a'),
          storeOf(['a']).bakedSurfaceOrNull(keyOf('a'))!,
        );
      expect(
        store.frameOrNull(keyOf('a')),
        isNull,
        reason: '⛔premise: the donation alone, no drawing state',
      );
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      final frame = at(0, paintPaper: false);

      expect(await pictures.make(frame, shouldAbort: () => false), isTrue);

      final picture = pictures.store.peek(pictures.keyOf(frame))!;
      expect(
        pixelsOfPicture(picture, const ui.Rect.fromLTWH(1, 1, 1, 1))[3],
        0xFF,
        reason: 'its ink',
      );
    });
  });

  testWidgets('🚨one cel\'s failure is one cel\'s: the frame is laid without '
      'it, its throw handed on, and it is not read again', (tester) async {
    await tester.runAsync(() async {
      // a's file gone; b drawn.
      final reads = _CountsReads(keyOf('a'));
      final store = storeOf(['b'], store: storeWithGone('a', into: reads));
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images, both: true);

      await expectLater(
        pictures.make(at(3), shouldAbort: () => false),
        throwsA(anything),
      );
      final readOnce = reads.read;
      expect(readOnce, greaterThan(0), reason: '⛔premise: it was read');
      expect(images.unreadable.has(keyOf('a')), isTrue);
      expect(pictures.has(at(3)), isTrue, reason: 'b is in it');
      expect(
        pictures.standingOf(at(3)),
        (state: PictureState.there, cannotRead: true),
        reason: 'it is there, and the bar reads red',
      );
      expect(
        pictures.keyOf(at(3)),
        pictures.keyOf(at(2)),
        reason: 'the picture is of what it draws: b alone',
      );

      pictures.noteFailure(at(3));
      expect(
        pictures.standingOf(at(3)).state,
        PictureState.there,
        reason: '⛔the walk notes the throw it was handed: a frame that is '
            'there is no failure',
      );
      pictures.partsToMake(at(3));
      await pictures.bytesToMake(at(3));
      await pictures.readIn(at(3));
      expect(
        reads.read,
        readOnce,
        reason: '⛔not read again at the same content',
      );

      pictures.store.letGo(pictures.keyOf(at(3)));
      expect(
        pictures.standingOf(at(3)).state,
        PictureState.toCome,
        reason: '⛔nor one once its picture is let go: made again, as any '
            'frame not there — given up, b would never be shown again',
      );
    });
  });

  testWidgets('🚨a cel recorded at another canvas size is drawn without, and '
      'looked at afresh once the store\'s content moves — a resize heals it '
      'with no revision of its own', (tester) async {
    await tester.runAsync(() async {
      final store = storeOf(['a']);
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(
        images,
        drawnAt: const CanvasSize(width: 4 * tileSize, height: 4 * tileSize),
      );
      final key = pictures.keyOf(at(0));

      expect(await pictures.make(at(0), shouldAbort: () => false), isTrue);
      expect(pictures.has(at(0)), isTrue, reason: 'the paper alone');
      expect(pictures.keyOf(at(0)), isNot(key), reason: 'a is no part of it');
      expect(images.unreadable.has(keyOf('a')), isFalse, reason: 'a miss');
      final generation = store.celContentRevision.value;

      storeOf(['c'], store: store);
      expect(
        store.celContentRevision.value,
        greaterThan(generation),
        reason: '⛔CONTROL: a cel crossed empty → drawn, which moves the '
            'store\'s content as a resize\'s heal does',
      );

      expect(pictures.keyOf(at(0)), key, reason: 'a is asked for again');
      expect(pictures.has(at(0)), isFalse);
      expect(pictures.partsToMake(at(0)), {key});
    });
  });

  testWidgets('🚨but a cel that could not be read stays given up on — '
      '「영영실패」: a drawing made elsewhere does not read it again', (
    tester,
  ) async {
    final store = storeOf(['a']);
    final images = LayerFrameImageCache(frameStore: store);
    addTearDown(images.dispose);
    final pictures = picturesOf(images);
    final withA = pictures.keyOf(at(0));
    // How the cache keeps a cel whose reading threw.
    images.unreadable.note(keyOf('a'));
    final withoutA = pictures.keyOf(at(0));
    expect(withoutA, isNot(withA), reason: '⛔CONTROL');

    storeOf(['c'], store: store);

    expect(pictures.keyOf(at(0)), withoutA);
  });

  testWidgets('a frame whose making threw past its cels is not waited for, '
      'nor made again at that content — and a new content is a new frame', (
    tester,
  ) async {
    final store = storeOf(['a', 'b']);
    final images = LayerFrameImageCache(frameStore: store);
    addTearDown(images.dispose);
    final pictures = picturesOf(images);

    pictures.noteFailure(at(0));
    expect(pictures.standingOf(at(0)).state, PictureState.gaveUp);
    expect(
      pictures.standingOf(at(1)).state,
      PictureState.gaveUp,
      reason: 'the same frame',
    );
    expect(pictures.partsToMake(at(0)), isEmpty);
    expect(pictures.gaveUpAt(pictures.keyOf(at(0))), isTrue);
    expect(
      pictures.gaveUpAt(pictures.keyOf(at(2))),
      isFalse,
      reason: 'still to come is not given up on',
    );
    expect(pictures.standingOf(at(2)).state, PictureState.toCome);

    // Ink where a has none: its content moves.
    inkCelIn(
      store,
      keyOf('a'),
      canvasSize: canvasSize,
      at: CanvasPoint(x: tileSize + 1.0, y: 1),
      size: 2,
      tipShape: BrushTipShape.square,
      tileSize: tileSize,
    );
    expect(
      pictures.standingOf(at(0)).state,
      PictureState.toCome,
      reason: 'a was drawn on',
    );
    expect(pictures.partsToMake(at(0)), {pictures.keyOf(at(0))});
  });

  // 🔬검증/서피스 12-19 06:48 (card an-edit-can-start-from-an-empty-cel-
  // when-its-room-file-misses-a-read): the file let go, the cel read two
  // seconds on, and the frame stood on was white paper still.
  testWidgets('🚨a frame given up on for a cel refused this moment is to come '
      'again once that cel reads — and told of, its key the same', (
    tester,
  ) async {
    final drawn = storeOf(['a', 'b']);
    final store = BrushFrameStore();
    parkCold(store, {
      for (final cel in ['a', 'b'])
        keyOf(cel): drawn.bakedSurfaceOrNull(keyOf(cel))!,
    });
    void Function() away(String cel) {
      final park = File(
        store.bakedSnapshotForSave().cold[keyOf(cel)]!.filePath,
      );
      final moved = park.renameSync('${park.path}.away');
      return () => moved.renameSync(park.path);
    }

    final back = away('a');
    final images = LayerFrameImageCache(frameStore: store);
    addTearDown(images.dispose);
    final pictures = picturesOf(images);
    expect(store.bakedSurfaceOrNull(keyOf('a')), isNull);
    expect(store.isRefusedThisMoment(keyOf('a')), isTrue, reason: '⛔premise');
    final key = pictures.keyOf(at(0));
    pictures
      ..noteFailure(at(0))
      // A frame of b alone, whose making threw for no cel of its own.
      ..noteFailure(at(2));
    await tester.pump();
    var told = 0;
    pictures.givenUpMoved.addListener(() => told += 1);
    expect(pictures.gaveUpAt(key), isTrue);

    back();
    expect(store.bakedSurfaceOrNull(keyOf('a')), isNotNull);
    await tester.pump();

    expect(pictures.keyOf(at(0)), key, reason: 'the cel it was');
    expect(pictures.standingOf(at(0)).state, PictureState.toCome);
    expect(told, greaterThan(0), reason: 'who stands on it hears');
    expect(
      pictures.standingOf(at(2)).state,
      PictureState.gaveUp,
      reason: 'a frame no refused cel kept from being made is not let be',
    );
  });

  // 🚨Card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas
  // (1.0.2): 「알림이 한 번 뜬 뒤로는 앱이 말없이 앞 그림에 멈춘다」.
  testWidgets('🚨a frame the graphics device refused is given up on by why, '
      'till it is let be — then to come again, who stands on it told', (
    tester,
  ) async {
    final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
    addTearDown(images.dispose);
    final pictures = picturesOf(images);
    final refused = GpuRefused('a job too large');
    final (one, other) = (pictures.keyOf(at(0)), pictures.keyOf(at(2)));
    expect(pictures.refusalAt(one), isNull);

    pictures
      ..noteFailure(at(0), error: refused)
      ..noteFailure(at(2), error: StateError('the app\'s own'));
    await tester.pump();
    expect(pictures.gaveUpAt(one), isTrue);
    expect(pictures.refusalAt(one), same(refused));
    expect(pictures.gaveUpAt(other), isTrue);
    expect(pictures.refusalAt(other), isNull, reason: 'refused by no device');
    // Nor where the device is gone: another is opened for that.
    pictures.noteFailure(
      at(2),
      error: GpuRefused('the graphics device is gone'),
    );
    await tester.pump();
    expect(pictures.refusalAt(other), isNull);

    var told = 0;
    pictures.givenUpMoved.addListener(() => told += 1);
    pictures.letBe(pictures.keyOf(at(0, paintPaper: false)));
    await tester.pump();
    expect(told, 0, reason: 'none was given up on there');
    pictures.letBe(one);
    await tester.pump();
    expect(told, 1);
    expect(pictures.standingOf(at(0)).state, PictureState.toCome);
    expect(pictures.refusalAt(one), isNull);
    expect(pictures.gaveUpAt(other), isTrue, reason: 'it alone');
  });

  // 🔬검증/서피스 12-23 13:32 (the same card, on the build with the pin
  // above): the canvas blank with no pill, and blank still once the files
  // were let go. A cel drawn on is hot and kept nowhere — what the edit left
  // of it is held on in the run's room, and that read told no one.
  // ↩️The frame was given up on for that cel till 2026-12-27.
  testWidgets('🚨a frame of a cel drawn on, whose tiles the edit left would '
      'not read, is made without that cel — and with it once it reads', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final engine = ShellsWithNoBytes();
      final store = BrushFrameStore(shells: engine);
      final cel = keyOf('a');
      final inked = storeOf(['a']).bakedSurfaceOrNull(cel)!;
      parkCold(store, {cel: inked});
      store.storeBakedSurface(keyOf('b'), inked);
      final park = store.bakedSnapshotForSave().cold[cel]!.filePath;
      expect(store.bakedSurfaceOrNull(cel), isNotNull, reason: '⛔premise');
      store.letGoOfBytesTheEngineHolds();
      final shell = store.hotBakedSurfaceOrNull(cel)!;
      expect(shell.keptTileBytes, 0, reason: '⛔premise: no byte of it here');
      // Drawn on at its top right, where it had nothing.
      store.storeBakedSurface(
        cel,
        shell.copyWith(
          tiles: {
            ...shell.tiles,
            TileCoord(x: 1, y: 0): inked.tiles[TileCoord(x: 0, y: 0)]!,
          },
        ),
      );
      engine
        ..whole = false
        ..slots = false;
      final letGo = holdUnread(park);
      var held = true;
      void back() {
        if (held) {
          held = false;
          letGo();
        }
      }

      addTearDown(back);
      final images = LayerFrameImageCache(frameStore: store);
      addTearDown(images.dispose);
      final pictures = picturesOf(images, both: true);

      await madeWithoutA(pictures, at(3));
      expect(store.celsRefusedThisMoment, [cel]);

      back();
      await madeWithAOnceItReads(pictures, at(3), inHand: true);
    });
  }, skip: nothingIsHeldHere != null);

  // 🚨Card one-unread-cel-of-the-runs-room-keeps-its-whole-frame-from-being-
  // made (2026-12-27): one of the project file's was left out of its frame,
  // and one of the run's room kept the frame from being made at all.
  for (final kept in CelKeptIn.values.where((it) => it != CelKeptIn.movie)) {
    /// a and b [kept], a's file away — and how to bring it back.
    (BrushFrameStore, void Function() back) withoutA() {
      final drawn = storeOf(['a', 'b']);
      final cels = {
        for (final cel in ['a', 'b'])
          keyOf(cel): drawn.bakedSurfaceOrNull(keyOf(cel))!,
      };
      final store = BrushFrameStore();
      final String path;
      if (kept == CelKeptIn.runsRoom) {
        parkCold(store, cels);
        path = store.bakedSnapshotForSave().cold[keyOf('a')]!.filePath;
      } else {
        path = keepInAFile(store, cels)[keyOf('a')]!.filePath;
      }
      final away = File(path).renameSync('$path.away');
      return (store, () => away.renameSync(path));
    }

    testWidgets('🚨a cel kept in the ${kept.name} that would not read leaves '
        'its frame made of the rest, the frame told to lack it — and made '
        'with it once it reads', (tester) async {
      await tester.runAsync(() async {
        final (store, back) = withoutA();
        final images = LayerFrameImageCache(frameStore: store);
        addTearDown(images.dispose);
        final pictures = picturesOf(images, both: true);

        await madeWithoutA(pictures, at(3));

        back();
        await madeWithAOnceItReads(pictures, at(3));
      });
    });

    testWidgets('🚨a making given up once the cel of the ${kept.name} was '
        'found unread throws nothing: the frame without it is still to come',
        (tester) async {
      await tester.runAsync(() async {
        final (store, _) = withoutA();
        final images = LayerFrameImageCache(frameStore: store);
        addTearDown(images.dispose);
        final pictures = picturesOf(images, both: true);

        expect(
          await pictures.make(
            at(3),
            shouldAbort: () => images.unreadable.has(keyOf('a')),
          ),
          isFalse,
        );
        expect(
          pictures.standingOf(at(3)),
          (state: PictureState.toCome, cannotRead: true),
        );
      });
    });

    testWidgets('🚨a panel is cut from the frame made without a cel of the '
        '${kept.name} that would not read, and the failure told', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final (store, _) = withoutA();
        final images = LayerFrameImageCache(frameStore: store);
        addTearDown(images.dispose);
        final pictures = picturesOf(images, both: true);

        final picture = await pictures.pictureOf(
          pictures.stackOf(at(3)),
          at(3),
          shouldAbort: () => false,
          looks: CelLooks(store),
        );

        expect(
          tester.takeException(),
          isA<CelUnreadableNow>().having((it) => it.cel, 'cel', keyOf('a')),
        );
        expect(picture, isNotNull);
        expect(picture, same(pictures.store.peek(pictures.keyOf(at(3)))));
        picture?.release();
      });
    });

    testWidgets('🚨and a file\'s frame is stopped by it, not made without it '
        '(${kept.name})', (tester) async {
      await tester.runAsync(() async {
        final (store, _) = withoutA();
        final images = LayerFrameImageCache(frameStore: store);
        addTearDown(images.dispose);
        final pictures = picturesOf(images, both: true);

        await expectLater(
          pictures.pictureOf(
            pictures.stackOf(at(3)),
            at(3),
            shouldAbort: () => false,
            looks: CelLooks(store, forAFile: true),
          ),
          throwsA(isA<CelUnreadableNow>()),
        );
        expect(pictures.store.estimatedBytes, 0, reason: 'nothing laid');
      });
    });
  }

  // 🪶Card frame-panels-build-in-one-frame (2026-10-28): the storyboard's
  // bar asks this of every span of the film each time the panel is shown
  // again — asked as there, then failed, then red, it walked a frame's
  // stack two or three times.
  testWidgets('where a frame stands, and its red, are read off ONE walk of '
      'its stack — there, given up on or still to come', (tester) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      var walks = 0;
      final pictures = picturesOf(images, onWalk: () => walks += 1);
      expect(await pictures.make(at(2), shouldAbort: () => false), isTrue);
      pictures.noteFailure(at(0));

      for (final (picture, state) in [
        (at(2), PictureState.there),
        (at(0), PictureState.gaveUp),
        (at(2, paintPaper: false), PictureState.toCome),
      ]) {
        walks = 0;
        expect(
          pictures.standingOf(picture),
          (state: state, cannotRead: false),
        );
        expect(walks, 1, reason: '$state');
      }
    });
  });

  testWidgets('an interrupted making lands nothing and says so', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);

      expect(await pictures.make(at(0), shouldAbort: () => true), isFalse);
      expect(pictures.has(at(0)), isFalse);
      expect(
        pictures.standingOf(at(0)).state,
        PictureState.toCome,
        reason: 'not a failure',
      );
    });
  });

  testWidgets('🗣️F-529: so does one left while it stands in the store\'s '
      'line — no raster for it, and the walk is told it did not land', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);

      // Asked as it begins, once its cels are read, and for its turn: it is
      // past those, in the line, when it is left.
      var asked = 0;
      expect(await pictures.make(at(0), shouldAbort: () => ++asked > 3), isFalse);

      expect(pictures.has(at(0)), isFalse);
    });
  });

  // 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  // 않고 새 장치를 열어 사본으로 되살린다」.
  testWidgets('what the frames stand on goes with its engine: every '
      'picture, the chains held, and the word that a frame\'s making threw '
      '— each frame is to come, as if for the first time', (tester) async {
    await tester.runAsync(() async {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      addTearDown(pictures.dispose);
      expect(await pictures.make(at(2), shouldAbort: () => false), isTrue);
      pictures.noteFailure(at(0));
      // A chain held: asked for again, it answers to the number it has.
      final held = pictures.heldNodes.idOf('a chain');
      pictures.heldNodes.settleOnce(null);
      expect(pictures.heldNodes.idOf('a chain'), held, reason: '⛔premise');
      pictures.heldNodes.settleOnce(null);
      var went = 0;
      pictures.store.wentWithItsTools.addListener(() => went += 1);

      pictures.letGoWithTheirEngine();

      expect(went, 1);
      expect(pictures.has(at(2)), isFalse);
      expect(pictures.standingOf(at(2)).state, PictureState.toCome);
      expect(pictures.standingOf(at(0)).state, PictureState.toCome);
      expect(pictures.heldNodes.idOf('a chain'), isNot(held));
      pictures.heldNodes.settleOnce(null);

      expect(await pictures.make(at(0), shouldAbort: () => false), isTrue);
      expect(pictures.has(at(0)), isTrue, reason: 'laid with the next tools');
    });
  });

  // 🗣️the-screen-shows-a-frame-the-green-band-leaves-empty (유저
  // 2026-11-15): a frame a canvas made was on the screen, and the green
  // band filled there only once the walk moved on — it heard the walk's
  // progress, and a canvas lays the frame it stands on without the walk.
  testWidgets('🚨a bar of the frames ready hears where a frame stands move: '
      'a picture a canvas laid, and let go of; a cel of it found '
      'unreadable; a making given up on, and that word let be with the '
      'engine; a cel drawn on', (tester) async {
    await tester.runAsync(() async {
      final cels = storeOf(['a', 'b']);
      final images = LayerFrameImageCache(frameStore: cels);
      addTearDown(images.dispose);
      final pictures = picturesOf(images);
      addTearDown(pictures.dispose);
      var told = 0;
      pictures.standingMoved.addListener(() => told += 1);
      Future<void> through() => Future<void>.delayed(Duration.zero);

      expect(
        await pictures.makeShown(
          [row('a')],
          at(0),
          shouldAbort: () => false,
        ),
        isTrue,
      );
      await through();
      expect(pictures.standingOf(at(0)).state, PictureState.there);
      expect(told, isPositive, reason: 'a canvas laid it');

      told = 0;
      pictures.store.letGo(pictures.keyOf(at(0)));
      await through();
      expect(pictures.standingOf(at(0)).state, PictureState.toCome);
      expect(told, isPositive, reason: 'let go of');

      told = 0;
      images.unreadable.note(keyOf('a'));
      expect(pictures.standingOf(at(0)).cannotRead, isTrue);
      expect(told, isPositive, reason: 'a cel of it found unreadable');

      told = 0;
      pictures.noteFailure(at(2));
      expect(told, 0, reason: 'a view may note it as it paints');
      await through();
      expect(told, isPositive, reason: 'given up on');

      told = 0;
      pictures.letGoWithTheirEngine();
      await through();
      expect(pictures.standingOf(at(2)).state, PictureState.toCome);
      expect(told, isPositive, reason: 'no picture went: the word did');

      told = 0;
      inkCelIn(
        cels,
        keyOf('b'),
        canvasSize: canvasSize,
        at: CanvasPoint(x: tileSize + 1.0, y: 1),
        size: 2,
        tipShape: BrushTipShape.square,
        tileSize: tileSize,
      );
      await through();
      expect(told, isPositive, reason: 'a cel drawn on');
    });
  });

  test('the budget\'s order: each picture is wanted at the soonest step that '
      'shows it, and a picture no step shows is not wanted at all', () {
    final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
    addTearDown(images.dispose);
    final pictures = picturesOf(images);
    var playhead = 2;
    final demand = PlayingDemand(
      lap: const PlaybackLap.whole(4),
      loops: () => true,
      playhead: () => playhead,
      picturesOf: (frame) => [at(frame)],
      playlistFrameOf: (cutId, frame) => frame,
    );
    final a = pictures.keyOf(at(0));
    final b = pictures.keyOf(at(2));
    // A room that holds every step: nothing to come weighs anything.
    int? Function(FramePictureKey) wantedAt(FrameDemand? demand) =>
        pictures.wantedAt(demand, room: 1 << 40, toComeWeighs: 0);

    final wanted = wantedAt(demand);
    expect(wanted(b), 0);
    expect(wanted(a), 2, reason: 'lapped');
    expect(
      wanted(pictures.keyOf(at(0, paintPaper: false))),
      isNull,
      reason: 'no step shows a without its paper',
    );
    expect(wantedAt(null)(a), isNull);

    playhead = 0;
    final again = wantedAt(demand);
    expect(again(a), 0);
    expect(again(b), 2);
  });

  test('🗣️a picture past the window the room holds is wanted by no step the '
      'budget asks of — the walk goes no further than the room (Q4 = drop, '
      '11-26; card conte-view-playback-costs-three-times-the-cpu-on-a-1500-'
      'cut-file)', () {
    final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
    addTearDown(images.dispose);
    final pictures = picturesOf(images);
    var walked = 0;
    final demand = PlayingDemand(
      lap: const PlaybackLap.whole(4),
      loops: () => true,
      playhead: () => 2,
      picturesOf: (frame) {
        walked += 1;
        return [at(frame)];
      },
      playlistFrameOf: (cutId, frame) => frame,
    );
    // b, at steps 0 and 1, fits; a, at steps 2 and 3, does not — whatever
    // the engine's other stores leave unowned, which comes off the room.
    const weighs = 1 << 40;
    final wanted = pictures.wantedAt(
      demand,
      room: weighs + weighs ~/ 2,
      toComeWeighs: weighs,
    );

    expect(wanted(pictures.keyOf(at(2))), 0);
    expect(wanted(pictures.keyOf(at(0))), isNull, reason: 'past the room');
    expect(walked, 3, reason: 'the step that did not fit is the last asked');
  });

  test('a picture a step shows twice — two tracks on one frame — takes the '
      'room once', () {
    final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
    addTearDown(images.dispose);
    final pictures = picturesOf(images);
    final demand = PlayingDemand(
      lap: const PlaybackLap.whole(4),
      loops: () => true,
      playhead: () => 2,
      picturesOf: (frame) => [at(frame), at(frame)],
      playlistFrameOf: (cutId, frame) => frame,
    );
    const weighs = 1 << 40;
    final wanted = pictures.wantedAt(
      demand,
      room: weighs + weighs ~/ 2,
      toComeWeighs: weighs,
    );

    expect(wanted(pictures.keyOf(at(2))), 0);
  });

  // 🔬Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
  // (2026-12-04): the window and the room the walk makes for its picture
  // were two walks of each picture made, each reading every step anew.
  group('the walks of one stretch read each frame once', () {
    ({FramePictures pictures, PlayingDemand demand, List<int> asked}) aRun({
      int playhead = 0,
    }) {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final asked = <int>[];
      return (
        pictures: picturesOf(images),
        demand: PlayingDemand(
          lap: const PlaybackLap.whole(4),
          loops: () => true,
          playhead: () => playhead,
          picturesOf: (frame) {
            asked.add(frame);
            return [at(frame)];
          },
          playlistFrameOf: (cutId, frame) => frame,
        ),
        asked: asked,
      );
    }

    /// The window and the room's order, as the walk asks them of each
    /// picture it makes: what is held and to come, then what is to come.
    void bothWalks(FramePictures pictures, FrameDemand demand) {
      pictures.windowOf(demand, room: 1 << 40, toComeWeighs: 1);
      pictures.wantedAt(demand, room: 1 << 40, toComeWeighs: 1)(
        pictures.keyOf(at(0)),
      );
    }

    test('two walks inside one ask the demand for each step once', () {
      final (:pictures, :demand, :asked) = aRun();
      pictures.walkingOnce(() => bothWalks(pictures, demand));
      expect(asked, [0, 1, 2, 3]);
    });

    test('CONTROL: apart, each walk asks for every step', () {
      final (:pictures, :demand, :asked) = aRun();
      bothWalks(pictures, demand);
      expect(asked, [0, 1, 2, 3, 0, 1, 2, 3]);
    });

    test('a walk after the stretch reads the steps anew', () {
      final (:pictures, :demand, :asked) = aRun();
      pictures.walkingOnce(() => bothWalks(pictures, demand));
      asked.clear();
      pictures.wantedAt(demand, room: 1 << 40, toComeWeighs: 1)(
        pictures.keyOf(at(0)),
      );
      expect(asked, [0, 1, 2, 3]);
    });

    test('the window says nothing of a picture past it, though the walk '
        'after it read on', () {
      final (:pictures, :demand, asked: _) = aRun();
      const weighs = 1 << 40;
      final window = pictures.walkingOnce(() {
        final window = pictures.windowOf(
          demand,
          room: weighs + weighs ~/ 2,
          toComeWeighs: weighs,
        );
        pictures.wantedAt(demand, room: 1 << 50, toComeWeighs: 0)(
          pictures.keyOf(at(0)),
        );
        return window;
      });
      expect(window!.last, 1, reason: '⛔premise: a fits, b does not');
      expect(window.wantedAt(pictures.keyOf(at(0))), 0);
      expect(
        window.wantedAt(pictures.keyOf(at(2))),
        isNull,
        reason: 'past the window',
      );
    });

    test('another demand inside it is read as its own', () {
      final (:pictures, :demand, asked: _) = aRun();
      final other = aRun(playhead: 2).demand;
      final (b, a) = pictures.walkingOnce(() {
        pictures.windowOf(demand, room: 1 << 40, toComeWeighs: 1);
        final wanted = pictures.wantedAt(
          other,
          room: 1 << 40,
          toComeWeighs: 1,
        );
        return (wanted(pictures.keyOf(at(2))), wanted(pictures.keyOf(at(0))));
      });
      expect(b, 0, reason: 'under its own playhead');
      expect(a, 2);
    });
  });

  // 🔬Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
  // (2026-12-03, Surface, the 1500-cut test file): each panel's shot walked
  // the window whole to let its picture go — 44 shots in 10 s of the conte
  // playback, ~9,000 steps each, for pictures the next few steps want.
  group('🚨a picture asked of alone is wanted where the budget\'s order '
      'wants it, the walk ending at the step that shows it', () {
    // b at every step but one; a at step 300 alone.
    ({FramePictures pictures, FrameDemand demand, List<int> walked}) film() {
      final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
      addTearDown(images.dispose);
      final walked = [0];
      return (
        pictures: picturesOf(images),
        demand: PlayingDemand(
          lap: const PlaybackLap.whole(400),
          loops: () => true,
          playhead: () => 0,
          picturesOf: (frame) {
            walked[0] += 1;
            return [at(frame == 300 ? 0 : 2)];
          },
          playlistFrameOf: (cutId, frame) => frame,
        ),
        walked: walked,
      );
    }

    test('a room that holds every step', () {
      final (:pictures, :demand, :walked) = film();
      final a = pictures.keyOf(at(0));
      final b = pictures.keyOf(at(2));
      final bare = pictures.keyOf(at(0, paintPaper: false));
      bool wanted(FramePictureKey key) => pictures.wantedWithin(
        key,
        demand,
        room: 1 << 40,
        toCome: (bytes: 0, from: 0),
      );

      walked[0] = 0;
      expect(wanted(b), isTrue);
      expect(walked.single, 1, reason: 'the first step shows it');

      walked[0] = 0;
      expect(wanted(a), isTrue);
      expect(walked.single, 301, reason: 'step 300 shows it');

      walked[0] = 0;
      expect(wanted(bare), isFalse, reason: 'no step shows a without paper');
      expect(walked.single, 400, reason: 'every step, to say none does');

      final order = pictures.wantedAt(demand, room: 1 << 40, toComeWeighs: 0);
      for (final key in [a, b, bare]) {
        expect(wanted(key), order(key) != null, reason: '⛔CONTROL: $key');
      }
    });

    test('a room that holds the steps before a', () {
      final (:pictures, :demand, walked: _) = film();
      const weighs = 1 << 40;
      final a = pictures.keyOf(at(0));
      final b = pictures.keyOf(at(2));
      bool wanted(FramePictureKey key) => pictures.wantedWithin(
        key,
        demand,
        room: weighs + weighs ~/ 2,
        toCome: (bytes: weighs, from: 0),
      );

      expect(wanted(b), isTrue);
      expect(wanted(a), isFalse, reason: 'past the room');
      final order = pictures.wantedAt(
        demand,
        room: weighs + weighs ~/ 2,
        toComeWeighs: weighs,
      );
      expect(order(a), isNull, reason: '⛔CONTROL: the budget\'s order');
    });
  });

  group('🚨a frame takes its turn in the quiet between a run\'s held frames '
      'before it is rastered', () {
    ({int fromMicros, int untilMicros})? quiet;
    late Completer<void> moved;

    /// Frame 0 shows cel a, taking its turns in [quiet].
    FramePictures inTheQuiet(LayerFrameImageCache images) {
      quiet = (fromMicros: 0, untilMicros: 0);
      moved = Completer<void>();
      return picturesOf(
        images,
        quietTurns: QuietTurns(
          clock: QuietClock(
            quiet: () => quiet,
            now: () => 0,
            wait: (_) async {},
            moved: () => moved.future,
          ),
        ),
      );
    }

    testWidgets('a frame the quiet has no room for is made once the quiet '
        'moves', (tester) async {
      await tester.runAsync(() async {
        final images = LayerFrameImageCache(frameStore: storeOf(['a']));
        addTearDown(images.dispose);
        final pictures = inTheQuiet(images);

        var made = false;
        final making = pictures
            .make(at(0), shouldAbort: () => false)
            .then((landed) => made = landed);
        await pumpEventQueue();
        expect(made, isFalse, reason: 'its turn has not come');
        expect(pictures.has(at(0)), isFalse);

        // The run stood: nothing is held, and there is no quiet to keep.
        quiet = null;
        moved.complete();
        await making;

        expect(made, isTrue);
        expect(pictures.has(at(0)), isTrue);
      });
    });

    testWidgets('🚨a frame the run shows next is made at once, whatever the '
        'quiet', (tester) async {
      await tester.runAsync(() async {
        final images = LayerFrameImageCache(frameStore: storeOf(['a']));
        addTearDown(images.dispose);
        final pictures = inTheQuiet(images);

        expect(
          await pictures.make(at(0), shouldAbort: () => false, due: () => true),
          isTrue,
        );
        expect(pictures.has(at(0)), isTrue);
      });
    });

    testWidgets('a frame stood down while it waits for its turn lands '
        'nothing', (tester) async {
      await tester.runAsync(() async {
        final images = LayerFrameImageCache(frameStore: storeOf(['a']));
        addTearDown(images.dispose);
        final pictures = inTheQuiet(images);
        var stoodDown = false;
        final making = pictures.make(at(0), shouldAbort: () => stoodDown);
        await pumpEventQueue();

        stoodDown = true;
        moved.complete();

        expect(await making, isFalse);
        expect(pictures.has(at(0)), isFalse);
        expect(
          pictures.standingOf(at(0)).state,
          PictureState.toCome,
          reason: 'not a failure',
        );
      });
    });

    testWidgets('🚨a frame that lands says how long a frame takes: the next '
        'one that would land past the quiet waits for the quiet after it', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final images = LayerFrameImageCache(frameStore: storeOf(['a', 'b']));
        addTearDown(images.dispose);
        // Each look at the clock is a millisecond on, and each quiet ends
        // 2.5ms after it is asked for: room for a frame that takes nothing,
        // none for one that took a look's millisecond.
        var now = 0;
        final moved = Completer<void>();
        final pictures = picturesOf(
          images,
          quietTurns: QuietTurns(
            clock: QuietClock(
              quiet: () => (fromMicros: 0, untilMicros: now + 2500),
              now: () => now += 1000,
              wait: (_) async {},
              moved: () => moved.future,
            ),
          ),
        );
        expect(await pictures.make(at(0), shouldAbort: () => false), isTrue);

        var made = false;
        final making = pictures
            .make(at(2), shouldAbort: () => false)
            .then((landed) => made = landed);
        await pumpEventQueue();
        expect(made, isFalse, reason: 'the frame before it took longer');

        // Each quiet too short for it asks a frame for less.
        moved.complete();
        expect(await making, isTrue);
        expect(pictures.has(at(2)), isTrue);
      });
    });

    testWidgets('🚨while frames are held, a frame is made once the GPU is '
        'done with it — what walks the frames goes on from there', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final images = LayerFrameImageCache(frameStore: storeOf(['a']));
        addTearDown(images.dispose);
        final gpu = Completer<void>();
        final pictures = picturesOf(
          images,
          quietTurns: QuietTurns(
            clock: QuietClock(
              quiet: () => (fromMicros: 0, untilMicros: 1000000),
              now: () => 0,
              wait: (_) async {},
              moved: () => Completer<void>().future,
              held: () => true,
              gpuDone: () => gpu.future,
            ),
          ),
        );

        var made = false;
        final making = pictures
            .make(at(0), shouldAbort: () => false)
            .then((landed) => made = landed);
        await pollUntil(() => pictures.has(at(0)));
        await pumpEventQueue();
        expect(pictures.has(at(0)), isTrue);
        expect(made, isFalse, reason: 'laid, but the GPU is not done with it');

        gpu.complete();
        expect(await making, isTrue);
      });
    });

    testWidgets('🚨a frame found to draw its page alone takes no turn: it is '
        'there by definition, with no quiet at all', (tester) async {
      await tester.runAsync(() async {
        final images = LayerFrameImageCache(frameStore: storeOf(['a']));
        addTearDown(images.dispose);
        // a is recorded at another canvas size: the store says it is drawn,
        // and its drawing finds nothing of it — the frame is its page.
        var turnsAsked = 0;
        final pictures = picturesOf(
          images,
          drawnAt: const CanvasSize(width: 4 * tileSize, height: 4 * tileSize),
          quietTurns: QuietTurns(
            clock: QuietClock(
              quiet: () {
                turnsAsked += 1;
                return (fromMicros: 0, untilMicros: 0);
              },
              now: () => 0,
              wait: (_) async {},
              moved: () => Completer<void>().future,
            ),
          ),
        );
        expect(
          pictures.has(at(0)),
          isFalse,
          reason: '⛔CONTROL: a is drawn by the store\'s word until looked at',
        );

        var made = false;
        unawaited(
          pictures
              .make(at(0), shouldAbort: () => false)
              .then((landed) => made = landed),
        );
        await pumpEventQueue();

        expect(made, isTrue, reason: 'no quiet was waited for');
        expect(turnsAsked, 0);
        expect(pictures.has(at(0)), isTrue, reason: 'its page alone');
      });
    });
  });
}

/// A store that counts the readings of [key]'s pixels here — a frame made
/// ahead looks at its cels in the store itself ([CelRead.look], card
/// `one-cut-of-fnk02-holds-nine-gigabytes`), ahead of its drawing and as
/// it draws.
///
/// ⚠️IT READS THEM AS THE STORE DOES: what a cel that could not be read is
/// remembered by is the image cache's record
/// ([LayerFrameImageCache.unreadable]), kept by the drawing's reading — a
/// stand-in for the reading would stand in for the record as well.
class _CountsReads extends BrushFrameStore {
  _CountsReads(this.key);

  final BrushFrameKey key;
  int read = 0;

  @override
  BitmapSurface? currentSurfaceWithoutReplay(
    BrushFrameKey key, {
    required CanvasSize canvasSize,
    CelRead read = CelRead.use,
  }) {
    if (key == this.key) {
      this.read += 1;
    }
    return super.currentSurfaceWithoutReplay(
      key,
      canvasSize: canvasSize,
      read: read,
    );
  }
}
