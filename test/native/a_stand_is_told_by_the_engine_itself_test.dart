import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_stands.dart';

import '../helpers/poll_until.dart';

/// Card the-app-halts-for-two-seconds-just-after-the-pen-is-down: the beat
/// goes to the engine's own library and what a stand told comes back whole —
/// where a_stand_under_a_hand_is_written_down_test.dart has a stand-in
/// answer.
void main() {
  test('an isolate that gave no turn is told by the engine, where it stood '
      'and with what memory left, and no folder is named', () async {
    expect(AppStands.beat(more: true), isNull);
    sleep(const Duration(milliseconds: 500));
    String? told;
    final came = await pollUntil(
      () => (told = AppStands.beat(more: true)) != null,
    );
    AppStands.beat(more: false);

    expect(came, isTrue);
    expect(told, startsWith('app at '));
    expect(told, contains(' free-mb '));
    expect(told, contains('stopped-us its '));
    expect(told, matches(RegExp(r'\[[^\]]*\] cpu-ms \d+ \| \S+\+[0-9a-f]+')));
    expect(told, matches(RegExp(r'^app stood \d+ ms$', multiLine: true)));
    expect(told, isNot(contains(r'\')));
    expect(told, isNot(contains('/')));
  }, skip: !Platform.isWindows);

  test('where the system\'s cursor is comes from the engine too', () {
    // A desktop that is not the test's own says nothing, and no more is
    // asked of it than the one answer (native/stands' tests).
    final said = AppStands.cursor();
    expect(said?.flags, anyOf(isNull, isIn(const [0, 1, 2])));
  });
}
