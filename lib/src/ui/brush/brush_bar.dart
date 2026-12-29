import 'package:flutter/material.dart';

import '../dashed_path.dart';
import '../theme/app_theme.dart';
import '../timeline/axis_turn.dart' show offsetAlong;
import '../widgets/owning_draggable.dart';
import 'brush_bar_place.dart';

/// The brush's bar as the workspace keeps it: where it stands, whether it
/// stands at all, and where it would land while a hand carries it.
class BrushBar extends ChangeNotifier {
  BrushBarPlace _place = BrushBarPlace.home;
  bool _shown = true;
  BrushBarPlace? _carried;

  BrushBarPlace get place => _place;

  /// 🗣️the-brush-values-pill-stands-anywhere-Q1 (유저 2026-12-24):
  /// 「스크롤도 없앨수있게하듯이, 브러시바도 패널설정에서 없애게 가능하도록」.
  bool get shown => _shown;

  /// Where the bar in hand lands if it is let go now — null with none in
  /// hand.
  BrushBarPlace? get carried => _carried;

  /// Whether the top strip holds it now.
  bool get onStrip => _shown && _place.onStrip;

  /// How far along the top strip it stands — null off it.
  double? get alongStrip => onStrip ? _place.along : null;

  void stand({BrushBarPlace? place, bool? shown}) {
    final next = place ?? _place;
    final nextShown = shown ?? _shown;
    if (next == _place && nextShown == _shown) {
      return;
    }
    _place = next;
    _shown = nextShown;
    notifyListeners();
  }

  /// What a hand over the strip, and over the canvas's floor, means — told
  /// by the two, each in the screen's coordinates. The strip is asked first,
  /// and answers null off itself.
  BrushBarPlace? Function(Offset global)? overStrip;
  BrushBarPlace? Function(Offset global)? overFloor;

  /// The hand carrying the bar has come to [global].
  void carryTo(Offset global) {
    final landing = overStrip?.call(global) ?? overFloor?.call(global);
    if (landing == null || landing == _carried) {
      return;
    }
    _carried = landing;
    notifyListeners();
  }

  /// The hand lets the bar go where it is shown to land.
  void letGo() {
    final landing = _carried;
    if (landing == null) {
      return;
    }
    _carried = null;
    _place = landing;
    notifyListeners();
  }
}

/// The dots at the bar's start: the one part of it that carries it.
///
/// 🗣️the-brush-values-pill-stands-anywhere-Q1 (유저 2026-12-24): 「옮길때는
/// 브러시바에서 배경위에 점선위젯 둬서, 그거 잡아끌어서 이동하는방식」.
class BrushBarGrip extends StatelessWidget {
  const BrushBarGrip({super.key, required this.bar, required this.axis});

  final BrushBar bar;

  /// The way the bar runs.
  final Axis axis;

  /// How much of the bar's length it takes.
  static const double run = 16;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.grab,
    child: OwningDraggable<BrushBar>(
      data: bar,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      // The bar itself is shown where it lands ([BrushBarLanding]).
      feedback: const SizedBox.shrink(),
      onDragUpdate: (details) => bar.carryTo(details.globalPosition),
      // Told of a drag's end and of its loss alike.
      onDragEnd: (_) => bar.letGo(),
      child: SizedBox(
        key: const ValueKey<String>('brush-bar-grip'),
        width: axis == Axis.horizontal ? run : double.infinity,
        height: axis == Axis.vertical ? run : double.infinity,
        child: CustomPaint(
          painter: _GripDots(axis: axis, color: AppColors.gripHover),
        ),
      ),
    ),
  );
}

class _GripDots extends CustomPainter {
  const _GripDots({required this.axis, required this.color});

  final Axis axis;
  final Color color;

  static const int _along = 2;
  static const int _across = 3;
  static const double _pitch = 5;
  static const double _radius = 1.2;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = color;
    final middle = size.center(Offset.zero);
    for (var i = 0; i < _along; i += 1) {
      for (var j = 0; j < _across; j += 1) {
        final along = (i - (_along - 1) / 2) * _pitch;
        final across = (j - (_across - 1) / 2) * _pitch;
        canvas.drawCircle(
          middle + offsetAlong(axis, along: along, across: across),
          _radius,
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GripDots oldDelegate) =>
      oldDelegate.axis != axis || oldDelegate.color != color;
}

/// The bar where it lands if it is let go now ([BrushBar.carried]): [child],
/// faint, in a dashed outline. No press reaches it.
class BrushBarLanding extends StatelessWidget {
  const BrushBarLanding({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    key: const ValueKey<String>('brush-bar-landing'),
    child: ExcludeSemantics(
      child: CustomPaint(
        foregroundPainter: _LandingOutline(AppColors.accent),
        child: Opacity(opacity: 0.5, child: child),
      ),
    ),
  );
}

class _LandingOutline extends CustomPainter {
  const _LandingOutline(this.color);

  final Color color;

  static const DashPattern _dashes = DashPattern(on: 4, off: 3);

  @override
  void paint(Canvas canvas, Size size) {
    final outline = AppShapes.control(size.shortestSide).getOuterPath(
      Offset.zero & size,
    );
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = color;
    for (final dash in dashesAlong(outline, _dashes)) {
      canvas.drawPath(dash, ink);
    }
  }

  @override
  bool shouldRepaint(_LandingOutline oldDelegate) =>
      oldDelegate.color != color;
}
