import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';

/// The one RUN [baseId]'s attach group stands in, in stack order — the rows
/// next to the base, with none of another group between: what a test asks
/// where rows were put down by. Every row of the group, wherever it stands,
/// is `attachedGroupMembers`.
List<Layer> attachedRun(LayerId baseId, List<Layer> layers) => layers.sublist(
  attachedGroupStartIndex(baseId, layers),
  attachedGroupEndIndex(baseId, layers),
);
