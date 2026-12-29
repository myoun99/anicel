import 'package:flutter/foundation.dart';

import '../../../models/attached_layer_resolve.dart'
    show attachRowWearsBaseComposite, layerHasFxToLose;
import '../../../models/attached_mode.dart';
import '../../../models/cut.dart';
import '../../../models/cut_id.dart';
import '../../../models/layer.dart';
import '../../../models/layer_effect.dart';
import '../../../models/layer_id.dart';
import '../../../models/reorder_target.dart';
import '../../../models/track.dart';
import '../../../models/track_id.dart';
import '../../text/app_strings.dart';
import '../../text/model_vocabulary.dart';
import '../../timeline/layer_drop_policy.dart'
    show
        EffectCaret,
        LayerDropPlan,
        PointerInRow,
        RowPointer,
        layerDragRun,
        modelInsertionForSlot,
        resolveEffectDrop,
        resolveLayerDrop,
        resolveLayerDropOnRow,
        resolveTrackSeDrop;
import '../../timeline/layer_row_drag.dart'
    show
        EffectRowSubject,
        LayerRowDragState,
        LayerRowDragSubject,
        LayerRowSubject,
        TrackRowSubject;
import '../../timeline/timeline_section_policy.dart'
    show sectionedLayerOrder;
import '../../timeline/timeline_section_runs.dart'
    show timelineSectionRunsOf;

/// What a drag of effects carries: each row it takes some from, and which,
/// in the order that row's chain holds them.
typedef CarriedEffects = List<({Layer row, List<EffectId> effects})>;

/// What [carried] brings row [into] from the others.
List<LayerEffect> _arrivingFrom(CarriedEffects carried, LayerId into) => [
  for (final (:row, :effects) in carried)
    if (row.id != into)
      for (final effect in row.effects)
        if (effects.contains(effect.id)) effect,
];

/// Whether [chain] holds one of [arriving] already — a row made as another's
/// link shares its chain, so there is nowhere for that one to go.
bool _holdsAny(List<LayerEffect> chain, List<LayerEffect> arriving) {
  final held = {for (final effect in chain) effect.id};
  return arriving.any((effect) => held.contains(effect.id));
}

/// The row-order drag (layer / track / effect rows) as its own object.
///
/// It follows [EditorDragSession]'s lifecycle — begun by constructing it,
/// closed by exactly one of [commit] or [cancel], then discarded — without
/// implementing the interface: its update surface is FOUR caret verbs with
/// different shapes, not one scalar, and pretending otherwise would lie
/// about the family.
///
/// Its channel ([_channel], the session's `layerRowDrag`) carries the drawn
/// state — subject, caret, legality, the label the caret SAYS — but the
/// COMMIT reads only this object's fields: the plan held beside the drawn
/// state so the release does not resolve the landing a second time, and so
/// the drawn `legal` and the committed plan cannot disagree.
class RowOrderDrag {
  RowOrderDrag({
    required LayerRowDragSubject subject,
    LayerRowDragSubject? drawnAs,
    required ValueNotifier<LayerRowDragState?> channel,
    required List<Track> Function() tracksNow,
    required List<LayerEffect>? Function(LayerId) effectChainOf,
    required ({Track track, Layer layer})? Function(LayerId) trackSeAnywhere,
    required Cut? Function() activeCutOrNull,
    required bool Function(LayerId) isTrackSeLayerId,
    required Set<LayerId> Function(LayerId) rowSelectionCarriedBy,
    required CarriedEffects Function(EffectRowSubject pressed)
    effectsCarriedBy,
    required bool Function(LayerId row, Iterable<LayerEffect> effects)
    rowTakesEffects,
    required AttachedMode Function({
      required CutId cutId,
      required LayerId layerId,
      required LayerId baseId,
    })
    mountModeFor,
    required void Function({
      required int fromIndex,
      required int toIndex,
      required String trackName,
    })
    commitTrackReorder,
    required void Function(
      CarriedEffects carried, {
      required LayerId into,
      required List<LayerEffect> chain,
    })
    commitEffects,
    required void Function({
      required TrackId trackId,
      required List<LayerId> order,
    })
    commitSeOrder,
    required void Function({
      required CutId cutId,
      required LayerDropPlan plan,
      required LayerId subjectLayerId,
      required Set<LayerId> movedIds,
    })
    commitPlacement,
  }) : _subject = subject,
       _drawn = drawnAs ?? subject,
       _channel = channel,
       _tracksNow = tracksNow,
       _effectChainOf = effectChainOf,
       _trackSeAnywhere = trackSeAnywhere,
       _activeCutOrNull = activeCutOrNull,
       _isTrackSeLayerId = isTrackSeLayerId,
       _rowSelectionCarriedBy = rowSelectionCarriedBy,
       _effectsCarriedBy = effectsCarriedBy,
       _rowTakesEffects = rowTakesEffects,
       _mountModeFor = mountModeFor,
       _commitTrackReorder = commitTrackReorder,
       _commitEffects = commitEffects,
       _commitSeOrder = commitSeOrder,
       _commitPlacement = commitPlacement {
    _channel.value = LayerRowDragState(
      subject: _drawn,
      caretSlot: -1,
      legal: false,
    );
  }

