import 'package:anicel/src/ui/brush/brush_library_columns.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-723 (유저 2026-12-19): 「지금 브러시 그룹쪽 쓸데없이 공간 차지하니까
/// 줄어들면 공간줄어들고 … 브러시 프리뷰쪽 영역도 마찬가지로 줄어들고」 — the
/// rail and the list give way together, by one law.
void main() {
  const rail = (wants: 128.0, least: 31.0);
  const list = (wants: 138.0, least: 39.0);
  double railAt(double width) =>
      brushRailWidthIn(width, rail: rail, list: list);

  test('a body that holds what both want gives the rail that, and the list '
      'every pixel more', () {
    for (final width in const [266.0, 267.0, 400.0, 1000.0]) {
      expect(railAt(width), rail.wants, reason: 'in $width');
    }
  });

  test('🚨narrower, both give way at every pixel, and both stand at their '
      'least at the same width', () {
    const least = 31.0 + 39.0;
    for (var width = 265.0; width >= least; width -= 1) {
      final wider = railAt(width + 1);
      final here = railAt(width);
      expect(here, lessThan(wider), reason: 'the rail at $width');
      expect(
        width - here,
        lessThan(width + 1 - wider),
        reason: 'the list at $width',
      );
    }
    expect(railAt(least), closeTo(rail.least, 1e-9));
    expect(railAt(least - 30), rail.least, reason: 'and no less');
  });

  test('🚨F-726: a list that has nothing to give — bare tips — leaves the '
      'rail where it stands for as long as the body holds the two', () {
    const tips = (wants: 39.0, least: 39.0);
    double beside(double width) =>
        brushRailWidthIn(width, rail: rail, list: tips);
    for (var width = 167.0; width <= 420; width += 1) {
      expect(beside(width), rail.wants, reason: 'in $width');
    }
    // Under that the rail alone gives, a pixel for a pixel.
    expect(beside(166), 127);
    expect(beside(100), 61);
    expect(beside(70), rail.least);
  });

  test('no rail at all takes nothing, whatever the body', () {
    const none = (wants: 0.0, least: 0.0);
    for (final width in const [39.0, 80.0, 300.0]) {
      expect(brushRailWidthIn(width, rail: none, list: list), 0);
    }
  });
}
