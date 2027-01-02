import 'dart:math' as math;

import '../models/brush_dab.dart';
import '../models/brush_edit_canvas_input_settings.dart';
import '../models/brush_shape.dart';
import '../models/brush_tip_mask.dart';
import 'brush_dab_interpolator.dart';
import 'brush_stroke_dynamics.dart';
import 'takes_back.dart';

/// 🚨★★★THE SECOND TIP IS A SECOND STROKE (board
/// an-imported-pencil-drops-its-second-brush Q3 b, 유저 2026-10-25 「두 번째
/// 획으로 다시 만든다」) — what the stroke shows of it is beside
/// `dualViewAlpha` (ABI 60). This is where its dabs come
/// from, and the ONE place every producer makes them — the live stroke and
/// the brush list's swatch: the same interpolator the first tip's dabs come
/// out of walks the first tip's path at the second tip's own size and
/// spacing, and every dab it lays is an ordinary dab of the second tip
/// ([BrushDab.second]).
///
/// The path is the first tip's dabs as the path lays them, their pressure
/// read — before the stroke's dynamics scatter or turn them: the second
/// stroke follows the pen, not the first tip's spray.
///
/// A second tip's dab lays its colour and opacity whole, and the flow of
/// its own the brush came in with ([BrushShape.dualFlow], one unless it said):
/// how hard it bites is the view's density, applied once over the stroke.
///
/// Its own way along the path — spacing, 向き, scatter — is the second
/// tip's ([BrushShape.secondTip]) through the code the first tip's goes
/// through: the same interpolator, then the same [BrushStrokeDynamics].
class BrushSecondStroke {
  BrushSecondStroke._(
    this._shape,
    this._view,
    this._tip,
    this._dynamics,
    this._walk,
    this._placement,
  );

  /// The second stroke [shape]'s strokes draw, or null when it has no
  /// second tip. [random] throws its scatter and its turns.
  static BrushSecondStroke? of(BrushShape shape, {math.Random? random}) {
    final view = shape.dualView;
    final tip = shape.dualMask;
    final placement = shape.secondTip;
    if (view == null || tip == null || placement == null) {
      return null;
    }
    return BrushSecondStroke._(
      shape,
      view,
      tip,
      BrushStrokeDynamics(
        settings: BrushEditCanvasInputSettings.fromShape(placement),
        random: random,
      ),
      BrushDabWalk(
        BrushDabInterpolator.of(placement),
        spacingOf: (_) => math.max(shape.dualSpacing, BrushShape.minSpacing),
      ),
      placement,
    );
  }

  final BrushShape _shape;
  final BrushDualView _view;
  final BrushTipMask _tip;
  final BrushStrokeDynamics _dynamics;
  final BrushDabWalk _walk;
  final BrushShape _placement;

  /// Whether the second stroke turns on the stroke's direction, as
  /// [BrushStrokeDynamics.readsDirection] says of the first: a press waits
  /// for it either way.
  bool get readsDirection => _dynamics.readsDirection;

  /// The second tip's dab before the next, which that one grows from.
  BrushDab? _previous;

  /// Its walk's and its turns'; its dice are the stroke's to take back.
  TakesBack mark() {
    final previous = _previous;
    // No dab, no reading yet.
    final walk = previous == null ? _walk.restart : _walk.mark();
    final dynamics = _dynamics.mark();
    return () {
      _previous = previous;
      walk();
      dynamics?.call();
    };
  }

  /// The second tip's dabs along [path], numbered from [firstSequence] — a
  /// segment's worth at a time, the walk carried over from the last.
  /// [directionDegrees] is the stroke's way at this step, which a turn to
  /// follow it or a scatter across it reads.
  List<BrushDab> follow(
    List<BrushDab> path, {
    required int firstSequence,
    double? directionDegrees,
  }) {
    final laid = <BrushDab>[];
    for (final dab in path) {
      final along = _walk.to(
        _secondOf(dab),
        firstSequence: firstSequence + laid.length,
      );
      if (along.isEmpty) {
        continue;
      }
      laid.addAll(sweptFromSizeToSize(along, previous: _previous));
      _previous = along.last;
    }
    return _dynamics.apply(
      laid,
      firstSequence: firstSequence,
      directionDegrees: directionDegrees,
    );
  }

  BrushDab _secondOf(BrushDab dab) => BrushDab(
    center: dab.center,
    color: 0xFF000000,
    size: dab.size * _shape.dualMaskScale,
    opacity: 1,
    flow: _placement.stampFlowAt(dab.size * _shape.dualMaskScale),
    hardness: dab.hardness,
    pressure: dab.pressure,
    sequence: dab.sequence,
    roundness: _shape.dualRoundness,
    angleDegrees: _shape.dualAngleDegrees,
    tiltAzimuthDegrees: dab.tiltAzimuthDegrees,
    tiltAltitude: dab.tiltAltitude,
    twistDegrees: dab.twistDegrees,
    speed: dab.speed,
    tipMask: _tip,
    dual: _view,
    second: true,
    keepsDarkest: _shape.dualKeepsDarkestDab,
    antiAlias: dab.antiAlias,
  );
}
