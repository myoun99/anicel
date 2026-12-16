import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/session/cut_clipboard.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// A cut's drawing guides are the cut's (801b3ef79: 「a guide is set up for
/// the BACKGROUND being drawn」), so every way the cut's data goes somewhere
/// else takes them along — a duplicate, a paste here or in another project,
/// a 잘라내기 put back, a linked paste, a 동기컷, a 겸용 made of it, a
/// split into a new project, a copy of its timeline.
///
/// Cuts 10 11 12 13 of four frames each on V; 11 draws with a mirror.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const v = TrackId('v');

  final mirror = CutGuides(
    guides: [
      DrawingGuide(
        id: const GuideId('mirror'),
        name: 'Mirror',
        shape: SymmetryShape(
          axis: GuideAxis(
            origin: CanvasPoint(x: 16, y: 16),
            angleDegrees: 90,
          ),
          lineCount: 2,
        ),
      ),
    ],
    activeSymmetryId: const GuideId('mirror'),
  );

  Cut cut(String name) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: 4,
    canvasSize: const CanvasSize(width: 32, height: 32),
    guides: name == '11' ? mirror : null,
    layers: [Layer(id: LayerId('cut-$name-a'), name: 'A', frames: const [])],
  );

  Project fourCuts() => Project(
    id: const ProjectId('guided-cuts'),
    name: 'Cuts',
    createdAt: DateTime.utc(2026, 12, 17),
    tracks: [
      Track(
        id: v,
        name: 'V',
        cuts: [cut('10'), cut('11'), cut('12'), cut('13')],
      ),
    ],
  );

  late AppClipboard board;
  late List<EditorSessionManager> opened;
  setUp(() {
    board = AppClipboard();
    opened = [];
  });

  Future<void> fill(
    Project project,
    Future<bool> Function(CutClipboard into) into, {
    required bool named,
  }) async {
    final session = EditorSessionManager(
      initialProject: project,
      appClipboard: board,
    );
    addTearDown(session.dispose);
    if (await into(session.cutClipboard)) {
      opened.add(session);
    }
  }

  EditorSessionManager session({Project? project}) {
    final s = EditorSessionManager(
      initialProject: project ?? fourCuts(),
      appClipboard: board,
      fillANewProject: fill,
    );
    addTearDown(s.dispose);
    return s;
  }

  List<Cut> cutsOf(EditorSessionManager s) => [
    for (final track in s.repository.requireProject().currentTimeline.tracks)
      ...track.cuts,
  ];

  /// Standing on the V row in the cut at [frame].
  StoryboardToolbarPanelContext standIn(EditorSessionManager s, int frame) {
    s.selectGlobalFrame(frame);
    s.selectTrackRow(v);
    return StoryboardToolbarPanelContext(s);
  }

  /// The one cut of [s] that none of [before] is.
  Cut arrived(EditorSessionManager s, Iterable<Cut> before) {
    final was = {for (final cut in before) cut.id};
    return cutsOf(s).singleWhere((cut) => !was.contains(cut.id));
  }

  test('a duplicate', () {
    final s = session();
    final before = cutsOf(s);
    standIn(s, 5);

    s.cutVerbs.duplicateActiveCut();

    expect(arrived(s, before).guides, mirror);
  });

  test('a paste', () {
    final s = session();
    standIn(s, 5).copyFrame();
    final before = cutsOf(s);

    standIn(s, 14).pasteIndependentFrame();

    expect(arrived(s, before).guides, mirror);
  });

  test('a 잘라내기 put back', () {
    final s = session();
    standIn(s, 5).cutRun();
    expect(
      [for (final cut in cutsOf(s)) cut.name],
      ['10', '12', '13'],
      reason: '⛔premise: 11 lifted',
    );
    final before = cutsOf(s);

    standIn(s, 1).pasteIndependentFrame();

    expect(arrived(s, before).guides, mirror);
  });

  test('a paste in another project', () {
    final s = session();
    standIn(s, 5).copyFrame();
    final t = session(project: fourCuts().copyWith(id: const ProjectId('t')));
    final before = cutsOf(t);

    standIn(t, 14).pasteIndependentFrame();

    expect(arrived(t, before).guides, mirror);
  });

  test('a linked paste', () {
    final s = session();
    standIn(s, 5).copyFrame();
    final before = cutsOf(s);

    standIn(s, 14).pasteLinkedFrame();

    expect(arrived(s, before).guides, mirror);
  });

  test('a 동기컷 — a linked paste into another timeline', () {
    final s = session();
    standIn(s, 5).copyFrame();
    s.timelineVerbs.addTimeline();
    s.cutVerbs.createCut();
    final before = cutsOf(s);
    s.selectGlobalFrame(1);
    s.selectTrackRow(
      s.repository.requireProject().currentTimeline.tracks.single.id,
    );

    StoryboardToolbarPanelContext(s).pasteLinkedFrame();

    expect(arrived(s, before).guides, mirror);
  });

  test('a 겸용 made of it', () {
    final s = session();
    final before = cutsOf(s);
    standIn(s, 5);

    s.cutVerbs.createLinkedCutFromActiveCut(name: '11A');

    expect(arrived(s, before).guides, mirror);
  });

  test('a split into a new project', () async {
    final s = session();
    standIn(s, 5);

    await s.cutsIntoNewProjects.split(oneEach: false);

    expect(cutsOf(opened.single).single.guides, mirror);
  });

  test('a copy of its timeline', () {
    final s = session();
    final source = s.repository.requireProject().currentTimeline;

    s.timelineVerbs.duplicateTimeline(source.id, '');

    final copy = s.repository.requireProject().currentTimeline;
    expect(copy.id, isNot(source.id), reason: '⛔premise: the copy is open');
    expect(cutsOf(s).singleWhere((cut) => cut.name == '11').guides, mirror);
  });
}
