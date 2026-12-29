import 'dart:collection';
import 'dart:math' as math;

import 'camera_pose.dart';
import 'canvas_size.dart';
import 'layer_id.dart';
import 'property_track.dart';
import 'rows_of_numbers.dart';
import 'transform_track.dart';

/// The frames a camera's three lanes are keyed on, each its own — the
/// position, the scale and the turn, as After Effects keys them apart and
/// as the files an import reads key them (I-89 ⑦).
typedef CameraKeyFrames = ({
  Iterable<int> position,
  Iterable<int> scale,
  Iterable<int> rotation,
});

/// Per-cut camera animation: camera poses keyframed by playback frame index.
///
/// A thin cut-level wrapper over the shared [TransformTrack] mechanics (the
/// same track type layer transforms use). An empty track means the cut has
/// no camera work; consumers fall back to the default pose (canvas centered,
/// the frame at its own size, no rotation).
///
/// ⚠️WHERE A CAMERA'S POSE GOES IN AND COMES OUT. The track keys a scale an
/// axis and speaks [TransformPose]; a camera has one (F-256-Q1, the
/// option 유저 chose on 2026-10-06 says so in its own terms: 「카메라는 줌
/// 하나 그대로」), which this writes to both axes and reads back as the one
/// it is.
class CutCamera {
  /// [keyframes] as keys on every lane, running straight between them
  /// ([TransformTrack.new]) — a camera set whole, as an import sets a still
  /// one; a key written new is smooth ([withKeyframe]). ↩️An import's
  /// MOVING camera was kept here too; it keys each lane where its file does
  /// now (`cutCameraOfFramePoses`, I-89 ⑦).
  CutCamera({Map<int, CameraPose>? keyframes})
    : track = TransformTrack(
        keyframes: keyframes == null
            ? null
            : {
                for (final entry in keyframes.entries)
                  entry.key: TransformPose.ofCamera(entry.value),
              },
      );

  const CutCamera.fromTrack(this.track);

  factory CutCamera.empty() => CutCamera();

  final TransformTrack track;

  SplayTreeMap<int, CameraPose> get keyframes => SplayTreeMap.of({
    for (final entry in track.keyframes.entries)
      entry.key: entry.value.toCameraPose(),
  });

  bool get isEmpty => track.isEmpty;
  bool get isNotEmpty => track.isNotEmpty;

  CameraPose? keyframeAt(int frameIndex) =>
      track.keyframeAt(frameIndex)?.toCameraPose();

  CutCamera withKeyframe(int frameIndex, CameraPose pose) {
    return CutCamera.fromTrack(
      track.withKeyframe(frameIndex, TransformPose.ofCamera(pose)),
    );
  }

  CutCamera withoutKeyframe(int frameIndex) {
    return CutCamera.fromTrack(track.withoutKeyframe(frameIndex));
  }

  /// This with the rows its expressions ask for in layers called by what
  /// [rowOf] says those layers are now — a copied cut's
  /// ([Layer.namingRows]).
  CutCamera namingRows(LayerId? Function(LayerId row) rowOf) =>
      CutCamera.fromTrack(
        transformWithRowsOfNumbers(
          track,
          followedLayersNamed(rowOf),
          rest: null,
        ),
      );

  /// As saved by a cut of [canvas], whose middle it rests on.
  Map<String, dynamic> toJson({CanvasSize? canvas}) {
    final json = track.toJson(
      rest: canvas == null ? null : defaultCameraPoseFor(canvas).center,
    );
    final scale = json.remove(_trackScaleWord);
    return {...json, _frameScaleWord: ?scale};
  }

  factory CutCamera.fromJson(Map<String, dynamic> json) => CutCamera.fromTrack(
    TransformTrack.fromJson({...json, _trackScaleWord: json[_frameScaleWord]}),
  );

  /// The word a camera's Scale lane is saved under, its frame's size
  /// ([CameraPose.scale]).
  ///
  /// ⛔Not the track's own ([_trackScaleWord]), under which a format before 46
  /// saved how large the PICTURE was (`carryAnicelProjectUp`): a reader of
  /// those, 1.0.1 the last of them, would show every camera turned over, with
  /// no word. It passes over this one, and says that a newer Anicel saved the
  /// file. 🗣️The way 유저 chose for the colour key (fx-color-key-opacity-Q1,
  /// 2026-12-18): 「열되 컬러키만 경고로」. What such a reader shows is written
  /// for it beside this, by the file (`savedCutJson`), and never read here.
  static const String _frameScaleWord = 'frameScale';
  static const String _trackScaleWord = 'scale';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is CutCamera && other.track == track;

