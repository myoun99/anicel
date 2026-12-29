import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/alike_maths.dart';

import '../helpers/pinned_fingerprints.dart';

/// The sine, cosine, exponential, logarithm and tangent's angle the app hands
/// the engine are msun's, the same to the last bit on every device (board
/// `linux-libm-hands-the-engine-other-last-bits`): within an ulp of the
/// device's own here, and pinned bit for bit in the one ledger, so a device
/// that rounded them otherwise fails by name.
void main() {
  test('a sine and a cosine lie within an ulp of the device\'s own', () {
    for (final x in _angles()) {
      expect(_ulpsApart(alikeSin(x), math.sin(x)), lessThanOrEqualTo(1),
          reason: 'sin($x)');
      expect(_ulpsApart(alikeCos(x), math.cos(x)), lessThanOrEqualTo(1),
          reason: 'cos($x)');
    }
  });

  test('an exponential lies within an ulp of the device\'s own', () {
    for (final x in _powers()) {
      expect(_ulpsApart(alikeExp(x), math.exp(x)), lessThanOrEqualTo(1),
          reason: 'exp($x)');
    }
  });

  test('a logarithm lies within an ulp of the device\'s own', () {
    for (final x in _wholes()) {
      expect(_ulpsApart(alikeLog(x), math.log(x)), lessThanOrEqualTo(1),
          reason: 'log($x)');
    }
  });

  test('the angle of a tangent lies within an ulp of the device\'s own',
      () {
    for (final x in _tangents()) {
      expect(_ulpsApart(alikeAtan(x), math.atan(x)), lessThanOrEqualTo(1),
          reason: 'atan($x)');
      expect(alikeAtan(-x), -alikeAtan(x), reason: '$x');
    }
    expect(_bitsOf(alikeAtan(-0.0)), _bitsOf(-0.0));
    expect(alikeAtan(double.infinity), math.pi / 2);
    expect(alikeAtan(double.nan), isNaN);
  });

  test('a power is near the device\'s own, and itself where it changes '
      'nothing', () {
    for (final x in [1e-9, 0.01, 0.5, 0.999, 3.0, 1e6]) {
      for (final power in [0.1, 1 / 2.4, 2.4, 7.0]) {
        final own = math.pow(x, power);
        expect(alikePower(x, power), closeTo(own, own * 1e-13),
            reason: '$x to the $power');
      }
      expect(alikePower(x, 1), x);
      expect(alikePower(1, x), 1);
      expect(alikePower(0, x), 0);
    }
  });

  test('the bits the libm crate\'s own test pins near pi', () {
    // libm 0.2.16's sin.rs `test_near_pi`.
    expect(
      _bitsOf(alikeSin(_ofBits(0x400921fb000FD5DD))),
      0x3ea50d15ced1a4a2,
    );
  });

  test('the edges are IEEE\'s', () {
    expect(_bitsOf(alikeSin(-0.0)), _bitsOf(-0.0));
    expect(alikeCos(0), 1);
    expect(alikeExp(0), 1);
    for (final edge in [double.infinity, double.negativeInfinity]) {
      expect(alikeSin(edge), isNaN);
      expect(alikeCos(edge), isNaN);
    }
    expect(alikeSin(double.nan), isNaN);
    expect(alikeExp(double.nan), isNaN);
    expect(alikeExp(double.infinity), double.infinity);
    expect(alikeExp(1000), double.infinity);
    expect(alikeExp(double.negativeInfinity), 0);
    expect(alikeExp(-1000), 0);
    expect(_bitsOf(alikeLog(1)), _bitsOf(0.0));
    for (final none in [0.0, -0.0]) {
      expect(alikeLog(none), double.negativeInfinity);
    }
    expect(alikeLog(double.infinity), double.infinity);
    for (final below in [-1.0, double.negativeInfinity, double.nan]) {
      expect(alikeLog(below), isNaN);
    }
  });

  test('they are the pinned bits', () {
    final values = <double>[
      for (final x in _angles()) ...[alikeSin(x), alikeCos(x)],
      for (final x in _powers()) alikeExp(x),
    ];
    final bytes = ByteData(values.length * 8);
    for (final (index, value) in values.indexed) {
      bytes.setFloat64(index * 8, value, Endian.little);
    }
    expect(
      fingerprintHex(bytes.buffer.asUint8List()),
      pinnedFingerprint('values/alike-maths'),
    );
  });

  test('a logarithm is the pinned bits', () {
    final values = [for (final x in _wholes()) alikeLog(x)];
    final bytes = ByteData(values.length * 8);
    for (final (index, value) in values.indexed) {
      bytes.setFloat64(index * 8, value, Endian.little);
    }
    expect(
      fingerprintHex(bytes.buffer.asUint8List()),
      pinnedFingerprint('values/alike-log'),
    );
  });

  test('a tangent\'s angle is the pinned bits', () {
    final values = [for (final x in _tangents()) alikeAtan(x)];
    final bytes = ByteData(values.length * 8);
    for (final (index, value) in values.indexed) {
      bytes.setFloat64(index * 8, value, Endian.little);
    }
    expect(
      fingerprintHex(bytes.buffer.asUint8List()),
      pinnedFingerprint('values/alike-atan'),
    );
  });
}

