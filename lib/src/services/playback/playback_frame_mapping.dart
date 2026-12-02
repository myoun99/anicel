import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/project_frame_rate.dart';
import '../../models/track_id.dart';
import '../../models/transition_geometry.dart';
import '../../models/storyboard_timeline_layout.dart';

/// Wall-clock elapsed time → global frame index at [rate]. Elapsed-based
/// mapping is what makes playback drop frames instead of slowing down.
///
/// RT: the rate is the exact fraction, so a 23.976 project maps time to
/// frames without the 0.1% error a rounded 24 would accumulate — after an
/// hour that error is 3.6 seconds of drift.
int elapsedToGlobalFrame(Duration elapsed, ProjectFrameRate rate) {
  return rate.frameAtElapsed(elapsed);
}

/// Where a global playlist frame lands: which cut, and which local frame.
class PlaybackPosition {
  const PlaybackPosition({
    required this.cut,
    required this.localFrameIndex,
    required this.globalFrameIndex,
  });

  /// The cut snapshot from the playlist (frozen at play start).
  final Cut cut;
  final int localFrameIndex;
  final int globalFrameIndex;

  CutId get cutId => cut.id;

  @override
  String toString() =>
      'PlaybackPosition(cut: ${cut.id}, local: $localFrameIndex, '
      'global: $globalFrameIndex)';
}

/// Resolves [globalFrameIndex] against sequential playlist entries
/// (endFrame exclusive); `null` when out of range or on zero-length cuts.
PlaybackPosition? resolvePlaybackPosition({
  required List<StoryboardTimelineLayoutEntry> playlist,
  required int globalFrameIndex,
}) {
  for (final entry in playlist) {
    if (globalFrameIndex >= entry.startFrame &&
        globalFrameIndex < entry.endFrame) {
      return PlaybackPosition(
        cut: entry.cut,
        localFrameIndex: globalFrameIndex - entry.startFrame,
        globalFrameIndex: globalFrameIndex,
      );
    }
  }
  return null;
}

/// The stretch of ONE track's axis a playback run plays: its frame 0 shows
/// the track's frame [trackStart], and it runs [frames] frames.
///
/// 🚨THE RUN'S SOUND IS READ OFF THE TRACK THROUGH THIS, NOT THROUGH ITS
/// CUTS (F-341, 유저 10-12: 「분명 독립적인 글로벌 행이라고 했는데 아직도
/// 연관시켜버린 코드가 존재하나본데 독립적인 부분은 제대로 독립적으로
/// 존재하도록」). The playlist's cuts are the run's PICTURES; the track's own
/// rows play wherever the run is — a gap, the movie's trailing frames, a
/// track with no cut at all. ↩️Until then the sound was laid cut by cut: a
/// track with no cut played nothing, a sound in the trailing frames was
/// never heard, and one running into them stopped at the last cut.
class PlaybackWindow {
  const PlaybackWindow({
    required this.trackId,
    required this.trackStart,
    required this.frames,
  });

  final TrackId trackId;
  final int trackStart;
  final int frames;
}

/// One cut's contribution to a global frame while a transition is running.
class TransitionContribution {
  const TransitionContribution({
    required this.cut,
    required this.localFrameIndex,
    required this.opacity,
    this.veils = const [],
  });

  final Cut cut;

  /// The frame INSIDE the cut, counted from its first frame of MATERIAL —
  /// which is the cut's conte start only when it owes no head のりしろ.
  ///
  /// A cut on the incoming side of an O.L supplies pictures before its own
  /// block begins, so its frame 0 sits `head` frames earlier on the global
  /// axis. The block has not moved: the conte range still says which cut
  /// OWNS a frame, and every consumer asking that question keeps reading it.
  final int localFrameIndex;

  /// 1 outside a transition; the ramp while an O.L crosses this cut's
  /// boundary.
  final double opacity;

  /// The screens one-sided transitions lay over this cut's contribution,
  /// in order ([cutTransitionVeilsAt], F-192) — empty outside them.
  final List<TransitionVeil> veils;

