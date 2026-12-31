import 'dart:math' as math;

import '../models/brush_dab.dart';
import '../models/brush_edit_canvas_input_settings.dart';
import '../models/brush_shape.dart';
import '../models/canvas_point.dart';
import '../models/dirty_region.dart';
import '../models/guide_transform.dart';
import 'brush_dab_interpolator.dart';
import 'brush_ground_color_mixing.dart';
import 'brush_in_and_out_along.dart';
import 'brush_pressure_dynamics.dart';
import 'brush_second_stroke.dart';
import 'brush_stroke_dynamics.dart';
import 'brush_tip_stamp_cache.dart';
import 'canvas_segment_clipper.dart';
import 'guide_stroke_input.dart' show replicateDabs;
import 'input/pen_readings.dart';
import 'stroke_curve.dart' show StrokeCurve;
import 'takes_back.dart';

/// How a stroke opens: [at] a place of its cel, on its own roll of the
/// [dice] — and [length] long, where that is known before it is laid.
typedef StrokeOpening = ({CanvasPoint at, int dice, double? length});

/// THE DABS ONE BRUSH LAYS ON ONE CEL along the line a hand draws: the line
/// in, a point and what the pen read there at a time ([press], [goTo]), and
/// the dabs out — walked at the brush's own spacing, sized, thrown, turned
/// and mixed as it says.
///
/// ONE of these for the cel under the hand and one for every other the
/// stroke runs on into (🗣️유저 2026-12-30, F-756-Q1: 「칸마다 제 굵기로」):
/// each lays what the brush lays on it, whatever the cels' pixels measure on
/// the paper. ↩️It was the view's own state, spread over fourteen fields,
/// while a stroke was one cel's.
class BrushStrokeDabs {
  /// Nothing is laid past [wall], and everything is laid once more for each
  /// of [copies].
  factory BrushStrokeDabs(
    BrushEditCanvasInputSettings settings, {
    required StrokeOpening from,
    required DirtyRegion wall,
    List<GuideTransform> copies = const [],
  }) => BrushStrokeDabs._(
    settings,
    [
      for (var dice = 0; dice <= 6; dice += 1)
        DiceThrownAgain(from.dice + dice),
    ],
    from: from,
    wall: wall,
    copies: copies,
  );

  BrushStrokeDabs._(
    this._settings,
    this._dice, {
    required StrokeOpening from,
    required DirtyRegion wall,
    required List<GuideTransform> copies,
  }) : _wall = wall,
       _copies = copies,
       _line = (at: from.at, directionDegrees: null, last: null),
       _opensPast = !wall.containsPoint(x: from.at.x, y: from.at.y),
       _walk = _walkOf(_settings.shape, random: _dice[0]),
       _inputRandom = _dice[3],
       _inAndOut = BrushInAndOutAlong(
         _settings.shape.inAndOut,
         from: from.at,
         length: from.length,
       ),
       _dynamics = BrushStrokeDynamics(
         settings: _settings,
         random: _dice[2],
         tipRandom: _dice[4],
       ),
       _secondStroke = BrushSecondStroke.of(
         _settings.shape,
         random: _dice[5],
       ),
       _mixer = BrushGroundColorMixer(
         shape: _settings.shape,
         random: _dice[6],
       );

  final BrushEditCanvasInputSettings _settings;
  final DirtyRegion _wall;

  /// The stroke's dice, one for each thing it throws, from its press.
  final List<DiceThrownAgain> _dice;

  /// The acting symmetry's copies, frozen as the stroke begins so an axis
  /// edited mid-stroke cannot tear the stroke in half.
  final List<GuideTransform> _copies;

  /// Every dab laid, in order.
  final List<BrushDab> laid = [];

  /// Where the line is, past the [_wall] or not.
  CanvasPoint get at => _line.at;

  /// The line as it stands: where it is, which way it went last (visual CCW
  /// degrees) — kept across stationary events so direction-following tips do
  /// not snap back —, and the walk's last dab as the pen and the line sized
  /// it: the next grows from it ([sweptFromSizeToSize]). No dab opens a line.
  ///
  /// One, so that a line shown ahead is taken back whole ([ahead]).
  ({CanvasPoint at, double? directionDegrees, BrushDab? last}) _line;

  /// Whether the press is past the wall: the line opens where a move crosses
  /// in, as it does wherever it has been out ([CanvasSegmentClipper]).
  final bool _opensPast;

  /// Placement dynamics: scatter, jitter, direction rotation.
  final BrushStrokeDynamics _dynamics;

  /// The SECOND tip's stroke, walking the same path; null for a brush with
  /// one tip.
  final BrushSecondStroke? _secondStroke;

