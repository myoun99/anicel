import '../editing/cut_deletion_helpers.dart';
import '../editing/editing_session_state.dart';
import '../editing/links_without_cuts.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/track_id.dart';
import '../brush_frame_store.dart';
import '../command.dart';
import '../project_lookup.dart';
import '../project_repository.dart';
import '../project_tree_editor.dart';
import 'cut_insertion.dart' show projectWithCutTakenOut;
import 'transitions_ride_the_cuts.dart';

class DeleteCutCommand implements Command {
  DeleteCutCommand({
    required this.repository,
    required this.editingSession,
    required this.cutId,
    this.brushFrameStore,
    this.sheetInkStores = const [],
  });

  final ProjectRepository repository;
  final EditingSessionState editingSession;
  final CutId cutId;

  /// Needed when the deleted cut holds a CANONICAL link member: the
  /// surviving member promotes and the cels re-key onto it.
  final BrushFrameStore? brushFrameStore;

  /// Needed when the deleted cut is a 동기컷's canonical: its sheets'
  /// handwriting moves to the cut that takes the sync over
  /// ([moveSheetInk]).
  final List<BrushFrameStore> sheetInkStores;

  // R28 #14: the replacement-cut inputs are gone. Deleting the only cut
  // empties the track instead of conjuring a stand-in.

  Cut? _deletedCut;
  TrackId? _originalTrackId;
  int? _originalIndex;
  CutId? _previousActiveCutId;
  LayerLinkRegistry? _registryBefore;
  LinksLeft? _swept;
  List<CelRekey> get _rekeys => _swept?.rekeys ?? const [];
  List<SheetInkMove> get _inkMoves => _swept?.inkMoves ?? const [];
  bool _hasExecuted = false;

  /// ⑱'s two undo anchors: the neighbour whose leading gap grew, and the
  /// movie's trailing gap. Both are restored to the exact numbers they held,
  /// never by subtracting back — an edit in between would make arithmetic
  /// undo the wrong thing.
  CutId? _absorbedByCutId;
  int? _absorbedGapBefore;
  int? _trailingFramesBefore;

  @override
  String get description => 'Delete cut $cutId';

  late final TransitionsRideTheCuts _ride = TransitionsRideTheCuts(repository);

  @override
  void execute() => _ride.carry(_execute);

  @override
  void undo() => _ride.carryBack(_undo);

  void _execute() {
    final project = repository.requireProject();
    final location = requireCutPosition(project, cutId);
    final previousActiveCutId = editingSession.activeCutId;
    final isDeletingActiveCut = previousActiveCutId == cutId;
    final fallbackDecision = isDeletingActiveCut
        ? cutDeletionFallbackFor(project, deletingCutId: cutId)
        : null;

    // ⑱: what the cut leaves behind. Measured BEFORE anything moves.
    final hole = cutDeletionHoleFor(project, deletingCutId: cutId);
    final absorbedByCutId = hole.absorbedByCutId;

    _previousActiveCutId = previousActiveCutId;
    _originalTrackId = location.trackId;
    _originalIndex = location.cutIndex;
    _absorbedByCutId = absorbedByCutId;
    _absorbedGapBefore = absorbedByCutId == null
        ? null
        : requireCut(project, absorbedByCutId).leadingGapFrames;
    _trailingFramesBefore = project.trailingFrames;
    // 링크 정리 BEFORE the cut leaves ([linksWithoutCuts]).
    if (_registryBefore == null) {
      _registryBefore = project.linkRegistry;
      _swept = linksWithoutCuts(project, {cutId});
    }
    final swept = _swept!;
    if (_rekeys.isNotEmpty) {
      brushFrameStore?.rekeyFrames(_rekeys);
    }
    moveSheetInk(sheetInkStores, _inkMoves);
    _deletedCut = location.cut;
    // ONE write, as a cut goes in ([CutInsertion]). ↩️It was four, and
    // every write settles the whole project — between the removal and the
    // gap, with every cut after this one standing earlier.
    repository.updateProject((current) {
      final left = projectWithCutTakenOut(
        current.copyWith(linkRegistry: swept.registry),
        cutId: cutId,
        // ⑱: the removal itself is a list operation, so the frames the cut
        // held have to be handed to something or every cut after it slides
        // earlier.
        gaps: {?absorbedByCutId: (_absorbedGapBefore ?? 0) + hole.frames},
      );
      // …and the movie's END LINE does not move either — one rule for the
      // last cut of a track, the last track, and neither.
      return left.copyWith(
        trailingFrames: trailingFramesHoldingTheEnd(
          before: project,
          after: left,
        ),
      );
    });

    if (!isDeletingActiveCut) {
      _hasExecuted = true;
      return;
    }

    switch (fallbackDecision!.kind) {
      case CutDeletionFallbackKind.useExistingCut:
        editingSession.setActiveCutId(fallbackDecision.cutId);
      // R28 #14: the track simply empties. No replacement cut is created
      // and nothing is active — the same state a storyboard gap parks in.
      case CutDeletionFallbackKind.emptyTrack:
        editingSession.setActiveCutId(null);
    }

    _hasExecuted = true;
  }

  void _undo() {
    final deletedCut = _deletedCut;
    final originalTrackId = _originalTrackId;
    final originalIndex = _originalIndex;
    final previousActiveCutId = _previousActiveCutId;
    if (!_hasExecuted ||
        deletedCut == null ||
        originalTrackId == null ||
        originalIndex == null ||
        previousActiveCutId == null) {
      throw StateError('Command has not been executed.');
    }

    if (_rekeys.isNotEmpty) {
      brushFrameStore?.rekeyFrames([
        for (final (from, to) in _rekeys) (to, from),
      ]);
    }
    moveSheetInk(sheetInkStores, sheetInkMovesBack(_inkMoves));
    // ⑱ backwards, in one write as it went: the cut back where it stood,
    // the neighbour giving the hole back, the movie's tail and the link
    // table as they were.
    repository.updateProject(
      (current) => updateTrackById(
        current,
        originalTrackId,
        (track) => track.copyWith(
          cuts: [
            for (final cut in track.cuts)
              if (cut.id == _absorbedByCutId)
                cut.copyWith(leadingGapFrames: _absorbedGapBefore)
              else
                cut,
          ]..insert(originalIndex, deletedCut),
        ),
      )!.copyWith(
        trailingFrames: _trailingFramesBefore,
        linkRegistry: _registryBefore,
      ),
    );
    editingSession.setActiveCutId(previousActiveCutId);
  }
}