  final LayerRowDragSubject _subject;

  /// What the rails see held: [_subject] itself, or the row a rail draws
  /// for it — a storyboard conte row moves its seat's row of one cut
  /// ([ConteSeatRowSubject], F-322), and its caret and its lift are that
  /// conte row's.
  final LayerRowDragSubject _drawn;
  final ValueNotifier<LayerRowDragState?> _channel;

  /// What releasing would commit — held beside the drawn state.
  LayerDropPlan? _plan;

  /// The rows this drop would MOUNT that carry fx of their own.
  ///
  /// 🚨An attach row authors no fx ([attachRowWearsBaseComposite] gates the
  /// switch, the Transform group and the Effects groups — but a row riding
  /// the conte authors its own, I-99), so mounting one
  /// that HAS fx throws it away. 유저 2026-08-29 asked to be told first —
  /// 「기존 fx가 사라집니다. 실행하겠습니까?」 — and only when there is
  /// something to lose, because a dialog nobody needed is a dialog people
  /// learn to dismiss.
  ///
  /// ⛔The question is asked through [layerHasFxToLose], never re-derived:
  /// 「fx」 means everything the fx panel shows, and three call sites
  /// spelling that out would be three chances to forget the name tag.
  List<Layer> fxLostByThisDrop() {
    final plan = _plan;
    final cut = _activeCutOrNull();
    if (plan == null || cut == null) {
      return const [];
    }
    final byId = {for (final layer in cut.layers) layer.id: layer};
    return [
      for (final mount in plan.attach.mounts)
        if (byId[mount.layerId] case final layer?)
          if (layerHasFxToLose(layer) &&
              // A row mounted on the conte keeps wearing its own (I-99).
              attachRowWearsBaseComposite(
                layer.copyWith(attachedToLayerId: mount.baseId),
                cut.layers,
              ))
            layer,
    ];
  }

  List<LayerId>? _seOrder;
  ({CarriedEffects carried, LayerId into, List<LayerEffect> chain})?
  _effectDrop;
  int? _trackSlot;

  final List<Track> Function() _tracksNow;
  final List<LayerEffect>? Function(LayerId) _effectChainOf;
  final ({Track track, Layer layer})? Function(LayerId) _trackSeAnywhere;
  final Cut? Function() _activeCutOrNull;
  final bool Function(LayerId) _isTrackSeLayerId;
  final Set<LayerId> Function(LayerId) _rowSelectionCarriedBy;
  final CarriedEffects Function(EffectRowSubject pressed) _effectsCarriedBy;
  final bool Function(LayerId row, Iterable<LayerEffect> effects)
  _rowTakesEffects;
  final AttachedMode Function({
    required CutId cutId,
    required LayerId layerId,
    required LayerId baseId,
  })
  _mountModeFor;

