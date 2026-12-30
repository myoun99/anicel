import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_anti_alias.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_dab_tip_geometry.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';
import 'package:anicel/src/services/pen_tips_made_ahead.dart';
import 'package:anicel/src/services/round_tip_profile.dart';

/// 🚨A PEN'S SMALL CIRCLES ARE MADE AHEAD, ON A WORKER (card
/// push-every-hot-path-to-the-gpus-limit, 유저 「성능빠른게 제일중요」): its
/// square tables took 0.2–1 ms each on the UI's thread, as its first
/// pressure stroke met each size — 🔬Brush Pen's 17 in 8.8 ms (2026-12-17).
void main() {
  /// Every size a pen's dabs resolve to up to 5 px, laid as a stroke lays
  /// them: what each asks of the profiles.
  void aStrokeOfEverySmallSize(double hardness, BrushAntiAlias step) {
    for (var sixteenth = 1; sixteenth <= 80; sixteenth += 1) {
      brushDabTipGeometry(
        BrushTipStampCache.instance.resolveDab(
          BrushDab(
            center: CanvasPoint(x: 0, y: 0),
            color: 0xFF000000,
            size: sixteenth / 16,
            opacity: 1,
            flow: 1,
            hardness: hardness,
            pressure: 1,
            sequence: 0,
            antiAlias: step,
          ),
        ),
      );
    }
  }

  // Hardnesses on the stamp cache's 128ths that no other pin asks for, so
  // none of their tables is made before the pin makes it.
  const ahead = 77 / 128;
  const notAhead = 78 / 128;

  test('🚨made ahead, a stroke over every small size makes none here', () async {
    final asks = smallCircleAsksOf(hardness: ahead, step: BrushAntiAlias.low);
    expect(asks, hasLength(65), reason: '1 px to 5 by sixteenths');
    final away = RoundTipProfile.debugMadeAway;
    await RoundTipProfile.madeAhead(asks);
    expect(RoundTipProfile.debugMadeAway - away, 65);

    final here = RoundTipProfile.debugMadeHere;
    aStrokeOfEverySmallSize(ahead, BrushAntiAlias.low);
    expect(RoundTipProfile.debugMadeHere, here, reason: 'none made here');

    // ⛔CONTROL: not made ahead, the same stroke makes them all here.
    aStrokeOfEverySmallSize(notAhead, BrushAntiAlias.low);
    expect(RoundTipProfile.debugMadeHere - here, greaterThanOrEqualTo(65));
  });

  test('what a worker makes is what is made here, to the byte', () async {
    const hardness = 79 / 128;
    final asks = smallCircleAsksOf(
      hardness: hardness,
      step: BrushAntiAlias.high,
    );
    await RoundTipProfile.madeAhead(asks);
    for (final ask in asks) {
      final kept = RoundTipProfile.of(
        radius: ask.radius,
        hardness: ask.hardness,
        edge: ask.edge,
        antiAliasedCircle: ask.antiAliasedCircle,
      );
      final here = RoundTipProfile.debugMadeAfresh(ask);
      expect(kept.coverage, here.coverage, reason: '${ask.radius}');
      expect(kept.pile, here.pile, reason: '${ask.radius}');
      expect(
        (kept.scale, kept.reach, kept.inner, kept.rowLength),
        (here.scale, here.reach, here.inner, here.rowLength),
      );
    }
  });

  test('a big brush\'s many sizes leave the small circles be', () async {
    const hardness = 80 / 128;
    await RoundTipProfile.madeAhead(
      smallCircleAsksOf(hardness: hardness, step: BrushAntiAlias.medium),
    );
    // A pressure sweep of a 100 px brush: more radial tables than are held.
    for (var sixteenth = 81; sixteenth <= 1600; sixteenth += 1) {
      RoundTipProfile.of(
        radius: sixteenth / 32,
        hardness: hardness,
        edge: BrushAntiAlias.medium.edge,
        antiAliasedCircle: true,
      );
    }
    final here = RoundTipProfile.debugMadeHere;
    aStrokeOfEverySmallSize(hardness, BrushAntiAlias.medium);
    expect(RoundTipProfile.debugMadeHere, here);
  });

  test('asked again before they are made, none is made twice', () async {
    final asks = smallCircleAsksOf(
      hardness: 81 / 128,
      step: BrushAntiAlias.low,
    );
    final away = RoundTipProfile.debugMadeAway;
    await Future.wait([
      RoundTipProfile.madeAhead(asks),
      RoundTipProfile.madeAhead(asks),
    ]);
    expect(RoundTipProfile.debugMadeAway - away, asks.length);
  });

  test('a picture tip, an ellipse and an aliased circle have no square '
      'tables to make', () {
    final away = RoundTipProfile.debugMadeAway;
    penTipsMadeAhead(
      BrushShape(
        hardness: 82 / 128,
        tips: [
          BrushTipMask(
            id: 'p',
            size: 2,
            alpha: Uint8List.fromList(const [255, 255, 255, 255]),
          ),
        ],
      ),
    );
    penTipsMadeAhead(const BrushShape(hardness: 82 / 128, roundness: 0.5));
    expect(RoundTipProfile.debugMadeAway, away);
    expect(
      smallCircleAsksOf(hardness: 82 / 128, step: BrushAntiAlias.none),
      isEmpty,
    );
  });
}
