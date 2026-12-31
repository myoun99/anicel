import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_text.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/text_cel_style.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/key_chords.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/shared_pill.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// (관제: 「빈 셀로 시작하지 않고, 편집을 거절하고 알립니다」 · -Q2 유저 12-16
/// 「버튼4개」): an edit of a cel whose picture would not read is refused AS
/// IT BEGINS, the window up over it — every tool that marks or moves the
/// cel's pixels alike, and nothing that only reads it.
void main() {
  const cels = ['c0', 'c1'];
  const window = ValueKey<String>('unread-cel-window');
  const cancel = ValueKey<String>('unread-cel-cancel');
  const reset = ValueKey<String>('unread-cel-reset');
  const readAgain = ValueKey<String>('unread-cel-read-again');
  const fromHistory = ValueKey<String>('unread-cel-from-history');
  const lastSaved = ValueKey<String>('unread-cel-last-saved');

  /// c1's park brought back — the volume that blinked, back ([pump]).
  late void Function() back;

  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    layer.copyWith(
                      frames: [
                        for (final id in cels)
                          Frame(id: FrameId(id), duration: 1),
                      ],
                      timeline: {
                        for (final (at, id) in cels.indexed)
                          at: TimelineExposure.drawing(FrameId(id), length: 1),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  EditorWorkspace workspaceOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace));

  Layer row(EditorSessionManager session) =>
      session.layers.firstWhere((l) => l.frames.length == cels.length);

  BrushFrameKey keyOf(EditorSessionManager session, String cel) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        row(session).id,
        PictureId.first(FrameId(cel)),
      );

  /// The cel's picture: one colour over its first tile, and over the tile
  /// at the middle of its canvas — under a cut drawn across the middle of
  /// what the artist sees.
  BitmapSurface inked(int tileSize, BitmapSurface like) => BitmapSurface(
    canvasSize: like.canvasSize,
    tileSize: tileSize,
    tiles: {
      for (final at in {
        TileCoord(x: 0, y: 0),
        TileCoord.fromPixel(
          pixelX: like.canvasSize.width ~/ 2,
          pixelY: like.canvasSize.height ~/ 2,
          tileSize: tileSize,
        ),
      })
        at: BitmapTile(
          size: tileSize,
          pixels: Uint8List.fromList([
            for (var at = 0; at < tileSize * tileSize; at += 1)
              ...const [0x30, 0x60, 0x90, 0xFF],
          ]),
        ),
    },
  );

  /// The app up on [cels], [tool] in hand, standing on c1 — parked in the
  /// run's room with its file away a moment (a volume that blinked), never
  /// read since: its picture would not read. Answers how to bring it back.
  Future<({EditorSessionManager session, BrushFrameStore store})> pump(
    WidgetTester tester,
    CanvasTool tool,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    final session = workspaceOf(tester).session;
    // The middle of what is seen is off the middle of the paper here, and
    // off the ink ([inked]).
    frameOneToOne(session);
    session.selectLayer(row(session).id);
    session.selectFrameIndex(0);
    await tester.pump();
    final store = session.renderCaches.brushFrameStore;
    final c1 = keyOf(session, 'c1');
    final like = session.pixelEditing.coordinator!.currentSurfaceOf(
      keyOf(session, 'c0'),
    );
    parkCold(store, {c1: inked(like.tileSize, like)});
    final park = File(store.bakedSnapshotForSave().cold[c1]!.filePath);
    final away = park.renameSync('${park.path}.away');
    back = () {
      if (away.existsSync()) {
        away.renameSync(park.path);
      }
    };
    addTearDown(back);
    session.selectFrameIndex(1);
    await theMoveLands(tester, session);
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(tool: tool);
    await tester.pumpAndSettle();
    final refused = session.pixelEditing.coordinator!.whyAnEditOfItIsRefused(
      c1,
    );
    expect(
      (refused?.why, refused?.keptIn),
      (CelReadMiss.gone, CelKeptIn.runsRoom),
      reason: '⛔premise: c1 would not read — its copy in the run\'s room gone',
    );
    expect(find.byKey(window), findsNothing, reason: '⛔premise: unasked');
    return (session: session, store: store);
  }

  /// [body] run with what the app reports collected: a picture that reads
  /// as nothing is the pictures' to tell ([CelUnreadableNow]) — anything
  /// else reported fails, a screen that threw building over the cel above
  /// all.
  Future<void> nothingElseThrows(Future<void> Function() body) async {
    final told = <FlutterErrorDetails>[];
    final reported = FlutterError.onError;
    FlutterError.onError = told.add;
    try {
      await body();
    } finally {
      FlutterError.onError = reported;
    }
    expect([
      for (final details in told)
        if (details.exception is! CelUnreadableNow) '${details.exception}',
    ], isEmpty, reason: 'nothing else is reported');
  }

  /// A drag of the hand across the middle of what the artist sees.
  Future<void> drag(WidgetTester tester, {PointerDeviceKind? kind}) async {
    final from = visibleCanvasPoint(tester, offset: const Offset(-60, -40));
    final gesture = await tester.startGesture(
      from,
      kind: kind ?? PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(60, 40));
    await tester.pump();
    await gesture.moveBy(const Offset(60, 40));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// The window up, naming c1 by its cut and its row — and c1 still the
  /// picture it kept: nothing of the edit was written.
  void asked(
    WidgetTester tester,
    EditorSessionManager session,
    BrushFrameStore store,
  ) {
    expect(find.byKey(window), findsOneWidget, reason: 'the window is up');
    expect(
      find.descendant(
        of: find.byKey(window),
        matching: find.textContaining(
          '${session.requireActiveCut.name} · ${row(session).name} · ',
        ),
      ),
      findsWidgets,
      reason: 'it names the cel',
    );
    expect(
      find.descendant(
        of: find.byKey(window),
        matching: find.text(AppText.strings.unreadCelRoomGone),
      ),
      findsOneWidget,
      reason: 'and says why: the copy the app kept in its room is gone',
    );
    expect(
      store.isCelCold(keyOf(session, 'c1')),
      isTrue,
      reason: 'the cel is as it was kept — nothing written to it',
    );
  }

  for (final (tool, kind) in [
    (CanvasTool.brush, PointerDeviceKind.stylus),
    (CanvasTool.eraser, PointerDeviceKind.stylus),
    (CanvasTool.fill, PointerDeviceKind.mouse),
    (CanvasTool.shape, PointerDeviceKind.mouse),
    (CanvasTool.fillShape, PointerDeviceKind.mouse),
    (CanvasTool.move, PointerDeviceKind.mouse),
    (CanvasTool.text, PointerDeviceKind.mouse),
  ]) {
    testWidgets('🚨${tool.name}: an edit of a cel whose picture would not '
        'read is refused as it begins, the window up over it',
        (tester) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, tool);
      await drag(tester, kind: kind);
      asked(tester, session, store);
      await tester.tap(find.byKey(cancel));
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsNothing, reason: 'cancelled');
    }));
  }

  /// The take window up over a take of c1 — its two ways, no 초기화: a take
  /// only reads (-Q3 a) — and nothing of it taken while it asks.
  void takeAsked(
    WidgetTester tester,
    EditorSessionManager session,
    BrushFrameStore store,
  ) {
    asked(tester, session, store);
    expect(find.byKey(readAgain), findsOneWidget);
    expect(find.byKey(cancel), findsOneWidget);
    expect(find.byKey(reset), findsNothing, reason: 'a take only reads');
  }

  /// The cels the canvas is told of from here on, named as [store] names
  /// them.
  List<BrushFrameKey> toldFromNow(
    EditorSessionManager session,
    BrushFrameStore store,
  ) {
    final told = <BrushFrameKey>[];
    void hear(BrushFrameCacheInvalidation change) =>
        told.add(store.canonicalKeyOf(change.frameKey));
    final hub = session.renderCaches.cacheInvalidationHub
      ..addBrushFrameListener(hear);
    addTearDown(() => hub.removeBrushFrameListener(hear));
    return told;
  }

  /// c1 back and read again at the window: it closes, c1 read where it is
  /// kept — the canvas told, which showed it as nothing meanwhile — and no
  /// longer cold, the take carried on reading it.
  Future<void> readBackAgain(
    WidgetTester tester,
    EditorSessionManager session,
    BrushFrameStore store,
  ) async {
    back();
    final c1 = keyOf(session, 'c1');
    final told = toldFromNow(session, store);
    await tester.tap(find.byKey(readAgain));
    expect(
      await settleAsync(
        tester,
        () => find.byKey(window).evaluate().isEmpty,
        // The window's route goes out on the pumped clock.
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: 'read, the window goes',
    );
    expect(store.readsAgainOf(c1), 1, reason: 'read again where it is kept');
    expect(
      told,
      contains(store.canonicalKeyOf(c1)),
      reason: 'the canvas told: it showed the cel as nothing meanwhile',
    );
    expect(store.isCelCold(c1), isFalse, reason: 'the take read it');
  }

  // 🗣️-Q3 a (유저 2026-12-17: 「다시 읽기 = 마저 한다 · 버튼 둘(취소 · 다시
  // 읽기)」). ↩️The outline cut nothing and told nothing till -Q3 was
  // answered (55836ba7d).
  testWidgets('🚨cut: the outline of a cel whose picture would not read '
      'asks of it — and read again once it is back, it cuts',
      (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.cut);
    final slot = tester
        .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel).first)
        .cutPieceSlot!;
    // What a cut that read its cel says of an outline over none of its ink
    // (F-254) — the outline here lies off c1's ink: the cut's end.
    final cutsNothing = find.textContaining(
      AppText.strings.noticeNothingToCut,
    );
    await drag(tester);
    takeAsked(tester, session, store);
    expect(slot.isEmpty, isTrue, reason: 'nothing in the hand while it asks');
    expect(cutsNothing, findsNothing, reason: 'the cut stopped at the read');
    await readBackAgain(tester, session, store);
    expect(
      cutsNothing,
      findsOneWidget,
      reason: 'the cut carried on to its end: it read c1 under the outline',
    );
  }));

  testWidgets('🚨cut of what is shown (「표시」): the outline over a cel whose '
      'picture would not read asks of it — and read again once it is back, '
      'it cuts', (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.cut);
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(cutSource: CanvasReadSource.display);
    await tester.pumpAndSettle();
    final slot = tester
        .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel).first)
        .cutPieceSlot!;
    await drag(tester);
    expect(
      await settleAsync(
        tester,
        () => find.byKey(window).evaluate().isNotEmpty,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: 'the shown picture would not draw: the window asks',
    );
    takeAsked(tester, session, store);
    expect(slot.isEmpty, isTrue, reason: 'nothing in the hand while it asks');
    await readBackAgain(tester, session, store);
    expect(
      await settleAsync(
        tester,
        () => slot.isNotEmpty,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: 'the cut carried on: its piece',
    );
  }));

  testWidgets('cut: cancelled at the window, the outline cuts nothing',
      (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.cut);
    final slot = tester
        .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel).first)
        .cutPieceSlot!;
    await drag(tester);
    takeAsked(tester, session, store);
    await tester.tap(find.byKey(cancel));
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsNothing);
    expect(slot.isEmpty, isTrue, reason: 'nothing in the hand');
    expect(store.isCelCold(keyOf(session, 'c1')), isTrue);
  }));

  testWidgets('🚨전체 잘라내기: its 실행 on a cel whose picture would not '
      'read asks of it — and read again once it is back, the hand holds '
      'the whole of it', (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.cutWhole);
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(cutSource: CanvasReadSource.layer);
    final slot = tester
        .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel).first)
        .cutPieceSlot!;
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
    final run = find.byKey(const ValueKey<String>('cut-whole-run-button'));
    await tester.ensureVisible(run);
    await tester.pumpAndSettle();
    await tester.tap(run);
    await tester.pumpAndSettle();
    takeAsked(tester, session, store);
    expect(slot.isEmpty, isTrue, reason: 'nothing in the hand while it asks');
    await readBackAgain(tester, session, store);
    expect(slot.isNotEmpty, isTrue, reason: 'the whole of c1 in the hand');
  }));

  for (final (verb, key) in [
    ('픽셀 복사', 'shared-copy-pixels-button'),
    ('픽셀 잘라내기', 'shared-cut-pixels-button'),
  ]) {
    /// The 색 편집 list opened and [key]'s row pressed.
    Future<void> pressRow(WidgetTester tester) async {
      final head = find.byKey(
        const ValueKey<String>('shared-colour-edit-button'),
      );
      await tester.ensureVisible(head);
      await tester.pumpAndSettle();
      await tester.tap(head);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }

    testWidgets('🚨$verb of a cel whose picture would not read asks of it '
        '— and read again once it is back, the board holds it',
        (tester) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      await pressRow(tester);
      takeAsked(tester, session, store);
      expect(session.appClipboard.pixels.piece, isNull);
      await readBackAgain(tester, session, store);
      expect(
        session.appClipboard.pixels.piece,
        isNotNull,
        reason: 'the $verb carried on to its end',
      );
    }));

    testWidgets('$verb, cancelled at the window, takes nothing',
        (tester) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      await pressRow(tester);
      takeAsked(tester, session, store);
      await tester.tap(find.byKey(cancel));
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsNothing);
      expect(session.appClipboard.pixels.piece, isNull);
      expect(store.isCelCold(keyOf(session, 'c1')), isTrue);
    }));
  }

  testWidgets('🚨stamp: a press lays nothing on a cel whose picture would '
      'not read, and no ghost rests over it',
      (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.cutStamp);
    session.pixelVerbs.cutToolHand!(
      CutPiece(
        image: BrushStampImage(
          id: 'held',
          width: 20,
          height: 20,
          rgba: Uint8List.fromList([
            for (var i = 0; i < 20 * 20; i += 1) ...const [255, 0, 0, 255],
          ]),
        ),
        originLeft: 0,
        originTop: 0,
      ),
    );
    await tester.pumpAndSettle();
    final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hover.addPointer(location: visibleCanvasPoint(tester));
    await hover.moveTo(visibleCanvasPoint(tester, offset: const Offset(4, 4)));
    await tester.pumpAndSettle();
    await hover.removePointer();
    await tester.tapAt(visibleCanvasPoint(tester));
    await tester.pumpAndSettle();
    asked(tester, session, store);
    // ⚠️Answered: the window is one at a time, app-wide, till it goes.
    await tester.tap(find.byKey(cancel));
    await tester.pumpAndSettle();
  }));

  testWidgets('the eyedropper only reads: its press asks nothing',
  (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.eyedropper);
    await tester.tapAt(visibleCanvasPoint(tester));
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsNothing);
    expect(store.isCelCold(keyOf(session, 'c1')), isTrue);
  }));

  testWidgets('cancelled, the next press asks again — and 초기화 begins the '
      'cel again on nothing, the press after it drawing there',
      (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.brush);
    await drag(tester, kind: PointerDeviceKind.stylus);
    await tester.tap(find.byKey(cancel));
    await tester.pumpAndSettle();
    await drag(tester, kind: PointerDeviceKind.stylus);
    asked(tester, session, store);

    final told = toldFromNow(session, store);
    await tester.tap(find.byKey(reset));
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsNothing, reason: 'reset closes it');
    final c1 = keyOf(session, 'c1');
    expect(
      told,
      contains(store.canonicalKeyOf(c1)),
      reason: 'what shows the cel elsewhere is made again',
    );
    expect(
      session.pixelEditing.coordinator!.whyAnEditOfItIsRefused(c1),
      isNull,
      reason: 'the cel begun again reads',
    );
    await drag(tester, kind: PointerDeviceKind.stylus);
    expect(find.byKey(window), findsNothing, reason: 'asks no more');
    expect(
      store.bakedSurfaceOrNull(c1)?.holdsNothing ?? true,
      isFalse,
      reason: 'the stroke landed on it',
    );
  }));

  // 🗣️-Q2 (유저 12-16): 「대상 그림 마지막 기록 불러오기」. ↩️The window
  // handed it no file till 12-18 — greyed, 「never saved」, over a cel the
  // file had just saved (검증/서피스 12-18 16:24, ③).
  testWidgets('🚨마지막 저장 판 불러오기 stands live over a cel the session\'s '
      'file saved — and puts that picture on it', (tester) =>
      nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.brush);
    final c1 = keyOf(session, 'c1');
    final coordinator = session.pixelEditing.coordinator!;
    final like = coordinator.currentSurfaceOf(keyOf(session, 'c0'));
    final saved = inked(like.tileSize, like);
    final folder = Directory.systemTemp.createTempSync('last_saved_');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path}/saved.anicel';
    await tester.runAsync(() async {
      final saving = BrushFrameStore()..storeBakedSurface(c1, saved);
      addTearDown(saving.dispose);
      await const AnicelFileService().save(
        project: session.repository.requireProject(),
        brushFrameStore: saving,
        filePath: path,
      );
    });
    session.projectFile.bindToSavedFile(
      path,
      mediaInFile: const {},
      fontsInFile: const {},
      cleanAsOf: 0,
    );

    await drag(tester, kind: PointerDeviceKind.stylus);
    // What the window asks the file before it stands is read off this
    // isolate's clock.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    asked(tester, session, store);
    final way = tester
        .widget<AppWindowActionButton>(
          find.byWidgetPredicate(
            (widget) =>
                widget is AppWindowActionButton &&
                widget.action.actionKey == lastSaved,
          ),
        )
        .action;
    // ⛔Mutation: no file handed to the window → greyed, 「never saved」.
    expect(way.onPressed, isNotNull);
    expect(way.tooltip, AppText.strings.unreadCelLastSavedTip);

    await tester.tap(find.byKey(lastSaved));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsNothing, reason: 'taken, it goes');
    expect(coordinator.whyAnEditOfItIsRefused(c1), isNull);
    expect(
      coordinator.currentSurfaceOf(c1).tiles[TileCoord(x: 0, y: 0)]!.pixels,
      saved.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'the picture the file saved',
    );
  }));

  group('the verbs pressed off the canvas ask the same door', () {
    /// [press] pressed, the window answered by cancelling.
    Future<void> askedOf(
      WidgetTester tester,
      EditorSessionManager session,
      BrushFrameStore store,
      void Function() press,
    ) async {
      press();
      await tester.pumpAndSettle();
      asked(tester, session, store);
      await tester.tap(find.byKey(cancel));
      await tester.pumpAndSettle();
    }

    testWidgets('🚨확정\'s 재입력 — the last stroke laid down again', (
      tester,
    ) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      final last = workspaceOf(tester).lastStroke!
        ..hold(
          BrushStrokeCommitData(
            sourceDabs: [
              BrushDab(
                center: CanvasPoint(x: 20, y: 20),
                color: 0xFF000000,
                size: 8,
                opacity: 1,
                flow: 1,
                hardness: 1,
                tipShape: BrushTipShape.round,
                pressure: 1,
                sequence: 0,
              ),
            ],
          ),
          step: null,
        );
      expect(last.canReinput, isTrue, reason: '⛔premise');
      await askedOf(tester, session, store, last.reinput);
    }));

    testWidgets('🚨a pixel verb', (tester) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      await askedOf(
        tester,
        session,
        store,
        session.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels).step,
      );
    }));

    testWidgets('🚨a nudge — the paste\'s landing door', (tester) =>
        nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      await askedOf(
        tester,
        session,
        store,
        session.pixelVerbs.nudgeStep(dx: 1, dy: 0).step,
      );
    }));

    testWidgets('🚨a text pasted', (tester) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      final clipboard = session.textClipboard
        ..canvasText = (
          heldByItsBox: () => (
            content: CelTextContent(
              spans: const [
                CelTextSpan(text: 'hi', style: TextLetterStyle()),
              ],
              anchor: CanvasPoint(x: 10, y: 10),
            ),
            plate: const {},
          ),
          landingWith: (landing, _) => landing,
          takeOff: () {},
        )
        ..copy();
      await askedOf(tester, session, store, clipboard.pasteIndependent);
    }));

    testWidgets('a verb\'s preview shows nothing of it, and throws nothing', (
      tester,
    ) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      expect(session.pixelVerbs.previewOf(CelPixelVerb.clearPixels), isEmpty);
      expect(find.byKey(window), findsNothing);
    }));

  });

  /// c1 back and read, a stroke drawn on it — undone first where [redo]
  /// is to be pressed — and then c1 cooled with its file away again, the
  /// hand back on it: the step to take puts back a cel that would not
  /// read. Answers the picture it was shown — what the step left of it.
  Future<
    ({
      EditorSessionManager session,
      BrushFrameStore store,
      BitmapSurface shown,
    })
  >
  steppedThenAway(WidgetTester tester, {required bool redo}) async {
    final (:session, :store) = await pump(tester, CanvasTool.brush);
    final c0 = keyOf(session, 'c0');
    final c1 = keyOf(session, 'c1');
    final coordinator = session.pixelEditing.coordinator!;
    back();
    await tester.runAsync(() => session.unreadPictures.readAgain(c1));
    await tester.pumpAndSettle();
    await drag(tester, kind: PointerDeviceKind.stylus);
    expect(session.historyManager.undoCount, 1, reason: '⛔premise: drawn');
    if (redo) {
      await pressCtrl(tester, LogicalKeyboardKey.keyZ);
      await tester.pumpAndSettle();
      expect(session.historyManager.redoCount, 1, reason: '⛔premise');
    }
    final shown = coordinator.currentSurfaceOf(c1);
    await tester.runAsync(
      () => session.playbackRig.prerenderScheduler.untilQuiet(),
    );
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    coordinator.sessionStore.evictBeyondRetainLimit(
      retainLimit: 1,
      protect: c0,
    );
    parkCold(store, {c1: shown});
    final park = File(store.bakedSnapshotForSave().cold[c1]!.filePath);
    final away = park.renameSync('${park.path}.away');
    back = () {
      if (away.existsSync()) {
        away.renameSync(park.path);
      }
    };
    addTearDown(back);
    session.selectFrameIndex(1);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    expect(
      coordinator.whyAnEditOfItIsRefused(c1)?.why,
      CelReadMiss.gone,
      reason: '⛔premise: c1 would not read again',
    );
    return (session: session, store: store, shown: shown);
  }

  // 🗣️-Q3 a (유저 2026-12-17: 「다시 읽기 = 마저 한다 · 버튼 둘(취소 · 다시
  // 읽기)」): an undo or a redo reads the cel its step puts back, so it asks
  // as a take does. ↩️It threw out of the press, the history unmoved and
  // the hand told nothing (card ⓐ, 공통 12-17).
  group('an undo or a redo of a cel that would not read asks of it', () {
    for (final redo in [false, true]) {
      final (name, key) = redo
          ? ('redo', LogicalKeyboardKey.keyY)
          : ('undo', LogicalKeyboardKey.keyZ);
      final (stood, moved) = redo
          ? ((undo: 0, redo: 1), (undo: 1, redo: 0))
          : ((undo: 1, redo: 0), (undo: 0, redo: 1));
      ({int undo, int redo}) history(EditorSessionManager session) => (
        undo: session.historyManager.undoCount,
        redo: session.historyManager.redoCount,
      );

      testWidgets('🚨$name: asks of the cel — and read again once it is '
          'back, the step is taken', (tester) => nothingElseThrows(() async {
        final (:session, :store, shown: _) =
            await steppedThenAway(tester, redo: redo);
        await pressCtrl(tester, key);
        takeAsked(tester, session, store);
        expect(history(session), stood, reason: 'nothing stepped yet');
        back();
        await tester.tap(find.byKey(readAgain));
        expect(
          await settleAsync(
            tester,
            () => find.byKey(window).evaluate().isEmpty,
            step: const Duration(milliseconds: 50),
          ),
          isTrue,
          reason: 'read, the window goes',
        );
        expect(history(session), moved, reason: 'the $name carried on');
      }));

      testWidgets('$name: cancelled at the window, the history stands',
          (tester) => nothingElseThrows(() async {
        final (:session, :store, shown: _) =
            await steppedThenAway(tester, redo: redo);
        await pressCtrl(tester, key);
        takeAsked(tester, session, store);
        await tester.tap(find.byKey(cancel));
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsNothing, reason: 'cancelled');
        expect(history(session), stood, reason: 'nothing stepped');
        expect(store.isCelCold(keyOf(session, 'c1')), isTrue);
      }));
    }
  });

  // 🗣️-Q4 a (유저 2026-12-18: 「기록에서 되살리기 버튼 + 초기화는 그 셀 기록을
  // 끊음」): what the history holds of a cel that would not read answers
  // for it, and a cel begun again lets go of its steps.
  group('the history of a cel that would not read', () {
    ({int undo, int redo}) history(EditorSessionManager session) => (
      undo: session.historyManager.undoCount,
      redo: session.historyManager.redoCount,
    );

    void samePicture(BitmapSurface actual, BitmapSurface expected) {
      expect(actual.tiles.keys.toSet(), expected.tiles.keys.toSet());
      for (final MapEntry(key: at, value: tile) in expected.tiles.entries) {
        expect(actual.tiles[at]!.pixels, tile.pixels, reason: 'the tile $at');
      }
    }

    testWidgets('a cel no step puts a picture on keeps 기록에서 되살리기 where '
        'it is, greyed, saying the history has none of it', (tester) =>
        nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      await drag(tester, kind: PointerDeviceKind.stylus);
      asked(tester, session, store);
      final way = tester
          .widget<AppWindowActionButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is AppWindowActionButton &&
                  widget.action.actionKey == fromHistory,
            ),
          )
          .action;
      expect(way.onPressed, isNull);
      expect(way.tooltip, AppText.strings.unreadCelNoHistoryTip);
      // ⚠️Taken down: one edit's window stands at a time, app-wide.
      await tester.tap(find.byKey(cancel));
      await tester.pumpAndSettle();
    }));

    for (final redo in [false, true]) {
      final (step, key) = redo
          ? ('undone', LogicalKeyboardKey.keyY)
          : ('taken', LogicalKeyboardKey.keyZ);

      testWidgets('🚨기록에서 되살리기 puts back what its $step step left — '
          'the step standing, and taken from there', (tester) =>
          nothingElseThrows(() async {
        final (:session, :store, :shown) =
            await steppedThenAway(tester, redo: redo);
        final c1 = keyOf(session, 'c1');
        final coordinator = session.pixelEditing.coordinator!;
        final stood = history(session);
        await drag(tester, kind: PointerDeviceKind.stylus);
        asked(tester, session, store);
        expect(find.byKey(fromHistory), findsOneWidget, reason: 'the way');

        await tester.tap(find.byKey(fromHistory));
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsNothing, reason: 'restored, it goes');
        expect(
          coordinator.whyAnEditOfItIsRefused(c1),
          isNull,
          reason: 'the cel reads',
        );
        samePicture(coordinator.currentSurfaceOf(c1), shown);
        expect(history(session), stood, reason: 'its steps stand');

        await pressCtrl(tester, key);
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsNothing, reason: 'nothing to ask');
        expect(
          history(session),
          redo ? (undo: 1, redo: 0) : (undo: 0, redo: 1),
          reason: 'the step is taken from the picture put back',
        );
      }));

      testWidgets('🚨초기화 lets go of the cel\'s $step step: no undo or redo '
          'brings the picture back', (tester) => nothingElseThrows(() async {
        final (:session, :store, shown: _) =
            await steppedThenAway(tester, redo: redo);
        expect(
          history(session),
          redo ? (undo: 0, redo: 1) : (undo: 1, redo: 0),
          reason: '⛔premise: the step of it',
        );
        await drag(tester, kind: PointerDeviceKind.stylus);
        asked(tester, session, store);
        await tester.tap(find.byKey(reset));
        await tester.pumpAndSettle();
        expect(find.byKey(window), findsNothing, reason: 'reset closes it');
        expect(history(session), (undo: 0, redo: 0));
      }));
    }
  });
}
