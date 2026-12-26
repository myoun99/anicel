import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/recent_projects.dart';
import 'package:anicel/src/services/persistence/recent_projects_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// The one question both doors ask before a session is torn down:
/// **will the work survive it?**
///
/// The window's close button had this gate; Open and the Recents rows —
/// which close the current project just as surely — did not, so one tap
/// on a recent row silently discarded every live edit. (After F-1 the
/// loss window is the whole autosave interval.) The gate is one shared
/// function now, with the exit tests' own `system-exit-*` keys, so the
/// matrix cell cannot re-open by one door forgetting.
///
/// ↩️I-7 (a project per tab, 유저 2026-09-26): opening no longer closes
/// anything, so the open doors lost the question and a tab's ✕ took it —
/// the two open tests at the end pin that the open door asks NOTHING now.
///
/// 🚨And the question is no longer 「are there unsaved edits」: a saved
/// cel is a ref into the `.anicel`, so a session with nothing unsaved
/// still has drawings that only exist while it holds that file open.
/// The vanished-file tests are that half.
void main() {
  opensTheEnginesScreens();
  late Directory folder;
  /// ONE mouse per test (see `editor_top_strip_test`): a second
  /// `addPointer` for the same device trips `MouseTracker`'s assertion.
  TestGesture? hoverMouse;

  /// F-146: the recents moved INSIDE a 「최근 프로젝트」 row, and the flyout's
  /// second level opens on hover.
  Future<void> hoverRecents(WidgetTester tester) async {
    final row = find.byKey(const ValueKey<String>('menu-recent-projects'));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    if (hoverMouse == null) {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      hoverMouse = mouse;
      addTearDown(() async {
        await mouse.removePointer();
        hoverMouse = null;
      });
    }
    await hoverMouse!.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    await hoverMouse!.moveTo(tester.getCenter(row));
    await tester.pumpAndSettle();
  }


  setUp(() {
    folder = Directory.systemTemp.createTempSync('qa_unsaved_gate_');
  });
  tearDown(() => deleteTempQuietly(folder));

  Future<
    ({
      EditorSessionManager session,
      Future<bool> Function() ask,
    })
  >
  mounted(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    return (
      session: session,
      ask: () => ensureUnsavedWorkSettled(context, session),
    );
  }

  testWidgets('a clean session passes with no question', (tester) async {
    final fixture = await mounted(tester);
    final settled = fixture.ask();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsNothing,
    );
    expect(await settled, isTrue);
  });

  final cancels = <String, Future<void> Function(WidgetTester tester)>{
    'tapped': (tester) =>
        tester.tap(find.byKey(const ValueKey<String>('system-exit-cancel'))),
    'by Esc': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
  };
  for (final MapEntry(key: how, value: cancel) in cancels.entries) {
    testWidgets('a dirty session asks, and Cancel, $how, calls the whole '
        'thing off', (tester) async {
      final fixture = await mounted(tester);
      fixture.session.cutVerbs.createCut();
      expect(fixture.session.projectFile.hasUnsavedChanges, isTrue);

      final settled = fixture.ask();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('system-exit-dialog')),
        findsOneWidget,
      );

      await cancel(tester);
      await tester.pumpAndSettle();
      expect(await settled, isFalse);
      expect(
        fixture.session.projectFile.hasUnsavedChanges,
        isTrue,
        reason: 'cancelling protects, it does not discard',
      );
    });
  }

  testWidgets('discarding proceeds, and the session stands the autosave '
      'tick down on the way out', (tester) async {
    // 「저장 안 하고 닫기 = 버리기」 is the OFF position of the autosave
    // switch now, but the moment the user answers Close it has to hold: the
    // tear-down that follows delivers the same lifecycle callbacks any
    // close does, and a tick coming due in there would save the very work
    // just discarded.
    //
    // 🪦It asserted a deleted SIDECAR here. The retirement was the whole
    // body of this door's discard until 2026-09-08; the stand-down was
    // always the half that mattered, and it is all that is left.
    final fixture = await mounted(tester);
    final path = '${folder.path.replaceAll(r'\', '/')}/gate.anicel';
    await tester.runAsync(
      () => fixture.session.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson),
    );
    fixture.session.cutVerbs.createCut();
    expect(fixture.session.projectFile.autosaveShouldStandDown, isFalse);

    final settled = fixture.ask();
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('system-exit-dont-save')),
    );
    await tester.pumpAndSettle();

    expect(await settled, isTrue);
    expect(
      fixture.session.projectFile.autosaveShouldStandDown,
      isTrue,
      reason: 'the exit lifecycle is still to come, and it must not save '
          'what the user just threw away',
    );
  });

  /// Drives [ask] through a REAL save: [press] answers the gate window, and
  /// both clocks are lent until the whole thing settles — the save crosses
  /// into an isolate and the progress window spins, so neither the fake
  /// clock nor pumpAndSettle can finish it ([settleBehindTheWaitWindow]).
  /// ↩️It tapped inside `runAsync` until 10-20, where the window's linger
  /// is 900ms of real time.
  Future<bool> settleThroughRealSave(
    WidgetTester tester,
    Future<bool> Function() ask,
    Future<void> Function() press,
  ) async {
    late bool settled;
    var done = false;
    unawaited(
      ask().then((value) {
        settled = value;
        done = true;
      }),
    );
    await tester.pumpAndSettle();
    await press();
    await settleBehindTheWaitWindow(tester, () => done);
    await tester.pump();
    expect(done, isTrue, reason: 'the gate never came back');
    return settled;
  }

  Future<void> tapSave(WidgetTester tester) =>
      tester.tap(find.byKey(const ValueKey<String>('system-exit-save')));

  final saves = <String, Future<void> Function(WidgetTester tester)>{
    'tapped': tapSave,
    // 🗣️F-479-Q2 (유저 2026-10-27): 「닫기 창은 「저장」을 강조 버튼으로 —
    // Enter = 저장하고 닫기」 — the window opens on it.
    'by Enter': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.enter),
  };
  for (final MapEntry(key: how, value: save) in saves.entries) {
    testWidgets('Save inside the gate, $how, writes the file and lets the '
        'tear-down proceed', (tester) async {
      // The drive-through the presence tests never took: the gate's bool is
      // what the close reads, and a gate that answered true without the
      // bytes landing would quit past an unsaved project.
      final fixture = await mounted(tester);
      final path = '${folder.path.replaceAll('\\', '/')}/gate-save.anicel';
      await tester.runAsync(() => fixture.session.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson));
      final savedLength = File(path).lengthSync();
      fixture.session.cutVerbs.createCut();
      expect(fixture.session.projectFile.hasUnsavedChanges, isTrue);

      final settled = await settleThroughRealSave(
        tester,
        fixture.ask,
        () => save(tester),
      );

      expect(settled, isTrue);
      expect(fixture.session.projectFile.hasUnsavedChanges, isFalse);
      expect(
        File(path).lengthSync(),
        greaterThan(savedLength),
        reason: 'the new cut is really in the file, not just flagged saved',
      );
      fixture.session.dispose();
      await tester.pump();
    });
  }

  testWidgets('🚨 a save that FAILS inside the gate calls the close off', (
    tester,
  ) async {
    // The regression the funnel exists to prevent, asserted AT the gate:
    // "save and quit" on a failing disk must neither quit nor lie.
    final fixture = await mounted(tester);
    final path = '${folder.path.replaceAll('\\', '/')}/gate-fail.anicel';
    await tester.runAsync(() async {
      await fixture.session.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
      // The project path turns into a DIRECTORY: every later write —
      // incremental append and the full rewrite's rename alike — refuses.
      // The session holds the file it saved; only a descriptor that died
      // with it would let the path change under us like this.
      OpenProjectFile.instance.releaseAll();
      File(path).deleteSync();
      Directory(path).createSync();
    });
    fixture.session.cutVerbs.createCut();

    final settled = await settleThroughRealSave(
      tester,
      fixture.ask,
      () => tapSave(tester),
    );

    expect(settled, isFalse, reason: 'nothing landed, so nothing may close');
    expect(
      fixture.session.projectFile.hasUnsavedChanges,
      isTrue,
      reason: 'the work is not in a file, so the close must be called off',
    );
    fixture.session.dispose();
    await tester.pump();
  });

  // 🗣️F-752 (유저 2026-12-26) took 「다른 이름으로 저장」 out of the window:
  // 저장 is what asks a project with no place where it is to go.
  testWidgets('Save of a project with no place asks where, and a picker '
      'cancelled calls the close off', (tester) async {
    FolderPicker.debugOperatingSystem = 'windows';
    var asked = 0;
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async {
          asked += 1;
          return const FolderGrant.cancelled();
        };
    addTearDown(() {
      FolderPicker.debugOperatingSystem = null;
      FolderPicker.debugSaveDestinationPicker = null;
    });
    final fixture = await mounted(tester);
    fixture.session.cutVerbs.createCut();

    final settled = fixture.ask();
    await tester.pumpAndSettle();
    await tapSave(tester);
    await tester.pumpAndSettle();

    expect(asked, 1);
    expect(await settled, isFalse);
    expect(fixture.session.projectFile.hasUnsavedChanges, isTrue);
  });

  testWidgets('🚨 a CLEAN session whose FILE has vanished is caught too — '
      'closing is when those pixels really go', (tester) async {
    // The gate used to ask only「are there unsaved edits」, and a saved
    // project answers no. But a clean cel keeps only {path, offset,
    // length} — the .anicel IS the cold tier — so this session has
    // drawings that exist nowhere else in the process. It kept working
    // after the file went because the session holds it open; on POSIX
    // that handle is also the ONLY thing keeping the unlinked bytes
    // alive, and closing the app is what finally drops it.
    final fixture = await mounted(tester);
    final path = '${folder.path.replaceAll('\\', '/')}/vanishing.anicel';
    await tester.runAsync(
      () => fixture.session.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson),
    );
    expect(
      fixture.session.projectFile.hasUnsavedChanges,
      isFalse,
      reason: 'the point of this test is a session with NOTHING unsaved',
    );

    // What a POSIX delete leaves: the name gone, the session's descriptor
    // still reading the bytes. Windows refuses to delete a file the session
    // holds, so the test moves it and hands the session that descriptor.
    OpenProjectFile.instance.releaseAll();
    File(path).renameSync('$path.moved');
    OpenProjectFile.instance.debugHoldAs('$path.moved', path);
    expect(fixture.session.projectFile.hasVanished(), isTrue);

    final settled = fixture.ask();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsOneWidget,
      reason: 'letting this one out in silence is the loss itself',
    );
    expect(
      find.text(AppText.strings.closeProjectVanishedBody),
      findsOneWidget,
      reason: '「your changes are not saved」 is false here — there are '
          'none — and it names a loss the buttons could undo',
    );

    await tester.tap(find.byKey(const ValueKey<String>('system-exit-cancel')));
    await tester.pumpAndSettle();
    expect(await settled, isFalse);
  });

  testWidgets('Save of a vanished file writes it back where it was, and the '
      'tear-down goes on', (tester) async {
    final fixture = await mounted(tester);
    final path = '${folder.path.replaceAll(r'\', '/')}/written-back.anicel';
    await tester.runAsync(
      () => fixture.session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      ),
    );
    OpenProjectFile.instance.releaseAll();
    File(path).renameSync('$path.moved');
    OpenProjectFile.instance.debugHoldAs('$path.moved', path);
    expect(fixture.session.projectFile.hasUnsavedChanges, isFalse);

    final settled = await settleThroughRealSave(
      tester,
      fixture.ask,
      () => tapSave(tester),
    );

    expect(settled, isTrue);
    expect(File(path).existsSync(), isTrue);
    fixture.session.dispose();
    await tester.pump();
  });

  testWidgets('🚨 a save of a vanished file that FAILS calls the close off, '
      'though no edit is unsaved', (tester) async {
    // 「Nothing unsaved」 was the gate's whole answer after a save, and a
    // clean session's says so whether the save landed or not.
    final fixture = await mounted(tester);
    final path = '${folder.path.replaceAll(r'\', '/')}/gone-fail.anicel';
    await tester.runAsync(() async {
      await fixture.session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      );
      OpenProjectFile.instance.releaseAll();
      File(path).deleteSync();
      Directory(path).createSync();
    });
    expect(fixture.session.projectFile.hasUnsavedChanges, isFalse);
    expect(fixture.session.projectFile.hasVanished(), isTrue);

    final settled = await settleThroughRealSave(
      tester,
      fixture.ask,
      () => tapSave(tester),
    );

    expect(settled, isFalse);
    fixture.session.dispose();
    await tester.pump();
  });

  testWidgets('an ordinary dirty session still gets the unsaved-changes '
      'wording, not the vanished one', (tester) async {
    // The other half of the pick: a message chooser that always answered
    // "vanished" would pass the test above and tell every closing user
    // their file is gone.
    final fixture = await mounted(tester);
    final path = '${folder.path.replaceAll('\\', '/')}/present.anicel';
    await tester.runAsync(
      () => fixture.session.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson),
    );
    fixture.session.cutVerbs.createCut();

    final settled = fixture.ask();
    await tester.pumpAndSettle();
    expect(find.text(AppText.strings.closeProjectBody), findsOneWidget);
    expect(find.text(AppText.strings.closeProjectVanishedBody), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('system-exit-cancel')));
    await tester.pumpAndSettle();
    expect(await settled, isFalse);
  });

  /// A `.anicel` on disk at [name], its project named [projectName], and in
  /// the recents list — what the two open tests below tap.
  String seedRecentProject(String name, String projectName) {
    final path = '${folder.path.replaceAll(r'\', '/')}/$name';
    File(path).writeAsBytesSync(
      buildAnicelArchiveBytes(
        project: createDefaultProject().copyWith(name: projectName),
        cels: const [],
      ),
    );
    final seeded = const RecentProjects().withOpened(RecentProject(path: path));
    AppRecent.projects.value = seeded;
    unawaited(RecentProjectsStore().save(seeded));
    addTearDown(() {
      AppRecent.projects.value = const RecentProjects();
      unawaited(RecentProjectsStore().save(const RecentProjects()));
    });
    return path;
  }

  /// Taps [path]'s recents row, then lends the real loop until the project
  /// on screen is bound to [path] and the open's window is gone.
  Future<void> openFromRecents(WidgetTester tester, String path) async {
    final button = find.byKey(
      const ValueKey<String>('top-strip-project-button'),
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    await hoverRecents(tester);
    await tester.tap(find.byKey(ValueKey<String>('menu-recent-$path')));
    // Frames, not a settle: the open stands behind the wait window from
    // its first frame (2026-09-13), and a turning spinner never settles.
    await tester.pump();
    await tester.pump();
    // The open hops to a background isolate, which the fake clock never
    // advances — lend the real loop until the tab on screen holds it. And
    // the fake clock too: a new tab comes up once the window's linger is
    // over. ↩️It lent the real loop alone, so the tab never came, and every
    // open here ran the whole patience out — sixty seconds a test (10-19).
    // ↩️It walked the linger 50ms a frame until 10-20: 25 rounds an open,
    // 8 with the linger passed in one step.
    await settleBehindTheWaitWindow(
      tester,
      () =>
          tester
              .widget<EditorWorkspace>(find.byType(EditorWorkspace))
              .session
              .projectFile
              .path ==
          path,
      reason: 'the tab on screen holds the file',
    );
    // A window still up would swallow the next tap.
    await pumpPastTheWaitWindow(tester);
    await tester.pumpAndSettle();
  }

  OpenProjects openProjects(WidgetTester tester) =>
      tester.widget<EditorTopStrip>(find.byType(EditorTopStrip)).projects;

  // 🪦「the OPEN door is wired to the gate」 stood here: opening REPLACED the
  // project on screen, so a recents tap on a dirty session had to ask first
  // or discard it in silence. 유저 2026-09-26 (I-7): 「프로젝트 열기로 열면
  // 지금 프로젝트가 교체되는데 새로 여는걸로」 — opening closes nothing now,
  // and the question moved to the one door that does: a tab's ✕.
  testWidgets('opening from the recents on a DIRTY project asks nothing: '
      'the file opens in a tab of its own, and the dirty one stays open '
      'behind it, still dirty', (tester) async {
    final path = seedRecentProject('Elsewhere.anicel', 'Elsewhere');
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pump();
    // Any command dirties the session; the new-frame button is the
    // cheapest one on the toolbar (the exit-gate test's idiom).
    final newFrame = find.byKey(const ValueKey<String>('new-frame-button'));
    await tester.ensureVisible(newFrame);
    await tester.pumpAndSettle();
    await tester.tap(newFrame);
    await tester.pumpAndSettle();
    final dirty = openProjects(tester).active;
    expect(dirty.projectFile.hasUnsavedChanges, isTrue, reason: 'CONTROL');

    await openFromRecents(tester, path);

    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsNothing,
      reason: 'opening closes nothing, so it has nothing to ask',
    );
    final projects = openProjects(tester);
    expect(projects.sessions, hasLength(2));
    expect(identical(projects.sessions.first, dirty), isTrue);
    expect(projects.active.projectFile.path, path);
    expect(
      dirty.projectFile.hasUnsavedChanges,
      isTrue,
      reason: 'the project behind the new tab keeps its unsaved work',
    );
  });

  // 🪦「REOPENING the project you are ALREADY editing asks too」 stood here:
  // the reload discarded the live edits, so it had to ask. A file already
  // open is SHOWN now — nothing is reloaded, so nothing is lost or asked.
  testWidgets('reopening a project that is already open shows its tab — no '
      'second tab, no reload, its live edits stay', (tester) async {
    final path = seedRecentProject('Cut 12.anicel', 'Opened From Disk');
    // A desktop window, so the two tabs stand in the strip rather than in
    // its overflow list.
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    await openFromRecents(tester, path);
    final opened = openProjects(tester).active;
    expect(opened.projectFile.path, path, reason: 'CONTROL: the first open');
    opened.cutVerbs.createCut();
    expect(opened.projectFile.hasUnsavedChanges, isTrue);

    // Another tab in front, then the same file again.
    await tester.tap(find.byKey(const ValueKey<String>('project-tab-0')));
    await tester.pumpAndSettle();
    expect(identical(openProjects(tester).active, opened), isFalse);
    await openFromRecents(tester, path);

    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsNothing,
    );
    final projects = openProjects(tester);
    expect(projects.sessions, hasLength(2), reason: 'no second tab');
    expect(identical(projects.active, opened), isTrue, reason: 'its tab');
    expect(
      opened.projectFile.hasUnsavedChanges,
      isTrue,
      reason: 'nothing was reloaded over the live edits',
    );
  });
}