  /// The four commit paths, one per subject kind, each ONE undo step with
  /// its own epilogue behind it on the session.
  final void Function({
    required int fromIndex,
    required int toIndex,
    required String trackName,
  })
  _commitTrackReorder;
  final void Function(
    CarriedEffects carried, {
    required LayerId into,
    required List<LayerEffect> chain,
  })
  _commitEffects;
  final void Function({required TrackId trackId, required List<LayerId> order})
  _commitSeOrder;
  final void Function({
    required CutId cutId,
    required LayerDropPlan plan,
    required LayerId subjectLayerId,
    required Set<LayerId> movedIds,
  })
  _commitPlacement;

  /// R5 #9: the caret moved within the project's TRACK list.
  ///
  /// It is legal wherever it lands — tracks are a flat list with no
  /// folders, no attach and no 겸용 mirror, so there is nothing a slot can
  /// be refused for. That is why this holds a slot and not a plan.
  void updateTrackRow(int slot) {
    if (_subject is! TrackRowSubject) {
      return;
    }
    final clamped = slot.clamp(0, _tracksNow().length);
    _trackSlot = clamped;
    final state = _channel.value;
    if (state != null && state.caretSlot == clamped && state.legal) {
      return;
    }
    _channel.value = LayerRowDragState(
      subject: _drawn,
      caretSlot: clamped,
      legal: true,
    );
  }

  /// The caret moved in [layerId]'s effect CHAIN — the pressed effect's own,
  /// or another row's: 🗣️유저 2026-12-29, 「다 기존재료 쓰면 되는것들인데」,
  /// of effects chosen and moved as chosen layers are. [drawn] is the row as
  /// the rail names it — a conte row's own, over the layer in hand on it —,
  /// lit [whole] for a drop on the row itself, whose chain shows no gap.
  ///
  /// The chain's order is shared STRUCTURE, so the commit goes through the
  /// coordinator's `updateLayerEffects` — which mirrors the shape across
  /// the 겸용 link group. Building an `UpdateLayerEffectsCommand` here
  /// would drop that mirror silently, which is the trap that command's own
  /// doc names.
  void updateEffectRow(
    LayerId layerId, {
    required ({LayerId row, bool whole}) drawn,
    required EffectCaret at,
  }) {
    final subject = _subject;
    // The V row's chain rides the same drag through the carrier id (R4b) —
    // the gesture, the caret and the arithmetic are the layer rail's; only
    // the list being re-ordered differs.
    final chain = _effectChainOf(layerId);
    if (subject is! EffectRowSubject || chain == null) {
      return;
    }
    final carried = _effectsCarriedBy(subject);
    // Each of what comes from other rows, or the drop would leave some
    // behind unsaid.
    final arriving = _arrivingFrom(carried, layerId);
    final moving = [
      for (final (:row, :effects) in carried)
        for (final effect in row.id == layerId ? chain : row.effects)
          if (effects.contains(effect.id)) effect,
    ];
    final plan =
        arriving.isEmpty ||
            !_holdsAny(chain, arriving) && _rowTakesEffects(layerId, arriving)
        ? resolveEffectDrop(chain: chain, moving: moving, at: at)
        : null;
    _effectDrop = plan == null
        ? null
        : (carried: carried, into: layerId, chain: plan.chain);
    final onto = plan?.onto;
    _channel.value = LayerRowDragState(
      subject: _drawn,
      among: EffectRowSubject(drawn.row, subject.effectId),
      caretSlot: drawn.whole || onto != null ? -1 : at.slot,
      onRowTarget: drawn.whole ? drawn.row : null,
      onHeader: onto == null ? null : EffectRowSubject(drawn.row, onto),
      legal: plan != null,
      joinLabel: plan == null ? null : _effectDropLabel(moving, plan.chain),
    );
  }

