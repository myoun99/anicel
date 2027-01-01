import '../../models/attached_layer_resolve.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/timeline_row_address.dart' show CelNodeHeld;
import '../../services/media/media_preset_sync.dart' show blocksShowing;
import '../../services/project_lookup.dart' show celBankLanesOfRow;
import '../storyboard_layer_policy.dart' show ConteWordsBlock;
import 'active_cut_controllers.dart';
import 'conte_words.dart';
import 'session_roles.dart';
import 'lane_verbs.dart';
import 'range_selections.dart';
import 'row_written_by_id.dart';
import 'frame_clipboard.dart';
import 'transition_range_hold.dart';
import 'transitions.dart';

/// The CELL VERBS — deleting the cell under the cursor or the selection,
/// 링크 독립 on the frame axis, and the facts those presses ask — as their
/// own object.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Dry-run before cutting: the rest reads none of it.
/// ↩️The pixel verbs lived here too until I-55 doubled them (2026-10-01);
/// they are `PixelVerbs` now — the two halves shared no member.
class CellVerbs {
  CellVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required ActiveCutControllers controllers,
    required LaneVerbs laneVerbs,
    required RangeSelections rangeSelections,
    required FrameClipboard clipboard,
    required Transitions transitions,
    required ConteWords conteWords,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _controllers = controllers,
       _laneVerbs = laneVerbs,
       _rangeSelections = rangeSelections,
       _clipboard = clipboard,
       _transitions = transitions,
       _conteWords = conteWords;

  final ConteWords _conteWords;
  final FrameClipboard _clipboard;
  final Transitions _transitions;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final ActiveCutControllers _controllers;
  final LaneVerbs _laneVerbs;
  final RangeSelections _rangeSelections;

  bool get hasActiveNonNegativeCell {
    return _selection.activeLayer != null &&
        _controllers.timelineController.currentFrameIndex >= 0;
  }

  /// The SELECTION-borne rungs of the cell delete, alone (B8): lane keys
  /// under the lane-verb context, or a live selection's real blocks —
  /// either axis. [deleteCellAtCurrentFrame] dispatches both before it ever
  /// asks the active layer, so a caller gated on THIS can hand the press to
  /// that verb without the active-layer rung becoming reachable.
  bool get canDeleteCellForSelection =>
      // A live selection is deletable wherever the playhead stands (UI-R17
      // #2) — its blocks, and the transition spans it holds
      // (transition-row-range-in-the-cut).
      _rangeSelections.selectionBlocksToDeleteByLayer() != null ||
      // 🗣️H101-Q1 (유저 2026-11-30): and the PICTURES of the synced attach
      // rows it sweeps — their blocks are their base's, so that is what a
      // delete takes there ([FrameClipboard.
      // picturesADeleteEmptiesUnderTheBand]).
      _clipboard.picturesADeleteEmptiesUnderTheBand.isNotEmpty ||
      // And the WORDS of the conte's panels on the words row it sweeps, whose
      // blocks are the conte's ([ConteWords]).
      _wordsADeleteEmpties(_conteWords.underTheBand).isNotEmpty ||
      _selectionTransitionStarts != null ||
      // 🚨F-87 (유저 2026-10-18): and the LANES it swept — an fx header's
      // fx, every other lane's keys ([LaneVerbs.bandLanesToDelete]).
      _laneVerbs.bandLanesToDelete.isNotEmpty ||
      // R10 #19: the same rule Add follows — when the subject is a PROPERTY
      // row, Delete removes its keys, not a cel. It also closes a gap the
      // other way round: a live LANE span used to fall through to the cell
      // path and delete the active layer's cel instead of the keys under it.
      // F-87: keys, or a live range naming an fx header (which removes the
      // effect).
      // ↩️Asked after a cell band's claim: a band is the press's subject, so
      // the lane stood on — or the band's own transform tail — answered
      // instead of the rows it swept (the tail took the keys and left the
      // blocks, F-87).
      (!cellSelectionClaimsSubject &&
          _laneVerbs.laneVerbRangeHasSomethingToDelete);

