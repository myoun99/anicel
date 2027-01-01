import 'dart:math' as math;
import 'dart:typed_data' show Int32List;
import 'dart:ui' as ui;

import '../../models/canvas_viewport.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/pixel_run_contours.dart';
import '../../services/viewport_transform_matrix.dart';
import 'ants.dart';
import 'ants_on_texels.dart';
import 'ants_strip.dart';
import 'squares_met.dart';
import 'strip_turns.dart';

/// THE ANTS ROUND PIXELS: the outline of a selection
/// ([CanvasSelectionRegion.pixelContours]) as one strip, every contour of it,
/// laid once for a view — a pan moves it, and the march its dashes.
///
/// The sides of such an outline go along the canvas's axes, so each turn is a
/// right one: the strip is laid in the canvas's own space, and each corner of
/// it stands through the view as a place of the canvas does.
///
/// ↩️The app stroked the outline white and cut its dashes out of it, one
/// after another, at every step of the march
/// (pixel-ants-cost-a-frame-while-moving); and it was the app's alone: the
/// march asked for a frame at each of the display's, and a stroke drawn
/// within a selection was seen in half its pictures (🔬Surface, 2027-01-01:
/// 148 and 131 of a stroke's, 285 and 286 with no selection; card
/// a-brush-inside-a-selection-shows-half-its-pictures).
final class AntsRound implements Ants {
  AntsRound(this._region);

  final CanvasSelectionRegion _region;

  /// ⛔Read as they are laid, not as these are made: a region whose runs are
  /// not told waits for the GPU here.
  PixelContours get _contours => _region.pixelContours;

  /// How many points have been laid, by every outline.
  static int debugLaid = 0;

  /// What [_strip] was laid for — a view that is panned otherwise is this one.
  CanvasViewport? _view;
  ui.Vertices? _strip;

  @override
  void paint(
    ui.Canvas canvas, {
    required CanvasViewport view,
    required double phase,
  }) {
    final unpanned = view.copyWith(panX: 0, panY: 0);
    if (unpanned != _view) {
      _strip?.dispose();
      final turns = StripTurns(AntsStrip.aPixel / 2);
      _lay(turns, _Place.through(unpanned));
      _strip = turns.vertices();
      _view = unpanned;
    }
    canvas
      ..save()
      ..translate(view.panX, view.panY);
    AntsStrip.march(canvas, [_strip!], phase);
    canvas.restore();
  }

  OnTheTarget? _on;
  late LaidOnTexels _laid;

  @override
  LaidOnTexels laid({required OnTheTarget on}) {
    if (on != _on) {
      final half = AntsOnTexels.halfOf(AntsStrip.aPixel, on.scale);
      final turns = StripTurns(half);
      final place = _Place.through(on.view, scale: on.scale, corner: on.corner);
      _lay(turns, place);
      final squares = SquaresMet(on.size);
      _meet(squares, place, math.sqrt2 * half + 1);
      _laid = (turns: turns.floats, squares: [squares]);
      _on = on;
    }
    return _laid;
  }

  /// Lays the strip round every contour, the pattern begun anew at each: from
  /// one to the next by turns that have no width, which draw nothing.
  void _lay(StripTurns strip, _Place place) {
    debugLaid += _contours.pointCount;
    final off = strip.half / place.scale;
    _eachContour((xy, first, many) {
      var (cameX, cameY) = _way(xy, first + many - 1, first);
      var along = 0.0;
      for (var i = 0; i <= many; i += 1) {
        final at = first + i % many;
        final next = first + (i + 1) % many;
        final (goesX, goesY) = _way(xy, at, next);
        // The corner either side of it stands as far from both sides of the
        // turn. ⚠️No outline goes straight on by a point of it: its walk
        // merges a run's (`contours.rs`).
        final asideX = -(cameY + goesY) * off;
        final asideY = (cameX + goesX) * off;
        final (x, y) = (xy[2 * at], xy[2 * at + 1]);
        final (one, other) = (
          place.of(x + asideX, y + asideY),
          place.of(x - asideX, y - asideY),
        );
        if (i == 0 && strip.length > 0) {
          strip.leapTo(one);
        }
        strip.pair(one, other, along);
        along +=
            ((xy[2 * next] - x).abs() + (xy[2 * next + 1] - y).abs()) *
            place.scale;
        (cameX, cameY) = (goesX, goesY);
      }
    });
  }

  /// The way from point [from] of [xy] to point [to]: along an axis, one
  /// long.
  static (int, int) _way(Int32List xy, int from, int to) => (
    (xy[2 * to] - xy[2 * from]).sign,
    (xy[2 * to + 1] - xy[2 * from + 1]).sign,
  );

  /// Meets the squares the outline lies on, [reach] texels either side: its
  /// long sides one by one, and what is short between them by the box round
  /// some of it.
  void _meet(SquaresMet squares, _Place place, double reach) {
    const some = SquaresMet.side / 2;
    _eachContour((xy, first, many) {
      ui.Offset at(int i) {
        final point = first + i % many;
        return place.of(xy[2 * point].toDouble(), xy[2 * point + 1].toDouble());
      }

      var last = at(0);
      var box = ui.Rect.fromPoints(last, last);
      for (var i = 1; i <= many; i += 1) {
        final next = at(i);
        final wider = box.expandToInclude(ui.Rect.fromPoints(next, next));
        if ((next - last).distance > some) {
          squares
            ..meetTheBox(box, reach)
            ..meet(last, next, reach);
          box = ui.Rect.fromPoints(next, next);
        } else if (wider.longestSide > some) {
          squares.meetTheBox(box, reach);
          box = ui.Rect.fromPoints(last, next);
        } else {
          box = wider;
        }
        last = next;
      }
      squares.meetTheBox(box, reach);
    });
  }

  /// Every contour there is anything of: where its points start in [xy], and
  /// how many they are.
  void _eachContour(void Function(Int32List xy, int first, int many) round) {
    final PixelContours(:starts, :xy) = _contours;
    for (var contour = 0; contour + 1 < starts.length; contour += 1) {
      final first = starts[contour];
      final many = starts[contour + 1] - first;
      if (many > 0) {
        round(xy, first, many);
      }
    }
  }
}

/// Where a place of the canvas's lies: the view's own mapping, on a target's
/// texels at [scale] of them a logical pixel.
final class _Place {
  _Place._(this._a, this._b, this._c, this._d, this._e, this._f)
    : scale = math.sqrt(_a * _a + _b * _b);

  factory _Place.through(
    CanvasViewport view, {
    double scale = 1,
    (int, int) corner = (0, 0),
  }) {
    final by = viewportTransformMatrix(view).storage;
    return _Place._(
      by[0] * scale,
      by[1] * scale,
      by[4] * scale,
      by[5] * scale,
      by[12] * scale + corner.$1,
      by[13] * scale + corner.$2,
    );
  }

  final double _a;
  final double _b;
  final double _c;
  final double _d;
  final double _e;
  final double _f;

  /// How long a pixel of the canvas's is there.
  final double scale;

  ui.Offset of(double x, double y) =>
      ui.Offset(_a * x + _c * y + _e, _b * x + _d * y + _f);
}
