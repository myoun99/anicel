import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
/// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — and the
/// panels' band is the track's since I-73-cross-cut-sweep ② (12-01): a band
/// over the track's conte rows trades pictures exactly as the cut's own span
/// over the same rows does, by the same code (`PictureTradeScope`).
typedef _Rows = ({EditorSessionManager s, LayerId conte, LayerId mirror});

/// The cut's conte with cels on 0, 2 and 4, and a row synced on it above.
_Rows _rows() {
  late LayerId conte;
  late LayerId mirror;
  final s = sessionOf((s) {
    conte = conteRow(s, [2, 4]);
    mirror = mirrorsOn(s, conte, 1).single;
  });
  return (s: s, conte: conte, mirror: mirror);
}

/// The red every cel of the conte and of its synced row shows.
Map<String, List<int>> _shown(_Rows of) => {
  'conte': [for (final frame in [0, 2, 4]) redAt(of.s, of.conte, frame)],
  'synced': [for (final frame in [0, 2, 4]) redAt(of.s, of.mirror, frame)],
};

/// The conte, or the row synced on it.
LayerId _row(_Rows of, {required bool synced}) =>
    synced ? of.mirror : of.conte;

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
  LayerId seat(bool synced) => trackConteRowId(track, seat: synced ? 1 : 0);
  final held = LayerRowAddress(seat(carry.fromSynced));
  of.s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
    trackId: track,
    anchorRow: held,
    rows: [held],
    startFrame: carry.from,
    endFrameExclusive: carry.from + 2,
  );
  expect(
    of.s.rangeMove.beginTrackRangeMoveDrag(held.layerId),
    isTrue,
    reason: '⛔전제: the band takes the press',
  );
  of.s.rangeMove.updateFrameRangeMoveDrag(
    frameDelta: carry.frames,
    targetLayerId: seat(carry.ontoSynced),
  );
  of.s.rangeMove.endFrameRangeMoveDrag();
}

void main() {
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

  for (final MapEntry(key: name, value: carry) in carries.entries) {
    test('🎯$name: on the panels\' band as in the cut\'s span', () {
      final alone = _rows();
      final before = _shown(alone);
      final layersBefore = alone.s.requireActiveCut.layers;
      _inTheCut(alone, carry);
      final expected = _shown(alone);
      expect(expected, isNot(before), reason: '⛔전제: the cut\'s span traded');
      expect(
        alone.s.requireActiveCut.layers,
        layersBefore,
        reason: '⛔전제: and moved no block',
      );

      final band = _rows();
      final bandLayers = band.s.requireActiveCut.layers;
      _onTheTrack(band, carry);

      expect(_shown(band), expected);
      expect(
        band.s.requireActiveCut.layers,
        bandLayers,
        reason: 'no block moved',
      );
    });
  }
}
