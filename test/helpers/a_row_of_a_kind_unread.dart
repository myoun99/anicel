import 'package:anicel/src/models/layer.dart';

/// A row of a kind this build has no word for, as a newer Anicel's file
/// writes one (`kind: 'hologram'`) and this build reads it
/// (`LayerKind.unread`) — standing where [told] says, a field this build's
/// placement laws read (`folderId`, `attachedTo`, …) or any the newer
/// build wrote.
Layer aRowOfAKindUnread({
  String id = 'holo',
  String name = 'Hologram 1',
  Map<String, Object?> told = const {},
}) => Layer.fromJson({
  'id': {'value': id},
  'name': name,
  'kind': 'hologram',
  ...told,
});
