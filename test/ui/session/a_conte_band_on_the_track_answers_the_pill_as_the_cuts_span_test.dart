import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위
/// 작동하게 … 진짜 일반 어태치행이랑 가까워지도록 … 싹 다」) — the panels'
/// band over the track's conte answers every button of either pill exactly
/// as the cut's own span over the same conte does: standing on the conte,
/// or on a row the band does not hold (CLAUDE.md 절대명령 2) — in the
/// track's first cut as in one after it, where the track's frames are not
/// the cut's.
typedef _Rows = ({EditorSessionManager s, LayerId conte, LayerId free});

/// The cut's conte with cels on 0, 2 and 4, and a drawing row of its own
/// with cels on 0, 2 and 4 — in the track's first cut, or in a cut made
/// after it ([second]).
_Rows _rows({required bool second}) {
  late LayerId conte;
  late LayerId free;
  final s = sessionOf((s) {
    if (second) {
      s.cutVerbs.createCut();
    }
    conte = conteRow(s, [2, 4]);
    free = drawingRow(s, [2, 4]);
  });
  return (s: s, conte: conte, free: free);
}

/// Every button of [panel]'s pill, as it reads.
Map<String, Object?> _pill(ToolbarPanelContext panel) => {
  'cut': panel.canCutRun,
  'copy': panel.canCopyFrame,
  'paste': panel.canPasteIndependentFrame,
  'paste linked': panel.canPasteLinkedFrame,
  'delete': panel.deleteSubject,
  'X': panel.canBlankExposure,
  'mark': panel.canToggleMark,
  'mark every': panel.canMarkEvery,
  'comma': panel.canSetComma,
  'rename': panel.canEditInstance,
  'duplicate': panel.canDuplicate,
  'new instance': panel.canCreateInstance,
  'unlink': panel.canUnlink,
  'merge': panel.mergeSubject,
  'auto name': panel.canAutoName,
};

/// The band over the conte's first two panels — the cut's own span, or
/// [onTheTrack] the track's band over the row the panels draw it on —
/// copied first, standing on [stood] under it.
///
/// The band is laid after the stand: a cut's band lives on the rows it
/// covers, so a stand outside them lets it go, and the state the press
/// asks its question in
/// ([EditorSessionManager.bandNamesRowsThisPressWouldMiss]) is the one
/// laid here.
void _band(_Rows of, {required bool onTheTrack, required LayerId stood}) {
  final s = of.s;
  sweep(s, of.conte, from: 0, to: 2);
  TimelineToolbarPanelContext(s).copyFrame();
  final span = s.frameRangeSelection.value;
  s.selectLayer(stood);
  s.frameRangeSelection.value = span;
  if (onTheTrack) {
    final track = s.activeTrack.id;
    final entry = s.projectSettings
        .axisForTrack(track)
        .entries
        .firstWhere((entry) => entry.cut.id == s.requireActiveCut.id);
    final row = LayerRowAddress(trackConteRowId(track));
    s.frameRangeSelection.value = null;
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: row,
      rows: [row],
      startFrame: conteRowGlobalFrameOf(entry, 0),
      endFrameExclusive: conteRowGlobalFrameOf(entry, 4),
    );
  }
  expect(s.activeLayerId, stood, reason: '⛔전제: standing on $stood');
  final (held, other) = onTheTrack
      ? (s.trackFrameRangeSelection.value, s.frameRangeSelection.value)
      : (s.frameRangeSelection.value, s.trackFrameRangeSelection.value);
  expect(held, isNotNull, reason: '⛔전제: the band stays');
  expect(other, isNull, reason: '⛔전제: and is the one band');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final panels = <String, ToolbarPanelContext Function(EditorSessionManager)>{
    'the timeline\'s': TimelineToolbarPanelContext.new,
    'the conte panel\'s': StoryboardToolbarPanelContext.new,
  };
  for (final second in [false, true]) {
    final place = second ? 'a cut after the first' : 'the track\'s first cut';
    for (final stood in ['the conte', 'a row the band does not hold']) {
      for (final MapEntry(key: name, value: panel) in panels.entries) {
        test('🎯in $place, standing on $stood, $name pill over the panels\' '
            'band reads as over the cut\'s span', () {
          Map<String, Object?> read({required bool onTheTrack}) {
            final of = _rows(second: second);
            _band(
              of,
              onTheTrack: onTheTrack,
              stood: stood == 'the conte' ? of.conte : of.free,
            );
            return _pill(panel(of.s));
          }

          final expected = read(onTheTrack: false);
          expect(
            expected.values.whereType<bool>(),
            contains(isTrue),
            reason: 'LIVENESS: something is lit',
          );
          expect(read(onTheTrack: true), expected);
        });
      }
    }
  }
}
