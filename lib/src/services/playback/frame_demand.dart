import 'dart:math' as math;

import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/onion_skin_settings.dart';
import 'playback_lap.dart';

/// Which of a frame's pictures one is ([DemandedPicture.ghosts]): the
/// film's frame, with the onion or without it, or a picture laid over it
/// on the screen that shows it — the onion's ghosts alone, the shot's name
/// tags alone. Named for the onion, the first that had to be told apart.
enum FrameGhosts {
  /// None — the film's frame.
  none,

  /// The ghosts alone, which a canvas standing on the frame lays over its
  /// picture (`OnionSkinPlacement.onTop`).
  alone,

  /// The frame with each onion row's ghosts directly under its drawing, which
  /// a canvas standing on it shows instead (`OnionSkinPlacement.inPlace`).
  inPlace,

  /// The SE rows' name tags alone, in the SHOT's space — the camera frame's
  /// pixels —, which every screen showing the shot lays over it: on the
  /// frame where the camera's frame stands, so a camera's move moves none
  /// of them ([nameTagsPictureOf]).
  ///
  /// 🗣️F-651 (유저 2026-12-05: 「수동으로 재배열하는 방식이 아니라 완성된
  /// 카메라 위에 올리는 느낌?」 · 12-12 「구조 바꿔서 안흔들리게」), the shape
  /// I-67-Q1 chose (유저 2026-10-10: 「이름표를 카메라 화면 기준으로 읽는다」).
  /// ↩️The tags were rows of the frame's own picture, laid back through the
  /// camera at every frame onto the canvas's grid, nearest: 🔬a tag standing
  /// still on screen trembled 1.37–2.58 device pixels as the camera moved
  /// (12-05 probe, panel 0.4–1.0 · ratio 1.5–2.0); laid over the shot, 0.
  nameTags,
}

/// The picture of [cut]'s SE rows' name tags at its frame [frameIndex], in
/// its shot's space ([FrameGhosts.nameTags]) — on no paper: what lies under
/// it is the shot's own picture.
DemandedPicture nameTagsPictureOf(Cut cut, int frameIndex) => (
  cut: cut,
  frameIndex: frameIndex,
  paintPaper: false,
  ghosts: FrameGhosts.nameTags,
);

/// One picture a frame shows: [cut]'s, at its own [frameIndex] — on its
/// paper where the screen showing it paints the paper ([paintPaper]) — and
/// what of the onion it holds ([ghosts]).
///
/// 🚨[paintPaper] IS PART OF WHICH PICTURE (one-picture-per-frame ②-2): the
/// paper is the root's bottom row, read by a blend over its backdrop and by
/// an adjustment as any row is, so it cannot be laid under a picture made
/// without it. A cut on the canvas, and the film's stage — its lowest track
/// covered at that frame — paint it; a track over the stage does not, and
/// the same frame of it is another picture there.
///
/// 🚨[ghosts] IS TOO (card onion-scrub-rebuilds-the-ghost-each-step): the
/// ghosts are a picture of their own over the frame's (`_ghostsOver`), and
/// a picture is made ahead only where a demand can name it. 🔬Named by none,
/// each frame a scrub crossed laid its ghosts on the spot: 3840² with lines
/// to the pasteboard's ends, a ghost picture 11520×7680, asked→back p50
/// 131ms, max 2.57s — 30 steps in 11.6s against 0.23s with the onion off
/// (10-28, PC, the whole app, 14 testers beside it).
typedef DemandedPicture = ({
  Cut cut,
  int frameIndex,
  bool paintPaper,
  FrameGhosts ghosts,
});

