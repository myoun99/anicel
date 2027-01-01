import '../../services/editing/default_layer_helpers.dart';
import '../../models/attached_layer_resolve.dart'
    show groupFoldOpen, isSyncedAttachedLayer;
import '../../models/attached_mode.dart';
import '../../models/attached_placement.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/se_sound.dart';
import '../../models/storyboard_coverage.dart';
import '../../models/track_transitions.dart' show cutTransitionHandlesIn;
import '../../models/track_matte.dart';
import '../../models/track_matte_resolve.dart';
import '../../services/commands/link_mirror.dart'
    show linkMirrorRows, linkMirrorTargets, selvesInEveryCut;
import '../../services/commands/update_layer_clip_command.dart';
import '../../services/commands/update_layer_kind_command.dart'
    show rowCanTurnInto;
import '../../services/commands/update_layer_matte_command.dart';
import '../../services/commands/update_layer_timesheet_command.dart';

import '../../services/project_lookup.dart'
    show
        cutWritingRow,
        layerAnywhereOrNull,
        requireCut,
        requireLayerAnywhere,
        rowTwirlsOf,
        stackWritingRow;
import '../text/app_strings.dart';
import '../timeline/layer_label_controls.dart' show layerKindShowsBlendControl;
import '../widgets/cursor_notice.dart';
import 'active_cut_controllers.dart';
import 'row_sweep.dart';
import 'session_roles.dart';
import 'visibility_solo.dart';

/// THE LAYER SWITCHES — a row's eye, its mute, its audio, its blend mode
/// (one row or many), the all-rows visibility and SE mute, and a row's
/// kind. Each is a command over the layer controller; the
/// session stays the facade that names them.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP
/// cut, Round 6, 2026-09-03). Measured before cutting: nine host methods
/// whose only non-infrastructure fields were the layer controller and the
/// cut command coordinator. It names the roles it needs in its constructor.
class LayerSwitchVerbs {
  LayerSwitchVerbs({
    required ProjectAccess project,
    required SelectionAccess selection,
    required ChangeSink changes,
    required FrameIds frameIds,
    required ActiveCutControllers controllers,
    required VisibilitySolo solo,
  }) : _project = project,
       _selection = selection,
       _changes = changes,
       _frameIds = frameIds,
       _controllers = controllers,
       _solo = solo;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final FrameIds _frameIds;
  final ActiveCutControllers _controllers;
  final VisibilitySolo _solo;

  void toggleLayerVisibility(LayerId layerId) => _setEyesByHand(
    endsTheSolo: _rowAnywhere(layerId).kind.hasPictureEye,
    set: () => _controllers.layerController.toggleLayerVisibility(layerId),
  );

  /// 🗣️H114 — AN EYE SET BY HAND ENDS THE SOLO, the eyes it shows kept and
  /// written in the hand's own undo step
  /// ([VisibilitySolo.endKeepingTheEyesItShows]): one undo puts back the
  /// eyes from before the solo. Every eye a hand sets comes through here —
  /// a row's (one row or the selection, the column sweep, a folded group's
  /// riders, a folder's) and the legend's Show all · Hide all.
  /// ⛔Not the camera's: its eye is the camera view, which the solo never
  /// touches (F-363-Q2), so it leaves the solo up.
  void _setEyesByHand({
    required bool endsTheSolo,
    required void Function() set,
  }) {
    _project.historyManager.runAsOneStep('Set layer visibility', () {
      if (endsTheSolo) {
        final kept = _solo.endKeepingTheEyesItShows(_eyeOnWhereARow);
        for (final visible in const [false, true]) {
          _controllers.layerController.setLayersVisible(
            layerIds: [
              for (final MapEntry(key: id, value: eye) in kept.entries)
                if (eye == visible) id,
            ],
            visible: visible,
          );
        }
      }
      set();
    });
    _changes.notifyChanged();
  }

  /// [isLayerEyeOn] where [layerId] is a row of the project still — null
  /// where it is gone.
  bool? _eyeOnWhereARow(LayerId layerId) =>
      layerAnywhereOrNull(_project.repository.requireProject(), layerId) ==
          null
      ? null
      : isLayerEyeOn(layerId);