  /// What a drop that makes a chain [after] does to the folder [moving] was
  /// in, said as a row's is ([_folderWord]).
  String? _effectDropLabel(List<LayerEffect> moving, List<LayerEffect> after) {
    final ids = {for (final effect in moving) effect.id};
    final outermost = moving.firstWhere(
      (effect) => !ids.contains(effect.folderId),
    );
    final landed = after.firstWhere((effect) => effect.id == outermost.id);
    return landed.folderId == outermost.folderId
        ? null
        : _folderWord(
            after.folderById(landed.folderId)?.labelFor(AppText.language),
          );
  }

  /// Into the folder called [name], or — given none — out of the one left.
  static String _folderWord(String? name) => name == null
      ? AppText.strings.tlDropOutOfFolder
      : AppText.strings.tlDropIntoFolderTemplate.replaceAll('{name}', name);

  /// The caret moved to [slot] of [displayLayers] — the list the SURFACE
  /// renders, which is what lets the model insertion be resolved without
  /// this verb knowing which way that rail runs.
  ///
  /// The caret says what the drop does (⑦). An override of that wording
  /// was threaded through here for a refusal worth naming; nothing ever
  /// passed one, so it went (2026-09-03).
  void updateLayerRow(
    List<Layer> displayLayers,
    int slot, {
    RowPointer? pointer,
  }) {
    final subject = _subject;
    if (subject is! LayerRowSubject) {
      return;
    }
    // The row's OWN track, not the selected one: an S row is a track
    // fixture and re-orders its own track's list wherever the open cut is.
    if (_trackSeAnywhere(subject.layerId)?.track case final seTrack?) {
      final landing = _nearestLanding(
        displayLayers,
        subject.layerId,
        slot,
        (probe) => resolveTrackSeDrop(
          seLayers: seTrack.seLayers,
          displayRows: displayLayers,
          movingId: subject.layerId,
          slot: probe,
        ),
      );
      _seOrder = landing?.value;
      _channel.value = LayerRowDragState(
        subject: _drawn,
        caretSlot: landing?.slot ?? slot,
        legal: landing != null,
      );
      return;
    }
    final cut = _activeCutOrNull();
    if (cut == null) {
      return;
    }
    final landing = _nearestLanding(
      displayLayers,
      subject.layerId,
      slot,
      _cutLandings(cut, displayLayers, subject.layerId, pointer),
    );
    final plan = landing?.value;
    _plan = plan;
    _channel.value = LayerRowDragState(
      subject: _drawn,
      caretSlot: landing?.slot ?? slot,
      legal: plan != null,
      joinLabel: _rowDropLabel(cut.id, cut.layers, subject.layerId, plan),
    );
  }

  /// What letting [movingId] go at a slot of [displayLayers] does to
  /// [cut]'s stack, asked slot by slot — null where it is no landing.
  LayerDropPlan? Function(int probe) _cutLandings(
    Cut cut,
    List<Layer> displayLayers,
    LayerId movingId,
    RowPointer? pointer,
  ) => (probe) {
    final stack = _listed(cut);
    final insertAt = modelInsertionForSlot(
      stack: stack,
      displayRows: displayLayers,
      slot: probe,
    );
    if (insertAt == null) {
      return null;
    }
    LayerDropPlan? read(RowPointer? at) => resolveLayerDrop(
      stack: stack,
      movingId: movingId,
      insertAt: insertAt,
      pointer: at,
      alsoMoving: _rowSelectionCarriedBy(movingId),
    );
    // 결정 6 at ONE gap: the half the pointer is in picks a boundary's
    // meaning (F-31②), and where that meaning is no landing — a row riding
    // the conte is never let go — the gap's other meaning is the last place
    // the row can reach that way, read as if the pointer still stood on the
    // row itself. Left to the walk instead, the caret fell a row INSIDE
    // while the pointer was at the edge and came back to the edge once it
    // went further (F-393's sweep, 10-18).
    return read(pointer) ??
        (pointer == null ? null : read(PointerInRow(movingId)));
  };

