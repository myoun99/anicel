import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;

/// [project] holding, besides its own cuts, a bare cut for each of [cuts]
/// it holds none of — in its first track — so a cel a test keys under one
/// of them has an owner.
///
/// 🗣️keep-every-save-light-and-every-file-small-Q1 (유저 2026-12-03, 「열 때
/// 걷고, 세션 중 저장도 안 쓴다」): a save writes no picture no cut shows,
/// and an open lets go of it. A test of the writer that keys its cels under
/// a cut of its own naming hands the save a project that shows them, as a
/// session's project always does.
Project showingCuts(Project project, Iterable<CutId> cuts) {
  final held = {
    for (final track in project.tracksOfEveryTimeline)
      for (final cut in track.cuts) cut.id,
  };
  final missing = {
    for (final cut in cuts)
      if (!held.contains(cut)) cut,
  };
  if (missing.isEmpty) {
    return project;
  }
  final [first, ...rest] = project.tracks;
  return project.copyWith(
    tracks: [
      first.copyWith(
        cuts: [
          ...first.cuts,
          for (final id in missing) createBareCut(cutId: id, name: id.value),
        ],
      ),
      ...rest,
    ],
  );
}
