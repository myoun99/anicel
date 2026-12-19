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

import '../../models/property_track.dart';

/// [project] — a document's project as format [saved] wrote it, the map
/// the reader just decoded and owns — carried where it lies to the format
/// this build writes, each format's step after [saved] in turn.
Map<String, dynamic> carryAnicelProjectUp(
  Map<String, dynamic> project, {
  required int saved,
}) {
  if (saved < 42) {
    _eachEffectIn(project, _colourKeyOf41);
  }
  return project;
}

/// [carry] on every effect [json] holds — a row's chain, a track's, a
/// conte's: each list under `effects`, however deep it lies.
void _eachEffectIn(
  Object? json,
  void Function(Map<String, dynamic> effect) carry,
) {
  switch (json) {
    case final Map<String, dynamic> map:
      if (map['effects'] case final List<dynamic> effects) {
        for (final effect in effects) {
          if (effect case final Map<String, dynamic> effect) {
            carry(effect);
          }
        }
      }
      for (final value in map.values) {
        _eachEffectIn(value, carry);
      }
    case final List<dynamic> list:
      for (final item in list) {
        _eachEffectIn(item, carry);
      }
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
