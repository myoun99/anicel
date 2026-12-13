import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';

import '../../helpers/a_pen_on_the_canvas.dart';

/// 🗣️CLIP STUDIO'S 0 KINKS THE LINE NO MORE THAN ITS 1 (유저 2026-12-14,
/// card a-stabilizer-at-zero-kinks-the-stroke: 「손떨림보정 끄거나, 켜고 값
/// 6일땐 괜찮은데 켜고 값0이면 이렇게 선이 튕기는 부분이 발생해. 왼쪽은
/// 마우스 오른족은 펜.」): a quick narrow loop, drawn into the canvas as a
/// mouse sends it — a thousand whole pixels a second, those of a frame
/// stamped as they are handed over, together — and as a pen does, 240 a
/// second. 🔬On the line that went along the pen's way at once at 0
/// (2026-10-31 → 12-14): the mouse's loop turned past 60° at 0 where it
/// did not at 1 or 6.
void main() {
  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });
  tearDown(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    debugStrokeDabsLaid = null;
  });

  for (final hand in _hands) {
    testWidgets('${hand.name}: the line at 0 turns sharply no more often '
        'than at 1 and 6', (tester) async {
      Future<int> turns(double stabilization) async {
        final line = await drawWithPen(
          tester,
          hand.points,
          stabilization: stabilization,
          times: hand.times,
        );
        return _sharpTurns(line.committed);
      }

      final atOne = await turns(1);
      final atSix = await turns(6);
      final atZero = await turns(0);
      expect(atZero, lessThanOrEqualTo(math.max(atOne, atSix)));
    });
  }
}

/// A loop 170 px long and 20 across, round in 0.3 s, as [hz] samples a
/// second — at whole pixels where [whole] — each stamped as a frame
/// handed it over where [bunched].
({String name, List<Offset> points, List<Duration> times}) _hand(
  String name, {
  required int hz,
  required bool whole,
  required bool bunched,
}) {
  const frame = 16667;
  final points = <Offset>[];
  final times = <Duration>[];
  var frameOfLast = -1;
  var inFrame = 0;
  for (var us = 0; us <= 300000; us += 1000000 ~/ hz) {
    final turned = 2 * math.pi * us / 300000;
    final along = 85 * math.cos(turned);
    final across = 10 * math.sin(turned);
    const tilt = 0.14;
    var x = 100 + along * math.cos(tilt) - across * math.sin(tilt);
    var y = 20 + along * math.sin(tilt) + across * math.cos(tilt);
    if (whole) {
      x = x.roundToDouble();
      y = y.roundToDouble();
    }
    points.add(Offset(x, y));
    final ofFrame = us ~/ frame + 1;
    inFrame = ofFrame == frameOfLast ? inFrame + 1 : 0;
    frameOfLast = ofFrame;
    times.add(
      Duration(microseconds: bunched ? ofFrame * frame + 50 * inFrame : us),
    );
  }
  return (name: name, points: points, times: times);
}

final _hands = [
  _hand('a mouse, a frame\'s points together', hz: 1000, whole: true,
      bunched: true),
  _hand('a mouse, each at its time', hz: 1000, whole: true, bunched: false),
  _hand('a pen, a frame\'s points together', hz: 240, whole: false,
      bunched: true),
];

/// How often the line turns past 60° between steps of a pixel or more.
int _sharpTurns(List<BrushDab> line) {
  final kept = <Offset>[];
  for (final dab in line) {
    final at = Offset(dab.center.x, dab.center.y);
    if (kept.isEmpty || (at - kept.last).distance >= 1) {
      kept.add(at);
    }
  }
  var turns = 0;
  for (var i = 2; i < kept.length; i += 1) {
    final before = kept[i - 1] - kept[i - 2];
    final after = kept[i] - kept[i - 1];
    final cos = (before.dx * after.dx + before.dy * after.dy) /
        (before.distance * after.distance);
    if (cos < 0.5) {
      turns += 1;
    }
  }
  return turns;
}