  @override
  int get hashCode => track.hashCode;

  @override
  String toString() => 'CutCamera(keyframes: $keyframes)';
}

/// Whether a camera key can stand on [frame] of a cut drawn for
/// [drawnFrameCount] frames — its own frames, the のりしろ an O.L asks
/// included. 🗣️I-73-camera-row-Q2 (유저 2026-10-09: 「콘티처럼 컷밖으로
/// 못나가게 클리핑」 → `own-frames`): a camera key lives there and nowhere
/// else, so the verbs that make one ask this first.
bool cameraKeyFits(int frame, {required int drawnFrameCount}) =>
    frame >= 0 && frame < drawnFrameCount;

/// Whether writing [after] over [before] puts no camera key out of a cut
/// drawn for [drawnFrameCount] frames ([cameraKeyFits]): none made there,
/// none moved there — the verbs that make a key at a frame, move a range
/// of them or drag the frame on the canvas all ask it of what they would
/// write.
///
/// A key already out there is not put out by this write, so it may stay
/// or be taken away: no edit of the cuts leaves one past the end
/// ([cameraFollowingItsEnd]), but a file can bring one in, and a camera
/// that refused every write while it stood would have no way back in.
bool cameraWriteKeepsKeysIn(
  TransformTrack before,
  TransformTrack after, {
  required int drawnFrameCount,
}) {
  final had = before.keyedFrames;
  return after.keyedFrames.every(
    (frame) =>
        had.contains(frame) ||
        cameraKeyFits(frame, drawnFrameCount: drawnFrameCount),
  );
}

/// [camera] as its cut's last drawn frame moves from [previousLastFrame] to
/// [lastFrame] — every key it has on the frames it was drawn for kept on
/// the frames it is drawn for (I-73-camera-row-Q2: 「밖엔 애초에
/// 존재못하게」), its pose, type and name its own.
///
/// - **Grown**: the key on [previousLastFrame] moves to [lastFrame], on
///   every lane that keys it and has nothing there yet. 🗣️Q4 (유저
///   2026-10-09): 「끝 칸의 키는 늘릴때나 줄일때 컷 끝에 붙어있기만 하면되.
///   위치만 이동되도록」. The key on the FIRST frame needs nothing: frame 0
///   is where the cut begins however it is trimmed.
/// - **Shrunk**: the end pushes every key it meets in ahead of it, each on
///   a frame of its own ([_framesPushedIn]), the end key leading them.
///   🗣️F-541 (유저 2026-11-02): 「cam 키가 중간에 있으면 처음 컷엣지
///   드래그시 거기서 멈추고 다시 드래그해야 시작되는데, 그냥 안멈추고
///   만나면 밀어버리면 되지않나? 기존 규칙 그대로 참고하면서」 — the
///   bulldozer a block's front edge is (I-21 「불도저로 쭉 미는느낌」), which
///   a hand drives as far as the keys have frames ([cameraDrawnFrameFloor]).
///   One law for that and for a shrink that comes at once, an O.L taken
///   away or a cut moved off its O.L — 🗣️Q7 (유저 2026-10-09): 「OL삭제한다거나
///   하면 키를 컷 길이 줄이는거랑 동일하게 … 동일한 규칙으로 키를 앞당긴다」.
///   Only that one can outrun the frames: a key pushed past frame 0 takes
///   that frame — I-73-camera-row-Q8 (→ `moved`): 「컷길이 조절할때랑
///   같은규칙으로 최대한 통일」. ↩️A hand stopped short of every key but the
///   end's, and a shrink at once brought keys in by the frames that went,
///   so one landing on another took its frame.
///
/// ⚠️The step back is not this move the other way: what came in stays in
/// as the cut grows again, so the commands that move a cut's end put their
/// cameras back on the way back (`CamerasFollowTheirEnds`) — and, passing
/// through layouts on the way, settle them from where they found them.
///
/// ⚠️A cut of one frame has its key on both ends at once: it stays on the
/// first as the cut grows.
CutCamera cameraFollowingItsEnd(
  CutCamera camera, {
  required int lastFrame,
  required int previousLastFrame,
}) {
  if (lastFrame < 0 || lastFrame == previousLastFrame) {
    return camera;
  }
  if (lastFrame > previousLastFrame) {
    return previousLastFrame <= 0
        ? camera
        : _cameraWithEachLane(
            camera,
            <T>(lane) => _laneWithEndKeyOut(
              lane,
              lastFrame: lastFrame,
              previousLastFrame: previousLastFrame,
            ),
          );
  }
  final seats = _seatsPushedIn(
    camera.track.keyedFrames,
    lastFrame: lastFrame,
    previousLastFrame: previousLastFrame,
  );
  return _cameraWithEachLane(
    camera,
    <T>(lane) => _laneWithFramesMoved(lane, seats),
  );
}

