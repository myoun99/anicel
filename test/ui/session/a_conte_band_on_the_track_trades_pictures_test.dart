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
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
/// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — and the
/// panels' band is the track's since I-73-cross-cut-sweep ② (12-01): a band
/// over the track's conte rows trades pictures exactly as the cut's own span
/// over the same rows does, by the same code (`PictureTradeScope`) — in the
/// track's first cut as in one after it, where the track's frames are not
/// the cut's, and wherever the playhead stands (CLAUDE.md 절대명령 2).
typedef _Rows = ({
  EditorSessionManager s,
  CutId cut,
  LayerId conte,
  LayerId mirror,
});

/// The cut's conte with cels on 0, 2 and 4, and a row synced on it above —
/// in the track's first cut, or in a cut made after it ([second]).
_Rows _rows({required bool second}) {
  late LayerId conte;
  late LayerId mirror;
  final s = sessionOf((s) {
    if (second) {
      s.cutVerbs.createCut();
    }
    conte = conteRow(s, [2, 4]);
    mirror = mirrorsOn(s, conte, 1).single;
  });
  return (s: s, cut: s.requireActiveCut.id, conte: conte, mirror: mirror);
}

/// The red every cel of the conte and of its synced row shows.
Map<String, List<int>> _shown(_Rows of) => {
  'conte': [for (final frame in [0, 2, 4]) redAt(of.s, of.conte, frame)],
  'synced': [for (final frame in [0, 2, 4]) redAt(of.s, of.mirror, frame)],
};

/// The conte, or the row synced on it.
LayerId _row(_Rows of, {required bool synced}) =>
    synced ? of.mirror : of.conte;

/// The rows' cut as the track lays it.
StoryboardTimelineLayoutEntry _entryOf(_Rows of) => of.s.projectSettings
    .axisForTrack(of.s.activeTrack.id)
    .entries
    .firstWhere((entry) => entry.cut.id == of.cut);

/// The track's row the panels draw [row] of the open cut on.
LayerId _seatOf(_Rows of, LayerId row) => trackConteRowId(
  of.s.activeTrack.id,
  seat: row == of.mirror ? 1 : 0,
);

/// Where the band stands, in the cut's own rows and frames: the cut's span,
/// or — [onTheTrack] — the track's band read back into the cut. Null where
/// there is none, or one on the other axis too.
Map<String, Object>? _band(_Rows of, {required bool onTheTrack}) {
  final span = of.s.frameRangeSelection.value;
  final band = of.s.trackFrameRangeSelection.value;
  if (!onTheTrack) {
    return span == null || band != null
        ? null
        : {
            'rows': [
              for (final row in span.spanLayerIds)
                if (row == of.mirror) 'synced' else 'conte',
            ],
            'frames': [span.startIndex, span.endIndexExclusive],
          };
  }
  if (band == null || span != null) {
    return null;
  }
  final zero = conteRowGlobalFrameOf(_entryOf(of), 0);
  return {
    'rows': [
      for (final row in band.spanRows)
        if (row.blockLayerId == _seatOf(of, of.mirror))
          'synced'
        else
          'conte',
    ],
    'frames': [band.startFrame - zero, band.endFrameExclusive - zero],
  };
}

/// One carry: from the conte or its synced row, the block at [from],
/// [frames] along onto the one or the other.
typedef _Carry = ({bool fromSynced, int from, bool ontoSynced, int frames});

/// [carry] by the cut's own span — the timeline's trade.
void _inTheCut(_Rows of, _Carry carry) {
  final row = _row(of, synced: carry.fromSynced);
  sweep(of.s, row, from: carry.from, to: carry.from);
  drag(
    of.s,
    row,
    onto: _row(of, synced: carry.ontoSynced),
    frames: carry.frames,
  );
  of.s.rangeMove.endFrameRangeMoveDrag();
}

