import 'package:flutter/widgets.dart';

import '../theme/strip_ground.dart';
import 'device_grid.dart';
import 'device_grid_safe_area.dart';
import 'top_strip_bottom.dart';

/// The editor's top [strip] and the workspace [canvas] under it: above it on
/// a ground of the strips' own, and lying on it where they have none
/// ([StripGround]).
///
/// ⛔One tree for either, as the workspace's is: a switch between the two
/// moves the strip and the workspace, and mounts neither again.
///
/// The strip is the SECOND link in the window-origin chain — beside a ground
/// everything below it, the canvas too, starts at its height — so that is
/// landed on the grid.
class StripsOverCanvas extends StatelessWidget {
  const StripsOverCanvas({
    super.key,
    required this.strip,
    required this.canvas,
  });

  final Widget strip;
  final Widget canvas;

  @override
  Widget build(BuildContext context) {
    // Nothing where the editor's safe area kept it out here.
    final safe = deviceGridInsetsOf(context, bottom: false);
    final height = DeviceGrid.of(context).position(topStripHeight);
    final from = StripGround.worn.besideCanvas(EdgeInsets.only(top: height));
    return MediaQuery.removePadding(
      context: context,
      removeLeft: true,
      removeTop: true,
      removeRight: true,
      child: Stack(
        children: [
          Positioned.fill(top: from.top, child: canvas),
          Positioned(
            left: safe.left,
            top: safe.top,
            right: safe.right,
            height: height,
            child: strip,
          ),
        ],
      ),
    );
  }
}
