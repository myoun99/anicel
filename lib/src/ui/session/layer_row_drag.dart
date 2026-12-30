import '../../services/commands/reorder_track_command.dart';
import 'drags/row_order_drag.dart';
import '../../models/conte_group.dart' show conteRowAtSeat;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track_conte_row.dart' show trackConteRowOf;
import '../../models/track_id.dart';
import '../../models/track_projection_row.dart' show projectionRowInHand;
import 'package:flutter/foundation.dart';

import '../../models/media_asset.dart'
    show MediaAssetKind, mediaAssetKindForPath;
import '../timeline/layer_drop_policy.dart'
    show PointerInRow, RowPointer, newRowInsertionForSlot;
import '../timeline/layer_row_drag.dart'
    show
        ConteSeatRowSubject,
        EffectRowSubject,
        LayerRowDragState,
        LayerRowDragSubject,
        LayerRowSubject,
        MatteLinkSubject,
        MediaPlacementSubject;
import 'attach_fx_confirm.dart';
import 'lane_verbs.dart';
import 'session_roles.dart';
import 'row_selection.dart';
import 'effects_and_fx.dart';
import 'track_se_display.dart';

/// The LAYER ROW DRAG — picking a row up in the rail and dropping it on
/// another row, a track or an effect lane — as its own object: the order
/// drag in flight and the steps of it. The preview the rail paints stays on
/// the session: the UI reads it.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: one field of its own and eight
/// session members touched. It names the roles it needs in its constructor.
class LayerRowDrag {
  LayerRowDrag({
    required ProjectAccess project,
    required ChangeSink changes,
    required AttachFxConfirmController attachFxConfirm,
    required EffectsAndFx effectsAndFx,
    required LaneVerbs laneVerbs,
    required RowSelection rowSelectionVerbs,
    required TrackSeDisplay trackSe,
  }) : _project = project,
       _changes = changes,
       _attachFxConfirm = attachFxConfirm,
       _effectsAndFx = effectsAndFx,
       _laneVerbs = laneVerbs,
       _rowSelectionVerbs = rowSelectionVerbs,
       _trackSe = trackSe;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final AttachFxConfirmController _attachFxConfirm;
  final EffectsAndFx _effectsAndFx;
  final LaneVerbs _laneVerbs;
  final RowSelection _rowSelectionVerbs;
  final TrackSeDisplay _trackSe;

  /// A storyboard CONTE row's drag in flight (🗣️F-322, 유저 2026-10-09:
  /// 「선택범위 드래그로 어태치 조정」 · 「드래그로 어태치 순서이동」): the cut it
  /// is made in, and the track whose conte rows it moves. Null for every
  /// other drag.
  ///
  /// The rail's conte row is ONE row over every cut, and a seat's rows move
  /// together — the structure law carries a re-order made in one cut to the
  /// others (I-73-one-head-Q2). So the drag is the timeline's drag of that
  /// seat's row in one cut ([_seatMovedIn]): the rows the rail hands it are
  /// that cut's rows at their seats, and what the rail sees held is still
  /// its own row ([RowOrderDrag]'s `drawnAs`).
  ({CutId cutId, TrackId trackId})? _conteSeatDrag;

  /// The in-flight row-order drag ([RowOrderDrag]), or null. The plans, the
  /// caret labels and the four commit paths live on the drag class; these
  /// verbs are the session's unchanged face.
  RowOrderDrag? _rowOrderDrag;

  /// The row drag in flight, as the rails draw it. A notifier rather than a
  /// session notify: a drag moves per pointer step, and the only things
  /// that change are the caret and the lifted row's opacity.
  final ValueNotifier<LayerRowDragState?> inFlight =
      ValueNotifier<LayerRowDragState?>(null);

