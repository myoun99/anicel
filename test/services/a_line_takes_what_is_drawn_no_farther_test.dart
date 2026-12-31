import 'dart:math' as math;
import 'dart:ui';

import 'package:anicel/src/services/directional_blur_passes.dart';
import 'package:anicel/src/services/shaded_passes.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨WHERE A BLUR ALONG A WAY TAKES WHAT IS DRAWN ([LineBoxPass.past]):
/// asked of its taps themselves, laid here as the engine lays them
/// (line.wgsl's head) — every pixel one of them reads what is drawn from
/// lies in the rect it says, and that is no larger than they need.
void main() {
  // The rects drawn on: about the centres below, off them, a pixel, a line.
  const drawns = [
    Rect.fromLTRB(30, 34, 52, 46),
    Rect.fromLTRB(70, 12, 84, 20),
    Rect.fromLTRB(4, 60, 5, 61),
    Rect.fromLTRB(8, 40, 88, 41),
  ];
  const grid = Rect.fromLTRB(-160, -160, 260, 260);

  /// Whether a tap at [at] weighs a pixel from [from] up to [to] along an
  /// axis, of the two about it.
  bool weighs(double at, double from, double to) =>
      at > from - 0.5 + 1e-9 && at < to + 0.5 - 1e-9;

  /// The pixels of [grid] whose taps of [pass] read a pixel of [drawn], by
  /// the box they lie in — each tap where [folded] has it.
  Rect readsOf(
    LineBoxPass pass,
    Rect drawn, {
    Rect grid = grid,
    Offset Function(Offset at)? folded,
  }) {
    final [a, b, c, d] = pass.eachMap;
    var (left, top, right, bottom) = (1e9, 1e9, -1e9, -1e9);
    for (var y = grid.top; y < grid.bottom; y += 1) {
      for (var x = grid.left; x < grid.right; x += 1) {
        var [ta, tb, tc, td] = pass.firstMap;
        final (dx, dy) = (x + 0.5 - pass.centerX, y + 0.5 - pass.centerY);
        for (var tap = 0; tap < pass.taps; tap += 1) {
          final along = tap - (pass.taps - 1) / 2;
          final lands = Offset(
            pass.centerX + ta * dx + tc * dy + pass.stepX * along,
            pass.centerY + tb * dx + td * dy + pass.stepY * along,
          );
          final at = folded?.call(lands) ?? lands;
          if (weighs(at.dx, drawn.left, drawn.right) &&
              weighs(at.dy, drawn.top, drawn.bottom)) {
            left = math.min(left, x);
            top = math.min(top, y);
            right = math.max(right, x + 1);
            bottom = math.max(bottom, y + 1);
            break;
          }
          (ta, tb, tc, td) = (
            a * ta + c * tb,
            b * ta + d * tb,
            a * tc + c * td,
            b * tc + d * td,
          );
        }
      }
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  LineBoxPass turning(double degrees, {int taps = 13, double x = 40}) =>
      LineBoxPass(
        turn: degrees * math.pi / 180 / (taps - 1),
        centerX: x,
        centerY: 42.5,
        taps: taps,
      );
  LineBoxPass growing(double across, {int taps = 13, double x = 40}) =>
      LineBoxPass(
        grow: across / (taps - 1),
        centerX: x,
        centerY: 42.5,
        taps: taps,
      );

  for (final (said, pass) in [
    ('a line across', const LineBoxPass(stepX: 1.5, taps: 9)),
    ('a line up', const LineBoxPass(stepY: -2, taps: 4)),
    ('a line aslant', const LineBoxPass(stepX: -1.3, stepY: 0.7, taps: 20)),
    ('a tap alone', const LineBoxPass(stepX: 5, taps: 1)),
    ('a small turn', turning(6)),
    ('a quarter each way', turning(90, taps: 32)),
    ('most of the way round', turning(300, taps: 32)),
    ('nearly all the way round, twice', turning(700, taps: 32)),
    ('a turn the other way', turning(-70, taps: 32)),
    ('a turn about a point past it', turning(40, x: -20, taps: 32)),
    ('a way out and in', growing(0.4)),
    ('a long way out', growing(1.2, taps: 32)),
    ('out from a point past it', growing(0.5, x: -20)),
  ]) {
    test('$said: every pixel that reads what is drawn, and few more', () {
      for (final drawn in drawns) {
        final said = pass.past(drawn);
        final reads = readsOf(pass, drawn);
        expect(
          said.expandToInclude(reads),
          said,
          reason: '$drawn is read from $reads',
        );
        // A tap falls between pixels and a turn by steps: the farthest a
        // pixel could lie is not where one does. A box one pixel across at
        // the far end of a wide step can miss it by more.
        if (drawn.width > 8 && drawn.height > 7) {
          for (final (side, read) in [
            (said.left, reads.left),
            (said.top, reads.top),
            (said.right, reads.right),
            (said.bottom, reads.bottom),
          ]) {
            expect(side, closeTo(read, 3), reason: '$said, not $reads');
          }
        }
        expect(
          grid.deflate(1).expandToInclude(reads),
          grid.deflate(1),
          reason: '⛔premise: the grid holds all that reads it',
        );
      }
    });
  }

  // The paper's edge read again past it: its last pixel, or its pixels back
  // from it.
  const paper = Rect.fromLTRB(0, 0, 96, 72);
  double held(double at, double end) => at.clamp(0.5, end - 0.5);
  double back(double at, double end) {
    final round = at % (2 * end);
    return round < end ? round : 2 * end - round;
  }

  for (final (said, pass) in [
    ('a small turn', turning(12)),
    ('nearly all the way round, twice', turning(700, taps: 32)),
    ('a turn about a point past it', turning(40, x: -20, taps: 32)),
    ('a way out and in', growing(0.4)),
    ('out from a point past it', growing(0.5, x: -20)),
  ]) {
    test('$said, the paper\'s edge read again past it: every pixel of the '
        'paper that reads what is drawn', () {
      for (final drawn in [
        ...drawns,
        const Rect.fromLTRB(0, 0, 3, 3),
        const Rect.fromLTRB(92, 30, 96, 40),
      ]) {
        for (final fold in [held, back]) {
          final reads = readsOf(
            pass,
            drawn,
            grid: paper,
            folded: (at) =>
                Offset(fold(at.dx, paper.right), fold(at.dy, paper.bottom)),
          );
          final said = pass.past(drawn, paper: paper);
          expect(said.expandToInclude(reads), said, reason: '$drawn: $reads');
        }
      }
    });
  }

  test('and a small turn takes it a small way: the chord of the corner '
      'farthest from its centre, and a pixel', () {
    final pass = turning(12);
    const drawn = Rect.fromLTRB(10, 10, 12, 12);
    // From (40, 42.5) to (96, 0), turned 6°.
    final far = math.sqrt(56 * 56 + 42.5 * 42.5);
    final chord = 2 * far * math.sin(3 * math.pi / 180);
    final past = pass.past(drawn, paper: paper);
    expect(10 - past.left, closeTo(chord + 1, 1e-6));
    expect(past.bottom - 12, closeTo(chord + 1, 1e-6));
  });

  test('the passes of a blur one after another: a box is half its length '
      'and a pixel a pass past, the way it goes alone', () {
    const drawn = Rect.fromLTRB(10, 20, 30, 40);
    Rect past(List<LineBoxPass> passes) =>
        passes.fold(drawn, (at, pass) => pass.past(at));
    // 7 taps a pass, 40/49 apart: 24 of them either way.
    final across = past(directionalBlurPasses(dx: 1, dy: 0, length: 40));
    expect(across.left, closeTo(10 - 24 * 40 / 49 - 2, 1e-9));
    expect(across.right, closeTo(30 + 24 * 40 / 49 + 2, 1e-9));
    expect((across.top, across.bottom), (18, 42));
  });

  test('a camera lens blur\'s iris: its radius every way, soft or parted', () {
    const pass = IrisGatherPass(
      radius: 12.5,
      iris: (
        sides: 5,
        roundness: 0,
        aspect: 1,
        rotation: 0,
        fringe: 0,
        softness: 1,
        colours: (0.7, 0.85, 1),
      ),
      paper: null,
      light: null,
    );
    expect(
      pass.past(const Rect.fromLTRB(10, 20, 30, 40)),
      const Rect.fromLTRB(-2.5, 7.5, 42.5, 52.5),
    );
  });
}