  /// Whether the words row's own delete has words to take: those of the
  /// panel stood on ([ConteWords.stoodOn]).
  bool get canEmptyWordsStoodOn =>
      _wordsADeleteEmpties([?_conteWords.stoodOn]).isNotEmpty;

  void emptyWordsStoodOn() {
    _conteWords.empty(
      _wordsADeleteEmpties([?_conteWords.stoodOn]),
      description: _deleteStep,
    );
    _changes.notifyChanged();
  }

  /// Those of [blocks] with words to take.
  static List<ConteWordsBlock> _wordsADeleteEmpties(
    Iterable<ConteWordsBlock> blocks,
  ) => [
    for (final block in blocks)
      if (block.words.isNotEmpty) block,
  ];

  /// The transition spans THE live selection holds, either axis.
  Map<LayerId, Set<int>>? get _selectionTransitionStarts =>
      _transitions.transitionStartsHeldBy(
        inCut: _selection.frameRangeSelection.value,
        onTrack: _selection.trackFrameRangeSelection.value,
      );

  /// Whether a live CELL band owns the next cell-verb press.
  ///
  /// A band is a subject claim, not a hint: the row the user swept is the
  /// row the verb acts on, and a band holding nothing this verb may touch
  /// makes the press a NO-OP — never a redirect onto whatever row happens
  /// to be active (a cell drag never moves the active layer, so those are
  /// routinely different rows).
  ///
  /// This is what keeps the collector's `null` from meaning two things.
  /// It answers "no band at all"; the collector answers "nothing in the
  /// band is editable". Reading only the collector let a refused band
  /// fall through and delete an unselected row's drawing.
  ///
  /// The track's band over a conte row is a cell band too
  /// ([RangeSelections.cellBandIsLive], I-73-cross-cut-sweep).
  bool get cellSelectionClaimsSubject => _rangeSelections.cellBandIsLive;

  bool get canDeleteCellAtCurrentFrame {
    if (canDeleteCellForSelection) {
      return true;
    }
    // 🚨F-87 (유저 2026-09-12: 「트랜스폼 헤더에 서있으면 … 키가 없을때
    // 삭제하면 레이어의 프레임이 삭제됨. 이런거 없도록」): a LANE row claims
    // the press the way a cell band does — with nothing on it this press may
    // take, the answer is nothing, never the cel of the layer the lane
    // belongs to (R10 #19 made the row its own subject; this rung had not
    // heard).
    if (_laneVerbs.laneVerbRange != null) {
      return false;
    }
    if (cellSelectionClaimsSubject) {
      return false;
    }
    final layer = _selection.activeLayer;
    // The transition row deletes the span its mark SHOWS, on the global row
    // (transition-row-open-in-the-cut) — its cells are a projection, which
    // no cut-local cel verb may read as its own. An O.L's mark is not the
    // cut's to delete (유저 2026-09-26).
    if (layer?.kind == LayerKind.transition) {
      return _transitions.transitionSpanStartEditableInCutAt(
            _controllers.timelineController.currentFrameIndex,
          ) !=
          null;
    }
    // 🗣️H101-Q1 (유저 2026-11-30): 「켠다 — 싱크 행의 지우기 = 그 블록의 그림
    // 비우기」. A SYNCED attach row's blocks are its base's — it holds none
    // of its own to delete — so the press takes the PICTURE out of the
    // block stood on, as a cut there does: lit where that block shows one
    // ([FrameClipboard.picturesADeleteEmptiesStanding]). Free attach rows
    // delete cells like normal (UI-R21 #3).
    // ↩️It was dark there: 「cel removal is out of v1 scope (delete the row
    // or undo the creation) — cells are display material there」, a note of
    // the first attach rows that no one had decided.
    //
    // ↩️SINGLE-CEL (image) rows stood down here too (D22): the covering
    // normalization rebuilt the cel from the same write, so the press only
    // cost a phantom undo entry. F-98 (유저 2026-09-12 · 10-04: 「이미지
    // 레이어도 프레임이 없는 상태는 존재함 … 삭제가능하도록」) gave the row
    // its empty state, and its block deletes by the law every drawing row's
    // does.
    if (layer == null) {
      return false;
    }
    if (isSyncedAttachedLayer(layer)) {
      return _clipboard.picturesADeleteEmptiesStanding.isNotEmpty;
    }

    return _controllers.timelineController.canDeleteCellAt(
      layer: layer,
      frameIndex: _controllers.timelineController.currentFrameIndex,
    );
  }

