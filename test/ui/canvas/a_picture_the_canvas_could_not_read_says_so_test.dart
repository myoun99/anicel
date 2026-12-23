import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelUnreadableNow;
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/unread_cels_read_again.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/cels_parked_cold.dart';

/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q6
/// a (유저 2026-12-18): a picture of the frame the canvas stands on that
/// would not read is said on the canvas — 「읽지 못한 그림 n」 on its pill,
/// the window of such pictures listing them when it is pressed — and once
/// the app reads it again, it is back and the pill goes, nothing said.
void main() {
  // The app reads a cel the canvas could not read again by itself, as it
  // does out of a test (`UnreadCelsReadAgain.byItself`).
  setUp(() => UnreadCelsReadAgain.byItself = true);
  tearDown(() => UnreadCelsReadAgain.byItself = false);

  const cels = ['c0', 'c1'];
  const pill = ValueKey<String>('unread-cels-pill');
  const words = ValueKey<String>('unread-cels-pill-words');
  const list = ValueKey<String>('unread-cels-pill-list');
  const window = ValueKey<String>('unread-cel-window');
  const close = ValueKey<String>('unread-cel-close');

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

  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  BrushFrameKey keyOf(EditorSessionManager session, String cel) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        session.layers.firstWhere((l) => l.frames.length == cels.length).id,
        FrameId(cel),
      );

  BitmapSurface inked(BitmapSurface like) => BitmapSurface(
    canvasSize: like.canvasSize,
    tileSize: like.tileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: like.tileSize,
        pixels: Uint8List.fromList([
          for (var at = 0; at < like.tileSize * like.tileSize; at += 1)
            ...const [0x30, 0x60, 0x90, 0xFF],
        ]),
      ),
    },
  );

  /// The app up on [cels], c1 drawn and parked in the run's room with its
  /// file away a moment (a volume that blinked) — or [held] by another where
  /// it stands —, standing on c0. Answers how to bring it back.
  Future<void Function()> pump(
    WidgetTester tester, {
    bool held = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    final session = sessionOf(tester);
    session.selectLayer(
      session.layers.firstWhere((l) => l.frames.length == cels.length).id,
    );
    session.selectFrameIndex(0);
    await tester.pump();
    final store = session.renderCaches.brushFrameStore;
    final c1 = keyOf(session, 'c1');
    final like = session.pixelEditing.coordinator!.currentSurfaceOf(
      keyOf(session, 'c0'),
    );
    parkCold(store, {c1: inked(like)});
    final park = File(store.bakedSnapshotForSave().cold[c1]!.filePath);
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
    expect(find.byKey(pill), findsNothing, reason: '⛔premise: c0 reads');
    return back;
  }

  /// What the app reports while [body] runs.
  Future<List<Object>> reportedIn(Future<void> Function() body) async {
    final told = <Object>[];
    final reported = FlutterError.onError;
    FlutterError.onError = (details) => told.add(details.exception);
    try {
      await body();
    } finally {
      FlutterError.onError = reported;
    }
    return told;
  }

  /// [body] run with what the app reports collected: a picture whose file
  /// is gone is the pictures' to tell ([CelUnreadableNow]) — anything else
  /// reported fails.
  Future<void> nothingElseThrows(Future<void> Function() body) async {
    expect([
      for (final error in await reportedIn(body))
        if (error is! CelUnreadableNow) '$error',
    ], isEmpty, reason: 'nothing else is reported');
  }

  /// Up on c1 — the frame whose picture would not read — and asked of it
  /// by the canvas (two frames: one to read, one to tell).
  Future<EditorSessionManager> onC1(WidgetTester tester) async {
    final session = sessionOf(tester);
    session.selectFrameIndex(1);
    await tester.pump();
    await tester.pump();
    return session;
  }

  testWidgets('the frame whose picture would not read wears the pill, '
      'counted, and the frame that reads does not', (tester) async {
    await pump(tester);
    await nothingElseThrows(() async {
      final session = await onC1(tester);

      expect(find.byKey(pill), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(words)).data,
        AppText.strings.unreadCelsOnTheCanvasTemplate.replaceAll(
          '{count}',
          '1',
        ),
      );

      session.selectFrameIndex(0);
      await tester.pump();
      expect(find.byKey(pill), findsNothing, reason: 'c0 reads');
    });
  });

  testWidgets('🚨a picture pasted of a project closed since is told so too, '
      'and the frame is painted without it — nothing comes apart', (
    tester,
  ) async {
    await pump(tester);
    final session = sessionOf(tester);
    final store = session.renderCaches.brushFrameStore;
    final like = session.pixelEditing.coordinator!.currentSurfaceOf(
      keyOf(session, 'c0'),
    );
    store.storeBakedSurface(
      keyOf(session, 'c1'),
      aPictureKeptNowhere(inked(like)),
    );

    final told = <FlutterErrorDetails>[];
    final reported = FlutterError.onError;
    FlutterError.onError = told.add;
    try {
      await onC1(tester);
      await tester.pumpAndSettle();
    } finally {
      FlutterError.onError = reported;
    }

    // ⛔A throw out of a paint is the framework's to report, and leaves the
    // box it was painting unpainted.
    expect([
      for (final error in told)
        if (error.library == 'rendering library') '${error.exception}',
    ], isEmpty);
    expect([
      for (final error in told)
        if (error.exception is! CelUnreadableNow) '${error.exception}',
    ], isEmpty, reason: 'nothing else is reported');
  });

  testWidgets('pressed, it lists the picture as the window of such '
      'pictures names it', (tester) async {
    await pump(tester);
    await nothingElseThrows(() async {
      final session = await onC1(tester);
      await tester.tap(find.byKey(words));
      await tester.pumpAndSettle();

      expect(find.byKey(window), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(window),
          matching: find.text(
            session.unreadPictures.nameOf(keyOf(session, 'c1')),
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(close));
      await tester.pumpAndSettle();
      expect(find.byKey(window), findsNothing);
    });
  });

  // ↩️It stood under the paper: fitted, that is behind the bar and the
  // timeline, and at 100% past the view (검증/메인PC 2026-12-22, 1.0.1's app).
  testWidgets('it is in sight at once, and stays where it is as the view '
      'moves', (tester) async {
    await pump(tester);
    await nothingElseThrows(() async {
      await onC1(tester);
      final stood = tester.getRect(find.byKey(pill));
      void inSight(String when) {
        for (final part in const [words, list]) {
          expect(
            find.byKey(part).hitTestable(),
            findsOneWidget,
            reason: '$when: $part',
          );
        }
        expect(tester.getRect(find.byKey(pill)), stood, reason: when);
      }

      inSight('as the app stands');
      for (final button in const ['fit', 'zoom-in', 'zoom-in', 'zoom-out']) {
        await tester.tap(
          // The canvas's own: the viewer wears the same pill.
          find.descendant(
            of: find.byType(MainCanvasBrushHost),
            matching: find.byKey(ValueKey<String>('canvas-viewport-$button')),
          ),
        );
        await tester.pumpAndSettle();
        inSight('after $button');
      }
    });
  });

  testWidgets('a run has no warning over it, and it is back as the run ends '
      'on that frame', (tester) async {
    await pump(tester);
    await nothingElseThrows(() async {
      final session = await onC1(tester);
      expect(find.byKey(pill), findsOneWidget, reason: '⛔premise');

      final playback = session.playbackRig.playback;
      playback.play(scope: PlaybackScope.activeCut);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(pill), findsNothing);

      playback.stop();
      await tester.pump();
      session.selectFrameIndex(1);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(pill), findsOneWidget);
    });
  });

  testWidgets('🚨a read of it anywhere that reads takes the pill down — '
      'the store\'s word heard alone', (tester) async {
    final back = await pump(tester);
    await nothingElseThrows(() async {
      final session = await onC1(tester);
      final store = session.renderCaches.brushFrameStore;
      final c1 = keyOf(session, 'c1');
      expect(find.byKey(pill), findsOneWidget, reason: '⛔premise: asked');

      back();
      // Read by the store's own door, as a save's or a look's read is:
      // nothing of the session moves — only the store's word that it
      // reads now.
      expect(store.bakedSurfaceOrNull(c1), isNotNull);
      expect(store.isRefusedThisMoment(c1), isFalse);
      await tester.pump();
      await tester.pump();

      // ⛔Mutation: the store's word unheard → the pill stands over a
      // picture that reads, till something else moves.
      expect(find.byKey(pill), findsNothing);
    });
  });

  // 🔬검증/서피스 12-19 00:58, a release with the run's room held: eleven
  // framework errors of a cel that read once it was let go.
  testWidgets('🚨a cel whose file is held this moment wears the pill and is '
      'no error of the framework\'s — and comes back by itself once it is '
      'let go', (tester) async {
    final letGo = await pump(tester, held: true);
    final reported = await reportedIn(() async {
      await onC1(tester);
      expect(find.byKey(pill), findsOneWidget, reason: 'it is said here');

      letGo();
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(pill), findsNothing);
    });
    // ⛔Mutation: reported as any failure is → an error a frame asked for.
    expect(reported, isEmpty);
  }, skip: !Platform.isWindows); // A lock refuses a read on Windows.

  testWidgets('🚨once its file is back the app reads it again by itself — '
      'the pill goes, nothing pressed', (tester) async {
    final back = await pump(tester);
    await nothingElseThrows(() async {
      final session = await onC1(tester);
      expect(find.byKey(pill), findsOneWidget, reason: '⛔premise: asked');

      back();
      await tester.pump(const Duration(seconds: 2));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(pill), findsNothing);
      expect(
        session.renderCaches.brushFrameStore.isRefusedThisMoment(
          keyOf(session, 'c1'),
        ),
        isFalse,
      );
    });
  });
}