  /// The row's property-lane twirl, and [laneId]'s group inside it — the
  /// row's own, undone as its fold is (F-360). ⚠️No session notify: the
  /// rails read them off the document ([RailView.readFolds]), which every
  /// history change re-reads — as they heard the view's sets before.
  void toggleLayerLanes(LayerId layerId) =>
      _controllers.layerController.twirls.toggleLayerLanes(layerId);

  void setLayerLaneGroupExpanded(
    LayerId layerId,
    String laneId, {
    required bool expanded,
  }) => _controllers.layerController.twirls.setLayerLaneGroupExpanded(
    layerId,
    laneId,
    expanded: expanded,
  );

  /// Silences/unsilences an SE row's sounds: playback and export skip
  /// muted layers' clips, waveforms keep displaying. An undoable edit, so
  /// the history listener re-uploads a live mix — no refresh of its own.
  void toggleLayerMuted(LayerId layerId) {
    _controllers.layerController.toggleLayerMuted(layerId);
    _changes.notifyChanged();
  }

  /// An SE row's Total ([SeSound.totalVolume]) set to [share] — the S row's
  /// Total bar, its one door (🗣️I-177, [SeSound]); the row found on any
  /// track, one undo step, as the lane path commits its sound.
  void setLayerTotalVolume(LayerId layerId, double share) {
    final project = _project.repository.requireProject();
    final row = layerAnywhereOrNull(project, layerId);
    if (row == null || row.kind != LayerKind.se) {
      return;
    }
    _project.cutCommandCoordinator.setSeSound(
      layerId: layerId,
      seSound: row.seSound.copyWith(
        totalVolume: share.clamp(0.0, SeSound.maxVolume).toDouble(),
      ),
      description: 'Set total volume',
    );
    _changes.notifyChanged();
  }

  /// R26 #30: the layer's composite blend — an undoable edit, and its link
  /// group's (`LayerController.setLayerBlendMode`).
  void setLayerBlendMode(LayerId layerId, LayerBlendMode blendMode) {
    _controllers.layerController.setLayerBlendMode(
      layerId: layerId,
      blendMode: blendMode,
    );
    _changes.notifyChanged();
  }

  /// R27 #6: the legend's BLEND bulk — the master opacity bar's rule for
  /// the mode. Only rows that actually composite take it (the camera and
  /// the sound/instruction rows have no blend), and only rows that would
  /// change are written, so a no-op pick costs nothing.
  void setBlendModeForLayers(Set<LayerId> layerIds, LayerBlendMode mode) {
    // ⛔ONE undo step for one blend pick, however many rows it lands on.
    //
    // Rows are found ANYWHERE, as every other row button finds them
    // (`SessionRowButtonPresses`): the storyboard's one conte head is some
    // cut's row, pressed under whichever cut is active (I-73). ↩️It walked
    // the active cut's rows, which was every row a blend chip stood on.
    final project = _project.repository.requireProject();
    final targets = [
      for (final id in layerIds)
        if (layerAnywhereOrNull(project, id) case final layer?
            when layerKindShowsBlendControl(layer.kind) &&
                layer.blendMode != mode)
          id,
    ];
    if (targets.isNotEmpty) {
      _controllers.layerController.setLayersBlendMode(
        layerIds: targets,
        blendMode: mode,
      );
      _changes.notifyChanged();
    }
  }

  /// Shows or hides every layer of the active cut — but the camera, whose
  /// eye is the camera view ([LayerKind.hasPictureEye], F-363-Q2).
  void setAllLayersVisibility(bool visible) => _setEyesByHand(
    endsTheSolo: true,
    // ⛔ONE undo step for one legend press — the loop used to make one per
    // row, which is 유저's 「일괄로 버튼 조작하고 언두하면 바꼈던 레이어들
    // 다 한번에 언두되야하는데 안됨」 in the place it is easiest to hit.
    set: () => _controllers.layerController.setLayersVisible(
      layerIds: [
        for (final layer in _project.layers)
          if (layer.kind.hasPictureEye && layer.isVisible != visible) layer.id,
      ],
      visible: visible,
    ),
  );

  /// The row as the project holds it THIS instant — the one lookup the
  /// live reads below share (cut-owned rows and track fixtures alike).
  Layer _rowAnywhere(LayerId layerId) =>
      requireLayerAnywhere(_project.repository.requireProject(), layerId);