  void beginLayerRowDrag(LayerRowDragSubject subject) {
    final seat = subject is ConteSeatRowSubject
        ? _seatMovedIn(subject.rowId)
        : null;
    if (subject is ConteSeatRowSubject && seat == null) {
      return; // No cut holds a row at the seat: there is nothing to move.
    }
    _conteSeatDrag = seat == null
        ? null
        : (cutId: seat.cutId, trackId: seat.trackId);
    _rowOrderDrag = RowOrderDrag(
      subject: switch (subject) {
        _ when seat != null => LayerRowSubject(seat.layerId),
        // A conte rail's row names the layer in hand on it.
        EffectRowSubject(:final layerId, :final effectId) => EffectRowSubject(
          _rowSelectionVerbs.layerActedOn(layerId),
          effectId,
        ),
        _ => subject,
      },
      drawnAs: subject,
      channel: inFlight,
      tracksNow: () => _project.repository.requireProject().tracks,
      effectChainOf: _effectsAndFx.effectChainOf,
      trackSeAnywhere: _trackSe.trackSeAnywhere,
      activeCutOrNull: seat == null
          ? () => _project.activeCutOrNull
          : () => _project.cutById(seat.cutId),
      isTrackSeLayerId: _project.isTrackSeLayerId,
      rowSelectionCarriedBy: seat == null
          ? _rowSelectionVerbs.rowSelectionCarriedBy
          : (movingId) => _seatsCarriedBy(seat.cutId, movingId),
      mountModeFor: _project.cutCommandCoordinator.mountModeFor,
      commitTrackReorder:
          ({required fromIndex, required toIndex, required trackName}) {
            _project.historyManager.execute(
              ReorderTrackCommand(
                repository: _project.repository,
                fromIndex: fromIndex,
                toIndex: toIndex,
                trackName: trackName,
              ),
            );
            _changes.notifyChanged();
          },
      effectsCarriedBy: _effectsCarriedBy,
      rowTakesEffects: _laneVerbs.rowTakesEffects,
      commitEffects: (carried, {required into, required order}) {
        _laneVerbs.moveEffectsNamedByRows(carried, into: into, order: order);
        _changes.refreshAfterCutCommand(preferredActiveLayerId: into);
        _changes.notifyChanged();
      },
      commitSeOrder: ({required trackId, required order}) {
        _project.cutCommandCoordinator.setTrackSeOrder(
          trackId: trackId,
          order: order,
        );
        _changes.notifyChanged();
      },
      commitPlacement:
          ({
            required cutId,
            required plan,
            required subjectLayerId,
            required movedIds,
          }) {
            _project.cutCommandCoordinator.setLayerPlacement(
              cutId: cutId,
              order: plan.order,
              folderIds: plan.folderIds,
              movedIds: movedIds,
              // What the caret promised: the move AND the attach change it
              // named, as one undo step because it was one gesture.
              attach: plan.attach,
              description: 'Move layer',
            );
            _changes.refreshAfterCutCommand(
              preferredActiveLayerId: subjectLayerId,
            );
            _changes.notifyChanged();
          },
    );
  }

  /// The effects a drag on [pressed] carries: every one the rail's selection
  /// names while the pressed one is among them, that one alone when it is not
  /// — the layer rows' own rule ([RowSelection.rowsActedOnBy]).
  CarriedEffects _effectsCarriedBy(EffectRowSubject pressed) {
    final named = _laneVerbs.effectsNamedBySelectedRows;
    if (named.any(
      (each) =>
          each.row.id == pressed.layerId &&
          each.effects.contains(pressed.effectId),
    )) {
      return [
        for (final (:row, :effects) in named)
          (
            row: row,
            // As its chain holds them, whichever way the rail lists it.
            effects: [
              for (final effect in row.effects)
                if (effects.contains(effect.id)) effect.id,
            ],
          ),
      ];
    }
    final row = _laneVerbs.laneVerbLayerFor(pressed.layerId);
    return [
      if (row != null) (row: row, effects: [pressed.effectId]),
    ];
  }

  void updateTrackRowDrag(int slot) => _rowOrderDrag?.updateTrackRow(slot);

