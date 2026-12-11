import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// A SHEET SETS AND MEASURES EVERY WORD FROM THE ONE GLYPH CACHE (card
/// the-sheet-lays-its-own-words-every-paint, 12-11): the timesheet, the
/// envelope, the conte's paper and the printer they share each laid their
/// words out afresh at every paint — a value, a cel's number, a memo, a
/// line measured for its size — outside the cache every other painter sets
/// its words from (UI-R16). The behaviour pins print each sheet twice; a
/// word set its own way tomorrow, on a sheet they do not print, would pass
/// them.
void main() {
  const printer = 'lib/src/ui/sheet_painting.dart';
  const sheets = [
    'lib/src/ui/sheet',
    'lib/src/ui/timesheet',
    'lib/src/ui/envelope',
    'lib/src/ui/conte',
  ];

  /// The source without what its comments say.
  String code(String source) => source
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');

  final laidOutHere = RegExp(r'(?<![A-Za-z0-9_])TextPainter\(');

  test('no sheet lays out a word of its own', () {
    final hits = <String>[
      if (laidOutHere.hasMatch(code(File(printer).readAsStringSync())))
        printer,
      for (final dir in sheets)
        for (final file in dartFilesUnder(dir))
          if (laidOutHere.hasMatch(code(file.readAsStringSync())))
            libPath(file),
    ];
    expect(
      hits,
      isEmpty,
      reason:
          'set the word with laidOutGlyph or laidOutWords '
          '(lib/src/ui/text/laid_out_glyph.dart) — a sheet printed again '
          'sets none of its words again',
    );
  });
}
