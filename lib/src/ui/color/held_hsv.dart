import 'package:flutter/material.dart';

/// The colour as hue, saturation and value, held for a picker that edits
/// those three: a hue survives passing through zero saturation or value,
/// where an RGB round trip would forget it.
///
/// The wheel's, the square's and the HSV bars' one hold (F-684, 유저
/// 2026-12-10: the three are views of one colour panel) — ↩️the wheel kept
/// it in its own State, the one picker of the three there was.
class HeldHsv extends StatefulWidget {
  const HeldHsv({
    super.key,
    required this.color,
    required this.onColorChanged,
    required this.builder,
  });

  /// The active brush color (ARGB int, the brush tool state's format).
  final int color;

  final ValueChanged<int> onColorChanged;

  /// The picker, over the held colour and what sets it.
  final Widget Function(
    BuildContext context,
    HSVColor hsv,
    ValueChanged<HSVColor> onChanged,
  )
  builder;

  @override
  State<HeldHsv> createState() => _HeldHsvState();
}

class _HeldHsvState extends State<HeldHsv> {
  late HSVColor _hsv = HSVColor.fromColor(Color(widget.color));

  @override
  void didUpdateWidget(covariant HeldHsv oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-derive HSV only for a colour the picker does not already show:
    // its own emissions round-trip through the parent as exactly that
    // colour and must not clobber the held hue.
    // ↩️F-571 (유저 2026-11-07): this compared with the wheel's LAST
    // EMISSION, which outlived its round trip. The triangle's black corner
    // is #000000 at every hue, so after one drag there, every black picked
    // from the palette below (past another colour) was taken for the
    // wheel's own echo, and the wheel stayed on the colour before it.
    if (widget.color != oldWidget.color &&
        widget.color != _hsv.toColor().toARGB32()) {
      _hsv = HSVColor.fromColor(Color(widget.color));
    }
  }

  void _setHsv(HSVColor hsv) {
    setState(() => _hsv = hsv);
    widget.onColorChanged(hsv.toColor().toARGB32());
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _hsv, _setHsv);
}