  @override
  String toString() =>
      'TransitionContribution(cut: ${cut.id}, local: $localFrameIndex, '
      'opacity: $opacity, veils: $veils)';
}

/// Everything visible at [globalFrameIndex] on ONE track, transitions
/// included — the resolution a compositor wants.
///
/// Ordinary frames answer with a single contribution at full opacity, so a
/// project without transitions behaves exactly as it did. Inside an O.L two
/// come back, OUTGOING FIRST: the cut being replaced, then the one arriving
/// over it. Painting them in that order is the cross-dissolve.
///
/// ★ This widens [resolvePlaybackPosition] in one specific way and no
/// other: it asks which cuts have MATERIAL here (the media range) rather
/// than which cut owns the frame (the conte range). The two differ only
/// where a transition reaches across a boundary — exactly where a second
/// picture is supposed to exist.
///
/// [playlist] is ONE track's cuts in sequence order, as the layout lays
/// them ([buildStoryboardTimelineLayout]).
List<TransitionContribution> resolveTransitionContributions({
  required List<StoryboardTimelineLayoutEntry> playlist,
  required List<TransitionSpan> spans,
  required int globalFrameIndex,
}) => _contributionsIn(
  playlist,
  run: (from: 0, to: playlist.length),
  spans: spans,
  globalFrameIndex: globalFrameIndex,
);

/// [resolveTransitionContributions] over the [run] `[from, to)` of
/// [entries] — one track's cuts, in sequence order.
///
/// 🚨ONLY THE CUTS THAT CAN REACH THE FRAME ARE ASKED (2026-12-03, the
/// conte playback of a 1500-cut file: every step the budget walked asked
/// all 1500 cuts for their のりしろ — 3.9 s of the UI isolate's sample).
/// A cut's のりしろ on either side is SHORTER than the span asking it
/// ([cutTransitionHandles]: the span crosses that boundary, so what it
/// reaches past it is less than its length), so a cut whose block stands
/// the track's longest span or further from the frame has no material
/// there. A track's starts and ends only grow, so the cuts that can are
/// one run of it: found by halving, and walked until a start is out of
/// reach.
List<TransitionContribution> _contributionsIn(
  List<StoryboardTimelineLayoutEntry> entries, {
  required ({int from, int to}) run,
  required List<TransitionSpan> spans,
  required int globalFrameIndex,
}) {
  final (:from, :to) = run;
  var reach = 0;
  for (final span in spans) {
    if (span.length > reach) {
      reach = span.length;
    }
  }
  final first = _firstWhere(
    entries,
    from,
    to,
    (entry) => entry.endFrame + reach > globalFrameIndex,
  );
  final contributions = <TransitionContribution>[];
  for (var i = first; i < to; i += 1) {
    final entry = entries[i];
    if (entry.startFrame - reach > globalFrameIndex) {
      break;
    }
    final handles = cutTransitionHandles(
      cutStart: entry.startFrame,
      cutEnd: entry.endFrame,
      spans: spans,
    );
    final media = cutMediaRange(
      cutStart: entry.startFrame,
      cutEnd: entry.endFrame,
      handles: handles,
    );
    if (globalFrameIndex < media.start || globalFrameIndex >= media.end) {
      continue;
    }
    contributions.add(
      TransitionContribution(
        cut: entry.cut,
        localFrameIndex: globalFrameIndex - media.start,
        opacity: cutOpacityAt(
          cutStart: entry.startFrame,
          cutEnd: entry.endFrame,
          spans: spans,
          globalFrame: globalFrameIndex,
        ),
        veils: cutTransitionVeilsAt(
          cutStart: entry.startFrame,
          cutEnd: entry.endFrame,
          spans: spans,
          globalFrame: globalFrameIndex,
        ),
      ),
    );
  }
  return contributions;
}

/// The first index of `[from, to)` where [reached] holds — [to] when none
/// does — for a [reached] that, once it holds along the run, holds on.
int _firstWhere(
  List<StoryboardTimelineLayoutEntry> entries,
  int from,
  int to,
  bool Function(StoryboardTimelineLayoutEntry entry) reached,
) {
  var low = from;
  var high = to;
  while (low < high) {
    final middle = low + ((high - low) >> 1);
    if (reached(entries[middle])) {
      high = middle;
    } else {
      low = middle + 1;
    }
  }
  return low;
}