  /// Whether [layerId]'s property lanes are twirled down right now — the
  /// row's own (F-360), and a V row's, by its lane carrier, its track's
  /// ([rowTwirlsOf]).
  ///
  /// 🚨A LIVE READ, like [isLayerEyeOn]: the legend's twirl-all turns row
  /// after row as ONE step, and the rail's sets are read back off the
  /// document only when the step lands ([RailView.readFolds]) — while a
  /// press spread across the selection may already have turned the next
  /// row, which a stale read would turn back.
  bool isLayerLanesOpen(LayerId layerId) =>
      rowTwirlsOf(_project.repository.requireProject(), layerId)
          ?.lanesExpanded ??
      false;

  /// Whether [layerId]'s fold a press on [side] reaches is open right now
  /// ([groupFoldOpen]: a folder's members; a base's attach rows on [side],
  /// or on every side it has with none — I-175) — the row's own (F-360);
  /// open where it folds nothing. A LIVE read, as [isLayerLanesOpen] is:
  /// the column sweep spreads what its press just set (F-475).
  bool isGroupFoldOpen(LayerId layerId, AttachedPlacement? side) {
    final project = _project.repository.requireProject();
    final layer = layerAnywhereOrNull(project, layerId);
    final stack = stackWritingRow(
      project,
      layerId,
      standing: _project.activeCutId,
    );
    if (layer == null || stack == null) {
      return true;
    }
    return groupFoldOpen(layer, stack, side: side) ?? true;
  }

  /// Whether the lane group [headerLaneId] heads is twirled open inside
  /// [layerId]'s lanes right now — the row's own (F-360), a V row's its
  /// track's ([rowTwirlsOf]). A LIVE read, as [isLayerLanesOpen] is.
  bool isLaneGroupOpen(LayerId layerId, String headerLaneId) =>
      rowTwirlsOf(
        _project.repository.requireProject(),
        layerId,
      )?.expandedLaneGroups.contains(headerLaneId) ??
      false;

  /// Whether [layerId]'s own eye is on RIGHT NOW.
  ///
  /// 🚨A LIVE READ, for the same reason as [isLayerOnTimesheet]: a caller
  /// holding a [Layer] captured at build time reads the value the last frame
  /// had, and the rail's bulk-drag needs the one the press just set.
  bool isLayerEyeOn(LayerId layerId) => _rowAnywhere(layerId).isVisible;

  /// Whether [layerId] is on the timesheet RIGHT NOW.
  ///
  /// 🚨A LIVE READ, and that is the point. A caller holding a [Layer] it
  /// captured at build time reads the value the LAST FRAME had, which stays
  /// wrong for the whole length of a gesture that already toggled it. The
  /// rail's bulk-drag needs the live one: the button under the finger fires
  /// on the DOWN (유저 2026-08-30) and the sweep spreads what that set, so a
  /// snapshot sends it the other way — measured, on one rail in one gesture:
  /// the eye column read live and swept correctly, the sheet column read a
  /// captured layer and swept backwards.
  bool isLayerOnTimesheet(LayerId layerId) =>
      _rowAnywhere(layerId).onTimesheet;

  /// Flips whether [layerId] is recorded on the timesheet output. One undo
  /// step; no controller rebuild — the flag never affects rendering.
  ///
  /// ANYWHERE lookup and a nullable cut (B5③ 2026-08-17): the storyboard
  /// rail reaches this for TRACK fixtures — S rows and the transition row —
  /// whose flag is the layer's own and must flip from a gap too. The cut id
  /// is command bookkeeping the write never reads.
  void toggleLayerTimesheet(LayerId layerId) {
    final layer = _rowAnywhere(layerId);
    _project.cutCommandCoordinator.setLayerTimesheet(
      cutId: _project.activeCutOrNull?.id,
      layerId: layerId,
      onTimesheet: !layer.onTimesheet,
    );
    _changes.notifyChanged();
  }

  /// Whether [layerId] clips to the layer below RIGHT NOW — a LIVE read, for
  /// the same reason as [isLayerOnTimesheet]: the clip column's sweep spreads
  /// what its press just set (F-475).
  bool isLayerClipping(LayerId layerId) => _rowAnywhere(layerId).clipsToBelow;

