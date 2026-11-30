import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/os_key_repeat.dart';

/// 🗣️a-held-flip-key-steps-once-on-the-ipad-Q1 = app-os-pace: what each
/// OS says of a key held, read as the pace the app repeats it at.
void main() {
  test('Windows\' delay runs a quarter second to a second, its speed 2.5 to '
      '30 a second — its defaults half a second and thirty', () {
    expect(
      OsKeyRepeat.windowsPaceOf(1, 31),
      (
        repeats: true,
        delay: const Duration(milliseconds: 500),
        interval: const Duration(microseconds: 33333),
      ),
    );
    expect(
      OsKeyRepeat.windowsPaceOf(0, 0),
      (
        repeats: true,
        delay: const Duration(milliseconds: 250),
        interval: const Duration(milliseconds: 400),
      ),
    );
    expect(
      OsKeyRepeat.windowsPaceOf(3, 31)?.delay,
      const Duration(seconds: 1),
    );
  });

  test('a setting Windows never gives is no pace', () {
    expect(OsKeyRepeat.windowsPaceOf(4, 31), isNull);
    expect(OsKeyRepeat.windowsPaceOf(1, 32), isNull);
    expect(OsKeyRepeat.windowsPaceOf(-1, 0), isNull);
  });

  test('a runner\'s answer is read in milliseconds, whole or not', () {
    expect(
      OsKeyRepeat.paceOf({'delay': 400, 'interval': 50}),
      (
        repeats: true,
        delay: const Duration(milliseconds: 400),
        interval: const Duration(milliseconds: 50),
      ),
    );
    expect(
      OsKeyRepeat.paceOf({'delay': 225.0, 'interval': 30.0})?.delay,
      const Duration(milliseconds: 225),
    );
    expect(
      OsKeyRepeat.paceOf({'delay': 225.5, 'interval': 30.0})?.delay,
      const Duration(microseconds: 225500),
    );
  });

  test('an answer in no shape, or with no interval, is no pace', () {
    expect(OsKeyRepeat.paceOf(null), isNull);
    expect(OsKeyRepeat.paceOf({'delay': 400}), isNull);
    expect(OsKeyRepeat.paceOf({'delay': 400, 'interval': 0}), isNull);
    expect(OsKeyRepeat.paceOf({'delay': -1, 'interval': 50}), isNull);
  });
}
