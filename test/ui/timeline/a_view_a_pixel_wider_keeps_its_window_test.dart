import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/timeline/timeline_frame_window.dart';

/// A VIEW A PIXEL WIDER KEEPS ITS WINDOW (storyboard-strips-build-on-every-
/// view-pixel, 2026-10-30): a window reaches whole spans, so a breadth
/// moves it only where it crosses one — as an offset moves its bucket.
///
/// ↩️It reached the view's last cell and the overscan past it, so every
/// cell of a rail splitter's drag moved its end, and the storyboard's
/// strips, built for the window, were built again on every pixel (273
/// widgets a step on the default project; 162 after — the grid's frame
/// around the rows).
void main() {
  const cell = 6.0;
  const bucket = 3;
  final span = timelineFrameWindowSpanFor(cell);

  ({int startIndex, int endIndexExclusive}) windowAt(double view) =>
      timelineFrameWindowFor(
        bucket: bucket,
        cellExtent: cell,
        viewportExtent: view,
      );

  test('a window ends on the edge of the span its view and overscan end '
      'in', () {
    expect(span, 86, reason: '⛔전제: 512px of six-pixel cells');
    for (var view = 1.0; view <= 2000; view += 1) {
      // Every cell the view can reveal from anywhere in the bucket, and the
      // overscan past them.
      final reached =
          (bucket + 1) * span +
          (view / cell).ceil() +
          timelineFrameWindowOverscanCells;
      final end = windowAt(view).endIndexExclusive;
      expect(end % span, 0, reason: 'a ${view}px view ends on a span');
      expect(
        end,
        greaterThanOrEqualTo(reached),
        reason: 'a ${view}px view reaches every cell it can show',
      );
      expect(
        end,
        lessThan(reached + span),
        reason: 'a ${view}px view reaches no span past the one it ends in',
      );
    }
  });

  // What a piece built for the window is built by: the window itself
  // (`SlicedListenableBuilder`), so a breadth that keeps it builds nothing.
  test('two thousand breadths give a window a span of them', () {
    final windows = {
      for (var view = 1.0; view <= 2000; view += 1) windowAt(view),
    };
    // ↩️334, one a cell.
    expect(windows.length, lessThanOrEqualTo(2000 ~/ (span * cell) + 2));
    expect(windows.length, greaterThan(1), reason: 'CONTROL: breadths move it');
  });
}
