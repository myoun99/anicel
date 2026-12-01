import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
    final files = Directory('lib/src/ui')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    var built = 0;
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final call in _laneConstructions(source)) {
        built += 1;
        final marks = RegExp(r'keyMarks:\s*([^,]*)').firstMatch(call);
        if (marks == null || marks.group(1)!.trim() == 'const {}') {
          continue;
        }
        if (!call.contains('keyLineStretches:')) {
          final before = source.substring(0, source.indexOf(call));
          unsaid.add('${file.path}:${'\n'.allMatches(before).length + 1}');
        }
      }
    }
    expect(built, greaterThan(8), reason: '⛔전제: the scan finds the lanes');
    expect(unsaid, isEmpty);
  });
}

/// The argument lists of every `PropertyLaneRow(` built in [source] — the
/// class's own declaration (`const PropertyLaneRow({`) is no construction.
Iterable<String> _laneConstructions(String source) sync* {
  for (final match in RegExp(r'PropertyLaneRow\(').allMatches(source)) {
    if (source.startsWith('{', match.end)) {
      continue;
    }
    var depth = 1;
    var at = match.end;
    while (depth > 0 && at < source.length) {
      final char = source[at];
      if (char == '(') {
        depth += 1;
      } else if (char == ')') {
        depth -= 1;
      }
      at += 1;
    }
    yield source.substring(match.end, at);
  }
}
