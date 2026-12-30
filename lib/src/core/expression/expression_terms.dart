part of '../expression.dart';

/// One line: what it comes to, and the name that is given.
typedef _Line = ({int? name, _Term term});

/// An expression being asked: of whom, and what its names stand for.
final class _Run {
  _Run(this.scene, this.names, this.numberOf);

  final ExpressionScene scene;
  final List<double> names;
  final double Function(ExpressionNumber number)? numberOf;

  double get time => scene.frame / scene.framesPerSecond;
}

/// A part of an expression. What holds or does not is 1 or 0.
sealed class _Term {
  const _Term();

  double on(_Run run);
}

final class _Number extends _Term {
  const _Number(this.value);

  final double value;

  @override
  double on(_Run run) => value;
}

/// One of the expression's own numbers, whatever a row has it be.
final class _Field extends _Term {
  const _Field(this.number);

  final ExpressionNumber number;

  @override
  double on(_Run run) => run.numberOf?.call(number) ?? number.value;
}

final class _Named extends _Term {
  const _Named(this.at);

  final int at;

  @override
  double on(_Run run) => run.names[at];
}

final class _GivenTerm extends _Term {
  const _GivenTerm(this.given);

  final _Given given;

  @override
  double on(_Run run) => switch (given) {
    _Given.value => run.scene.valueAt(run.scene.frame),
    _Given.time => run.time,
    _Given.frame => run.scene.frame,
    _Given.half => math.pi,
    _Given.yes => 1,
    _Given.no => 0,
  };
}

final class _Turned extends _Term {
  const _Turned(this.of, {required this.whether});

  /// Its other sign, or — [whether] — whether it does not hold.
  final _Term of;
  final bool whether;

  @override
  double on(_Run run) {
    final it = of.on(run);
    return whether ? _holds(!_isSo(it)) : -it;
  }
}

/// Two parts and the sign between them. ⚠️`&&` and `||` ask the second only
/// where it says anything, and give the one that decided, as they do where
/// these words come from.
final class _Pair extends _Term {
  const _Pair(this.sign, this.left, this.right);

  final _Sign sign;
  final _Term left;
  final _Term right;

  @override
  double on(_Run run) {
    final a = left.on(run);
    if (sign == _Sign.and || sign == _Sign.or) {
      return _isSo(a) == (sign == _Sign.and) ? right.on(run) : a;
    }
    final b = right.on(run);
    return switch (sign) {
      _Sign.plus => a + b,
      _Sign.minus => a - b,
      _Sign.times => a * b,
      _Sign.over => a / b,
      _Sign.left => a.remainder(b),
      _Sign.less => _holds(a < b),
      _Sign.more => _holds(a > b),
      _Sign.atMost => _holds(a <= b),
      _Sign.atLeast => _holds(a >= b),
      _Sign.same => _holds(a == b),
      _Sign.other => _holds(a != b),
      _Sign.and || _Sign.or => throw StateError('decided above'),
    };
  }
}

final class _Either extends _Term {
  const _Either(this.asked, this.then, this.otherwise);

  final _Term asked;
  final _Term then;
  final _Term otherwise;

  @override
  double on(_Run run) =>
      _isSo(asked.on(run)) ? then.on(run) : otherwise.on(run);
}

final class _Followed extends _Term {
  const _Followed(this.row, this.more);

  final String row;
  final _Term? more;

  @override
  double on(_Run run) =>
      (run.scene.followed(row) ?? double.nan) + (more?.on(run) ?? 0);
}

/// Past the last key, or — [before] — before the first, the way between it
/// and the key [keys] off over again; all the way where [keys] says none.
final class _Looped extends _Term {
  const _Looped(this.loop, this.keys, {required this.before});

  final ExpressionLoop loop;
  final _Term? keys;
  final bool before;

  @override
  double on(_Run run) {
    final scene = run.scene;
    final all = scene.keyFrames;
    final own = scene.valueAt(scene.frame);
    if (all.length < 2) {
      return own;
    }
    final last = all.length - 1;
    final asked = keys?.on(run) ?? 0;
    final spans = asked >= 1 && asked < last ? asked.floor() : last;
    final near = (before ? all.first : all.last).toDouble();
    final far = all[before ? spans : last - spans].toDouble();
    // How far past the end it loops at, whichever way that is.
    final past = before ? near - scene.frame : scene.frame - near;
    if (past <= 0) {
      return own;
    }
    final span = (near - far).abs();
    final round = (past / span).floorToDouble();
    final on = past - round * span;
    // [on] of the way from the far key to the near one, as the walk goes.
    double from(double on) => scene.valueAt(before ? far - on : far + on);
    double back(double on) => scene.valueAt(before ? near + on : near - on);
    return switch (loop) {
      ExpressionLoop.cycle => from(on),
      ExpressionLoop.pingpong => round.remainder(2) == 0 ? back(on) : from(on),
      ExpressionLoop.offset =>
        from(on) +
            (round + 1) * (scene.valueAt(near) - scene.valueAt(far)),
      ExpressionLoop.proceed =>
        scene.valueAt(near) +
            (scene.valueAt(near) - back(_step)) / _step * past,
    };
  }

