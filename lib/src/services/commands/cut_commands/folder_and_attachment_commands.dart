part of '../cut_command_coordinator.dart';

/// THE FOLDER AND ATTACHMENT COMMANDS — dissolving a folder and attaching
/// a layer to another — as their own object.
///
/// 🚨A collaborator carved out of `CutCommandCoordinator` (the audit's SRP
/// cut, 2026-09-02). Measured before cutting: three coordinator members
/// shared. It reaches the coordinator through `_coordinator`.
///
/// ↩️It made folders too — one from a layer's whole attach group, and an
/// attach organizer around one attach row — for the two menu verbs R5 #14
/// took away. A folder is made empty from Add Layer and filled by a drop
/// now (layer-menu-strings-outlive-their-entries-Q3).
class _FolderAndAttachmentCommands {
  _FolderAndAttachmentCommands(this._coordinator);

  final CutCommandCoordinator _coordinator;

  /// 폴더 해산: releases members to the parent and removes the folder row
  /// (layers stay), in every cut the folder stands in
  /// ([deleteMirrorTargets]).
  ///
  /// An empty folder let out of one that files an attach group's rows rides
  /// the group's base itself (F-139): it stands among them still. ↩️It was of
  /// no group from then on, between a rider and its base (01-01, the save's
  /// random hands).
  void dissolveFolder({required CutId cutId, required LayerId folderId}) {
    final before = _coordinator.repository.requireProject();
    final cuts = {
      for (final self in deleteMirrorTargets(
        before,
        cutId: cutId,
        layerId: folderId,
      ))
        self.cutId,
    };
    final dissolve = DissolveFolderCommand(
      repository: _coordinator.repository,
      cutId: cutId,
      folderId: folderId,
    );
    _coordinator.historyManager.runAsOneStep(dissolve.description, () {
      _coordinator.historyManager.execute(dissolve);
      _coordinator._keepInTheirGroups(
        foldersLeftEmpty(
          before: before,
          after: _coordinator.repository.requireProject(),
          cuts: cuts,
        ),
      );
    });
  }

  /// 어태치 장착·분리 as one undo step across the whole 겸용 link group.
  ///
  /// The RELATION and its MODE are structure, so they are one answer for the
  /// group. Everything derived from a timeline is not: the SYNCED links and
  /// the detach BAKE are computed per cut against THAT cut's base, because
  /// 겸용 cuts share the cel bank and re-expose it each their own way — one
  /// cut's baked timing dressed onto another is somebody else's rhythm.
  ///
  /// The MODE is decided by scanning every use at once (user 2026-08-07):
  ///
  /// > SYNCED only when the row's exposure shape matches the base's in EVERY
  /// > use; one cut disagreeing makes the whole mount FREE.
  ///
  /// That single line is what makes "an empty row mounts FREE" a consequence
  /// rather than a special case, and it errs only toward keeping work: a cut
  /// where the row has real timing of its own never has it replaced.
  List<SetLayerAttachmentCommand> layerAttachmentCommands({
    required CutId cutId,
    required LayerAttachDrop attach,
    String description = 'Attach layer',
  }) {
    if (attach.isEmpty) {
      return const [];
    }
    final project = _coordinator.repository.requireProject();
    final commands = <SetLayerAttachmentCommand>[];

    for (final layerId in attach.detachIds) {
      for (final use in _coordinator._links.linkedRowUses(
        project,
        cutId: cutId,
        rowId: layerId,
      )) {
        final cut = requireCut(project, use.cutId);
        final row = requireLayer(project, cutId: use.cutId, layerId: use.rowId);
        if (row.attachedToLayerId == null) {
          continue;
        }
        commands.add(lettingGo(cut, row, description: description));
      }
    }

    for (final sideChange in attach.sideChanges) {
      // Same base, other side. Everything derived from the timing stays as
      // it is — this is a direction, not a re-mount.
      for (final use in _coordinator._links.linkedRowUses(
        project,
        cutId: cutId,
        rowId: sideChange.layerId,
      )) {
        final row = requireLayer(project, cutId: use.cutId, layerId: use.rowId);
        if (row.attachedToLayerId == null ||
            row.attachedPlacement == sideChange.placement) {
          continue;
        }
        commands.add(
          SetLayerAttachmentCommand(
            repository: _coordinator.repository,
            layerId: use.rowId,
            attachment: LayerAttachment(
              attachedToLayerId: row.attachedToLayerId,
              placement: sideChange.placement,
              mode: row.attachedMode,
              timeline: row.timeline,
              baseFrameLinks: row.baseFrameLinks,
            ),
            description: description,
          ),
        );
      }
    }

    // ⑦: a folder drop mounts every row it carries, so this is a loop now.
    // Each rider still decides its own MODE — the 겸용 scan is per relation,
    // and two members of one folder can legitimately differ.
    for (final mount in attach.mounts) {
      final uses = mountUses(
        project,
        cutId: cutId,
        rowId: mount.layerId,
        baseId: mount.baseId,
      );
      final mode = _coordinator._mountMode(uses);
      for (final use in uses) {
        if (_holdsRows(project, use.rowId)) {
          continue;
        }
        // No row rides one that rides: what rides this one in its own cut —
        // here a drop that carries such is none — is let go of there.
        // ↩️An empty folder hung on it there rode on (2027-01-01).
        final cut = requireCut(
          project,
          cutIdOfLayer(project, use.rowId, standing: null)!,
        );
        for (final rider in cut.layers) {
          if (rider.attachedToLayerId == use.rowId) {
            commands.add(lettingGo(cut, rider, description: description));
          }
        }
        commands.add(
          SetLayerAttachmentCommand(
            repository: _coordinator.repository,
            layerId: use.rowId,
            attachment: attachmentForMount(
              standaloneRow: use.standalone,
              base: use.base,
              placement: mount.placement,
              mode: mode,
            ),
            description: description,
          ),
        );
      }
    }
    return commands;
  }

