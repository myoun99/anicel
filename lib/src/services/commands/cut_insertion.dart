import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/project.dart';
import '../../models/track_camera_head.dart' show cutJoiningWithCameraHead;
import '../../models/track_id.dart';
import '../editing/cut_deletion_helpers.dart' show cutDeletionHoleFor;
import '../editing/cut_insertion_room.dart';
import '../project_repository.dart';
import '../project_tree_editor.dart';
import 'transitions_ride_the_cuts.dart';

/// WHERE A CUT PUT DOWN LANDS (I-150): on [trackId] at [index] — after the
/// track's last cut when null — walking [leadingGapFrames] into the gap it
/// lands in, as a new cut landing there would (`CutPlacement`).
typedef CutLanding = ({TrackId trackId, int? index, int leadingGapFrames});

/// [landing] for [cut], the one [at] places in a block of cuts put down
/// there — a paste's, a duplicate's: one after another in the order they
/// stood, the first walking into the gap it lands in, each after it
/// keeping the gap it had behind the one before ([Cut.leadingGapFrames] —
/// a block is a run of one track, so that gap is the block's own).
///
/// 🗣️a-multi-cut-paste-closes-the-gaps-between-cuts (유저 2026-12-16):
/// 「복수선택은 선택한 그대로. 빈공간도 그대로 하는게 법인데. 프레임블록도
/// 그렇게 작동하고. 만약 이어붙인다면 그게 버그임」. ↩️Every cut after the
/// first landed with no gap (562724f24, asked by no one): the block closed.
///
/// 🗣️Its Q1 (유저 2026-12-16 → 「양 끝도 싣는다」): the block's empty
/// [edges] go down with it, as a frame band's do — the first of [block]
/// that much further into its gap, and the frames past the last kept
/// clear behind it ([followerGapsAfterInsert]'s `roomAfter`). ↩️The block
/// began at its first cut and ended at its last.
CutInBlock cutLandingInBlock(
  CutLanding landing, {
  required int at,
  required List<Cut> block,
  BlockEdges edges = noBlockEdges,
}) => (
  landing: (
    trackId: landing.trackId,
    index: switch (landing.index) {
      null => null,
      final index => index + at,
    },
    leadingGapFrames: at == 0
        ? landing.leadingGapFrames + edges.before
        : block[at].leadingGapFrames,
  ),
  roomAfter: at == block.length - 1 ? edges.after : 0,
);

/// The empty frames a block of cuts holds before its first cut and past
/// its last — a band's begun or ended between cuts
/// (`StoryboardRows.storyboardBandEdges`).
typedef BlockEdges = ({int before, int after});

/// A block that begins at its first cut and ends at its last.
const BlockEdges noBlockEdges = (before: 0, after: 0);

/// Where one cut of a block — or a block of one — lands, and the frames it
/// keeps clear behind it ([cutLandingInBlock]).
typedef CutInBlock = ({CutLanding landing, int roomAfter});

/// The slot a cut takes on [trackId]: [index], after the track's last cut
/// when null ([projectWithCutInserted]).
typedef CutSlot = ({TrackId trackId, int? index});

/// [project] with [cut] put into [trackId] at [index] — after the track's
/// last cut when null — and the leading gaps of the cuts it took room
/// from, AS THEY WERE: what [projectWithCutTakenOut] hands the room back by.
///
/// ⛔THE ONE INSERTION, as a write on a project ([CutInsertion]'s law, which
/// see for why). [CutInsertion] makes it a write of its own. 겸용컷 생성
/// makes it part of ITS write, because the link registry it records names
/// the cut it is written with — and that is the one reason the law is a
/// function as well as an object.
///
/// ↩️That command re-wrote this arithmetic inside its own project write
/// (found 2026-09-30, `duplicate-cut-skips-the-insertion-law`): the same
/// answer, spelt twice — 유저 #19 · F-97 「법 하나로 통일」.
({Project project, Map<CutId, int> gapsBefore}) projectWithCutInserted(
  Project project, {
  required CutSlot slot,
  required Cut cut,
  int roomAfter = 0,
}) {
  final (:trackId, :index) = slot;
  final track = project.tracks.firstWhere(
    (track) => track.id == trackId,
    orElse: () => throw StateError('Track not found: $trackId'),
  );
  final cuts = track.cuts;
  final at = index ?? cuts.length;
  final gaps = followerGapsAfterInsert(
    cuts,
    index: at,
    arriving: cut,
    roomAfter: roomAfter,
  );
  // The cut joins the track's one camera row wearing its head — the name
  // and the fx switch every camera of the track goes by (I-73-camera-row-Q1).
  final joining = cutJoiningWithCameraHead(cut, cuts);
  return (
    project: project.copyWith(
      tracks: [
        for (final other in project.tracks)
          if (other.id != trackId)
            other
          else
            other.copyWith(
              cuts: [
                for (final follower in cuts)
                  if (gaps.containsKey(follower.id))
                    follower.copyWith(leadingGapFrames: gaps[follower.id])
                  else
                    follower,
              ]..insert(at, joining),
            ),
      ],
    ),
    gapsBefore: {
      for (final follower in cuts)
        if (gaps.containsKey(follower.id))
          follower.id: follower.leadingGapFrames,
    },
  );
}

