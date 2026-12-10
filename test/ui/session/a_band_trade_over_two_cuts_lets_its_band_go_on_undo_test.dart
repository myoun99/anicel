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

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️F-660 (유저 2026-12-08): 「언두하고 동일한 동작 다시하면 … 언두에 따라
/// 매번 바뀌는거같은데」 — undone, a band's trade lets its band go. A band
/// over two cuts' conte trades in each cut by that cut's own step, and the
/// release lands them as ONE undo step (`oneStepOf`): the step that holds
/// them lets the band go as one cut's trade does (`carriesTheBand`).
typedef _Two = ({
  EditorSessionManager s,
  ({CutId cut, LayerId conte, LayerId mirror}) one,
  ({CutId cut, LayerId conte, LayerId mirror}) two,
});

/// Two cuts, each its conte with cels on 0, 2 and 4 and a row synced on it
/// above, every cel painted its own red.
_Two _two() {
  late ({CutId cut, LayerId conte, LayerId mirror}) one;
  ({CutId cut, LayerId conte, LayerId mirror}) rowsOf(
    EditorSessionManager s,
  ) {
    final conte = conteRow(s, [2, 4]);
    return (
      cut: s.requireActiveCut.id,
      conte: conte,
      mirror: mirrorsOn(s, conte, 1).single,
    );
  }

  late ({CutId cut, LayerId conte, LayerId mirror}) two;
  final s = sessionOf((s) {
    one = rowsOf(s);
    s.cutVerbs.createCut();
    two = rowsOf(s);
  });
  s.selectCut(one.cut);
  var red = 100;
  for (final row in [one.conte, one.mirror]) {
    for (final cel in shownRow(s, row).frames) {
      paint(s, row, cel.id, red);
      red += 5;
    }
  }
  return (s: s, one: one, two: two);
}

/// [cut] as the track lays it.
StoryboardTimelineLayoutEntry _entryOf(EditorSessionManager s, CutId cut) => s
    .projectSettings
    .axisForTrack(s.activeTrack.id)
    .entries
    .firstWhere((entry) => entry.cut.id == cut);

/// The red each cut's conte and synced row show on cut one's last panel
/// and cut two's first, each read standing in its cut — and cut one stood
/// in again.
List<int> _shown(_Two of) {
  int redIn(CutId cut, LayerId row, int frame) {
    of.s.selectCut(cut);
    return redAt(of.s, row, frame);
  }

  final shown = [
    redIn(of.one.cut, of.one.conte, 4),
    redIn(of.one.cut, of.one.mirror, 4),
    redIn(of.two.cut, of.two.conte, 0),
    redIn(of.two.cut, of.two.mirror, 0),
  ];
  of.s.selectCut(of.one.cut);
  return shown;
}

/// The panels' band over the conte from cut one's last panel to cut two's
/// first.
void _standTheBand(_Two of) {
  final track = of.s.activeTrack.id;
  final conte = LayerRowAddress(trackConteRowId(track));
  of.s.frameRangeSelection.value = null;
  of.s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
    trackId: track,
    anchorRow: conte,
    rows: [conte],
    startFrame: conteRowGlobalFrameOf(_entryOf(of.s, of.one.cut), 4),
    endFrameExclusive: conteRowGlobalFrameOf(_entryOf(of.s, of.two.cut), 2),
  );
}

/// That band carried up onto the synced rows on its frames — the panels'
/// trade (F-330) in each cut.
void _carryUp(_Two of) {
  _standTheBand(of);
  final track = of.s.activeTrack.id;
  expect(
    of.s.rangeMove.beginTrackRangeMoveDrag(trackConteRowId(track)),
    isTrue,
    reason: '⛔전제: the band takes the press',
  );
  of.s.rangeMove.updateFrameRangeMoveDrag(
    frameDelta: 0,
    targetLayerId: trackConteRowId(track, seat: 1),
  );
  of.s.rangeMove.endFrameRangeMoveDrag();
}

/// The live band, on either axis.
Object? _band(_Two of) =>
    of.s.trackFrameRangeSelection.value ?? of.s.frameRangeSelection.value;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🎯a band traded in two cuts at once lets its band go when the one '
      'step is undone — and when it is redone', () {
    final of = _two();
    final before = _shown(of);
    final project = of.s.repository.requireProject();

    _carryUp(of);
    expect(
      identical(of.s.repository.requireProject(), project),
      isTrue,
      reason: '⛔전제: the trade moved no row',
    );
    expect(
      _band(of),
      isNotNull,
      reason: '⛔전제: the band stands where its pictures went',
    );

    of.s.undo();
    expect(_band(of), isNull, reason: 'undone, the band goes');
    expect(_shown(of), before, reason: '⛔전제: one undo puts both back');

    _standTheBand(of);
    of.s.redo();
    expect(_band(of), isNull, reason: 'redone, the band goes too');
    final traded = _shown(of);
    expect(
      [traded[0] != before[0], traded[2] != before[2]],
      [true, true],
      reason: '⛔전제: the one step traded in each cut',
    );
  });
}