  /// 결정 6 (유저 확정 2026-08-22) — **THE CARET STANDS AT THE NEAREST SLOT
  /// THAT WOULD ACTUALLY LAND**, searching back toward the row's own place.
  ///
  /// > 「놓을 수 없는 곳엔 선을 안 그리고, 커서가 넘어가면 **갈 수 있는 마지막
  /// > 자리에 붙여둔다** — 전 섹션 공통」
  ///
  /// 🎯**One law, not two.** The rail already refused to draw a caret it had
  /// called illegal (the painter gates on `legal`), so the visible half of the
  /// complaint was the OTHER half: past the last legal slot the line did not
  /// stay put, it VANISHED — the drag looked dead while it was merely being
  /// asked for something it could not do. Pinning to the nearest landing makes
  /// the first clause moot rather than implementing it twice: there is no
  /// "illegal caret" state left to hide.
  ///
  /// ⛔The search stops AT the row's own place rather than passing through it.
  /// A run owns the gaps at both its ends and putting it back there changes
  /// nothing (④, 2026-08-12) — walking past would let a drag that has gone
  /// nowhere draw a caret on the far side, which is the announcement ④
  /// removed. So "nothing legal between here and home" still draws nothing.
  /// (The home gaps are still ASKED: letting go of a group where the row
  /// stands is a landing — F-312, [resolveLayerDrop].)
  ///
  /// ⚠️It walks one slot at a time because legality is not an interval: a
  /// section boundary, a group that cannot be split and a folder run all
  /// refuse for different reasons and can sit in any arrangement. The walk
  /// only runs when the slot under the pointer is already refused, and it is
  /// bounded by the distance home, so an ordinary in-section drag pays one
  /// resolve exactly as before.
  ({int slot, T value})? _nearestLanding<T>(
    List<Layer> displayLayers,
    LayerId movingId,
    int slot,
    T? Function(int probe) resolveAt,
  ) {
    final home = displayLayers.indexWhere((layer) => layer.id == movingId);
    // The two gaps the row itself occupies; a caret in neither direction has
    // anywhere to walk to when the row is not on this surface at all.
    final lower = home < 0 ? slot : home;
    final upper = home < 0 ? slot : home + 1;
    var probe = slot.clamp(0, displayLayers.length);
    while (true) {
      final value = resolveAt(probe);
      if (value != null) {
        return (
          slot: _drawnInItsSection(displayLayers, movingId, probe),
          value: value,
        );
      }
      if (probe >= lower && probe <= upper) {
        return null;
      }
      probe += probe > upper ? -1 : 1;
    }
  }

