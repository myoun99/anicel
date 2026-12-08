import 'package:flutter_test/flutter_test.dart';

import '../../tool/source_brackets.dart';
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
    final open = at + name.length - 1;
    final viewport = namedArgument(source, open, 'viewportHeight');
    final content = namedArgument(source, open, 'contentHeight');
    if (viewport != null && content != null) {
      bars.add((viewport: viewport, content: content));
    }
  }
  return bars;
}
