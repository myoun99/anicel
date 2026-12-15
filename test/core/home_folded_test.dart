import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/home_folded.dart';

/// 🚨THE HOME FOLDS WHATEVER ENDS IT — a quote, a bracket, the end of the
/// text — and only where it is the home (card
/// the-failed-copy-picker-and-file-errors-show-the-users-folder). Every
/// other test of the fold has a folder after the home (`…\Documents`), so
/// the quotes could leave the lookahead with nothing going red, while an
/// error that quotes the home ITSELF (`path = 'C:\Users\<name>'`) kept the
/// user's name (an adversarial check, 2026-12-15).
///
/// The home is the one the fold reads: `%USERPROFILE%` on Windows, `$HOME`
/// elsewhere.
void main() {
  final read = Platform.isWindows
      ? Platform.environment['USERPROFILE']
      : Platform.environment['HOME'];
  final home = (read ?? '').replaceAll(RegExp(r'[\\/]+$'), '');
  final noHome = home.split(RegExp(r'[\\/]')).length < 2
      ? 'no home of two parts in this environment'
      : false;

  test('the home folds before each end a path can have — a quote, a '
      'separator, a space, a list\'s or a call\'s mark — and at the end of '
      'the text', () {
    for (final end in ["'", '"', r'\', '/', ' ', ',', ';', ')', ']']) {
      expect(homeFolded('at $home${end}x'), 'at ~${end}x', reason: end);
    }
    expect(homeFolded('at $home'), 'at ~', reason: 'the end of the text');
    expect(homeFolded("path = '$home'"), "path = '~'");
    expect(homeFolded('path = "$home"'), 'path = "~"');
  }, skip: noHome);

  test('another\'s folder that begins or ends with the home\'s letters '
      'keeps them — a longer name on either side', () {
    for (final text in [
      '${home}x/a',
      '$home.old/a',
      '$home-2/a',
      'x$home/a',
      '.$home/a',
      '-$home/a',
    ]) {
      expect(homeFolded(text), text);
    }
  }, skip: noHome);

  test('a home a test names folds in the machine\'s stead — the pins whose '
      'file is in a temp folder see the fold on every machine', () {
    debugHomesInstead = ['/named/home'];
    addTearDown(() => debugHomesInstead = null);
    expect(homeFolded("path = '/named/home/a.png'"), "path = '~/a.png'");
    if (noHome == false) {
      expect(homeFolded('$home/a.png'), '$home/a.png',
          reason: 'the machine\'s home is not read while one is named');
    }
  });
}
