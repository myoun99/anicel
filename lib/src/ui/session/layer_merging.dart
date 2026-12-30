import '../../models/bitmap_surface.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart' show EffectId;
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart' show LayerLinkRegistry;
import '../../services/commands/set_cuts_layers_command.dart';
import '../../services/editing/fx_bake_plan.dart';
import '../../services/editing/layer_merge_plan.dart';
import '../../services/import/raster_cel_import.dart' show bakeCelSurface;
import '../../services/project_lookup.dart' show cutWritingRow;
import 'independent_clip_mint.dart' show copyBakedPictures;
import 'layer_verbs.dart';
import 'range_selections.dart';
import 'render_caches.dart';
import 'row_selection.dart';
import 'session_roles.dart';

/// A press of MERGE as the session asks it and lands it (I-78): what it
/// makes of the selected rows ([planLayerMerge]) or of the band's blocks
/// ([planBlockMerge]), each picture laid on its new cel, and the rows made
/// what it planned — and a press of an fx group's RASTERIZE (I-120,
/// [planFxBake]), whose pictures are baked and laid as a merge's are.
///
/// The pictures are drawn by the press between the two: a frame of the cut
/// drawn is a picture of the screen, and that is the UI's
/// (`mergeSelectionSubject`), as a rasterize's is (`rasterizeReferenceRows`).
class LayerMerging {
  LayerMerging({
    required ProjectAccess project,
    required ChangeSink changes,
    required FrameIds frameIds,
    required RenderCaches renderCaches,
    required RowSelection rowSelection,
    required RangeSelections rangeSelections,
    required LayerVerbs layerVerbs,
  }) : _project = project,
       _changes = changes,
       _frameIds = frameIds,
       _renderCaches = renderCaches,
       _rowSelection = rowSelection,
       _rangeSelections = rangeSelections,
       _layerVerbs = layerVerbs;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final RenderCaches _renderCaches;
  final RowSelection _rowSelection;
  final RangeSelections _rangeSelections;
  final LayerVerbs _layerVerbs;

  /// Whether MERGE takes anything of the active cut's selected rows — the
  /// rows rung's light, from the taking [planOfSelection] plans from.
  bool get mergesSelection => _takingOfSelection() != null;

  /// Whether MERGE takes anything of the band's blocks — the frame axis's
  /// light, from the takings [planOfBand] plans from.
  bool get mergesBand => _takingsOfBand().isNotEmpty;

  bool _isLinked(Layer row) => _layerVerbs.isLayerLinked(row.id);

  LayerMergeTakings? _takingOfSelection() =>
      switch (_project.activeCutOrNull) {
        null => null,
        final cut => takeRowsToMergeAcross(
          project: _project.repository.requireProject(),
          cutId: cut.id,
          selected: {..._rowSelection.selectedLayerIds},
        ),
      };

  /// The blocks the band holds of the rows whose timing is their own, as
  /// the comma reads them ([RangeSelections.selectionBlockStartsByLayer]) —
  /// each cut's taken of that cut, the cut writing its rows
  /// ([cutWritingRow]), stood in or not.
  ///
  /// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록
  /// 선택범위작동하게 … 싹 다」) with I-78-Q21 (10-30: 「콘티 행도 블록
  /// 병합된다 — 그 컷의 그 행만」): a band over two cuts' conte merges each
  /// cut's blocks in that cut, wherever the playhead stands (CLAUDE.md
  /// 절대명령 2). ↩️The active cut's was asked of every row: MERGE over a
  /// band on another cut's panels was dark (🧪measured 2026-12-02, the
  /// playhead put in cut one by the ruler), and one over two cuts merged
  /// the playhead's cut's blocks alone.
  List<BlockMergeTaking> _takingsOfBand() {
    final starts = _rangeSelections.selectionBlockStartsByLayer();
    if (starts == null) {
      return const [];
    }
    final project = _project.repository.requireProject();
    final standing = _project.activeCutOrNull?.id;
    final cuts = {
      for (final row in starts.keys)
        ?cutWritingRow(project, row, standing: standing),
    };
    return [
      for (final id in cuts)
        if (_project.cutById(id) case final cut?)
          ?takeBlocksToMerge(
            cut: cut,
            blockStarts: starts,
            isLinked: _isLinked,
          ),
    ];
  }

