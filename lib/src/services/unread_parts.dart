import '../models/project.dart';
import '../models/storyboard_video_row_name.dart';
import 'project_lookup.dart';

/// Which kind of element an [UnreadPart] is.
enum UnreadFamily { track, layer, cells, effect, guide }

/// One element of a kind this build has no word for, as a project holds it
/// (`Track.unread`, `Layer.unread`, `LayerEffect.unread`,
/// `UnreadGuideShape`) — what the open door names it by: an effect by the
/// word its file named its kind by, a track by its V row's name
/// ([storyboardVideoRowName] — the track's own is never shown), a layer,
/// the cells of one and a guide by its own name.
typedef UnreadPart = ({UnreadFamily family, String name});

/// The elements of [project] of kinds this build has no word for — each
/// name of a family once, as the project first names it: what the open
/// door says as the project opens, the elements kept where they stood as
/// warnings (🗣️유저 12-10, card
/// files-open-across-versions-from-the-public-release -Q3: 「신 파일이어도
/// 열 수는 있고 못 불러온 항목만 빨간색/경고 아이콘」).
List<UnreadPart> unreadPartsOf(Project project) => List.unmodifiable({
  for (final timeline in project.timelines)
    for (final (index, track) in timeline.tracks.indexed)
      if (track.unread != null)
        (family: UnreadFamily.track, name: storyboardVideoRowName(index)),
  for (final row in projectLayersAnywhere(project))
    if (row.unread != null)
      (family: UnreadFamily.layer, name: row.name)
    else if (row.unreadEntries.isNotEmpty)
      (family: UnreadFamily.cells, name: row.name),
  for (final effect in projectEffectsAnywhere(project))
    if (effect.unread case final unread?)
      (family: UnreadFamily.effect, name: unread.kindWord),
  for (final cut in cutsOfEveryTimelineById(project).values)
    for (final guide in cut.guides.unreadGuides)
      (family: UnreadFamily.guide, name: guide.name),
});
