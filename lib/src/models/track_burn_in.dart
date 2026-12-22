import 'project_frame_rate.dart' show durationSecondsAndFrames;
import 'se_name_tag.dart';
import 'transform_track.dart';

/// The V row's BURN-IN: the cut and its panel, the time in the cut and the
/// time in the film, written over the picture — the review copy's window
/// burn. A fixed fx of the row, off until it is switched on.
///
/// 🗣️I-234 (유저 2026-12-21): 「콘티패널의 컷 행 고정fx로서 … 내용은 화면에
/// Cut 0101 - p1 00:00:00:01처럼 캔버스에 뭔가 글자 표시하는용 … 이 볼드는
/// 컷의 현재 초수표시임. 그리고 추가로 영상 전체 초수도 표시」, and I-234-Q1
/// (2026-12-22): 「오른쪽 위 한 덩이」 — carried whole, as an S row's name
/// tag is.
///
/// It is that tag, of another kind ([SeNameTagKind.burnIn]): the same
/// letters in the same box, keyed by the same lanes, posed in the shot by
/// the same transform. What it says is no part of it — the film says it
/// (`burnInText`).
class TrackBurnIn {
  TrackBurnIn({
    this.enabled = false,
    this.tag = SeNameTag.burnIn,
    TransformTrack? pose,
  }) : pose = pose ?? TransformTrack.empty();

  /// A track's until something of it is set.
  static final TrackBurnIn untouched = TrackBurnIn();

  final bool enabled;
  final SeNameTag tag;

  /// Where it is carried from the shot's top right corner, as an S row's
  /// transform carries its tag: on the track's frames, in the shot.
  final TransformTrack pose;

  TrackBurnIn copyWith({
    bool? enabled,
    SeNameTag? tag,
    TransformTrack? pose,
  }) => TrackBurnIn(
    enabled: enabled ?? this.enabled,
    tag: tag ?? this.tag,
    pose: pose ?? this.pose,
  );

  Map<String, dynamic> toJson() => {
    if (enabled) 'enabled': true,
    if (tag != SeNameTag.burnIn) 'tag': tag.toJson(),
    if (!pose.isUntouched) 'transform': pose.toJson(),
  };

  factory TrackBurnIn.fromJson(Map<String, dynamic> json) => TrackBurnIn(
    enabled: json['enabled'] as bool? ?? false,
    tag: switch (json['tag']) {
      final Map<String, dynamic> tag => SeNameTag.fromJson(
        tag,
        kind: SeNameTagKind.burnIn,
      ),
      _ => SeNameTag.burnIn,
    },
    pose: switch (json['transform']) {
      final Map<String, dynamic> pose => TransformTrack.fromJson(pose),
      _ => null,
    },
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackBurnIn &&
          other.enabled == enabled &&
          other.tag == tag &&
          other.pose == pose;

  @override
  int get hashCode => Object.hash(enabled, tag, pose);
}

/// The burn-in's first line: `Cut 0101 - p1`.
String burnInPlaceLine(String cutName, int panel) => 'Cut $cutName - p$panel';

/// The place [frame] frames in, as the burn-in writes it:
/// `hours:minutes:seconds:frames`, its frames counted from 1 as the ruler
/// counts them over the timeline — the first of a cut is `00:00:00:01`, the
/// user's own writing of it (I-234).
String burnInClock(int frame, int framesPerSecond) {
  final (:seconds, :frames) = durationSecondsAndFrames(frame, framesPerSecond);
  return [
    seconds ~/ 3600,
    seconds ~/ 60 % 60,
    seconds % 60,
    frames + 1,
  ].map((part) => '$part'.padLeft(2, '0')).join(':');
}
