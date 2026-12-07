import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨A ROW BAR IS TOLD THE ROWS, NOT THE VIEW.
///
/// 🗣️F-659 (유저 2026-12-06): 「콘티패널의 콘티레이어 fx펼쳐서 변형같은거
/// 펼치면 콘티패널 세로스크롤바 고장남. 또 무슨 사본이 존재하는건지」 — the
/// conte panel handed [TimelineVerticalScrollbarRail] the view's height as
/// the rows' height. The bar looks at the scroll again only when it is
/// built, and it is built again when what it is told changes: rows grown
/// under a still scroll left it a full lane that scrolled nothing, while
/// the timeline, told its rows, followed them.
///
/// Both panels pass the bar alike now (the conte panel ↔ timeline pin,
/// `the_conte_panels_row_bar_answers_its_rows_as_the_timelines_does_test`);
/// this holds every bar to it: none is told one height twice.
void main() {
  test('no row bar is told the view\'s height as its rows\'', () {
    final told = <String>[];
    for (final file in dartFilesUnder('lib')) {
      for (final (:viewport, :content) in _barsIn(file.readAsStringSync())) {
        if (viewport == content) {
          told.add('${file.path}: viewportHeight and contentHeight are '
              'both `$viewport`');
        }
      }
    }
    expect(told, isEmpty);
  });

  test('the scan sees a bar told one height twice, and one told two', () {
    const planted = '''
final a = TimelineVerticalScrollbarRail(
  controller: c,
  viewportHeight: view,
  contentHeight: view,
);
final b = TimelineVerticalScrollbarRail(
  controller: c,
  viewportHeight: math.max(view, 1),
  contentHeight: rows.total,
);
''';
    expect(_barsIn(planted), [
      (viewport: 'view', content: 'view'),
      (viewport: 'math.max(view, 1)', content: 'rows.total'),
    ]);
  });
}

/// Every [TimelineVerticalScrollbarRail] [source] builds, by what it is
/// told the view and the rows are — its own declaration left out.
List<({String viewport, String content})> _barsIn(String source) {
  const name = 'TimelineVerticalScrollbarRail(';
  final bars = <({String viewport, String content})>[];
  for (var at = source.indexOf(name); at >= 0;
      at = source.indexOf(name, at + name.length)) {
    final args = _argumentsFrom(source, at + name.length);
    final viewport = args['viewportHeight'];
    final content = args['contentHeight'];
    if (viewport != null && content != null) {
      bars.add((viewport: viewport, content: content));
    }
  }
  return bars;
}

/// The named arguments of the call whose list opens just before [start],
/// each by its expression — split at the commas that stand outside every
/// bracket.
Map<String, String> _argumentsFrom(String source, int start) {
  final args = <String, String>{};
  var depth = 0;
  var from = start;
  void take(int end) {
    final arg = source.substring(from, end).trim();
    final colon = arg.indexOf(':');
    if (colon > 0) {
      args[arg.substring(0, colon).trim()] = arg.substring(colon + 1).trim();
    }
  }

  for (var i = start; i < source.length; i += 1) {
    final char = source[i];
    if ('([{'.contains(char)) {
      depth += 1;
    } else if (')]}'.contains(char)) {
      if (depth == 0) {
        take(i);
        break;
      }
      depth -= 1;
    } else if (char == ',' && depth == 0) {
      take(i);
      from = i + 1;
    }
  }
  return args;
}
