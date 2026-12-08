import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/pen_into_the_line.dart';

/// 🐞검증/서피스 2026-12-03 (card every-path-takes-every-point-the-os-saw):
/// the debug window's PENIN lines tell the times the newest stroke's
/// samples went into its line, so a device can say whether its line was
/// handed them bunched in time.
void main() {
  setUp(() => MeasurementMode.debugWindow.value = true);
  tearDown(() {
    MeasurementMode.debugWindow.value = false;
    PenIntoTheLine.forget();
  });

  Duration ms(int millis) => Duration(milliseconds: millis);
  CanvasPoint at(double x) => CanvasPoint(x: x, y: 0);

  test('a stroke tells its samples from its press: the first after it, the '
      'longest wait and the quickest step each at the sample it came to', () {
    PenIntoTheLine.pressed(ms(1000));
    PenIntoTheLine.took(at(0), at: ms(1020));
    PenIntoTheLine.took(at(4), at: ms(1040));
    PenIntoTheLine.took(at(8), at: ms(1140));
    PenIntoTheLine.took(at(20), at: ms(1142));
    PenIntoTheLine.took(at(24), at: ms(1162));

    expect(PenIntoTheLine.newest, (
      points: 5,
      firstMicros: 20000,
      gapMicros: 100000,
      gapNth: 3,
      fastPxPerMs: 6.0,
      fastNth: 4,
      late: 0,
      lateMostMicros: 0,
      back: 0,
    ));
  });

  test('a sample from before the pen time the line stood at is late, by how '
      'far; one no later than the sample before goes back', () {
    PenIntoTheLine.pressed(ms(0));
    PenIntoTheLine.took(at(0), at: ms(10), lineAt: ms(10));
    PenIntoTheLine.took(at(2), at: ms(20), lineAt: ms(50));
    PenIntoTheLine.took(at(4), at: ms(30), lineAt: ms(35));
    PenIntoTheLine.took(at(6), at: ms(30));
    PenIntoTheLine.took(at(8), at: ms(25));

    final said = PenIntoTheLine.newest!;
    expect(
      (said.late, said.lateMostMicros),
      (2, 30000),
      reason: 'behind 30 and 5 ms; a line standing at the sample\'s own '
          'time is not behind it',
    );
    expect(said.back, 2, reason: 'one at the time before, one before it');
    expect(said.fastPxPerMs, 0.2, reason: 'a step back in time is no pace');
  });

  test('the first sample can be late as well — and one ahead of the line '
      'is behind it by nothing', () {
    PenIntoTheLine.pressed(ms(0));
    PenIntoTheLine.took(at(0), at: ms(10), lineAt: ms(14));
    expect(
      (PenIntoTheLine.newest!.late, PenIntoTheLine.newest!.lateMostMicros),
      (1, 4000),
    );

    PenIntoTheLine.pressed(ms(100));
    PenIntoTheLine.took(at(0), at: ms(110), lineAt: ms(100));
    expect(
      (PenIntoTheLine.newest!.late, PenIntoTheLine.newest!.lateMostMicros),
      (0, 0),
    );
  });

  test('a new press starts the count again, and nothing is told before one '
      'or while the debug window is shut', () {
    PenIntoTheLine.took(at(0), at: ms(10));
    expect(PenIntoTheLine.newest, isNull, reason: 'no press yet');

    PenIntoTheLine.pressed(ms(0));
    PenIntoTheLine.took(at(0), at: ms(10));
    PenIntoTheLine.took(at(1), at: ms(20));
    PenIntoTheLine.pressed(ms(100));
    expect(PenIntoTheLine.newest, isNull, reason: 'pressed again');
    PenIntoTheLine.took(at(0), at: ms(103));
    expect(
      (PenIntoTheLine.newest!.points, PenIntoTheLine.newest!.firstMicros),
      (1, 3000),
    );

    MeasurementMode.debugWindow.value = false;
    PenIntoTheLine.took(at(9), at: ms(200));
    PenIntoTheLine.pressed(ms(300));
    expect(
      PenIntoTheLine.newest!.points,
      1,
      reason: 'shut: neither the sample nor the press told',
    );

    MeasurementMode.debugWindow.value = true;
    PenIntoTheLine.forget();
    PenIntoTheLine.took(at(0), at: ms(400));
    expect(PenIntoTheLine.newest, isNull, reason: 'forgotten: no press');
  });
}