  /// What MERGE makes of the active cut's selected rows — null where it
  /// merges nothing.
  LayerMergePlan? planOfSelection() {
    final taking = _takingOfSelection();
    if (taking == null) {
      return null;
    }
    return planLayerMerge(
      taking,
      readsOf: _readsOf,
      mintFrameId: _frameIds.mintFrameId,
      reach: _project.repository.requireProject().pasteboardReach,
    );
  }

  /// How [cut]'s cels are read by a bake: what each holds, and where its
  /// ink lies.
  CelReads _readsOf(Cut cut) {
    final store = _renderCaches.brushFrameStore;
    return (
      revisionOf: (layerId, pictureId) => store.sourceRevisionOf(
        _project.brushFrameKeyForCut(cut, layerId, pictureId),
      ),
      inkOf: (row, cel) => _renderCaches.celContentBounds(cut, row, cel),
    );
  }

  /// The frames RASTERIZE in [rowId]'s group header for [effectId] — the
  /// transform's, where null — bakes over [band] (every frame its row
  /// draws, where none scopes it), or null where it bakes nothing: its
  /// light, from the taking [planOfFx] plans from (I-120 round ②).
  BakedFrames? fxFramesBaked(
    LayerId rowId,
    EffectId? effectId, {
    BakedFrames? band,
  }) => _takingOfFx(rowId, effectId, band)?.framesBaked;

  FxBakeTaking? _takingOfFx(
    LayerId rowId,
    EffectId? effectId, [
    BakedFrames? band,
  ]) {
    final project = _project.repository.requireProject();
    final cutId = cutWritingRow(
      project,
      rowId,
      standing: _project.activeCutOrNull?.id,
    );
    return cutId == null
        ? null
        : takeFxToBake(
            project: project,
            cutId: cutId,
            rowId: rowId,
            effectId: effectId,
          )?.over(band);
  }

  /// What RASTERIZE scoped to [band] — over every frame, where none does —
  /// makes of [rowId]'s fx [effectId]: null where it bakes nothing.
  FxBakePlan? planOfFx(
    LayerId rowId,
    EffectId? effectId, {
    BakedFrames? band,
  }) => switch (_takingOfFx(rowId, effectId, band)) {
    null => null,
    final taking => planFxBake(
      taking,
      readsOf: _readsOf,
      mintFrameId: _frameIds.mintFrameId,
    ),
  };

  /// The row [plan] bakes made what it planned in every cut it is used in,
  /// in ONE undo step, and the pictures it copies copied to their new cels
  /// ([FxBakePlan.copies]) — or nothing, when one of its cuts has changed
  /// since it was planned.
  bool landFx(FxBakePlan plan) {
    if (!_landsAcross(
      [(cut: plan.cut, layers: plan.layers), ...plan.others],
      _project.repository.requireProject().linkRegistry,
      'Rasterize fx',
    )) {
      return false;
    }
    for (final (:cut, :row, :minted) in plan.copies) {
      copyBakedPictures(
        project: _project,
        store: _renderCaches.brushFrameStore,
        minted: minted,
        from: (cut: cut, row: row),
        to: (cut: cut, row: row),
      );
    }
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
    return true;
  }

  /// The rows riding [layerId] of [cutId] a reference RASTERIZE bakes with
  /// it ([takeReferenceRiders]) — every use whose cels take the picture
  /// where it shows it ([ReferenceMoveCarried.bakes]); null where none
  /// draws pictures of its own, or the row shows no file. Asked before the
  /// row lets go: what the riders are drawn wearing is its move.
  ReferenceRidersTaking? referenceRidersOf(CutId cutId, LayerId layerId) {
    final way = _project.cutCommandCoordinator.referenceCarriedOf(
      cutId: cutId,
      layerId: layerId,
    );
    if (way == null) {
      return null;
    }
    return takeReferenceRiders(
      project: _project.repository.requireProject(),
      uses: [
        for (final (:use, track: _, :asShown) in way.uses)
          if (asShown) (cutId: use.cut.id, layerId: use.layer.id),
      ],
      readsOf: _readsOf,
    );
  }

  /// What a reference RASTERIZE that has let its row go makes of the rows
  /// [taking] took riding it ([planReferenceRiders]).
  ReferenceRidersPlan planOfReferenceRiders(ReferenceRidersTaking taking) =>
      planReferenceRiders(
        taking,
        after: _project.repository.requireProject(),
        readsOf: _readsOf,
        mintFrameId: _frameIds.mintFrameId,
      );