/// Where the keys on [frames], first to last, sit as the end comes in from
/// [previousLastFrame] to [lastFrame]: each on [lastFrame] or a frame short
/// of the key behind it, whichever is sooner, down to frame 0 — one map for
/// every lane, so a key two lanes share stays one key. A key that was past
/// [previousLastFrame] already is not this write's to move.
Map<int, int> _seatsPushedIn(
  Set<int> frames, {
  required int lastFrame,
  required int previousLastFrame,
}) {
  final seats = <int, int>{};
  var room = lastFrame;
  for (final frame in frames.toList().reversed) {
    if (frame > previousLastFrame) {
      continue;
    }
    final seat = math.min(frame, math.max(0, room));
    seats[frame] = seat;
    room = seat - 1;
  }
  return seats;
}

/// [lane] with its key on [previousLastFrame] on [lastFrame], unless
/// [lastFrame] is keyed already.
PropertyTrack<T> _laneWithEndKeyOut<T>(
  PropertyTrack<T> lane, {
  required int lastFrame,
  required int previousLastFrame,
}) {
  final key = lane.keys[previousLastFrame];
  if (key == null || lane.keys.containsKey(lastFrame)) {
    return lane;
  }
  return lane.withKeys({
    for (final entry in lane.keys.entries)
      if (entry.key != previousLastFrame) entry.key: entry.value,
    lastFrame: key,
  });
}

/// [lane] with its keys on the frames of [moved] on the frames it says —
/// written after the keys that stay, first to last, so one that lands on
/// another takes its frame.
PropertyTrack<T> _laneWithFramesMoved<T>(
  PropertyTrack<T> lane,
  Map<int, int> moved,
) => lane.withKeys({
  for (final entry in lane.keys.entries)
    if (!moved.containsKey(entry.key)) entry.key: entry.value,
  for (final entry in lane.keys.entries)
    ?moved[entry.key]: entry.value,
});

/// [camera] with [edit] applied to each of its lanes — the very camera
/// when it changed none.
CutCamera _cameraWithEachLane(
  CutCamera camera,
  PropertyTrack<T> Function<T>(PropertyTrack<T> lane) edit,
) {
  final track = camera.track;
  final next = TransformTrack.properties(
    anchorPoint: edit(track.anchorPoint),
    position: edit(track.position),
    halves: switch (track.halves) {
      (:final x, :final y) => (x: edit(x), y: edit(y)),
      null => null,
    },
    scale: edit(track.scale),
    rotation: edit(track.rotation),
    opacity: edit(track.opacity),
  );
  return next == track ? camera : CutCamera.fromTrack(next);
}

/// The fewest frames a cut drawn for [drawnFrameCount] frames may be drawn
/// for and keep [camera]'s keys on them: the end pushes them in
/// ([cameraFollowingItsEnd]), so a frame to each. The camera lives inside
/// its cut, as the conte does (`minimumCutDurationFor`, 유저 2026-07-27): a
/// shrink stops where the keys have no frames left, rather than lose one.
///
/// A key already past the end bounds nothing: it is not the shrink's to
/// keep in ([cameraWriteKeepsKeysIn] lets it stand for the same reason), and
/// counting it would stop every shrink of its cut. ↩️It counted: a key a
/// file left at frame 40 of a 30-frame cut held the cut's end and its
/// O.L's edge where they were.
int cameraDrawnFrameFloor(CutCamera camera, {required int drawnFrameCount}) {
  final inside = camera.track.keyedFrames.where(
    (frame) => frame < drawnFrameCount,
  );
  return math.max(1, inside.length);
}
