import '../../services/editing/layer_standing_after_change.dart';
import '../../models/attached_layer_mount.dart' show LayerAttachment;
import '../../models/attached_layer_resolve.dart';
import '../../models/attached_placement.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_folder.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/new_row_placement.dart';
import '../../services/commands/cut_command_coordinator.dart'
    show PastedLayer;
import '../../services/commands/link_mirror.dart'
    show deleteLeavesADirectionRow, linkedCutsBeyondItsSync;
import '../../services/commands/row_delete.dart';
import '../../services/wait_window.dart' show drawingsOf;
import '../../services/project_lookup.dart'
    show cutWritingRow, projectLayersAnywhere;
import 'active_cut_controllers.dart';
import 'independent_clip_mint.dart'
    show copyBakedPictures, copyConteHandwriting, givePanelsTheirPictures;
import 'render_caches.dart';
import 'row_selection.dart';
import 'session_roles.dart';
import '../text/place_lines.dart' show linkPartnerLines, syncPartnerLines;

/// The LAYER VERBS — deleting, duplicating, linking and unlinking,
/// renaming and copying a layer, and adding a row above the active one —
/// as their own object. Each is a command over the repository; the
/// session stays the facade that names them.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: nothing of its own and sixteen
/// session members touched; the rest reads it in three places. It names
/// the roles it needs in its constructor.
class LayerVerbs {
  LayerVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required ActiveCutControllers controllers,
    required RenderCaches renderCaches,
    required RowSelection rowSelection,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _controllers = controllers,
       _renderCaches = renderCaches,
       _rowSelection = rowSelection;

  final ProjectAccess _project;
  final SelectionAccess _selection;

  /// The rows a verb on the selection acts on
  /// ([RowSelection.selectedLayerIds]).
  final RowSelection _rowSelection;
  final ChangeSink _changes;
  final ActiveCutControllers _controllers;

  /// Where a duplicate's pictures are.
  final RenderCaches _renderCaches;

  /// The selected rows that name a LAYER this cut may delete (⑨).
  ///
  /// A row's kind decides what the edit DOES, never whether the row could
  /// be selected (뿌리 A) — so lane rows, track rows and the floors' fixed
  /// rows simply contribute nothing here instead of being kept out of the
  /// selection. An fx header row's effect is the delete's other half
  /// (F-476, `EditorSessionManager.effectsToDeleteOfRows`).
  ///
  /// A row another selected row takes along ([rowsHeldBy]) is that row's:
  /// the one that holds it alone is deleted, and takes it along — a folder
  /// what it holds (F-305, 유저 2026-10-06: 「폴더/내용물 선택하고 삭제하는건
  /// 알아서 폴더만 삭제되도록 하는게 로직적으로 깔끔」), a base its attach
  /// rows (F-464, 유저 2026-10-25: 「법 다른거같으니 통일하면서 해결」).
  ///
  /// ↩️Only a folder's rows were left out until F-464. A base selected with
  /// its attach rows BELOW it went first (the delete walks top down), took
  /// them along, and the next delete asked for a row already gone: the
  /// throw skipped the refresh and lost the undo step — 「삭제해도
  /// 반응없음. 다른 레이어 이동하니까 삭제되있음」. Above it they went first,
  /// one by one, which is why that side worked.
  List<LayerId> deletableSelectedLayerIds() =>
      rowsNotTakenAlong(selectedLayerIdsWhere(canDeleteLayer));

  /// [ids] less the rows another of them takes along ([rowsHeldBy]).
  List<LayerId> rowsNotTakenAlong(List<LayerId> ids) {
    final takenAlong = _takenAlongBy(ids);
    return [
      for (final id in ids)
        if (!takenAlong.contains(id)) id,
    ];
  }

