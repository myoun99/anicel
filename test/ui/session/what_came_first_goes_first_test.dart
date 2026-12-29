import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/services/persistence/app_save_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/home_page_probes.dart' show addLayer;
import '../../helpers/named_finders.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../timeline/timeline_cell_probe.dart' show timelineCellCenter;

/// Card a-save-leaves-out-strokes-still-held-and-says-nothing (검증/서피스
/// 2026-12-26): a stroke pressed while a move of the playhead waits for its
/// frame's picture is held (11-15 ① (나)) — and what was asked after it went
/// first, or not at all: Ctrl+S was dropped as the strokes were handed on,
/// the window closed with nothing asked, an eye hid the row they were for.
///
/// 🚨The picture never comes here till a test lets it ([_ThePicture]): the
/// canvas stands for as long as the strokes are held.
///
/// ⚠️A press that is still down as they are drawn is given its own time
/// ([later]): the strokes stand at none, and which came first is told by
/// it (`ContactCensus`).
void main() {
  const later = Duration(seconds: 1);

  late Directory folder;
  late _ThePicture picture;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('came-first');
    picture = _ThePicture();
  });

  tearDown(() {
    AppSave.settings.value = const AppSaveSettings();
    deleteTempQuietly(folder);
  });

  /// The cel the canvas of [session] draws on.
  BrushFrameKey celStoodOn(EditorSessionManager session) {
    final on = session.editingCanvas.activeBrushEditorSelection!;
    return session.brushFrameKeyForCut(
      session.requireActiveCut,
      on.layerId,
      on.pictureId,
    );
  }

  BitmapSurface? inkOf(EditorSessionManager session, BrushFrameKey cel) =>
      session.renderCaches.brushFrameStore.bakedSurfaceOrNull(cel);

  Future<void> strokeAt(
    WidgetTester tester,
    double dx, {
    PointerDeviceKind hand = PointerDeviceKind.mouse,
  }) async {
    final at = visibleCanvasPoint(tester) + Offset(dx, 0);
    final pen = await tester.startGesture(
      at,
      kind: hand,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    await pen.moveTo(at + const Offset(24, 6));
    await tester.pump();
    await pen.up();
    await tester.pump();
  }

  /// The app standing on frame 0 of two rows — the upper stood on, drawn on
  /// frames 0 and 1 — saved in a file, with no picture of frame 1 kept: its
  /// cel there, and the ink on it.
  Future<
    ({
      EditorSessionManager session,
      String path,
      BrushFrameKey cel,
      BitmapSurface? ink,
    })
  >
  aSavedProject(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    await addLayer(tester);
    final session = tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .session;
    for (final frame in [0, 1]) {
      session.selectFrameIndex(frame);
      await theMoveLands(tester, session);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      await strokeAt(tester, frame * 30.0);
      await tester.pumpAndSettle();
    }
    final cel = celStoodOn(session);
    session.selectFrameIndex(0);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    final path = '${folder.path.replaceAll('\\', '/')}/work.anicel';
    await tester.runAsync(
      () => session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      ),
    );
    await tester.pumpAndSettle();
    expect(session.projectFile.hasUnsavedChanges, isFalse, reason: 'premise');
    session.playbackRig.framePictures.store.letGoUnpinnedWhere((_) => true);
    return (session: session, path: path, cel: cel, ink: inkOf(session, cel));
  }

  /// [aSavedProject], laid out as [ready] leaves it, a move to frame 1
  /// waiting, and two strokes of [hand] held.
  Future<
    ({
      EditorSessionManager session,
      String path,
      BrushFrameKey cel,
      BitmapSurface? ink,
      int undos,
    })
  >
  twoStrokesHeld(
    WidgetTester tester, {
    PointerDeviceKind hand = PointerDeviceKind.mouse,
    Future<void> Function()? ready,
  }) async {
    final (:session, :path, :cel, :ink) = await aSavedProject(tester);
    await ready?.call();
    picture.awaited(() => session.selectFrameIndex(1));
    await tester.pump();
    expect(session.standsWithItsPicture.waitsFor.value, 1, reason: 'premise');
    final undos = session.historyManager.undoCount;
    await strokeAt(tester, 60, hand: hand);
    await strokeAt(tester, 90, hand: hand);
    expect(
      session.standsWithItsPicture.holdsPresses,
      isTrue,
      reason: 'premise: the strokes came down on the canvas',
    );
    expect(
      session.historyManager.undoCount,
      undos,
      reason: 'premise: held, neither drawn yet',
    );
    expect(session.projectFile.hasUnsavedChanges, isFalse, reason: 'premise');
    return (session: session, path: path, cel: cel, ink: ink, undos: undos);
  }

  /// A few frames, the picture still away.
  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 6; i += 1) {
      await tester.pump();
    }
  }

  /// The strokes held are drawn: both, on frame 1.
  void expectDrawn(EditorSessionManager session, int undos) {
    expect(session.currentFrameIndex, 1);
    expect(session.historyManager.undoCount, undos + 2);
  }

  testWidgets('🚨Ctrl+S writes the strokes held before it, and waits for no '
      'picture', (tester) async {
    final (:session, :path, :cel, :ink, :undos) = await twoStrokesHeld(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await frames(tester);

    expectDrawn(session, undos);
    expect(
      await settleAsync(tester, () => !session.projectFile.hasUnsavedChanges),
      isTrue,
      reason: 'saved, with nothing left to save',
    );
    expect(
      await settleAsync(
        tester,
        () => find
            .byKey(const ValueKey<String>('save-progress-dialog'))
            .evaluate()
            .isEmpty,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
    );
    final back = (await tester.runAsync(() => openedSession(path)))!;
    addTearDown(back.dispose);
    final saved = inkOf(back, cel)!.tiles;
    expect(saved.keys.toSet(), inkOf(session, cel)!.tiles.keys.toSet());
    expect(saved.length, greaterThan(ink!.tiles.length));
  });

  testWidgets('🚨Ctrl+Shift+S asks for a place once the strokes held are '
      'drawn', (tester) async {
    final (:session, path: _, cel: _, ink: _, :undos) = await twoStrokesHeld(
      tester,
    );
    FolderPicker.debugOperatingSystem = 'windows';
    addTearDown(() => FolderPicker.debugOperatingSystem = null);
    final drawnAsAsked = <int>[];
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async {
      drawnAsAsked.add(session.historyManager.undoCount);
      return const FolderGrant.cancelled();
    };
    addTearDown(() => FolderPicker.debugSaveDestinationPicker = null);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await frames(tester);

    expect(drawnAsAsked, [undos + 2]);
  });

  testWidgets('🚨closing the app asks about the strokes held', (tester) async {
    final (:session, path: _, cel: _, ink: _, :undos) = await twoStrokesHeld(
      tester,
    );

    AppExitResponse? answered;
    final asked = tester.binding.handleRequestAppExit().then(
      (said) => answered = said,
    );
    await frames(tester);

    expectDrawn(session, undos);
    expect(answered, isNull, reason: 'asked first');
    await tester.tap(find.byKey(const ValueKey<String>('system-exit-cancel')));
    await tester.pumpAndSettle();
    await asked;
    expect(answered, AppExitResponse.cancel);
  });

  testWidgets('🚨the clock saves the strokes held', (tester) async {
    AppSave.settings.value = const AppSaveSettings(periodicSnapshotMinutes: 3);
    final (:session, path: _, cel: _, ink: _, :undos) = await twoStrokesHeld(
      tester,
    );

    await tester.pump(const Duration(minutes: 3));
    await frames(tester);

    expectDrawn(session, undos);
    expect(
      await settleAsync(tester, () => !session.projectFile.hasUnsavedChanges),
      isTrue,
      reason: 'and its save took them',
    );
  });

  testWidgets('🚨an eye pressed after the strokes held hides the row they are '
      'drawn on', (tester) async {
    final (:session, path: _, :cel, :ink, :undos) = await twoStrokesHeld(
      tester,
    );
    final row = session.activeLayerId!;

    await tester.tap(
      find.named('timeline-layer-visibility-${row.value}'),
      warnIfMissed: false,
    );
    await frames(tester);

    expect(session.historyManager.undoCount, greaterThanOrEqualTo(undos + 2));
    expect(inkOf(session, cel), isNot(same(ink)));
    expect(
      session.requireActiveCut.layers
          .firstWhere((layer) => layer.id == row)
          .isVisible,
      isFalse,
      reason: 'and the press went where it was going',
    );
  });

  testWidgets('🚨a row pressed after the strokes held takes none of them', (
    tester,
  ) async {
    final (:session, path: _, :cel, :ink, :undos) = await twoStrokesHeld(
      tester,
    );
    final other = session.requireActiveCut.layers.firstWhere(
      (layer) =>
          layer.id != session.activeLayerId &&
          layer.kind == LayerKind.animation,
    );

    await tester.tapAt(timelineCellCenter(tester, other.id.value, 6));
    await frames(tester);

    expect(session.historyManager.undoCount, undos + 2);
    expect(inkOf(session, cel), isNot(same(ink)));
    await theMoveLands(tester, session);
    expect(session.activeLayerId, other.id, reason: 'and the row is stood on');
    await tester.pump(const Duration(seconds: 1));
  });

  // A pen's hand and a mouse's hold one contact at a time, and a finger's
  // does not: the strokes handed on are told from the press by that.
  const mouse = PointerDeviceKind.mouse;
  const pen = PointerDeviceKind.stylus;
  const finger = PointerDeviceKind.touch;
  for (final (name, draws, presses, held) in [
    ('the mouse that drew them, at once', mouse, mouse, false),
    ('the mouse that drew them', mouse, mouse, true),
    ('the pen that drew them', pen, pen, true),
    ('a finger, a pen having drawn them', pen, finger, true),
  ]) {
    testWidgets('🚨a button pressed after the strokes held acts the first '
        'time, as it is let up — by $name', (tester) async {
      final (:session, path: _, cel: _, ink: _, :undos) = await twoStrokesHeld(
        tester,
        hand: draws,
      );
      final eraser = find.byKey(const ValueKey<String>('tool-eraser-button'));
      bool erasing() => tester.appIconButton(eraser).isSelected;
      expect(erasing(), isFalse, reason: 'premise');

      final press = await tester.createGesture(
        kind: presses,
        buttons: kPrimaryButton,
      );
      await press.down(tester.getCenter(eraser), timeStamp: later);
      if (held) {
        await frames(tester);
        expectDrawn(session, undos);
        expect(erasing(), isFalse, reason: 'not before it is let up');
      }
      await press.up(timeStamp: later * 2);
      await frames(tester);

      expectDrawn(session, undos);
      expect(erasing(), isTrue);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  for (final walks in [false, true]) {
    testWidgets('🚨a run begun by its button while '
        '${walks ? 'an undo walks to its edit' : 'a move waits'} plays from '
        'where the move goes', (tester) async {
      final (:session, path: _, cel: _, ink: _) = await aSavedProject(tester);
      final playback = session.playbackRig.playback;
      picture.awaited(walks ? session.undo : () => session.selectFrameIndex(1));
      await tester.pump();
      expect(session.standsWithItsPicture.waitsFor.value, 1, reason: 'premise');
      final from = <int?>[];
      void hears() => from.add(playback.position?.localFrameIndex);
      playback.isActiveListenable.addListener(hears);

      await tester.tap(
        find.byKey(const ValueKey<String>('playback-play-button')).first,
      );

      expect(from, [1]);
      expect(session.standsWithItsPicture.waitsFor.value, isNull);
      playback.isActiveListenable.removeListener(hears);
      await tester.pump();
      playback.stop();
      await theMoveLands(tester, session);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('🚨a colour pressed after the strokes held is in hand the first '
      'time', (tester) async {
    Future<void> press(String key) async {
      final on = find.byKey(ValueKey<String>(key));
      await tester.ensureVisible(on);
      await tester.pumpAndSettle();
      await tester.tap(on);
      await tester.pumpAndSettle();
    }

    final red = find.byKey(const ValueKey<String>('palette-p1-slot-1'));
    final (:session, path: _, cel: _, ink: _, :undos) = await twoStrokesHeld(
      tester,
      ready: () async {
        await press('tool-color-button');
        await press('panel-tab-color-palette');
        await tester.ensureVisible(red);
        await tester.pumpAndSettle();
      },
    );
    int inHand() => tester
        .widget<EditorCanvasArea>(find.byType(EditorCanvasArea))
        .brushToolState
        .value
        .color;
    final before = inHand();

    final hand = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await hand.down(tester.getCenter(red), timeStamp: later);
    await frames(tester);
    expectDrawn(session, undos);
    expect(inHand(), before, reason: 'not before it is let up');
    await hand.up(timeStamp: later * 2);
    await frames(tester);

    expectDrawn(session, undos);
    expect(inHand(), 0xFFE53935);
    expect(before, isNot(0xFFE53935));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('🚨the stroke the pen is on goes on as the ones before it are '
      'drawn', (tester) async {
    final (:session, path: _, :cel, :ink, :undos) = await twoStrokesHeld(
      tester,
    );
    final at = visibleCanvasPoint(tester) + const Offset(-120, 0);
    final pen = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await pen.down(at, timeStamp: later);
    await pen.moveTo(at + const Offset(24, 0), timeStamp: later * 2);

    picture.comes();
    await theMoveLands(tester, session);
    await frames(tester);
    expect(
      session.historyManager.undoCount,
      undos + 2,
      reason: 'the two before it, and not the one the pen is on',
    );
    final drawn = inkOf(session, cel);
    expect(session.brushInputActive.value, isTrue);
    await pen.moveTo(at + const Offset(60, 0), timeStamp: later * 3);
    await tester.pump();
    await pen.up(timeStamp: later * 4);
    await tester.pumpAndSettle();

    expect(session.historyManager.undoCount, undos + 3);
    expect(drawn, isNot(same(ink)));
    expect(inkOf(session, cel), isNot(same(drawn)));
  });

  testWidgets('🚨a project the OS opens takes none of the strokes held', (
    tester,
  ) async {
    final (:session, :path, :cel, :ink, :undos) = await twoStrokesHeld(tester);
    final other = '${folder.path.replaceAll('\\', '/')}/other.anicel';
    File(path).copySync(other);

    unawaited(
      tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .onOpenProjects([
            (path: other, folderBookmark: null, placed: true),
          ]),
    );
    await frames(tester);

    expectDrawn(session, undos);
    expect(inkOf(session, cel), isNot(same(ink)));
    expect(
      await settleAsync(
        tester,
        () =>
            tester
                .widget<EditorWorkspace>(find.byType(EditorWorkspace))
                .session !=
            session,
      ),
      isTrue,
      reason: 'and the project opens',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🚨Ctrl+S with the pen still down writes the line it is on', (
    tester,
  ) async {
    final (:session, path: _, :cel, :ink) = await aSavedProject(tester);
    final undos = session.historyManager.undoCount;
    picture.awaited(() => session.selectFrameIndex(1));
    await tester.pump();
    final at = visibleCanvasPoint(tester) + const Offset(60, 0);
    final pen = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await pen.moveTo(at + const Offset(24, 6));
    expect(session.standsWithItsPicture.holdsPresses, isTrue, reason: 'premise');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    expect(
      await settleAsync(
        tester,
        () =>
            session.historyManager.undoCount == undos + 1 &&
            !session.projectFile.hasUnsavedChanges,
      ),
      isTrue,
      reason: 'landed, and saved with it',
    );
    expect(inkOf(session, cel), isNot(same(ink)));
    await pen.up();
    await tester.pump(const Duration(seconds: 1));
  });

  /// A stroke at 60, [undo] and a stroke at 90, all while a move to frame 1
  /// waits: what the picture finds once it comes.
  Future<void> undoneBetweenTwoStrokes(
    WidgetTester tester,
    Future<void> Function() undo, {
    PointerDeviceKind hand = PointerDeviceKind.mouse,
  }) async {
    final (:session, path: _, :cel, :ink) = await aSavedProject(tester);
    picture.awaited(() => session.selectFrameIndex(1));
    await tester.pump();
    final undos = session.historyManager.undoCount;
    await strokeAt(tester, 60, hand: hand);
    expect(session.historyManager.undoCount, undos, reason: 'premise: held');
    await undo();
    await strokeAt(tester, 90, hand: hand);
    await frames(tester);

    picture.comes();
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();

    expect(session.currentFrameIndex, 1);
    expect(session.historyManager.undoCount, undos + 1);
    expect(
      session.historyManager.redoCount,
      0,
      reason: 'the stroke after the undo is the one that stays',
    );
    expect(inkOf(session, cel), isNot(same(ink)));
  }

  /// [aSavedProject], an undo on its way to the edit of frame 1 (I-41), its
  /// picture away.
  Future<
    ({EditorSessionManager session, BrushFrameKey cel, BitmapSurface? ink})
  >
  anUndoWalks(WidgetTester tester) async {
    final (:session, path: _, :cel, :ink) = await aSavedProject(tester);
    picture.awaited(session.undo);
    await tester.pump();
    expect(session.standsWithItsPicture.waitsFor.value, 1, reason: 'premise');
    return (session: session, cel: cel, ink: ink);
  }

  testWidgets('🚨a stroke right behind an undo that walks to its edit goes on '
      'the frame it walks to', (tester) async {
    final (:session, :cel, :ink) = await anUndoWalks(tester);
    final left = celStoodOn(session);
    final leftInk = inkOf(session, left);
    final undos = session.historyManager.undoCount;
    await strokeAt(tester, 60);
    expect(session.historyManager.undoCount, undos, reason: 'premise: held');

    picture.comes();
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();

    expect(session.currentFrameIndex, 1);
    expect(session.historyManager.undoCount, undos + 1);
    expect(inkOf(session, cel), isNot(same(ink)));
    expect(inkOf(session, left), same(leftInk), reason: 'none where it left');
  });

  testWidgets('🚨a step right behind an undo that walks to its edit is taken '
      'from there', (tester) async {
    final (:session, cel: _, ink: _) = await anUndoWalks(tester);
    session.standsWithItsPicture.inTurn(
      () => session.selectFrameIndex(session.currentFrameIndex + 1),
      repeated: false,
    );

    picture.comes();
    await theMoveLands(tester, session);
    await frames(tester);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();

    expect(session.currentFrameIndex, 2);
  });

  Future<void> ctrlZ(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> twoFingerTap(WidgetTester tester) async {
    final at = visibleCanvasPoint(tester) + const Offset(-80, 40);
    final fingers = [
      for (final dx in [0.0, 60.0])
        await tester.startGesture(at + Offset(dx, 0)),
    ];
    await tester.pump();
    for (final finger in fingers) {
      await finger.up();
    }
    await tester.pump();
  }

  testWidgets('🚨a stroke, Ctrl+Z and a stroke again leave the second', (
    tester,
  ) => undoneBetweenTwoStrokes(tester, () => ctrlZ(tester)));

  testWidgets('🚨and the pen still down on the second as the undo\'s turn '
      'comes', (tester) async {
    final (:session, path: _, cel: _, ink: _) = await aSavedProject(tester);
    picture.awaited(() => session.selectFrameIndex(1));
    await tester.pump();
    final undos = session.historyManager.undoCount;
    await strokeAt(tester, 60);
    await ctrlZ(tester);
    final at = visibleCanvasPoint(tester) + const Offset(90, 0);
    final pen = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await pen.down(at, timeStamp: later);
    await pen.moveTo(at + const Offset(12, 6), timeStamp: later * 2);

    picture.comes();
    await theMoveLands(tester, session);
    await frames(tester);
    expect(session.historyManager.undoCount, undos);
    expect(session.historyManager.redoCount, 1, reason: 'undone, pen down');
    expect(session.brushInputActive.value, isTrue);
    await pen.moveTo(at + const Offset(24, 6), timeStamp: later * 3);
    await pen.up(timeStamp: later * 4);
    await tester.pumpAndSettle();

    expect(session.historyManager.undoCount, undos + 1);
    expect(session.historyManager.redoCount, 0);
  });

  testWidgets(
    '🚨and by the rail\'s button',
    (tester) => undoneBetweenTwoStrokes(tester, () async {
      await tester.tap(find.byKey(const ValueKey<String>('undo-button')));
      await tester.pump();
    }),
  );

  testWidgets('🚨a frame gone to on the ruler between two strokes takes the '
      'second alone', (tester) async {
    final (:session, path: _, :cel, :ink) = await aSavedProject(tester);
    final first = celStoodOn(session);
    final firstInk = inkOf(session, first);
    expect(first, isNot(cel), reason: 'premise: a cel a frame');
    picture.awaited(() => session.selectFrameIndex(1));
    await tester.pump();
    final undos = session.historyManager.undoCount;
    await strokeAt(tester, 60);
    final ruler = tester.getRect(
      find
          .byKey(const ValueKey<String>('timeline-frame-ruler-scrub-area'))
          .first,
    );
    await tester.tapAt(
      Offset(ruler.left + 3, ruler.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await strokeAt(tester, 90);
    await frames(tester);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();

    expect(session.currentFrameIndex, 0);
    expect(session.historyManager.undoCount, undos + 2);
    expect(inkOf(session, cel), isNot(same(ink)));
    expect(inkOf(session, first), isNot(same(firstInk)));
  });

  for (final draws in [false, true]) {
    testWidgets('🚨and by two fingers on a tablet, '
        '${draws ? 'which draw' : 'a pen drawing'}', (tester) async {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        touchDragOneFinger: draws
            ? CanvasTouchDragAction.draw
            : CanvasTouchDragAction.none,
      );
      addTearDown(() => AppInput.settings.value = const AppInputSettings());
      await undoneBetweenTwoStrokes(
        tester,
        () => twoFingerTap(tester),
        hand: draws ? PointerDeviceKind.touch : PointerDeviceKind.stylus,
      );
    });
  }

  testWidgets('a step back pressed after the strokes held takes the last of '
      'them back', (tester) async {
    final (:session, path: _, cel: _, ink: _, :undos) = await twoStrokesHeld(
      tester,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await frames(tester);
    expect(session.currentFrameIndex, 0, reason: 'a step waits its turn');

    picture.comes();
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();

    expect(session.currentFrameIndex, 1);
    expect(session.historyManager.undoCount, undos + 1);
    expect(session.historyManager.redoCount, 1);
  });
}

/// What is asked for a picture, going no further than its first wait — a
/// canvas that stands — till the picture [comes].
class _ThePicture {
  final List<void Function()> _held = [];
  bool _comes = false;

  /// Runs [ask], and holds whatever it awaits.
  void awaited(void Function() ask) => runZoned(
    ask,
    zoneSpecification: ZoneSpecification(
      scheduleMicrotask: (self, parent, zone, go) => _comes
          ? parent.scheduleMicrotask(zone, go)
          : _held.add(go),
    ),
  );

  void comes() {
    _comes = true;
    final held = List.of(_held);
    _held.clear();
    held.forEach(scheduleMicrotask);
  }
}