  void deleteCellAtCurrentFrame() {
    if (_deleteWhatTheBandHolds()) {
      return;
    }
    if (cellSelectionClaimsSubject) {
      // The band holds nothing this verb may delete — that is a no-op,
      // not a licence to edit whatever row is active.
      return;
    }
    // R10 #19: a property row is its own subject — see
    // [canDeleteCellAtCurrentFrame].
    final lane = _laneVerbs.laneVerbRange;
    // F-87: the lane row takes the whole press — an fx header's range removes
    // the effect, other lanes lose their keys, and nothing falls through to
    // the cel below when there is nothing to take.
    // ↩️It was asked before the band: a band's transform tail, or a lane
    // stood on, took the press from the rows the band swept.
    if (lane != null) {
      _laneVerbs.deleteForLaneSelection(lane);
      return;
    }
    final layer = _selection.activeLayer;
    if (layer == null || !canDeleteCellAtCurrentFrame) {
      return;
    }
    if (layer.kind == LayerKind.transition) {
      final start = _transitions.transitionSpanStartEditableInCutAt(
        _controllers.timelineController.currentFrameIndex,
      );
      if (start != null) {
        _transitions.removeTransitionSpanAt(start);
      }
      return;
    }
    if (isSyncedAttachedLayer(layer)) {
      _clipboard.emptyPictures(
        _clipboard.picturesADeleteEmptiesStanding,
        description: _deleteStep,
      );
      _changes.notifyChanged();
      return;
    }

    _controllers.timelineController.deleteCellForLayer(layerId: layer.id);
    _changes.notifyChanged();
  }

  /// The undo step a delete files, standing or swept — the name the
  /// controller gives its own ([TimelineController.deleteBlocksForLayers]).
  static const _deleteStep = 'Delete selected cells';

  /// A live selection routes the delete to EVERY selected block on
  /// EVERY spanned layer (UI-R17 #2/#8) and to the transition spans it
  /// holds, in one composite undo; the leftover selection covers empty
  /// cells so it clears with the delete.
  /// 🚨F-87 (유저 2026-10-18): and to every LANE it swept, as a range over
  /// that lane deletes — 「fx를 넘어서 뭐든 선택된 대상으로」.
  /// 🗣️H101-Q1 (유저 2026-11-30): and to the pictures of the synced attach
  /// rows it swept — read before a block is deleted, off the rows as the
  /// press found them — and to the words of the conte's panels, on the words
  /// row it swept.
  ///
  /// Whether the band held anything — false leaves the press to the row
  /// stood on.
  bool _deleteWhatTheBandHolds() {
    final selectionTargets = _rangeSelections.selectionBlocksToDeleteByLayer();
    final transitionTargets = _selectionTransitionStarts;
    final laneTargets = _laneVerbs.bandLanesToDelete;
    final pictures = _clipboard.picturesADeleteEmptiesUnderTheBand;
    final words = _wordsADeleteEmpties(_conteWords.underTheBand);
    if (selectionTargets == null &&
        transitionTargets == null &&
        laneTargets.isEmpty &&
        pictures.isEmpty &&
        words.isEmpty) {
      return false;
    }
    _project.historyManager.runAsOneStep(_deleteStep, () {
      _clipboard.emptyPictures(pictures, description: _deleteStep);
      _conteWords.empty(words, description: _deleteStep);
      if (selectionTargets != null) {
        _controllers.timelineController.deleteBlocksForLayers(
          selectionTargets,
        );
      }
      if (transitionTargets != null) {
        _transitions.removeTransitionSpans(transitionTargets);
      }
      _laneVerbs.deleteForBandLanes(laneTargets);
    });
    // Whichever axis answered: the leftover span covers empty cells now.
    _selection.clearFrameRangeSelection();
    _selection.clearStoryboardCutSelection();
    _changes.notifyChanged();
    return true;
  }

