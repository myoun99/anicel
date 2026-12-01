import '../core/read_each_once.dart';
import 'string_id.dart';

final class BrushGroupId extends StringId {
  const BrushGroupId(super.value);

  factory BrushGroupId.fromJson(Map<String, dynamic> json) =>
      theOne(BrushGroupId(json['value'] as String));
}