/// One entry of the stack a compositor paints: a cut's picture, its unit
/// alpha, and which track group it belongs to.
class TrackStackContribution {
  const TrackStackContribution({
    required this.cut,
    required this.localFrameIndex,
    required this.globalFrameIndex,
    required this.trackIndex,
    required this.opacity,
    required this.isBottomTrack,
    this.veils = const [],
  });

  final Cut cut;

  /// The frame inside the cut, counted from its first frame of MATERIAL —
  /// so a cut arriving over an O.L supplies pictures before its own block.
  final int localFrameIndex;
  final int globalFrameIndex;
  final int trackIndex;

  /// The share of the result this cut's picture should own — the transition
  /// ramp, before any track fade the caller multiplies in. 1 outside an O.L.
  final double opacity;

  /// The screens laid over this contribution ([TransitionContribution.veils]).
  final List<TransitionVeil> veils;

  /// Whether this contribution belongs to the bottom covered TRACK — the
  /// stage, which owns the paper, the letterbox and the pasteboard apron.
  ///
  /// ★Deliberately per TRACK and not "is this the bottom contribution".
  /// A Japanese O.L is a 場面転換: the whole screen changes, paper and BG
  /// included, so BOTH cuts of a same-track O.L paint the stage and the
  /// weights cross-fade it. Keying the stage to the bottom CONTRIBUTION is
  /// what made the arriving cut a superimpose of line art over the leaving
  /// cut's paper.
  final bool isBottomTrack;

  CutId get cutId => cut.id;

  @override
  String toString() =>
      'TrackStackContribution(cut: ${cut.id}, local: $localFrameIndex, '
      'global: $globalFrameIndex, track: $trackIndex, opacity: $opacity, '
      'bottom: $isBottomTrack)';
}

/// Source-over paint alphas that make a stack of contributions read as the
/// weighted MIX their [alphas] describe, with whatever sits below showing
/// exactly the share the mix leaves unclaimed.
///
/// 🚨★Painting an O.L's two halves at their own alphas is wrong and looks
/// like a bug: source-over leaves `t(1-t)` of the floor showing through the
/// middle of every dissolve — a dip to black at the exact moment the two
/// pictures should be all there is. The leaving picture has to go down
/// OPAQUE and the arriving one over it at `t`.
///
/// That is this formula's `i == 0` case, and it generalises: with
/// `S_i = below + Σ_{j≤i} a_j` and `w_i = a_i / S_i`, the result's
/// coefficient for each picture is exactly `a_i` and the floor keeps
/// `1 - Σa`. A lone O.L half into a gap therefore still thins to the
/// backdrop (`w = a`), while an O.L's pair does not (`w = 1, t`).
///
/// [alphas] summing past 1 is not a mix but plain layering (independent
/// tracks), and the alphas are returned unchanged — the premise the
/// normalisation rests on is that the group PARTITIONS one screen, which is
/// true within a track and false across them.
List<double> sourceOverWeights(List<double> alphas) {
  final clamped = [for (final alpha in alphas) alpha.clamp(0.0, 1.0)];
  var total = 0.0;
  for (final alpha in clamped) {
    total += alpha;
  }
  if (total >= 1) {
    if (clamped.length <= 1) {
      return clamped;
    }
    // Only a partition can be normalised; anything else is layering.
    if (total > 1 + 1e-9) {
      return clamped;
    }
  }
  var cumulative = total >= 1 ? 0.0 : 1 - total;
  final weights = <double>[];
  for (final alpha in clamped) {
    cumulative += alpha;
    weights.add(cumulative <= 0 ? 0.0 : (alpha / cumulative).clamp(0.0, 1.0));
  }
  return weights;
}