  /// [row] of [cut] let go of the base it rides there.
  SetLayerAttachmentCommand lettingGo(
    Cut cut,
    Layer row, {
    String description = 'Detach layer',
  }) => SetLayerAttachmentCommand(
    repository: _coordinator.repository,
    layerId: row.id,
    attachment: LayerAttachment.of(
      detachedLayer(
        attached: row,
        // The counterpart's OWN base in its OWN cut — the pointer is per-cut
        // even though the relation is shared.
        base: attachedBaseOf(row, cut.layers),
        drawnFrameCount: cutDrawnFrameCount(
          _coordinator.repository.requireProject(),
          cut.id,
        )!,
      ),
    ),
    description: description,
  );

  /// Whether [rowId] is a folder with rows in it, which rides a base by
  /// those (F-139) — a linked cut may hold some in one that is empty in the
  /// cut it is let go on a base in.
  static bool _holdsRows(Project project, LayerId rowId) =>
      requireCut(project, cutIdOfLayer(project, rowId, standing: null)!)
          .layers
          .subtreeMembersOf(rowId)
          .any((row) => !row.kind.groupsLayers);

  /// The attach row [layerId] turned to [mode] on the base it rides, in
  /// every cut of its link group as one step — false, and nothing written,
  /// where one of them cannot turn ([attachmentTurned]): the relation and
  /// its mode are one answer for the group, as a mount's are
  /// ([layerAttachmentCommands]).
  ///
  /// A row turned SYNCED wears its base's kind too, as one born synced does
  /// (F-708: 「싱크행의 아이콘이 안따라감」).
  bool turnAttachment({
    required CutId cutId,
    required LayerId layerId,
    required AttachedMode mode,
  }) {
    final project = _coordinator.repository.requireProject();
    final row = requireLayer(project, cutId: cutId, layerId: layerId);
    final baseId = row.attachedToLayerId;
    if (baseId == null || row.attachedMode == mode) {
      return false;
    }
    const description = 'Change attach type';
    final turned = _usesTurned(
      mode,
      mountUses(project, cutId: cutId, rowId: layerId, baseId: baseId),
    );
    if (turned == null) {
      return false;
    }
    final commands = [
      for (final MapEntry(key: rowId, value: attachment) in turned.entries)
        SetLayerAttachmentCommand(
          repository: _coordinator.repository,
          layerId: rowId,
          attachment: attachment,
          description: description,
        ),
    ];
    final baseKind = requireLayer(
      project,
      cutId: cutId,
      layerId: baseId,
    ).kind;
    _coordinator.historyManager.runAsOneStep(description, () {
      commands.forEach(_coordinator.historyManager.execute);
      if (mode == AttachedMode.synced &&
          row.kind != baseKind &&
          layerKindChoices.contains(row.kind) &&
          layerKindChoices.contains(baseKind)) {
        _coordinator.historyManager.execute(
          UpdateLayerKindCommand(
            repository: _coordinator.repository,
            cutId: cutId,
            layerId: layerId,
            kind: baseKind,
          ),
        );
      }
    });
    return true;
  }

