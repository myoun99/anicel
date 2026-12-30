import '../core/expression.dart';
import 'kept_preset.dart';

/// A WAY OF MOVING A PERSON NAMED ([KeptPreset]): the expression a row went
/// by, its numbers as they were written.
///
/// 🗣️유저 2026-12-29: 「값을 프리셋으로 둔다거나? wiggle 8 24 이거를 유저가
/// 프리셋 등록해서 이름지정하고 그런거?」
final class MotionPreset implements KeptPreset<MotionPreset> {
  const MotionPreset({required this.id, required this.name, required this.text});

  @override
  final String id;

  @override
  final String name;

  /// As a person reads it, a row it follows by the name it shows: a file of
  /// it goes to works whose rows are others.
  final String text;

  @override
  MotionPreset renamed(String name) =>
      MotionPreset(id: id, name: name, text: text);

  /// Whether a row that goes by [said] wears this one: it says the same but
  /// for how much ([Expression.shape]).
  bool isWornBy(String said) {
    final shape = Expression.tryRead(said).expression?.shape;
    return shape != null &&
        Expression.tryRead(text).expression?.shape == shape;
  }

  @override
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'text': text};

  /// [json] read back — null where it is not a whole preset. ⛔A text this
  /// build cannot read is one all the same: a newer build's.
  static MotionPreset? fromJson(Object? json) => switch (json) {
    {'id': final String id, 'name': final String name, 'text': final String text} =>
      MotionPreset(id: id, name: name, text: text),
    _ => null,
  };
}
