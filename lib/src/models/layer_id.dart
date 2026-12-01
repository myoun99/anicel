import '../core/read_each_once.dart';
import 'string_id.dart';

final class LayerId extends StringId {
  const LayerId(super.value);

  factory LayerId.fromJson(Map<String, dynamic> json) =>
      theOne(LayerId(json['value'] as String));
}
