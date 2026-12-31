import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨WHOEVER LAYS A PICTURE ON A CEL HOLDS WHAT STEPPED ASIDE FOR IT, OR SAYS
/// IT IS FOR GOOD (`CelsLaid`, card a-picture-written-over-is-kept-for-the-
/// undo). A key no row shows can hold the picture of an undo; what a store
/// moved or copied there answers is the one way back to it, and a caller
/// that drops it loses that picture two undos later, with nothing said.
void main() {
  final lays = RegExp(
    r'\b(rekeyFrames|carryCels|copyCel|setAside|moveSheetInk)\(',
  );

  final dropsIt = RegExp(r'^(?!return\b)[\w.?!\s]*$');

  /// The calls of the doors [written] makes whose answer is dropped: a
  /// statement of its own, from its start to its semicolon.
  List<String> dropped(String written) {
    final source = written.replaceAll(RegExp('//.*'), '');
    final found = <String>[];
    for (final call in lays.allMatches(source)) {
      var depth = 0;
      var end = call.end - 1;
      do {
        depth += switch (source[end]) {
          '(' => 1,
          ')' => -1,
          _ => 0,
        };
        end += 1;
      } while (depth > 0);
      final start = source.lastIndexOf(RegExp('[;{}]'), call.start) + 1;
      final before = source.substring(start, call.start).trim();
      if (source[end] == ';' && dropsIt.hasMatch(before)) {
        found.add('$before${call[0]}');
      }
    }
    return found;
  }

  test('no answer of a picture laid is dropped', () {
    expect(
      {
        for (final file in dartFilesUnder('lib/src'))
          if (dropped(file.readAsStringSync()) case final calls
              when calls.isNotEmpty)
            libPath(file): calls,
      },
      isEmpty,
      reason: 'Hold the `CelsLaid` for the undo to take back — or say '
          '`.forGood()` where no undo comes.',
    );
  });

  test('⛔the scan sees one that is', () {
    expect(dropped('void f() { store.copyCel(a, b(c)); }'), hasLength(1));
    expect(dropped('void f() { store?.rekeyFrames([(a, b)]); }'), hasLength(1));
    expect(dropped('f() {\n// a note\nmoveSheetInk(a, b); }'), hasLength(1));
    expect(dropped('void f() { x = store.copyCel(a, b); }'), isEmpty);
    expect(dropped('f() { return store.copyCel(a, b); }'), isEmpty);
    expect(dropped('void f() { store.copyCel(a, b).forGood(); }'), isEmpty);
    expect(dropped('f() => store.carryCels(a);'), isEmpty);
  });
}