  /// How far the line has come, for its 入り抜き.
  final BrushInAndOutAlong _inAndOut;

  /// The walk along the pen's readings: where the next dab stands. ⚠️On the
  /// UNTRANSFORMED dabs — anchoring on scattered or jittered ones would wander
  /// the spacing.
  final BrushDabWalk _walk;

  static BrushDabWalk _walkOf(BrushShape shape, {required math.Random random}) =>
      BrushDabWalk(
        BrushDabInterpolator.of(shape),
        spacingOf: (dab) => brushSpacingFor(dab, shape, random: random),
      );

  /// Ground-colour mixing: it numbers the stroke's steps, so it must see the
  /// dabs in stroke order. The ground they read is the cel as it stood when
  /// the stroke began (`BrushLiveStrokeRasterizer.mixOver`).
  final BrushGroundColorMixer _mixer;

  /// The ランダム row's dice for every per-dab setting (F-176-Q2).
  final math.Random _inputRandom;

  /// Whether what is laid turns on the way the line goes.
  bool get readsDirection =>
      _dynamics.readsDirection || (_secondStroke?.readsDirection ?? false);

  /// The stroke's FIRST dab, under the press, the pen reading [readings] —
  /// and [directionDegrees] the way it set off, once a move has said so; a
  /// tap that never moved has no direction to follow. None for a press past
  /// the wall: the first dab comes where a move crosses in.
  List<BrushDab> press(PenReadings readings, {double? directionDegrees}) {
    if (_opensPast) {
      return const [];
    }
    final opening = _inAndOut.taper(
      _pressed(_opensAt((position: at, readings: readings))),
    );
    _line = (
      at: at,
      directionDegrees: _line.directionDegrees,
      last: opening.lastOrNull ?? _line.last,
    );
    return _lays(opening, directionDegrees: directionDegrees);
  }

  /// The dabs from where the line is to [to].
  List<BrushDab> goTo(PenPoint to) {
    _inAndOut.goTo(to.position);
    final (at: from, directionDegrees: before, :last) = _line;
    _line = (at: to.position, directionDegrees: before, last: last);
    final seen = const CanvasSegmentClipper().clip(
      previous: from,
      current: to.position,
      wall: _wall,
    );
    if (seen == null) {
      return const [];
    }
    final opens = seen.startsNewVisibleSegment || last == null;
    final opening = opens
        ? _pressed(_opensAt((position: seen.start, readings: to.readings)))
        : const <BrushDab>[];
    final going = _pressed(
      _walksTo(
        (position: seen.end, readings: to.readings),
        sequence: laid.length + opening.length,
      ),
    );
    final along = sweptFromSizeToSize(
      _inAndOut.taper([...opening, ...going]),
      previous: opens ? null : last,
    );
    if (along.isEmpty) {
      return const [];
    }
    final direction =
        strokeDirectionDegrees(from: from, to: to.position) ?? before;
    _line = (at: to.position, directionDegrees: direction, last: along.last);
    return _lays(along, directionDegrees: direction);
  }

  /// The dabs from where the line is to [to], as [goTo] would lay them now —
  /// and the line left where it is: they are shown till the stroke says how it
  /// went there ([StrokeCurve]), and what is laid then is thrown as they were.
  /// None before the first dab.
  ///
  /// 🚨Whatever a dab moves is marked here: what was not would go on from
  /// where the line never went.
  List<BrushDab> ahead(PenPoint to) {
    final from = laid.length;
    final line = _line;
    final back = [
      for (final dice in _dice) dice.mark(),
      if (line.last != null) _walk.mark(),
      _inAndOut.mark(),
      _mixer.mark(),
      ?_dynamics.mark(),
      ?_secondStroke?.mark(),
    ];
    final shown = goTo(to);
    laid.length = from;
    _line = line;
    for (final takesBack in back) {
      takesBack();
    }
    return shown;
  }

