import 'package:collection/collection.dart' show IterableExtension;

import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/import/import_warning.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart' show LayerEffect;
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/project_timeline.dart';
import '../../models/row_settings.dart';
import '../../models/storyboard_video_row_name.dart';
import '../../models/track.dart';
import '../../models/track_id.dart';
import '../../models/track_transform_lane_carrier.dart';
import '../../models/transform_track.dart' show transformPropertyOfLaneId;
import '../../services/commands/one_key_a_name.dart' show NamesReplaced;
import '../../services/media/media_asset_uses.dart';
import '../../services/persistence/cel_places.dart';
import '../../services/project_lookup.dart';
import 'app_strings.dart';
import 'model_vocabulary.dart'
    show
        EffectParameterSpecWords,
        LayerEffectWords,
        RowSettingWords,
        TransformPropertyWords;

/// What a timeline is called: its name, or the one its number gives.
String timelineNameOf(ProjectTimeline timeline) =>
    timeline.name ?? AppText.strings.timelineNumbered(timeline.number);

/// A cut's [name] as a place that names the cut stood in writes it — 🗣️
/// F-491 (유저 2026-10-27): 「컷 이름 앞에 c 붙이도록. 즉 컷이름 500이면
/// c500 되도록」 — and nothing for a gap's empty one.
String cutNameWritten(String name) => name.isEmpty ? '' : 'c$name';

/// What holds a place as one line: its name, after its timeline's where
/// that is not the open one ([PlaceOwner]).
String ownerLine(PlaceOwner owner) => switch (owner.away) {
  null => owner.name,
  final timeline => '${timelineNameOf(timeline)} · ${owner.name}',
};

/// A ROW as one line: what holds it — its cut, or its track — and its name.
///
/// Five lists name a row — a frame's place (its first two parts), a media
/// pool file's row uses, a link badge's partners, a lane key's link notice
/// and the rows a delete takes from other cuts ([rowPlaceLinesElsewhere])
/// — so a row reads the same wherever it is listed.
String rowPlaceLine({required PlaceOwner owner, required String layerName}) =>
    '${ownerLine(owner)} · $layerName';

/// A place in a project as one line of a list: the names it is found by,
/// joined the way the canvas title joins a cut, a layer and a frame.
///
/// The lists that speak in these lines — the pictures a save could not
/// carry (C-save-percent), the uses of a media pool file (F-118) and the
/// frames a link takes (I-18, [drawingPlaceLines]) — so a frame on a row
/// reads the same in all of them.
///
/// 🗣️F-284 (유저 2026-10-04): 「링크된 오디오 링크버튼눌러서 쓰는곳
/// 확인할때, 인덱스도 표시. 예를들어 se는 지금 S1 등 트랙이름까지만
/// 표시되는데, S1의 15 … 프레임 링크된거 보여줄때도 동일하게 해서 링크된거
/// 보여주는 창 다 법 통일해서 적용」 — a drawing's line ends with WHERE its
/// blocks start, each as [framePlace] writes a frame's place
/// ([FramePlaceLabel]). ↩️It ended with the name, and a sound has none.
String celPlaceLine(CelPlace place, {required FramePlaceLabel framePlace}) {
  final strings = AppText.strings;
  return switch (place) {
    // An unnamed drawing writes no name on every kind but animation's
    // ([LayerKind.unnamedDrawingIsInbetween], 유저 2026-09-26: 「애니메이션
    // 이외 레이어는 이름없으면 진짜 이름없도록」), so its row names it alone.
    // ↩️The image row's alone until then — the layer's name is the picture's.
    DrawingCelPlace(
      :final owner,
      :final layerName,
      :final celName,
      :final blockStarts,
    ) =>
      [
        rowPlaceLine(owner: owner, layerName: layerName),
        if (celName.isNotEmpty) celName,
        if (blockStarts.isNotEmpty) blockStarts.map(framePlace).join(', '),
      ].join(' · '),
    ConteRowInkPlace(:final owner, :final celName, :final blockStart) => [
      strings.panelConte,
      ownerLine(owner),
      if (celName.isNotEmpty) celName,
      framePlace(blockStart),
    ].join(' · '),
    EnvelopeInkPlace(:final owner) =>
      '${strings.panelEnvelope} · ${ownerLine(owner)}',
    TimesheetInkPlace(:final owner) =>
      '${strings.panelTimesheet} · ${ownerLine(owner)}',
    ViewerInkPlace(:final fileName) =>
      '${strings.panelMediaViewer} · $fileName',
    GoneCelPlace() => strings.saveCelsLostGone,
  };
}

/// Each of [cels] as [celPlaceLine] names it, in the order a person meets
/// them in [project] ([celPlacesByKey]) — ONE name for a picture wherever it
/// is told of: by the window that asks of one that would not read, and by
/// the notices of what a save or an export went without.
Map<BrushFrameKey, String> celPlaceLines(
  Project project,
  Iterable<BrushFrameKey> cels, {
  required FramePlaceLabel framePlace,
}) => {
  for (final (cel, place) in celPlacesByKey(project, cels))
    cel: celPlaceLine(place, framePlace: framePlace),
};

