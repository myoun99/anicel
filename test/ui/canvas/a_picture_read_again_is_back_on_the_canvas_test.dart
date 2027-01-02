import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelUnreadableNow;
import 'package:anicel/src/services/commands/give_cel_pictures_command.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/session/unread_cels_read_again.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/the_apps_engine_let_go.dart';

/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q6
/// a (유저 2026-12-18): 「읽히면 그림이 돌아오고 알약이 사라진다」 — THE
/// PICTURE COMES BACK ON THE FRAME THE CANVAS STANDS ON, as the pixels of
/// its screen say it, whichever row it is of and whoever read it.
///
/// 🔬검증/서피스 12-19 06:48, a release on 8a07d9834: the pill went within
/// three seconds of the file let go, and the frame stood on was white
/// paper still, 33 seconds on — till another frame was stepped to. ↩️What
/// was pinned was the pill and the store's word, and no test looked at the
/// canvas.
void main() {
  opensTheEnginesScreens();
  setUp(() => UnreadCelsReadAgain.byItself = true);
  tearDown(() => UnreadCelsReadAgain.byItself = false);

  const pill = ValueKey<String>('unread-cels-pill');
  const fill = [0x30, 0x60, 0x90];
  const under = LayerId('under-row');
  const inked = FrameId('u1');

  /// The default cut's drawing row over another of its kind, each one cel a
  /// frame long at the first two frames.
  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    Layer drawn(Layer layer, String name) => layer.copyWith(
      frames: [
        for (var at = 0; at < 2; at += 1)
          Frame(id: FrameId('$name$at'), duration: 1),
      ],
      timeline: {
        for (var at = 0; at < 2; at += 1)
          at: TimelineExposure.drawing(FrameId('$name$at'), length: 1),
      },
    );
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id) ...[
                    drawn(layer.copyWith(id: under, name: 'Under'), 'u'),
                    drawn(layer, 'o'),
                  ] else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  BrushFrameKey keyOf(EditorSessionManager session, FrameId cel) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        session.layers
            .firstWhere((l) => l.frames.any((frame) => frame.id == cel))
            .id,
        PictureId.first(cel),
      );

  /// A cel inked over the tile at the middle of its canvas — of many
  /// colours that all count as [fill] on the screen ([inkOnScreen]): a tile
  /// of one colour holds no block, so it waits in no bytes.
  BitmapSurface inkedLike(BitmapSurface like) => BitmapSurface(
    canvasSize: like.canvasSize,
    tileSize: like.tileSize,
    tiles: {
      TileCoord.fromPixel(
        pixelX: like.canvasSize.width ~/ 2,
        pixelY: like.canvasSize.height ~/ 2,
        tileSize: like.tileSize,
      ): BitmapTile(
        size: like.tileSize,
        pixels: Uint8List.fromList([
          for (var at = 0; at < like.tileSize * like.tileSize; at += 1) ...[
            for (final (channel, of) in fill.indexed) of + at % (3 + channel),
            0xFF,
          ],
        ]),
      ),
    },
  );

  /// Whether the cel's ink is on the canvas, as the frame's own screen
  /// shows it. ⛔Not off a shot of the window: it has none of what the
  /// engine draws, so the ink was never in it, read or not (this file's
  /// first cut, red for that alone).
  Future<bool> inkOnScreen(WidgetTester tester) async {
    final shot = await shotOfBox(
      tester,
      tester.renderObject<RenderBox>(
        theFrameScreenIn(theFramesPicture(within: mainCanvasPanel())),
      ),
    );
    var ink = 0;
    for (var at = 0; at < shot.rgba.length; at += 4) {
      if ([
        for (var channel = 0; channel < 3; channel += 1)
          (shot.rgba[at + channel] - fill[channel]).abs(),
      ].every((apart) => apart < 8)) {
        ink += 1;
      }
    }
    return ink > 20;
  }

  /// Whether the row the canvas stands on, as a hand on it draws it
  /// ([LiveRows]), has nothing on it.
  bool penDrawsNothing(WidgetTester tester) => tester
      .widget<FramePictureView>(theFramesPicture(within: mainCanvasPanel()))
      .live!
      .activeSurfacePainter!
      .surface
      .holdsNothing;

  /// Lends both clocks till the cel's ink is on the canvas: whether it came.
  ///
  /// ⛔Not a number of rounds ([waitPatience]'s law): a frame goes up once
  /// the GPU has finished it, and the GPU is shared with every other run.
  /// ↩️It was twelve beats of 40 ms, and red once in a batch of seven runs
  /// at once (서피스, 2026-12-23) — a frame late and a frame never asked for
  /// told alike.
  Future<bool> inkComesOnScreen(WidgetTester tester) =>
      settleAsync(tester, () => inkOnScreen(tester));

  /// The app up standing on [row] at the first frame.
  Future<EditorSessionManager> up(WidgetTester tester, FrameId row) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    final session = sessionOf(tester);
    session.selectLayer(keyOf(session, row).layerId);
    session.selectFrameIndex(0);
    await tester.pump();
    return session;
  }

  /// [up], the under row's second cel parked in the run's room with its
  /// file [held] by another this moment, or away (a volume that blinked).
  /// Answers how to bring it back.
  Future<void Function()> pump(
    WidgetTester tester, {
    required FrameId row,
    bool held = false,
  }) async {
    final session = await up(tester, row);
    final store = session.renderCaches.brushFrameStore;
    final cel = keyOf(session, inked);
    final like = session.pixelEditing.coordinator!.currentSurfaceOf(
      keyOf(session, row),
    );
    parkCold(store, {cel: inkedLike(like)});
    final park = File(store.bakedSnapshotForSave().cold[cel]!.filePath);
    final void Function() back;
    if (held) {
      final hold = park.openSync(mode: FileMode.append)
        ..lockSync(FileLock.exclusive);
      var letGo = false;
      back = () {
        if (!letGo) {
          letGo = true;
          hold.closeSync();
        }
      };
    } else {
      final away = park.renameSync('${park.path}.away');
      back = () {
        if (away.existsSync()) {
          away.renameSync(park.path);
        }
      };
    }

    addTearDown(back);
    await tester.pumpAndSettle();
    return back;
  }

  /// [body] run with what the app reports collected: a picture whose file
  /// is gone is the pictures' to tell ([CelUnreadableNow]) — anything else
  /// reported fails.
  Future<void> nothingElseThrows(Future<void> Function() body) async {
    final told = <String>[];
    final reported = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception is! CelUnreadableNow) {
        told.add('${details.exception}');
        // Said where [body] fails first too.
        printOnFailure('reported meanwhile: ${details.exception}');
      }
    };
    try {
      await body();
    } finally {
      FlutterError.onError = reported;
    }
    expect(told, isEmpty, reason: 'nothing else is reported');
  }

  for (final (stands, row) in const [
    ('the row the canvas stands on', FrameId('u0')),
    ('a row under the one it stands on', FrameId('o0')),
  ]) {
    testWidgets('⛔CONTROL: a picture of $stands that reads is on the canvas as '
        'it is stepped to', (tester) async {
      final back = await pump(tester, row: row);
      back();
      sessionOf(tester).selectFrameIndex(1);
      await tester.pump();
      expect(await inkComesOnScreen(tester), isTrue);
      expect(find.byKey(pill), findsNothing);
    });

    // ⚠️Held and gone were two roads till 2026-12-27: the frame of a held
    // file's cel was given up on whole. The release above held it.
    for (final (reads, held, byTheApp) in const [
      ('whose file was held is back on the canvas once the app', true, true),
      ('whose file was held is back on the canvas once another', true, false),
      ('whose file was gone is back on the canvas once the app', false, true),
      ('whose file was gone is back on the canvas once another', false, false),
    ]) {
      testWidgets('🚨a picture of $stands $reads read it, nothing stepped '
          'to', (tester) async {
        final back = await pump(tester, row: row, held: held);
        await nothingElseThrows(() async {
          final session = sessionOf(tester);
          session.selectFrameIndex(1);
          await theMoveLands(tester, session);
          expect(
            await settleAsync(tester, () => nothingOnItsWay(tester)),
            isTrue,
            reason: 'LIVENESS: the frame without it stands',
          );
          await tester.pump();
          expect(find.byKey(pill), findsOneWidget, reason: '⛔premise: asked');
          expect(
            await inkOnScreen(tester),
            isFalse,
            reason: '⛔premise: it would not read',
          );

          back();
          final store = session.renderCaches.brushFrameStore;
          final cel = keyOf(session, inked);
          if (byTheApp) {
            await tester.pump(const Duration(seconds: 2));
          } else {
            expect(store.bakedSurfaceOrNull(cel), isNotNull);
          }
          expect(
            await settleAsync(tester, () => !store.isRefusedThisMoment(cel)),
            isTrue,
            reason: 'LIVENESS: it is read',
          );
          final shown = await inkComesOnScreen(tester);
          expect(find.byKey(pill), findsNothing, reason: 'it reads');
          expect(shown, isTrue, reason: 'the picture is back');
        });
      }, skip: held && !Platform.isWindows); // A lock refuses a read there.
    }
  }

  // 🔬검증/메인PC 2027-01-02, pictures a file had lost given back to a row
  // and the giving undone: a step that moves pictures alone changes nothing
  // of the document, and the canvas heard of pixels written alone. Where the
  // frame is made anew with the picture, its landing had the canvas look;
  // without it the frame is the one before, and nothing lands.
  for (final (stands, row) in const [
    ('the row the canvas stands on', FrameId('u0')),
    ('a row under the one it stands on', FrameId('o0')),
  ]) {
    testWidgets('🚨a picture given to $stands by a step that gives it alone is '
        'on the canvas, and gone from it as the step is undone', (
      tester,
    ) async {
      final session = await up(tester, row);
      final store = session.renderCaches.brushFrameStore;
      const first = FrameId('u0');
      final cel = keyOf(session, first);
      final lost = session.brushFrameKeyForCut(
        session.requireActiveCut,
        const LayerId('a row deleted'),
        const PictureId.first(first),
      );
      store.storeBakedSurface(
        lost,
        inkedLike(session.pixelEditing.coordinator!.currentSurfaceOf(cel)),
      );
      Future<bool> shows({required bool ink}) => settleAsync(
        tester,
        () async => await inkOnScreen(tester) == ink,
      );
      expect(await shows(ink: false), isTrue, reason: '⛔premise');

      session.historyManager.execute(
        GiveCelPicturesCommand(
          store: store,
          given: [(lost, cel)],
          paperOf: (_) => session.requireActiveCut.canvasSize,
          cacheInvalidationSink: session.renderCaches.cacheInvalidationHub,
        ),
      );
      expect(await shows(ink: true), isTrue, reason: 'given');
      session.undo();
      expect(await shows(ink: false), isTrue, reason: 'undone');
      session.redo();
      expect(await shows(ink: true), isTrue, reason: 'redone');
      session.undo();
      expect(await shows(ink: false), isTrue, reason: 'undone again');
    });
  }

  // 🔬2026-12-23: the moment another reads it, moved along the step in 162
  // places over both rows — 61 of them never came back, in 25 s of waiting.
  // One round of the real clock on, what is being made is the frame left
  // still; a few on, the frame stands without the cel and nobody has asked
  // again.
  for (final (stands, row) in const [
    ('the row the canvas stands on', FrameId('u0')),
    ('a row under the one it stands on', FrameId('o0')),
  ]) {
    for (final (rounds, moment) in const [
      (1, 'as the step is on its way'),
      (6, 'as the step has landed'),
    ]) {
      testWidgets('🚨a picture of $stands read by another $moment is on the '
          'canvas, and there still when the frame is come back to', (
        tester,
      ) async {
        final back = await pump(tester, row: row, held: true);
        await nothingElseThrows(() async {
          final session = sessionOf(tester);
          final store = session.renderCaches.brushFrameStore;
          final cel = keyOf(session, inked);
          session.selectFrameIndex(1);
          await lendBothClocks(
            tester,
            rounds: rounds,
            beat: const Duration(milliseconds: 1),
          );
          expect(
            store.isRefusedThisMoment(cel),
            isTrue,
            reason: '⛔premise: it was asked for, and would not read',
          );

          back();
          expect(store.bakedSurfaceOrNull(cel), isNotNull);
          expect(await inkComesOnScreen(tester), isTrue);
          expect(find.byKey(pill), findsNothing);
          expect(
            penDrawsNothing(tester),
            row == const FrameId('o0'),
            reason: 'what a stroke draws the row over is the picture too',
          );

          for (final at in [0, 1]) {
            session.selectFrameIndex(at);
            expect(
              await settleAsync(tester, () => session.currentFrameIndex == at),
              isTrue,
              reason: 'LIVENESS: it stands at $at',
            );
          }
          expect(await inkComesOnScreen(tester), isTrue, reason: 'come back');
        });
      }, skip: !Platform.isWindows); // A lock refuses a read on Windows.
    }
  }

  // The frame a step goes to is made for the move (`StandsWithItsPicture`),
  // which notes what it could not make; this one no move asks for.
  testWidgets('🚨a frame the canvas makes itself — a row shown again where it '
      'stands — is back on the canvas once the held file reads', (tester) async {
    final back = await pump(tester, row: const FrameId('o0'), held: true);
    await nothingElseThrows(() async {
      final session = sessionOf(tester);
      session.layerSwitches.toggleLayerVisibility(under);
      session.selectFrameIndex(1);
      await tester.pump();
      expect(
        await settleAsync(tester, () => nothingOnItsWay(tester)),
        isTrue,
        reason: 'LIVENESS: the frame without the row stands',
      );
      expect(find.byKey(pill), findsNothing, reason: '⛔premise: not asked');

      session.layerSwitches.toggleLayerVisibility(under);
      await tester.pump();
      expect(
        await settleAsync(tester, () => find.byKey(pill).evaluate().isNotEmpty),
        isTrue,
        reason: 'LIVENESS: the canvas asked for it, and it would not read',
      );
      expect(await inkOnScreen(tester), isFalse, reason: '⛔premise');

      back();
      await tester.pump(const Duration(seconds: 2));
      final shown = await inkComesOnScreen(tester);
      expect(find.byKey(pill), findsNothing, reason: 'it reads');
      expect(shown, isTrue, reason: 'the picture is back');
    });
  }, skip: !Platform.isWindows); // A lock refuses a read on Windows.

  // 검증/서피스 2026-12-28, the 1119 app: a picture pasted, undone and pasted
  // again, its file away a moment — the pill went, and the canvas was white
  // paper till another frame was stepped to, 5 of 5. The first cel of the two
  // that reads takes back the note of the other, whose row the pen shows
  // before the frame is made with it. ↩️Not the undo's doing: any two cels
  // that wait in the same bytes.
  for (final (pasted, undone) in const [
    ('a picture pasted on a second frame', false),
    ('a paste put back after an undo', true),
  ]) {
    testWidgets('🚨$pasted is back on the canvas once the file they all wait '
        'for reads', (tester) async {
      final session = await up(tester, const FrameId('o0'));
      final store = session.renderCaches.brushFrameStore;
      final copied = keyOf(session, const FrameId('o0'));
      parkCold(store, {
        copied: inkedLike(
          session.pixelEditing.coordinator!.currentSurfaceOf(copied),
        ),
      });
      Future<void> standAt(int frame) async {
        session.selectFrameIndex(frame);
        await theMoveLands(tester, session);
      }

      await standAt(1);
      await standAt(0);
      expect(await inkComesOnScreen(tester), isTrue, reason: '⛔premise');
      store.letGoOfBytesTheEngineHolds();
      session.copyFrameAtCurrentFrame();
      const at = 2;
      await standAt(at);
      session.pasteIndependentFrameAtCurrentFrame();
      await tester.pumpAndSettle();
      if (undone) {
        session.undo();
        await tester.pumpAndSettle();
        session.pasteIndependentFrameAtCurrentFrame();
        await tester.pumpAndSettle();
      }
      await standAt(1);
      // Nothing of it in RAM, and nothing on the engine either.
      store.letGoOfBytesTheEngineHolds();
      theAppsEngineLostAndLetGo();
      await tester.pump();
      await settleAsync(tester, () => nothingOnItsWay(tester));
      final room = SessionScratch.stagedFolder();
      final away = [
        for (final name in filesWrittenUnder(Directory(room)))
          (
            path: '$room/$name',
            file: File('$room/$name').renameSync('$room/$name.away'),
          ),
      ];
      void back() {
        for (final (:path, :file) in away) {
          if (file.existsSync()) {
            file.renameSync(path);
          }
        }
      }

      addTearDown(back);
      await nothingElseThrows(() async {
        await standAt(at);
        expect(
          await settleAsync(
            tester,
            () => find.byKey(pill).evaluate().isNotEmpty,
          ),
          isTrue,
          reason: 'LIVENESS: it is told unread',
        );
        expect(await inkOnScreen(tester), isFalse, reason: '⛔premise');
        expect(
          store.celsRefusedThisMoment,
          hasLength(greaterThan(1)),
          reason: '⛔premise: another waits in the same bytes',
        );

        back();
        await tester.pump(const Duration(seconds: 2));
        expect(await inkComesOnScreen(tester), isTrue);
        expect(find.byKey(pill), findsNothing);
        // And under the frame's own key, where every screen takes it from.
        final view = tester.widget<FramePictureView>(
          theFramesPicture(within: mainCanvasPanel()),
        );
        final pictures = view.run.pictures;
        final key = pictures.keyOfStack(view.nodes, view.picture);
        expect(
          await settleAsync(tester, () => pictures.store.peek(key) != null),
          isTrue,
          reason: 'LIVENESS: its picture is made',
        );
        final size = view.picture.cut.canvasSize;
        final [red, green, blue, _] = pixelsOfPicture(
          pictures.store.peek(key)!,
          Rect.fromLTWH(size.width / 2 + 3, size.height / 2 + 3, 1, 1),
        );
        for (final (channel, reads) in [red, green, blue].indexed) {
          expect(reads, closeTo(fill[channel], 8), reason: 'channel $channel');
        }
      });
    });
  }
}