  /// R5 #15: the pointer is ON [targetId] rather than between rows.
  ///
  /// The intent a caret cannot carry: a folder with no members has no gap
  /// that means "inside it", and a base with no riders has none either.
  /// Everything past the intent is [resolveLayerDropOnRow]'s, which hands
  /// the ordinary resolver the same stack — so an on-row landing and a gap
  /// landing cannot disagree about what is legal.
  ///
  /// [drawnTarget] is the row the rail lights for [targetId] where it names
  /// that row otherwise — a conte row's address, as [drawnAs] is its
  /// subject's.
  void updateLayerRowDropOnRow(
    List<Layer> displayLayers,
    int slot,
    LayerId targetId, {
    LayerId? drawnTarget,
  }) {
    final subject = _subject;
    final cut = _activeCutOrNull();
    // Track-owned SE rows re-order a flat list of their own and hold
    // nothing, so they have no inside to drop into.
    if (subject is! LayerRowSubject ||
        cut == null ||
        _isTrackSeLayerId(subject.layerId)) {
      updateLayerRow(displayLayers, slot);
      return;
    }
    // THE RULE (user, 2026-08-09): ON a row is a STRUCTURAL drop — into the
    // folder, onto the base as its rider, or (F-312) into the group an
    // attach row rides. BETWEEN rows is a move. That a full row of travel
    // therefore stops being "nudge it past its neighbour" is not a
    // collision, it is the point: the gap is where repositioning lives,
    // and the gap is half a row away.
    //
    // The two read cleanly against the arithmetic already here — travelling
    // a whole number of rows preserves where in a row you grabbed, so a
    // FULL row lands dead centre of the next one (structural) and a HALF
    // row lands on the boundary (the caret, one step). The "half a row is
    // one step" rule this drag has always used is the same sentence read
    // from the other end.
    final plan = resolveLayerDropOnRow(
      stack: _listed(cut),
      movingId: subject.layerId,
      targetId: targetId,
      alsoMoving: _rowSelectionCarriedBy(subject.layerId),
    );
    if (plan == null) {
      // Nothing there can swallow it — an SE row, a camera row, a base that
      // already carries riders, an attach row of the run's own group. The
      // gap under the pointer is still a perfectly good landing, so the
      // caret comes back rather than the drag going dead.
      //
      // 🪦⑦ had ONE exception with a notice — a folder carrying a folder,
      // because an organizer was FLAT. 유저 2026-08-29 lifted that ban, so
      // the notice went with it: an anwer nobody refuses any more is a
      // sentence that would only confuse whoever reads it next.
      //
      // The pointer is still IN that row, so the gap hears it: a band with
      // no say of its own was the one place a boundary's half went unread,
      // and kept a row in its group from the middle of the row past it.
      updateLayerRow(displayLayers, slot, pointer: PointerInRow(targetId));
      return;
    }
    _plan = plan;
    _seOrder = null;
    _channel.value = LayerRowDragState(
      subject: _drawn,
      caretSlot: -1,
      legal: true,
      onRowTarget: drawnTarget ?? targetId,
      joinLabel: _rowDropLabel(cut.id, cut.layers, subject.layerId, plan),
    );
  }

  /// What the drop would DO beyond re-ordering, named — or null when it only
  /// re-orders. The parts of a drop that outlive the gesture are the parts
  /// the caret spells out, and it says them in order of how much they change:
  /// becoming an attach row, ceasing to be one, then folder membership.
  String? _rowDropLabel(
    CutId cutId,
    List<Layer> stack,
    LayerId movingId,
    LayerDropPlan? plan,
  ) {
    if (plan == null) {
      return null;
    }
    // ⑦: a folder drop carries several mounts, but they share a base and a
    // side — the caret names the base, so the first one speaks for all.
    final mount = plan.attach.mounts.firstOrNull;
    if (mount != null) {
      final base = stack.byId(mount.baseId);
      final mode = _mountModeFor(
        cutId: cutId,
        layerId: mount.layerId,
        baseId: mount.baseId,
      );
      // SYNCED and FREE are different promises about the row's timing, so
      // the caret names which one rather than just "attach".
      return base == null
          ? null
          : AppText.strings.tlDropAttach(
              base.name,
              synced: mode == AttachedMode.synced,
            );
    }
    // A folder carried out of a group detaches its MEMBERS, not the row the
    // pointer holds, so the question is whether anything detaches at all.
    if (plan.attach.detachIds.isNotEmpty) {
      return AppText.strings.tlDropDetachAttach;
    }
    if (!plan.folderIds.containsKey(movingId)) {
      return null;
    }
    final joined = plan.joinedFolderId;
    if (joined == null) {
      return _folderWord(null);
    }
    final folder = stack.byId(joined);
    return folder == null ? null : _folderWord(folder.name);
  }

