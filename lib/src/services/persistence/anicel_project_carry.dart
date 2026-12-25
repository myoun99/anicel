/// A project a public release wrote, carried up to the format this build
/// writes as it is read (`decodeAnicelProjectDocument`).
///
/// 🗣️유저 2026-12-09 (card files-open-across-versions-from-the-public-
/// release ②): 「파일 호환은 프로들 하는방식대로. 공개하면 마이그레이션
/// 해야하긴하겟지.」 — a newer Anicel opens an older file by carrying it up a
/// format at a time, and saves it in its own (「열기 = 올리기」). Before the
/// public release the floor rose instead (`anicelOldestReadFormatVersion`);
/// from 1.0.0, which wrote format 41, a format is carried, not dropped.
///
/// ⚠️Each step reads the shape its format WROTE, so its words are that
/// format's, spelled out here, not this build's names for them: a name
/// this build renames later is carried by a later step.
library;

import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/project.dart' show defaultProjectCameraSize;
import '../../models/property_track.dart';
import 'camera_scale_of_45.dart';

/// [project] — a document's project as format [saved] wrote it, the map
/// the reader just decoded and owns — carried where it lies to the format
/// this build writes, each format's step after [saved] in turn.
Map<String, dynamic> carryAnicelProjectUp(
  Map<String, dynamic> project, {
  required int saved,
}) {
  if (saved < 42) {
    _eachObjectIn(project, _colourKeysOf41);
  }
  if (saved < 46) {
    final frame = switch (project['cameraSize']) {
      final Map<String, dynamic> size => CanvasSize.fromJson(size),
      _ => defaultProjectCameraSize,
    };
    _eachObjectIn(project, (cut) => _cameraScaleOf45(cut, frame: frame));
  }
  return project;
}

/// [carry] on every object [json] holds, however deep it lies: a step
/// takes what it knows by its field — a cut its `camera`, a row, a track
/// and a conte their `effects` — wherever its format laid it.
void _eachObjectIn(
  Object? json,
  void Function(Map<String, dynamic> object) carry,
) {
  switch (json) {
    case final Map<String, dynamic> map:
      carry(map);
      for (final value in map.values) {
        _eachObjectIn(value, carry);
      }
    case final List<dynamic> list:
      for (final item in list) {
        _eachObjectIn(item, carry);
      }
  }
}

/// The scale of [cut]'s camera, of format 45, as format 46 reads it: how
/// large its [frame] is on the canvas, `frameScale`, where 45 said how
/// large the picture came out of it, `scale` ([frameScaleOfPictureScale]).
void _cameraScaleOf45(Map<String, dynamic> cut, {required CanvasSize frame}) {
  final camera = cut['camera'];
  if (camera is! Map<String, dynamic>) {
    return;
  }
  final pictures = camera.remove('scale') as List<dynamic>?;
  if (pictures == null) {
    return;
  }
  camera['frameScale'] = frameScaleOfPictureScale(
    PropertyTrack.fromJson(
      pictures,
      (value) => CanvasPoint.fromJson(value! as Map<String, dynamic>),
    ),
    frame: frame,
  ).toJson((value) => value.toJson());
}

/// The colour keys of [holder]'s chain, of format 41, as format 42 reads
/// them ([_colourKeyOf41]).
void _colourKeysOf41(Map<String, dynamic> holder) {
  if (holder['effects'] case final List<dynamic> effects) {
    effects.whereType<Map<String, dynamic>>().forEach(_colourKeyOf41);
  }
}

/// A colour key of format 41 as format 42 reads it (I-226-Q5): named
/// `linearColorKey` where 41 named it `colorKey` (fx-color-key-opacity-Q1),
/// its Amount is its effect opacity, value for value and key for key — none
/// where it names none, 41's default — and a key colour it names none of is
/// black, 41's default, as the one key a colour lane holds a value by.
void _colourKeyOf41(Map<String, dynamic> effect) {
  if (effect['kind'] != 'colorKey') {
    return;
  }
  effect['kind'] = 'linearColorKey';
  final parameters = effect['parameters'] = <String, dynamic>{
    ...?effect['parameters'] as Map<String, dynamic>?,
  };
  parameters['effectOpacity'] =
      parameters.remove('amount') ?? const <String, dynamic>{};
  final colors = effect['colors'] = <String, dynamic>{
    ...?effect['colors'] as Map<String, dynamic>?,
  };
  if (colors['keyColor'] case List<dynamic>(isNotEmpty: true)) {
    return;
  }
  colors['keyColor'] = PropertyTrack<int>.empty()
      .withKey(0, 0xFF000000)
      .toJson((argb) => argb);
}