  /// Whether [deleteCels] of [cels] would take anything.
  bool canDeleteCels(Iterable<CelNodeHeld> cels) {
    final (:blocks, :pictures) = _ofCels(cels);
    return blocks.isNotEmpty || pictures.isNotEmpty;
  }

  /// Deletes each of [cels] itself: every block that shows it, wherever a
  /// row it is on has one ([_rowsHolding]), in one step — 🗣️F-765-Q10 (유저 2027-01-01): 「셀박스가
  /// 원본이고 타임라인에 있는 블록이 그 원본을 배치한것에 가까운 인상」. A
  /// synced attach row's blocks are its base's, and lose the picture it hangs
  /// on them, as a band's do (H101-Q1).
  void deleteCels(Iterable<CelNodeHeld> cels) {
    final (:blocks, :pictures) = _ofCels(cels);
    _project.historyManager.runAsOneStep(_deleteStep, () {
      _clipboard.emptyPictures(pictures, description: _deleteStep);
      _controllers.timelineController.deleteBlocksForLayers(blocks);
    });
    _changes.notifyChanged();
  }

  ({Map<LayerId, List<int>> blocks, Map<LayerId, List<FrameId>> pictures})
  _ofCels(Iterable<CelNodeHeld> cels) {
    final blocks = <LayerId, List<int>>{};
    final pictures = <LayerId, List<FrameId>>{};
    for (final (row: id, :cel, at: _) in cels) {
      for (final row in _rowsHolding(id)) {
        if (isSyncedAttachedLayer(row)) {
          for (final MapEntry(key: row, value: shown)
              in _clipboard.picturesADeleteEmptiesOf(row, cel).entries) {
            (pictures[row] ??= []).addAll(shown);
          }
        } else {
          for (final MapEntry(key: start) in blocksShowing(row, cel)) {
            (blocks[row.id] ??= []).add(start);
          }
        }
      }
    }
    return (blocks: blocks, pictures: pictures);
  }

  /// The rows the cels of the row [id] are on: it, and the rows of its cut
  /// that share its bank ([celBankLanesOfRow]) — the one answer to how far
  /// deleting a cel reaches.
  ///
  /// 🗣️F-765-Q5 (유저 2027-01-01): the cel box is the original, and every
  /// block that lays it out goes with it. ↩️The row it was pressed on alone
  /// was read, and a linked row beside it went on showing the cel (공통
  /// 2027-01-01).
  ///
  /// 🗣️F-765-Q13 (유저 2027-01-01, chat: 「b로하자」): the cuts linked with
  /// this one keep their blocks, and with them the cel. The layer panel
  /// lists the cels laid in the cut stood in ([celsFirstShownIn]), so what
  /// is seen is what goes. ↩️Q12's a, theirs too, stood for an hour.
  /// A synced attach row's picture goes from both: it has no block of its
  /// own, and the picture a delete empties is the one picture the two cuts
  /// show (F-765-Q14, 유저 2027-01-01: 「지금처럼 두 컷에서 함께 비운다」).
  List<Layer> _rowsHolding(LayerId id) {
    final sharing = celBankLanesOfRow(
      _project.repository.requireProject(),
      id,
      standing: _project.activeCutId,
    ).rows;
    return [
      ?_project.rangeLayerById(id),
      for (final row in sharing) ?_project.layerById(row),
    ];
  }

