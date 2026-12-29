import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/services/project_lookup.dart' show requireCut;
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut, storyboardLayersOfCut;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_with_words.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
/// 「패널추가는 기본적으로 뒤에 기본값(1+0)인 패널을 덧붙이는쪽. 우리 앱
/// 타임라인에선 그게아니라 나누는거라 좀 불편하기도했고」.
///
/// The film: cut a [0, 8) of two panels, c [8, 16) of one, d [16, 24) with
/// no conte ([aConteWithWords]).
void main() {
  EditorSessionManager opened({
    ProjectFrameRate rate = ProjectFrameRate.fps24,
    Track Function(Track track)? track,
  }) {
    final film = aConteWithWords().copyWith(frameRate: rate);
    final session = EditorSessionManager(
      initialProject: track == null
          ? film
          : film.copyWith(tracks: [track(film.tracks.single)]),
    );
    addTearDown(session.dispose);
    return session;
  }

  Cut cutOf(EditorSessionManager session, String id) =>
      requireCut(session.repository.requireProject(), CutId(id));

  Map<int, int?> rowOf(EditorSessionManager session, String id) => {
    for (final MapEntry(key: at, value: panel)
        in storyboardLayerForCut(cutOf(session, id))!.timeline.entries)
      at: panel.length,
  };

  List<(String, int)> lengths(EditorSessionManager session) => [
    for (final id in ['a', 'c', 'd']) (id, cutOf(session, id).duration),
  ];

  test('🎯a panel of one second joins the end of the cut, nothing before it '
      'divided or shortened, and the cut is that much longer', () {
    final session = opened();
    final written = wordsOf(session);

    expect(session.contePanels.append(const CutId('c')), 8);

    expect(rowOf(session, 'c'), {0: 8, 8: 24});
    expect(lengths(session), [('a', 8), ('c', 32), ('d', 8)]);
    expect(rowOf(session, 'a'), {0: 4, 4: 4});
    expect(wordsOf(session), [...written, ''], reason: 'born with no words');
    final row = storyboardLayerForCut(cutOf(session, 'c'))!;
    final cel = row.timeline[8]!.frameId;
    expect(row.frames.where((frame) => frame.id == cel), hasLength(1));
    expect(cel, isNot(row.timeline[0]!.frameId), reason: 'a drawing its own');
  });

  test('a cut in the middle, not the one stood in, takes it as well, and the '
      'focus stays', () {
    final session = opened();
    session.selectCut(const CutId('c'));
    final stood = session.currentFrameIndex;

    expect(session.contePanels.append(const CutId('a')), 8);

    expect(rowOf(session, 'a'), {0: 4, 4: 4, 8: 24});
    expect(lengths(session), [('a', 32), ('c', 8), ('d', 8)]);
    expect(session.requireActiveCut.id, const CutId('c'));
    expect(session.currentFrameIndex, stood);
  });

  test('the paper prints it: one more cell on its cut, one second long', () {
    final session = opened();
    session.contePanels.append(const CutId('a'));

    final cut = buildConteSheetSource(
      session.repository.requireProject(),
    ).cuts.first;
    expect([for (final cell in cut.cells) cell.lengthFrames], [4, 4, 24]);
    expect(cut.durationFrames, 32);
  });

  test('a cut with no conte keeps the one panel it showed, and gets the '
      'second — in one undo', () {
    final session = opened();
    expect(storyboardLayersOfCut(cutOf(session, 'd')), isEmpty);
    final steps = session.historyManager.undoCount;

    expect(session.contePanels.append(const CutId('d')), 8);

    expect(rowOf(session, 'd'), {0: 8, 8: 24});
    expect(cutOf(session, 'd').duration, 32);
    expect(session.historyManager.undoCount, steps + 1);

    session.undo();
    expect(storyboardLayersOfCut(cutOf(session, 'd')), isEmpty);
    expect(lengths(session), [('a', 8), ('c', 8), ('d', 8)]);

    session.redo();
    expect(rowOf(session, 'd'), {0: 8, 8: 24});
  });

  test('one undo takes the panel and the length back', () {
    final session = opened();
    final before = session.repository.requireProject();
    session.contePanels.append(const CutId('a'));
    session.undo();

    expect(panelsOf(session), [
      ('a', 0, 4, '走る'),
      ('a', 4, 4, ''),
      ('c', 0, 8, '振り向く'),
    ]);
    expect(lengths(session), [('a', 8), ('c', 8), ('d', 8)]);
    expect(
      cutOf(session, 'a').layers.first.frames,
      requireCut(before, const CutId('a')).layers.first.frames,
      reason: 'its drawing goes with it',
    );
  });

  test('a second is the work\'s own: 30 frames at 30 a second', () {
    final session = opened(rate: const ProjectFrameRate.integer(30));
    session.contePanels.append(const CutId('c'));

    expect(rowOf(session, 'c'), {0: 8, 8: 30});
  });

  test('pressed again it adds again', () {
    final session = opened();
    session.contePanels
      ..append(const CutId('c'))
      ..append(const CutId('c'));

    expect(rowOf(session, 'c'), {0: 8, 8: 24, 32: 24});
  });

  test('a gap after the cut is eaten first, as the comma eats it', () {
    final session = opened(
      track: (track) => track.copyWith(
        cuts: [
          track.cuts[0],
          track.cuts[1].copyWith(leadingGapFrames: 30),
          track.cuts[2],
        ],
      ),
    );
    session.contePanels.append(const CutId('a'));

    expect(cutOf(session, 'c').leadingGapFrames, 6);
  });

  test('no such cut: nothing, and no undo step', () {
    final session = opened();
    final steps = session.historyManager.undoCount;

    expect(session.contePanels.append(const CutId('gone')), isNull);
    expect(session.historyManager.undoCount, steps);
  });

  test('an O.L across its end: the panels before keep what they print, and '
      'the new one prints its second', () {
    final session = opened(
      track: (track) => track.copyWith(
        transitionLayer: track.transitionLayer.copyWith(
          instructions: {
            14: const InstructionEvent(instructionId: 'ol', length: 4),
          },
        ),
      ),
    );
    List<List<int>> printed() => [
      for (final cut in buildConteSheetSource(
        session.repository.requireProject(),
      ).cuts)
        [for (final cell in cut.cells) cell.lengthFrames],
    ];
    final before = printed();
    session.contePanels.append(const CutId('c'));

    expect(printed()[0], before[0]);
    expect(printed()[1], [...before[1], 24]);
  });
}
