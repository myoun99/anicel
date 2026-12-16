import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/link_mirror.dart'
    show linkedCutSiblings;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/session/cut_clipboard.dart';
import 'package:anicel/src/ui/session/cuts_into_new_projects.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/reference_to.dart';
import '../../helpers/staged_carry.dart';

/// 🗣️I-227 (유저 2026-12-16): 「대상 컷을 새 프로젝트로 분리함. 구체적으로는
/// 버튼 두개있고, 하나는 대상 컷(선택없으면 단일, 복수선택이면 복수)을 새
/// 프로젝트에 넣음. 두번째는 대상 컷을 하나씩 새 프로젝트로 분리해서 넣음」.
///
/// The door these live in — named so `tool/mutation_run.dart` runs this
/// file for it.
CutsIntoNewProjects splitOf(EditorSessionManager session) =>
    session.cutsIntoNewProjects;

void main() {
  // A drawn cel's picture is warmed in the quiet the binding keeps.
  TestWidgetsFlutterBinding.ensureInitialized();
  const v = TrackId('v');
  const camera = CanvasSize(width: 640, height: 360);
  const rate = ProjectFrameRate.integer(30);

  late AppClipboard clipboard;
  late List<EditorSessionManager> opened;
  late List<bool> namedTabs;
  setUp(() {
    clipboard = AppClipboard();
    opened = [];
    namedTabs = [];
  });

  Cut cut(String name, {List<Layer> more = const []}) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: 4,
    canvasSize: const CanvasSize(width: 32, height: 32),
    layers: [
      Layer(id: LayerId('cut-$name-a'), name: 'A', frames: const []),
      ...more,
    ],
  );

  /// Cuts 10 11 12 13 of four frames each on V, run at 30 through a
  /// camera of its own, its sheet titled.
  Project fourCuts({List<Layer> on11 = const []}) => Project(
    id: const ProjectId('cut-split'),
    name: 'Cuts',
    createdAt: DateTime.utc(2026, 12, 16),
    frameRate: rate,
    cameraSize: camera,
    timesheetInfo: const TimesheetInfo(title: 'Sheet'),
    tracks: [
      Track(
        id: v,
        name: 'V',
        cuts: [
          cut('10'),
          cut('11', more: on11),
          cut('12'),
          cut('13'),
        ],
      ),
    ],
  );

  /// The shell's tabs, as a test holds them: each new project a session
  /// of its own, kept where it filled it — how the tab would name it
  /// beside it (`OpenProjects.fillANewProject`, its own pins).
  Future<void> fill(
    Project project,
    Future<bool> Function(CutClipboard into) into, {
    required bool named,
  }) async {
    final session = EditorSessionManager(
      initialProject: project,
      appClipboard: clipboard,
    );
    addTearDown(session.dispose);
    if (await into(session.cutClipboard)) {
      opened.add(session);
      namedTabs.add(named);
    }
  }

  EditorSessionManager source({Project? project, bool tabs = true}) {
    final s = EditorSessionManager(
      initialProject: project ?? fourCuts(),
      appClipboard: clipboard,
      fillANewProject: tabs ? fill : null,
    );
    addTearDown(s.dispose);
    return s;
  }

  List<String> namesIn(EditorSessionManager s) => [
    for (final track in s.repository.requireProject().tracks)
      for (final cut in track.cuts) cut.name,
  ];

  /// Standing on the V row at [frame], cuts 11 and 12 in a band.
  void bandOf11And12(EditorSessionManager s) {
    s.selectGlobalFrame(5);
    s.selectTrackRow(v);
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 5,
      headGlobalFrame: 9,
    );
    expect(
      s.storyboardRows.storyboardSelectedCutIds,
      [const CutId('cut-11'), const CutId('cut-12')],
      reason: '⛔premise',
    );
  }

  test('ALL IN ONE: the cuts in hand go into ONE new project, in their '
      'order, their names kept — this project and the board left as they '
      'were', () async {
    final s = source();
    s.selectGlobalFrame(1);
    s.selectTrackRow(v);
    StoryboardToolbarPanelContext(s).copyFrame();
    expect(s.cutClipboard.holdsCuts, isTrue, reason: '⛔premise: 10 in hand');
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: false);

    expect(opened, hasLength(1));
    expect(namesIn(opened.single), ['11', '12']);
    expect(namedTabs, [false], reason: 'I-227-Q2: an untitled tab');
    expect(namesIn(s), ['10', '11', '12', '13'], reason: 'left as it was');
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    expect(
      namesIn(s),
      contains('10 Copy'),
      reason: 'the board still holds what the hand took',
    );
  });

  test('🗣️ONE EACH: each cut in hand goes into a new project of its own, '
      'CALLED the cut (I-227-Q2 = b: 「새 탭 + 컷 이름」) — this project '
      'left as it was (-Q1 = b)', () async {
    final s = source();
    bandOf11And12(s);

    await s.cutsIntoNewProjects.split(oneEach: true);

    expect([for (final one in opened) namesIn(one)], [
      ['11'],
      ['12'],
    ]);
    expect([
      for (final one in opened) one.repository.requireProject().name,
    ], ['11', '12']);
    expect(namedTabs, [true, true]);
    expect(namesIn(s), ['10', '11', '12', '13']);
  });

  test('with no band the cut you stand in is the one split out', () async {
    final s = source();
    s.selectGlobalFrame(13);
    s.selectTrackRow(v);
    expect(s.storyboardRows.storyboardSelectedCutIds, isEmpty);

    await s.cutsIntoNewProjects.split(oneEach: false);

    expect(namesIn(opened.single), ['13']);
  });

  test('the new project runs as this one ran — its rate, its camera, its '
      'sheet — and holds nothing else of it', () async {
    final s = source();
    s.selectGlobalFrame(1);
    s.selectTrackRow(v);

    await s.cutsIntoNewProjects.split(oneEach: false);

    final split = opened.single.repository.requireProject();
    expect(split.frameRate, rate);
    expect(split.cameraSize, camera);
    expect(split.timesheetInfo.title, 'Sheet');
    expect(split.id, isNot(s.repository.requireProject().id));
    expect(split.tracks, hasLength(1));
  });

  test('a drawing goes with its cut — the new project\'s own cel, the '
      'picture with it', () async {
    final s = source();
    s.selectGlobalFrame(5);
    s.selectTrackRow(v);
    s.selectLayer(const LayerId('cut-11-a'));
    drawOnCurrentFrame(s);
    final drawn = s.requireActiveCut.layers.first;
    expect(drawn.frames, hasLength(1), reason: '⛔premise: 11 has a cel');

    await s.cutsIntoNewProjects.split(oneEach: false);

    final into = opened.single;
    final row = into.requireActiveCut.layers.first;
    expect(row.frames, hasLength(1));
    expect(
      into.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        into.brushFrameKeyForCut(
          into.requireActiveCut,
          row.id,
          row.frames.single.id,
        ),
      ),
      isNotNull,
      reason: 'the picture came with it',
    );
  });

  test('a medium the cut\'s rows show comes with it, carried by the new '
      'project — and only what they name', () async {
    final folder = Directory.systemTemp.createTempSync('anicel-split-media');
    deleteAfterSessionEnds(folder);
    String still(String name) {
      final path = '${folder.path.replaceAll(r'\', '/')}/$name';
      File(path).writeAsBytesSync(List<int>.generate(64, (i) => i));
      return path;
    }

    final shown = still('shown.bin');
    final elsewhere = still('elsewhere.bin');
    final s = source(
      project: fourCuts(
        on11: [
          Layer(
            id: const LayerId('shows-the-still'),
            name: 'Still',
            frames: const [],
            timeline: const {},
            kind: LayerKind.image,
            mediaReference: referenceTo(shown),
          ),
        ],
      ),
    );
    await s.mediaPool.addMediaAssets([shown, elsewhere], carried: true);
    s.selectGlobalFrame(5);
    s.selectTrackRow(v);

    await s.cutsIntoNewProjects.split(oneEach: false);

    final into = opened.single;
    expect(carryIn(into, shown), isNotNull, reason: 'carried, its own');
    expect(
      into.repository.requireProject().mediaAssetByPath(elsewhere),
      isNull,
      reason: 'the pool brings what the cut names, nothing else',
    );
  });

  test('with no tabs to split into there is nothing to split', () async {
    final s = source(tabs: false);
    s.selectGlobalFrame(5);
    s.selectTrackRow(v);
    expect(s.cutsIntoNewProjects.canSplit, isFalse);
    await s.cutsIntoNewProjects.split(oneEach: false);
    expect(opened, isEmpty);
  });

  // 🗣️F-720 (유저 2026-12-16): 「서로 겸용될 대상 존재하는채로 붙여넣으면
  // 겸용인상태이도록. 없으면 무시. 컷을 프로젝트 분리 규칙도 이거 참고해서」.
  for (final oneEach in [false, true]) {
    test('🚨${oneEach ? 'ONE EACH' : 'ALL IN ONE'}: a 겸용 cut split out '
        '${oneEach ? 'alone goes down independent' : 'with its source '
                  'stays 겸용 with it in the new project'}', () async {
      final s = source();
      s.selectGlobalFrame(5);
      s.selectTrackRow(v);
      s.cutVerbs.createLinkedCutFromActiveCut(name: '11A');
      s.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: 5,
        headGlobalFrame: 9,
      );
      expect(
        [
          for (final id in s.storyboardRows.storyboardSelectedCutIds)
            s.cutById(id)?.name,
        ],
        ['11', '11A'],
        reason: '⛔premise',
      );

      await s.cutsIntoNewProjects.split(oneEach: oneEach);

      final made = [
        for (final session in opened) session.repository.requireProject(),
      ];
      final linked = [
        for (final project in made)
          for (final cut in project.tracks.single.cuts)
            linkedCutSiblings(project, cutId: cut.id).length,
      ];
      expect(linked, oneEach ? [0, 0] : [1, 1]);
    });
  }
}