/// From none to four by a 128th, past each angle it is told from, and on by
/// powers of 3 to where it is a quarter turn to the last bit.
Iterable<double> _tangents() sync* {
  for (var part = 0; part <= 512; part += 1) {
    yield part / 128;
  }
  for (var x = 1e-12; x < 1e24; x *= 3) {
    yield x;
  }
}

/// Every share of a byte, and from the least there is to the most by
/// powers of 3, the ones about 1 and √2 where the reduction turns.
Iterable<double> _wholes() sync* {
  for (var byte = 1; byte <= 510; byte += 1) {
    yield byte / 255;
  }
  for (var x = 5e-324; x < double.infinity; x *= 3) {
    yield x;
  }
  for (final about in [1.0, math.sqrt2, math.sqrt1_2]) {
    for (final off in [1e-15, 1e-9, 1e-3]) {
      yield about * (1 - off);
      yield about * (1 + off);
    }
  }
}

/// Radians every way the app turns: -100 to 100 by a 64th, -720° to 720° by
/// an eighth of a degree, whole numbers of quarter turns, and far
/// turns, out to where the medium reduction stops.
Iterable<double> _angles() sync* {
  for (var i = -6400; i <= 6400; i += 1) {
    yield i / 64;
  }
  for (var eighth = -5760; eighth <= 5760; eighth += 1) {
    yield eighth / 8 * math.pi / 180;
  }
  // Whole numbers of quarter turns, that many times the double nearest one:
  // x less them cancels down to the reduction's second round — and at
  // 2247 and 32007 of them, the first two a search of the first 2^20 found
  // (2026-11-17), to its third, which decides the last bits there.
  for (final quarters in [
    for (var power = 1; power <= 1 << 20; power *= 3) power,
    2247,
    32007,
  ]) {
    yield quarters * (math.pi / 2);
    yield -quarters * (math.pi / 2);
  }
  for (final far in [1e3, 12345.678, 1e5, 1e6, 1.5e6]) {
    yield far;
    yield -far;
  }
}

/// Exponents from where e^x is all but nought to where it all but
/// overflows, by a tenth, and near nought.
Iterable<double> _powers() sync* {
  for (var tenth = -7450; tenth <= 7090; tenth += 1) {
    yield tenth / 10;
  }
  for (final small in [1e-12, 1e-9, 2e-7, 0.3, 0.35, 0.5, 1.03]) {
    yield small;
    yield -small;
  }
}

int _bitsOf(double x) => (ByteData(8)..setFloat64(0, x)).getInt64(0);

double _ofBits(int bits) => (ByteData(8)..setInt64(0, bits)).getFloat64(0);

/// How many doubles lie between [a] and [b], ordered by value.
int _ulpsApart(double a, double b) {
  int ordered(double x) {
    final bits = _bitsOf(x);
    return bits < 0 ? -(bits & 0x7fffffffffffffff) : bits;
  }

  return (ordered(a) - ordered(b)).abs();
}
