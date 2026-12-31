import '../../models/brush_frame_key.dart';
import '../../models/cel_owners.dart';
import '../../models/cel_pictures.dart';
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_link_registry.dart' show LayerLinkMember;
import '../../models/project.dart';
import '../../models/track.dart';
import '../project_lookup.dart' show projectLayerIdValues;

/// A row a delete emptied, and the pictures of its cels that are kept under
/// the name of a row the project no longer has — each as the move that gives
/// it back.
typedef EmptiedRow = ({
  Track track,
  Cut cut,
  Layer row,
  List<(BrushFrameKey from, BrushFrameKey to)> pictures,
});

/// The rows of [project] a delete emptied, all or some of their cels: of the
/// drawings its file holds that show something, [kept] are those a row owns
/// ([owners]) and [unowned] those no row does.
///
/// 1.0.0 and 1.0.1 kept the pictures of linked rows under one of them, and
/// left them there when it went: all of them as the row was deleted from
/// under a copy pasted linked, and as its cut was, those only another cut's
/// row named. The rows that stayed were empty from then on, and an open lets
/// go of what no row owns ([CelOwners]) — for good, with the save after it.
/// What brings them back is asked as such a file opens
/// (card a-file-that-kept-a-deleted-rows-pictures-offers-them-back).
///
/// ⚠️Only of a gone row that left none of what the row still shows. A picture
/// deleted on purpose is to stay so (유저 2026-12-03: 「지우고 저장한건
/// 사라져야 정상임」): a deleted row is never brought back, and a row unlinked
/// before the other was deleted has copies of the same cels — so what it
/// shows is under the gone row's name too, where the delete that empties took
/// it along or it was never this row's. Seen in files 1.0.1 saved of each.
List<EmptiedRow> rowsEmptiedByADelete(
  Project project, {
  required CelOwners owners,
  required Iterable<BrushFrameKey> kept,
  required Iterable<BrushFrameKey> unowned,
}) {
  final rows = projectLayerIdValues(project);
  final left = _byHome(owners, [
    for (final cel in unowned)
      if (!rows.contains(cel.layerId.value)) cel,
  ]);
  if (left.isEmpty) {
    return const [];
  }
  final shown = _byHome(owners, kept);
  final given = <LayerLinkMember, Set<PictureId>>{};
  final emptied = <EmptiedRow>[];
  for (final track in project.tracksOfEveryTimeline) {
    for (final cut in track.cuts) {
      for (final row in cut.layers) {
        final home = owners.homeOf(
          trackId: track.id,
          cutId: cut.id,
          layerId: row.id,
        );
        final shows = shown[home]?.keys ?? const <PictureId>[];
        final before = given[home] ??= {};
        final pictures = _picturesFor(
          // Linked rows list cels of their own beside the ones they share.
          {
            for (final cel in row.frames)
              for (final picture in picturesOf(cel))
                if (!before.contains(picture)) picture,
          },
          home,
          left.values.where((its) => !shows.any(its.containsKey)),
        );
        if (pictures.isNotEmpty) {
          before.addAll([for (final (from, _) in pictures) from.pictureId]);
          emptied.add((track: track, cut: cut, row: row, pictures: pictures));
        }
      }
    }
  }
  return emptied;
}

/// [cels] by the home of the row each is kept under, and its picture.
Map<LayerLinkMember, Map<PictureId, BrushFrameKey>> _byHome(
  CelOwners owners,
  Iterable<BrushFrameKey> cels,
) {
  final byHome = <LayerLinkMember, Map<PictureId, BrushFrameKey>>{};
  for (final cel in cels) {
    (byHome[owners.homeOfCel(cel)] ??= {})[cel.pictureId] = cel;
  }
  return byHome;
}

/// Those of [pictures] one gone row left ([left], a map a row) — of two that
/// did, the one that left more of them — each to be kept at [home].
List<(BrushFrameKey, BrushFrameKey)> _picturesFor(
  Set<PictureId> pictures,
  LayerLinkMember home,
  Iterable<Map<PictureId, BrushFrameKey>> left,
) {
  var most = const <(BrushFrameKey, BrushFrameKey)>[];
  for (final its in left) {
    final found = [
      for (final picture in pictures)
        if (its[picture] case final from?)
          (
            from,
            BrushFrameKey(
              projectId: from.projectId,
              trackId: home.trackId,
              cutId: home.cutId,
              layerId: home.layerId,
              pictureId: picture,
            ),
          ),
    ];
    if (found.length > most.length) {
      most = found;
    }
  }
  return most;
}