/// The pictures a canvas standing on [cut]'s frame [frameIndex] shows, its
/// onion ghosts lying as [placement] says: the [frame] — with the ghosts in
/// it, or as a run plays it — and the ghosts [over] it where they lie on
/// top. The warmer lays them ahead as the canvas asks for them
/// ([StandingDemand]).
///
/// [paintPaper] is false where the canvas paints no paper — parked in a gap
/// (R16-⑥).
({DemandedPicture frame, DemandedPicture? over}) standingPicturesOf(
  Cut cut,
  int frameIndex,
  OnionSkinPlacement placement, {
  bool paintPaper = true,
}) => switch (placement) {
  OnionSkinPlacement.onTop => (
    frame: (
      cut: cut,
      frameIndex: frameIndex,
      paintPaper: paintPaper,
      ghosts: FrameGhosts.none,
    ),
    over: (
      cut: cut,
      frameIndex: frameIndex,
      paintPaper: false,
      ghosts: FrameGhosts.alone,
    ),
  ),
  OnionSkinPlacement.inPlace => (
    frame: (
      cut: cut,
      frameIndex: frameIndex,
      paintPaper: paintPaper,
      ghosts: FrameGhosts.inPlace,
    ),
    over: null,
  ),
};

/// The order frames will be WANTED in, counted in steps on from where the
/// playhead stands — step 0 is the frame under it.
///
/// 🚨ONE ORDER, TWO READERS (유저 2026-10-08, the playback rework: 「통일할거
/// 통일하면서 권장대로가자」). The warmer makes pictures in this order and the
/// budget lets go of them in the reverse of it, so what is kept is what is
/// wanted soonest, whichever of the two is asked.
///
/// ↩️They answered apart. The warm walked a list of frames fixed when it was
/// asked for; the budget kept a RANGE whole — the active cut's frames, and
/// while playing every frame of every cut on the playlist — whatever the
/// allowance said. A range that large is no allowance at all: a film played
/// through kept every picture it made (유저: 「우리는 1500컷을 목표로 하니까
/// 그정도급에서의 재생인거지」), and a cut heavier than the allowance kept
/// baking the frames it had just let go.
abstract interface class FrameDemand {
  /// How many steps there are: a lap of a run that loops, the rest of one
  /// that plays once, every frame a warm reaches.
  int get length;

  /// The pictures the frame [step] steps on shows — none where it shows
  /// nothing — or null past the last step.
  List<DemandedPicture>? picturesAt(int step);

  /// How many steps from [step] on, itself one of them, are known to show
  /// what it does ([picturesAt]) — one where nothing more is known.
  int alikeFrom(int step);

  /// How many steps on [cutId]'s frame [frameIndex] is next shown, or null
  /// when no step shows it.
  int? stepOf(CutId cutId, int frameIndex);

  /// How many steps the playhead has moved on since this was last asked —
  /// what a walker takes off the count it had reached.
  int advanced();

  /// Whether making these pictures stands aside for the editor: a warm
  /// under the hand that draws waits for it to rest; a run that plays has
  /// no hand drawing under it.
  bool get yieldsToEditing;

  /// How many steps ahead of the playhead a picture is STARTED, when making
  /// one takes [composeTime]: where the playhead will be when it lands. 0
  /// wherever nothing plays — and none (null) wherever the clock waits for
  /// its picture: the walk starts under the playhead, and what the run
  /// waits for is made whatever the room (`PlaybackPrerenderScheduler`).
  int? leadFor(Duration composeTime);
}

/// The frame a run that STANDS on [center] wants at step [step] of its
/// [count] frames, or null past the last: from [center] outwards, the frame
/// after before the frame before at each distance, and the longer side's
/// rest once the shorter has run out.
///
/// 🚨ONE ORDER for whatever stands — a cut's frames ([StandingDemand]) and
/// a document's pages (`MediaRun.wantedAt`) — read either way round by this
/// and [standingStepOf] (viewer-plays-by-the-one-playback-law, ②).
int? standingFrameAt(int step, {required int center, required int count}) {
  if (step < 0 || step >= count) {
    return null;
  }
  // Both sides reach this far: their frames alternate, after first.
  final both = math.min(center, count - 1 - center);
  if (step <= 2 * both) {
    final distance = (step + 1) ~/ 2;
    return step.isOdd ? center + distance : center - distance;
  }
  final distance = step - both;
  return center < count - 1 - center ? center + distance : center - distance;
}

/// [standingFrameAt] read back: the step [frame] is wanted at, or null for
/// a frame outside the [count].
int? standingStepOf(int frame, {required int center, required int count}) {
  if (frame < 0 || frame >= count) {
    return null;
  }
  final distance = (frame - center).abs();
  if (distance == 0) {
    return 0;
  }
  final both = math.min(center, count - 1 - center);
  if (distance > both) {
    // On the longer side, past where the shorter ran out.
    return both + distance;
  }
  return frame > center ? 2 * distance - 1 : 2 * distance;
}