  void updateEffectRowDrag(
    LayerId layerId,
    List<EffectId> displayEffects,
    int slot, {
    LayerId? onRow,
  }) => _rowOrderDrag?.updateEffectRow(
    // A conte rail's row names the layer in hand on it.
    _rowSelectionVerbs.layerActedOn(layerId),
    drawn: (row: layerId, whole: onRow != null),
    gap: (effects: displayEffects, slot: slot),
  );

  void updateLayerRowDrag(
    List<Layer> displayLayers,
    int slot, {
    RowPointer? pointer,
  }) {
    final seat = _conteSeatDrag;
    if (seat == null) {
      _rowOrderDrag?.updateLayerRow(displayLayers, slot, pointer: pointer);
      return;
    }
    final cut = _project.cutById(seat.cutId);
    final rows = cut == null ? null : _seatRowsIn(cut, displayLayers);
    if (cut == null || rows == null) {
      return;
    }
    _rowOrderDrag?.updateLayerRow(
      rows,
      slot,
      // A conte row with no seat in [cut] is still a row the pointer stands
      // in, one the cut does not hold.
      pointer: switch (pointer) {
        PointerInRow(:final layerId) => PointerInRow(
          _seatRowIn(cut, layerId)?.id ?? layerId,
        ),
        _ => pointer,
      },
    );
  }

  void updateLayerRowDropOnRow(
    List<Layer> displayLayers,
    int slot,
    LayerId targetId,
  ) {
    // A conte row's drop ON a row is the timeline's drop on that seat's row
    // in the cut the drag is made in — a 공정 folder swallows it (I-99) —
    // lit on the rail's own row.
    //
    // ↩️It took the caret alone: 「a conte group's rows hold nothing to drop
    // into」 (10-10, a rule nobody asked for), which a folder of the group
    // makes untrue.
    final seat = _conteSeatDrag;
    if (seat == null) {
      _rowOrderDrag?.updateLayerRowDropOnRow(displayLayers, slot, targetId);
      return;
    }
    final cut = _project.cutById(seat.cutId);
    final rows = cut == null ? null : _seatRowsIn(cut, displayLayers);
    final target = cut == null ? null : _seatRowIn(cut, targetId);
    if (rows == null || target == null) {
      return;
    }
    _rowOrderDrag?.updateLayerRowDropOnRow(
      rows,
      slot,
      target.id,
      drawnTarget: targetId,
    );
  }

  void endLayerRowDrag() {
    final drag = _rowOrderDrag;
    if (drag == null) {
      return;
    }
    _conteSeatDrag = null;
    // ⚠️Asked BEFORE the commit, because committing is what destroys the fx
    // — and asked off the PLAN, so a drop that mounts nothing never opens a
    // dialog no matter what the dragged rows carry.
    final losing = drag.fxLostByThisDrop();
    if (losing.isEmpty) {
      _rowOrderDrag = null;
      drag.commit();
      return;
    }
    // The drag stays held until the answer arrives: nothing is committed and
    // nothing is discarded while the question is on screen.
    _attachFxConfirm.ask(
      rowNames: [for (final layer in losing) layer.name],
      answer: (proceed) {
        _rowOrderDrag = null;
        if (proceed) {
          drag.commit();
        } else {
          drag.cancel();
        }
      },
    );
  }

  void cancelLayerRowDrag() {
    _rowOrderDrag?.cancel();
    _rowOrderDrag = null;
    _conteSeatDrag = null;
  }

  /// The cut a storyboard conte row's drag is made in, and its row at the
  /// seat: the conte row's row in hand ([projectionRowInHand]) — the cut the
  /// session stands in's, so the move shows there as the timeline's would.
  /// Null while no cut holds a row at the seat.
  ({CutId cutId, TrackId trackId, LayerId layerId})? _seatMovedIn(
    LayerId rowId,
  ) {
    final address = trackConteRowOf(rowId);
    final inHand = address == null
        ? null
        : projectionRowInHand(
            _project.repository.requireProject(),
            rowId,
            standingIn: _project.activeCutId,
          );
    return inHand == null
        ? null
        : (
            cutId: inHand.cut.id,
            trackId: address!.trackId,
            layerId: inHand.row.id,
          );
  }

