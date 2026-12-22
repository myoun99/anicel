import 'kept_preset.dart';
import 'layer_color.dart';

/// THE COLOURS A ROW SHOWS IN, UNDER A NAME A PERSON GAVE — pressed, the
/// rows show in them at once.
///
/// 🗣️a-row-shows-in-one-colour (유저 2026-12-20): 「프리셋 만들수있게 해서
/// 유저가 그림자용/하이라이트용 이렇게 레이어컬러 프리셋 만들게하고, 그거
/// 누르면 바로 적용되는식」. ⛔None comes with the app: which colour is the
/// shadow's is each studio's own.
final class LayerColorPreset implements KeptPreset<LayerColorPreset> {
  const LayerColorPreset({
    required this.id,
    required this.name,
    required this.color,
  });

  @override
  final String id;

  @override
  final String name;

  /// The two colours, shown.
  final LayerColor color;

  @override
  LayerColorPreset renamed(String name) =>
      LayerColorPreset(id: id, name: name, color: color);

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'main': color.main,
    'sub': color.sub,
  };

  /// [json] read back — null where it is not a whole preset.
  static LayerColorPreset? fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'main': final int main,
      'sub': final int sub,
    } =>
      LayerColorPreset(
        id: id,
        name: name,
        color: LayerColor(main: main, sub: sub),
      ),
    _ => null,
  };
}
