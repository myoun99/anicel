import 'package:flutter/widgets.dart';

/// A COLOUR SHOWN AS A DOT — a flyout row's whose subject is a colour
/// (`PanelFlyoutSwatch`), a layer colour preset's, and the two a rail row
/// wears on its kind (`LayerColorDots`).
///
/// 14 rather than a glyph's 16: the same circle the rail draws for the same
/// mark, so a list and the row it was opened from show one size of dot.
class SwatchDot extends StatelessWidget {
  const SwatchDot(this.color, {super.key, this.extent = listExtent});

  /// A list's, whose rows keep the place where they have no colour to show.
  static const double listExtent = 14;

  /// The gap between the two of a pair.
  static const double pairGap = 4;

  final Color color;
  final double extent;

  @override
  Widget build(BuildContext context) => Container(
    width: extent,
    height: extent,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
