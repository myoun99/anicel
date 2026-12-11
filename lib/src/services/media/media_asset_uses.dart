import '../../models/brush_frame_key.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/media_asset.dart' show normalizedMediaPath;
import '../../models/project.dart';
import '../../models/timesheet_info.dart' show WorkPicture;
import '../../models/timesheet_sheet_kind.dart' show CompanySheet;
import '../../models/track_id.dart';
import '../persistence/cel_places.dart'
    show
        CelPlace,
        DrawingCelPlace,
        PlaceOwner,
        RowDrawingPlaces,
        celPlacesByKey,
        placeOwnerOf;
import '../project_lookup.dart' show projectLayersWithOwners;

/// Where a project uses a file of its media pool, by the names a person
/// finds it by there (F-118).
///
/// 유저 2026-09-12: 「미디어풀의 타임라인에서 쓰는중 버튼, 정확히 어디서
/// 쓰는건지 모르겠음. 해당 버튼 누르면 공용창 띄워서 어디서 쓰는지 리스트로
/// 표시하도록. 그리고 풀에서 그냥 제거버튼 누르면 사용중인데 제거하겠습니까?
/// 배치한 레이어/프레임이 삭제됩니다. 라고 표시해서 강제삭제할수있게」.
///
/// 🚨ONE answer for all three: the pool row's in-use mark is this list not
/// being empty, the window the mark opens shows it, and removing the file
/// asks about it and takes exactly it away.
sealed class MediaAssetUse {
  const MediaAssetUse();
}

/// A row placed from the file — a movie, a still or a sequence kept as a
/// reference — which points at it (`Layer.mediaReference`).
final class RowMediaUse extends MediaAssetUse {
  const RowMediaUse({
    required this.cutId,
    required this.layerId,
    required this.owner,
    required this.layerName,
  });

  final CutId cutId;
  final LayerId layerId;
  final PlaceOwner owner;
  final String layerName;
}

/// A frame that carries the file as its sound (an `AudioClip` linked to
/// it).
final class FrameMediaUse extends MediaAssetUse {
  const FrameMediaUse({
    required this.trackId,
    required this.cutId,
    required this.layerId,
    required this.frameId,
    required this.place,
  });

  /// The track the row belongs to: its owner for a row the track owns, the
  /// track of its cut otherwise.
  final TrackId trackId;

  /// The cut holding the row; null for a row the track owns (an SE row).
  final CutId? cutId;
  final LayerId layerId;
  final FrameId frameId;
  final DrawingCelPlace place;
}

/// A picture of the work its sheets print from the file — its company logo
/// or its conte cover's picture (작품 설정).
final class WorkPictureMediaUse extends MediaAssetUse {
  const WorkPictureMediaUse(this.picture);

  final WorkPicture picture;
}

/// A cut whose timesheet prints on a company's paper drawn from the file —
/// the cut's own copy of the paper, its picture carried by the project
/// (🗣️I-197-Q1: 「쓰는 프로젝트에 사본」).
final class CutPaperMediaUse extends MediaAssetUse {
  const CutPaperMediaUse({required this.cutId, required this.owner});

  final CutId cutId;

  /// The cut, by the names a person finds it by.
  final PlaceOwner owner;
}

/// A sheet's ink whose picture carries the file as a photo (I-97) — a conte
/// band, an envelope box, a timesheet page.
final class SheetPhotoMediaUse extends MediaAssetUse {
  const SheetPhotoMediaUse({required this.key, required this.place});

  /// The ink the photo is on.
  final BrushFrameKey key;

  /// Where that ink is, by the names a person finds it by.
  final CelPlace place;
}

/// Every use [project] has of the file at [asked] — the work's pictures,
/// the papers its cuts print on, then its rows in the order the project
/// holds them, then the sheets' photos of it — lazily, so asking whether
/// there is one stops at the first.
///
/// A sound counts on a frame its row still holds (REC1-A): a link to a frame
/// that is gone plays nothing anywhere, so it must not hold the pool
/// hostage. A frame linking the file twice is one use.
///
/// ⚠️A row counts in a CUT. A track's own rows are its SE rows and its
/// transition row, made by the track: no verb puts a reference on one (the
/// placement planners, the layer paste and the cut duplicate all write a
/// cut's rows), so there is no row of the track a person could be sent to,
/// or that a removal could delete.
///
/// [sheetPhotos] is what the sheets' ink names, by cel (I-97 —
/// `SheetPhotoEdits.pathsByCel`): a photo lives in its ink's picture, which
/// the project does not hold. A cel carrying the file twice is one use.
Iterable<MediaAssetUse> mediaAssetUsesOf(
  Project project,
  String asked, {
  Map<BrushFrameKey, List<String>> sheetPhotos = const {},
}) sync* {
  final path = normalizedMediaPath(asked);
  for (final picture in WorkPicture.values) {
    if (picture.pathIn(project.timesheetInfo) case final used?
        when normalizedMediaPath(used) == path) {
      yield WorkPictureMediaUse(picture);
    }
  }
  for (final track in project.tracksOfEveryTimeline) {
    for (final cut in track.cuts) {
      if (cut.metadata.sheetKind case CompanySheet(:final form)
          when normalizedMediaPath(form.picture) == path) {
        yield CutPaperMediaUse(
          cutId: cut.id,
          owner: placeOwnerOf(project, track: track, cut: cut),
        );
      }
    }
  }
  for (final owned in projectLayersWithOwners(project)) {
    final layer = owned.layer;
    final cut = owned.cut;
    final owner = placeOwnerOf(project, track: owned.track, cut: cut);
    if (cut != null && layer.mediaReference?.assetPath == path) {
      yield RowMediaUse(
        cutId: cut.id,
        layerId: layer.id,
        owner: owner,
        layerName: layer.name,
      );
    }
    final linked = {
      for (final clip in layer.audioClips)
        if (clip.filePath == path) clip.frameId,
    };
    if (linked.isEmpty) {
      continue;
    }
    final row = RowDrawingPlaces(owner: owner, layer: layer);
    for (final frame in layer.frames) {
      if (linked.contains(frame.id)) {
        yield FrameMediaUse(
          trackId: owned.track.id,
          cutId: cut?.id,
          layerId: layer.id,
          frameId: frame.id,
          place: row.of(frame),
        );
      }
    }
  }
  final onSheets = [
    for (final MapEntry(:key, value: paths) in sheetPhotos.entries)
      if (paths.contains(path)) key,
  ];
  if (onSheets.isEmpty) {
    return;
  }
  for (final (key, place) in celPlacesByKey(project, onSheets)) {
    yield SheetPhotoMediaUse(key: key, place: place);
  }
}
