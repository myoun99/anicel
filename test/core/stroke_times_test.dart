import 'package:anicel/src/core/stroke_times.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🔬HOW LATE A HAND'S OWN STROKES ARE SEEN ([StrokeTimes]; card a-real-pens-
/// line-trails-more-than-a-mouses, 유저 2026-12-26): each picture's five
/// times, from the driver's stamp to the screen's beat.
void main() {
  // A screen of 59 Hz beside the compositor's 144.
  const beats = (
    screen: 0,
    screenEvery: 16949.0,
    composed: 0,
    composedEvery: 6944.0,
  );
  var now = 0;

  setUp(() {
    StrokeTimes.debugMicros = () => now;
    StrokeTimes.watch(() => beats);
  });
  tearDown(() {
    StrokeTimes.debugMicros = null;
    StrokeTimes.debugForget();
  });

  /// A stroke of [by]'s, its press laying nothing.
  void press([String by = 'stylus', double size = 5]) =>
      StrokeTimes.pressed(by: by, size: size, at: Duration.zero);

  /// The stroke takes a point stamped at [stamp], [late] after it, and dabs
  /// are laid by it.
  void point(int stamp, {int late = 2000, bool byReport = false}) {
    now = stamp + late;
    StrokeTimes.sampled(Duration(microseconds: stamp), byReport: byReport);
    StrokeTimes.queued();
  }

  /// A step goes out at [begun], is in a frame beneath the window and up at
  /// [up] — never where null.
  void step(int begun, {int? up}) {
    now = begun;
    StrokeTimes.stepped();
    if (up != null) {
      StrokeTimes.goesUp()!(up);
    }
  }

  /// What is told of the strokes alone, their times of day cut off.
  List<String> strokes() => [
    for (final line in StrokeTimes.told())
      if (RegExp(r'^\d\d:\d\d:\d\d ').hasMatch(line)) line.substring(9),
  ];

  test('🎯a picture is told by its driver\'s stamp, when it was heard, when '
      'its step began, when it was up, and the beat it was seen at', () {
    press();
    point(100000);
    // The compositor begins at 111104 and has it at 114104; the screen's
    // next beat is at 118643.
    step(103000, up: 107000);
    expect(strokes(), [
      'stylus, 5.0 px, 1 steps (0 unseen, 0 not beneath): 1 pictures, stood '
          '0 beats: 2.0/3 → 1.0/2 → 4.0/5 → 11.6/12 = 18.6/19',
    ]);
  });

  test('the newest of a step\'s points is its own, and one that laid nothing '
      'is none of it', () {
    press();
    point(90000);
    point(100000);
    now = 102500;
    StrokeTimes.sampled(const Duration(microseconds: 101000));
    step(103000, up: 107000);
    expect(strokes().single, endsWith('= 18.6/19'));
  });

  test('🚨of the steps up before one beat the last is the one seen', () {
    press();
    point(98000);
    step(101000, up: 102000);
    point(100000);
    step(103000, up: 107000);
    expect(strokes(), [
      'stylus, 5.0 px, 2 steps (1 unseen, 0 not beneath): 1 pictures, stood '
          '0 beats: 2.0/3 → 1.0/2 → 4.0/5 → 11.6/12 = 18.6/19',
    ]);
  });

  test('🚨a line that stood though its pen went on is told by the beats it '
      'stood; one whose pen rested stood none', () {
    String after(int stamp, int up) {
      press();
      point(100000);
      step(103000, up: 107000);
      point(stamp);
      step(198000, up: up);
      return strokes().single;
    }

    // Seen at 118643 and then at 220337, five beats between them; the point
    // of 120000 was due at 138643, past the first of the five.
    expect(after(120000, 200000), contains('2 pictures, stood 4 beats'));
    expect(after(195000, 200000), contains('2 pictures, stood 0 beats'));
  });

  test('the points of a step nobody saw count for how long the line '
      'stood', () {
    press();
    point(100000);
    step(103000, up: 107000);
    point(120000);
    step(197000, up: 198000);
    point(196000);
    step(198500, up: 200000);
    expect(strokes().single, contains('1 unseen'));
    press();
    point(100000);
    step(103000, up: 107000);
    point(120000);
    step(197000, up: 198000);
    point(196000);
    step(198500, up: 200000);
    expect(strokes().single, contains('stood 4 beats'));
  });

  test('a step of a resting pen\'s line, laid by no point, is told of by '
      'none', () {
    press();
    point(100000);
    step(103000, up: 107000);
    now = 130000;
    StrokeTimes.queued();
    StrokeTimes.stepped();
    expect(StrokeTimes.goesUp(), isNull);
    expect(strokes().single, contains('1 steps'));
  });

  group('a step whose frame waits for what runs apart', () {
    test('🚨is in no frame till that has gone in, and in the first then', () {
      press();
      point(100000);
      step(103000);
      StrokeTimes.waits();
      expect(StrokeTimes.goesUp(), isNull, reason: 'a frame of the cursor\'s');
      final run = StrokeTimes.runApart()!;
      expect(StrokeTimes.goesUp(), isNull, reason: 'on its way');
      run.wentIn();
      StrokeTimes.goesUp()!(107000);
      expect(StrokeTimes.goesUp(), isNull);
      expect(strokes(), [
        'stylus, 5.0 px, 1 steps (0 unseen, 0 not beneath): 1 pictures, '
            'stood 0 beats: 2.0/3 → 1.0/2 → 4.0/5 → 11.6/12 = 18.6/19',
      ]);
    });

    test('goes in with those that come while it waits, told as the '
        'newest', () {
      press();
      point(90000);
      step(93000);
      StrokeTimes.waits();
      point(100000);
      step(103000);
      StrokeTimes.waits();
      StrokeTimes.runApart()!.wentIn();
      StrokeTimes.goesUp()!(107000);
      expect(strokes(), [
        'stylus, 5.0 px, 2 steps (1 unseen, 0 not beneath): 1 pictures, '
            'stood 0 beats: 2.0/3 → 1.0/2 → 4.0/5 → 11.6/12 = 18.6/19',
      ]);
    });

    test('waits again where it did not go in, with what came '
        'meanwhile', () {
      press();
      point(100000);
      step(103000);
      StrokeTimes.waits();
      StrokeTimes.runApart()!
        ..oweAgain()
        ..wentIn();
      expect(StrokeTimes.goesUp(), isNull);
      final again = StrokeTimes.runApart()!;
      point(120000);
      step(123000);
      StrokeTimes.waits();
      again.oweAgain();
      StrokeTimes.runApart()!.wentIn();
      StrokeTimes.goesUp()!(127000);
      expect(StrokeTimes.runApart(), isNull);
      expect(
        strokes().single,
        startsWith('stylus, 5.0 px, 2 steps (1 unseen, 0 not beneath): '
            '1 pictures, stood 0 beats: 2.0/3 → 1.0/2 → 4.0/5 → '),
      );
    });

    test('a step gone out meanwhile is not taken for it', () {
      press();
      point(100000);
      step(103000);
      StrokeTimes.waits();
      final run = StrokeTimes.runApart()!;
      point(120000);
      step(123000);
      run.wentIn();
      StrokeTimes.goesUp()!(107000);
      StrokeTimes.waits();
      expect(StrokeTimes.goesUp(), isNull);
      StrokeTimes.runApart()!.wentIn();
      StrokeTimes.goesUp()!(127000);
      expect(
        strokes().single,
        startsWith('stylus, 5.0 px, 2 steps (0 unseen, 0 not beneath): '
            '2 pictures, stood 0 beats: 2.0/3 → 1.0/2 → 4.0/5 → '),
      );
    });

    test('is counted as in no frame beneath the window where none took it '
        'up before the next went in', () {
      press();
      for (final stamp in [100000, 120000]) {
        point(stamp);
        step(stamp + 3000);
        StrokeTimes.waits();
        StrokeTimes.runApart()!.wentIn();
      }
      expect(strokes().single, contains('2 steps (0 unseen, 1 not beneath)'));
    });
  });

  test('a step in no frame beneath the window is counted, and timed by '
      'none', () {
    press();
    point(80000);
    step(83000);
    point(100000);
    step(103000, up: 107000);
    expect(
      strokes().single,
      startsWith(
        'stylus, 5.0 px, 2 steps (0 unseen, 1 not beneath): 1 pictures',
      ),
    );
  });

  test('🚨nothing is counted till it is watched, and a screen that says no '
      'beats has seen no picture', () {
    StrokeTimes.debugForget();
    press();
    point(100000);
    now = 103000;
    StrokeTimes.stepped();
    expect(StrokeTimes.goesUp(), isNull);
    expect(StrokeTimes.told(), isEmpty);

    StrokeTimes.watch(() => null);
    press();
    point(100000);
    step(103000, up: 107000);
    expect(strokes().single, endsWith('no picture of its own was seen'));
  });

  test('the strokes are told once, the run by what drew them, over all of '
      'them', () {
    List<String> run() => [
      for (final line in StrokeTimes.told())
        if (line.startsWith('the run by ')) line,
    ];
    void stroke(String by) {
      press(by, 100);
      point(100000);
      step(103000, up: 107000);
    }

    stroke('stylus');
    expect(run().single, startsWith('the run by stylus: 1 pictures, '));
    expect(StrokeTimes.told(), isEmpty);
    stroke('stylus');
    stroke('mouse');
    final said = run();
    expect(said, hasLength(2));
    expect(said.first, startsWith('the run by stylus: 2 pictures, '));
    expect(said.first, endsWith('= 18.6/19'));
    expect(said.last, startsWith('the run by mouse: 1 pictures, '));

    for (var n = 0; n < StrokeTimes.strokesTold + 2; n += 1) {
      stroke('stylus');
    }
    final told = StrokeTimes.told();
    expect(told, contains('2 strokes before these'));
    expect(told[1], startsWith('the run by stylus: 34 pictures, '));
    expect(told, hasLength(4 + StrokeTimes.strokesTold));
  });

  // ↩️The switch named it: forty strokes of 유저's were told as their tablet's
  // reports' of which not one was (2026-12-26).
  test('🚨a stroke is its tablet\'s own reports\' by the points it took, and '
      'apart from the driver\'s', () {
    void stroke({required bool pressed, required List<bool> then}) {
      StrokeTimes.pressed(
        by: 'stylus',
        size: 5,
        at: Duration.zero,
        byReport: pressed,
      );
      for (final byReport in then) {
        point(100000, byReport: byReport);
      }
      step(103000, up: 107000);
    }

    stroke(pressed: true, then: [true, true]);
    stroke(pressed: true, then: [true, false]);
    stroke(pressed: false, then: [false, true, false]);
    stroke(pressed: false, then: [false, false]);
    final told = StrokeTimes.told();
    expect(
      [
        for (final line in told)
          if (line.startsWith('the run by ')) line.split(':').first,
      ],
      [
        'the run by stylus by its reports',
        'the run by stylus by its reports in part',
        'the run by stylus',
      ],
    );
    expect(
      [for (final line in told.skip(4)) line.substring(9).split(' px').first],
      [
        'stylus by its reports, 5.0',
        'stylus by its reports in part (2 of 3), 5.0',
        'stylus by its reports in part (1 of 4), 5.0',
        'stylus, 5.0',
      ],
    );
    expect(told[2], contains(': 2 pictures, '), reason: 'summed by the name');
  });

  test('the beats are asked again once they are old', () {
    var asked = 0;
    StrokeTimes.watch(() {
      asked += 1;
      return beats;
    });
    press();
    point(100000);
    step(103000, up: 107000);
    point(120000);
    step(123000, up: 127000);
    expect(asked, 1);
    point(700000);
    step(703000, up: 707000);
    expect(asked, 2);
  });
}