  /// How far off a key its speed is read: near enough for any way that
  /// eases, and a power of two, so it is taken off a frame to the last bit.
  static const double _step = 1 / 256;
}

/// What a function makes of the numbers it is handed. [drawn] tells the
/// throws of one call from those of another in the same expression.
final class _Called extends _Term {
  const _Called(this.word, this.handed, {this.drawn = 0});

  final ExpressionWord word;
  final List<_Term> handed;
  final int drawn;

  @override
  double on(_Run run) {
    final it = [for (final term in handed) term.on(run)];
    // One that is no number makes none: not a frame to look for, nor a step
    // to stand on.
    if (it.any((number) => !number.isFinite)) {
      return double.nan;
    }
    return switch (word) {
      ExpressionWord.wiggle => _wiggled(run, it),
      ExpressionWord.random => _random(run, it),
      ExpressionWord.valueAtTime =>
        run.scene.valueAt(it[0] * run.scene.framesPerSecond),
      ExpressionWord.linear => _across(it, (on) => on),
      ExpressionWord.ease => _across(it, (on) => on * on * (3 - 2 * on)),
      ExpressionWord.clamp => math.min(math.max(it[0], it[1]), it[2]),
      ExpressionWord.min => math.min(it[0], it[1]),
      ExpressionWord.max => math.max(it[0], it[1]),
      ExpressionWord.abs => it[0].abs(),
      ExpressionWord.floor => it[0].floorToDouble(),
      // Up from the half, below nought too — Dart's goes away from it.
      ExpressionWord.round => (it[0] + 0.5).floorToDouble(),
      ExpressionWord.sin => alikeSin(it[0]),
      ExpressionWord.cos => alikeCos(it[0]),
      ExpressionWord.loopOut ||
      ExpressionWord.loopIn ||
      ExpressionWord.follow => throw StateError('${word.name} is its own term'),
    };
  }

  /// The value, and up to [it]'s strength off it either way: a number thrown
  /// for each step of its speed and eased from one to the next, and so for
  /// each that goes with it, twice as fast.
  double _wiggled(_Run run, List<double> it) {
    final [speed, strength, ...more] = it;
    final layers = more.isEmpty ? 1.0 : more[0].clamp(0.0, _mostLayers);
    final share = more.length < 2 ? 0.5 : more[1];
    final at = more.length < 3 ? run.time : more[2];
    var off = 0.0;
    var strong = strength;
    var fast = speed;
    for (var layer = 0; layer < layers; layer += 1) {
      final part = strong * math.min(1.0, layers - layer);
      off += part * _thrownAt(run, at * fast, layer);
      strong *= share;
      fast *= 2;
    }
    return run.scene.valueAt(run.scene.frame) + off;
  }

  static const double _mostLayers = 10;

  /// −1…1, [at] steps on.
  double _thrownAt(_Run run, double at, int layer) {
    if (!at.isFinite) {
      return double.nan;
    }
    final step = at.floorToDouble();
    final on = at - step;
    double thrown(double step) => _drawn(run, step.toInt(), layer) * 2 - 1;
    final (from, to) = (thrown(step), thrown(step + 1));
    return from + (to - from) * on * on * on * (on * (on * 6 - 15) + 10);
  }

  /// Another each frame, and the same whenever that frame is asked.
  double _random(_Run run, List<double> it) {
    final (least, most) = switch (it) {
      [] => (0.0, 1.0),
      [final most] => (0.0, most),
      [final least, final most, ...] => (least, most),
    };
    return least + (most - least) * _drawn(run, run.scene.frame.floor(), 0);
  }

  /// 0…1 for [step] of this call.
  double _drawn(_Run run, int step, int layer) =>
      drawnNumbers(run.scene.seed, step, drawn * 16 + layer).$1 / 0xFFFFFFFF;

  /// How far the first of [it] is along its stretch, [eased], between what
  /// it is at either end.
  static double _across(List<double> it, double Function(double on) eased) {
    final (from, to, first, last) = switch (it) {
      [_, final from, final to, final first, final last] => (
        from,
        to,
        first,
        last,
      ),
      _ => (0.0, 1.0, it[1], it[2]),
    };
    // A stretch with no length is a step at its place.
    final on = from == to
        ? (it[0] < from ? 0.0 : 1.0)
        : ((it[0] - from) / (to - from)).clamp(0.0, 1.0);
    return first + (last - first) * eased(on);
  }
}

double _holds(bool whether) => whether ? 1 : 0;

bool _isSo(double value) => value != 0 && !value.isNaN;
