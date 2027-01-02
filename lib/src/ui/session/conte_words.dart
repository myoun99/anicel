import '../../models/cel_rekey.dart' show CelPictureMove, everyCelGivesOnce;
import '../../models/conte_group.dart' show contePanelsOf;
import '../../models/cut_id.dart';
import '../../models/exposure_memo.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/storyboard_coverage.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track_conte_row.dart' show trackConteRowId;
import '../../models/track_conte_words_row.dart';
import '../../models/track_id.dart';
import '../../services/command.dart' show Command, oneStepOf;
import '../../services/commands/update_exposure_memo_command.dart';
import '../storyboard_layer_policy.dart';
import 'project_settings.dart';
import 'session_roles.dart';

/// THE CONTE'S WORDS — what a track's words row (I-219) holds under a press,
/// and what writes them: the conte sheet's content column and that row alike.
///
/// 🗣️유저 2026-12-14 (card the-memo-row-takes-selection-range-verbs):
/// 「나중엔 메모행도 선택범위관련 동작 작동하게하고싶음」.
///
/// The row shows the conte's panels and holds what is written on them, as a
/// SYNCED attach row shows its base's blocks and holds the pictures in them
/// (`isSyncedAttachedLayer`) — so its verbs are that row's, said of words: a
/// delete empties them (H101-Q1) and leaves the panels, and what is a
/// block's TIME is the conte's own to change.
class ConteWords {
  ConteWords({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ProjectSettings projectSettings,
    required ChangeSink changes,
  }) : _project = project,
       _selection = selection,
       _projectSettings = projectSettings,
       _changes = changes;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ProjectSettings _projectSettings;
  final ChangeSink _changes;

  /// The blocks of [trackId]'s words row.
  List<ConteWordsBlock> blocksOn(TrackId trackId) =>
      conteWordsBlocksOn(_projectSettings.axisForTrack(trackId).entries);

  /// The words block the storyboard stands on: the conte panel under the
  /// playhead, where the row stood on is a track's words row — what its Edit
  /// button and a double click on the block open. Null off that row, in a
  /// gap and where no panel stands there (F-105: 「편집 버튼은 빈 칸에서
  /// 꺼진다」).
  ConteWordsBlock? get stoodOn {
    final row = _selection.storyboardStandingRow;
    final trackId = row is LayerRowAddress
        ? trackIdOfConteWordsRow(row.layerId)
        : null;
    return trackId == null
        ? null
        : conteWordsBlockAt(
            blocksOn(trackId),
            _selection.editingGlobalFrame,
          );
  }

  /// The words blocks a span on [trackId]'s row means, in their order: the
  /// one shown at [from], then every one starting after it and before
  /// [until] — to the row's end, with no selection. The blocks a synced
  /// row's cut and paste mean by the same span (`celsOfBlocksIn`).
  List<ConteWordsBlock> meantBy(
    TrackId trackId, {
    required int from,
    int? until,
  }) => [
    for (final block in blocksOn(trackId))
      if (block.endFrameExclusive > from &&
          (until == null || block.startFrame < until))
        block,
  ];

  /// The words blocks THE band holds, where it swept the row — none with no
  /// band.
  List<ConteWordsBlock> get underTheBand {
    final band = _selection.trackFrameRangeSelection.value;
    return band == null ||
            !band.coversRow(LayerRowAddress(trackConteWordsRowId(band.trackId)))
        ? const []
        : meantBy(
            band.trackId,
            from: band.startFrame,
            until: band.endFrameExclusive,
          );
  }

  /// The words blocks a copy takes the words of: the band's, or with no
  /// band the one stood on. None under a band that holds the conte row too:
  /// the panels it takes there bring their words with them, the words being
  /// the panel's own.
  List<ConteWordsBlock> get taken {
    final band = _selection.trackFrameRangeSelection.value;
    if (band == null) {
      return _selection.frameRangeSelection.value == null
          ? [?stoodOn]
          : const [];
    }
    return band.coversRow(LayerRowAddress(trackConteRowId(band.trackId)))
        ? const []
        : underTheBand;
  }

  /// [layerId]'s words row as a row a press stands on: one holding no cels,
  /// as the track's transition row is — null for every other id.
  static Layer? rowOf(LayerId layerId) =>
      trackIdOfConteWordsRow(layerId) == null
      ? null
      : Layer(
          id: layerId,
          name: '',
          kind: LayerKind.transition,
          frames: const [],
        );

  /// Writes the words of a conte cell, undoably.
  ///
  /// A cell is a panel of the cut's storyboard row, so the text lands on the
  /// exposure that OPENS it — block-owned like the inbetween dots, which is
  /// what lets it ride every move and copy with no re-indexing. In a cut with
  /// no storyboard row it does nothing: there is no block to hang it on, and
  /// the paper gives the cut one first (F-776).
  void write({
    required CutId cutId,
    required int cellIndex,
    required String words,
  }) {
    if (_writing(cutId, cellIndex, words) case final command?) {
      _project.historyManager.execute(command);
      _changes.notifyChanged();
    }
  }

  /// Writes each block its words, in one undo step named [description] — the
  /// press they are part of says the change.
  void writeEach(
    Iterable<(ConteWordsBlock, String)> written, {
    required String description,
  }) => _project.historyManager.runAsOneStep(description, () {
    for (final (block, words) in written) {
      if (_writing(block.cutId, block.cellIndex, words) case final command?) {
        _project.historyManager.execute(command);
      }
    }
  });

  /// Takes the words off [blocks], as [writeEach] writes them.
  void empty(Iterable<ConteWordsBlock> blocks, {required String description}) =>
      writeEach([
        for (final block in blocks) (block, ''),
      ], description: description);

  /// What lands [moves], a trade among [trackId]'s blocks
  /// ([conteWordsTraded]) — null where they change nothing written there.
  Command? trading(TrackId trackId, List<CelPictureMove> moves) {
    if (!everyCelGivesOnce(moves, bankOf: (row) => row)) {
      return null;
    }
    final traded = conteWordsTraded(
      blocksOn(trackId),
      moves,
      trackId: trackId,
    );
    return oneStepOf('Move words', [
      for (final block in traded)
        ?_writing(block.cutId, block.cellIndex, block.words),
    ]);
  }

  /// The write that puts [words] on a cell's panel — null where no panel
  /// is there to hold them, and where it says them already.
  Command? _writing(CutId cutId, int cellIndex, String words) {
    final cut = _project.cutById(cutId);
    final layer = cut == null ? null : storyboardLayerForCut(cut);
    if (cut == null || layer == null) {
      return null;
    }
    final cells = contePanelsOf(cut);
    if (cellIndex < 0 || cellIndex >= cells.length) {
      return null;
    }
    // The cell counts the conte's frames; the row's keys count the cut's
    // (F-227: an arriving O.L's のりしろ comes first).
    final blockStart =
        storyboardConteStart(layer.timeline) + cells[cellIndex].startIndex;
    final entry = layer.timeline[blockStart];
    if (entry == null || !entry.isDrawing || entry.ghost) {
      return null;
    }
    final memo = (entry.memo ?? const ExposureMemo.empty()).copyWith(
      actionMemo: words,
    );
    final next = memo.isEmpty ? null : memo;
    return entry.memo == next
        ? null
        : UpdateExposureMemoCommand(
            repository: _project.repository,
            cutId: cutId,
            layerId: layer.id,
            blockStartIndex: blockStart,
            memo: next,
          );
  }
}
