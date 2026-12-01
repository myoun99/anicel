import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart'
    show letTheGoneAppGpuEngineGo;
import 'package:anicel/src/native/engine_refusals.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/lost_screen_restart.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../helpers/dart_sources.dart' show filesUnder;
import '../helpers/no_rooms_of_runs.dart';
import '../helpers/opened_session.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/the_apps_engine_let_go.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🗣️Q9 (유저 2026-12-01, card the-screen-stands-again-but-the-apps-own-
/// pictures-do-not): 「프로젝트 파일은 두고 따로 남긴 뒤 알린다」 — at
/// [저장하고 다시 시작], a project whose save would write a tile as the
/// picture it landed on, its last strokes gone with the device and made
/// again on no engine, is not saved over its file: it is kept aside in
/// this run's outbox, Windows says 「마지막 획 일부를 살리지 못했다」 naming
/// it, and Anicel starts again without it — its room let go, so the run
/// started again takes it out and asks (card
/// a-restart-save-with-strokes-lost-keeps-the-project-file). One that
/// loses nothing is saved as before.
///
/// ⚠️Each test loses the app's engine, and none opens in its place: a
/// device that is gone is gone for its process, and the next test finds
/// the next engine (`the_apps_engine_let_go.dart`). The save is a real one
/// — its workers and files run with [WidgetTester.runAsync].
void main() {
  eachTestStartsWithNoRoomsOfRuns();
  late List<MethodCall> said;
  late List<Object?> answers;

  setUp(() {
    said = [];
    answers = [];
    FolderPicker.debugOperatingSystem = 'windows';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(LostScreen.channel, (call) async {
          said.add(call);
          return answers.isEmpty ? -1 : answers.removeAt(0);
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(LostScreen.channel, null);
      LostScreen.debugForget();
    });
  });

  List<String> methods() => [for (final call in said) call.method];

  /// A session with one cel drawn, at the first tile [tile] — and the cel.
  (EditorSessionManager, BrushFrameKey) aSessionDrawn(
    BitmapTile Function(EngineTileLedger ledger) tile,
  ) {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final cut = session.requireActiveCut;
    session.createDrawingAtCurrentFrame();
    final selection = session.editingCanvas.activeBrushEditorSelection!;
    final cel = session.brushFrameKeyForCut(
      cut,
      selection.layerId,
      selection.frameId,
    );
    session.renderCaches.brushFrameStore.storeBakedSurface(
      cel,
      BitmapSurface(
        canvasSize: cut.canvasSize,
        tileSize: gpuTileSide,
        tiles: {TileCoord(x: 0, y: 0): tile(EngineTileLedger.instance)},
      ),
    );
    return (session, cel);
  }

  /// A tile of 9s the engine alone holds, its copy not come, landed on a
  /// tile of 3s: gone with its device, it reads as the 3s.
  BitmapTile ninesOnThrees(EngineTileLedger ledger) {
    final under = BitmapTile(
      size: gpuTileSide,
      pixels: Uint8List(gpuTileBytes)..fillRange(0, gpuTileBytes, 3),
    );
    final landed = landedOn(ledger, [under], 9).single;
    expect(landed.isOnlyOnEngine, isTrue, reason: '⛔premise: no copy yet');
    return landed;
  }

  /// The app's engine gone with the screen's device, and none opened in
  /// its place — the doors the test watches put back.
  void theDeviceGoesAndNoneOpens() {
    addTearDown(() {
      EngineRefusals.debugForget();
      letTheGoneAppGpuEngineGo();
    });
    theAppsEngineLost();
    final wasReported = FlutterError.onError;
    final wasUncaught = PlatformDispatcher.instance.onError;
    EngineRefusals.install(openAnother: () async {});
    FlutterError.onError = wasReported;
    PlatformDispatcher.instance.onError = wasUncaught;
  }

  /// [저장하고 다시 시작] pressed on the screen gone, for [sessions].
  Future<void> savedAndStartedAgain(
    WidgetTester tester,
    List<EditorSessionManager> sessions,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(SizedBox));
    await tester.runAsync(() async {
      LostScreen.debugGo();
      await keepTheWorkOfALostScreen(context, () => sessions);
    });
  }

  /// The project files in this run's outbox.
  List<File> keptAside() {
    final outbox = Directory('${SessionScratch.thisRunsFolder()}/Outbox');
    if (!outbox.existsSync()) {
      return [];
    }
    return [
      for (final file in filesUnder(outbox.path))
        if (file.path.endsWith('.anicel')) file,
    ];
  }

  testWidgets('🎯a project whose last strokes went with the device is kept '
      'aside — its file not saved over, its work whole in this run\'s '
      'outbox — Windows says so naming it, and Anicel starts again without '
      'it, its room let go for the run it starts', (tester) async {
    final folder = Directory.systemTemp.createTempSync('lost-strokes-');
    deleteAfterSessionEnds(folder);
    final file = File('${folder.path}/kept.anicel')..writeAsBytesSync([0]);
    final (session, cel) = aSessionDrawn(ninesOnThrees);
    session.projectFile.bindToSavedFile(
      file.path,
      mediaInFile: const {},
      fontsInFile: const {},
      cleanAsOf: -1,
    );
    expect(session.projectFile.wouldLoseWork(), isTrue, reason: '⛔premise');
    theDeviceGoesAndNoneOpens();
    answers.addAll([0, 0, true]);

    await savedAndStartedAgain(tester, [session]);

    expect(methods(), [
      LostScreen.askMethod,
      LostScreen.askMethod,
      LostScreen.startAgainMethod,
    ]);
    final strings = AppText.strings;
    final notice = said[1].arguments as List;
    expect(notice[0], strings.commonNotice);
    expect(notice[1], startsWith(strings.screenWentStrokesLost));
    expect(notice[1], contains(session.repository.requireProject().name));
    expect(said[2].arguments, isEmpty, reason: 'not started again with it');
    expect(file.readAsBytesSync(), [0], reason: 'its file not saved over');
    expect(SessionScratch.debugHoldsItsRoom, isFalse, reason: 'room let go');
    final kept = keptAside().single;
    await tester.runAsync(() async {
      final opened = await openedSession(kept.path);
      try {
        final tile = opened.renderCaches.brushFrameStore
            .bakedSurfaceOrNull(cel)!
            .tileAt(TileCoord(x: 0, y: 0))!;
        expect(tile.pixels, everyElement(3), reason: 'as it landed on');
      } finally {
        opened.dispose();
      }
    });
  });

  testWidgets('one never saved is kept aside the same way, with no save '
      'window asking where', (tester) async {
    final (session, _) = aSessionDrawn(ninesOnThrees);
    expect(session.projectFile.path, isNull, reason: '⛔premise: never saved');
    var windows = 0;
    FolderPicker.debugSaveDestinationPicker = ({
      required suggestedName,
      initialDirectory,
    }) async {
      windows += 1;
      return const FolderGrant.cancelled();
    };
    theDeviceGoesAndNoneOpens();
    answers.addAll([0, 0, true]);

    await savedAndStartedAgain(tester, [session]);

    expect(windows, 0, reason: 'no save window asked where');
    expect(methods(), [
      LostScreen.askMethod,
      LostScreen.askMethod,
      LostScreen.startAgainMethod,
    ]);
    expect(
      (said[1].arguments as List)[1],
      startsWith(AppText.strings.screenWentStrokesLost),
    );
    expect(said[2].arguments, isEmpty);
    expect(keptAside(), hasLength(1));
  });

  testWidgets('Anicel not started again: the room it let go is taken back '
      '— and none is made where it held none', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    expect(session.projectFile.wouldLoseWork(), isFalse, reason: '⛔premise');
    final started = [
      LostScreen.askMethod,
      LostScreen.startAgainMethod,
      LostScreen.askMethod,
    ];

    answers.addAll([0, false, 0]);
    await savedAndStartedAgain(tester, [session]);
    expect(methods(), started);
    expect(SessionScratch.debugHoldsItsRoom, isFalse);
    expect(Directory(SessionScratch.thisRunsFolder()).existsSync(), isFalse);

    said.clear();
    SessionScratch.ensureThisRunsFolder();
    answers.addAll([0, false, 0]);
    await savedAndStartedAgain(tester, [session]);
    expect(methods(), started);
    expect(SessionScratch.debugHoldsItsRoom, isTrue);
  });

  testWidgets('one whose tiles\' copies had come loses nothing: saved into '
      'its file as before, and started again with it — nothing kept aside, '
      'nothing said of strokes', (tester) async {
    final folder = Directory.systemTemp.createTempSync('lost-strokes-');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path}/saved.anicel';
    late final BitmapTile sevens;
    final (session, cel) = aSessionDrawn(
      (ledger) => sevens = landedOn(ledger, [null], 7).single,
    );
    await tester.runAsync(() async {
      final ledger = EngineTileLedger.instance;
      while (await ledger.copyHereABatch()) {}
    });
    expect(sevens.isOnlyOnEngine, isFalse, reason: '⛔premise: its copy came');
    session.projectFile.bindToSavedFile(
      path,
      mediaInFile: const {},
      fontsInFile: const {},
      cleanAsOf: -1,
    );
    theDeviceGoesAndNoneOpens();
    answers.addAll([0, true]);

    await savedAndStartedAgain(tester, [session]);

    expect(methods(), [LostScreen.askMethod, LostScreen.startAgainMethod]);
    expect(said.last.arguments, [path]);
    expect(keptAside(), isEmpty);
    await tester.runAsync(() async {
      final opened = await openedSession(path);
      try {
        final tile = opened.renderCaches.brushFrameStore
            .bakedSurfaceOrNull(cel)!
            .tileAt(TileCoord(x: 0, y: 0))!;
        expect(tile.pixels, everyElement(7));
      } finally {
        opened.dispose();
      }
    });
  });
}
