import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show conteRowGlobalFrameOf;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// F-136 (유저 2026-09-14) — a cel leaves its bank with the last block that
/// shows it, whichever cut the block is in — of a row edited under the
/// track's band, in a cut not stood in (I-73-cross-cut-sweep). ↩️The rows
/// linked with it were looked for in the cut stood in, where it is not: the
/// bank was taken for its own alone, and the panel went from the other cut
/// too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Cut cutOf(EditorSessionManager s, CutId id) =>
      s.activeTrack.cuts.firstWhere((cut) => cut.id == id);

  Layer conteOf(EditorSessionManager s, CutId id) => cutOf(s, id).layers
      .firstWhere((row) => row.kind == LayerKind.storyboard);

  /// The red of each panel of cut [id]'s conte, by where it starts.
  Map<int, int> panels(EditorSessionManager s, CutId id) {
    final conte = conteOf(s, id);
    return {
      for (final MapEntry(key: start, value: panel) in conte.timeline.entries)
        if (panel.frameId case final cel? when !panel.ghost)
          start: redOf(
            s,
            s.brushFrameKeyForCut(
              cutOf(s, id),
              conte.id,
              PictureId.first(cel),
            ),
          ),
    };
  }

  /// Two cuts linked with each other, their contes showing the same three
  /// panels, on 0, 2 and 4.
  ({EditorSessionManager s, CutId one, CutId two}) linkedCuts() {
    late CutId one;
    late CutId two;
    final s = sessionOf((s) {
      conteRow(s, [2, 4]);
      s.frameVerbs.renameSelectedFrame('other');
      s.selectFrameIndex(4);
      s.frameVerbs.renameSelectedFrame('1');
      one = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      two = s.requireActiveCut.id;
      s.repository.replaceLayer(
        layer: conteOf(s, two).copyWith(
          timeline: {
            for (final MapEntry(:key, :value)
                in conteOf(s, one).timeline.entries)
              if (!value.ghost) key: value,
          },
        ),
      );
    });
    expect(panels(s, two).keys, containsAll([0, 2, 4]), reason: '⛔premise');
    expect(panels(s, one), panels(s, two), reason: '⛔premise');
    return (s: s, one: one, two: two);
  }

  /// The track's band from a frame of one cut to a frame of another.
  void band(
    EditorSessionManager s, {
    required (CutId, int) from,
    required (CutId, int) to,
  }) {
    final track = s.activeTrack.id;
    int frameOf((CutId, int) place) => conteRowGlobalFrameOf(
      s.projectSettings
          .axisForTrack(track)
          .entries
          .firstWhere((entry) => entry.cut.id == place.$1),
      place.$2,
    );
    final row = LayerRowAddress(trackConteRowId(track));
    s.frameRangeSelection.value = null;
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: track,
      anchorRow: row,
      rows: [row],
      startFrame: frameOf(from),
      endFrameExclusive: frameOf(to),
    );
  }

  /// The track's band over the panel on [at] of cut [id].
  void bandOverThePanel(EditorSessionManager s, CutId id, {int at = 2}) =>
      band(s, from: (id, at), to: (id, at + 2));

  final hands = <String, void Function(EditorSessionManager, CutId)>{
    'deleted': (s, cut) {
      bandOverThePanel(s, cut);
      s.cells.deleteCellAtCurrentFrame();
    },
    'cut': (s, cut) {
      bandOverThePanel(s, cut);
      StoryboardToolbarPanelContext(s).cutRun();
    },
    'pasted over': (s, cut) {
      bandOverThePanel(s, cut, at: 0);
      StoryboardToolbarPanelContext(s).copyFrame();
      bandOverThePanel(s, cut);
      StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    },
    'named as another': (s, cut) {
      bandOverThePanel(s, cut);
      final plan = s.blockNaming.plan(s.blockNaming.timelineTargets!, from: 1);
      expect(plan.hasJoins, isTrue, reason: '⛔premise');
      s.blockNaming.apply(plan);
    },
    'swept by an edge': (s, cut) {
      final begun = s.edgeDrag.beginStripRowEdgeDrag(
        cutId: cut,
        layerId: conteOf(s, cut).id,
        blockStartIndex: 4,
        edge: TimelineBlockEdge.start,
      );
      expect(begun, isTrue, reason: '⛔premise');
      s.edgeDrag
        ..updateCutEdgeDrag(-3)
        ..endCutEdgeDrag();
    },
    'swept by its cut\'s edge': (s, cut) {
      final begun = s.edgeDrag.beginCutEdgeDrag(
        cutId: cut,
        edge: TimelineBlockEdge.start,
      );
      expect(begun, isTrue, reason: '⛔premise');
      s.edgeDrag
        ..updateCutEdgeDrag(3)
        ..endCutEdgeDrag();
    },
  };
  for (final MapEntry(key: what, value: hand) in hands.entries) {
    for (final stoodIn in [true, false]) {
      test('🚨a panel $what in a cut ${stoodIn ? '' : 'not '}stood in is in '
          'the cut linked with it as it was', () {
        final (:s, :one, :two) = linkedCuts();
        s.selectCut(stoodIn ? two : one);
        final was = panels(s, one);
        final shown = panels(s, two);

        hand(s, two);

        expect(panels(s, two), isNot(shown), reason: '⛔liveness');
        expect(panels(s, one), was);
        s.historyManager.undo();
        expect(panels(s, one), was);
        expect(panels(s, two), shown);
      });
    }
  }

  test('a press over the contes of both cuts names a picture once, in the '
      'order the two show them', () {
    final (:s, :one, :two) = linkedCuts();
    s.selectCut(one);
    band(s, from: (one, 2), to: (two, 2));

    s.blockNaming.apply(
      s.blockNaming.plan(s.blockNaming.timelineTargets!, from: 1),
    );

    final conte = conteOf(s, two);
    expect(
      [
        for (final at in [2, 4, 0])
          conte.frameById(conte.timeline[at]!.frameId!)!.name,
      ],
      ['1', '2', '3'],
    );
  });

  test('🚨a panel let go of by the one cut and then the other is in the bank '
      'no more', () {
    final (:s, :one, :two) = linkedCuts();
    final swept = conteOf(s, two).timeline[2]!.frameId!;
    bool held(CutId id) => conteOf(s, id).frameById(swept) != null;

    s.selectCut(one);
    bandOverThePanel(s, one);
    s.cells.deleteCellAtCurrentFrame();
    expect(held(one), isTrue, reason: 'the other cut shows it');
    bandOverThePanel(s, two);
    s.cells.deleteCellAtCurrentFrame();
    expect((held(one), held(two)), (false, false));
  });
}
