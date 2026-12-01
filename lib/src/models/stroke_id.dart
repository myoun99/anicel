import '../core/read_each_once.dart';
import 'string_id.dart';

final class StrokeId extends StringId {
  const StrokeId(super.value);

  factory StrokeId.fromJson(Map<String, dynamic> json) =>
      theOne(StrokeId(json['value'] as String));
}
