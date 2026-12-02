import 'dart:math' as math;

import '../../core/timeline/timeline_defaults.dart';
import '../../models/project_frame_rate.dart' show secondsPlusFramesLabel;
import '../layout/device_grid.dart';
import 'timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge, timelineFrameEdgeOnTheGrid;
import 'timeline_grid_metrics.dart';

class TimelineFrameRange {
  const TimelineFrameRange({
    required this.playbackFrameCount,
    required this.safetyFrameCount,
    required this.visibleFrameCount,
  });

  factory TimelineFrameRange.fromPlaybackDuration({
    required int playbackFrameCount,
    int safetyFrameCount = defaultTimelineSafetyFrameCount,
    int minimumVisibleFrameCells =
        TimelineGridMetrics.defaultMinimumVisibleFrameCells,
  }) {
    final safePlaybackFrameCount = math.max(1, playbackFrameCount);
    final safeSafetyFrameCount = math.max(0, safetyFrameCount);
    return TimelineFrameRange(
      playbackFrameCount: safePlaybackFrameCount,
      safetyFrameCount: safeSafetyFrameCount,
      visibleFrameCount: math.max(
        safePlaybackFrameCount + safeSafetyFrameCount,
        math.max(0, minimumVisibleFrameCells),
      ),
    );
  }

  final int playbackFrameCount;
  final int safetyFrameCount;
  final int visibleFrameCount;

  int get playbackEndFrameIndexExclusive => playbackFrameCount;
  int get visibleEndFrameIndexExclusive => visibleFrameCount;

  bool isOutsidePlaybackRange(int frameIndex) =>
      frameIndex >= playbackEndFrameIndexExclusive;
}

/// Where the film's end line stands on a ruler, after [playbackFrameCount]
/// frames: on [grid] as the last block's far edge is painted
/// ([timelineFrameEdgeOnTheGrid]), so the line and the block it closes
/// meet on one device column. Between them, half a device pixel apart at
/// 1.25 · 1.5 · 1.75, the line ate into the block's end parting
/// (cut-blocks-need-a-line-between-them, 12-03).
double timelineCutEndBoundaryX({
  required int playbackFrameCount,
  required TimelineGridMetrics metrics,
  required DeviceGrid grid,
}) => timelineFrameEdgeOnTheGrid(
  timelineFrameEdge(playbackFrameCount, metrics.frameCellWidth),
  metrics.frameCellWidth,
  grid,
);

/// R27 #3: the ONE duration readout every block-length label prints —
/// seconds+frames under the seconds toggle, otherwise the bare frame
/// COUNT. No `f` suffix: the column reads as numbers (user: "프레임이라고
/// 해서 뒤에 f붙이지마. 그냥 숫자만"), and the timeline and the storyboard
/// must not drift apart on that.
///
/// The seconds form is [secondsPlusFramesLabel] — the conte sheet's, with
/// no zero padding (feedback #12). It used to be a second, padded copy
/// here, so 51 frames read `2+03` on screen and `2+3` on paper.
String timelineDurationLabel(
  int frames, {
  required bool showSeconds,
  required int countingBase,
}) => showSeconds ? secondsPlusFramesLabel(frames, countingBase) : '$frames';

/// D23 (2026-08-18): whether a block prints its comma-length at all —
/// 「1코마 블록은 코마 표시 없음: 2코마부터만 표시」. ONE predicate beside
/// the one readout, consulted by the frame blocks (timeline + x-sheet run
/// labels) and the storyboard cut blocks' per-panel counts alike, so the
/// gate cannot drift per surface. (The cut block's bottom-right total is
/// a RUNNING END FRAME — the conte TIME column — not a comma length, and
/// deliberately does not consult this.)
///
/// ↩️F-89 (유저 2026-09-12) took the cut block off that exception: its total
/// is the cut's own length now, through [timelineRunLengthLabel] like every
/// other block.
bool timelineCommaLabelVisibleFor(int frames) => frames >= 2;

/// The length label a run of [frames] prints on its block —
/// [timelineDurationLabel], or nothing for a 1-comma run
/// ([timelineCommaLabelVisibleFor]). ONE answer for every block that states
/// its length: the frame blocks' run labels (timeline and x-sheet), the
/// storyboard's panels and its cut blocks.
///
/// 🚨F-89 (유저 2026-09-12): 「스토리보드패널의 컷블록의 컷 길이 텍스트가
/// 실제 컷길이랑 다름 … 애초에 이 컷블록도 프레임블록이랑 똑같은거니까
/// 거기서 사용하는 로직 그대로 재사용해서 법 통일시키면 해결일듯」.
String? timelineRunLengthLabel(
  int frames, {
  required bool showSeconds,
  required int countingBase,
}) => timelineCommaLabelVisibleFor(frames)
    ? timelineDurationLabel(
        frames,
        showSeconds: showSeconds,
        countingBase: countingBase,
      )
    : null;

