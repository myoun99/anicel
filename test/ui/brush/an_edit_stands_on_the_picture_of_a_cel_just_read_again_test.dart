import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/session/pixel_clip.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/key_chords.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';

/// 관제 2026-12-23: a cel whose file came back reads again while the canvas
/// still shows it as nothing, and a hand can draw there — card an-edit-can-
/// start-from-an-empty-cel-when-its-room-file-misses-a-read closed the first
/// stroke that took the picture away, and this is the same loss by another
/// road: AN EDIT MADE THEN STANDS ON THE PICTURE THE CEL HOLDS, as the same
/// edit does on a cel that was never away — in the store, in the file saved,
/// and back at one undo.
///
/// Every edit that takes a range of frames is made over one: the cel after
/// the one stood on was away as well, and no canvas shows it at all.
void main() {
  opensTheEnginesScreens();
  const cels = ['c0', 'c1', 'c2'];
  // The two that were away: the one stood on, and the one after it.
  const inked = ['c1', 'c2'];
  const ink = [0x30, 0x60, 0x90, 0xFF];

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

  BrushFrameKey keyOf(EditorSessionManager session, String cel) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        session.layers.firstWhere((l) => l.frames.length == cels.length).id,
        PictureId.first(FrameId(cel)),
      );

  /// The cel's picture: one colour over every tile of its canvas — under
  /// the hand, and where it never comes to.
  BitmapSurface inkedLike(BitmapSurface like) => BitmapSurface(
    canvasSize: like.canvasSize,
    tileSize: like.tileSize,
    tiles: {
      for (var y = 0; y * like.tileSize < like.canvasSize.height; y += 1)
        for (var x = 0; x * like.tileSize < like.canvasSize.width; x += 1)
          TileCoord(x: x, y: y): BitmapTile(
            size: like.tileSize,
            pixels: Uint8List.fromList([
              for (var at = 0; at < like.tileSize * like.tileSize; at += 1)
                ...ink,
            ]),
          ),
    },
  );

  /// Whether the row the canvas stands on is drawn with nothing on it.
  bool drawnAsNothing(WidgetTester tester) => tester
      .widget<FramePictureView>(theFramesPicture(within: mainCanvasPanel()))
      .live!
      .activeSurfacePainter!
      .surface
      .holdsNothing;

  /// The app up standing on c1, [tool] in hand: the [inked] cels' pictures
  /// away as it was come to and back since, read by another than the
  /// canvas, which still shows it as nothing — or, not [away], never gone.
  Future<EditorSessionManager> pump(
    WidgetTester tester,
    CanvasTool tool, {
    required bool away,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(key: UniqueKey(), initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    final session = workspaceOf(tester).session;
    final store = session.renderCaches.brushFrameStore;
    final keys = [for (final cel in inked) keyOf(session, cel)];
    session.selectLayer(keys.first.layerId);
    session.selectFrameIndex(0);
    await tester.pump();
    final picture = inkedLike(
      session.pixelEditing.coordinator!.currentSurfaceOf(keyOf(session, 'c0')),
    );
    parkCold(store, {for (final key in keys) key: picture});
    final parks = store.bakedSnapshotForSave().cold;
    final paths = {for (final key in keys) parks[key]!.filePath};
    void back() {
      for (final path in paths) {
        final gone = File('$path.away');
        if (gone.existsSync()) {
          gone.renameSync(path);
        }
      }
    }

    if (away) {
      for (final path in paths) {
        File(path).renameSync('$path.away');
      }
      addTearDown(back);
    }
    session.selectFrameIndex(1);
    final brush = workspaceOf(tester).brushTool!;
    brush.value = brush.value.copyWith(tool: tool);
    // It stands there once the frame it goes to is made (`StandsWithIts-
    // Picture`).
    expect(
      await settleAsync(tester, () => session.currentFrameIndex == 1),
      isTrue,
      reason: '⛔premise: it stands on c1',
    );
    await tester.pumpAndSettle();
    if (away) {
      expect(drawnAsNothing(tester), isTrue, reason: '⛔premise: not read');
      back();
      for (final key in keys) {
        expect(store.bakedSurfaceOrNull(key), isNotNull, reason: '⛔premise');
      }
      if (const bool.fromEnvironment('PUMPED')) {
        await tester.pump();
        await tester.pump();
      }
      expect(
        drawnAsNothing(tester),
        isTrue,
        reason: '⛔premise: it reads, and the canvas shows it as nothing',
      );
    } else {
      expect(drawnAsNothing(tester), isFalse, reason: '⛔premise: shown');
    }
    return session;
  }

  /// The frames of the [inked] cels selected on the timeline.
  void overBoth(EditorSessionManager session) =>
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: keyOf(session, 'c1').layerId,
        startIndex: 1,
        endIndexExclusive: 3,
      );

  /// [body] run with what the app reports collected: a picture that would
  /// not read is the pictures' to tell ([CelUnreadableNow]) — anything else
  /// reported fails.
  Future<void> nothingElseThrows(Future<void> Function() body) async {
    final told = <String>[];
    final reported = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is! CelUnreadableNow) {
        told.add('${details.exception}');
      }
    };
    try {
      await body();
    } finally {
      FlutterError.onError = reported;
    }
    expect(told, isEmpty, reason: 'nothing else is reported');
  }

  /// The frames an edit is through in. ⛔Not till they settle: the ants of a
  /// selection walk for as long as it stands.
  Future<void> aFewFrames(WidgetTester tester) async {
    for (var frame = 0; frame < 6; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> drag(WidgetTester tester, PointerDeviceKind kind) async {
    final gesture = await tester.startGesture(
      visibleCanvasPoint(tester, offset: const Offset(-60, -40)),
      kind: kind,
    );
    await tester.pump();
    for (var step = 0; step < 2; step += 1) {
      await gesture.moveBy(const Offset(60, 40));
      await tester.pump();
    }
    await gesture.up();
    await aFewFrames(tester);
  }

  /// The whole canvas selected, for what works inside a selection.
  Future<CanvasSelectionCommands> allSelected(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final size = session.requireActiveCut.canvasSize;
    final commands = tester
        .widget<BrushCanvasPanel>(find.byType(BrushCanvasPanel).first)
        .selectionCommands!
      ..setRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape([
            for (final (x, y) in [
              (0, 0),
              (size.width, 0),
              (size.width, size.height),
              (0, size.height),
            ])
              CanvasPoint(x: x.toDouble(), y: y.toDouble()),
          ]),
        ),
      );
    await tester.pump();
    await tester.pump();
    return commands;
  }

  /// Lends both clocks till the edit [session] was asked for is one step.
  Future<void> madeOneStep(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    expect(
      await settleAsync(tester, () => session.historyManager.undoCount == 1),
      isTrue,
      reason: 'the edit is one step',
    );
    await aFewFrames(tester);
  }

  CutPiece piece() => CutPiece(
    image: BrushStampImage(
      id: 'held',
      width: 40,
      height: 40,
      rgba: Uint8List.fromList([
        for (var i = 0; i < 40 * 40; i += 1) ...const [255, 0, 0, 255],
      ]),
    ),
    originLeft: 10,
    originTop: 10,
  );

  final edits =
      <
        String,
        (
          CanvasTool,
          Future<void> Function(WidgetTester tester, EditorSessionManager s),
        )
      >{
        'a brush stroke': (
          CanvasTool.brush,
          (tester, s) => drag(tester, PointerDeviceKind.stylus),
        ),
        'an eraser stroke': (
          CanvasTool.eraser,
          (tester, s) => drag(tester, PointerDeviceKind.stylus),
        ),
        'a fill': (
          CanvasTool.fill,
          (tester, s) async {
            await tester.tapAt(
              visibleCanvasPoint(tester),
              kind: PointerDeviceKind.mouse,
            );
            await aFewFrames(tester);
          },
        ),
        'a shape': (
          CanvasTool.shape,
          (tester, s) => drag(tester, PointerDeviceKind.mouse),
        ),
        'a filled shape': (
          CanvasTool.fillShape,
          (tester, s) => drag(tester, PointerDeviceKind.mouse),
        ),
        'a stamp over the range': (
          CanvasTool.cutStamp,
          (tester, s) async {
            overBoth(s);
            s.pixelVerbs.cutToolHand!(piece());
            await tester.tapAt(
              visibleCanvasPoint(tester),
              kind: PointerDeviceKind.mouse,
            );
            await aFewFrames(tester);
          },
        ),
        'pixels pasted over the range': (
          CanvasTool.brush,
          (tester, s) async {
            overBoth(s);
            final held = piece();
            s.appClipboard.pixels.hold(
              PixelClip.one(held),
              forOthers: held,
              of: const [],
            );
            s.pixelVerbs
                .pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove)
                .step();
            await aFewFrames(tester);
          },
        ),
        'a box moved over the range': (
          CanvasTool.move,
          (tester, s) async {
            overBoth(s);
            final commands = await allSelected(tester, s);
            await drag(tester, PointerDeviceKind.mouse);
            commands.confirmPendingMove();
            await aFewFrames(tester);
          },
        ),
        'a nudge over the range': (
          CanvasTool.brush,
          (tester, s) async {
            overBoth(s);
            await allSelected(tester, s);
            s.pixelVerbs.nudgeStep(dx: 5, dy: 0).step();
            await aFewFrames(tester);
          },
        ),
        'a colour turned over the range': (
          CanvasTool.brush,
          (tester, s) async {
            overBoth(s);
            s.pixelVerbs.pixelVerbStep(CelPixelVerb.replaceColour).step();
            await aFewFrames(tester);
          },
        ),
      };

  /// The [inked] cels as [store] holds them: their tiles by where they lie,
  /// those that show nothing left out.
  _Pixels pixelsIn(BrushFrameStore store, EditorSessionManager session) => {
    for (final cel in inked)
      for (final MapEntry(:key, :value)
          in (store.bakedSurfaceOrNull(keyOf(session, cel))?.tiles ??
                  const <TileCoord, BitmapTile>{})
              .entries)
        if (value.pixels.any((byte) => byte != 0))
          (cel, key): Uint8List.fromList(value.pixels),
  };

  _Pixels pixelsOf(EditorSessionManager session) =>
      pixelsIn(session.renderCaches.brushFrameStore, session);

  /// The [inked] cels as the file saved of [session] holds them.
  Future<_Pixels?> savedAndOpened(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final folder = Directory.systemTemp.createTempSync('blank_pen_');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path}/saved.anicel';
    return tester.runAsync<_Pixels>(() async {
      await const AnicelFileService().save(
        project: session.repository.requireProject(),
        brushFrameStore: session.renderCaches.brushFrameStore,
        filePath: path,
      );
      final opened = await const AnicelFileService().open(filePath: path);
      final store = BrushFrameStore();
      addTearDown(store.dispose);
      store.restoreFromFile(opened.cels);
      return pixelsIn(store, session);
    });
  }

  void same(_Pixels? actual, _Pixels expected, String what) => expect(
    [
      for (final at in {...?actual?.keys, ...expected.keys})
        if (!listEquals(actual?[at], expected[at])) at,
    ],
    isEmpty,
    reason: '$what: the tiles whose pixels are apart',
  );

  for (final MapEntry(key: edit, value: (tool, make)) in edits.entries) {
    testWidgets('🚨$edit, on a cel that reads again and the canvas shows as '
        'nothing still, stands on the picture it holds', (tester) async {
      await nothingElseThrows(() async {
        final control = await pump(tester, tool, away: false);
        final before = pixelsOf(control);
        await make(tester, control);
        await madeOneStep(tester, control);
        final expected = pixelsOf(control);
        for (final cel in edit.endsWith('the range') ? inked : ['c1']) {
          expect(
            before.entries.any(
              (tile) =>
                  tile.key.$1 == cel &&
                  !listEquals(tile.value, expected[tile.key]),
            ),
            isTrue,
            reason: '⛔premise: it reaches the ink of $cel',
          );
        }

        final session = await pump(tester, tool, away: true);
        await make(tester, session);
        await madeOneStep(tester, session);
        same(pixelsOf(session), expected, 'edited');
        same(await savedAndOpened(tester, session), expected, 'saved');

        await pressCtrl(tester, LogicalKeyboardKey.keyZ);
        await aFewFrames(tester);
        expect(session.historyManager.undoCount, 0, reason: 'undone');
        same(pixelsOf(session), before, 'undone');
      });
    });
  }
}

/// What some cels hold: a tile's bytes, by the cel and where it lies.
typedef _Pixels = Map<(String, TileCoord), Uint8List>;
