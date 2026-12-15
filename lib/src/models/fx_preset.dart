import 'layer_effect.dart';

/// A BUNDLE OF EFFECTS A PERSON NAMED, to put on a row at once (I-224) —
/// what a copy of the rail's selected fx headers takes (`EffectClipboard`),
/// kept under a name on this device.
///
/// 🗣️I-224 (유저 2026-12-14): 「컬러키+블러를 매번 일마다 동일하게 쓰니까
/// 한번에 쓸수있게 자기가 커스텀해서 만든다거나 … 최대한 규칙은 단순하게」 ·
/// I-224-Q1 (12-16): 「메뉴엔 적용만, 관리는 창 하나」 · 「로직이나 규칙만
/// 단순하면됨」. ⛔NO RULE OF ITS OWN: what it keeps is what a copy takes —
/// values and keys alike — and what it puts on a row is what a paste puts
/// (`EffectsAndFx.addEffectCopies`).
final class FxPreset {
  const FxPreset({required this.id, required this.name, required this.effects});

  /// What the library and its file know it by — kept through a rename, and
  /// what a file of it brought back in comes in in the place of.
  final String id;

  /// What the Fx list's プリセット level and the preset window say.
  final String name;

  /// The effects, in the order the rows' chains held them.
  final List<LayerEffect> effects;

  FxPreset renamed(String name) =>
      FxPreset(id: id, name: name, effects: effects);

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'effects': [for (final effect in effects) effect.toJson()],
  };

  /// [json] read back — null where it is not a whole preset: no id, no
  /// name, or an effect that is not one.
  static FxPreset? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      return null;
    }
    final id = json['id'];
    final name = json['name'];
    final effects = json['effects'];
    if (id is! String || name is! String || effects is! List<dynamic>) {
      return null;
    }
    try {
      return FxPreset(
        id: id,
        name: name,
        effects: [
          for (final effect in effects)
            LayerEffect.fromJson(effect as Map<String, dynamic>),
        ],
      );
    } on Object {
      return null;
    }
  }
}