  void commit() {
    final plan = _plan;
    final seOrder = _seOrder;
    final effectDrop = _effectDrop;
    final trackSlot = _trackSlot;
    final subject = _subject;
    cancel();
    if (subject is TrackRowSubject) {
      // R5 #9. The caret is a SLOT (between rows) and the model wants a
      // TARGET: landing after yourself means one fewer position once you
      // are lifted out. That sentence is now [reorderTargetForSlot]'s, and
      // this is the boundary it names — the brush rail had the same
      // arithmetic written differently and got it wrong (유저 2026-09-10,
      // a group that would not go to the bottom).
      final tracks = _tracksNow();
      final from = tracks.indexWhere((track) => track.id == subject.trackId);
      if (trackSlot == null || from < 0) {
        return;
      }
      final to = reorderTargetForSlot(slot: trackSlot, movedIndex: from);
      if (to == from) {
        return;
      }
      _commitTrackReorder(
        fromIndex: from,
        toIndex: to,
        trackName: tracks[from].name,
      );
      return;
    }
    if (effectDrop case (:final carried, :final into, :final chain)) {
      _commitEffects(carried, into: into, chain: chain);
      return;
    }
    final cut = _activeCutOrNull();
    if (subject is! LayerRowSubject) {
      return;
    }
    if (seOrder != null) {
      // The track the dragged row BELONGS to. This used to commit to the
      // selected track, which is why the rail only offered the drag while
      // that track held the open cut — the gate was a guard against this
      // line, not a rule anyone wanted.
      final seTrack = _trackSeAnywhere(subject.layerId)?.track;
      if (seTrack != null) {
        _commitSeOrder(trackId: seTrack.id, order: seOrder);
      }
      return;
    }
    if (plan == null || cut == null) {
      return;
    }
    final run = layerDragRun(cut.layers, subject.layerId);
    if (run == null) {
      return;
    }
    _commitPlacement(
      cutId: cut.id,
      plan: plan,
      subjectLayerId: subject.layerId,
      movedIds: {
        for (final layer in cut.layers.sublist(run.start, run.endExclusive))
          layer.id,
      },
    );
  }

  void cancel() {
    _plan = null;
    _seOrder = null;
    _effectDrop = null;
    _trackSlot = null;
    _channel.value = null;
  }
}

/// [cut]'s stack as the surfaces list it: what a gap is a gap of
/// ([sectionedLayerOrder]). A plan's order is the whole stack, so a landing
/// writes it so.
///
/// 🗣️F-538 (유저 2026-11-02): 「선택한 레이어를 TAP레이어 밑에 드래그로
/// 움직이는게 불가능」 · 「액션란 양 끝? 해당 란 양 끝에 옮기는게
/// 불가능한듯」. ↩️A drop read `cut.layers`, and a row is made over the row
/// stood on, whichever section that is (`newRowPlacementOn`): with ACTION's
/// rows across the camera's there, the ends of ACTION stood against the
/// wrong rows, and over the camera's the stack ran the other way against
/// the list.
List<Layer> _listed(Cut cut) => sectionedLayerOrder(cut.layers);

/// [slot] as the caret DRAWS it: a landing found past the end of the moving
/// row's section — over the rows of another, which draw no line (a camera
/// row is no drop target) — is the seat at the section's own edge on that
/// side, and its line stands there.
///
/// 🗣️F-423 (유저 2026-10-20): 「선택한 파일을 폴더 위로 옮기는게 불가. 위
/// 폴더밖에 레이어가 존재해야만 이동되는거같은데」 — a member of the top
/// folder carried up over the camera's rows landed out of the folder all
/// along, but its line stood on the transitions row, which draws none.
int _drawnInItsSection(
  List<Layer> displayLayers,
  LayerId movingId,
  int slot,
) {
  final home = displayLayers.indexWhere((layer) => layer.id == movingId);
  for (final run in timelineSectionRunsOf(displayLayers, (row) => row.kind)) {
    final end = run.startRowIndex + run.rowCount;
    if (home >= run.startRowIndex && home < end) {
      return slot.clamp(run.startRowIndex, end);
    }
  }
  return slot;
}
