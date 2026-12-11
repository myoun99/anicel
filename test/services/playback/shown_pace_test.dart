import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/playback/shown_pace.dart';

/// 🗣️I-208: the pace a run's pictures reach the screen at — the frames it
/// showed a second over the last second ([ShownPace]).
void main() {
  late Duration now;
  late ShownPace pace;
  setUp(() {
    now = Duration.zero;
    pace = ShownPace(now: () => now);
  });

  /// [count] frames shown [every] apart from [from], the clock at the last.
  void showFrames(int count, Duration every, {Duration? from}) {
    now = from ?? now;
    for (var i = 0; i < count; i += 1) {
      if (i > 0) {
        now += every;
      }
      pace.shown();
    }
  }

  const film24 = Duration(microseconds: 41667);

  test('🚨a film at 24 a second reads 24 wherever the second starts — the '
      'gaps over their span, not a count inside the window', () {
    for (final phase in [0, 7, 19, 33, 41]) {
      pace.clear();
      showFrames(60, film24, from: Duration(milliseconds: 1000 + phase));
      now += Duration(milliseconds: phase % 40);
      expect(
        pace.perSecond(),
        closeTo(24, 0.01),
        reason: 'phase $phase ms: a count of the frames inside one second is '
            '24 or 25 by where it starts',
      );
    }
  });

  test('nothing is read till two frames are told since the count started',
      () {
    expect(pace.perSecond(), isNull);
    pace.shown();
    now += const Duration(milliseconds: 100);
    expect(pace.perSecond(), isNull);
    pace.shown();
    expect(pace.perSecond(), closeTo(10, 1e-9));

    pace.clear();
    expect(pace.perSecond(), isNull, reason: 'a run put on a frame starts '
        'afresh');
  });

  test('only the last second is read: a run that slowed reads its new '
      'pace', () {
    showFrames(48, film24);
    now += const Duration(milliseconds: 83);
    showFrames(13, const Duration(milliseconds: 83));
    expect(pace.perSecond(), closeTo(1000 / 83, 0.5));
  });

  test('🚨a run that stands has its pace fall as it stands — once it has '
      'stood longer than any gap before it — to none', () {
    showFrames(30, film24);
    final steady = pace.perSecond()!;
    now += const Duration(milliseconds: 30);
    expect(pace.perSecond(), steady, reason: 'shorter than a gap: the next '
        'frame is not late yet');

    now += const Duration(milliseconds: 170);
    final standing = pace.perSecond()!;
    expect(standing, lessThan(steady));

    now += const Duration(seconds: 3);
    expect(pace.perSecond(), lessThan(standing));
    expect(pace.perSecond(), lessThan(0.5));
  });
  // 🗣️I-208-Q3 = 1 (유저 2026-12-10): 「목표는 프로젝트 값 그대로 · 따라가면
  // 같은 값」 — whether the run keeps its clock, told by its clock.
  test('a run keeps its clock till it falls behind it, and again a second '
      'after — not before two frames are told', () {
    showFrames(1, film24);
    expect(pace.keepsTime(), isFalse, reason: 'one frame told');
    showFrames(24, film24);
    expect(pace.keepsTime(), isTrue);

    pace.fellBehind();
    showFrames(12, film24);
    expect(pace.keepsTime(), isFalse, reason: 'behind within the second');
    showFrames(15, film24);
    expect(pace.keepsTime(), isTrue, reason: 'a second on');
  });

  test('🚨a 23.976 run keeps its clock as a 24 one does — no whole frame '
      'rounds it off its rate', () {
    showFrames(48, const Duration(microseconds: 41708));
    expect(pace.perSecond(), closeTo(23.976, 0.001));
    expect(pace.keepsTime(), isTrue);
  });

  test('a run that stands longer than any gap before it keeps no clock, '
      'and one started afresh forgets it fell behind', () {
    showFrames(24, film24);
    now += film24 * 3;
    expect(pace.keepsTime(), isFalse, reason: 'it stands');
    pace
      ..fellBehind()
      ..clear();
    showFrames(2, film24);
    expect(pace.keepsTime(), isTrue, reason: 'counted afresh');
  });
}