/// How a list writes a frame's place on its row — the app's one notation,
/// which follows the seconds display: the session's
/// (`ProjectAccess.framePlaceLabel`).
typedef FramePlaceLabel = String Function(int frameIndex);

/// [of] — a cut's written name, a file's — and the frames of it from [from]
/// to [to] where it has any: what the graphics device refused
/// (`RefusedPlace`).
String refusedPlaceLine(
  String of, {
  required int? from,
  required int? to,
  required FramePlaceLabel framePlace,
}) => switch ((from, to)) {
  (final from?, final to?) when from != to =>
    '$of · ${framePlace(from)}–${framePlace(to)}',
  (final from?, _) => '$of · ${framePlace(from)}',
  _ => of,
};

/// [layerId]'s drawings [frameIds], each as [celPlaceLine] names it, in the
/// order given — none for a row [project] does not hold, or for a drawing
/// its bank does not.
///
/// What a LINK notice lists (I-18): 「대상의 프레임을 리스트로서」 — the
/// drawings a join by name discards, and those a 겸용 conversion replaces,
/// one line each, however many there are.
List<String> drawingPlaceLines(
  Project project,
  LayerId layerId,
  Iterable<FrameId> frameIds, {
  required FramePlaceLabel framePlace,
}) {
  final owned = _rowOf(project, layerId);
  if (owned == null) {
    return const [];
  }
  final row = RowDrawingPlaces(
    owner: placeOwnerOf(project, track: owned.track, cut: owned.cut),
    layer: owned.layer,
    cut: owned.cut,
  );
  return [
    for (final frameId in frameIds)
      if (owned.layer.frameById(frameId) case final frame?)
        celPlaceLine(row.of(frame), framePlace: framePlace),
  ];
}

/// Each of [notices] said by the place [project] shows its drawing at
/// ([drawingPlaceLines], [DrawingNotice.at]) — as the file named it where
/// no row of [project] holds it.
List<ImportWarning> drawingNoticesSaid(
  Project project,
  Iterable<DrawingNotice> notices, {
  required FramePlaceLabel framePlace,
}) => [
  for (final notice in notices)
    ...switch (drawingPlaceLines(
      project,
      notice.layerId,
      [notice.frameId],
      framePlace: framePlace,
    )) {
      [] => [notice.warning],
      final places => [for (final place in places) notice.at(place)],
    },
];

/// [layerId]'s row as [rowPlaceLine] names it — none for a row [project]
/// does not hold.
///
/// What a lane KEY's link notice lists: the keys a join re-values sit on
/// that row's lanes, and a key has no drawing of its own to name. A track's
/// V row wears lanes and is no layer: it is asked for by the id its lanes
/// go by ([trackTransformLaneCarrierId]) and named as its label is.
List<String> rowPlaceLines(Project project, LayerId layerId) => [
  if (trackIdOfTransformLaneCarrier(layerId) case final trackId?)
    ?_videoRowLine(project, trackId)
  else if (_rowOf(project, layerId) case final owned?)
    rowPlaceLineOf(project, owned),
];

/// What [layerId]'s row has, by its [names], each after the row as
/// [rowPlaceLine] names it — none for a row [project] does not hold.
List<String> _linesOfRow(
  Project project,
  LayerId layerId,
  Iterable<String> names,
) => [
  for (final row in rowPlaceLines(project, layerId))
    for (final name in names) '$row · $name',
];

/// [effects] of [layerId]'s row, a line each ([_linesOfRow]).
List<String> rowEffectLines(
  Project project,
  LayerId layerId,
  Iterable<LayerEffect> effects,
) => _linesOfRow(project, layerId, [
  for (final effect in effects) effect.labelFor(AppText.language),
]);

/// [settings] of [layerId]'s row, a line each ([_linesOfRow]).
List<String> rowSettingLines(
  Project project,
  LayerId layerId,
  Iterable<RowSetting> settings,
) => _linesOfRow(project, layerId, [
  for (final setting in settings) setting.labelFor(AppText.language),
]);

/// The names of [layerId]'s row whose key becomes another, a line each
/// ([_linesOfRow]) after the lane it is on.
List<String> rowKeyNameLines(
  Project project,
  LayerId layerId,
  NamesReplaced names,
) => _linesOfRow(project, layerId, [
  for (final (:lane, :name) in names.transform) '${lane.laneLabel} · $name',
  for (final (:effect, :lane, :name) in names.effects)
    '${effect.labelFor(AppText.language)} · '
        '${_effectLaneLabel(effect, lane)} · $name',
]);

/// [effect]'s lane [lane] as its row calls it: a parameter by its own name,
/// where the effect stands as a transform's lane.
String _effectLaneLabel(LayerEffect effect, String lane) =>
    effect.specOf(lane)?.labelFor(AppText.language) ??
    transformPropertyOfLaneId(lane)!.laneLabel;

