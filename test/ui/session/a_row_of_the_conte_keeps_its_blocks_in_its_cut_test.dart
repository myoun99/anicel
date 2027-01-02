import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;
import 'package:flutter_test/flutter_test.dart';

/// 🚨THE ROWS OF THE CONTE GROUP KEEP EVERY BLOCK IN THEIR CUT, carried on
/// the timeline or on the conte panel (card
/// a-conte-panel-is-left-past-its-cuts-end, 2027-01-01): what a landing sends
/// back to the row it left has the block there make way, later — and that
/// one went past the cut's end on the one, and into the next cut on the
/// other.
void main() {
  const trackId = TrackId('t');
  const seats = {2: 'high', 1: 'low', 0: 'conte'};

  /// Every row in two: the ones riding at [riding], the conte at [conte].
  Layer rowOf(String cut, int seat, {required int riding, required int conte}) {
    final id = '$cut-${seats[seat]}';
    final second = seat == 0 ? conte : riding;
    return Layer(
      id: LayerId(id),
      name: seats[seat]!,
      kind: LayerKind.storyboard,
      attachedToLayerId: seat == 0 ? null : LayerId('$cut-conte'),
      attachedMode: AttachedMode.free,
      frames: [
        for (final at in [0, second]) Frame(id: FrameId('$id$at'), duration: 1),
      ],
      timeline: {
        0: TimelineExposure.drawing(FrameId('${id}0'), length: second),
        second: TimelineExposure.drawing(
          FrameId('$id$second'),
          length: 24 - second,
        ),
      },
    );
  }

  EditorSessionManager open({int riding = 20, int conte = 4}) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2027),
        tracks: [
          Track(
            id: trackId,
            name: 'V',
            cuts: [
              for (final cut in ['a', 'b'])
                Cut(
                  id: CutId(cut),
                  name: cut,
                  duration: 24,
                  canvasSize: const CanvasSize(width: 64, height: 36),
                  layers: [
                    for (final seat in [0, 1, 2])
                      rowOf(cut, seat, riding: riding, conte: conte),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// Every row of both cuts, as `start: cel×length`.
  Map<String, Map<int, String>> held(EditorSessionManager session) => {
    for (final cut in session.repository.requireProject().tracks.single.cuts)
      for (final row in cut.layers)
        row.id.value: {
          for (final MapEntry(:key, :value) in row.timeline.entries)
            key: '${value.frameId!.value}×${value.length}',
        },
  };

  /// Every row of both cuts tiles its cut; the rows of [cut] hold the cels
  /// [before] had there, and the other cut's are as they were.
  void expectInItsCut(
    EditorSessionManager session,
    String cut,
    Map<String, Map<int, String>> before,
  ) {
    String celOf(String shown) => shown.split('×').first;
    final after = held(session);
    Set<String> celsOf(Map<String, Map<int, String>> rows) => {
      for (final MapEntry(key: row, value: blocks) in rows.entries)
        if (row.startsWith('$cut-'))
          for (final block in blocks.values) celOf(block),
    };
    expect(celsOf(after), celsOf(before));
    for (final MapEntry(key: row, value: blocks) in after.entries) {
      if (!row.startsWith('$cut-')) {
        expect(blocks, before[row], reason: row);
        continue;
      }
      var at = 0;
      for (final MapEntry(key: start, value: block) in blocks.entries) {
        expect(start, at, reason: '$row: $blocks');
        at = start + int.parse(block.split('×').last);
      }
      expect(at, 24, reason: '$row: $blocks');
    }
  }

  /// The blocks of the rows [from] in [cut] standing in [range] carried a
  /// row down and [by] frames along — the last ones, as it is, onto the
  /// block at 4.
  void carry(
    EditorSessionManager session,
    String cut,
    List<int> from, {
    required bool onTheConte,
    ({int start, int end}) range = (start: 20, end: 24),
    int by = -16,
  }) {
    session.selectCut(CutId(cut));
    final move = session.rangeMove;
    if (onTheConte) {
      final entry = session.projectSettings
          .axisForTrack(trackId)
          .entries
          .firstWhere((entry) => entry.cut.id == CutId(cut));
      LayerId seatRow(int seat) => trackConteRowId(trackId, seat: seat);
      final start = conteRowGlobalFrameOf(entry, range.start);
      session.trackFrameRangeSelection.value = TrackFrameRangeSelection(
        trackId: trackId,
        anchorRow: LayerRowAddress(seatRow(from.first)),
        rows: [for (final seat in from) LayerRowAddress(seatRow(seat))],
        startFrame: start,
        endFrameExclusive: start + range.end - range.start,
      );
      expect(move.beginTrackRangeMoveDrag(seatRow(from.first)), isTrue);
      move.updateFrameRangeMoveDrag(
        frameDelta: by,
        targetLayerId: seatRow(from.first - 1),
      );
    } else {
      LayerId row(int seat) => LayerId('$cut-${seats[seat]}');
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: row(from.first),
        startIndex: range.start,
        endIndexExclusive: range.end,
        layerIds: [for (final seat in from) row(seat)],
      );
      expect(move.beginFrameRangeMoveDrag(row(from.first)), isTrue);
      move.updateFrameRangeMoveDrag(
        frameDelta: by,
        targetLayerId: row(from.first - 1),
      );
    }
    move.endFrameRangeMoveDrag();
  }

  for (final cut in ['a', 'b']) {
    for (final onTheConte in [false, true]) {
      final where = onTheConte ? 'on the conte panel' : 'on the timeline';

      test('🎯one row, $where, in the cut $cut', () {
        final session = open();
        final before = held(session);
        carry(session, cut, [1], onTheConte: onTheConte);
        expect(held(session), {
          ...before,
          '$cut-low': {0: '$cut-low0×4', 4: '$cut-conte4×20'},
          '$cut-conte': {0: '$cut-conte0×4', 4: '$cut-low20×20'},
        });
        session.undo();
        expect(held(session), before);
      });

      test('🎯two rows together, $where, in the cut $cut', () {
        final session = open();
        final before = held(session);
        carry(session, cut, [2, 1], onTheConte: onTheConte);
        expectInItsCut(session, cut, before);
        expect(
          held(session)['$cut-high']!.values.map(
            (shown) => shown.split('×').first,
          ),
          unorderedEquals(['$cut-low0', '$cut-conte4', '$cut-high0']),
          reason: 'both blocks landed on go to the row left empty',
        );
        session.undo();
        expect(held(session), before);
      });

      for (final from in [
        [1],
        [2, 1],
      ]) {
        test('🎯a frame longer, ${from.length} row(s) $where in the cut $cut: '
            'what makes way is the cut\'s own', () {
          final session = open(riding: 4, conte: 5);
          final before = held(session);
          carry(
            session,
            cut,
            from,
            onTheConte: onTheConte,
            range: (start: 0, end: 4),
            by: 0,
          );
          expectInItsCut(session, cut, before);
          expect(held(session), isNot(before), reason: 'premise');
          session.undo();
          expect(held(session), before);
        });
      }
    }
  }
}