/// The endless frame axis' contract (UI-R12 #16, unifying the timeline,
/// the X-sheet and the storyboard): cells exist exactly because they are
/// (or were) VISIBLE — the rendered extent covers the scrolled view end
/// with zero runway ahead. Scroll gestures and the scrollbar are bounded
/// by the built cells (physics/rail clamps at the extent); only a RULER
/// edge-drag overshoots the extent, and this function then materializes
/// the frames the overshot view needs ("if it must show, make the cell").
///
/// UI-R9 #11: the extent SHRINKS back too — past-content cells vanish
/// once scrolled out of view, so the scrollbar thumb recovers. Growth
/// applies immediately; shrink applies lazily ([allowShrink], the caller
/// passes true only when the axis is NOT actively scrolling) and only
/// when the release is at least one viewport-worth of frames
/// (thumb-rescale hysteresis).
///
/// A growth builds [runwayFrames] more past the view's end: the room the
/// follower lays ahead of a view a held strip drags past the built end (Q5
/// below).
///
/// 🗣️유저 2026-11-07 (card a-live-dock-frame-costs-a-whole-draw-Q5, a:
/// 「끌 때만 한 화면씩 — 구간 폭 일 다음에 같이 재서 착지」 — 「룰러 · 레일을
/// 끝 너머로 끄는 동안만 한 화면씩 늘리고 손을 떼면 줄인다. 재생 · 화살표
/// 걷기는 지금처럼 필요한 만큼만」). Every growth rebuilds the panel and lays
/// every row out again, and a view dragged past the end grew a cell or two a
/// pointer move. The shrink is left as it was.
///
/// Call from the frame-axis scroll listener and add the result to the
/// policy's base frame count for RENDER extents only; interaction clamps
/// keep using the base count.
int endlessTrailingFrames({
  required int baseFrameCount,
  required int currentTrailingFrames,
  required double scrollOffset,
  required double viewportExtent,
  required double frameCellExtent,
  int runwayFrames = 0,
  bool allowShrink = false,
}) {
  if (frameCellExtent <= 0) {
    return currentTrailingFrames;
  }
  // 🚨An extent that IS a whole number of cells reads back as that many
  // frames, give or take a double's error ([_wholeCellSlack]): the
  // follower guesses a view it has not read as the frames that paper it
  // times the cell ([TimelineFrameAxisFollower]), and 28 cells of 19.2
  // came back 28.000000000000004 — a frame over, built until the next
  // rebuild took it back. 🧪F-403 opens a cut at 19.2, and a notify that
  // changed nothing then laid the timeline's scrollbar out again.
  final targetFrames = math.max(
    0,
    ((scrollOffset + viewportExtent) / frameCellExtent - _wholeCellSlack)
            .ceil() -
        baseFrameCount,
  );
  if (targetFrames > currentTrailingFrames) {
    return targetFrames + runwayFrames;
  }
  if (targetFrames == currentTrailingFrames || !allowShrink) {
    return currentTrailingFrames;
  }
  // The formula keeps [scrollOffset + viewportExtent] covered, so the
  // shrunken extent never cuts frames out from under the viewport.
  //
  // UI-R13 #6: the hysteresis is CAPPED at 24 frames (one second). The
  // old one-full-viewport threshold happened to be small on the X-sheet
  // (~a dozen 36px rows — shrink felt live, the reference behavior) but
  // enormous on the timeline/storyboard (60–120 narrow cells), where the
  // release never fired and materialized cells seemed permanent.
  final hysteresisFrames = math.max(
    1,
    math.min(24, (viewportExtent / frameCellExtent).ceil()),
  );
  return currentTrailingFrames - targetFrames >= hysteresisFrames
      ? targetFrames
      : currentTrailingFrames;
}

/// A share of a cell far under any pixel's, far over a double's error at a
/// timeline's extent.
const double _wholeCellSlack = 1e-9;

/// Frame cells a viewport needs to be FULLY papered (UI-R12 #16: cells in
/// the visible region never stop mid-view). Render extents take
/// max(base + trailing, this) so a wide viewport at rest still reads as
/// one continuous sheet; the scroll range stays clamped elsewhere.
int endlessViewportFillFrames({
  required double viewportExtent,
  required double frameCellExtent,
}) {
  if (frameCellExtent <= 0 || viewportExtent <= 0) {
    return 0;
  }
  return (viewportExtent / frameCellExtent).ceil();
}
