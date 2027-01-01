import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';

/// [after], what an edit made of [before], on [bank] — the cels its row
/// holds by now, written since [before] was read by the edit of a row linked
/// with it. The edit's own part alone is laid on them: the cels it changed,
/// took out and brought, and every other as it stands.
///
/// A cel the edit still shows comes back with it, though the other row let
/// it go: a block carried from one of the rows onto the other.
///
/// 🚨And one [shownBeside] — by another row of the bank — stays in it,
/// whatever the edit says: it takes out what it stopped showing, and that is
/// nothing the others are to lose. ↩️A cel an edit left out took the blocks
/// of the rows linked with it along, so every step that writes a bank had to
/// ask them first, and each that did not took their pictures (01-01: eight
/// steps, the last a row made the conte).
Layer rowOnItsBank(
  Layer after, {
  required Layer before,
  required List<Frame> bank,
  Set<FrameId> shownBeside = const {},
}) {
  final was = <FrameId, Frame>{for (final cel in before.frames) cel.id: cel};
  final written = <FrameId, Frame>{for (final cel in after.frames) cel.id: cel};
  final held = {for (final cel in bank) cel.id};
  final shown = {for (final block in after.timeline.values) block.frameId};
  Frame asWritten(Frame cel) => switch (written[cel.id]) {
    final now? when now != was[cel.id] => now,
    _ => cel,
  };
  return after.copyWith(
    frames: [
      for (final cel in bank)
        if (written.containsKey(cel.id) ||
            !was.containsKey(cel.id) ||
            shownBeside.contains(cel.id))
          asWritten(cel),
      for (final cel in written.values)
        if (!held.contains(cel.id) &&
            (!was.containsKey(cel.id) || shown.contains(cel.id)))
          cel,
    ],
  );
}
