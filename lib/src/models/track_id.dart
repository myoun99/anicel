import '../core/read_each_once.dart';
import 'string_id.dart';

final class TrackId extends StringId {
  const TrackId(super.value);

  factory TrackId.fromJson(Map<String, dynamic> json) =>
      theOne(TrackId(json['value'] as String));
}