/// [sourceOverWeights] applied PER TRACK GROUP over a whole stack.
///
/// The normalisation only holds inside a track, where an O.L's two halves
/// partition one screen. Across tracks the contributions layer, so each
/// track's run is weighted on its own and the runs stack unchanged.
List<double> trackGroupSourceOverWeights(
  List<TrackStackContribution> stack,
  List<double> unitAlphas,
) {
  final weights = List<double>.filled(stack.length, 1);
  var runStart = 0;
  while (runStart < stack.length) {
    var runEnd = runStart;
    while (runEnd < stack.length &&
        stack[runEnd].trackIndex == stack[runStart].trackIndex) {
      runEnd += 1;
    }
    final run = sourceOverWeights(unitAlphas.sublist(runStart, runEnd));
    for (var i = 0; i < run.length; i += 1) {
      weights[runStart + i] = run[i];
    }
    runStart = runEnd;
  }
  return weights;
}

/// Everything a compositor must paint at [globalFrameIndex], across every
/// track, transitions included — bottom to top.
///
/// Per track this is [resolveTransitionContributions] (so an O.L answers
/// with both cuts, outgoing first); across tracks it keeps project track
/// order, exactly as [resolveTrackStackPositions] did. With no transition
/// anywhere the two agree contribution for contribution.
///
/// [layout] is laid track by track in project track order, each track's
/// cuts in sequence order ([buildStoryboardTimelineLayout]), so a track is
/// one run of it — found by halving. ↩️It was sorted into tracks afresh on
/// every ask: a map and a list per track over the whole layout, about
/// 1.5 s of the 1500-cut conte playback's sample (2026-12-03).
List<TrackStackContribution> resolveTrackStackContributions({
  required List<StoryboardTimelineLayoutEntry> layout,
  required List<TransitionSpan> Function(TrackId trackId) spansOf,
  required int globalFrameIndex,
}) {
  final stack = <TrackStackContribution>[];
  var bottomTrackIndex = -1;
  var from = 0;
  while (from < layout.length) {
    final track = layout[from];
    final trackIndex = track.trackIndex;
    final to = _firstWhere(
      layout,
      from,
      layout.length,
      (entry) => entry.trackIndex > trackIndex,
    );
    final contributions = _contributionsIn(
      layout,
      run: (from: from, to: to),
      spans: spansOf(track.trackId),
      globalFrameIndex: globalFrameIndex,
    );
    from = to;
    if (contributions.isEmpty) {
      continue;
    }
    if (bottomTrackIndex < 0) {
      bottomTrackIndex = trackIndex;
    }
    for (final contribution in contributions) {
      stack.add(
        TrackStackContribution(
          cut: contribution.cut,
          localFrameIndex: contribution.localFrameIndex,
          globalFrameIndex: globalFrameIndex,
          trackIndex: trackIndex,
          opacity: contribution.opacity,
          isBottomTrack: trackIndex == bottomTrackIndex,
          veils: contribution.veils,
        ),
      );
    }
  }
  return stack;
}

/// The multitrack display resolution: [globalFrameIndex] answered by EVERY
/// track of a multi-track [layout] — at most one position per track, the
/// entry that STRICTLY contains the frame. Gap frames and frames past a
/// track's last cut contribute nothing (never the owner-rule runway the
/// editing axis uses), so a track without picture at this frame is simply
/// absent from the result.
///
/// Track axes each start at global frame 0 (buildStoryboardTimelineLayout
/// resets per track), so one shared index addresses all tracks in parallel;
/// entries within one track never overlap, and cross-track startFrame
/// overlap is fine because containment is tested per entry. The result
/// keeps layout order (= project track order): painting it in order stacks
/// later tracks on top.
List<PlaybackPosition> resolveTrackStackPositions({
  required List<StoryboardTimelineLayoutEntry> layout,
  required int globalFrameIndex,
}) {
  return [
    for (final entry in layout)
      if (globalFrameIndex >= entry.startFrame &&
          globalFrameIndex < entry.endFrame)
        PlaybackPosition(
          cut: entry.cut,
          localFrameIndex: globalFrameIndex - entry.startFrame,
          globalFrameIndex: globalFrameIndex,
        ),
  ];
}