  /// [cut]'s row at the seat the conte row [rowId] names, or null.
  Layer? _seatRowIn(Cut cut, LayerId rowId) =>
      switch (trackConteRowOf(rowId)) {
        final address? => conteRowAtSeat(cut, address.seat),
        null => null,
      };

  /// [displayLayers] — a storyboard rail's conte rows — as [cut]'s rows at
  /// their seats; null when the cut holds no row at one of them: its slots
  /// would not be the rail's, and a group shaped otherwise is left as it is
  /// (the structure law's own answer).
  List<Layer>? _seatRowsIn(Cut cut, List<Layer> displayLayers) {
    final rows = <Layer>[];
    for (final shown in displayLayers) {
      final row = _seatRowIn(cut, shown.id);
      if (row == null) {
        return null;
      }
      rows.add(row);
    }
    return rows;
  }

  /// The rows a conte row's drag carries because they are SELECTED: the
  /// selected conte rows, as [cutId]'s rows at their seats — when [movingId]
  /// is one of them ([RowSelection.rowSelectionCarriedBy]'s rule).
  Set<LayerId> _seatsCarriedBy(CutId cutId, LayerId movingId) {
    final cut = _project.cutById(cutId);
    if (cut == null) {
      return const {};
    }
    final carried = <LayerId>{
      for (final row in _rowSelectionVerbs.rowSelection.value)
        if (row.owningLayerId case final rowId?)
          if (row is LayerRowAddress)
            if (_seatRowIn(cut, rowId) case final layer?) layer.id,
    };
    return carried.contains(movingId) ? carried : const {};
  }

  /// A file from the pool standing over the layer area at the gap [slot] of
  /// [displayLayers]: the caret a moved row raises, raised for the new row
  /// the drop would make — where [newRowInsertionForSlot] says one may go
  /// (「레이어 영역(가로선) → 새 레이어」).
  ///
  /// ⛔Never for a SOUND: round 6 sends a sound from the layer area to the
  /// SE rows by their rule (「소리파일: 추천대로 통일」), so a line at the
  /// pointer would promise a place the sound does not go.
  void showPlacementCaret(List<Layer> displayLayers, int slot, String path) {
    final cut = _project.activeCutOrNull;
    final legal =
        cut != null &&
        mediaAssetKindForPath(path) != MediaAssetKind.audio &&
        newRowInsertionForSlot(
              stack: cut.layers,
              displayRows: displayLayers,
              slot: slot,
            ) !=
            null;
    if (!legal) {
      clearPlacementCaret();
      return;
    }
    inFlight.value = LayerRowDragState(
      subject: const MediaPlacementSubject(),
      caretSlot: slot,
      legal: true,
    );
  }

  /// The file left the layer area, or was let go: its caret goes.
  void clearPlacementCaret() => _clearWhatIs<MediaPlacementSubject>();

  /// A matte drawn out of its button over the row [lent], which can take it:
  /// the row lights, as one a drop goes into does — null where it is over
  /// none, or was let go.
  void showMatteRow(LayerId? lent) {
    if (lent == null) {
      _clearWhatIs<MatteLinkSubject>();
      return;
    }
    inFlight.value = LayerRowDragState(
      subject: const MatteLinkSubject(),
      caretSlot: 0,
      legal: true,
      onRowTarget: lent,
    );
  }

  /// What a drag of no row raised on the rail goes — and only that, never a
  /// row drag's.
  void _clearWhatIs<S extends LayerRowDragSubject>() {
    if (inFlight.value?.subject is S) {
      inFlight.value = null;
    }
  }
}
