import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';
import 'package:anicel/src/services/directional_blur_passes.dart';
import 'package:anicel/src/services/shaded_passes.dart';

import '../../helpers/a_chain_planned.dart';

/// 🗣️I-132-Q3 (유저 2026-10-27): AE's Radial Blur — every pixel the average
/// of the arc through it about its centre (Spin, Amount in degrees) or of
/// the ray through it from there (Zoom); 🗣️I-132-Q12 b: the centre is a
/// point of its own, at rest the paper's middle; 🗣️I-132-Q13 a: Draft
/// takes fewer samples.
///
/// What a chain asks of it: a step of its own that takes each pixel along
/// its own arc or ray, about its centre where the paper lies — how far its
/// passes do is a_line_takes_what_is_drawn_no_farther_test's. ↩️What a
/// dot becomes through it — on a circle about the centre, or on its ray —
/// was held here on the Flutter chain (`DirectionalBlurShader`) till it
/// went (the-flutter-fx-chain-is-a-second-chain): the engine's line blur
/// holds its taps (rust/src/kernels/effects/blur/line_tests.rs), and a row
/// spun and a row zoomed about a point laid as the walk painted them
/// (the_engine_lays_a_tree_as_the_walk_paints_it_test).
void main() {
  const paper = Rect.fromLTWH(0, 0, 128, 128);

  ResolvedLayerEffect radial({
    required double amount,
    bool zoom = false,
    bool draft = false,
    CanvasPoint? center,
  }) => ResolvedLayerEffect(
    kind: EffectKind.radialBlur,
    values: [amount, 0, if (zoom) 1 else 0, if (draft) 1 else 0],
    points: {'center': center},
  );

  group('the plan', () {
    test('no amount is no step, whichever way it turns', () {
      for (final zoom in [false, true]) {
        final plan = resolveCompositeEffectPlan([
          radial(amount: 0, zoom: zoom),
        ], paper: paper);
        expect(plan.isSingleDraw, isTrue);
        expect(plan.finalEffects, isEmpty);
      }
    });

    // ↩️It reached every way as far as the paper's farthest corner moves,
    // whatever was drawn and wherever (till 2026-12-23).
    test('it takes what is drawn along its own arc, or its own ray', () {
      Rect past(ResolvedLayerEffect effect, Rect drawn) =>
          resolveCompositeEffectPlan([effect], paper: paper).past(drawn);
      void lies(Rect at, Rect about) {
        for (final (side, want) in [
          (at.left, about.left),
          (at.top, about.top),
          (at.right, about.right),
          (at.bottom, about.bottom),
        ]) {
          expect(side, closeTo(want, 5), reason: '$at, not about $about');
        }
      }

      // Its passes about (64, 64); a box 40 to 50 out to the right.
      const drawn = Rect.fromLTRB(104, 60, 114, 68);
      final far = math.sqrt(50 * 50 + 4 * 4);
      final across = math.sqrt(0.5);
      lies(
        past(radial(amount: 90), drawn),
        Rect.fromLTRB(
          64 + (40 - 4) * across,
          64 - (50 + 4) * across,
          64 + far,
          64 + (50 + 4) * across,
        ),
      );
      // Half the ray, in and out.
      final (near, out) = (math.exp(-0.25), math.exp(0.25));
      lies(
        past(radial(amount: 50, zoom: true), drawn),
        Rect.fromLTRB(
          64 + 40 * near,
          64 - 4 * out,
          64 + 50 * out,
          64 + 4 * out,
        ),
      );
      // About the corner it lies in, it goes nowhere far.
      lies(
        past(
          radial(amount: 50, zoom: true, center: CanvasPoint(x: 109, y: 64)),
          drawn,
        ),
        drawn,
      );
    });

    // Past the paper it reads the edge's pixels again, off the arc they lie
    // on: as far every way as the arc of a corner goes, the paper's own.
    test('one that reads past the paper takes a change as far as its taps go '
        'on it, and no farther than it', () {
      final ResolvedLayerEffect(:kind, :values) = radial(amount: 20);
      final keeps = ResolvedLayerEffect(
        kind: kind,
        values: [
          for (final (i, spec) in kind.parameters.indexed)
            if (spec.id == blurEdgeSpec.id)
              1
            else if (i < values.length)
              values[i]
            else
              spec.defaultValue,
        ],
        points: const {'center': null},
      );
      final plan = resolveCompositeEffectPlan([keeps], paper: paper);
      // 10° either way of a corner 90.5 out: a chord of 15.8.
      final past = plan.past(const Rect.fromLTRB(0, 60, 4, 64));
      expect(past.left, 0);
      expect(past.right, inInclusiveRange(4 + 15.8, 4 + 18.5));
      expect(past.top, inInclusiveRange(60 - 18.5, 60 - 15.8));
      expect(past.bottom, inInclusiveRange(64 + 15.8, 64 + 18.5));
      expect(
        plan.past(const Rect.fromLTRB(-20, 60, 4, 64)),
        past.expandToInclude(const Rect.fromLTRB(-20, 60, 4, 64)),
        reason: 'and what was drawn past it, which a share of it leaves',
      );
    });

    test('Draft takes one pass; Best as many as a sample every pixel out at '
        'the far corner asks', () {
      List<LineBoxPass> passes({required bool draft}) => shadedPassesOf(
        radial(amount: 90, draft: draft),
        paper: paper,
      ).cast();
      final best = passes(draft: false);
      final draft = passes(draft: true);

      expect(draft, hasLength(1));
      expect(best.length, greaterThan(1));
      final arc = math.pi / 2 * math.sqrt(64 * 64 * 2);
      final samples = best.fold<int>(1, (product, pass) => product * pass.taps);
      expect(samples, greaterThanOrEqualTo(arc.ceil()));
      // And Zoom's: the ray of the pixel it draws out farthest — half the
      // ray past the far corner — from that corner to as far again out.
      final zoom = shadedPassesOf(
        radial(amount: 50, zoom: true),
        paper: paper,
      ).cast<LineBoxPass>();
      final ray = math.sqrt(64 * 64 * 2) * (math.exp(0.5) - 1);
      expect(
        zoom.fold<int>(1, (product, pass) => product * pass.taps),
        greaterThanOrEqualTo(ray.ceil()),
      );
      expect(draft.single.taps, lineBoxTapsAPass);
      expect(
        {for (final pass in [...best, ...draft]) (pass.centerX, pass.centerY)},
        {(64.0, 64.0)},
        reason: 'about the paper\'s middle, in the raster\'s pixels',
      );
    });

    test('its centre in the raster is where the paper lies there', () {
      final passes = shadedPassesOf(
        radial(amount: 30, center: CanvasPoint(x: 10, y: 20)),
        paper: const Rect.fromLTWH(8, 4, 128, 128),
      ).cast<LineBoxPass>();

      expect(passes.first.centerX, 8 + 10);
      expect(passes.first.centerY, 4 + 20);
    });
  });

  test('a line is still a line: a directional blur\'s passes neither turn '
      'nor grow', () {
    for (final pass in directionalBlurPasses(dx: 0, dy: 1, length: 500)) {
      expect((pass.turn, pass.grow, pass.centerX, pass.centerY), (0, 0, 0, 0));
    }
  });
}
