import 'dart:collection';

import 'audio_clip.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'timeline_exposure.dart';

/// Whether an AUTHORED exposure in [lane] still points at [frameId] — the
/// question every cel-lifetime decision is really asking.
///
/// 🚨⛔`!ghost`, and the filter is the whole fix for a measured defect.
/// A ghost is DERIVED: a repeat run recomputes its instances from the
/// authored exposure that owns them. Counting one as a reference means
/// "keep this cel because something that only exists while the cel's own
/// block exists is pointing at it" — circular, and it comes apart the
/// moment the block goes. Put an end-hold on an animation row and delete
/// the cel and you got `frames=1 / timeline={}`: the ghosts kept the cel
/// alive through the delete, then re-derived themselves out of existence
/// and left it orphaned.
///
/// ⚠️Measured before changing it, because the note that filed this said
/// "셀뱅크·undo 파급이라 별도 라운드": there is none. [BrushFrameStore]
/// has no removal API at all (it is append-only), so what leaves
/// `layer.frames` frees nothing there either way; and all three callers
/// build an `after` layer for a command whose undo restores `before`
/// wholesale, so the shape of an undo step does not change. The blast
/// radius is `layer.frames` and nothing else.
///
/// ⛔And no caller wants the other answer. Deletion, splice and relink
/// each ask "is this cel still spoken for by something a person wrote";
/// a ghost is never that.
bool laneExposesFrame(Map<int, TimelineExposure> lane, FrameId frameId) =>
    lane.values.any((exposure) => _authoredCelOf(exposure) == frameId);

/// The cel [exposure] shows as something a person WROTE; null for a ghost
/// — [laneExposesFrame]'s filter, stated once for the two questions asked
/// through it: whether a cel is exposed, and where ([laneBlockStarts]).
FrameId? _authoredCelOf(TimelineExposure exposure) =>
    exposure.isDrawing && !exposure.ghost ? exposure.frameId : null;

/// WHERE each cel of [lane] stands as a block a person wrote: the frames
/// its authored exposures start on, in order — [laneExposesFrame]'s
/// question asked of every cel at once, for the lists that send a person to
/// a block (F-284).
///
/// ⛔Authored only, and for [laneExposesFrame]'s reason: a ghost is what a
/// hold or a repeat projects from the block that owns it and it goes when
/// that block goes — the block is the place.
Map<FrameId, List<int>> laneBlockStarts(
  SplayTreeMap<int, TimelineExposure> lane,
) {
  final starts = <FrameId, List<int>>{};
  for (final MapEntry(key: start, value: exposure) in lane.entries) {
    if (_authoredCelOf(exposure) case final frameId?) {
      (starts[frameId] ??= []).add(start);
    }
  }
  return starts;
}

/// The lanes ONE cel bank is exposed through, besides the row being edited.
///
/// 🚨★F-136 (유저 2026-09-14): 「컷2에서 A레이어의 프레임 1을 지웠다고
/// 컷1에서도 삭제되거든? … 같은 컷 내에서 프레임1이 두개있을때, 한 프레임
/// 1을 삭제한다고 다른게 삭제되지않잖아. 똑같은거니까 법 통일해서 해결」 —
/// 「링크컷으로 연결되있을때」.
///
/// A linked row's cels live in a bank its link group SHARES ("레인만 각자"
/// — `UpdateLayerTimelineCommand`), and every member keeps
/// its own lane. The cel-lifetime decisions used to ask the edited row's
/// lane alone, so a delete in one 겸용 cut took the cel out of the bank and
/// the bank's mirror swept every other cut's blocks of it. ONE question
/// now, for the second 「1」 on the same row and for a 겸용 sibling alike:
/// does SOME lane of the bank still expose the cel?
///
/// [others] never holds the edited row's own lane: that one is the edit's
/// AFTER, which only the caller has.
class CelBankLanes {
  const CelBankLanes(this.others, {this.rows = const {}});