/// [carry] by the track's band over the row's seat — the panels' trade.
void _onTheTrack(_Rows of, _Carry carry) {
  final track = of.s.activeTrack.id;
  final held = LayerRowAddress(
    _seatOf(of, _row(of, synced: carry.fromSynced)),
  );
  final from = conteRowGlobalFrameOf(_entryOf(of), carry.from);
  of.s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
    trackId: track,
    anchorRow: held,
    rows: [held],
    startFrame: from,
    endFrameExclusive: from + 2,
  );
  expect(
    of.s.rangeMove.beginTrackRangeMoveDrag(held.layerId),
    isTrue,
    reason: '⛔전제: the band takes the press',
  );
  of.s.rangeMove.updateFrameRangeMoveDrag(
    frameDelta: carry.frames,
    targetLayerId: _seatOf(of, _row(of, synced: carry.ontoSynced)),
  );
  of.s.rangeMove.endFrameRangeMoveDrag();
}

/// What [carry] leaves — by the cut's span, or [onTheTrack] by the track's
/// band, with the playhead in the track's first cut where [elsewhere]: the
/// pictures, the band, the blocks, and the pill.
Map<String, Object?> _after(
  _Carry carry, {
  required bool second,
  required bool onTheTrack,
  bool elsewhere = false,
}) {
  final of = _rows(second: second);
  final layers = of.s.requireActiveCut.layers;
  cursorNotices.clear();
  if (elsewhere) {
    of.s.selectCut(of.s.activeTrack.cuts.first.id);
  }
  (onTheTrack ? _onTheTrack : _inTheCut)(of, carry);
  final band = _band(of, onTheTrack: onTheTrack);
  if (elsewhere) {
    of.s.selectCut(of.cut);
  }
  return {
    'shown': _shown(of),
    'band': band,
    'blocks moved': of.s.requireActiveCut.layers != layers,
    'pill': cursorNotices.message,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final carries = <String, _Carry>{
    'the conte\'s panel onto its synced row, two frames on (F-546)': (
      fromSynced: false,
      from: 0,
      ontoSynced: true,
      frames: 2,
    ),
    'the conte\'s panel onto its synced row, on its frames (F-330)': (
      fromSynced: false,
      from: 2,
      ontoSynced: true,
      frames: 0,
    ),
    'the synced row\'s block along it (I-166)': (
      fromSynced: true,
      from: 0,
      ontoSynced: true,
      frames: 2,
    ),
    'the synced row\'s block down onto the conte (F-330)': (
      fromSynced: true,
      from: 2,
      ontoSynced: false,
      frames: 0,
    ),
  };

  // Where the rows are, and whether the playhead stands in another cut
  // while the panels' band carries them.
  final places = {
    'the track\'s first cut': (second: false, elsewhere: false),
    'a cut after the first': (second: true, elsewhere: false),
    'a cut after the first, standing in the first': (
      second: true,
      elsewhere: true,
    ),
  };
  for (final MapEntry(key: where, value: (:second, :elsewhere))
      in places.entries) {
    group('in $where', () {
      for (final MapEntry(key: name, value: carry) in carries.entries) {
        test('🎯$name: on the panels\' band as in the cut\'s span', () {
          final expected = _after(carry, second: second, onTheTrack: false);
          expect(
            expected['shown'],
            isNot(_shown(_rows(second: second))),
            reason: '⛔전제: the cut\'s span traded',
          );
          expect(
            expected['blocks moved'],
            isFalse,
            reason: '⛔전제: and moved no block',
          );

          expect(
            _after(
              carry,
              second: second,
              onTheTrack: true,
              elsewhere: elsewhere,
            ),
            expected,
          );
        });
      }

      test('🎯the synced row\'s block that trades nothing moves nothing and '
          'says to edit the owner — on the panels\' band as in the cut\'s '
          'span', () {
        const carry = (fromSynced: true, from: 0, ontoSynced: true, frames: 1);
        final expected = _after(carry, second: second, onTheTrack: false);
        expect(
          expected['shown'],
          _shown(_rows(second: second)),
          reason: '⛔전제: the cut\'s span traded nothing',
        );
        expect(
          expected['pill'],
          AppText.strings.noticeEditAttachOwner,
          reason: '⛔전제: and said so',
        );

        expect(
          _after(
            carry,
            second: second,
            onTheTrack: true,
            elsewhere: elsewhere,
          ),
          expected,
        );
      });
    });
  }
}
