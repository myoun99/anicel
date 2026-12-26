import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/app_save_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/input/hand_at_rest.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../helpers/project_scratch_folder.dart';
import '../helpers/settle_async.dart';

/// Card the-autosave-box-swallows-a-stroke (관제 2026-12-25): a project never
/// saved is drawn on when the autosave clock comes due, and the window that
/// asks for its first file came up between two strokes — the next one closed
/// it and was laid nowhere. -Q1 (유저 2026-12-26): 「캔버스 위의 알약으로
/// 알린다」 — no window comes up by itself: a pill on the canvas says so, up
/// once the hand rests, and every stroke is laid, before it and under it.
void main() {
  const pill = ValueKey<String>('never-saved-pill');
  const words = ValueKey<String>('never-saved-pill-words');
  const box = ValueKey<String>('unsaved-autosave-dialog');
  const later = ValueKey<String>('unsaved-autosave-later');

  tearDown(() => AppSave.settings.value = const AppSaveSettings());

  /// The app up on a project never saved, its clock at a minute.
  Future<EditorSessionManager> up(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    AppSave.settings.value = const AppSaveSettings(periodicSnapshotMinutes: 1);
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  /// A stroke laid down by [kind], [whileDown] run before its lift — a new
  /// step of [session]'s history, or it was laid nowhere.
  Future<void> stroke(
    WidgetTester tester,
    EditorSessionManager session, {
    PointerDeviceKind kind = PointerDeviceKind.stylus,
    Future<void> Function()? whileDown,
  }) async {
    final before = session.historyManager.undoCount;
    final press = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: kind,
    );
    await tester.pump(const Duration(milliseconds: 16));
    for (var step = 0; step < 4; step += 1) {
      await press.moveBy(const Offset(12, 8));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await whileDown?.call();
    await press.up();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      session.historyManager.undoCount,
      before + 1,
      reason: 'the stroke is laid',
    );
  }

  for (final kind in [PointerDeviceKind.stylus, PointerDeviceKind.mouse]) {
    testWidgets('🎯${kind.name}: a clock due under a stroke takes none of the '
        'strokes after it, nor does the pill it puts up', (
      tester,
    ) async {
      final session = await up(tester);
      await stroke(
        tester,
        session,
        kind: kind,
        whileDown: () => tester.pump(const Duration(minutes: 1)),
      );
      // ⛔Mutation: the pill up as the tick comes due → under the hand that
      // is on its way.
      for (var next = 0; next < 6; next += 1) {
        expect(find.byKey(pill), findsNothing);
        await stroke(tester, session, kind: kind);
        await tester.pump(const Duration(milliseconds: 700));
      }

      await tester.pump(HandAtRest.rest);
      await tester.pumpAndSettle();
      expect(find.byKey(pill), findsOneWidget);
      await stroke(tester, session, kind: kind);
      await tester.pumpAndSettle();
      expect(find.byKey(box), findsNothing, reason: 'none comes by itself');
      expect(find.byKey(pill), findsOneWidget);
    });
  }

  /// The pill up over a project never saved.
  Future<EditorSessionManager> asked(WidgetTester tester) async {
    final session = await up(tester);
    session.projectFile.markDirty();
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsOneWidget);
    return session;
  }

  testWidgets('pressed, the window asks for the first file; closed unanswered '
      'the pill stands, and 「나중에」 ends it for good', (tester) async {
    await asked(tester);
    await tester.tap(find.byKey(words));
    await tester.pumpAndSettle();
    expect(find.byKey(box), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(box), findsNothing);
    expect(find.byKey(pill), findsOneWidget);

    await tester.tap(find.byKey(words));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(later));
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsNothing);
    await tester.pump(const Duration(minutes: 3));
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsNothing, reason: 'asked once a project');
  });

  testWidgets('the window\'s 「다른 이름으로 저장」 is Save As', (tester) async {
    final session = await asked(tester);
    var picked = 0;
    FolderPicker.debugOperatingSystem = 'windows';
    addTearDown(() => FolderPicker.debugOperatingSystem = null);
    FolderPicker.debugSaveDestinationPicker = ({
      required suggestedName,
      initialDirectory,
    }) async {
      picked += 1;
      return const FolderGrant.cancelled();
    };
    addTearDown(() => FolderPicker.debugSaveDestinationPicker = null);
    await tester.tap(find.byKey(words));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('unsaved-autosave-save')),
    );
    await tester.pumpAndSettle();
    expect(picked, 1);
    expect(session.projectFile.placeToSave, isNull);
    expect(find.byKey(pill), findsOneWidget, reason: 'saved nowhere yet');
  });

  for (final (how, end) in [
    ('saved', (EditorSessionManager session) {
      session.projectFile.bindToSavedFile(
        'C:/work.anicel',
        mediaInFile: const {},
        fontsInFile: const {},
        cleanAsOf: session.projectFile.editCount,
      );
    }),
    ('opened from a file', (EditorSessionManager session) {
      session.projectFile.bindToOpenedFile(
        'C:/work.anicel',
        mediaInFile: const {},
        fontsInFile: const {},
        unsaved: false,
      );
    }),
    ('the autosave turned off', (EditorSessionManager session) {
      AppSave.settings.value = const AppSaveSettings();
    }),
  ]) {
    testWidgets('$how, the pill goes', (tester) async {
      end(await asked(tester));
      await tester.pumpAndSettle();
      expect(find.byKey(pill), findsNothing);
    });
  }

  testWidgets('a pen in the air over the canvas is no rest', (tester) async {
    (await up(tester)).projectFile.markDirty();
    await tester.pump(const Duration(minutes: 1));
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: visibleCanvasPoint(tester));
    for (var step = 0; step < 6; step += 1) {
      await pen.moveBy(const Offset(4, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(pill), findsNothing);
    }
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsOneWidget);
    await pen.removePointer();
  });

  /// A tick due on work of a project never saved, the hand not at rest yet.
  Future<EditorSessionManager> due(WidgetTester tester) async {
    final session = await up(tester);
    session.projectFile.markDirty();
    await tester.pump(const Duration(minutes: 1));
    return session;
  }

  testWidgets('a pen held down where it stands is no rest, and neither is a '
      'key', (tester) async {
    await due(tester);
    final press = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump(HandAtRest.rest * 3);
    expect(find.byKey(pill), findsNothing);
    await press.up();

    for (var step = 0; step < 6; step += 1) {
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      expect(find.byKey(pill), findsNothing);
    }
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsOneWidget);
  });

  // A timer of its own left behind is the framework's to report.
  testWidgets('the window closed before the hand rests, nothing waits on', (
    tester,
  ) async {
    await due(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('saved before the hand rests, it is asked nothing', (
    tester,
  ) async {
    (await due(tester)).projectFile.bindToOpenedFile(
      'C:/work.anicel',
      mediaInFile: const {},
      fontsInFile: const {},
      unsaved: true,
    );
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsNothing);
  });

  testWidgets('behind another tab, it says so on its own canvas alone: once '
      'it is shown', (tester) async {
    final session = await due(tester);
    final projects = tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip))
        .projects;
    projects.open(createDefaultProject());
    await tester.pumpAndSettle();
    expect(projects.active, isNot(same(session)), reason: '⛔premise');
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsNothing);

    await projects.activate(session);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsOneWidget);
  });

  testWidgets('🚨what the clock could not save is told once the hand rests '
      'too', (tester) async {
    final folder = Directory.systemTemp.createTempSync('anicel-told-at-rest');
    deleteAfterSessionEnds(folder);
    final session = await up(tester);
    // A folder of that name: no save lands there.
    final refusing = '${folder.path.replaceAll('\\', '/')}/held.anicel';
    Directory(refusing).createSync();
    session.projectFile
      ..bindToOpenedFile(
        refusing,
        mediaInFile: const {},
        fontsInFile: const {},
        unsaved: false,
      )
      ..markDirty();
    final notice = find.byKey(const ValueKey<String>('save-failure-notice'));
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: visibleCanvasPoint(tester));

    await tester.pump(const Duration(minutes: 1));
    expect(
      session.projectFile.autosaveShouldStandDown,
      isTrue,
      reason: '⛔premise: the clock saves',
    );
    expect(
      await settleAsync(
        tester,
        () => session.projectFile.failedCopy != null,
        step: const Duration(milliseconds: 50),
        everyFrame: () => pen.moveBy(const Offset(1, 0)),
      ),
      isTrue,
      reason: '⛔premise: the save failed, and its copy is kept',
    );
    // Real time still to come: the telling follows the copy by a turn of
    // its own. ⛔Mutation: told at once → it is up under the moving pen.
    await lendBothClocks(
      tester,
      rounds: 80,
      step: const Duration(milliseconds: 50),
      everyFrame: () async {
        await pen.moveBy(const Offset(1, 0));
        expect(notice, findsNothing);
      },
    );

    expect(
      await settleAsync(
        tester,
        () => notice.evaluate().isNotEmpty,
        step: const Duration(milliseconds: 50),
      ),
      isTrue,
      reason: 'the hand at rest, it is told',
    );
    await pen.removePointer();
  });

  testWidgets('nothing to save, nothing is asked', (tester) async {
    await up(tester);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(HandAtRest.rest);
    await tester.pumpAndSettle();
    expect(find.byKey(pill), findsNothing);
  });
}