  /// A bank no other row shares — every unlinked row's.
  static const unshared = CelBankLanes([]);

  final List<Map<int, TimelineExposure>> others;

  /// The other rows linked with this one. A cel whose block goes to one of
  /// them is where it was: the bank it would leave is the one it comes to.
  /// ↩️A move took it out of the row it left as out of a bank of that row's
  /// own, and the block was swept from the row it had come to (상담
  /// 2027-01-01).
  final Set<LayerId> rows;

  /// Whether [frameId] is still exposed by some lane of the bank once
  /// [lane] is the edited row's own.
  bool exposes(FrameId frameId, {required Map<int, TimelineExposure> lane}) =>
      laneExposesFrame(lane, frameId) ||
      others.any((other) => laneExposesFrame(other, frameId));
}

/// [after] — an edit of [before] — less each cel the edit stopped
/// exposing that no lane of [bank] still shows: a cel leaves the row with
/// the last block that showed it (F-136), its linked sounds with it
/// (REC1-A).
///
/// ⚠️Only cels THIS edit orphaned. A layer may legitimately hold a cel no
/// exposure points at (drawn, then its block deleted), and "unreferenced
/// after" alone would take those out with it — an edit three rows away
/// silently emptying the bank.
///
/// ONE answer for every edit that takes blocks off a row — the delete,
/// the splice a retime makes, and a lead edge sweeping blocks away on
/// either axis (I-179). ↩️The first two spelled it each.
Layer layerLeavingWhatItOrphaned(
  Layer before,
  Layer after, {
  required CelBankLanes bank,
}) {
  final frames = [
    for (final frame in after.frames)
      if (bank.exposes(frame.id, lane: after.timeline) ||
          !laneExposesFrame(before.timeline, frame.id))
        frame,
  ];
  if (frames.length == after.frames.length) {
    return after;
  }
  return after.copyWith(
    frames: frames,
    audioClips: audioClipsOfFrames(after, frames),
  );
}

/// [layer]'s audio clips minus links to frames that are not in
/// [nextFrames] (REC1-A). A frame that leaves the layer takes its linked
/// sounds with it — the AudioClip contract: the sound belongs to the
/// instance. A kept dangling link plays nothing yet makes the media pool's
/// remove-guard refuse the asset forever.
List<AudioClip> audioClipsOfFrames(Layer layer, List<Frame> nextFrames) {
  if (layer.audioClips.isEmpty || identical(nextFrames, layer.frames)) {
    return layer.audioClips;
  }
  final liveIds = {for (final frame in nextFrames) frame.id};
  final kept = [
    for (final clip in layer.audioClips)
      if (liveIds.contains(clip.frameId)) clip,
  ];
  return kept.length == layer.audioClips.length ? layer.audioClips : kept;
}

/// [layer] with every drawing block of a key of [joins] showing that key's
/// value instead — 「같은 이름 = 같은 그림」 said by the blocks, never by two
/// drawings answering to one name — and each drawing a join leaves behind
/// gone from the bank, unless a lane of [bank] still shows it (F-136).
///
/// ONE join for the presses that link a drawing to another: a name given
/// (the frame rename, its link and 자동 이름 지정 —
/// `TimelineController.nameFramesForLayer`) and a direction block told
/// what another one says (I-72-direction-link).
Layer layerJoined(
  Layer layer,
  Map<FrameId, FrameId> joins, {
  required CelBankLanes bank,
}) {
  if (joins.isEmpty) {
    return layer;
  }
  final lane = SplayTreeMap.of({
    for (final MapEntry(key: index, value: exposure) in layer.timeline.entries)
      index: switch (exposure.isDrawing ? joins[exposure.frameId] : null) {
        final target? => exposure.copyWith(frameId: target),
        null => exposure,
      },
  });
  return layer.copyWith(
    timeline: lane,
    frames: [
      for (final frame in layer.frames)
        if (!joins.containsKey(frame.id) || bank.exposes(frame.id, lane: lane))
          frame,
    ],
  );
}