  // --- 링크 독립 (I-45): the frame-axis rung --------------------------------

  /// The runs a frame-axis 링크 독립 press means, one per row.
  ///
  /// ★DELETE'S TARGETS from the same press, read through the same claims
  /// (유저 2026-09-23: 「다른 편집버튼등의 로직 그대로 … 선택안하면
  /// 현재프레임, 선택하면 해당 선택한 소재가 기준」): a LANE row claims the
  /// press and has no cels (F-87) — its keys leave their links beside
  /// ([LaneVerbs.unlinkLaneKeys]); a band means every block it touches on
  /// every row it spans ([RangeSelections.selectionBlocksToDeleteByLayer]); a
  /// band that touches none claims the press with nothing in it; with no
  /// band, the block under the playhead on the active row.
  ///
  /// ⚠️A row's blocks become ONE run, first start to last end — the band is
  /// contiguous, so everything between them is the band's too.
  ///
  /// ↩️F-87: the band is asked before the lane, as the delete asks it — a
  /// band's transform tail, or a lane stood on, left the cels the band
  /// swept out of the press.
  List<UnlinkRun> _unlinkRuns() {
    final byLayer = _rangeSelections.selectionBlocksToDeleteByLayer();
    if (byLayer == null) {
      if (cellSelectionClaimsSubject || _laneVerbs.lanesPressed.isNotEmpty) {
        return const [];
      }
      final layer = _selection.activeLayer;
      if (layer == null || !rowHoldsLinks(layer)) {
        return const [];
      }
      final run = _controllers.timelineController.runAtPlayheadForLayer(
        layer.id,
      );
      return [(layer: layer, index: run.index, count: run.count)];
    }
    final runs = <UnlinkRun>[];
    for (final MapEntry(key: layerId, value: starts) in byLayer.entries) {
      // Found wherever it lives: the starts are commit keys, and a band
      // over two cuts' conte names each cut's (I-73-cross-cut-sweep).
      final layer = _project.rowWrittenById(layerId);
      if (layer == null || !rowHoldsLinks(layer) || starts.isEmpty) {
        continue;
      }
      final first = starts.reduce((a, b) => a < b ? a : b);
      final last = starts.reduce((a, b) => a > b ? a : b);
      final end = last + (layer.timeline[last]?.length ?? 1);
      runs.add((layer: layer, index: first, count: end - first));
    }
    return runs;
  }

  /// Whether the frame axis holds a cel this press would give a copy of its
  /// own, or a key it would take out of its link
  /// ([LaneVerbs.canUnlinkLaneKeys]) — the rung's gate, from the same runs
  /// and lanes its press takes.
  bool get canUnlinkCells =>
      _clipboard.sharedCelsIn(_unlinkRuns()).isNotEmpty ||
      _laneVerbs.canUnlinkLaneKeys;

  /// The cels that press gives a copy of their own, each on its row — the
  /// wait window's measure (`reachesManyBlocks`).
  Iterable<Object> get celsUnlinked sync* {
    for (final MapEntry(key: row, value: cels)
        in _clipboard.sharedCelsIn(_unlinkRuns()).entries) {
      for (final cel in cels) {
        yield (row, cel);
      }
    }
  }

  /// 링크 독립 on the frame axis: the cels ([FrameClipboard.unlinkRuns]) and
  /// the keys ([LaneVerbs.unlinkLaneKeys]) the press covers, one step — a
  /// band over both takes both, as the one Delete does.
  void unlinkCells() => _project.historyManager.runAsOneStep('Unlink', () {
    _clipboard.unlinkRuns(_unlinkRuns());
    _laneVerbs.unlinkLaneKeys();
  });
}