/// How many steps on from [playhead] a run that PLAYS shows frame [frame]
/// of its [lap], or null where it does not: round to the frame behind the
/// playhead when it [loops], and never again behind it when it plays once.
///
/// 🚨ONE ORDER for whatever plays — a canvas run's frames ([PlayingDemand])
/// and a document's pages (`MediaRun.wantedAt`).
int? playingStepOf(
  int frame, {
  required int playhead,
  required PlaybackLap lap,
  required bool loops,
}) {
  if (!lap.contains(frame)) {
    return null;
  }
  final ahead = frame - playhead;
  if (loops) {
    return lap.ahead(playhead, frame);
  }
  // Played once, a frame behind the playhead is not shown again.
  return ahead >= 0 ? ahead : null;
}

/// What is wanted while nothing plays: the cut being worked on, from the
/// playhead outwards ("navigate away from a frame and it gets pre-rendered"),
/// and then — when there is one — the cut after it, from its first frame.
///
/// #31 (유저 확정 2026-08-16: 스토리보드 프로 따라서) — the lookahead is
/// Storyboard Pro's shape: one direction, the cut you are about to enter,
/// entered at its first frame. It is wanted AFTER every frame of the cut
/// being worked on, which is the whole of its standing: it is made last, and
/// under a full allowance it is the first to be let go.
///
/// ⑯ / B1: [frameCount] is the caller's law for how far the cut's pictures
/// reach (`cutWarmFrameCount` — the runway past the end line takes drawings
/// like any other frame). The warm, the budget and the readiness bar read
/// that one count; here it is simply how many steps the cut has.
class StandingDemand implements FrameDemand {
  StandingDemand({
    required this.cutId,
    required int frameCount,
    required int around,
    this.nextCutId,
    int nextFrameCount = 0,
    required this.resolveCut,
    this.placement = OnionSkinPlacement.onTop,
  }) : _frameCount = frameCount,
       _center = around.clamp(0, frameCount - 1),
       _nextFrameCount = nextCutId == null || nextCutId == cutId
           ? 0
           : nextFrameCount;

  final CutId cutId;
  final CutId? nextCutId;

  /// The cut as it is NOW: an edit is a new cut, and a picture made of the
  /// one this was asked with would be a picture of what the cut was.
  final Cut? Function(CutId cutId) resolveCut;

  /// Where the ghosts of the canvas standing on these frames lie.
  final OnionSkinPlacement placement;

  final int _frameCount;
  final int _center;
  final int _nextFrameCount;

  @override
  int get length => _frameCount + _nextFrameCount;

  @override
  List<DemandedPicture>? picturesAt(int step) {
    if (step < 0 || step >= length) {
      return null;
    }
    final own = step < _frameCount;
    final cut = resolveCut(own ? cutId : nextCutId!);
    if (cut == null) {
      return const [];
    }
    final frameIndex = own
        ? standingFrameAt(step, center: _center, count: _frameCount)!
        : step - _frameCount;
    final played = (
      cut: cut,
      frameIndex: frameIndex,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    );
    // 🚨THE CUT SHOWN NEXT IS WANTED AS A RUN PLAYS IT, AND NO MORE (card
    // `one-cut-of-fnk02-holds-nine-gigabytes`, Q2, 유저 2026-11-15: 「다음
    // 컷의 고스트는 안 굽고, 끈 뒤의 그림은 남긴다」): its ghosts are made
    // once a canvas stands on it, as the band fills again there.
    // ↩️Both cuts were the canvas's, each with the pictures a canvas standing
    // there shows — 🔬main PC, S5_BA cut 352 with every row's onion on: 45
    // of the 165 pictures held, about 1.0 GB, were the next cut's ghosts.
    // The shot's name tags with it, as every screen showing the frame lays
    // them over its picture (`FrameGhosts.nameTags`).
    final tags = nameTagsPictureOf(cut, frameIndex);
    if (!own) {
      return [played, tags];
    }
    // The cut the canvas stands on: each frame on its paper as a run plays
    // it, and the pictures a canvas standing there shows
    // ([standingPicturesOf]). A frame nothing ghosts at draws no row, and is
    // there (`FramePictures.drawsOnlyItsPage`); one whose ghosts lie in
    // place is the frame's own picture where no row ghosts — the same key,
    // one picture.
    final standing = standingPicturesOf(cut, frameIndex, placement);
    return [
      played,
      if (standing.frame != played) standing.frame,
      ?standing.over,
      tags,
    ];
  }

