import 'dart:math' as math;

import '../core/alike_maths.dart';
import '../models/brush_dab.dart';
import '../models/brush_pressure_curve.dart';
import '../models/brush_shape.dart';
import 'brush_dab_share.dart';
import 'brush_pressure_dynamics.dart';

/// Makes each dab of a mixing brush a step of the stroke's chain — the
/// colour it deposits is the engine's to resolve, one dab at a time.
///
/// Clip Studio's 밑바탕 혼색 and Photoshop's Mixer Brush are one model: the
/// brush carries paint of its own, each dab moves it toward the canvas under
/// it, then lays a blend of it and the drawing colour. What a dab lays — a
/// colour, and how thick it is, the colour's alpha — is resolved AT
/// PLACEMENT, a step a dab, and pen-up bakes it into the dabs the stroke
/// keeps, so the commit, undo replay and the .anicel lay the stored dabs
/// byte-identically ([BrushDab.mixedAs]). Each dab moves the canvas toward
/// that ([BrushDab.mixes]).
///
/// What a brush carries lives a stroke, so the steps run in stroke order. That
/// ordering is load-bearing: the rasterizers may never reorder or
/// parallelise dabs within a stroke.
///
/// ↩️THE GROUND IS READ ON THE ENGINE (board
/// `the-mixing-brush-reads-a-whole-tile-back-for-its-ground`, 11-17; 🗣️유저
/// 「cpu로하는거 최대한 전부 gpu로 · 진짜 cpu가 빠를수밖에 없는거만 cpu로」):
/// till then this resolved the colour itself, reading an 8×8 grid of the
/// cel under each dab — and a tile the engine had made was read back whole
/// the first time a dab met it, a wait for all the GPU had been handed
/// (the stroke's own dabs among it), and kept on the CPU besides. What
/// stays here is what does not read the ground: the brush's curves and
/// dice, made in the stroke's order as before. The walk — the canvas, what
/// is carried — is the engine's (gpu_engine `mix.wgsl`).
class BrushGroundColorMixer {
  BrushGroundColorMixer({required this.shape, this.random});

  final BrushShape shape;

  /// The ランダム row's dice for 絵の具量 and 絵の具濃度 — the stroke's own,
  /// as [applyBrushInputDynamics] takes its. Without them that row is
  /// skipped.
  final math.Random? random;

  /// The next step's place in the stroke's chain.
  int _steps = 0;

  bool get isActive => shape.picksUpGround;

  /// Returns [dabs], each naming its step of the chain ([BrushDab.mix]).
  ///
  /// 🚨A STEP MIXES AS CLIP STUDIO DOES (card
  /// a-mixing-brush-mixes-as-clip-studio-does, 2027-01-01; 🗣️유저 「기본적으로
  /// 다 클튜대로」). The brush carries a colour and how thick it is. Each dab,
  /// where it lands after the dynamics:
  /// • reads the canvas AS IT STANDS THERE — the cel as the stroke's dabs
  ///   before this one have moved it —, evenly over the brush: a colour, and
  ///   how much of the brush ink covers;
  /// • moves the colour it carries toward that one, and its thickness toward
  ///   that cover, by a pull 색 늘이기 sets ([_pullAt]): the higher the
  ///   stretch, the further a picked-up colour is drawn out;
  /// • moves the canvas toward the drawing colour and what it carries, by a
  ///   share 물감량 sets ([_paintAt]) — as much of what it carries as there
  ///   is —, as thick as 물감 농도, and as what it carries for the rest.
  /// 🔬Clip Studio 5's strokes of a hard white round tip 40 px across, its
  /// gap 10%, over a black band (검증/메인PC 2026-12-31), against this law on
  /// their rows of pixels, of 255: 1.4 to 3.6 off at 물감량 · 색 늘이기 0·0,
  /// 50·0, 50·50, 50·100 and 0·100, 2.6 at 물감 농도 50 and 3.6 at 0. Laid
  /// OVER the canvas in place of moving it, the last two were 6.5 and 18.6.
  /// ↩️Till then a step read the cel as the stroke began, the brush was
  /// refilled with its colour dab by dab, and its numbers were fitted to
  /// scanned strokes (gouache card Q3 = c, Q8 = a, 2026-10-24): it stood 45
  /// to 70 off three of the six brushes. What the user asked for there holds
  /// by the new law too: a brush that crosses a colour comes back to its own
  /// — what it carries is what it laid itself, a little further on.
  ///
  /// A brush with no 絵の具量 is DRY (수채 섞기: 「필압 최대로 그려도 색이
  /// 안 나옴, 다른 칠해진 색을 섞을 뿐」): it lays nothing on bare canvas and
  /// carries what it picked up as thick as it was, thinning over bare
  /// canvas at the pickup's rate. 絵の具濃度 is the drawing colour's, and it
  /// carries none.
  /// ⚠️DRY IS THE BRUSH'S, NOT THE DAB'S — my reading, not the user's: a
  /// 絵の具量 its curve presses down to 0 is a loaded brush laying none of
  /// its own colour this dab, still laying what it carries at its 絵の具濃度;
  /// only a 絵の具量 set to 0 makes the 수채 섞기 that lays nothing on bare
  /// canvas.
  List<BrushDab> apply(List<BrushDab> dabs) {
    if (!isActive || dabs.isEmpty) {
      return dabs;
    }
    return [
      for (final dab in dabs) dab.copyWith(mix: _step(dab), mixes: true),
    ];
  }