  /// The riders [plan] bakes made what it planned, each in the cut it
  /// rides in, as ONE undo step — the press folds it into its own — or
  /// nothing, when one of them is no longer there.
  void landReferenceRiders(ReferenceRidersPlan plan) {
    final layers = <CutId, ({Cut cut, List<Layer> layers})>{};
    for (final (:cut, :row) in plan.rows) {
      final now = _project.cutById(cut.id);
      // 🔬Not «as it was taken»: the row's own let-go has changed a synced
      // rider already — the write normalized it a mirror cel for each of
      // the row's new cels, empty (`cutWithReconciledAttachedMirrors`;
      // measured 2026-11-11: 1 cel → 14, the rider shown nowhere after a
      // moving paper baked) — and the riders bake those very mirrors'
      // pictures ([SyncedCelIds]). The wait window stands every other edit
      // off.
      if (now == null || now.layers.byId(row.id) == null) {
        return;
      }
      final rows = layers[cut.id]?.layers ?? now.layers;
      layers[cut.id] = (
        cut: now,
        layers: [
          for (final layer in rows)
            if (layer.id == row.id) row else layer,
        ],
      );
    }
    if (!_landsAcross(
      [...layers.values],
      _project.repository.requireProject().linkRegistry,
      'Rasterize layer',
    )) {
      return;
    }
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// What MERGE makes of the band's blocks, one plan for each cut it
  /// merges blocks in — none where it merges none.
  List<BlockMergePlan> planOfBand() => [
    for (final taking in _takingsOfBand())
      planBlockMerge(taking, mintFrameId: _frameIds.mintFrameId),
  ];

  /// [surface] laid as [cut]'s cel [frameId] of [rowId] — as every door
  /// lays a cel it makes ([bakeCelSurface]), ahead of the row that shows
  /// it: the cel is new, so nothing shows it until the merge lands, and a
  /// merge undone leaves it to nobody.
  void layPicture(
    Cut cut,
    LayerId rowId,
    FrameId frameId,
    BitmapSurface surface,
  ) => bakeCelSurface(
    _renderCaches.brushFrameStore,
    _project.brushFrameKeyForCut(cut, rowId, PictureId.first(frameId)),
    surface,
  );

  /// The rows [plan] takes made its one row in every cut it reaches, and
  /// the rows riding it with their new cels — standing on it after; or
  /// nothing, when one of its cuts has changed since it was planned.
  ///
  /// Every cut and the link table as ONE write and ONE undo step
  /// ([SetCutsLayersCommand]).
  bool land(LayerMergePlan plan) {
    if (!_landsAcross(
      [(cut: plan.cut, layers: plan.layers), ...plan.others],
      plan.links,
      'Merge layers',
    )) {
      return false;
    }
    _rowSelection.clearRowSelection();
    _changes.refreshAfterCutCommand(preferredActiveLayerId: plan.result.id);
    _changes.notifyChanged();
    return true;
  }

  /// Each row's blocks [plans] take made one — every cut's as ONE write
  /// and ONE undo step ([_landsAcross]), the band over the blocks they
  /// make; or nothing, when there are none or one of their cuts has changed
  /// since it was planned.
  ///
  /// ↩️The band was let go, as a delete lets it go — then as every cut
  /// command lets it go ([ChangeSink.refreshAfterCutCommand]) — and so the
  /// merge was one of the edits a band did not follow (F-619): it is held
  /// before the write and laid over its blocks after the refresh.
  bool landBlocks(List<BlockMergePlan> plans) {
    final band = _rangeSelections.holdBand(actsOnIt: true);
    if (plans.isEmpty ||
        !_landsAcross(
          [for (final plan in plans) (cut: plan.cut, layers: plan.layers)],
          _project.repository.requireProject().linkRegistry,
          'Merge blocks',
        )) {
      return false;
    }
    _changes.refreshAfterCutCommand();
    band?.follow();
    _changes.notifyChanged();
    return true;
  }

  /// Each of [cuts] written its rows after, and the link table [links], as
  /// ONE write and ONE undo step ([SetCutsLayersCommand]) — none when a cut
  /// is no longer what it was.
  bool _landsAcross(
    List<({Cut cut, List<Layer> layers})> cuts,
    LayerLinkRegistry links,
    String step,
  ) {
    if (cuts.any((each) => _project.cutById(each.cut.id) != each.cut)) {
      return false;
    }
    _project.historyManager.execute(
      SetCutsLayersCommand(
        repository: _project.repository,
        layers: {for (final each in cuts) each.cut.id: each.layers},
        links: links,
        description: step,
      ),
    );
    return true;
  }

}
