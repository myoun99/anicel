import '../core/read_each_once.dart';
import 'string_id.dart';

final class BrushPresetId extends StringId {
  const BrushPresetId(super.value);

  factory BrushPresetId.fromJson(Map<String, dynamic> json) =>
      theOne(BrushPresetId(json['value'] as String));
}
