import 'package:anicel/src/models/track.dart';

/// A track of a kind this build has no word for, as a newer Anicel's file
/// writes one (`type: 'hologram'`) and this build reads it
/// (`Track.unread`) — with what else the newer build [wrote] of it.
Track aTrackOfAKindUnread({
  String id = 'holo-track',
  String name = 'Hologram track',
  Map<String, Object?> wrote = const {},
}) => Track.fromJson({
  'id': {'value': id},
  'name': name,
  'type': 'hologram',
  ...wrote,
});