  /// What [ids] HOLD besides themselves, as the rail lists them — top
  /// first: every row a folder among them holds (F-305: 「내용물도
  /// 삭제리스트에 보여지게」), and the attach rows and organizer folders that
  /// go with a base (the coordinator's cascade — 「neither can stand
  /// alone」): what a copy of them brings, and the rows a selection names
  /// through them ([rowsNotTakenAlong]). A row named by [ids] itself is not
  /// repeated.
  ///
  /// ↩️A base's attach rows were left out until F-303: the window listed
  /// only what a FOLDER held, so a base went and took rows the list never
  /// showed — and the hand-off stood on one of them ([_standAfterDeleting]).
  /// ↩️The window read this until 11-23, and a delete takes more than its
  /// rows hold — a row's link, a row of a track's conte in every cut: it
  /// asks the delete now ([rowsADeleteTakes]).
  List<Layer> rowsHeldBy(Iterable<LayerId> ids) {
    final named = ids.toSet();
    final takenAlong = _takenAlongBy(named);
    return [
      for (final row in _project.layers.reversed)
        if (!named.contains(row.id) && takenAlong.contains(row.id)) row,
    ];
  }

  /// The rows [ids] hold, each by ANOTHER row among them or held by them —
  /// one of [ids] too, when another of them holds it: what a folder among
  /// them holds, and the attach rows and organizer folders of a base that
  /// goes.
  Set<LayerId> _takenAlongBy(Iterable<LayerId> ids) {
    final named = ids.toSet();
    final rows = _project.layers;
    final inAFolderThatGoes = {
      for (final row in rows)
        if (named.any((id) => rows.isInsideFolder(row.folderId, id))) row.id,
    };
    final going = {...named, ...inAFolderThatGoes};
    return {
      ...inAFolderThatGoes,
      for (final row in rows)
        if (going.contains(
          row.attachedToLayerId ?? attachOrganizerBaseOf(row, rows),
        ))
          row.id,
    };
  }

  /// The selected rows that may be DUPLICATED (⑨'s 복사).
  ///
  /// The stand-downs are [duplicateActiveLayer]'s, read off the same
  /// predicate rather than restated ([layerTakesACopyBesideIt]): a
  /// track-owned SE row has no place beside it in the cut, and a per-cut
  /// singleton cannot have a second.
  List<LayerId> duplicatableSelectedLayerIds() =>
      selectedLayerIdsWhere(layerTakesACopyBesideIt);

  /// The selected rows whose NAME may be edited (⑨).
  ///
  /// The kinds that take none are the exception ([LayerKind.takesANewName]):
  /// a track's fixture row — the one [canDeleteLayer] refuses for the same
  /// reason, no row verbs of its own on any surface — and an unread row.
  List<LayerId> renameableSelectedLayerIds() =>
      selectedLayerIdsWhere(_nameIsEditable);

  /// Of [ids] — the layers a press acted on
  /// ([RowSelection.layersActedOnBy]) — the ones whose NAME may be edited,
  /// by [renameableSelectedLayerIds]'s rule (I-48's double click), wherever
  /// [renameRows] can write it ([_cutWriting]): a storyboard projection
  /// row's lands in any cut (F-322: 「더블클릭으로 레이어 이름바꾸는거 …
  /// 통일」). ↩️Only the active cut's rows were looked at.
  List<LayerId> renameableOf(Iterable<LayerId> ids) => _layerIdsWhere(
    [
      for (final id in ids)
        if (_cutWriting(id) != null) id,
    ],
    _nameIsEditable,
    among: projectLayersAnywhere(_project.repository.requireProject()),
  );

  static bool _nameIsEditable(Layer layer) => layer.kind.takesANewName;

  /// The selected LAYER rows whose layer passes [keep], in selection order,
  /// once each — the one walk behind [deletableSelectedLayerIds] and
  /// [renameableSelectedLayerIds] (the audit's clone scan, 2026-09-03).
  ///
  /// Public for the one asker outside this object: 자동 이름 지정's ROWS
  /// rung (I-18, `BlockNaming`), which names its own predicate rather than
  /// walking the selection a second time.
  List<LayerId> selectedLayerIdsWhere(bool Function(Layer layer) keep) =>
      _layerIdsWhere(_rowSelection.selectedLayerIds, keep);

  /// Of [ids], the layers of the cut — or [among] — that pass [keep], in
  /// order, once each.
  List<LayerId> _layerIdsWhere(
    Iterable<LayerId> ids,
    bool Function(Layer layer) keep, {
    Iterable<Layer>? among,
  }) {
    final byId = {
      for (final layer in among ?? _project.layers) layer.id: layer,
    };
    final kept = <LayerId>[];
    for (final id in ids) {
      final layer = byId[id];
      if (layer != null && !kept.contains(id) && keep(layer)) {
        kept.add(id);
      }
    }
    return kept;
  }

