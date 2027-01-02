import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/link_mirror.dart'
    show linkedCutSiblings;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart'
    show paint, redOf, standUpTheCanvasOn;
import '../../helpers/draw_on_current_frame.dart' show inkCel;

/// 🗣️F-720 (유저 2026-12-16): 「겸용컷을 다른 프로젝트에 붙여넣기시,
/// 겸용컷끼리 선택해서 붙여넣은건데도 겸용이 풀림. 서로 겸용될 대상
/// 존재하는채로 붙여넣으면 겸용인상태이도록. 없으면 무시」.
///
/// A block of cuts put down — a paste, here or in another project, a
/// duplicate — makes each copy a 겸용 of the copy of the cut before it in
/// the block that its source was a 겸용 of (`linksWithinBlock`); a 겸용
/// whose partner stays behind goes down a cut of its own.
void main() {
  // A drawn cel's picture is warmed in the quiet the binding keeps.
  TestWidgetsFlutterBinding.ensureInitialized();
  const v = TrackId('v');
  const size = CanvasSize(width: 32, height: 32);
  const named = FrameId('cut-10-named');

  Cut cut(String name, {List<Frame> frames = const []}) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: 4,
    canvasSize: size,
    layers: [
      Layer(
        id: LayerId('cut-$name-a'),
        name: 'A',
        frames: frames,
        timeline: {
          if (frames.isNotEmpty)
            0: TimelineExposure.drawing(frames.first.id, length: 4),
        },
      ),
    ],
  );

  /// Cut 10 showing a cel named 1, and cut 11.
  Project twoCuts() => Project(
    id: const ProjectId('linked-block'),
    name: 'Cuts',
    createdAt: DateTime.utc(2026, 12, 16),
    tracks: [
      Track(
        id: v,
        name: 'V',
        cuts: [
          cut('10', frames: [Frame(id: named, duration: 1, name: '1')]),
          cut('11'),
        ],
      ),
    ],
  );

  /// Cuts 10, its cel inked, 11 and a 겸용 of 10 made from the cut button.
  EditorSessionManager session({AppClipboard? board}) {
    final s = EditorSessionManager(
      initialProject: twoCuts(),
      appClipboard: board,
    );
    addTearDown(s.dispose);
    inkCel(
      s,
      s.brushFrameKeyForCut(
        s.cutById(const CutId('cut-10'))!,
        const LayerId('cut-10-a'),
        const PictureId.first(named),
      ),
      canvasSize: size,
      at: CanvasPoint(x: 8, y: 8),
      size: 4,
    );
    s.selectGlobalFrame(1);
    s.selectTrackRow(v);
    s.cutVerbs.createLinkedCutFromActiveCut(name: '10A');
    expect(
      linkedCutSiblings(s.repository.requireProject(), cutId: idOf(s, '10A')),
      [const CutId('cut-10')],
      reason: '⛔전제: 10A is a 겸용 of 10',
    );
    return s;
  }

  /// The band over every cut on V, in track order.
  List<CutId> bandOverAll(EditorSessionManager s) {
    s.selectTrackRow(v);
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 0,
      headGlobalFrame: globalStartOf(s, '11') + 1,
    );
    return s.storyboardRows.storyboardSelectedCutIds;
  }

  /// The siblings of the cut named [name], by name.
  Set<String> siblingsOf(EditorSessionManager s, String name) {
    final project = s.repository.requireProject();
    return {
      for (final id in linkedCutSiblings(project, cutId: idOf(s, name)))
        s.cutById(id)!.name,
    };
  }

  test('🚨pasted in another project, a 겸용 and its partner stay 겸용 of '
      'each other — and a cut no partner of either stays its own', () {
    final board = AppClipboard();
    final there = session(board: board);
    expect(bandOverAll(there), hasLength(3), reason: '⛔전제');
    StoryboardToolbarPanelContext(there).copyFrame();

    final here = EditorSessionManager(
      initialProject: twoCuts(),
      appClipboard: board,
    );
    addTearDown(here.dispose);
    here.selectGlobalFrame(5);
    here.selectTrackRow(v);
    StoryboardToolbarPanelContext(here).pasteIndependentFrame();

    expect(siblingsOf(here, '10A Copy'), {'10 Copy'});
    expect(siblingsOf(here, '10 Copy'), {'10A Copy'});
    expect(siblingsOf(here, '11 Copy'), isEmpty);
  });

  test('pasted in its own project, the copies are 겸용 of each other, not '
      'of the cuts they copy — ONE undo', () {
    final s = session();
    bandOverAll(s);
    final pill = StoryboardToolbarPanelContext(s);
    pill.copyFrame();
    final steps = s.historyManager.undoCount;
    pill.pasteIndependentFrame();

    expect(siblingsOf(s, '10A Copy'), {'10 Copy'});
    expect(siblingsOf(s, '10A'), {'10'});
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect(
      [for (final cut in s.repository.requireProject().tracks.single.cuts)
        cut.name],
      isNot(contains('10A Copy')),
    );
  });

  test('a 겸용 copied without its partner goes down a cut of its own', () {
    final s = session();
    s.trackFrameRangeSelection.value = null;
    s.selectGlobalFrame(globalStartOf(s, '10A') + 1);
    s.selectTrackRow(v);
    final pill = StoryboardToolbarPanelContext(s);
    pill.copyFrame();
    pill.pasteIndependentFrame();
    expect(siblingsOf(s, '10A Copy'), isEmpty);
  });

  // 🔬검증/메인PC 12-16: a 잘라내기 that took each cut on its own went
  // unseen — what it banks is read before the lift, as the copy's is.
  test('a 잘라내기 of the pair pasted back keeps them 겸용 of each other', () {
    final s = session();
    s.selectTrackRow(v);
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 0,
      headGlobalFrame: globalStartOf(s, '10A') + 1,
    );
    expect(s.storyboardRows.storyboardSelectedCutIds, hasLength(2));
    StoryboardToolbarPanelContext(s).cutRun();
    expect(
      [for (final cut in s.repository.requireProject().tracks.single.cuts)
        cut.name],
      ['11'],
      reason: '⛔전제: the pair lifted',
    );

    s.trackFrameRangeSelection.value = null;
    s.selectGlobalFrame(globalStartOf(s, '11') + 1);
    s.selectTrackRow(v);
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    expect(siblingsOf(s, '10A Copy'), {'10 Copy'});
  });

  test('a duplicate of the band keeps them 겸용 among themselves too', () {
    final s = session();
    bandOverAll(s);
    s.cutVerbs.duplicateActiveCut();
    expect(siblingsOf(s, '10A Copy'), {'10 Copy'});
    expect(siblingsOf(s, '11 Copy'), isEmpty);
  });

  /// Cuts 10 and 11, 겸용 of each other, of two rows called A with a cel 1
  /// each — and the two the other way round in 11. What 10 shows is red 10
  /// and 20, from the bottom up. Those of [linked] are one in the two cuts;
  /// one that is not shows red 30 in 11.
  EditorSessionManager crossedRows({
    Set<String> linked = const {'one', 'two'},
  }) {
    const rows = {
      '10': ['one', 'two'],
      '11': ['two', 'one'],
    };
    Layer row(String cut, String which) => Layer(
      id: LayerId('$cut-$which'),
      name: 'A',
      frames: [Frame(id: FrameId(which), duration: 1, name: '1')],
      timeline: {0: TimelineExposure.drawing(FrameId(which), length: 4)},
    );
    final s = EditorSessionManager(
      initialProject: twoCuts().copyWith(
        tracks: [
          Track(
            id: v,
            name: 'V',
            cuts: [
              for (final MapEntry(key: name, value: of) in rows.entries)
                cut(name).copyWith(layers: [for (final each in of) row(name, each)]),
            ],
          ),
        ],
        linkRegistry: LayerLinkRegistry(
          groups: [
            for (final which in linked)
              LayerLinkGroup(
                id: 'link-$which',
                members: [
                  for (final name in rows.keys)
                    LayerLinkMember(
                      trackId: v,
                      cutId: CutId('cut-$name'),
                      layerId: LayerId('$name-$which'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
    addTearDown(s.dispose);
    s.selectCut(const CutId('cut-10'));
    standUpTheCanvasOn(
      s,
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        const LayerId('10-one'),
        const PictureId.first(FrameId('one')),
      ),
    );
    paint(s, const LayerId('10-one'), const FrameId('one'), 10);
    paint(s, const LayerId('10-two'), const FrameId('two'), 20);
    if (!linked.contains('two')) {
      s.selectCut(const CutId('cut-11'));
      paint(s, const LayerId('11-two'), const FrameId('two'), 30);
      s.selectCut(const CutId('cut-10'));
    }
    return s;
  }

  /// The rows called A of the cut named [name], from the bottom up.
  List<Layer> rowsOfA(EditorSessionManager s, String name) => [
    for (final row in s.cutById(idOf(s, name))!.layers)
      if (row.name == 'A') row,
  ];

  /// What they show.
  List<int> redsOfA(EditorSessionManager s, String name) => [
    for (final row in rowsOfA(s, name))
      redOf(
        s,
        s.brushFrameKeyForCut(
          s.cutById(idOf(s, name))!,
          row.id,
          PictureId.first(row.timeline[0]!.frameId!),
        ),
      ),
  ];

  for (final (verb, putDown) in <(String, void Function(EditorSessionManager))>[
    ('pasted', (s) {
      StoryboardToolbarPanelContext(s)
        ..copyFrame()
        ..pasteIndependentFrame();
    }),
    ('duplicated', (s) => s.cutVerbs.duplicateActiveCut()),
  ]) {
    // ↩️The rows were paired anew by name and order: the one below with the
    // one below, which is the other's, and its picture took the place of the
    // namesake there (2027-01-02, 1.0.1 too).
    test('🎯two rows of one name that stand the other way round in the 겸용, '
        '$verb together: each is one with the one it was one with, and shows '
        'its own picture', () {
      final s = crossedRows();
      expect(redsOfA(s, '11'), [20, 10], reason: '⛔전제');
      bandOverAll(s);

      putDown(s);

      expect(redsOfA(s, '10 Copy'), [10, 20]);
      expect(redsOfA(s, '11 Copy'), [20, 10]);
      final links = s.repository.requireProject().linkRegistry;
      expect(
        [
          for (final row in rowsOfA(s, '10 Copy'))
            links.counterpartIn(
              cutId: idOf(s, '10 Copy'),
              layerId: row.id,
              targetCutId: idOf(s, '11 Copy'),
            ),
        ],
        [for (final row in rowsOfA(s, '11 Copy').reversed) row.id],
      );
    });

    test('🎯a row that is not one with the 겸용\'s namesake, $verb together: '
        'each copy shows its own', () {
      final s = crossedRows(linked: const {'one'});
      expect(redsOfA(s, '11'), [30, 10], reason: '⛔전제');
      bandOverAll(s);

      putDown(s);

      expect(siblingsOf(s, '11 Copy'), {'10 Copy'});
      expect(redsOfA(s, '10 Copy'), [10, 20]);
      expect(redsOfA(s, '11 Copy'), [30, 10]);
    });
  }

  for (final (verb, putDown) in <(String, void Function(EditorSessionManager))>[
    ('paste', (s) {
      final pill = StoryboardToolbarPanelContext(s)..copyFrame();
      pill.pasteIndependentFrame();
    }),
    ('duplicate', (s) => s.cutVerbs.duplicateActiveCut()),
  ]) {
    test('a $verb keeps no copy of a cel the 겸용 shows its partner\'s '
        'namesake of', () {
      final s = session();
      bandOverAll(s);
      putDown(s);

      final store = s.renderCaches.brushFrameStore;
      final made = s.cutById(idOf(s, '10A Copy'))!;
      final partner = s.cutById(idOf(s, '10 Copy'))!;
      expect(store.celKeysOfCut(partner.id), isNotEmpty, reason: '⛔전제');
      expect(
        store.celKeysOfCut(made.id),
        isEmpty,
        reason: 'its named cel is its partner\'s: its own copy was never '
            'stored',
      );
      final row = made.layers.singleWhere((one) => one.name == 'A');
      expect(
        store.bakedSurfaceOrNull(
          s.brushFrameKeyForCut(
            made,
            row.id,
            PictureId.first(
              row.frames.singleWhere((cel) => cel.name == '1').id,
            ),
          ),
        ),
        isNotNull,
        reason: 'it shows the partner\'s picture',
      );
    });
  }
}

CutId idOf(EditorSessionManager s, String name) => s.repository
    .requireProject()
    .tracks
    .single
    .cuts
    .firstWhere((cut) => cut.name == name)
    .id;

int globalStartOf(EditorSessionManager s, String name) {
  var at = 0;
  for (final cut in s.repository.requireProject().tracks.single.cuts) {
    at += cut.leadingGapFrames;
    if (cut.name == name) {
      return at;
    }
    at += cut.duration;
  }
  throw StateError(name);
}
