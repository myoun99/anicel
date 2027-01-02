import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_builder.dart';
import 'package:anicel/src/ui/session/project_file_door.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';

/// Card an-envelopes-words-go-as-its-first-cut-goes (저장 2027-01-02): 겸용
/// cuts write on ONE envelope, kept under the first of them — and whichever
/// comes to be the first, each goes on showing what it showed
/// (`sheetsHandedOn`). In 1.0.1 the first deleted took the writing with it,
/// and one moved ahead of it left every envelope blank.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const paper = CanvasSize(width: 512, height: 512);

  List<Cut> cutsOf(EditorSessionManager s) => [
    for (final track in s.repository.requireProject().tracksOfEveryTimeline)
      ...track.cuts,
  ];

  CutId paperOf(EditorSessionManager s, CutId cut) =>
      cutEnvelopeInkOwner(s.repository.requireProject(), cut);

  /// Writes [words], a number, in [box] of [cut]'s envelope.
  void write(EditorSessionManager s, CutId cut, String box, int words) =>
      s.renderCaches.envelopeInkStore.storeBakedSurface(
        envelopeInkBoxKey(paperOf(s, cut), box),
        aCelOfManyColours(paper, words),
      );

  int? wordsAt(EditorSessionManager s, CutId kept, String box) {
    final surface = s.renderCaches.envelopeInkStore.bakedSurfaceOrNull(
      envelopeInkBoxKey(kept, box),
    );
    final red = surface?.tiles.values.firstOrNull?.pixels.first;
    return red == null ? null : red ~/ 20;
  }

  /// What each cut's envelope shows, box by box.
  Map<CutId, String> shown(EditorSessionManager s) => {
    for (final cut in cutsOf(s))
      cut.id: [
        for (final box in const ['memo', 'title'])
          '${wordsAt(s, paperOf(s, cut.id), box)}',
      ].join(' '),
  };

  /// The cuts some envelope's writing is kept under that no cut reads it at.
  Iterable<CutId> leftUnder(EditorSessionManager s) {
    final papers = {for (final cut in cutsOf(s)) paperOf(s, cut.id)};
    final store = s.renderCaches.envelopeInkStore;
    return [
      for (final cut in cutsOf(s))
        if (!papers.contains(cut.id) && store.celKeysOfCut(cut.id).isNotEmpty)
          cut.id,
    ];
  }

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  /// Three cuts on one envelope, 5 written in its memo.
  EditorSessionManager three() {
    final s = session();
    s.cutVerbs
      ..createLinkedCutFromActiveCut()
      ..createLinkedCutFromActiveCut();
    write(s, cutsOf(s).last.id, 'memo', 5);
    expect(shown(s).values, everyElement('5 null'), reason: '⛔전제: one');
    expect(shown(s), hasLength(3));
    return s;
  }

  Future<Map<CutId, String>> shownAgain(EditorSessionManager s) async {
    final folder = Directory.systemTemp.createTempSync('envelope');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path}/words.anicel';
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    final opened = await openedSession(path);
    addTearDown(opened.dispose);
    return shown(opened);
  }

  void moveToTheFront(EditorSessionManager s, CutId cut) {
    s.selectCut(cut);
    expect(s.cutMove.beginCutMoveDrag(cut), isTrue);
    s.cutMove
      ..updateCutMoveDrag(-1000)
      ..endCutMoveDrag();
    expect(s.activeTrack.cuts.first.id, cut, reason: '⛔전제: it is the first');
  }

  final deeds = <String, void Function(EditorSessionManager s)>{
    'the first deleted': (s) => s
      ..selectCut(cutsOf(s).first.id)
      ..cutVerbs.deleteActiveCut(),
    'the first two deleted': (s) => s.cutCommandCoordinator.deleteCuts(
      cutIds: [for (final cut in cutsOf(s).take(2)) cut.id],
    ),
    'the last put before the first': (s) => moveToTheFront(s, cutsOf(s).last.id),
    'the first unlinked': (s) => s.cutVerbs.unlinkCuts([cutsOf(s).first.id]),
    'the last unlinked': (s) => s.cutVerbs.unlinkCuts([cutsOf(s).last.id]),
    'the last put first, and the one then last, under one line': (s) {
      final ids = [for (final cut in cutsOf(s)) cut.id];
      final line = s.historyManager.gestures.open('Two moves');
      line.write(() => moveToTheFront(s, ids[2]));
      line.write(() => moveToTheFront(s, ids[1]));
      line.close();
      expect([for (final cut in cutsOf(s)) cut.id], [ids[1], ids[2], ids[0]]);
    },
    'the timeline copied': (s) => s.timelineVerbs.duplicateTimeline(
      s.timelineVerbs.currentTimelineId,
      'copy',
    ),
    'a linked one put down': (s) {
      s.cutClipboard
        ..copy()
        ..pasteLinked();
    },
    'a linked one put before the first': (s) {
      s.selectCut(cutsOf(s).first.id);
      s.cutClipboard
        ..copy()
        ..pasteLinked();
      moveToTheFront(s, s.activeCutOrNull!.id);
    },
  };
  for (final MapEntry(key: deed, value: done) in deeds.entries) {
    test('🎯$deed, every envelope there is shows what it showed — undone, done '
        'again, saved and opened', () async {
      final s = three();
      final from = s.historyManager.undoCount;

      done(s);
      final after = shown(s);
      expect(after.values, everyElement('5 null'));
      expect(leftUnder(s), isEmpty, reason: 'kept once, where it is read');
      expect(await shownAgain(s), after);

      final steps = s.historyManager.undoCount - from;
      for (var i = 0; i < steps; i += 1) {
        s.historyManager.undo();
      }
      expect(shown(s), hasLength(3));
      expect(shown(s).values, everyElement('5 null'));
      expect(leftUnder(s), isEmpty);
      for (var i = 0; i < steps; i += 1) {
        s.historyManager.redo();
      }
      expect(shown(s), after);
    });
  }

  test('a cut let go writes on an envelope of its own from there', () {
    final s = three();
    final [first, second, third] = [for (final cut in cutsOf(s)) cut.id];

    s.cutVerbs.unlinkCuts([third]);
    write(s, third, 'memo', 7);

    expect(shown(s), {first: '5 null', second: '5 null', third: '7 null'});
  });

  for (final originIsFirst in [true, false]) {
    test('🎯two cuts made one envelope\'s: the origin\'s words, and the '
        'other\'s in a box it has none in — the origin '
        '${originIsFirst ? 'first' : 'last'}; undone, each has its own', () {
      final s = session();
      s.cutVerbs.createCut();
      final [first, last] = [for (final cut in cutsOf(s)) cut.id];
      final (origin, target) = originIsFirst ? (first, last) : (last, first);
      write(s, origin, 'memo', 5);
      write(s, target, 'memo', 6);
      write(s, target, 'title', 7);

      s.selectCut(origin);
      s.cutVerbs.convertActiveCutToLinked(target);
      expect(paperOf(s, last), first, reason: '⛔전제: one envelope');
      expect(shown(s), {origin: '5 7', target: '5 7'});
      expect(leftUnder(s), isEmpty);

      s.historyManager.undo();
      expect(shown(s), {origin: '5 null', target: '6 7'});
    });
  }

  test('🗣️I-150-Q4 「타임라인을 넘어 한 묶음」: a cut that stands in two '
      'timelines and is linked in one shows one envelope in both, whichever '
      'is open', () {
    final s = session();
    s.cutVerbs.createLinkedCutFromActiveCut();
    final [first, second] = [for (final cut in cutsOf(s)) cut.id];
    write(s, second, 'memo', 5);
    s.cutClipboard.copy();
    s.timelineVerbs.addTimeline();
    s.cutClipboard.pasteLinked();
    final there = s.activeCutOrNull!.id;
    expect(
      s.repository.requireProject().linkRegistry.syncOf(there)?.cuts,
      [second, there],
      reason: '⛔전제: one cut in both',
    );
    expect(shown(s)[there], '5 null');

    write(s, there, 'title', 6);
    s.timelineVerbs.openTimeline(s.timelineVerbs.timelines.first.id);
    expect(shown(s)[first], '5 6');
    expect(shown(s)[second], '5 6');
    expect(shown(s)[there], '5 6');
  });

  group('🗣️a file 1.0.1 saved with the writing under a cut that is not the '
      'first', () {
    /// Two linked cuts, [words] — by its box — left under the second.
    Future<EditorSessionManager> opened(
      Map<String, int> words, {
      void Function(EditorSessionManager s, CutId first)? andThen,
    }) async {
      final s = session();
      s.cutVerbs.createLinkedCutFromActiveCut();
      final [first, second] = [for (final cut in cutsOf(s)) cut.id];
      for (final MapEntry(key: box, value: said) in words.entries) {
        s.renderCaches.envelopeInkStore.storeBakedSurface(
          envelopeInkBoxKey(second, box),
          aCelOfManyColours(paper, said),
        );
      }
      andThen?.call(s, first);
      final folder = Directory.systemTemp.createTempSync('envelope');
      deleteAfterSessionEnds(folder);
      final path = '${folder.path}/words.anicel';
      await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
      final again = await openedSession(path);
      addTearDown(again.dispose);
      return again;
    }

    test('🎯opens with it on their envelope, and as not saved', () async {
      final s = await opened({'memo': 5});

      expect(shown(s).values, ['5 null', '5 null']);
      expect(s.projectFile.hasUnsavedChanges, isTrue);
      expect(leftUnder(s), isEmpty);
      expect(await shownAgain(s), shown(s));
    });

    test('not where that box is written in, or was erased', () async {
      final s = await opened(
        {'memo': 5, 'title': 6},
        andThen: (s, first) => s.renderCaches.envelopeInkStore
          ..storeBakedSurface(
            envelopeInkBoxKey(first, 'memo'),
            aCelOfManyColours(paper, 7),
          )
          ..storeBakedSurface(
            envelopeInkBoxKey(first, 'title'),
            aCelFilled(paper, const [0, 0, 0, 0]),
          ),
      );

      expect(shown(s).values.map((words) => words.split(' ').first), ['7', '7']);
      expect(
        s.renderCaches.envelopeInkStore.celHasRenderableContent(
          envelopeInkBoxKey(cutsOf(s).first.id, 'title'),
        ),
        isFalse,
      );
      expect(s.projectFile.hasUnsavedChanges, isFalse);
    });
  });
}
