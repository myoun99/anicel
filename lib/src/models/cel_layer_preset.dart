import 'cel_layers.dart';
import 'kept_preset.dart';

/// THE LAYERS OF A CEL UNDER A NAME A PERSON GAVE — pressed, the cels have
/// the same ones at once.
///
/// 🗣️a-cel-holds-layers-of-its-own-Q9 (유저 2026-12-30): 「대신 같은레이어
/// 종류 사용하기위해 프리셋기능 있으면 좋을듯. 레이어 프리셋생성? 여러
/// 프레임 선택해서 생성하는등 선택범위 동작도 최대한 지원하고」. ⛔None comes
/// with the app, as no layer colour's does.
final class CelLayerPreset implements KeptPreset<CelLayerPreset> {
  const CelLayerPreset({
    required this.id,
    required this.name,
    required this.layers,
  });

  @override
  final String id;

  @override
  final String name;

  /// What stands in a cel, the lowest first, each named
  /// (`CelLayersFromAPreset.keptBy`). No picture is a preset's.
  final CelLayers layers;

  @override
  CelLayerPreset renamed(String name) =>
      CelLayerPreset(id: id, name: name, layers: layers);

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'cel': layers.toJson(),
  };

  /// [json] read back — null where it is not a whole preset: no id, no
  /// name, or no layer.
  static CelLayerPreset? fromJson(Object? json) {
    if (json case {
      'id': final String id,
      'name': final String name,
      'cel': final Map<String, dynamic> cel,
    }) {
      try {
        final layers = CelLayers.fromJson(cel);
        return layers.layers.isEmpty
            ? null
            : CelLayerPreset(id: id, name: name, layers: layers);
      } on Object {
        return null;
      }
    }
    return null;
  }
}
