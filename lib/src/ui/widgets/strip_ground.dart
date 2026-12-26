import 'package:flutter/widgets.dart';

import 'live_sheet.dart';
import 'still_raster.dart';
import 'tick_layer.dart';

/// What a frame panel's STRIPS of controls stand on — its command bar, and
/// the transport's column down its left edge (I-228): a layer of their own,
/// an image of their own, and a sheet under them.
///
/// 🚨A strip stands on a layer of its own ([TickLayer.heard]) — laid out,
/// painted and described alone, with no build scope: its host's layer is
/// painted again for the panel's own changes, and the strip with it (🔬F-463,
/// 10-27: a notify that changed nothing on the timeline's bar painted it
/// with its host's layer — `a_notify_leaves_the_command_bar_alone_test`).
/// What ticks on it ticks on a layer of its own, in a box of its own size:
/// the play button's words, the level meter and the cut's name.
///
/// 🚨A STILL REGION OF ITS OWN, as a row is (`stillRow`): what a pick turns
/// on the bar — a pill standing down on a row of another kind, a verb's
/// gate — takes the bar's image and not the dock's (card a-row-pick-
/// breaks-the-timeline-dock-image, 12-19). ↩️A pill that stands down goes
/// under an opacity, its sheet's layers with it, and the dock's strata
/// were cut at those: a pick from a drawing row onto an S row threw the
/// dock's image away and took it again whole, twice.
///
/// 🚨A SHEET UNDER ITS CONTROLS ([LiveSheet]): their hover and press are
/// laid on it, and the strip's tick is left as it was — the dock keeps its
/// image (card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-
/// again, 2026-11-24). The strip's ground is its panel's, painted around it.
/// ↩️Each face painted its state in the tick, and a pointer going onto any
/// of them took the timeline's dock image again. The sheet stands inside
/// the tick, as a dock's tab strip's does: the tick is the strip's own layer
/// (F-463), the one a notify that changes nothing leaves unpainted.
class StripGround extends StatelessWidget {
  const StripGround({super.key, required this.debugLabel, required this.child});

  /// The strip's name among the still regions ([StillRaster.debugLabel]).
  final String debugLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) => TickLayer.heard(
    child: StillRaster(
      debugLabel: debugLabel,
      child: LiveSheet(child: child),
    ),
  );
}