/// The way out: [cutId] out of [project], and the cuts after it standing
/// off the ones before them by [gaps] — for a cut put in and taken back,
/// what [projectWithCutInserted] recorded; for one deleted, the hole it
/// leaves ([cutDeletionHoleFor]).
///
/// ⛔Back to the RECORDED numbers rather than gap+footprint: a follower may
/// have had less room than the cut took, and adding the footprint back
/// would invent frames that were never there.
Project projectWithCutTakenOut(
  Project project, {
  required CutId cutId,
  required Map<CutId, int> gaps,
}) {
  final without = removeCutAnywhere(project, cutId);
  if (without.removed == null) {
    throw StateError('Cut not found: $cutId');
  }
  var next = without.project;
  for (final MapEntry(key: followerId, value: gap) in gaps.entries) {
    next =
        updateCutAnywhere(
          next,
          followerId,
          (follower) => follower.copyWith(leadingGapFrames: gap),
        ) ??
        next;
  }
  return next;
}

/// A cut put INTO a track — at [index], or after the track's last cut — and
/// taken back out exactly as it went in.
///
/// ⛔ONE insertion for every new cut. Create Cut made room for its cut this
/// way while an import appended with a bare insert: harmless while an
/// import could only append (no cut follows it), wrong the moment a drop
/// puts a new cut at a frame (storyboard-drop-follows-the-timeline-law).
///
/// 🚨★★ 유저 #19 (2026-08-15): 「미는건 뒤에 공간없으면 밀어도되는데,
/// **공간이 여유분이 있는데도 여유분 뒤의 컷을 밀어버림**」
///
/// Cut positions are one cumulative pass over `leadingGap + duration`, so
/// a plain list splice slides EVERY following cut right by the new cut's
/// whole footprint — even when the room it needed was already sitting
/// there as the follower's leading gap.
///
/// ★This is deletion's rule read backwards. [cutDeletionHoleFor] hands a
/// removed cut's frames TO the next cut's leading gap so nothing after it
/// moves; creation takes them back out of that same gap, and only what
/// the gap could not cover becomes a push. Empty gap, no room, the
/// followers move exactly as far as they always did.
///
/// ↩️F-97 (유저 2026-09-12): 「근데 이런거 애초에 프레임블록 로직이랑
/// 똑같이 법 통일」. The room came out of the NEXT cut's gap alone, so a
/// push that gap could not hold moved every cut behind it, gaps or no
/// gaps. The push now travels the frame axis's way — each gap ahead
/// spent before it reaches the cut behind — and a 겸용 cut lands by the
/// same answer ([followerGapsAfterInsert]).
final class CutInsertion {
  CutInsertion({
    required this.trackId,
    required this.cut,
    this.index,
    this.roomAfter = 0,
  });

  final TrackId trackId;
  final Cut cut;

  /// The slot [cut] takes; null is after the track's last cut.
  final int? index;

  /// The frames kept clear behind [cut] ([followerGapsAfterInsert]).
  final int roomAfter;

  int? _resolvedIndex;

  /// The leading gaps of the cuts this one took room from, as they were —
  /// kept so [revert] can hand the room back.
  Map<CutId, int> _gapsBefore = const {};

  /// The transition rows this insertion moved — made on the first apply,
  /// with the repository it was handed.
  TransitionsRideTheCuts? _ride;

  void apply(ProjectRepository repository) =>
      (_ride ??= TransitionsRideTheCuts(repository)).carry(
        () => _apply(repository),
      );

  void revert(ProjectRepository repository) =>
      (_ride ??= TransitionsRideTheCuts(repository)).carryBack(
        () => _revert(repository),
      );

  /// ONE write for the cut and the room it takes ([projectWithCutInserted]).
  /// ↩️It was the insert and then a write per follower's gap.
  void _apply(ProjectRepository repository) =>
      repository.updateProject((project) {
        final inserted = projectWithCutInserted(
          project,
          slot: (
            trackId: trackId,
            // Resolved once: a redo lands where the first apply did.
            index: _resolvedIndex ??= index ?? _cutCountIn(project),
          ),
          cut: cut,
          roomAfter: roomAfter,
        );
        _gapsBefore = inserted.gapsBefore;
        return inserted.project;
      });

  void _revert(ProjectRepository repository) => repository.updateProject(
    (project) => projectWithCutTakenOut(
      project,
      cutId: cut.id,
      gaps: _gapsBefore,
    ),
  );

  int _cutCountIn(Project project) {
    for (final track in project.tracks) {
      if (track.id == trackId) {
        return track.cuts.length;
      }
    }
    throw StateError('Track not found: $trackId');
  }
}