  /// A brush with no 絵の具量 of its own ([apply]).
  bool get _isDry => !(shape.paintAmount > 0.0);

  /// [dab]'s step of the stroke ([apply]).
  BrushDabMix _step(BrushDab dab) {
    var paint = 0.0;
    var density = 0.0;
    if (!_isDry) {
      const amount = BrushPressureTarget.paintAmount;
      const thickness = BrushPressureTarget.paintDensity;
      paint = _paintAt(_ofDab(dab, amount, shape.paintAmount));
      density = _ofDab(dab, thickness, shape.paintDensity);
    }
    return BrushDabMix(
      step: _steps++,
      center: dab.center,
      radius: dab.size / 2.0,
      color: dab.color,
      paint: paint,
      pull: _pulled(dab, _pullAt(shape.colorStretch.clamp(0.0, 1.0))),
      density: density,
    );
  }

  /// [target]'s setting for [dab]: the brush's [base], through the curves
  /// the dab's inputs reach — size's and flow's own reading
  /// ([brushInputFactor]).
  double _ofDab(BrushDab dab, BrushPressureTarget target, double base) =>
      (base * brushInputFactor(dab, shape, target, random: random)).clamp(
        0.0,
        1.0,
      );
}

/// The share of the drawing colour in what a dab lays at the 물감량
/// [amount]: 0 at 0, 0.285 at a half, 1 at 1.
/// ⏳Its way between is a guess of ours till strokes at a quarter and at
/// three come from Clip Studio (asked of 검증/메인PC on the card).
double _paintAt(double amount) => alikePower(amount, 1.811);

/// How far a whole stamp moves what the brush carries toward the canvas
/// under it at the 색 늘이기 [stretch]: 0.584 at 0, 0.078 at a half, 0.041 at 1 —
/// a brush at the full stretch still picks up. ⏳As [_paintAt], its way
/// between.
double _pullAt(double stretch) =>
    0.041 + 0.543 * alikePower(1.0 - stretch, 3.876);

/// How far [dab] moves what the brush carries, where a whole stamp would
/// move it by [pull]: its share of that stamp ([stampShareOf]).
///
/// 🚨THE STRETCH DRAGS AS FAR AT EVERY SPACING — the flow's law, through the
/// flow's own numbers (유저 2026-10-01 「엔진이 쌓임을 환산 — 크기와 무관하게
/// (클튜처럼)」 · 「모든 브러시」; board `mixing-strength-follows-the-dab-spacing`).
/// A pickup compounds dab after dab exactly as a laid alpha piles, and it
/// was taken whole by every dab: a brush laid a pixel apart lifted its
/// stretch several times over the length one laid a tenth of its size apart
/// lifts it once, so one 색 늘이기 dragged a different distance at every
/// size and spacing.
double _pulled(BrushDab dab, double pull) {
  final share = stampShareOf(dab);
  return share >= 1.0 ? pull : evenedLaid(eveningTableFor(share), pull);
}