/// The V row of [trackId] as a line — its name ([storyboardVideoRowName]),
/// after its timeline's where that is not the open one ([ownerLine]); null
/// for a track [project] does not hold.
String? _videoRowLine(Project project, TrackId trackId) {
  for (final timeline in project.timelines) {
    for (final (index, track) in timeline.tracks.indexed) {
      if (track.id == trackId) {
        return ownerLine(
          PlaceOwner(
            storyboardVideoRowName(index),
            away: placeOwnerOf(project, track: track, cut: null).away,
          ),
        );
      }
    }
  }
  return null;
}

/// The rows of [rows] that stand in cuts other than [cutId], each as
/// [rowPlaceLine] names it — its timeline first where that is not the open
/// one: cut by cut as the timelines hold them, each cut's rows top first.
///
/// What a delete window lists under the rows of the cut it is asked in:
/// the rows the delete takes from the other cuts a row stands in too.
/// 07-21 「완전 링크」 said a linked row's delete goes to every cut WITH a
/// notice — 「컷 X에서도 함께 사라집니다」 — and no window said it.
List<String> rowPlaceLinesElsewhere(
  Project project,
  Set<LayerId> rows, {
  required CutId cutId,
}) {
  final byCut = <CutId, List<String>>{};
  for (final owned in projectLayersWithOwners(project)) {
    final cut = owned.cut;
    if (cut != null && cut.id != cutId && rows.contains(owned.layer.id)) {
      (byCut[cut.id] ??= []).add(rowPlaceLineOf(project, owned));
    }
  }
  return [for (final lines in byCut.values) ...lines.reversed];
}

String rowPlaceLineOf(
  Project project,
  ({Track track, Cut? cut, Layer layer}) owned,
) => rowPlaceLine(
  owner: placeOwnerOf(project, track: owned.track, cut: owned.cut),
  layerName: owned.layer.name,
);

/// [layerId]'s row in [project] with what holds it, wherever it lives.
({Track track, Cut? cut, Layer layer})? _rowOf(
  Project project,
  LayerId layerId,
) => projectLayersWithOwners(
  project,
).firstWhereOrNull((owned) => owned.layer.id == layerId);

/// One use of a media pool file as a line of the list the pool shows: a
/// picture of the work where it is set, a row by its cut and its name, a
/// frame as [celPlaceLine] names it.
String mediaAssetUseLine(
  MediaAssetUse use, {
  required FramePlaceLabel framePlace,
}) => switch (use) {
  WorkPictureMediaUse(:final picture) =>
    '${AppText.strings.workSettingsTitle} · '
        '${AppText.strings.workPictureName(picture)}',
  CutPaperMediaUse(:final owner) =>
    '${ownerLine(owner)} · ${AppText.strings.sheetPaper}',
  RowMediaUse(:final owner, :final layerName) => rowPlaceLine(
    owner: owner,
    layerName: layerName,
  ),
  FrameMediaUse(:final place) => celPlaceLine(place, framePlace: framePlace),
  SheetPhotoMediaUse(:final place) => celPlaceLine(
    place,
    framePlace: framePlace,
  ),
};

/// The rows that [layerId] in [cutId] shares its pictures with — every
/// OTHER member of its link group, in the group's order — each as
/// [rowPlaceLine] names it. Empty when the row is not linked.
///
/// 🗣️유저 2026-09-25: 「링크버튼통해서 어디랑 링크되고있는지만 제대로
/// 표시하게」 — the badge said only THAT the pictures are shared, never with
/// whom; a link is made by duplicating now, never by a name, so the name
/// cannot tell you either.
///
/// I-150-Q3 (유저 2026-11-03): 「배지에도 겸용이란 이름이아니라 동기컷? 뭐
/// 그런식으로 따로 표시」 — the row itself in its 동기컷's other cuts is no
/// partner here ([LayerLinkRegistry.linkedBeyondItsSync]); those cuts are
/// listed apart ([syncPartnerLines]).
List<String> linkPartnerLines(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  return [
    for (final member in project.linkRegistry.linkedBeyondItsSync(
      cutId: cutId,
      layerId: layerId,
    ))
      ?_memberLine(project, member),
  ];
}

/// The other cuts of [cutId]'s 동기컷 (`CutSync`) — the one cut, standing in
/// other timelines — each as [cutPlaceLine] names it, its timeline first.
/// Empty for a cut of its own.
List<String> syncPartnerLines(Project project, {required CutId cutId}) => [
  for (final other in project.linkRegistry.syncOf(cutId)?.cuts ?? const [])
    if (other != cutId) ?cutPlaceLine(project, other),
];

/// A CUT as one line: what holds it, as [ownerLine] writes it — its timeline
/// first where that is not the open one. Null for a cut no track holds.
String? cutPlaceLine(Project project, CutId cutId) =>
    switch (cutPositionOf(project, cutId)) {
      null => null,
      final position => ownerLine(
        placeOwnerOf(project, track: position.track, cut: position.cut),
      ),
    };

/// [member] as [rowPlaceLine] names it; null for a member whose row is gone.
String? _memberLine(Project project, LayerLinkMember member) =>
    rowPlaceLines(project, member.layerId).firstOrNull;
