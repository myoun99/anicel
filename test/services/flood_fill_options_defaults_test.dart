// THE FILL'S DEFAULT KNOBS — what the Tool Settings panel starts from.
//
// The mutation campaign (2026-09-03) flipped the anti-alias default and
// nothing noticed: no test asked what a fresh FloodFillOptions holds.
// This pin does, for every knob at once.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection.dart';

void main() {
  test('a fresh FloodFillOptions holds the panel defaults', () {
    const options = FloodFillOptions();
    expect(options.tolerance, 32);
    expect(options.expandPx, 1);
    expect(
      options.antiAlias,
      isFalse,
      reason: '🗣️F-687 (유저 2026-12-10): 「채우기 도구들이나 선택도구의 '
          '안티앨리어스 기본값 없음으로」',
    );
    expect(options.gapClosePx, 0);
    expect(options.extendBeyondCanvas, isFalse);
  });

  test('a fresh selection edge is aliased, as a fresh fill is (F-687)', () {
    expect(SelectionMaskOptions.none.antiAlias, isFalse);
  });
}
