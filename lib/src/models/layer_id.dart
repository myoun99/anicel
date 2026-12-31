import '../core/read_each_once.dart';
import '../core/run_count.dart';
import 'string_id.dart';

final class LayerId extends StringId {
  const LayerId(super.value);

  /// The next row id of the run ([countInRun]) — one no project open in it
  /// holds, and none an undo hands back.
  ///
  /// 🚨AN ID FREE IN THE PROJECT IS NOT FREE IN THE SESSION, as a cut's is
  /// not (`mintCutId`). A row deleted, or made and undone, gives its id up
  /// while the session keeps its pictures for the undo — and a synced attach
  /// row's go by its own id and its base's cel (`FrameId.mirror`). A new row
  /// that took the first number the project had free took them too: the
  /// deleted row's drawings came back on it, and what was drawn there was
  /// the deleted row's no more (card
  /// inner-layers-are-proven-from-every-side ②, 2026-12-31).
  ///
  /// ↩️Two mints counted them, and each asked the project which were free:
  /// a session's (`default-layer-N`, from 1 again at every open) and a
  /// copying step's (`layer-N`, from 1 at every step).
  LayerId.minted() : this('$_counted${countInRun()}');

  /// The id a file holds: one the run counted, it counts past from here on
  /// ([countedPast]).
  factory LayerId.fromJson(Map<String, dynamic> json) {
    final name = json['value'] as String;
    if (name.startsWith(_counted)) {
      if (int.tryParse(name.substring(_counted.length)) case final count?) {
        countedPast(count);
      }
    }
    return theOne(LayerId(name));
  }

  static const _counted = 'row-';
}
