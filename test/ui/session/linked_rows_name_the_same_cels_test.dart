import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// Linked rows keep their cels in one bank, and each names every cel of it —
/// but for a row riding a base, which names those its own cut has shown. A
/// cut made a linked one is born with a conte of its own where it has none
/// (F-99), and its panel is of every cut it is linked with from then on.
///
/// ↩️It was of the cut it was linked to alone: with a third one linked with
/// that, the third's conte did not name it (01-01, the save's random hands).
void main() {
  late EditorSessionManager s;
  late CutId first;
  late CutId second;
  late CutId third;

  /// What the rows of [kind] name, each cut's in turn.
  List<Set<FrameId>> namedBy(LayerKind kind) => [
    for (final cut in s.activeTrack.cuts)
      for (final row in cut.layers)
        if (row.kind == kind) {for (final cel in row.frames) cel.id},
  ];

  setUp(() {
    s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    first = s.requireActiveCut.id;
    s.cutVerbs.createCut();
    third = s.requireActiveCut.id;
    expect(third, isNot(first), reason: '⛔전제');
    s.selectCut(first);
  });

  void linkTheFirstToASecond() {
    s.selectCut(first);
    s.cutVerbs.createLinkedCutFromActiveCut();
    second = s.requireActiveCut.id;
  }

  test('🎯the panel a cut is given as it is linked is named in every cut it is '
      'linked with', () {
    conteRow(s, const [2, 4]);
    linkTheFirstToASecond();
    final was = namedBy(LayerKind.storyboard);
    expect(was, hasLength(2), reason: '⛔전제');

    s.selectCut(third);
    s.cutVerbs.convertActiveCutToLinked(second);

    final banks = namedBy(LayerKind.storyboard);
    expect(banks, hasLength(3));
    expect(banks.first, hasLength(was.first.length + 1));
    expect(banks, everyElement(banks.first));

    s.undo();
    expect(namedBy(LayerKind.storyboard), was);
  });

  test('🎯and the panels two linked cuts are given for the conte of a third '
      'are named in all three', () {
    linkTheFirstToASecond();
    s.selectCut(third);
    conteRow(s, const [2]);
    final was = namedBy(LayerKind.storyboard);
    expect(was, hasLength(1), reason: '⛔전제');

    s.cutVerbs.convertActiveCutToLinked(second);

    final banks = namedBy(LayerKind.storyboard);
    expect(banks, hasLength(3));
    expect(banks.first, hasLength(was.single.length + 2));
    expect(banks, everyElement(banks.first));
  });
}
