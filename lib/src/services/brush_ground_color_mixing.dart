import 'dart:math' as math;

import '../core/alike_maths.dart' show alikePower;
import '../models/brush_dab.dart';
import '../models/brush_pressure_curve.dart';
import '../models/brush_shape.dart';
import 'brush_dab_share.dart';
import 'brush_pressure_dynamics.dart';
import 'takes_back.dart';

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

  TakesBack mark() {
    final steps = _steps;
    return () => _steps = steps;
  }

  bool get isActive => shape.picksUpGround;

  /// Returns [dabs], each naming its step of the chain ([BrushDab.mix]).
  ///
  /// 🚨A STEP MIXES AS CLIP STUDIO DOES (card
  /// a-mixing-brush-mixes-as-clip-studio-does, 2027-01-01; 🗣️유저 「기본적으로
  /// 다 클튜대로」). The brush carries a colour and how thick it is. Each dab,
  /// where it lands after the dynamics:
  /// • moves the canvas toward the drawing colour and what it carries, by a
  ///   share 물감량 sets ([_paintAt]) — as much of what it carries as there
  ///   is —, as thick as 물감 농도, and as what it carries for the rest;
  /// • FOR THE DAB AFTER IT, reads the canvas as it stood there before that —
  ///   the cel as the stroke's dabs before this one have moved it —, evenly
  ///   over the brush: a colour, and how much of the brush ink covers;
  /// • moves the colour it carries toward that one, and its thickness toward
  ///   that cover, by a pull 색 늘이기 sets ([_pullAt]): the higher the
  ///   stretch, the further a picked-up colour is drawn out.
  /// 🚨So a dab lays what the one BEFORE it met: at gaps of 20 and 33% its
  /// strokes show each stamp's edge, and the first to touch the ink lays none
  /// of it. ↩️Read under the dab that lays it, those were twice as far off.
  /// But the stroke's first lays what it meets itself ([BrushDab.opens]): a
  /// tap on ink mixes it (single stamps, 검증/메인PC 2027-01-01 06:33).
  /// 🔬Clip Studio 5's 27 strokes of a hard white round tip over a black band
  /// (검증/메인PC 2026-12-31 and 2027-01-01) — 40 px across at gaps of 5, 10,
  /// 20 and 33%, 80 px at 10; 물감량 0 to 75, 색 늘이기 0 to 100, 물감 농도
  /// 0 to 100 —, against this law's one set of numbers on their rows of
  /// pixels, of 255: 2.6 off, 0.5 to 5.4. Laid OVER the canvas in place of
  /// moving it, the strokes of a thinner paint were as far as 18.6.
  /// ↩️Till then a step read the cel as the stroke began, the brush was
  /// refilled with its colour dab by dab, and its numbers were fitted to
  /// scanned strokes (gouache card Q3 = c, Q8 = a, 2026-10-24): it stood 45
  /// to 70 off three of the six brushes. What the user asked for there holds
  /// by the new law too: a brush that crosses a colour comes back to its own
  /// — what it carries is what it laid itself, a little further on.
  ///
  /// A brush with neither 絵の具量 nor 絵の具濃度 is DRY (수채 섞기: 「필압
  /// 최대로 그려도 색이 안 나옴, 다른 칠해진 색을 섞을 뿐」): it lays nothing
  /// on bare canvas and carries what it picked up as thick as it was, thinning
  /// over bare canvas at the pickup's rate.
  /// 🔬THE 絵の具濃度 ALONE SAYS HOW THICK BARE CANVAS IS LAID, whatever the
  /// 絵の具量 (Clip Studio, 검증/메인PC 2027-01-01): at 0 · 100 it lays its own
  /// colour whole there, at 50 · 0 nothing. ↩️Till then a 絵の具量 of 0 took
  /// the 絵の具濃度 for 0 too — a reading of ours.
  List<BrushDab> apply(List<BrushDab> dabs) {
    if (!isActive || dabs.isEmpty) {
      return dabs;
    }
    return [
      for (final dab in dabs)
        _stepped(dab.copyWith(opens: _steps == 0, mixes: true)),
    ];
  }

  BrushDab _stepped(BrushDab dab) => dab.copyWith(mix: _step(dab));

  /// [dab]'s step of the stroke ([apply]).
  BrushDabMix _step(BrushDab dab) {
    const amount = BrushPressureTarget.paintAmount;
    const thickness = BrushPressureTarget.paintDensity;
    final paint = _paintAt(_ofDab(dab, amount, shape.paintAmount));
    final density = _ofDab(dab, thickness, shape.paintDensity);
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
/// [amount]: 0 at 0, 0.056 at a quarter, 0.229 at a half, 0.534 at three
/// quarters, 1 at 1 — the amount squared, against 1.12 of what is left of it.
/// 🔬Each of the five from strokes of its own ([BrushGroundColorMixer.apply]).
double _paintAt(double amount) {
  final own = amount * amount;
  return own / (own + 1.12 * (1.0 - own));
}

/// How far a whole stamp moves what the brush carries toward the canvas
/// under it at the 색 늘이기 [stretch]: all the way at 0, and from there it
/// remembers as many stamps more as the stretch is longer — a tenth at a
/// half, 0.054 at 1: a brush at the full stretch still picks up.
double _pullAt(double stretch) => 1.0 / (1.0 + 17.5 * stretch);

/// How far [dab] moves what the brush carries, where a whole stamp would
/// move it by [pull]: its share of that stamp ([stampShareOf]), or as far
/// as all of those it stands for would ([wholeStampsOf]).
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
  final stamps = wholeStampsOf(dab);
  if (stamps > 1) {
    return 1.0 - alikePower(1.0 - pull, stamps);
  }
  final share = stampShareOf(dab);
  return share >= 1.0 ? pull : evenedLaid(eveningTableFor(share), pull);
}
