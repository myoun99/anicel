import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_text.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/text_cel_style.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/playback/frame_pictures.dart'
    show CelReadAsNothing;

import '../../helpers/cels_parked_cold.dart';
import '../../helpers/panel_finders.dart';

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
        FrameId(cel),
      );

  /// The cel's picture: one colour over its first tile.
  BitmapSurface inked(int tileSize, BitmapSurface like) => BitmapSurface(
    canvasSize: like.canvasSize,
    tileSize: tileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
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
    final session = workspaceOf(tester).session;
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
    addTearDown(() {
      if (away.existsSync()) {
        away.renameSync(park.path);
      }
    });
    session.selectFrameIndex(1);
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
  /// as nothing is the pictures' to tell ([CelReadAsNothing]) — anything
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
        if (details.exception is! CelReadAsNothing) '${details.exception}',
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

  /// The window up, naming c1's row — and c1 still the picture it kept:
  /// nothing of the edit was written.
  void asked(
    WidgetTester tester,
    EditorSessionManager session,
    BrushFrameStore store,
  ) {
    expect(find.byKey(window), findsOneWidget, reason: 'the window is up');
    expect(
      find.descendant(
        of: find.byKey(window),
        matching: find.textContaining(row(session).name),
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

  testWidgets('🚨cut: the outline cuts nothing of a cel whose picture would '
      'not read — the hand keeps what it held, and it throws nothing',
      (tester) => nothingElseThrows(() async {
    final (:session, :store) = await pump(tester, CanvasTool.cut);
    await drag(tester);
    expect(find.byKey(window), findsNothing,
        reason: 'what a cut tells waits for -Q3');
    expect(store.isCelCold(keyOf(session, 'c1')), isTrue);
  }));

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

    await tester.tap(find.byKey(reset));
    await tester.pumpAndSettle();
    expect(find.byKey(window), findsNothing, reason: 'reset closes it');
    final c1 = keyOf(session, 'c1');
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

    testWidgets('a copy takes nothing of it — what it tells waits for -Q3', (
      tester,
    ) => nothingElseThrows(() async {
      final (:session, :store) = await pump(tester, CanvasTool.brush);
      session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsNothing);
      expect(
        session.pixelVerbs.canRunPixelClipboardVerb(
          PixelClipboardVerb.pasteAbove,
        ),
        isFalse,
        reason: 'the board took nothing',
      );
    }));
  });
}
