import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../repaint_props.dart';
import '../widgets/owning_axis_grip.dart';
import 'color_wheel_panel.dart' show ColorWheelPanel, paintColorIndicator;
import 'held_hsv.dart';

/// The square view (F-684, 유저 2026-12-10: 「사각형 컬러보기모드」):
/// saturation across and value up a square of the held hue, and the hue on
/// a strip under it — the pro apps' square picker beside the wheel's
/// triangle, holding the hue through a grey as the wheel does ([HeldHsv]).
class ColorSquarePanel extends StatelessWidget {
  const ColorSquarePanel({
    super.key,
    required this.color,
    required this.onColorChanged,
  });

  final int color;
  final ValueChanged<int> onColorChanged;

  /// All of the panel that does not shrink: the wheel's margin round it
  /// and the hue strip under the square.
  static const double fixedExtent =
      ColorWheelPanel.inset * 2 +
      ColorSquareGeometry.stripGap +
      ColorSquareGeometry.stripHeight;

  @override
  Widget build(BuildContext context) {
    // TOP-aligned as the wheel is (유저, R2 #8), as big as it fits.
    return HeldHsv(
      color: color,
      onColorChanged: onColorChanged,
      builder: (context, hsv, onChanged) => Padding(
        padding: const EdgeInsets.all(ColorWheelPanel.inset),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final side = ColorSquareGeometry.sideIn(
              Size(constraints.maxWidth, constraints.maxHeight),
            );
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: side,
                height: side + ColorSquareGeometry.stripGap +
                    ColorSquareGeometry.stripHeight,
                child: ColorSquare(
                  key: const ValueKey<String>('color-square'),
                  hsv: hsv,
                  onChanged: onChanged,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Which part of the square view a pointer engages; locked at pointer-down
/// so a drag never jumps between the square and the strip mid-gesture.
enum ColorSquareRegion { square, hueStrip, none }

/// Pure hit/mapping geometry, shared by the painter, the gestures and the
/// tests: the square at the top, as wide as the box, the strip under it.
class ColorSquareGeometry {
  ColorSquareGeometry(Size size) : side = sideIn(size);

  static const double stripHeight = 18;
  static const double stripGap = 8;

  /// The square's side in [size]: its width, or what the height leaves
  /// over the strip.
  static double sideIn(Size size) => math.max(
    0.0,
    math.min(size.width, size.height - stripGap - stripHeight),
  );

  final double side;

  double get _stripTop => side + stripGap;
  double get stripCenterY => _stripTop + stripHeight / 2;

  Rect get square => Rect.fromLTWH(0, 0, side, side);
  Rect get strip => Rect.fromLTWH(0, _stripTop, side, stripHeight);

  /// The strip owns everything below the gap's middle, the square
  /// everything above it — with the wheel's few pixels of slop round the
  /// outside, so a pull that starts on an edge is still a pull.
  ColorSquareRegion regionAt(Offset position) {
    const slop = 8.0;
    if (position.dx < -slop || position.dx > side + slop) {
      return ColorSquareRegion.none;
    }
    if (position.dy < -slop) {
      return ColorSquareRegion.none;
    }
    if (position.dy < side + stripGap / 2) {
      return ColorSquareRegion.square;
    }
    if (position.dy <= _stripTop + stripHeight + slop) {
      return ColorSquareRegion.hueStrip;
    }
    return ColorSquareRegion.none;
  }

  double _across(double dx) => side <= 0 ? 0 : (dx / side).clamp(0.0, 1.0);

  /// Saturation across, value up, clamped into the square.
  (double saturation, double value) svAt(Offset position) =>
      (_across(position.dx), 1 - _across(position.dy));

  /// Where ([saturation], [value]) sits in the square — the inverse of
  /// [svAt].
  Offset svPosition(double saturation, double value) =>
      Offset(saturation * side, (1 - value) * side);

  /// Hue in degrees along the strip, 0 at its left end, 360 at its right.
  double hueAt(Offset position) => _across(position.dx) * 360;

  /// Where [hue] sits on the strip — the inverse of [hueAt].
  Offset huePosition(double hue) => Offset(hue / 360 * side, stripCenterY);
}

class ColorSquare extends StatefulWidget {
  const ColorSquare({super.key, required this.hsv, required this.onChanged});

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  @override
  State<ColorSquare> createState() => _ColorSquareState();
}

class _ColorSquareState extends State<ColorSquare> {
  ColorSquareRegion _activeRegion = ColorSquareRegion.none;

  void _apply(Offset position, Size size) {
    final geometry = ColorSquareGeometry(size);
    switch (_activeRegion) {
      case ColorSquareRegion.square:
        final (saturation, value) = geometry.svAt(position);
        widget.onChanged(
          widget.hsv.withSaturation(saturation).withValue(value),
        );
      case ColorSquareRegion.hueStrip:
        widget.onChanged(widget.hsv.withHue(geometry.hueAt(position)));
      case ColorSquareRegion.none:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        // The wheel's grip (F-200): the claim at the press, and a pan that
        // takes the arena on its first movement.
        return OwningAxisGrip(
          axis: null,
          configure: (recognizer) {
            recognizer.onDown = (details) {
              _activeRegion = ColorSquareGeometry(
                size,
              ).regionAt(details.localPosition);
              _apply(details.localPosition, size);
            };
            // The move that wins the arena is reported here, not as an
            // update.
            recognizer.onStart = (details) =>
                _apply(details.localPosition, size);
            recognizer.onUpdate = (details) =>
                _apply(details.localPosition, size);
            recognizer.onEnd = (_) => _activeRegion = ColorSquareRegion.none;
            recognizer.onCancel = () =>
                _activeRegion = ColorSquareRegion.none;
          },
          child: CustomPaint(painter: _ColorSquarePainter(hsv: widget.hsv)),
        );
      },
    );
  }
}

class _ColorSquarePainter extends CustomPainter with RepaintOnProps {
  _ColorSquarePainter({required this.hsv});

  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final geometry = ColorSquareGeometry(size);
    final square = geometry.square;

    // The square: the hue at full strength, white laid over it from the
    // left and black from below — HSV's square, s across and v up.
    //
    // 🚨ITS EDGE IS DRAWN ONCE, by the hue's rectangle: the two over it are
    // laid past it, on what is there already. ↩️Each drew the edge for
    // itself, and where one fell between two pixels the hue was left in it
    // by the share the others did not cover — a line of the picked colour
    // round the square (F-757, 유저 2027-01-01).
    final past = square.inflate(2);
    void lay(LinearGradient gradient) => canvas.drawRect(
      past,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = gradient.createShader(square),
    );
    canvas
      ..saveLayer(past, Paint())
      ..drawRect(
        square,
        Paint()..color = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor(),
      );
    lay(const LinearGradient(colors: [Colors.white, Color(0x00FFFFFF)]));
    lay(
      const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00000000), Colors.black],
      ),
    );
    canvas.restore();

    // The strip: the hues left to right, the ring's sweep laid flat.
    final strip = geometry.strip;
    canvas.drawRect(
      strip,
      Paint()
        ..shader = LinearGradient(
          colors: [
            for (var hue = 0; hue <= 360; hue += 30)
              HSVColor.fromAHSV(1, (hue % 360).toDouble(), 1, 1).toColor(),
          ],
        ).createShader(strip),
    );

    paintColorIndicator(
      canvas,
      geometry.svPosition(hsv.saturation, hsv.value),
      5,
    );
    paintColorIndicator(
      canvas,
      geometry.huePosition(hsv.hue),
      ColorSquareGeometry.stripHeight * 0.34,
    );
  }

  @override
  Object get props => (hsv,);
}