  bool get canDeleteActiveLayer {
    final activeLayer = _selection.activeLayer;
    return activeLayer != null && canDeleteLayer(activeLayer);
  }

  /// Whether [activeLayer] may be deleted at all — the FLOORS, asked of any
  /// row rather than only of the active one (⑨ needs it per selected row).
  ///
  /// The parameter keeps its name so the body below reads unchanged: this
  /// was [canDeleteActiveLayer]'s own text, lifted so two askers cannot
  /// drift apart ([[predicates-before-new-kind]]).
  bool canDeleteLayer(Layer activeLayer) {
    // A track's fixture (the transition row) goes with its track, from no
    // surface on its own — its SPANS are what a delete there removes.
    if (activeLayer.kind.isTrackFixture) {
      return false;
    }
    // Attach rows are accessories: always deletable, never counted toward
    // the drawing floor (deleting a BASE cascades over its attach rows).
    if (isAttachedLayer(activeLayer)) {
      return true;
    }
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return false;
    }
    return switch (activeLayer.kind) {
      LayerKind.camera => false,
      // The TRANSITION row is a track fixture like the camera: exactly one,
      // never deleted from inside a cut.
      LayerKind.transition => false,
      // The sheet's fixture floors: at least two SE rows (S1·S2, now
      // track-owned) and one instruction row survive.
      LayerKind.se => _selection.activeTrack.seLayers.length > 2,
      LayerKind.instruction => deleteLeavesADirectionRow(
        _project.repository.requireProject(),
        cutId: cut.id,
        layerId: activeLayer.id,
      ),
      // R28 #14: NO drawing floor. The action section may stand empty —
      // the last action layer is deletable ("액션 레이어가 1개도 없는상황
      // 허용"). The global track is the thing that has to exist, not any
      // particular row inside a cut, and every drawing path already
      // handles "no editable cel" (that is the R26 #35 refusal notice).
      // A folder row goes WITH what it holds (F-305, the coordinator
      // routes it) — ↩️it used to dissolve, its members surviving.
      // An ADJUSTMENT row has no floor either: deleting it just stops the
      // stack below being filtered.
      LayerKind.animation ||
      LayerKind.storyboard ||
      LayerKind.image ||
      LayerKind.folder ||
      LayerKind.adjustment => true,
      // 🗣️-Q4 (12-10): 「지우기만 된다」 — a row of a kind this build has no
      // word for is deleted, and nothing else.
      LayerKind.unread => true,
    };
  }

  /// ⑨'s row verbs, ONE undo step over [ids] in the active cut: [command]
  /// per row, then the refresh — standing on the row the last [command]
  /// answered with, or on the first of [ids] when none answers.
  ///
  /// ★Written once when the THIRD verb of this shape arrived (the link-
  /// independent button, I-45): duplicate, rename and unlink each spelled
  /// it out, and the clone ratchet named the pair the third one made.
  void _eachRowAsOneStep(
    List<LayerId> ids,
    String description,
    LayerId? Function(CutId cutId, LayerId layerId) command,
  ) {
    final rows = [
      for (final layerId in ids)
        if (_cutWriting(layerId) case final cutId?)
          (cutId: cutId, layerId: layerId),
    ];
    if (rows.isEmpty) {
      return;
    }
    LayerId? stand;
    _project.historyManager.runAsOneStep(description, () {
      for (final row in rows) {
        stand = command(row.cutId, row.layerId) ?? stand;
      }
    });
    _changes.refreshAfterCutCommand(preferredActiveLayerId: stand ?? ids.first);
    _changes.notifyChanged();
  }

  /// The cut a row verb writes [layerId] in ([cutWritingRow]): the one
  /// HOLDING it, the active one for a track's own row.
  CutId? _cutWriting(LayerId layerId) => cutWritingRow(
    _project.repository.requireProject(),
    layerId,
    standing: _project.activeCutId,
  );

  /// ⑨: every selected row duplicated, in ONE undo — the rename's twin —
  /// as ONE block over the topmost of them, in the order they stand,
  /// standing on the top copy.
  ///
  /// 🗣️F-455 (유저 2026-10-23): 「레이어는 지금 여러개 복제시 각자 선택한
  /// 레이어의 위에 생기는데, 그게아니라 선택한 레이어들 포함해서 그 위에
  /// 생기도록. 사이사이에 생기지 않게」 — a paste's block ([seatUnderBlock]):
  /// the top copy first, each right under the copies before it in its
  /// place. ↩️Each copy went right above its own source, in the order the
  /// rows were picked; then each over the copy before it, which a copy of
  /// another place carried past (F-596, to 2026-11-16).
  ///
  /// A row riding a base is copied riding, after the block
  /// ([_duplicateRiding]) — the base it rides may be copied in it.
  void duplicateSelectedLayers() {
    final ids = duplicatableSelectedLayerIds().toSet();
    final rows = [
      for (final layer in _project.activeCutOrNull?.layers ?? const <Layer>[])
        if (ids.contains(layer.id)) layer,
    ];
    if (rows.isEmpty) {
      return;
    }
    final stack = [
      for (final row in rows)
        if (!isAttachedLayer(row)) row.id,
    ];
    final riders = [
      for (final row in rows)
        if (isAttachedLayer(row)) row.id,
    ];
    final copies = <LayerId>[];
    final copyOf = <LayerId, PastedLayer>{};
    _eachRowAsOneStep([...stack.reversed, ...riders], 'Duplicate rows', (
      cutId,
      layerId,
    ) {
      if (riders.contains(layerId)) {
        final copy = _duplicateRiding(cutId, layerId, copyOf);
        return copies.firstOrNull ?? copy.layerId;
      }
      final rows = _project.requireActiveCut.layers;
      final copy = _duplicate(
        cutId,
        layerId,
        at: seatUnderBlock(rows, (
          over: stack.last,
          down: copies,
        ), kind: rows.byId(layerId)!.kind),
      );
      copies.add(copy.layerId);
      copyOf[layerId] = copy;
      return copies.first;
    });
  }

  /// [layerId], a row riding a base, copied riding: on the copy of its
  /// base this step made ([copyOf]) — a group copied together, as a cut's
  /// duplicate and the board's paste carry one — in that copy's run, where
  /// it stood in its base's; else on its own base, right above itself
  /// ([_duplicate]).
  PastedLayer _duplicateRiding(
    CutId cutId,
    LayerId layerId,
    Map<LayerId, PastedLayer> copyOf,
  ) {
    final source = _project.requireActiveCut.layers.byId(layerId)!;
    final base = copyOf[source.attachedToLayerId];
    if (base == null) {
      return _duplicate(cutId, layerId);
    }
    final riding = LayerAttachment.of(
      source,
    ).onCopyOf(base.layerId, base.minted);
    final stack = _project.requireActiveCut.layers;
    final at = stack.indexWhere((layer) => layer.id == base.layerId);
    final above = [
      for (final row in attachedLayersOf(base.layerId, stack))
        if (row.attachedPlacement == AttachedPlacement.above) row,
    ];
    return _duplicate(
      cutId,
      layerId,
      riding: riding,
      at: switch (riding.placement) {
        AttachedPlacement.below => at,
        AttachedPlacement.above => at + 1 + above.length,
      },
    );
  }

  /// Duplicates [layerId] in [cutId] — right above it, or [at] the seat
  /// named (a block's next row, [seatUnderBlock]) — and brings its
  /// pictures over: the copy mints every cel afresh, and a picture lives
  /// under its cel's id (F-62's law at the layer's scale). ↩️Nothing did
  /// until 2026-09-26 — a duplicated row came out with no drawing at all
  /// (measured; card `duplicates-lose-their-pictures`).
  ///
  /// A rider is copied riding as [riding] says (F-681).
  PastedLayer _duplicate(
    CutId cutId,
    LayerId layerId, {
    int? at,
    LayerAttachment? riding,
  }) {
    final copy = _project.cutCommandCoordinator.duplicateLayer(
      cutId: cutId,
      sourceLayerId: layerId,
      insertionIndex: at,
      riding: riding,
    );
    final cut = _project.requireActiveCut;
    copyBakedPictures(
      project: _project,
      store: _renderCaches.brushFrameStore,
      minted: copy.minted,
      from: (cut: cut, row: layerId),
      to: (cut: cut, row: copy.layerId),
    );
    givePanelsTheirPictures(
      project: _project,
      store: _renderCaches.brushFrameStore,
      row: (cut: cut, row: copy.layerId),
      panels: copy.picturedPanels,
    );
    copyConteHandwriting(
      store: _renderCaches.conteInkRowStore,
      cut: cut.id,
      copies: copy.handwriting,
    );
    return copy;
  }

  /// Whether [duplicateActiveLayer] has a row to copy — its gate, asked the
  /// way the verb asks: the selected rows, else the row you stand on.
  bool get canDuplicateActiveLayer =>
      duplicatableSelectedLayerIds().isNotEmpty ||
      _activeLayerTakesACopy;

  /// Track-owned SE rows: duplication stands down (same clipboard-shape
  /// reason as the board's copy); and R9 #7: the copy lands in the same
  /// cut — always the second one.
  bool get _activeLayerTakesACopy {
    final activeLayer = _selection.activeLayer;
    return activeLayer != null && layerTakesACopyBesideIt(activeLayer);
  }

  /// The drawings [duplicateActiveLayer] copies — of the selected rows it
  /// may copy, else of the row you stand on — the wait window's measure
  /// (`reachesManyBlocks`).
  Iterable<Object> get drawingsDuplicated {
    final selected = duplicatableSelectedLayerIds();
    if (selected.isNotEmpty) {
      return drawingsOfRows(selected);
    }
    final activeLayer = _selection.activeLayer;
    return activeLayer != null && layerTakesACopyBesideIt(activeLayer)
        ? drawingsOf([activeLayer])
        : const [];
  }

  /// The drawings the rows [layerIds] names hold in the cut stood in — the
  /// wait window's measure for a verb that takes rows whole.
  Iterable<Object> drawingsOfRows(Iterable<LayerId> layerIds) {
    final ids = layerIds.toSet();
    return drawingsOf([
      for (final layer in _project.activeCutOrNull?.layers ?? const <Layer>[])
        if (ids.contains(layer.id)) layer,
    ]);
  }

  /// ⑰'s law, applied to 복사: the verb asks WHAT IS SELECTED first and
  /// falls back to the row you are standing on. Every caller — the pill
  /// button, a shortcut — inherits that without asking twice.
  void duplicateActiveLayer() {
    if (duplicatableSelectedLayerIds().isNotEmpty) {
      duplicateSelectedLayers();
      return;
    }
    if (!_activeLayerTakesACopy) {
      return;
    }
    final activeLayer = _selection.activeLayer!;

    final duplicatedLayerId = _duplicate(
      // A non-null active layer implies an active cut (gap state has no
      // rows at all).
      _project.requireActiveCut.id,
      activeLayer.id,
    ).layerId;
    _changes.refreshAfterCutCommand(preferredActiveLayerId: duplicatedLayerId);
    _changes.notifyChanged();
  }

  /// Whether the layer is a member of a link group in the ACTIVE cut
  /// (drives the link badge on its label).
  bool isLayerLinked(LayerId layerId) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return false;
    }
    return _project.repository.requireProject().linkRegistry.isLinked(
      cutId: cut.id,
      layerId: layerId,
    );
  }

  /// The rows the layer shares its pictures with, in the ACTIVE cut
  /// ([linkPartnerLines]) — what the link badge names. Empty when it is not
  /// linked.
  List<String> linkPartnersOf(LayerId layerId) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return const [];
    }
    return linkPartnerLines(
      _project.repository.requireProject(),
      cutId: cut.id,
      layerId: layerId,
    );
  }

  /// The cut the ACTIVE cut is in the other timelines — its 동기컷's other
  /// cuts ([syncPartnerLines], I-150-Q3) — when [layerId] is a row they
  /// share: what the badge names apart from the 겸용. Empty for a row only
  /// this cut holds, and in a cut of its own.
  List<String> syncPartnersOf(LayerId layerId) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return const [];
    }
    final project = _project.repository.requireProject();
    final across = project.linkRegistry.rowAcrossItsSync(
      cutId: cut.id,
      layerId: layerId,
    );
    return across.length < 2
        ? const []
        : syncPartnerLines(project, cutId: cut.id);
  }

  // ↩️「링크 복제」 of the ACTIVE row stood here (`linkDuplicateActiveLayer`),
  // behind the layer menu's 「링크해서 복제」. 🗣️I-77 (유저 2026-10-06):
  // 「링크해서 복제도 필요없어지니 삭제」 — the shared pill's copy and its
  // linked paste make that copy now, of every selected row
  // (`LayerClipboard.pasteRowsLinked`).

  /// Whether [layer]'s attach group shares its pictures through a link —
  /// the one question 독립시키기 answers, from the layer menu and from the
  /// shared pill alike.
  ///
  /// The verb unlinks the WHOLE attach group, so it is offered when ANY
  /// member is linked (mirrors the coordinator's own guard).
  bool groupIsLinked(Layer layer, Cut cut) {
    final baseId = attachBaseIdOf(layer);
    final registry = _project.repository.requireProject().linkRegistry;
    return cut.layers.any(
      (member) =>
          (member.id == baseId || member.attachedToLayerId == baseId) &&
          registry
              .linkedBeyondItsSync(cutId: cut.id, layerId: member.id)
              .isNotEmpty,
    );
  }

  /// The selected rows 독립시키기 releases ([_leavesItsLinks]) — the ROWS
  /// rung of the shared pill's link-independent button (I-45).
  List<LayerId> linkedSelectedLayerIds() {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return const [];
    }
    return selectedLayerIdsWhere(_leavesItsLinks(cut));
  }

  /// 독립시키기 for every selected linked row, as ONE undo step.
  void unlinkSelectedLayers() => unlinkLayers(linkedSelectedLayerIds());

  /// 독립시키기 for each of [layerIds] it releases ([_leavesItsLinks]), as
  /// ONE undo step. Two rows of one attach group unlink once: the second
  /// finds its group already forked, and the coordinator's own guard makes
  /// it a no-op.
  ///
  /// The link window's button (I-25) presses this with the rows a press acts
  /// on (`RowSelection.rowsActedOnBy`), the pill with the selection.
  void unlinkLayers(Iterable<LayerId> layerIds) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return;
    }
    final leaves = _leavesItsLinks(cut);
    _eachRowAsOneStep(
      [
        for (final id in layerIds)
          if (cut.layers.byId(id) case final layer? when leaves(layer))
            id,
      ],
      'Unlink rows',
      (cutId, layerId) {
        _project.cutCommandCoordinator.unlinkLayer(
          cutId: cutId,
          layerId: layerId,
        );
        return null;
      },
    );
  }

  /// Whether the ACTIVE cut is a linked cut (겸용 — its linked rows all have
  /// counterparts in another cut, [linkedCutsBeyondItsSync]): its rows then
  /// share their pictures as the cut does, and one row cannot leave alone.
  /// Its own 동기컷's other cuts are no 겸용 of it (I-150-Q3).
  ///
  /// 🗣️I-25 (유저 2026-09-14): 「레이어도 똑같이 버튼누르면 링크 대상 리스트
  /// 표시. 여기서 링크컷일경우엔 링크해제버튼 비활성화하고 툴팁으로 링크컷이기
  /// 때문에 불가능하다고 띄움. 링크컷아니면 해제해도 되니까 해제버튼 활성화」.
  bool get activeCutIsLinkedCut {
    final cut = _project.activeCutOrNull;
    return cut != null && _isLinkedCut(cut);
  }

  bool _isLinkedCut(Cut cut) => linkedCutsBeyondItsSync(
    _project.repository.requireProject(),
    cutId: cut.id,
  ).isNotEmpty;

  /// Whether 독립시키기 releases a row of [cut] from its links: its attach
  /// group is linked ([groupIsLinked]) and [cut] is no linked cut — a linked
  /// cut's rows share as the cut does, and one row cannot leave alone
  /// ([activeCutIsLinkedCut]); the cut leaves its links whole
  /// (`CutVerbs.unlinkCuts`).
  ///
  /// 🗣️F-573 (유저 2026-11-08): 「겸용컷은 레이어의 링크해제 불가능하게. 지금
  /// 타임라인 공용알약의 링크독립 작동가능해서 링크해제 되버림」 — I-25's law
  /// was the link window's alone, and the pill's rows rung never asked it.
  bool Function(Layer layer) _leavesItsLinks(Cut cut) => _isLinkedCut(cut)
      ? (_) => false
      : (layer) => groupIsLinked(layer, cut);

  /// Where to stand once [ids] — top first, as they are deleted — are gone
  /// with all they take ([rowsADeleteTakes]): [stableLayerIdAfterDeleting]'s
  /// hand-off from the LOWEST of them, over the rows that stay.
  ///
  /// ↩️The hand-off was made over the whole stack, as if that one row were
  /// all that went. A folder takes its rows along now (F-305), and the row
  /// next to it in the stack is one of them — and so may a row's link be,
  /// a copy pasted linked beside its source.
  LayerId? _standAfterDeleting(List<LayerId> ids) {
    final from = ids.last;
    final gone = rowsADeleteTakes(ids)..remove(from);
    return stableLayerIdAfterDeleting(
      beforeLayers: [
        for (final layer in _project.requireActiveCut.layers)
          if (!gone.contains(layer.id)) layer,
      ],
      deletedLayerId: from,
    );
  }

  /// Every row a delete of [ids] takes, in every cut — the rows named, what
  /// they take along, and their selves elsewhere: read off the delete itself
  /// ([rowsDeleteRowsTakes]), so the window, the hand-off and the effects
  /// that stay are told what the delete does, by the delete.
  Set<LayerId> rowsADeleteTakes(List<LayerId> ids) {
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return {};
    }
    return {
      ...rowsDeleteRowsTakes(
        _project.repository.requireProject(),
        cutId: cut.id,
        trackId: _selection.selectedTrackId,
        ids: _topFirst(cut, ids),
      ),
    };
  }

  /// [ids] as a delete walks them: from the TOP down ([deleteLayers] says
  /// why).
  List<LayerId> _topFirst(Cut cut, List<LayerId> ids) {
    final order = {
      for (var index = 0; index < cut.layers.length; index += 1)
        cut.layers[index].id: index,
    };
    return [...ids]
      ..sort((a, b) => (order[b] ?? -1).compareTo(order[a] ?? -1));
  }

  void _deleteRow(CutId cutId, LayerId layerId) => deleteRow(
    _project.cutCommandCoordinator,
    cutId: cutId,
    trackId: _selection.selectedTrackId,
    layerId: layerId,
  );

  /// Deletes the active layer. Callers should confirm via dialog first and check
  /// [canDeleteActiveLayer]; this is a no-op when deletion is not allowed.
  void deleteActiveLayer() {
    final activeLayer = _selection.activeLayer;
    if (activeLayer == null || !canDeleteActiveLayer) {
      return;
    }

    if (activeLayer.kind == LayerKind.se) {
      final beforeSe = _selection.activeTrack.seLayers;
      final nextActiveLayerId = stableLayerIdAfterDeleting(
        beforeLayers: beforeSe,
        deletedLayerId: activeLayer.id,
      );
      _deleteRow(_project.requireActiveCut.id, activeLayer.id);
      _changes.refreshAfterCutCommand(
        preferredActiveLayerId: nextActiveLayerId,
        filterSparesStanding: false,
      );
      _changes.notifyChanged();
      return;
    }

    final nextActiveLayerId = _standAfterDeleting([activeLayer.id]);

    _project.cutCommandCoordinator.deleteLayer(
      cutId: _project.requireActiveCut.id,
      layerId: activeLayer.id,
    );
    // F-169: the row you stood on is gone and the walk picked this one — a
    // hand-off, which the filter's exemption must not put on the screen.
    _changes.refreshAfterCutCommand(
      preferredActiveLayerId: nextActiveLayerId,
      filterSparesStanding: false,
    );
    _changes.notifyChanged();
  }

  /// ⑨: deletes every selected row that names a deletable layer, as ONE
  /// undo step — the gesture selected them together, so it undoes together.
  void deleteSelectedLayers() =>
      deleteLayers(deletableSelectedLayerIds(), step: 'Delete rows');

  /// Deletes the rows [ids] name as ONE undo step called [step], and stands
  /// on the row the lowest of them hands off to — the selection's delete,
  /// and the 잘라내기 that lifts the rows its copy took (I-123,
  /// `LayerClipboard.cutSelectedRows`).
  ///
  /// Deleting from the TOP down keeps each removal's own bookkeeping (the
  /// stable next-active pick) reading the stack it was written against:
  /// taking a lower row out first would shift the ones above it under the
  /// loop's feet.
  ///
  /// No row named here is one another of them HOLDS — the selection's delete
  /// and a 잘라내기 both leave those out ([rowsNotTakenAlong]). ↩️The order
  /// was thought to answer that too, for an attach cascade; it did only
  /// while the attach rows stood above their base (F-464). A row's LINK can
  /// still take one named here — a row and the copy pasted linked beside
  /// it, both selected — and [deleteRows] does not ask for a row an earlier
  /// delete took.
  void deleteLayers(List<LayerId> ids, {required String step}) {
    if (ids.isEmpty) {
      return;
    }
    final cut = _project.activeCutOrNull;
    if (cut == null) {
      return;
    }
    final ordered = _topFirst(cut, ids);
    final nextActiveLayerId = _standAfterDeleting(ordered);
    final commands = _project.cutCommandCoordinator;
    commands.historyManager.runAsOneStep(
      step,
      () => deleteRows(
        commands,
        cutId: cut.id,
        trackId: _selection.selectedTrackId,
        ids: ordered,
      ),
    );
    _selection.clearRowSelection();
    _changes.refreshAfterCutCommand(
      preferredActiveLayerId: nextActiveLayerId,
      filterSparesStanding: false,
    );
    _changes.notifyChanged();
  }

  void renameActiveLayer(String name) {
    final activeLayer = _selection.activeLayer;
    if (activeLayer == null) {
      return;
    }
    renameLayer(activeLayer.id, name);
  }

  /// ⑨: 「이름편집은 선택된 편집가능 레이어 전부를 같은 이름으로 일괄 변경」.
  ///
  /// One undo step, and the SAME name on every row — the user's words are
  /// "all of them to the same name", not "a numbered series", so nothing
  /// here invents suffixes.
  void renameSelectedLayers(String name) =>
      renameRows(renameableSelectedLayerIds(), name);

  /// [ids] renamed to [name] as ONE undo step — the selection's rename
  /// above, and I-48's double click, whose rows are the ones its first
  /// press acted on.
  void renameRows(List<LayerId> ids, String name) => _eachRowAsOneStep(
    ids,
    'Rename rows',
    (cutId, layerId) {
      _project.cutCommandCoordinator.renameLayer(
        cutId: cutId,
        layerId: layerId,
        name: name,
      );
      return null;
    },
  );

  /// Renames any row by id — folders included, because a folder is a row.
  void renameLayer(LayerId layerId, String name) {
    final cutId = _cutWriting(layerId);
    if (cutId == null) {
      return;
    }
    _project.cutCommandCoordinator.renameLayer(
      cutId: cutId,
      layerId: layerId,
      name: name,
    );
    _changes.refreshAfterCutCommand(preferredActiveLayerId: layerId);
    _changes.notifyChanged();
  }

  /// Inserts a NEW ROW the way one joins the stack above the active layer:
  /// aimed at the slot above it — inside it, where it is a folder — and
  /// placed by [newRowPlacement], the one answer every door that makes a
  /// row takes — Add Layer, a file let go on the canvas, a file let go
  /// between two rail rows. Its structural rules (an attach group is
  /// indivisible; a new row joins the folder of the row below it, or the
  /// folder stood on) are written there, with why.
  void addRowAboveActive(Layer Function(Cut cut) build) =>
      addRow(build, placementAboveActive);

  /// Where [addRowAboveActive] places a new row in [stack]
  /// ([newRowPlacementOn]).
  ({int index, LayerId? folderId}) placementAboveActive(List<Layer> stack) =>
      newRowPlacementOn(stack, _controllers.layerController.activeLayerId);

  /// Inserts a NEW ROW in the active cut where [placeIn] places it in the
  /// cut's stack — above the active layer ([placementAboveActive]), or at
  /// a cut's conte row's birthplace (`conteRowPlacement`, F-369).
  /// [bornWithACel]: see `LayerController.addLayer`.
  void addRow(
    Layer Function(Cut cut) build,
    ({int index, LayerId? folderId}) Function(List<Layer> stack) placeIn, {
    bool bornWithACel = false,
  }) {
    final cut = _project.requireActiveCut;
    final placement = placeIn(cut.layers);
    final built = build(cut);
    _controllers.layerController.addLayer(
      layer: placement.folderId == null
          ? built
          : built.copyWith(folderId: placement.folderId),
      insertionIndex: placement.index,
      bornWithACel: bornWithACel,
    );
  }
}
