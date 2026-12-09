import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../input/two_axis_drag.dart' show TwoAxisScrollController;
import 'timeline_zoom_anchor_policy.dart';

/// A frame panel's zoom as it is laid — the zoom of the place it shows,
/// heard by the panel itself: a step anchors the frame axis, lays the
/// frames again ([lay]) and tells what reads the zoom as it builds
/// ([onTheZoom]). Nothing else is built by a step.
///
/// 🚨A ZOOM STEP BUILDS NO PANEL (F-658 — the conte on 12-09, the timeline
/// and the X-sheet with ③): the rows read the frames as laid where they lay
/// out and paint (R28 #4), and their hosts build nothing for a step. 🔬Surface
/// Pro 11, the AMMI OP, 40 notches, profile: on the conte with four big
/// rows a step built the body again — every track's rows and the rail's,
/// kept or not — and its first UI frame was 17.3 · 15.9 ms at the median,
/// laid instead 13.9 · 13.9 (its layout 3.8 · 3.3 → 1.8 · 1.9 ms, its builds
/// 2.5 · 2.2 → 0.7 · 0.6; 12-09, on 63b6b30aa); on the timeline it built the
/// panel and the grid — the rail's rows, every layer's lanes, the rows'
/// model — 7.6% of the UI thread's CPU across a step.
///
/// 🚨ONE HAND for the three surfaces (law ①). ↩️The conte heard its zoom in
/// a hand of its own, and the timeline's grids were built again by their
/// host for every step.
final class LaidZoom {
  LaidZoom({
    required double Function() asItStands,
    required TwoAxisScrollController Function() axis,
    required int? Function() anchorFrame,
    required VoidCallback lay,
  }) : _asItStands = asItStands,
       _axis = axis,
       _anchorFrame = anchorFrame,
       _lay = lay,
       _shown = ValueNotifier(asItStands());

  /// The zoom as it stands — the place's where one is heard.
  final double Function() _asItStands;

  /// The frame axis a step anchors.
  final TwoAxisScrollController Function() _axis;

  /// The frame a step holds where it stands on screen, if any.
  final int? Function() _anchorFrame;

  /// Lays the frames at the zoom shown, where no build reaches them.
  final VoidCallback _lay;

  final ValueNotifier<double> _shown;

  /// The place's zoom heard — a step of it shows itself ([step]).
  ValueListenable<double>? _heard;

  /// The zoom the panel is laid at — what a step is anchored from.
  double get value => _shown.value;

  /// [value] as it moves — for what hears it beside something else.
  ValueListenable<double> get shown => _shown;

  /// Hears [zoom] — the place's — from now on, and no other.
  void hear(ValueListenable<double>? zoom) {
    if (identical(zoom, _heard)) {
      return;
    }
    _heard?.removeListener(step);
    _heard = zoom?..addListener(step);
  }

  /// A step of the place's own zoom.
  void step() => show(anchored: true);

  /// The panel at the zoom as it stands: anchored where a step of this
  /// place's own moved it — the playhead held where it stood on screen,
  /// else the leading edge, or the point a notch or a pinch held — and not
  /// where the panel came to another place, at the zoom that place was left
  /// at (🗣️H78).
  void show({required bool anchored}) {
    final from = _shown.value;
    final to = _asItStands();
    // Laid at the zoom before the step's scroll: the axis follows the jump
    // at the zoom it lands in, its window and its room cut by the new cell
    // ([TimelineFrameAxisFollower.handleScroll]). ↩️Laid after it, the
    // conte's window stood cut by the old cell until the next scroll, and
    // near the end its room was sized by the old cell.
    if (from != to) {
      _shown.value = to;
      _lay();
    }
    // Taken whether or not this is a step: the point a notch or a pinch
    // held anchors the step it asked for and no later one.
    applyZoomAnchoredScroll(
      _axis(),
      pixelsPerFrame: (from: from, to: to),
      anchorFrame: _anchorFrame(),
      anotherPlace: !anchored,
    );
  }

  /// [build] at the zoom laid, built again by a step — what reads the zoom
  /// as it builds.
  Widget onTheZoom(Widget Function() build) => ValueListenableBuilder<double>(
    valueListenable: _shown,
    builder: (_, _, _) => build(),
  );

  void dispose() {
    _heard?.removeListener(step);
    _shown.dispose();
  }
}