  /// The rows of [uses] as they ride turned to [mode] — null where there are
  /// none, or one of them cannot turn, or they cannot together
  /// ([rideSyncedTogether]).
  static Map<LayerId, LayerAttachment>? _usesTurned(
    AttachedMode mode,
    List<({LayerId rowId, Layer standalone, Layer base})> uses,
  ) {
    final turned = {
      for (final use in uses)
        use.rowId: ?attachmentTurned(
          mode,
          standaloneRow: use.standalone,
          base: use.base,
        ),
    };
    return uses.isNotEmpty &&
            turned.length == uses.length &&
            rideSyncedTogether([
              for (final ride in turned.values) ride.baseFrameLinks,
            ])
        ? turned
        : null;
  }

  /// Every use of the relation being made: the cut asked plus each 겸용
  /// sibling where BOTH rows have counterparts, with the row in its
  /// STANDALONE form (what a mount measures — see [attachmentForMount]).
  List<({LayerId rowId, Layer standalone, Layer base})> mountUses(
    Project project, {
    required CutId cutId,
    required LayerId rowId,
    required LayerId baseId,
  }) {
    final uses = <({LayerId rowId, Layer standalone, Layer base})>[];
    for (final use in _coordinator._links.linkedRowUses(
      project,
      cutId: cutId,
      rowId: rowId,
    )) {
      final useBaseId = use.cutId == cutId
          ? baseId
          : linkCounterpartIn(
              project,
              cutId: cutId,
              layerId: baseId,
              targetCutId: use.cutId,
            );
      if (useBaseId == null) {
        // The base does not reach that cut, so the relation cannot exist
        // there at all — not a use, and not a vote on the mode either.
        continue;
      }
      final cut = requireCut(project, use.cutId);
      final base = cut.layers.byId(useBaseId);
      final row = cut.layers.byId(use.rowId);
      if (base == null || row == null) {
        continue;
      }
      uses.add((
        rowId: use.rowId,
        standalone: detachedLayer(
          attached: row,
          base: attachedBaseOf(row, cut.layers),
          drawnFrameCount: cutDrawnFrameCount(project, cut.id)!,
        ),
        base: base,
      ));
    }
    return uses;
  }

  /// Commits an attach change on its own — the Layer menu's 장착·해제, where
  /// no row is dragged. Its rows still change seats, so the default names
  /// follow them as a drag's do — and they may have to move where they do
  /// not here: a linked cut's group can go on past a row that is the last of
  /// it in this one. One that changes nothing is a no-op rather than an empty
  /// undo entry.
  void setLayerAttachment({
    required CutId cutId,
    required LayerAttachDrop attach,
    String description = 'Attach layer',
  }) {
    if (layerAttachmentCommands(cutId: cutId, attach: attach).isEmpty) {
      return;
    }
    _coordinator.setLayerPlacement(
      cutId: cutId,
      order: [
        for (final row in _coordinator._requireCut(cutId).layers) row.id,
      ],
      movedIds: {
        ...attach.detachIds,
        for (final mount in attach.mounts) mount.layerId,
      },
      attach: attach,
      description: description,
    );
  }
}
