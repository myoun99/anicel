import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart';
import '../helpers/dart_sources.dart';

/// 🗣️유저 2026-12-02 (Q1 「키 행 전부」): 「이걸 fx의 기본 규칙으로」 — the
/// line between a row's keys runs where its value moves, on every row a key
/// moves, the ones to come too. A lane is drawn from its marks
/// (`keyMarks:`) and its line (`keyLineStretches:`), and a lane that names
/// marks and no line draws its first key to its last whatever its value
/// does (`timelineKeysLineStretches`).
///
/// So every lane the app builds with keys says its line beside its marks —
/// read off the same track (`keyLineStretchesOf`, `unionKeyLineStretches`),
/// or its pose's moves (the camera's). A lane that holds no key
/// (`keyMarks: const {}`) has no line to say.
void main() {
  test('🎯every lane built with keys says where its line runs', () {
    final unsaid = <String>[];
    var built = 0;
    for (final file in dartFilesUnder('lib/src/ui')) {
      final source = file.readAsStringSync();
      for (final open in _laneConstructions(source)) {
        built += 1;
        final marks = namedArgument(source, open, 'keyMarks');
        if (marks == null || marks == 'const {}') {
          continue;
        }
        if (namedArgument(source, open, 'keyLineStretches') == null) {
          final line = '\n'.allMatches(source.substring(0, open)).length + 1;
          unsaid.add('${file.path}:$line');
        }
      }
    }
    expect(built, greaterThan(8), reason: '⛔전제: the scan finds the lanes');
    expect(unsaid, isEmpty);
  });
}

/// Where the `(` of every `PropertyLaneRow(` built in [source] stands — the
/// class's own declaration (`const PropertyLaneRow({`) is no construction.
Iterable<int> _laneConstructions(String source) sync* {
  for (final match in RegExp(r'PropertyLaneRow\(').allMatches(source)) {
    if (!source.startsWith('{', match.end)) {
      yield match.end - 1;
    }
  }
}
