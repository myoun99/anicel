import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/storyboard_timeline_layout.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위
/// 작동하게 한다는거 싹 다 가능하게」) and its Q5 (12-02: 「경계 자리 그대로
/// 나눠 넣는다」) — a copy of a band over two cuts' conte takes each cut's
/// PICTURES from that cut, and a paste over a band on another cut's conte
/// hangs them in that cut: wherever the playhead stands (CLAUDE.md
/// 절대명령 2). A cel's picture is keyed by its cut, so a cut read for
/// another's row reads a blank.
typedef _Two = ({
  EditorSessionManager s,
  CutId one,
  CutId two,
  LayerId conteOne,
  LayerId conteTwo,
});

/// Two cuts, each its conte with cels on 0, 2 and 4, every cel painted its
/// own red — cut one's after cut two's.
_Two _two() {
  late CutId one;
  late LayerId conteOne;
  late LayerId conteTwo;
  final s = sessionOf((s) {
    one = s.requireActiveCut.id;
    conteOne = conteRow(s, [2, 4]);
    s.cutVerbs.createCut();
    conteTwo = conteRow(s, [2, 4]);
  });
  final two = s.requireActiveCut.id;
  s.selectCut(one);
  var red = 100;
  for (final cel in shownRow(s, conteOne).frames) {
    paint(s, conteOne, cel.id, red);
    red += 5;
  }
  return (s: s, one: one, two: two, conteOne: conteOne, conteTwo: conteTwo);
}

/// [cut] as the track lays it.
StoryboardTimelineLayoutEntry _entryOf(_Two of, CutId cut) => of
    .s
    .projectSettings
    .axisForTrack(of.s.activeTrack.id)
    .entries
    .firstWhere((entry) => entry.cut.id == cut);

/// The panels' band over the conte from [cut]'s own frame [from] to
/// [to]'s own frame [toFrame].
void _bandOnThePanels(
  _Two of,
  ({CutId cut, int frame}) from,
  ({CutId cut, int frame}) to,
) {
  final row = LayerRowAddress(trackConteRowId(of.s.activeTrack.id));
  of.s.frameRangeSelection.value = null;
  of.s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
    trackId: of.s.activeTrack.id,
    anchorRow: row,
    rows: [row],
    startFrame: conteRowGlobalFrameOf(_entryOf(of, from.cut), from.frame),
    endFrameExclusive: conteRowGlobalFrameOf(_entryOf(of, to.cut), to.frame),
  );
}

/// The red [row] of [cut] shows at its own [frame], read standing in that
/// cut — and the cut stood in before, stood in again.
int _redIn(_Two of, CutId cut, LayerId row, int frame) {
  final before = of.s.requireActiveCut.id;
  of.s.selectCut(cut);
  final red = redAt(of.s, row, frame);
  of.s.selectCut(before);
  return red;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final standing in ['cut one', 'cut two']) {
    test('🎯standing in $standing, a copy of a band over cut one\'s last '
        'panel and cut two\'s first takes each panel\'s picture from its '
        'own cut', () {
      final of = _two();
      final lastOfOne = shownRow(of.s, of.conteOne).timeline[4]!.length!;
      final shown = [
        _redIn(of, of.one, of.conteOne, 4),
        _redIn(of, of.two, of.conteTwo, 0),
      ];
      expect(shown, everyElement(isNonZero), reason: '⛔전제: painted');
      expect(shown.toSet(), hasLength(2), reason: '⛔전제: two pictures');

      of.s.selectCut(standing == 'cut one' ? of.one : of.two);
      _bandOnThePanels(of, (cut: of.one, frame: 4), (cut: of.two, frame: 2));
      final copy = StoryboardToolbarPanelContext(of.s);
      expect(copy.canCopyFrame, isTrue, reason: 'LIVENESS: the copy is lit');
      copy.copyFrame();

      // Pasted over cut one's first panel, standing in cut one.
      of.s.selectCut(of.one);
      of.s.trackFrameRangeSelection.value = null;
      sweep(of.s, of.conteOne, from: 0, to: 1);
      TimelineToolbarPanelContext(of.s).pasteIndependentFrame();

      expect([
        _redIn(of, of.one, of.conteOne, 0),
        _redIn(of, of.one, of.conteOne, lastOfOne),
      ], shown);
    });

    test('🎯standing in $standing, a paste over a band on cut two\'s first '
        'panel hangs the copied picture in cut two', () {
      final of = _two();
      final copied = _redIn(of, of.one, of.conteOne, 2);
      expect(copied, isNonZero, reason: '⛔전제: painted');
      expect(
        _redIn(of, of.two, of.conteTwo, 0),
        isNot(copied),
        reason: '⛔전제: another picture there',
      );
      of.s.selectCut(of.one);
      sweep(of.s, of.conteOne, from: 2, to: 3);
      TimelineToolbarPanelContext(of.s).copyFrame();

      of.s.selectCut(standing == 'cut one' ? of.one : of.two);
      _bandOnThePanels(of, (cut: of.two, frame: 0), (cut: of.two, frame: 2));
      final paste = StoryboardToolbarPanelContext(of.s);
      expect(
        paste.canPasteIndependentFrame,
        isTrue,
        reason: 'LIVENESS: the paste is lit',
      );
      paste.pasteIndependentFrame();

      expect(_redIn(of, of.two, of.conteTwo, 0), copied);
    });
  }
}
