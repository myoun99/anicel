import 'package:anicel/src/core/alike_maths.dart';
import 'package:anicel/src/core/expression.dart';
import 'package:flutter_test/flutter_test.dart';

/// A row whose own keys go straight from one to the next.
class _Row implements ExpressionScene {
  _Row(
    this.keys, {
    this.frame = 0,
    this.seed = 1,
    this.others = const {},
  });

  final Map<int, double> keys;
  final Map<String, double> others;

  @override
  double frame;
  @override
  double get framesPerSecond => 24;
  @override
  final int seed;

  @override
  List<int> get keyFrames => keys.keys.toList()..sort();

  @override
  double? followed(String row) => others[row];

  @override
  double valueAt(double frame) {
    final at = keyFrames;
    if (at.isEmpty) {
      return 0;
    }
    if (frame <= at.first) {
      return keys[at.first]!;
    }
    for (var index = 1; index < at.length; index += 1) {
      final (from, to) = (at[index - 1], at[index]);
      if (frame <= to) {
        final on = (frame - from) / (to - from);
        return keys[from]! + (keys[to]! - keys[from]!) * on;
      }
    }
    return keys[at.last]!;
  }
}

void main() {
  /// What [text] comes to at [frame] of a row with [keys].
  double? at(String text, double frame, [Map<int, double> keys = const {}]) =>
      Expression.read(text).on(_Row(keys, frame: frame));
  double? says(String text) => at(text, 0);
  ExpressionFault faultOf(String text) => Expression.tryRead(text).fault!;

  group('a sum', () {
    test('binds as it is written anywhere', () {
      for (final (text, value) in [
        ('1 + 2 * 3', 7.0),
        ('(1 + 2) * 3', 9.0),
        ('8 - 3 - 2', 3.0),
        ('8 / 4 / 2', 1.0),
        ('-2 * -3', 6.0),
        ('2 - -3', 5.0),
        ('7 % 4', 3.0),
        ('-7 % 4', -3.0),
        ('.5 + 1.', 1.5),
        ('1e2 + 2.5E-1', 100.25),
        ('1 < 2 ? 10 : 20', 10.0),
        ('1 > 2 ? 10 : 2 > 1 ? 30 : 40', 30.0),
        ('1 + 1 == 2 && 3 >= 3', 1.0),
        ('0 || 5', 5.0),
        ('!(2 != 2) + 1', 2.0),
        ('true ? 1 : 0', 1.0),
      ]) {
        expect(says(text), value, reason: text);
      }
    });

    test('that is no number says none', () {
      for (final text in ['1 / 0', '0 / 0', '5 % 0', 'floor(1 / 0)']) {
        expect(says(text), isNull, reason: text);
      }
    });

    test('is written on lines, with names, and comments between', () {
      expect(says('a = 2;\nb = a * 3; // six\n/* and */ a + b'), 8.0);
      expect(says('var a = 2\nlet b = 3\na * b;;'), 6.0);
      expect(says('a = 1; a = a + 1; a'), 2.0);
      expect(says('1\n- 3'), -2.0, reason: 'a sign goes on from above');
      expect(says('빠르기 = 4; 빠르기 * 2'), 8.0);
    });

    test('reads the row, the time and the frame', () {
      final keys = {0: 0.0, 24: 48.0};
      expect(at('value', 12, keys), 24.0);
      expect(at('value + 1', 12.5, keys), 26.0);
      expect(at('time', 36), 1.5);
      expect(at('frame / 2', 7), 3.5);
      expect(at('valueAtTime(0.25)', 20, keys), 12.0);
      expect(at('valueAtTime(time - 0.5)', 24, keys), 24.0);
    });
  });

  group('a function', () {
    test('does what its word says', () {
      for (final (text, value) in [
        ('min(3, 2) + max(3, 2)', 5.0),
        ('clamp(12, 0, 10) + clamp(-3, 0, 10)', 10.0),
        ('abs(-4)', 4.0),
        ('floor(-1.5)', -2.0),
        ('round(2.5)', 3.0),
        ('round(-2.5)', -2.0),
        ('linear(5, 0, 10, 100, 200)', 150.0),
        ('linear(-5, 0, 10, 100, 200)', 100.0),
        ('linear(0.25, 100, 200)', 125.0),
        ('linear(3, 3, 3, 1, 2)', 2.0),
        ('ease(0.5, 0, 1, 0, 8)', 4.0),
        ('ease(0.25, 0, 1, 0, 64)', 10.0),
      ]) {
        expect(says(text), value, reason: text);
      }
    });

    test('of a turn is in radians, and the same on every device', () {
      expect(says('sin(1.2)'), alikeSin(1.2));
      expect(says('Math.cos(Math.PI / 3)'), alikeCos(3.141592653589793 / 3));
    });

    test('follows another row, and says which', () {
      final expression = Expression.read(
        'follow("shadow 1") * 2 + follow(\'b\')',
      );
      expect(expression.follows, {'shadow 1', 'b'});
      expect(
        expression.on(_Row(const {}, others: {'shadow 1': 5, 'b': 1})),
        11.0,
      );
      expect(expression.on(_Row(const {})), isNull, reason: 'none there');
      expect(Expression.read('value').follows, isEmpty);
      expect(
        Expression.read('follow("a", -25)').on(
          _Row(const {}, others: {'a': 180}),
        ),
        155.0,
      );
    });
  });

  group('a loop', () {
    // 10 → 20 over four frames, then down to 14 over two.
    final keys = {2: 10.0, 6: 20.0, 8: 14.0};
    double? out(String how, double frame) => at('loopOut($how)', frame, keys);
    double? into(String how, double frame) => at('loopIn($how)', frame, keys);
    double own(double frame) => _Row(keys).valueAt(frame);

    test('is the row itself where it does not loop', () {
      for (final frame in [0.0, 2.0, 5.0, 8.0]) {
        expect(out('"cycle"', frame), own(frame));
      }
      for (final frame in [2.0, 5.0, 8.0, 30.0]) {
        expect(into('"cycle"', frame), own(frame));
      }
      expect(at('loopOut()', 50, {3: 7}), 7.0, reason: 'one key');
      expect(at('loopOut()', 50), 0.0, reason: 'none');
    });

    test('goes round again', () {
      for (final past in [0.5, 1.0, 5.0]) {
        expect(out('', 8 + past), own(2 + past));
        expect(out('"cycle"', 8 + 6 * 4 + past), own(2 + past));
        expect(into('', 2 - past), own(8 - past));
        expect(into('"cycle"', 2 - 18 - past), own(8 - past));
      }
      expect(out('', 14), own(2), reason: 'a round later is its beginning');
    });

    test('goes back the way it came', () {
      expect(out('"pingpong"', 9), own(7));
      expect(out('"pingpong"', 14), own(2));
      expect(out('"pingpong"', 15), own(3));
      expect(out('"pingpong"', 21), own(7));
      expect(into('"pingpong"', 1), own(3));
      expect(into('"pingpong"', -5), own(7));
    });

    test('goes on from where it had come to', () {
      expect(out('"offset"', 9), own(3) + 4);
      expect(out('"offset"', 15), own(3) + 8);
      expect(into('"offset"', 1), own(7) - 4);
      expect(into('"offset"', -5), own(7) - 8);
    });

    test('goes on as fast as it was', () {
      expect(out('"continue"', 10), closeTo(14 - 3 * 2, 1e-9));
      expect(into('"continue"', 0), closeTo(10 - 2.5 * 2, 1e-9));
    });

    test('takes no more of the keys than it is told', () {
      expect(out('"cycle", 1', 9), own(7));
      expect(out('"cycle", 1', 11), own(7));
      expect(into('"cycle", 1', 1), own(5));
      for (final keys in ['0', '2', '9', '1 / 0']) {
        expect(out('"cycle", $keys', 9), own(3), reason: keys);
      }
    });
  });

  group('what is thrown', () {
    double? wiggled(
      double frame, {
      String text = 'wiggle(8, 24)',
      int seed = 1,
    }) => Expression.read(text).on(
          _Row(const {0: 100}, frame: frame, seed: seed),
        );
    final all = [for (var frame = 0; frame < 960; frame += 1) frame / 2];

    test('stays within its strength of the value, and comes near it', () {
      final off = [for (final frame in all) wiggled(frame)! - 100];
      expect(off.every((each) => each.abs() <= 24), isTrue);
      expect(off.reduce((a, b) => a > b ? a : b), greaterThan(18));
      expect(off.reduce((a, b) => a < b ? a : b), lessThan(-18));
      final mean = off.reduce((a, b) => a + b) / off.length;
      expect(mean.abs(), lessThan(4));
    });

    test('is the same whenever it is asked, another for another row', () {
      expect(wiggled(77), wiggled(77));
      expect(wiggled(77), isNot(wiggled(77, seed: 2)));
      expect(
        wiggled(77, text: 'wiggle(8, 24) - wiggle(8, 24)'),
        isNot(0),
        reason: 'each call throws its own',
      );
    });

    test('goes over with no jump, as fast as it is told', () {
      // A step of a wiggle of 1 a second takes the 24 frames of it.
      double turns(String text) {
        var turned = 0;
        var before = 0.0;
        for (final frame in all.skip(1)) {
          final went =
              wiggled(frame, text: text)! - wiggled(frame - .5, text: text)!;
          if (went * before < 0) {
            turned += 1;
          }
          if (went != 0) {
            before = went;
          }
        }
        return turned.toDouble();
      }

      expect(turns('wiggle(4, 24)'), greaterThan(3 * turns('wiggle(1, 24)')));
      for (final frame in all) {
        final near = wiggled(frame + 1 / 256)!;
        expect((near - wiggled(frame)!).abs(), lessThan(0.2));
      }
      // Each eighth of a frame over ten seconds: no jump on the way.
      for (var frame = 0.0; frame < 240; frame += 1 / 8) {
        final next = wiggled(frame + 1 / 8)!;
        expect((next - wiggled(frame)!).abs(), lessThan(4));
      }
      const still = 'wiggle(0, 24)';
      expect(wiggled(3, text: still), wiggled(90, text: still));
    });

    test('goes with faster and fainter ones, at the time it is told', () {
      final one = wiggled(50)! - 100;
      expect(wiggled(50, text: 'wiggle(8, 24, 1)')! - 100, one);
      expect(wiggled(50, text: 'wiggle(8, 24, 3)')! - 100, isNot(one));
      expect(wiggled(50, text: 'wiggle(8, 24, 3, 0)')! - 100, one);
      expect(
        wiggled(0, text: 'wiggle(8, 24, 1, 0.5, 50 / 24)')! - 100,
        closeTo(one, 1e-9),
      );
    });

    test('at random is another each frame, and stays through it', () {
      double said(String text, double frame) => at(text, frame)!;
      final seen = {for (var n = 0.0; n < 50; n += 1) said('random()', n)};
      expect(seen, hasLength(50));
      expect(seen.every((each) => each >= 0 && each <= 1), isTrue);
      expect(said('random()', 3.5), said('random()', 3));
      for (var n = 0.0; n < 50; n += 1) {
        expect(said('random(10)', n), said('random()', n) * 10);
        expect(said('random(5, 7)', n), inInclusiveRange(5, 7));
      }
    });

    test('too fast to have a step says none, and throws nothing', () {
      expect(says('wiggle(1e308 * 10, 1)'), isNull);
      expect(at('wiggle(1e308, 1, 5)', 240), isNull);
    });
  });

  group('its numbers', () {
    List<String> numbersOf(String text) => [
      for (final number in Expression.read(text).numbers)
        '${number.name ?? '${number.place!.word.name}.'
                '${number.place!.place.name}'}=${number.value}',
    ];

    test('🎯are what a function is handed, and what has a name', () {
      expect(numbersOf('wiggle(8, 24)'), [
        'wiggle.speed=8.0',
        'wiggle.strength=24.0',
      ]);
      expect(numbersOf('speed = 8; 세기 = -24;\nwiggle(speed, 세기)'), [
        'speed=8.0',
        '세기=-24.0',
      ]);
      expect(numbersOf('loopOut("cycle", 2)'), ['loopOut.keys=2.0']);
      expect(numbersOf('linear(time, 0, 1)'), [
        'linear.first=0.0',
        'linear.last=1.0',
      ]);
      expect(
        numbersOf('value * 3 + clamp(value, 1 + 1, 9)'),
        ['clamp.most=9.0'],
      );
      expect(numbersOf('wiggle(2, wiggle(3, 4), 5)'), [
        'wiggle.speed=2.0',
        'wiggle.speed=3.0',
        'wiggle.strength=4.0',
        'wiggle.layers=5.0',
      ], reason: 'as they are written, whatever is read first');
      expect(numbersOf('max(wiggle(1, 2), 3)'), [
        'wiggle.speed=1.0',
        'wiggle.strength=2.0',
        'max.number=3.0',
      ]);
      expect(numbersOf('follow("a")'), isEmpty);
      expect(numbersOf('follow("a", 25)'), ['follow.more=25.0']);
    });

    test('are written over in the text, and read back', () {
      const text = 'speed = 8; // a second\nwiggle(speed, -24.5)';
      final expression = Expression.read(text);
      final [speed, strength] = expression.numbers;
      expect(
        expression.textWith(speed, 12),
        'speed = 12; // a second\nwiggle(speed, -24.5)',
      );
      expect(
        expression.textWith(strength, 0.25),
        'speed = 8; // a second\nwiggle(speed, 0.25)',
      );
      for (final value in [-3.0, 0.0, -0.0, 0.1, 1 / 3, 1e-9, 123456789.5]) {
        final again = Expression.read(expression.textWith(strength, value));
        expect(again.numbers.last.value, closeTo(value, 1e-12));
        expect(again.text, isNot(contains('e-')));
      }
    });
  });

  group('what a row has its numbers be', () {
    test('🎯is what they are, each by itself', () {
      final expression = Expression.read('a = 2; max(a, -3) * 10 + min(4, 9)');
      double? on(Map<double, double> now) => expression.on(
        _Row(const {}),
        numberOf: (number) => now[number.value] ?? number.value,
      );
      expect(on(const {}), 24.0);
      expect(on({2: 5}), 54.0);
      expect(on({-3: 7}), 74.0);
      expect(on({4: 1, 9: 0}), 20.0);
      expect(on({10: 0}), 24.0, reason: 'none of its own');
    });

    test('leaves its shape as it was, and nothing else does', () {
      String shape(String text) => Expression.read(text).shape;
      expect(shape('wiggle( 8, 24 ) // now'), shape('wiggle(16,-40)'));
      expect(shape('a = 1;\nvalue + a'), shape('a=-30; value+a'));
      expect(shape('follow("a", 1)'), shape("follow('a', 2)"));
      expect(shape('follow("a")'), isNot(shape('follow("b")')));
      expect(shape('value * 2'), isNot(shape('value * 3')));
      expect(shape('loopOut()'), isNot(shape('loopOut("pingpong")')));
      expect(shape('value - 2'), isNot(shape('value + 2')));
    });
  });

  group('is none', () {
    test('where it says what, and where', () {
      for (final (text, kind, start, said) in [
        ('', ExpressionFaultKind.empty, 0, ''),
        (' ; // only this', ExpressionFaultKind.empty, 0, ''),
        ('1 +', ExpressionFaultKind.notClosed, 3, ''),
        ('(1 + 2', ExpressionFaultKind.notClosed, 0, '('),
        ('min(1, 2', ExpressionFaultKind.notClosed, 3, '('),
        ('follow("a)', ExpressionFaultKind.notClosed, 7, '"'),
        ('1 2', ExpressionFaultKind.outOfPlace, 2, '2'),
        ('1 + )', ExpressionFaultKind.outOfPlace, 4, ')'),
        ('2 # 3', ExpressionFaultKind.outOfPlace, 2, '#'),
        ('"cycle"', ExpressionFaultKind.outOfPlace, 0, 'cycle'),
        ('follow(3)', ExpressionFaultKind.outOfPlace, 7, '3'),
        ('sin("a")', ExpressionFaultKind.outOfPlace, 4, 'a'),
        ('sin + 1', ExpressionFaultKind.outOfPlace, 4, '+'),
        ('1 ? 2', ExpressionFaultKind.notClosed, 5, ''),
        (
          'thisComp.layer("a")',
          ExpressionFaultKind.unknownName,
          0,
          'thisComp',
        ),
        ('b = b + 1; b', ExpressionFaultKind.unknownName, 4, 'b'),
        ('time = 3; 1', ExpressionFaultKind.nameTaken, 0, 'time'),
        ('sin = 3; 1', ExpressionFaultKind.nameTaken, 0, 'sin'),
        ('wiggle(8)', ExpressionFaultKind.wrongCount, 0, 'wiggle'),
        ('1 + abs(1, 2)', ExpressionFaultKind.wrongCount, 4, 'abs'),
        ('linear(1, 2, 3, 4)', ExpressionFaultKind.wrongCount, 0, 'linear'),
        ('loopOut("round")', ExpressionFaultKind.unknownLoop, 0, 'round'),
      ]) {
        final fault = faultOf(text);
        expect(
          (fault.kind, fault.at.start, fault.said),
          (kind, start, said),
          reason: text,
        );
      }
    });

    test('where it has no end', () {
      final long = List.filled(Expression.longest, '1').join();
      expect(Expression.tryRead(long).expression, isNotNull);
      expect(faultOf('${long}1').kind, ExpressionFaultKind.tooLong);
      String deep(int much) => '${'(' * much}1${')' * much}';
      expect(says(deep(Expression.deepest - 1)), 1.0);
      expect(
        faultOf(deep(Expression.deepest)).kind,
        ExpressionFaultKind.tooDeep,
      );
      expect(
        faultOf('${'-' * 100}1').kind,
        ExpressionFaultKind.tooDeep,
        reason: 'nor signs on signs',
      );
      expect(says(List.filled(900, '1').join('+')), 900.0);
    });
  });
}
