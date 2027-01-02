import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_layer_resolve.dart'
    show isSyncedAttachedLayer;
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;

import '../../helpers/a_session_of_painted_rows.dart';

/// 저장 2027-01-01 (card inner-layers-are-proven-from-every-side): a conte's
/// panel carried to another cut writes the conte and then the row synced on
/// it, in one step. The pass that mirrors had given that row a cel for each
/// of the conte's by then, and — the row linked with one of another cut —
/// the write read them as what the other had been given. ↩️They were left in
/// the bank, and the undo of the step left them there too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Cut cutOf(EditorSessionManager s, CutId id) =>
      s.activeTrack.cuts.firstWhere((cut) => cut.id == id);

  Layer conteOf(EditorSessionManager s, CutId id) => cutOf(s, id).layers
      .firstWhere((row) => row.kind == LayerKind.storyboard);

  List<Layer> ridersOf(EditorSessionManager s, CutId id) => [
    for (final row in cutOf(s, id).layers)
      if (row.attachedToLayerId == conteOf(s, id).id) row,
  ];

  /// Two cuts linked with each other, each a conte of three panels and a row
  /// synced on it, and a third cut with such rows of its own. The second of
  /// the two shows the first's panels on 0 and 2 about one of its own: a
  /// panel the other cut shows too goes nowhere.
  ({EditorSessionManager s, List<CutId> cuts}) threeCuts() {
    final cuts = <CutId>[];
    final s = sessionOf((s) {
      mirrorsOn(s, conteRow(s, [2, 4]), 1);
      cuts.add(s.requireActiveCut.id);
      s.cutVerbs.createLinkedCutFromActiveCut();
      cuts.add(s.requireActiveCut.id);
      final (shown, there) = (
        conteOf(s, cuts.first).timeline,
        conteOf(s, cuts.last),
      );
      UpdateLayerTimelineCommand(
        repository: s.repository,
        before: there,
        after: there.copyWith(
          timeline: {
            0: shown[0]!,
            2: there.timeline[0]!.copyWith(length: 2),
            4: shown[2]!.copyWith(length: 20),
          },
        ),
      ).execute();
      s.cutVerbs.createCut();
      mirrorsOn(s, conteRow(s, [2]), 1);
      cuts.add(s.requireActiveCut.id);
    });
    final registry = s.repository.requireProject().linkRegistry;
    for (final id in cuts.take(2)) {
      for (final rider in ridersOf(s, id)) {
        expect(
          registry.isLinked(cutId: id, layerId: rider.id),
          isTrue,
          reason: '⛔premise',
        );
      }
    }
    return (s: s, cuts: cuts);
  }

  /// The panel on [at] of cut [from]'s conte, carried by the track's band
  /// onto the head of cut [to].
  void carry(
    EditorSessionManager s, {
    required CutId from,
    required int at,
    required CutId to,
  }) {
    final length = conteOf(s, from).timeline[at]!.length!;
    final track = s.activeTrack.id;
    int frameOf(CutId cut, int frame) => conteRowGlobalFrameOf(
      s.projectSettings
          .axisForTrack(track)
          .entries
          .firstWhere((entry) => entry.cut.id == cut),
      frame,
    );
    final row = LayerRowAddress(trackConteRowId(track));
    final start = frameOf(from, at);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: row,
      rows: [row],
      startFrame: start,
      endFrameExclusive: start + length,
    );
    expect(
      s.rangeMove.beginTrackRangeMoveDrag(row.layerId),
      isTrue,
      reason: '⛔premise: the band takes the press',
    );
    s.rangeMove
      ..updateFrameRangeMoveDrag(
        frameDelta: frameOf(to, 2) - start,
        targetLayerId: row.layerId,
      )
      ..endFrameRangeMoveDrag();
  }

  for (final (from, to, where) in const [
    (0, 2, 'a cut of its own'),
    (1, 2, 'a cut of its own, from the later'),
  ]) {
    test('🚨a panel moved to $where leaves no cel without a picture of the '
        'conte on the row synced on it, and its undo none', () {
      final (:s, :cuts) = threeCuts();
      s.selectCut(cuts[from]);
      final was = [for (final id in cuts) cutOf(s, id).layers];

      carry(s, from: cuts[from], at: from == 0 ? 4 : 2, to: cuts[to]);

      expect(cutOf(s, cuts[from]).layers, isNot(was[from]), reason: '⛔live');
      final linked = [for (final id in cuts.take(2)) ridersOf(s, id)];
      for (final (n, rider) in linked.first.indexed) {
        final pair = [rider, linked.last[n]];
        final mirrors = {
          for (final row in pair)
            for (final cel in conteOf(s, cuts[from]).frames)
              ?row.baseFrameLinks[cel.id],
        };
        for (final row in pair) {
          final cels = [for (final cel in row.frames) cel.id];
          expect(cels, isNotEmpty, reason: '⛔premise');
          expect(cels.toSet(), hasLength(cels.length));
          expect(
            cels.toSet().difference(mirrors),
            isEmpty,
            reason: '${row.id}: each mirrors a cel the conte still has',
          );
        }
      }
      s.historyManager.undo();
      expect([for (final id in cuts) cutOf(s, id).layers], was);
    });
  }

  // The same, asked of the one write: a panel moved within a step is a cel
  // the conte is given and let go of again before the row on it is written.
  test('🚨a write of the row synced on a conte leaves no cel it was given for '
      'a panel the conte has let go of since, and its undo none', () {
    final (:s, :cuts) = threeCuts();
    final id = cuts.first;
    Layer rider() => ridersOf(s, id).firstWhere(isSyncedAttachedLayer);
    void writeConte(Layer after) => UpdateLayerTimelineCommand(
      repository: s.repository,
      before: conteOf(s, id),
      after: after,
    ).execute();

    final before = rider();
    final conte = conteOf(s, id);
    final brought = Frame(id: const FrameId('brought'), duration: 1);
    writeConte(
      conte.copyWith(
        frames: [...conte.frames, brought],
        timeline: {
          ...conte.timeline,
          40: TimelineExposure.drawing(brought.id, length: 2),
        },
      ),
    );
    final given = rider().baseFrameLinks[brought.id];
    expect(given, isNotNull, reason: '⛔premise: the row is given its cel');
    expect(before.frameById(given!), isNull, reason: '⛔premise: in the step');
    writeConte(conte);

    final own = Frame(id: const FrameId('own'), duration: 1);
    final command = UpdateLayerTimelineCommand(
      repository: s.repository,
      before: before,
      after: before.copyWith(frames: [...before.frames, own]),
    )..execute();
    expect(rider().frameById(own.id), isNotNull, reason: '⛔live');
    expect(rider().frameById(given), isNull);

    command.undo();
    expect(rider().frames, before.frames);
  });
}
