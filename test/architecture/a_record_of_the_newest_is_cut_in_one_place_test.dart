import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart';
import '../helpers/dart_sources.dart';

/// 🚨A RECORD OF THE LAST FEW IS CUT THROUGH `keepTheNewest` ·
/// `cutToTheNewest` (lib/src/core/the_newest_kept.dart), never by its own
/// `if (x.length > room) x.removeAt(0)` — twelve records cut themselves so
/// (card push-every-hot-path-to-the-gpus-limit, 12-03): the debug window's,
/// a text field's steps back, a screen's lays.
///
/// ⛔A SOURCE SCAN, because a record cut its own way and one cut through
/// the helper keep the same values: no behaviour test tells a copy apart.
void main() {
  test('no code cuts a record of the last few its own way', () {
    final hits = <String>[];
    for (final file in dartFilesUnder('lib')) {
      final path = file.path.replaceAll(r'\', '/');
      if (path.endsWith('lib/src/core/the_newest_kept.dart')) {
        continue;
      }
      for (final line in _ownCuts(file.readAsStringSync())) {
        hits.add('$path:$line');
      }
    }
    expect(
      hits,
      isEmpty,
      reason: 'keep it with `keepTheNewest`, cut it with `cutToTheNewest`',
    );
  });

  test('the scan sees a planted cut, and not one in a comment, a queue '
      'taken from its front or a stack cut by a count of its own', () {
    const planted = '''
list.add(value);
if (list.length > room) {
  list.removeAt(0);
}
// if (gone.length > room) { gone.removeAt(0); }
if (_gaps.length == 8) {
  _gaps.removeAt(0);
}
window.removeRange(0, window.length - frames);
final first = queue.removeAt(0);
stack.removeRange(0, fallen);
if (_held.length > room) _held.removeAt(0);
''';
    expect(_ownCuts(planted), [2, 6, 9, 12]);
  });
}

/// The lines of [source] where a list is cut to its newest by hand: its
/// front let go once its length passes a room, or the range before its
/// newest taken out.
List<int> _ownCuts(String source) {
  final code = withoutComments(source);
  final cuts = [
    RegExp(
      r'\.length\s*(?:>|==|>=)\s*[\w.]+\s*\)\s*\{?\s*'
      r'[\w.]+\.removeAt\(0\)',
    ),
    RegExp(r'\.removeRange\(\s*0\s*,\s*[\w.]+\.length\s*-'),
  ];
  return [
    for (final cut in cuts)
      for (final found in cut.allMatches(code))
        '\n'.allMatches(code.substring(0, found.start)).length + 1,
  ]..sort();
}