  /// Flips the layer's clip to the layer below (I-92) — one undo step.
  /// ↩️It was the fill's reference flag (R20-C2), which the display
  /// composite never read.
  void toggleLayerClip(LayerId layerId) {
    final layer = _project.layers.byId(layerId)!;
    _project.cutCommandCoordinator.setLayerClip(
      cutId: _project.requireActiveCut.id,
      layerId: layerId,
      clipsToBelow: !layer.clipsToBelow,
    );
    _changes.notifyChanged();
  }

  /// What [layerId] is shown through RIGHT NOW ([trackMatteOf]) — null for
  /// none, or a row no cut holds.
  TrackMatte? layerMatteOf(LayerId layerId) => switch (_rowInItsCut(layerId)) {
    (:final cut, :final layer) => trackMatteOf(cut.layers, layer),
    null => null,
  };

  /// The rows [layerId] can be shown through ([matteRowsOf]), as they stand
  /// in its cut's stack.
  List<Layer> matteRowsFor(LayerId layerId) => switch (_rowInItsCut(layerId)) {
    (:final cut, :final layer) => [...matteRowsOf(cut.layers, layer)],
    null => const [],
  };

  /// Shows [layerId] through row [lent] of its cut, or through none — one
  /// undo step; nothing where [lent] cannot lend it its shape
  /// ([matteRowsFor]) — itself, with the rest of a selection. How the matte
  /// is read stays as it was set ([setLayerMatteReading]).
  ///
  /// 🚨THE ROW LENT GOES OUT OF THE PICTURE ITSELF, its eye off in the same
  /// step, as After Effects does it: it is there for its shape, and its
  /// picture over the row it cuts would hide what it shows. Off by hand —
  /// so a solo ends with it ([_setEyesByHand]) —, and a press turns it back
  /// on: the matte reads it either way. Let go of, it stays off, as it does
  /// there.
  ///
  /// A 겸용's row is shown through its own cut's counterpart of the row lent
  /// (`UpdateLayerMatteCommand`), and that one goes out of its cut's picture
  /// too: an eye is each cut's own, but this one is the matte's doing.
  void setLayerMatteRow(LayerId layerId, LayerId? lent) {
    final standing = layerMatteOf(layerId);
    final cut = _rowInItsCut(layerId)?.cut;
    if (cut == null ||
        standing?.row == lent ||
        (lent != null &&
            !matteRowsFor(layerId).any((row) => row.id == lent))) {
      return;
    }
    void set() => _project.cutCommandCoordinator.setLayerMatte(
      cutId: cut.id,
      layerId: layerId,
      matte: lent == null
          ? null
          : standing?.copyWith(row: lent) ?? TrackMatte(row: lent),
    );
    if (lent == null) {
      set();
      _changes.notifyChanged();
      return;
    }
    _setEyesByHand(
      endsTheSolo: true,
      set: () {
        set();
        final project = _project.repository.requireProject();
        final lending = {
          for (final row in linkMirrorRows(
            project,
            cutId: cut.id,
            layerId: layerId,
          ))
            _rowAnywhere(row).matte?.row,
        };
        final shown = [
          for (final self in selvesInEveryCut(
            project,
            cutId: cut.id,
            layerId: lent,
          ))
            if (lending.contains(self.layerId) && isLayerEyeOn(self.layerId))
              self.layerId,
        ];
        if (shown.isNotEmpty) {
          _controllers.layerController.setLayersVisible(
            layerIds: shown,
            visible: false,
          );
        }
      },
    );
  }

  /// What of [layerId]'s matte cuts it: how bright it is or its alpha, and
  /// which side of it stays — one undo step; nothing on a row with none.
  void setLayerMatteReading(
    LayerId layerId, {
    bool? byLuminance,
    bool? inverted,
  }) {
    final standing = layerMatteOf(layerId);
    final cut = _rowInItsCut(layerId)?.cut;
    if (standing == null || cut == null) {
      return;
    }
    _project.cutCommandCoordinator.setLayerMatte(
      cutId: cut.id,
      layerId: layerId,
      matte: standing.copyWith(byLuminance: byLuminance, inverted: inverted),
    );
    _changes.notifyChanged();
  }

  // --- Legend bulk commands (R-toolbar round) -----------------------------
  //
  // One legend-flyout action sweeps every eligible layer of the active cut.
  // Semantics mirror the per-row toggles — and since 2026-08-29 that means
  // UNDOABLE for all of them (유저: 「눈을 껏다키든 뭐든 다 언두」). Every
  // bulk action lands as ONE entry, the way sheet/mark/clip
  // already did.

