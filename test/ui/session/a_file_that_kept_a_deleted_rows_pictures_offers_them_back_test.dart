import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/persistence/recent_projects.dart';
import 'package:anicel/src/services/persistence/recent_projects_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/project_open_door.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/pill_row_clipboard.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/wait_window.dart';

/// Files 1.0.1 saved (`test/fixtures/emptied_rows`): a row pasted as a link,
/// then the row it was copied from deleted — which left the pasted one
/// empty, its pictures under the deleted row's name in the file
/// (card a-file-that-kept-a-deleted-rows-pictures-offers-them-back).
void main() {
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-emptied-rows');
    deleteAfterSessionEnds(folder);
  });

  tearDown(() {
    AppRecent.projects.value = const RecentProjects();
    unawaited(RecentProjectsStore().save(const RecentProjects()));
  });

  /// A copy of the sample [name] to open and save over.
  String copyOf(String name) {
    final path = '${folder.path.replaceAll(r'\', '/')}/$name.anicel';
    File('test/fixtures/emptied_rows/$name.anicel').copySync(path);
    return path;
  }

  /// What each drawing row of every cut shows, by its name: the red of each
  /// of its cels, 0 for an empty one.
  Map<String, List<int>> redsOf(EditorSessionManager s) => {
    for (final cut in s.activeTrack.cuts)
      for (final Layer(:id, :name, :frames) in cut.layers)
        if (frames.isNotEmpty)
          '${cut.name}/$name': [
            for (final cel in frames)
              s.renderCaches.brushFrameStore
                      .bakedSurfaceOrNull(
                        s.brushFrameKeyForCut(
                          cut,
                          id,
                          PictureId.first(cel.id),
                        ),
                      )
                      ?.tiles
                      .values
                      .firstOrNull
                      ?.readPixels((_, view) => view[0]) ??
                  0,
          ],
  };

  Future<EditorSessionManager> opened(String path) async {
    final s = await openedSession(path);
    addTearDown(s.dispose);
    return s;
  }

  Future<void> saved(EditorSessionManager s, String path) =>
      s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);

  for (final (name, emptied, whole) in [
    (
      'one-row',
      {'1/B': [0, 0, 0]},
      {'1/B': [10, 15, 20]},
    ),
    (
      'with-a-rider',
      {'1/B': [0, 0, 0], '1/B+1': [0, 0, 0]},
      {'1/B': [10, 15, 20], '1/B+1': [25, 30, 35]},
    ),
    (
      'only-the-rider',
      {'1/B': [10, 15, 20], '1/B+1': [0, 0, 0]},
      {'1/B': [10, 15, 20], '1/B+1': [25, 30, 35]},
    ),
    (
      'in-linked-cuts',
      {'1/B': [0, 0], '2/B': [0, 0]},
      {'1/B': [10, 15], '2/B': [10, 15]},
    ),
    // One of its cels had nothing on it.
    (
      'one-cleared',
      {'1/B': [0, 0, 0]},
      {'1/B': [10, 0, 20]},
    ),
    // The first of linked cuts deleted: of the row riding the conte, the
    // panel the other was born with.
    (
      'cut-deleted',
      {'2/Conte': [10, 15, 0], '2/Conte+1': [20, 25, 0]},
      {'2/Conte': [10, 15, 0], '2/Conte+1': [20, 25, 100]},
    ),
    (
      'three-cuts-first-deleted',
      {
        '2/Conte': [10, 15, 0, 0],
        '2/Conte+1': [20, 25, 0],
        '3/Conte': [10, 15, 0, 0],
        '3/Conte+1': [20, 25, 0, 0],
      },
      {
        '2/Conte': [10, 15, 0, 0],
        '2/Conte+1': [20, 25, 100],
        '3/Conte': [10, 15, 0, 0],
        '3/Conte+1': [20, 25, 100, 150],
      },
    ),
    // …and of another panel, rubbed out since, nothing.
    (
      'cut-deleted-then-rubbed-out',
      {'2/Conte': [10, 15, 0], '2/Conte+1': [0, 25, 0]},
      {'2/Conte': [10, 15, 0], '2/Conte+1': [0, 25, 100]},
    ),
  ]) {
    test('🎯$name: put back, each picture is its cel\'s again — for good, '
        'and one undo takes it back', () async {
      final path = copyOf(name);
      final s = await opened(path);
      expect(redsOf(s), emptied, reason: '⛔전제: as 1.0.1 left it');
      expect(s.projectFile.hasUnsavedChanges, isFalse);

      s.projectDoor.emptiedRows.putBack();
      expect(redsOf(s), whole);
      expect(s.projectFile.hasUnsavedChanges, isTrue);
      s.undo();
      expect(redsOf(s), emptied);
      s.redo();
      expect(redsOf(s), whole);

      await saved(s, path);
      final again = await opened(path);
      expect(redsOf(again), whole);
      expect(again.projectDoor.emptiedRows.rows, isEmpty);
    });

    test('$name: opened as it is, nothing of them is left after the next '
        'save', () async {
      final path = copyOf(name);
      final s = await opened(path);

      s.projectDoor.emptiedRows.letGo();
      expect(redsOf(s), emptied);
      expect(s.projectFile.hasUnsavedChanges, isFalse);

      await saved(s, path);
      final again = await opened(path);
      expect(redsOf(again), emptied);
      expect(again.projectDoor.emptiedRows.rows, isEmpty);
    });
  }

  // ↩️The press told the session of itself, and the undo and the redo told
  // nobody: the canvas and the small pictures kept what they showed till the
  // playhead left the frame (검증/메인PC 2027-01-02).
  test('🎯put back, taken back and put back again: the canvas and every small '
      'picture hear of it each time', () async {
    final s = await opened(copyOf('three-cuts-first-deleted'));
    final pictures = StoryboardCutThumbnailStore(
      render: (_, _, _, _) => throw UnimplementedError(),
      originalSize: () => const Size(16, 9),
      links: () => s.renderCaches.links,
      invalidationHub: s.renderCaches.cacheInvalidationHub,
    );
    addTearDown(pictures.dispose);
    final heard = <CutId>{};
    s.renderCaches.cacheInvalidationHub.addBrushFrameListener(
      (told) => heard.add(told.frameKey.cutId),
    );
    List<Object> madeOf() => [
      for (final cut in s.activeTrack.cuts) pictures.thumbnails.madeOf(cut, 0),
    ];

    for (final (how, press) in [
      ('put back', s.projectDoor.emptiedRows.putBack),
      ('undone', s.undo),
      ('redone', s.redo),
    ]) {
      heard.clear();
      final before = madeOf();
      press();
      expect(heard, {for (final cut in s.activeTrack.cuts) cut.id}, reason: how);
      for (final (at, now) in madeOf().indexed) {
        expect(now, isNot(before[at]), reason: '$how: cut $at');
      }
    }
  });

  test('🎯each row is asked of once, by the drawings it is given back', () async {
    Future<List<(String, int)>> asked(String name) async => [
      for (final (:row, :pictures, track: _, cut: _)
          in (await opened(copyOf(name))).projectDoor.emptiedRows.rows)
        (row.name, pictures.length),
    ];

    expect(await asked('with-a-rider'), [('B', 3), ('B+1', 3)]);
    expect(await asked('in-linked-cuts'), [('B', 2)], reason: 'one row of two');
    expect(await asked('one-cleared'), [('B', 2)]);
    expect(await asked('cut-deleted-then-rubbed-out'), [('Conte+1', 1)]);
    expect(
      await asked('three-cuts-first-deleted'),
      [('Conte+1', 1), ('Conte+1', 1)],
      reason: 'each what it lists and the one before does not',
    );
  });

  for (final (name, why) in [
    ('the-copy', 'the row it was copied from holds its own'),
    ('no-link', 'a row deleted on purpose leaves none that was linked'),
    ('drawn-since', 'the row that was emptied has been drawn on'),
    (
      'cut-rubbed-out-then-deleted',
      'what was rubbed out was so in both cuts',
    ),
    (
      'cut-unlinked-then-deleted',
      'a cut let go of its links has its own of every picture',
    ),
  ]) {
    test('🎯$name: nothing to ask — $why', () async {
      final s = await opened(copyOf(name));

      expect(s.projectDoor.emptiedRows.rows, isEmpty);
    });
  }

  test('🎯nor of a file this build saved, whatever it looks like: a row '
      'unlinked and rubbed out, and the one it was a copy of deleted', () async {
    late LayerId original;
    final s = sessionOf((s) => original = drawingRow(s, const []));
    s.selectLayer(original);
    copyRowsWithThePill(s);
    pasteLinkedWithThePill(s);
    s.rowSelection.value = [LayerRowAddress(s.activeLayerId!)];
    s.layerVerbs.unlinkSelectedLayers();
    final copy = s.activeLayer!;
    final path = '${folder.path.replaceAll(r'\', '/')}/saved here.anicel';
    await saved(s, path);
    s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        copy.id,
        PictureId.first(copy.frames.single.id),
      ),
      aCelFilled(s.requireActiveCut.canvasSize, [0, 0, 0, 0]),
    );
    s.selectLayer(original);
    s.layerVerbs.deleteActiveLayer();
    await saved(s, path);

    final again = await opened(path);
    expect(redsOf(again)['1/${copy.name}'], [0], reason: '⛔전제');
    expect(again.projectDoor.emptiedRows.rows, isEmpty);
  });

  group('the window', () {
    final window = find.byKey(const ValueKey<String>('emptied-rows-dialog'));

    /// The sample [name] opened by the door a pick comes in by, up to the
    /// question.
    Future<OpenProjects> pickOpened(WidgetTester tester, String name) async {
      final path = copyOf(name);
      final projects = OpenProjects(
        first: createDefaultProject(),
        openSession: (project) => EditorSessionManager(initialProject: project),
        letGo: (session) => session.dispose(),
      );
      addTearDown(projects.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ProjectOpenDoor(projects).open(
                  context,
                  (path: path, folderBookmark: null, placed: false),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settleBehindTheWaitWindow(
        tester,
        () => projects.sessions.length == 2,
      );
      await tester.pump();
      return projects;
    }

    testWidgets('🎯asks which rows, and puts them back on its yes', (
      tester,
    ) async {
      final projects = await pickOpened(tester, 'one-row');
      expect(window, findsOneWidget);
      expect(
        find.descendant(
          of: window,
          matching: find.textContaining(
            AppText.strings.emptiedRow('B', 3).split('B').last,
          ),
        ),
        findsOneWidget,
        reason: 'the row and how many it gets back',
      );
      expect(
        find.descendant(
          of: window,
          matching: find.textContaining(AppText.strings.emptiedRowsLost),
        ),
        findsOneWidget,
        reason: 'what a save takes where they are left',
      );

      // Walking away is no answer: it would let the next save drop them.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);

      await tester.tap(find.text(AppText.strings.emptiedRowsPutBack));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      final s = projects.active;
      expect(s.projectDoor.emptiedRows.rows, isEmpty);
      expect(s.historyManager.canUndo, isTrue);
    });

    testWidgets('…and leaves them on its no', (tester) async {
      final projects = await pickOpened(tester, 'one-row');

      await tester.tap(find.text(AppText.strings.emptiedRowsOpenAsIs));
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      final s = projects.active;
      expect(s.projectDoor.emptiedRows.rows, isEmpty);
      expect(s.historyManager.canUndo, isFalse);
    });

    testWidgets('a file with none of it asks nothing', (tester) async {
      await pickOpened(tester, 'no-link');

      expect(window, findsNothing);
    });
  });
}
