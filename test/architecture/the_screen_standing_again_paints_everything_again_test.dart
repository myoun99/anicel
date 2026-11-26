import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_ledger.dart' show codeOfLines;

/// 🚨THE SCREEN STOOD AGAIN IN A CONTEXT MADE ANEW (board
/// the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
/// 2026-11-26): an image made before draws empty after, and so does every
/// picture recorded before that draws one — a child left clean inside a
/// region taken again among them. Each holder lets go of its own images
/// where it hears it; every render object paints again from the one place
/// that has the whole app painted again ([rederiveEverything]).
///
/// No test runs a launch, so it is read from the source.
void main() {
  test('main has the whole app painted again each time the screen stands '
      'again', () {
    final source = codeOfLines(File('lib/main.dart').readAsStringSync());
    final run = source.indexOf('runApp(');
    expect(run, greaterThan(0), reason: '⛔premise: the app is run');
    final heard = source.indexOf(
      'LostScreen.stoodAgain.addListener(rederiveEverything)',
    );
    expect(heard, greaterThan(0));
    expect(heard, lessThan(run), reason: 'heard from before the first frame');
  });
}