  /// Turns the timesheet flag on/off for every eligible layer — one undo.
  /// Track-owned rows join the sweep: SE rows since the SE mark/sheet fix,
  /// and the transition row since D31 gave its flag a printed column —
  /// the flag commands resolve through the anywhere lookup.
  void setAllLayersOnTimesheet(bool onTimesheet) {
    final swept = sweepActiveCutRows(
      project: _project,
      description: onTimesheet
          ? 'Add all layers to timesheet'
          : 'Remove all layers from timesheet',
      rows: (cut) => [
        ...cut.layers,
        ..._selection.activeTrack.seLayers,
        _selection.activeTrack.transitionLayer,
      ],
      // The sweep writes the flag on exactly the rows that OWN a switch
      // ([layerCarriesTimesheetToggle], the one law) — it used to spell
      // only half of it, so it flipped folder rows nothing can read or
      // turn back, while D31's transition row and the SE rows keep their
      // place here because their kinds do print.
      commandFor: (cut, layer) =>
          layerCarriesTimesheetToggle(layer) &&
              layer.onTimesheet != onTimesheet
          ? UpdateLayerTimesheetCommand(
              repository: _project.repository,
              cutId: cut.id,
              layerId: layer.id,
              onTimesheet: onTimesheet,
            )
          : null,
    );
    if (swept) {
      _changes.notifyChanged();
    }
  }

  /// Releases every layer's clip — one undo (cut-owned
  /// layers, like the sheet sweep).
  void clearAllClips() {
    final swept = sweepActiveCutRows(
      project: _project,
      description: 'Release all clipping',
      rows: (cut) => cut.layers,
      commandFor: (cut, layer) => layer.clipsToBelow
          ? UpdateLayerClipCommand(
              repository: _project.repository,
              cutId: cut.id,
              layerId: layer.id,
              clipsToBelow: false,
            )
          : null,
    );
    if (swept) {
      _changes.notifyChanged();
    }
  }

  /// Takes every row's track matte off it — one undo, as [clearAllClips].
  void clearAllMattes() {
    final swept = sweepActiveCutRows(
      project: _project,
      description: 'Release all track mattes',
      rows: (cut) => cut.layers,
      commandFor: (cut, layer) => layer.matte != null
          ? UpdateLayerMatteCommand(
              repository: _project.repository,
              cutId: cut.id,
              layerId: layer.id,
              matte: null,
            )
          : null,
    );
    if (swept) {
      _changes.notifyChanged();
    }
  }

  /// Whether [layerId]'s row can turn into [kind] now ([rowCanTurnInto]) —
  /// what its type button's menu offers (F-613).
  bool canChangeLayerKind(LayerId layerId, LayerKind kind) {
    final row = _rowInItsCut(layerId);
    return row != null &&
        rowCanTurnInto(
          _project.repository.requireProject(),
          cutId: row.cut.id,
          layerId: layerId,
          kind: kind,
        );
  }

