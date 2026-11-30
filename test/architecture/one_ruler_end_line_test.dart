import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨WHERE A RULER'S FILM STOPS IS DRAWN BY ONE WIDGET (H106).
///
/// A ruler's end line, its flag and its grip are `RulerEndLine`'s — the
/// timeline's ruler, the X-sheet's rail and the conte panel's ruler hand it
/// their axis. ↩️The ruler and the rail each built the line themselves,
/// following a drag with a reading of their own; the flag would have been a
/// third and a fourth copy.
///
/// ⛔SO THIS SCANS SOURCE (the law of `one_cut_end_stack_test`): a behaviour
/// test proves each ruler flies the flag; only a scan proves none builds a
/// line of its own.
void main() {
  const home = 'lib/src/ui/timeline/timeline_ruler_cut_end_boundary.dart';
  const line = 'TimelineRulerCutEndBoundary';

  /// `Name(` outside a comment, in [text] — a construction; the class's own
  /// constructor (`const Name({`) is none.
  List<int> constructionsIn(String text, String name) {
    final call = RegExp('\\b$name\\(');
    final declared = RegExp('^\\s*const $name\\(\\{');
    final lines = text.split('\n');
    return [
      for (var i = 0; i < lines.length; i++)
        if (!lines[i].trimLeft().startsWith('//') &&
            !declared.hasMatch(lines[i]) &&
            call.hasMatch(lines[i]))
          i + 1,
    ];
  }

  test('premise: the one widget builds the line', () {
    expect(
      constructionsIn(File(home).readAsStringSync(), line),
      isNotEmpty,
      reason: 'an empty scan must not be able to pass',
    );
  });

  test('no other file in lib builds a ruler\'s end line', () {
    final offenders = <String>[
      for (final file in dartFilesUnder('lib'))
        if (libPath(file) != home)
          for (final at in constructionsIn(file.readAsStringSync(), line))
            '${libPath(file)}:$at',
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'a ruler hands RulerEndLine its axis and its drag',
    );
  });
}