  /// [path] — the first tip's dabs before anything placed them — thrown and
  /// turned, the second tip's behind them, and all of it mixed.
  ///
  /// R20-B: dabs resolve through the tip-stamp cache HERE, at generation —
  /// the overlay, the commit, undo replay and the .anicel all see the same
  /// resolved dabs (an analytic tip quantized into a prerotated mask, a
  /// raster tip as it is — F-251).
  ///
  /// Symmetry copies the DABS, after interpolation, spacing and dynamics
  /// have been computed once. The copy transforms are rigid, so distances —
  /// and therefore spacing — survive them exactly, and every copy of the
  /// stroke lands in the same batch as the original. That last part is why
  /// the axis does not darken: the copies pre-blend together instead of
  /// compositing over each other.
  List<BrushDab> _lays(
    List<BrushDab> path, {
    required double? directionDegrees,
  }) {
    final firstTip = _mixer.isActive
        ? _mixer.apply(_thrown(path, directionDegrees))
        : _thrown(path, directionDegrees);
    final emitted = BrushTipStampCache.instance.resolveDabs(
      replicateDabs(
        [
          ...firstTip,
          ...?_secondStroke?.follow(
            path,
            firstSequence: laid.length + firstTip.length,
            directionDegrees: directionDegrees,
          ),
        ],
        _copies,
        firstSequence: laid.length,
      ),
    );
    laid.addAll(emitted);
    return emitted;
  }

  List<BrushDab> _thrown(List<BrushDab> path, double? directionDegrees) =>
      _dynamics.apply(
        path,
        firstSequence: laid.length,
        directionDegrees: directionDegrees,
      );

  /// The base dab a line opens with, at [point].
  List<BrushDab> _opensAt(PenPoint point) {
    _walk.restart();
    return _walksTo(point, sequence: laid.length);
  }

  /// The base dabs from the reading before to one at [point].
  List<BrushDab> _walksTo(PenPoint point, {required int sequence}) =>
      _walk.to(_reading(point, sequence: sequence), firstSequence: sequence);

  /// [dabs] scaled by what the pen read at each, per the brush's curves
  /// (BB-3) — after the walk, so each inserted dab scales by its own
  /// interpolated pressure rather than the segment endpoint's.
  List<BrushDab> _pressed(List<BrushDab> dabs) => _settings.hasPressureDynamics
      ? [
          for (final dab in dabs)
            applyBrushInputDynamics(
              dab,
              shape: _settings.shape,
              random: _inputRandom,
            ),
        ]
      : dabs;

  /// Builds a dab carrying the base tool size/opacity and the current input
  /// pressure. Pressure scaling is applied after interpolation (see
  /// [_pressed]) so each inserted dab scales by its own
  /// interpolated pressure rather than the segment endpoint's.
  BrushDab _reading(PenPoint point, {required int sequence}) {
    final settings = _settings;
    final (:position, :readings) = point;
    return BrushDab(
      center: position,
      color: settings.color,
      size: settings.size,
      // F-12: a dab carries only its OWN variation (the pressure curve and
      // the jitter multiply this). The tool's opacity is the accumulated
      // stroke's ceiling and rides `BrushDabSequence.opacity` instead.
      // F-205 (유저 2026-09-28): the variation is a ceiling too — a dab
      // settles at its opacity where dabs pile up (`GpuDab.opacity`).
      // ↩️Per dab it multiplied like flow, and a light press piled up to the
      // full slider wherever the stroke crossed itself.
      opacity: 1,
      flow: settings.shape.stampFlowAt(settings.size),
      hardness: settings.hardness,
      falloff: settings.shape.falloff,
      pressure: readings.pressure,
      sequence: sequence,
      tiltAzimuthDegrees: readings.lean?.azimuthDegrees ?? 0.0,
      tiltAltitude: readings.lean?.altitude,
      twistDegrees: readings.twist,
      speed: readings.speed,
      roundness: settings.roundness,
      angleDegrees: settings.angleDegrees,
      tipMask: settings.tipMask,
      // The second tip is a stroke of its own ([_secondStroke]); every dab
      // of the stroke carries how the two show.
      dual: settings.shape.dualView,
      keepsDarkest: settings.shape.keepsDarkestDab,
      textureMask: settings.textureMask,
      textureScale: settings.textureScale,
      textureOnStroke: settings.shape.textureOnStroke,
      textureDensity: settings.shape.stampTextureDensity,
      textureMode: settings.textureMode,
      // 🚨THE EDGE STEP AND THE DUAL DENSITY WERE NOT HERE, and the panel
      // has been writing both for a while: 아웃 오브 the brush's settings,
      // into the shape, and no further. The only producer that ever carried
      // `antiAlias` onto a dab was `BrushDab.fromInputSample` — which
      // nothing in the app called — so the pin that watched it was green
      // while the canvas ignored the setting entirely.
      antiAlias: settings.antiAlias,
      erase: settings.erase,
      blurs: settings.blurs,
    );
  }
}

/// How far from its line [stroke] lays anything, at the most: a line walked
/// this far outside a window lays inside it what it lays there however it
/// came, and one farther from it lays nothing there.
double strokeReachOf(BrushEditCanvasInputSettings stroke) =>
    stroke.size * 2 * (1 + stroke.scatterRadiusRatio);