  /// Turns [layerId]'s row into [kind] where it [canChangeLayerKind] — the
  /// type button's pick (F-613).
  ///
  /// ↩️The layer button's 「콘티 레이어」 row toggled the row stood on
  /// between animation and storyboard; 🗣️F-613 replaced that door with the
  /// type button (「레이어버튼의 콘티레이어로 변경은 입구 대체되니 삭제」),
  /// and its fill is this verb's.
  void changeLayerKind(LayerId layerId, LayerKind kind) {
    final row = _rowInItsCut(layerId);
    if (row == null ||
        row.layer.kind == kind ||
        !canChangeLayerKind(layerId, kind)) {
      return;
    }
    // One press, one undo. ↩️The cover and the kind were two: one undo left
    // the row covered, and a cut linked with it without its blocks (01-01).
    _project.historyManager.runAsOneStep('Change the layer type', () {
      if (kind == LayerKind.storyboard) {
        for (final member in linkMirrorTargets(
          _project.repository.requireProject(),
          cutId: row.cut.id,
          layerId: layerId,
        )) {
          _coverItsCut(member.cutId, member.layerId);
        }
      }
      _project.cutCommandCoordinator.updateLayerKind(
        cutId: row.cut.id,
        layerId: row.layer.id,
        kind: kind,
      );
    });
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// Lays the row ([cutId], [layerId]) over the whole of its cut — each of
  /// the rows linked with the one pressed, which turn with it. ↩️The one
  /// pressed alone was: the others were contes with holes.
  ///
  /// A storyboard row TILES its cut, so a row that becomes one is filled
  /// to cover before it changes kind — otherwise its holes would show as
  /// "X" cells in the timeline while the strip, which reads the coverage
  /// rule, showed none. An empty row takes a fresh blank panel, which is
  /// what a new storyboard row is born with.
  ///
  /// ↩️It took a whole new storyboard row's place (#752), the row's name
  /// carried over and nothing else — what the row wears went, its label
  /// first (F-424). The panel is the birth's; the row stays the row.
  /// ↩️The panel stood alone in its bank: a cut linked with this one lost
  /// every cel it showed there (상담 2027-01-01).
  ///
  /// 🚨A block past the conte's end stays where it is, as the store leaves
  /// one (`covering_storyboard_normalize.dart`): covering is no reason to
  /// lose a drawing. ↩️It went with the cover, and in a cut nobody looked at
  /// (상담 2027-01-01).
  void _coverItsCut(CutId cutId, LayerId layerId) {
    final project = _project.repository.requireProject();
    final layer = requireLayerAnywhere(project, layerId);
    final cutDuration = requireCut(project, cutId).duration;
    // The row's drawings stay where they are in the cut's frames; its
    // panels take the conte's timing from where the conte starts in them —
    // after the のりしろ an arriving O.L asks for (F-227).
    final conteStart = cutTransitionHandlesIn(project, cutId).head;
    final filled = storyboardTimelineFilledToCover(
      timeline: layer.timeline,
      cutDuration: cutDuration,
      conteStart: conteStart,
    );
    final blank = filled == null
        ? coveringCelFor(
            frameId: _frameIds.mintFrameId(layer.id),
            cutDuration: cutDuration,
          )
        : null;
    final covered = layer.copyWith(
      frames: [...layer.frames, ?blank?.frame],
      timeline: {
        ...?filled,
        ...?blank?.timeline,
        for (final MapEntry(key: start, value: block)
            in layer.timeline.entries)
          if (!block.ghost && start >= conteStart + cutDuration) start: block,
      },
    );
    if (covered != layer) {
      _controllers.timelineController.commitLayerTimelineDrag(
        before: layer,
        after: covered,
      );
    }
  }

  /// Whether [layerId]'s row rides its base synced — null for a row that is
  /// no attach row.
  bool? isAttachSynced(LayerId layerId) {
    final row = _rowInItsCut(layerId)?.layer;
    return row == null || !isAttachedLayer(row)
        ? null
        : isSyncedAttachedLayer(row);
  }

  /// Turns [layerId]'s attach row from synced to free, or back — a press on
  /// its arrow (🗣️I-229, 유저 2026-12-20: 「어태치 화살표아이콘 눌러서
  /// 어태치타입(프리,싱크) 변경가능하게」).
  ///
  /// Where its blocks are not its base's, it stays free and says so: the
  /// base's timing over them would put pictures of its own out of sight
  /// (`attachedLinksForSync`).
  void toggleAttachSynced(LayerId layerId) {
    final row = _rowInItsCut(layerId);
    if (row == null || !isAttachedLayer(row.layer)) {
      return;
    }
    final turned = _project.cutCommandCoordinator.turnAttachment(
      cutId: row.cut.id,
      layerId: row.layer.id,
      mode: isSyncedAttachedLayer(row.layer)
          ? AttachedMode.free
          : AttachedMode.synced,
    );
    if (!turned) {
      cursorNotices.show(AppText.strings.noticeAttachNotSynced);
      return;
    }
    _changes.refreshAfterCutCommand();
    _changes.notifyChanged();
  }

  /// [layerId]'s row and the cut writing it — the cut stood in for the
  /// timeline's rows, any cut for the conte rail's (I-73).
  ({Layer layer, Cut cut})? _rowInItsCut(LayerId layerId) {
    final project = _project.repository.requireProject();
    final cutId = cutWritingRow(
      project,
      layerId,
      standing: _project.activeCutId,
    );
    final cut = cutId == null ? null : _project.cutById(cutId);
    final layer = cut?.layers.byId(layerId);
    return layer == null ? null : (layer: layer, cut: cut!);
  }
}
