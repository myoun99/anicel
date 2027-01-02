import 'package:flutter/widgets.dart';

/// An icon whose parts take less than all of the ink, the faintest first —
/// as `DrawnIcons` lists one.
typedef IconLayers = List<({IconData icon, double ink})>;

/// [ink] as a layer that takes [share] of it is drawn in.
Color inkOfLayer(Color ink, double share) =>
    share == 1 ? ink : ink.withValues(alpha: ink.a * share);

/// [layers] where an [Icon] stands: as large as the [IconTheme] there says,
/// and in its colour.
class LayeredGlyph extends StatelessWidget {
  const LayeredGlyph(this.layers, {super.key});

  final IconLayers layers;

  @override
  Widget build(BuildContext context) {
    final ink = IconTheme.of(context).color!;
    return Stack(
      children: [
        for (final (:icon, ink: share) in layers)
          Icon(icon, color: inkOfLayer(ink, share)),
      ],
    );
  }
}
