import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/frame_on_canvas.dart'
    show CanvasFrameScreen;
import 'package:anicel/src/ui/canvas/presses_wait_for_the_frame.dart';
import 'package:anicel/src/ui/playback/engine_frame_picture_store.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/playback/moves_wait_for_their_pictures.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';
import 'package:anicel/src/ui/session/stands_with_its_picture.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/an_effect_sampled.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/the_places_failures_say.dart';

/// the-standing-canvas-composes-a-frame-twice-before-its-picture-Q1 = B
/// (유저 2026-11-18, 「임시 그리기를 뺀다」): a canvas that stands goes to a
/// frame with its picture — the playhead stands on the frame shown until
/// the frame moved to has its picture, and goes with it
/// ([StandsWithItsPicture]); a press meanwhile is the frame moved to's,
/// from its first point (11-15 ① (나), [PressesWaitForTheFrame]).
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 16, height: 16);

  final cut = Cut(
    id: const CutId('c'),
    name: 'c',
    duration: 3,
    canvasSize: canvasSize,
    layers: const [],
  );
  final otherCut = Cut(
    id: const CutId('o'),
    name: 'o',
    duration: 3,
    canvasSize: canvasSize,
    layers: const [],
  );
  final thirdCut = Cut(
    id: const CutId('t'),
    name: 't',
    duration: 3,
    canvasSize: canvasSize,
    layers: const [],
  );

  /// The cut with [id] in the project the moves go about.
  Cut? cutWith(CutId id) => {
    for (final known in [cut, otherCut, thirdCut]) known.id: known,
  }[id];

  BrushFrameKey keyOf(int frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: cut.id,
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId('f$frame')),
  );

  /// Three frames, each a cel of its own colour.
  FramePictures threeFrames({
    EngineFramePictureStore<FramePictureKey>? laidBy,
  }) {
    final store = BrushFrameStore();
    for (final (frame, colour) in [
      (0, 0xFF0000FF),
      (1, 0xFFFF0000),
      (2, 0xFF00FF00),
    ]) {
      inkCelIn(
        store,
        keyOf(frame),
        canvasSize: canvasSize,
        at: CanvasPoint(x: 8, y: 8),
        size: 14,
        tipShape: BrushTipShape.square,
        color: colour,
      );
    }
    final pictures = laidBy ?? aStoreOfPictures();
    addTearDown(pictures.dispose);
    return FramePictures(
      store: pictures,
      layerImages: LayerFrameImageCache(frameStore: store),
      stackOf: (picture) => [
        // Blurred, so a frame laid holds a chain of its own: a canvas that
        // goes to it keeps it for the pen (`heldNodes`).
        CompositeGroup<CanvasStackRow>(
          effects: [
            fx(EffectKind.blur, {'blurriness': 1}),
          ],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          children: [
            CompositeLeaf<CanvasStackRow>(
              CanvasLayerImageRequest(
                frameKey: keyOf(picture.frameIndex),
                opacity: 1,
              ),
            ),
          ],
        ),
      ],
      pageOf: (picture) => (
        canvasSize: picture.cut.canvasSize,
        pasteboardReach: PasteboardReach.none,
        paintPaper: picture.paintPaper,
        paperBackground: ProjectBackground.defaultBackground,
        look: null,
      ),
    );
  }

  DemandedPicture frameOf(Cut of, int frame) =>
      standingPicturesOf(of, frame, OnionSkinPlacement.inPlace).frame;

  DemandedPicture frameAt(int frame) => frameOf(cut, frame);

  /// A session's frame, and the moves of its playhead.
  ({
    StandsWithItsPicture moves,
    FramePictures pictures,
    ValueNotifier<int> frame,
    ValueNotifier<Cut> cutStood,
  })
  aSession({
    EngineFramePictureStore<FramePictureKey>? laidBy,
    CanvasFrameScreen? shownOn,
  }) {
    final pictures = threeFrames(laidBy: laidBy);
    final frame = ValueNotifier<int>(0);
    final cutStood = ValueNotifier<Cut>(cut);
    final moves = StandsWithItsPicture(
      pictures: () => pictures,
      cut: () => cutStood.value,
      cutById: cutWith,
      stoodOn: (cut, _) => cut,
      frame: () => frame.value,
      placement: () => OnionSkinPlacement.inPlace,
      shownOn: () => shownOn,
      stand: () => frame.value,
    );
    addTearDown(moves.dispose);
    addTearDown(frame.dispose);
    addTearDown(cutStood.dispose);
    return (moves: moves, pictures: pictures, frame: frame, cutStood: cutStood);
  }

  /// What a point is, as a hand would say it.
  String kindOf(PointerEvent event) => switch (event) {
    PointerDownEvent() => 'down',
    PointerMoveEvent() => 'move',
    PointerUpEvent() => 'up',
    _ => 'cancel',
  };

  Future<void> make(WidgetTester tester, FramePictures pictures, int frame) =>
      tester.runAsync(
        () => pictures.make(frameAt(frame), shouldAbort: () => false),
      );

  /// A step of the playhead [by] frames, counted from where it stands when
  /// it is taken: [walked] hears each frame it lands on.
  void stepOn(
    StandsWithItsPicture moves,
    ValueNotifier<int> frame,
    List<int> walked, {
    int by = 1,
    bool repeated = false,
  }) => moves.inTurn(() {
    final to = frame.value + by;
    moves.moveTo(to, () {
      walked.add(to);
      frame.value = to;
    });
  }, repeated: repeated);

  /// A canvas of [moves] that [took] each point it takes — where it stands
  /// on the screen.
  Future<Offset> aCanvasOf(
    WidgetTester tester,
    StandsWithItsPicture moves,
    void Function(PointerEvent event) took,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 100,
            height: 100,
            child: PressesWaitForTheFrame(
              standing: (moves: moves, stands: true, isLaidOut: () => true),
              isLaidOut: () => true,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: took,
                onPointerMove: took,
                onPointerUp: took,
                onPointerCancel: took,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    return tester.getTopLeft(find.byType(PressesWaitForTheFrame));
  }

  testWidgets('a move to a frame with no picture stands on the frame shown '
      'till the picture is there, and goes with it', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);

    expect(
      s.pictures.heldNodes.heldBytes,
      0,
      reason: '⛔premise: the frame shown was made ahead',
    );
    s.moves.moveTo(1, () => s.frame.value = 1);

    expect(s.frame.value, 0, reason: 'the playhead stands on the frame shown');
    expect(s.moves.waitsFor.value, 1);
    expect(s.pictures.has(frameAt(1)), isFalse);
    expect(
      await settleAsync(tester, () => s.frame.value == 1),
      isTrue,
      reason: 'it goes once the picture is there',
    );
    expect(s.pictures.has(frameAt(1)), isTrue);
    expect(
      s.pictures.heldNodes.heldBytes,
      greaterThan(0),
      reason: 'made as the canvas that goes to it makes it: its chains held '
          'for the pen',
    );
    expect(s.moves.waitsFor.value, isNull);
  });

  // Card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas:
  // the canvas that goes there says why it has none (`RefusedFramePill`).
  testWidgets('a move to a frame whose making threw goes there all the same, '
      'and the frame is given up on by what threw', (tester) async {
    final refused = GpuRefused('a job too large');
    final s = aSession(laidBy: StoreWhoseLaysThrow(refused));
    s.pictures.noteFailure(frameAt(0));
    s.moves.shownBy(tester);
    s.moves.moveTo(1, () => s.frame.value = 1);
    expect(s.frame.value, 0, reason: '⛔premise: it waits for the picture');

    final (:said, :stop) = hearTheirPlaces();
    final went = await settleAsync(tester, () => s.frame.value == 1);
    stop();
    expect(went, isTrue);
    expect(tester.takeException(), same(refused));
    expect(said, [(of: 'cc', frame: 1)]);
    expect(
      s.pictures.refusalAt(s.pictures.keyOf(frameAt(1))),
      same(refused),
    );
  });

  testWidgets('a move to a frame with its picture goes at once', (
    tester,
  ) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    await make(tester, s.pictures, 2);
    s.moves.shownBy(tester);

    s.moves.moveTo(2, () => s.frame.value = 2);

    expect(s.frame.value, 2);
    expect(s.moves.waitsFor.value, isNull);
  });

  /// Card a-jumped-to-frame-reaches-the-canvas-90-ms-after-the-hand.
  group('🚨a move to a frame with its picture is drawn on the canvas\'s screen '
      'unseen, and lands once the screen has it', () {
    /// A session standing on 0 with every picture there, on a screen that
    /// draws ahead — and the frames landed on.
    Future<
      ({
        StandsWithItsPicture moves,
        List<({int frame, Completer<void> whole})> drawn,
        List<int> landed,
        List<({int frame, Object stand})> putUp,
        void Function(int frame) goTo,
        void Function(int frame) goesTo,
        ValueNotifier<Cut> cutStood,
        FramePictures pictures,
      })
    >
    onAScreen(WidgetTester tester, {List<int> made = const [0, 1, 2]}) async {
      final screen = AScreenToldOf()..drawnAhead = [];
      final s = aSession(shownOn: screen);
      for (final frame in made) {
        await make(tester, s.pictures, frame);
      }
      s.moves.shownBy(tester);
      final landed = <int>[];
      return (
        moves: s.moves,
        drawn: screen.drawnAhead!,
        landed: landed,
        putUp: screen.putUp,
        goTo: (int frame) => s.moves.moveTo(frame, () {
          landed.add(frame);
          s.frame.value = frame;
        }),
        goesTo: (int frame) => s.frame.value = frame,
        cutStood: s.cutStood,
        pictures: s.pictures,
      );
    }

    testWidgets('the one asked for', (tester) async {
      final s = await onAScreen(tester);

      s.goTo(2);
      await tester.pump();
      expect([for (final one in s.drawn) one.frame], [2]);
      expect(s.landed, isEmpty);
      expect(s.moves.waitsFor.value, 2);

      expect(s.putUp, isEmpty);

      s.drawn.single.whole.complete();
      await tester.idle();
      expect(s.landed, [2]);
      expect(
        s.putUp,
        [(frame: 2, stand: 2)],
        reason: 'as the playhead stands there, no frame of the app\'s between',
      );
      expect(s.moves.waitsFor.value, isNull);
      await tester.pump();
    });

    testWidgets('one whose picture had to be made, once it is', (
      tester,
    ) async {
      final s = await onAScreen(tester, made: [0]);

      s.goTo(1);
      expect(s.drawn, isEmpty);
      expect(await settleAsync(tester, () => s.drawn.isNotEmpty), isTrue);
      expect(s.pictures.has(frameAt(1)), isTrue);
      expect(s.landed, isEmpty);

      s.drawn.single.whole.complete();
      await tester.idle();
      expect(s.landed, [1]);
      await tester.pump();
    });

    testWidgets('what is being drawn is shown, and the newest asked goes '
        'after it — a hand quicker than the GPU sees the playhead walk', (
      tester,
    ) async {
      final s = await onAScreen(tester);

      s.goTo(1);
      s.goTo(0);
      s.goTo(2);
      expect([for (final one in s.drawn) one.frame], [1]);
      expect(s.moves.waitsFor.value, 2);

      s.drawn.first.whole.complete();
      await tester.idle();
      expect(s.landed, [1], reason: 'drawn, it is shown');
      expect(s.putUp, [(frame: 1, stand: 1)]);
      expect(s.moves.waitsFor.value, 2);
      expect(
        [for (final one in s.drawn) one.frame],
        [1],
        reason: 'the next is drawn once a frame of the app\'s showed it',
      );

      await tester.pump();
      expect([for (final one in s.drawn) one.frame], [1, 2]);
      expect(s.landed, [1]);
      s.drawn.last.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2], reason: '0, passed over, is never stood on');
      expect(s.moves.waitsFor.value, isNull);
      await tester.pump();
    });

    testWidgets('one asked for between a landing and the frame that shows '
        'it waits for that frame', (tester) async {
      final s = await onAScreen(tester);
      s.goTo(1);
      s.drawn.single.whole.complete();
      await tester.idle();
      expect(s.landed, [1], reason: '⛔premise');

      s.goTo(2);
      expect(s.landed, [1]);
      expect(s.drawn, hasLength(1));

      await tester.pump();
      expect([for (final one in s.drawn) one.frame], [1, 2]);
      s.drawn.last.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2]);
      await tester.pump();
    });

    testWidgets('the newest, its picture still being made as the one before '
        'it shows, is drawn once it is made', (tester) async {
      final s = await onAScreen(tester, made: [0, 1]);
      s.goTo(1);
      s.goTo(2);
      s.drawn.single.whole.complete();
      await tester.idle();
      await tester.pump();
      expect(s.landed, [1]);

      expect(await settleAsync(tester, () => s.drawn.length == 2), isTrue);
      expect(s.drawn.last.frame, 2);
      expect(s.pictures.has(frameAt(2)), isTrue);
      expect(s.landed, [1]);
      s.drawn.last.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2]);
      await tester.pump();
    });

    testWidgets('the newest, its picture made while the one before it is '
        'drawn, goes after it', (tester) async {
      final s = await onAScreen(tester, made: [0, 1]);
      s.goTo(1);
      s.goTo(2);
      expect(
        await settleAsync(tester, () => s.pictures.has(frameAt(2))),
        isTrue,
      );
      await tester.pump();
      expect([for (final one in s.drawn) one.frame], [1]);

      s.drawn.single.whole.complete();
      await tester.idle();
      await tester.pump();
      expect([for (final one in s.drawn) one.frame], [1, 2]);
      s.drawn.last.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2]);
      await tester.pump();
    });

    testWidgets('the newest asked for again once the one before it landed '
        'lands once', (tester) async {
      final s = await onAScreen(tester);
      s.goTo(1);
      s.goTo(2);
      s.drawn.single.whole.complete();
      await tester.idle();
      await tester.pump();
      expect(s.drawn, hasLength(2), reason: '⛔premise');

      s.goTo(2);
      s.drawn.last.whole.complete();
      await tester.idle();
      await tester.pump();
      expect(s.landed, [1, 2]);
      expect(s.drawn, hasLength(2));
    });

    testWidgets('one asked for again is drawn once its picture is there, '
        'whoever made it', (tester) async {
      // A making that ends with none: another's is what is waited for.
      var at = 0;
      final there = {0};
      final landed = <int>[];
      final drawn = <({int at, Completer<void> whole})>[];
      final moves = MovesWaitForTheirPictures(
        stood: () => (scope: 'cut', at: at),
        isThere: (place) => there.contains(place.at),
        make: (_, {required givenUp}) => Completer<void>().future,
        drawAhead: (place) {
          final whole = Completer<void>();
          drawn.add((at: place.at, whole: whole));
          return whole.future.then((_) => () {});
        },
      )..shownBy(tester);
      addTearDown(moves.dispose);
      void goTo(int to) => moves.moveToPlace((scope: 'cut', at: to), () {
        at = to;
        landed.add(to);
      });

      goTo(2);
      goTo(2);
      expect(landed, isEmpty, reason: 'not there yet');
      expect(drawn, isEmpty);
      there.add(2);
      goTo(2);
      expect(drawn.single.at, 2);

      goTo(3);
      there.add(3);
      goTo(3);
      drawn.single.whole.complete();
      await tester.idle();
      expect(landed, [2]);
      expect(drawn, hasLength(1), reason: '2 is in no frame of the app\'s yet');
      await tester.pump();
      expect(drawn.last.at, 3);
      drawn.last.whole.complete();
      await tester.idle();
      expect(landed, [2, 3]);
      await tester.pump();
    });

    testWidgets('one to the frame stood on is drawn nowhere', (tester) async {
      final s = await onAScreen(tester);
      s.goTo(0);
      expect(s.landed, [0]);
      expect(s.drawn, isEmpty);
    });

    testWidgets('one whose landing stands elsewhere has nothing put up', (
      tester,
    ) async {
      final s = await onAScreen(tester);
      s.moves.moveTo(2, () => s.landed.add(1));

      s.drawn.single.whole.complete();
      await tester.idle();
      expect(s.landed, [1], reason: '⛔premise');
      expect(s.putUp, isEmpty);
      await tester.pump();
    });

    testWidgets('one onto a row is put up too', (tester) async {
      final s = await onAScreen(tester);
      s.moves.moveTo(1, () {
        s.landed.add(1);
        s.goesTo(1);
      }, onRow: const LayerId('another'));

      s.drawn.single.whole.complete();
      await tester.idle();
      expect(s.landed, [1], reason: '⛔premise');
      expect(s.putUp, [(frame: 1, stand: 1)]);
      await tester.pump();
    });

    testWidgets('🎯one whose landing stands on the frame by its own door '
        'stands there as it ends, and is put up', (tester) async {
      final s = await onAScreen(tester);
      int? stoodAsItEnded;
      s.moves.moveTo(1, () {
        s.goTo(1);
        stoodAsItEnded = s.landed.lastOrNull;
      }, onRow: const LayerId('another'));

      s.drawn.single.whole.complete();
      await tester.idle();
      expect(stoodAsItEnded, 1);
      expect(s.moves.waitsFor.value, isNull);
      expect(s.putUp, [(frame: 1, stand: 1)]);
      await tester.pump();
      expect(s.landed, [1]);
    });

    testWidgets('🎯…and leaves the newest asked for meanwhile waiting', (
      tester,
    ) async {
      final s = await onAScreen(tester);
      s.moves.moveTo(1, () => s.goTo(1), onRow: const LayerId('another'));
      s.goTo(2);

      s.drawn.first.whole.complete();
      await tester.idle();
      expect(s.landed, [1]);
      expect(s.moves.waitsFor.value, 2);
      await tester.pump();
      s.drawn.last.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2]);
      await tester.pump();
    });

    testWidgets('one whose landing goes on to a frame with no picture waits '
        'for that one', (tester) async {
      final s = await onAScreen(tester, made: const [0, 1]);
      s.moves.moveTo(1, () {
        s.goesTo(1);
        s.goTo(2);
      });

      s.drawn.single.whole.complete();
      await tester.idle();
      expect(s.landed, isEmpty);
      expect(s.moves.waitsFor.value, 2);
      await tester.pump();
      s.moves.letGo();
    });

    testWidgets('one whose cut is left meanwhile does not land', (
      tester,
    ) async {
      final s = await onAScreen(tester);
      s.goTo(1);
      s.goTo(2);
      s.cutStood.value = otherCut;

      s.drawn.first.whole.complete();
      await tester.idle();
      await tester.pump();
      for (final one in s.drawn.skip(1)) {
        one.whole.complete();
      }
      await tester.idle();
      expect(s.landed, isEmpty);
      expect(s.putUp, isEmpty);
    });

    testWidgets('a canvas that goes lands the one being drawn, and it is '
        'never stood on again once the screen has it', (tester) async {
      final s = await onAScreen(tester);
      s.goTo(1);
      s.moves.noLongerShownBy(tester);
      await tester.pump();
      expect(s.landed, [1], reason: 'no canvas is there to show it');
      s.goTo(2);
      expect(s.landed, [1, 2]);

      // Another comes in its place, and the first is not done yet.
      s.moves.shownBy(tester);
      s.goTo(0);
      expect([for (final one in s.drawn) one.frame], [1, 0]);
      s.drawn.first.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2]);
      s.drawn.last.whole.complete();
      await tester.idle();
      expect(s.landed, [1, 2, 0]);
      await tester.pump();
    });
  });

  testWidgets('a move goes at once where no canvas stands to show it', (
    tester,
  ) async {
    final s = aSession();
    await make(tester, s.pictures, 0);

    s.moves.moveTo(1, () => s.frame.value = 1);

    expect(s.frame.value, 1);
    expect(s.moves.waitsFor.value, isNull);
  });

  testWidgets('a move goes at once where the frame stood on shows no '
      'picture either — nothing to stand on', (tester) async {
    final s = aSession();
    s.moves.shownBy(tester);

    s.moves.moveTo(1, () => s.frame.value = 1);

    expect(s.frame.value, 1);
    expect(s.moves.waitsFor.value, isNull);
  });

  testWidgets('the move after replaces the one that waits', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    final landed = <int>[];
    var withItsPicture = false;

    s.moves.moveTo(1, () => landed.add(1));
    s.moves.moveTo(2, () {
      landed.add(2);
      withItsPicture = s.pictures.has(frameAt(2));
      s.frame.value = 2;
    });

    expect(s.moves.waitsFor.value, 2);
    expect(await settleAsync(tester, () => s.frame.value == 2), isTrue);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(landed, [2], reason: 'a frame passed over is never stood on');
    expect(
      withItsPicture,
      isTrue,
      reason: 'and the one it goes to lands with its picture, not with the '
          'making of the one it passed over',
    );
  });

  testWidgets('a move asked again for the frame it waits for lands as it '
      'was last asked — a scrub let go of there commits it', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    final landed = <String>[];

    s.moves.moveTo(1, () => landed.add('scrubbed'));
    s.moves.moveTo(1, () {
      landed.add('committed');
      s.frame.value = 1;
    });

    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
    expect(landed, ['committed']);
  });

  testWidgets('no move goes under a press held for the frame moved to', (
    tester,
  ) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    s.moves.moveTo(1, () => s.frame.value = 1);
    s.moves.aPressIsHeld(() {}, onThePlace: true);

    var other = false;
    s.moves.moveTo(2, () => other = true);

    expect(s.moves.waitsFor.value, 1);
    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
    expect(other, isFalse);
  });

  testWidgets('a move whose cut is left meanwhile does not land', (
    tester,
  ) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    var landed = false;
    s.moves.moveTo(1, () => landed = true);
    final walked = <int>[];
    stepOn(s.moves, s.frame, walked);

    s.cutStood.value = otherCut;

    expect(
      await settleAsync(tester, () => s.moves.waitsFor.value == null),
      isTrue,
    );
    expect(landed, isFalse);
    await tester.pump();
    expect(walked, isEmpty, reason: 'nor is a step in line counted from it');
    stepOn(s.moves, s.frame, walked);
    expect(
      walked,
      [1],
      reason: 'and the next step walks from where the session stands now, '
          'behind no step left in line',
    );
  });

  // 🗣️Q3 = stand (유저 2026-11-18 13:43, 「컷도 앞 컷에 서 있는다」).
  testWidgets('a move into another cut stands in the cut shown till that '
      "cut's frame has its picture, and goes with it", (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    var landed = false;

    s.moves.moveTo(1, () => landed = true, inCut: otherCut.id);

    expect(landed, isFalse, reason: 'the cut and its frame stand');
    expect(s.moves.waitsFor.value, 1);
    expect(s.moves.cutWaitedFor, otherCut.id);
    expect(s.pictures.has(frameOf(otherCut, 1)), isFalse);
    expect(
      await settleAsync(tester, () => landed),
      isTrue,
      reason: 'it goes once the picture is there',
    );
    expect(
      s.pictures.has(frameOf(otherCut, 1)),
      isTrue,
      reason: 'the frame of the cut it goes into',
    );
    expect(s.pictures.has(frameAt(1)), isFalse, reason: 'not the one stood in');
    expect(s.moves.waitsFor.value, isNull);
    expect(s.moves.cutWaitedFor, isNull);
  });

  testWidgets("a move into another cut goes at once where that cut's frame "
      'has its picture', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    await tester.runAsync(
      () => s.pictures.make(frameOf(otherCut, 2), shouldAbort: () => false),
    );
    s.moves.shownBy(tester);
    var landed = false;

    s.moves.moveTo(2, () => landed = true, inCut: otherCut.id);

    expect(landed, isTrue);
    expect(s.moves.waitsFor.value, isNull);
    expect(s.moves.cutWaitedFor, isNull);
  });

  testWidgets('a move within the cut stood in, asked while one into another '
      'waits for the same frame, is a move of its own', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    final landed = <String>[];

    s.moves.moveTo(1, () => landed.add('there'), inCut: otherCut.id);
    s.moves.moveTo(1, () {
      landed.add('here');
      s.frame.value = 1;
    });

    expect(s.moves.waitsFor.value, 1);
    expect(s.moves.cutWaitedFor, isNull, reason: 'it waits in this cut now');
    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
    expect(landed, ['here']);
    expect(s.pictures.has(frameAt(1)), isTrue);
  });

  testWidgets('a move asked again from another cut than the one it was '
      'asked from is a move of its own, and lands from there', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    await tester.runAsync(
      () => s.pictures.make(frameOf(thirdCut, 0), shouldAbort: () => false),
    );
    s.moves.shownBy(tester);
    final landed = <String>[];
    s.moves.moveTo(1, () => landed.add('from c'), inCut: otherCut.id);

    // A command opened the third cut meanwhile.
    s.cutStood.value = thirdCut;
    s.moves.moveTo(1, () => landed.add('from t'), inCut: otherCut.id);

    expect(s.moves.cutWaitedFor, otherCut.id, reason: 'premise: it waits');
    expect(await settleAsync(tester, () => landed.isNotEmpty), isTrue);
    expect(landed, ['from t']);
  });

  testWidgets('the last canvas that goes lands the move that waits', (
    tester,
  ) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    s.moves.moveTo(1, () => s.frame.value = 1);
    final walked = <int>[];
    stepOn(s.moves, s.frame, walked);

    s.moves.noLongerShownBy(tester);
    expect(s.frame.value, 0, reason: 'a canvas goes as a frame is built');
    await tester.pump();

    expect(s.frame.value, 1);
    expect(s.moves.waitsFor.value, isNull);
    await tester.pump();
    expect(
      walked,
      isEmpty,
      reason: 'a step in line is shown one at a time on a canvas, and none '
          'is left to show it',
    );
  });

  testWidgets('a canvas that goes as another comes in its place lands no '
      'move', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    s.moves.moveTo(1, () => s.frame.value = 1);

    s.moves
      ..noLongerShownBy(tester)
      ..shownBy(s);
    await tester.pump();

    expect(s.frame.value, 0);
    expect(s.moves.waitsFor.value, 1);
    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
  });

  testWidgets('a run lands the move that waits and the steps in line, and '
      'goes in its own turn where it has one', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    final walked = <int>[];
    const run = -1;
    void begin() => s.moves.beforeARun(() => walked.add(run));

    begin();
    expect(walked, [run], reason: 'at once, where none waits');

    // By a button: the move, then its step a frame after.
    stepOn(s.moves, s.frame, walked..clear());
    stepOn(s.moves, s.frame, walked);
    begin();
    expect(walked, [1], reason: 'its picture there or not');
    await tester.pump();
    await tester.pump();
    expect(walked, [1, 2, run]);

    // By a key, a step after it: each in its turn.
    s.frame.value = 0;
    s.pictures.store.letGoUnpinnedWhere(
      (key) => key != s.pictures.keyOf(frameAt(0)),
    );
    stepOn(s.moves, s.frame, walked..clear());
    s.moves.inTurn(begin, repeated: false);
    stepOn(s.moves, s.frame, walked);
    expect(walked, isEmpty, reason: 'premise: one waits');
    expect(await settleAsync(tester, () => walked.length == 3), isTrue);
    expect(walked, [1, run, 2]);
  });

  testWidgets('a press while a move waits goes to the canvas from its first '
      'point once the move lands, and none before', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    final points = <String>[];
    // Each point with the frame the session stood on as the canvas took it.
    void took(PointerEvent event) => points.add(
      '${kindOf(event)}@${event.localPosition.dx}/f${s.frame.value}',
    );
    final corner = await aCanvasOf(tester, s.moves, took);
    s.moves.moveTo(1, () => s.frame.value = 1);
    await tester.pump();

    final pen = await tester.startGesture(corner + const Offset(10, 10));
    await pen.moveTo(corner + const Offset(20, 10));
    await tester.pump();

    expect(points, isEmpty, reason: 'held while the move waits');
    var passedUnder = false;
    s.moves.moveTo(2, () => passedUnder = true);
    expect(
      s.moves.waitsFor.value,
      1,
      reason: 'no other move goes under the press held for frame 1',
    );
    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
    await tester.pump();
    expect(passedUnder, isFalse);
    expect(points, [
      'down@10.0/f1',
      'move@20.0/f1',
    ], reason: 'every point held, in order, on the frame the move landed on');

    await pen.moveTo(corner + const Offset(30, 10));
    await pen.up();
    expect(points.skip(2), [
      'move@30.0/f1',
      'up@30.0/f1',
    ], reason: 'and the points after it come the usual way');

    s.moves.moveTo(0, () => s.frame.value = 0);
    expect(s.frame.value, 0, reason: 'the press handed on holds no move');

    final next = await tester.startGesture(corner + const Offset(50, 10));
    await next.up();
    expect(points.skip(4), [
      'down@50.0/f0',
      'up@50.0/f0',
    ], reason: 'a press while no move waits goes straight to the canvas');
  });

  testWidgets('every step pressed while a move waits is taken, one at a '
      'time, each from where the one before it lands, once that frame is '
      'built', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    await make(tester, s.pictures, 2);
    s.moves.shownBy(tester);
    final walked = <int>[];
    var built = 0;
    tester.binding.addPersistentFrameCallback((_) => built += 1);
    // The frames built by the time each step landed.
    final builtBy = <int>[];
    s.frame.addListener(() => builtBy.add(built));

    stepOn(s.moves, s.frame, walked);
    stepOn(s.moves, s.frame, walked);
    stepOn(s.moves, s.frame, walked, by: -1);

    expect(s.moves.waitsFor.value, 1, reason: 'the others wait in line');
    expect(await settleAsync(tester, () => walked.length == 3), isTrue);
    expect(
      walked,
      [1, 2, 1],
      reason: 'each counted where the one before it landed — the last back '
          'from 2, its picture there as the second was',
    );
    expect(
      [
        for (final (i, frames) in builtBy.indexed.skip(1))
          frames - builtBy[i - 1],
      ],
      everyElement(greaterThan(0)),
      reason: 'the frame each lands on is built before the next is taken, '
          'its picture there or not ($builtBy)',
    );
  });

  testWidgets('a step repeated — a key held — is not lined up: it walks as '
      'the pictures come and stops where the key is let go', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    final walked = <int>[];

    stepOn(s.moves, s.frame, walked);
    stepOn(s.moves, s.frame, walked, repeated: true);
    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
    await tester.pump();
    await tester.pump();
    expect(walked, [1], reason: 'the repeat that came while it waited went');

    stepOn(s.moves, s.frame, walked, repeated: true);
    expect(
      s.moves.waitsFor.value,
      2,
      reason: 'the next repeat once it stands takes the step after it',
    );
  });

  testWidgets('a move to a place leaves no step in line', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    s.moves.shownBy(tester);
    final walked = <int>[];
    stepOn(s.moves, s.frame, walked);
    stepOn(s.moves, s.frame, walked);

    s.moves.moveTo(2, () {
      walked.add(2);
      s.frame.value = 2;
    });

    expect(await settleAsync(tester, () => s.frame.value == 2), isTrue);
    await tester.pump();
    await tester.pump();
    expect(walked, [2]);
  });

  testWidgets('a press on the canvas leaves no step in line, and none is '
      'lined up while it is held', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    final corner = await aCanvasOf(tester, s.moves, (_) {});
    final walked = <int>[];
    stepOn(s.moves, s.frame, walked);
    stepOn(s.moves, s.frame, walked);

    final pen = await tester.startGesture(corner + const Offset(10, 10));
    stepOn(s.moves, s.frame, walked);
    expect(await settleAsync(tester, () => s.frame.value == 1), isTrue);
    await tester.pump();
    await tester.pump();
    await pen.up();
    await tester.pump();

    expect(walked, [1], reason: 'the pen draws on the frame it came on');
    expect(
      s.moves.waitsFor.value,
      isNull,
      reason: 'and no step walks on from under it, nor waits to',
    );
  });

  testWidgets('a step in line is let go of with the moves', (tester) async {
    final s = aSession();
    await make(tester, s.pictures, 0);
    final frame = ValueNotifier<int>(0);
    addTearDown(frame.dispose);
    final moves = StandsWithItsPicture(
      pictures: () => s.pictures,
      cut: () => cut,
      cutById: cutWith,
      stoodOn: (cut, _) => cut,
      frame: () => frame.value,
      placement: () => OnionSkinPlacement.inPlace,
    )..shownBy(tester);
    final walked = <int>[];
    // Let go of as the move lands — a project closed as its frame came.
    moves.moveTo(1, () {
      walked.add(1);
      frame.value = 1;
      moves.dispose();
    });
    stepOn(moves, frame, walked);

    expect(await settleAsync(tester, () => walked.isNotEmpty), isTrue);
    await tester.pump();
    await tester.pump();

    expect(walked, [1], reason: 'no step is taken by moves let go of');
  });
}
