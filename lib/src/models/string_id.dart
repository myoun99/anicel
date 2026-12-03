/// Shared base for the project's typed string identifiers.
///
/// Each concrete id (e.g. `LayerId`, `CutId`) wraps a single [String] value
/// and stays a distinct type: two ids are equal only when they have the same
/// runtime type *and* the same value, so `LayerId('a') != CutId('a')`.
///
/// Concrete ids remain tiny, and each is read from a file as the ONE
/// object the read under way holds for its value (`theOne`,
/// read_each_once.dart):
///
/// ```dart
/// final class LayerId extends StringId {
///   const LayerId(super.value);
///   factory LayerId.fromJson(Map<String, dynamic> json) =>
///       theOne(LayerId(json['value'] as String));
/// }
/// ```
///
/// ↩️A drawing's id left this family (12-03, `FrameId`): there are a
/// quarter of a million of them in a big file, and an extension type holds
/// one without an object around it.
abstract class StringId {
  const StringId(this.value);

  final String value;

  Map<String, dynamic> toJson() => {'value': value};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StringId &&
          other.runtimeType == runtimeType &&
          other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