  @override
  int? stepOf(CutId cutId, int frameIndex) {
    if (cutId == this.cutId) {
      return standingStepOf(frameIndex, center: _center, count: _frameCount);
    }
    if (cutId == nextCutId && frameIndex >= 0 && frameIndex < _nextFrameCount) {
      return _frameCount + frameIndex;
    }
    return null;
  }

  /// Its steps go out to either side of where the playhead stands: each is
  /// asked by itself.
  @override
  int alikeFrom(int step) => 1;

  /// A playhead that moves is a new demand ([resolveCut]'s caller asks
  /// again), so this one never moves.
  @override
  int advanced() => 0;

  @override
  bool get yieldsToEditing => true;

  @override
  int? leadFor(Duration composeTime) => 0;
}

/// What a run that is PLAYING wants: its frames in the order it plays them,
/// from the playhead on — round to the frame behind it when it loops, to its
/// last frame when it plays once.
///
/// The playlist is frozen when the run begins, so its [lap] is the run's;
/// everything else is read as it stands, because the playhead moves and
/// the loop button can be pressed under a run.
class PlayingDemand implements FrameDemand {
  PlayingDemand({
    required this.lap,
    required this.loops,
    required this.playhead,
    required this.picturesOf,
    required this.playlistFrameOf,
    this.alikeTo,
    this.lead,
  }) : _askedAt = playhead();

  /// The frames the run goes round, its trailing gap included where it
  /// plays them all ([PlaybackLap]).
  final PlaybackLap lap;
  final bool Function() loops;

  /// The playlist frame the run stands on.
  final int Function() playhead;

  /// The pictures playlist frame [playlistFrame] shows: the one cut's while
  /// a cut plays alone, every covered track's — and both halves of an O.L —
  /// while the film does.
  final List<DemandedPicture> Function(int playlistFrame) picturesOf;

  /// The first playlist frame after [playlistFrame] not known to show what
  /// it does — the next one where none is given.
  final int Function(int playlistFrame)? alikeTo;

  /// The playlist frame [cutId]'s own frame [frameIndex] is shown at, or
  /// null when the run does not show that cut.
  final int? Function(CutId cutId, int frameIndex) playlistFrameOf;

  /// [leadFor]'s answer — null where the clock waits for its picture, as
  /// where no [lead] is given.
  final int? Function(Duration composeTime)? lead;

  int _askedAt;

  @override
  int get length => loops()
      ? lap.frames
      : (lap.endExclusive - playhead()).clamp(0, lap.frames);

  @override
  List<DemandedPicture>? picturesAt(int step) {
    if (step < 0 || step >= length) {
      return null;
    }
    return picturesOf(lap.fold(playhead() + step));
  }

  @override
  int alikeFrom(int step) {
    final alikeTo = this.alikeTo;
    if (alikeTo == null) {
      return 1;
    }
    final frame = lap.fold(playhead() + step);
    return math.min(alikeTo(frame), lap.endExclusive) - frame;
  }

  @override
  int? stepOf(CutId cutId, int frameIndex) {
    final frame = playlistFrameOf(cutId, frameIndex);
    return frame == null
        ? null
        : playingStepOf(
            frame,
            playhead: playhead(),
            lap: lap,
            loops: loops(),
          );
  }

  @override
  int advanced() {
    final now = playhead();
    final moved = now - _askedAt;
    _askedAt = now;
    if (loops()) {
      return moved % lap.frames;
    }
    // A step back in a run that plays once is a seek: start over.
    return moved >= 0 ? moved : lap.frames;
  }

  @override
  bool get yieldsToEditing => false;

  @override
  int? leadFor(Duration composeTime) => lead?.call(composeTime);
}
