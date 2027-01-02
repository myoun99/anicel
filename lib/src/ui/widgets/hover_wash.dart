import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'live_sheet.dart';

/// A wash: where it stands and what it wears — a box's, or the shape of
/// what it lies over (a V row's cut, `storyboardCutWashOn`).
typedef Wash = ({Rect rect, Decoration decoration});

/// [wash] on [canvas]: what it wears, over where it stands — a layer's
/// one way to paint a wash it is handed rather than lays as a box.
void paintWash(Canvas canvas, Wash wash) {
  // A colour in a shape: nothing it wears comes in later.
  final painter = wash.decoration.createBoxPainter(() {});
  painter.paint(
    canvas,
    wash.rect.topLeft,
    ImageConfiguration(size: wash.rect.size),
  );
  painter.dispose();
}

/// THE HOVER'S LIFT over a ground written on in [ink]: a faint wash of it —
/// the frame area's empty cell, a button or an empty cell of a sheet.
Color hoverLiftOf(Color ink) => ink.withValues(alpha: 0.10);

/// WHAT A POINTER HOVERS, WASHED (I-211-Q1): what [washOf] answers for what
/// [hover] says is under it, or none — the frame area's unit, and on a sheet
/// of paper the button or the cell a press there would take.
///
/// 🗣️F-756 (유저 2026-12-30, of the conte paper): 「이런 호버 시각적피드백은
/// 타임라인이랑 같은 사상임」 — so one layer paints both.
/// ↩️It was the timeline's own (`TimelineHoverWash`).
///
/// 🚨A HOVER MOVES NO BUILD: painted alone, in a layer of its own — the
/// hover is all that moves it (`HeldHover`). 🔬The rulers' hover, the same
/// way: a frame crossed built nothing and painted its writing alone (I-211
/// census).
///
/// 🚨AND TAKES NO IMAGE: that layer is one a still region draws live
/// ([LiveSheet.inPlace]), whichever panel it lies in. ↩️A plain boundary,
/// live only where its host stood it on a tick, as the frame area does: on a
/// sheet of paper nothing did, and 🔬a pointer over the timesheet took its
/// dock's image again for every cell it came to
/// (`a_pointer_over_any_control_takes_no_image_test`, 2027-01-02).
class HoverWash<H extends Object> extends StatefulWidget {
  const HoverWash({super.key, required this.hover, required this.washOf});

  final ValueListenable<H?> hover;

  /// The wash where the pointer hovers — none where nothing there answers
  /// it.
  final Wash? Function(H hover) washOf;

  @override
  State<HoverWash<H>> createState() => _HoverWashState<H>();
}

class _HoverWashState<H extends Object> extends State<HoverWash<H>> {
  /// What its layer shows — one for every painter it is built with.
  final _ShownWash _shown = _ShownWash();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LiveSheet.inPlace(
      child: CustomPaint(
        painter: _HoverWashPainter<H>(
          hover: widget.hover,
          washOf: widget.washOf,
          shown: _shown,
        ),
      ),
    ),
  );
}

/// The wash a [HoverWash]'s layer shows, as its last paint left it.
final class _ShownWash {
  Wash? wash;
  bool painted = false;
}

class _HoverWashPainter<H extends Object> extends CustomPainter {
  _HoverWashPainter({
    required this.hover,
    required this.washOf,
    required this.shown,
  }) : super(repaint: hover);

  final ValueListenable<H?> hover;
  final Wash? Function(H hover) washOf;
  final _ShownWash shown;

  Wash? get _wash {
    final at = hover.value;
    return at == null ? null : washOf(at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final wash = _wash;
    shown
      ..wash = wash
      ..painted = true;
    if (wash != null) {
      paintWash(canvas, wash);
    }
  }

  /// 🚨Built again with its host at every playhead move — a playing tick
  /// among them — it repaints only where the wash it draws changed.
  ///
  /// ⛔Never asks [old] for its wash: [old]'s [washOf] answers off the
  /// host as it was built then. 🔬The conte's held its track's old copy,
  /// and asked again after a drag laid the cuts anew it looked that track
  /// up in the new project and found none (I-211, 2026-12-10). The wash
  /// the layer shows ([shown]) is what is compared.
  @override
  bool shouldRepaint(_HoverWashPainter<H> old) =>
      old.hover != hover || !old.shown.painted || old.shown.wash != _wash;

  /// It says nothing to a screen reader — asked, the framework takes
  /// [shouldRepaint] for the answer, and the wash was found once more.
  @override
  bool shouldRebuildSemantics(_HoverWashPainter<H> old) => false;
}
