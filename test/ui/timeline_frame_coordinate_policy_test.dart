import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/layout/device_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_coordinate_policy.dart';

void main() {
  group('timelineFrameEdgeOnTheGrid — where a block\'s edge is painted', () {
    test('from a device pixel a cell up, on the nearest device pixel', () {
      // 3 at 1.25 is 3.75 device px: on 4.
      expect(
        timelineFrameEdgeOnTheGrid(3, 1, const DeviceGrid(1.25)) * 1.25,
        closeTo(4, 1e-9),
      );
      // 15 at 1.5 is 22.5: on 23, the nearest away from naught.
      expect(
        timelineFrameEdgeOnTheGrid(15, 5, const DeviceGrid(1.5)) * 1.5,
        closeTo(23, 1e-9),
      );
      // A cell of exactly one device pixel is one: 0.75 at 2 is 1.5 — on 2.
      expect(
        timelineFrameEdgeOnTheGrid(0.75, 0.5, const DeviceGrid(2)) * 2,
        closeTo(2, 1e-9),
      );
    });

    test('🗣️F-220: under a device pixel a cell is left where it falls', () {
      expect(timelineFrameEdgeOnTheGrid(1.5, 0.5, const DeviceGrid(1.25)), 1.5);
      expect(timelineFrameEdgeOnTheGrid(0.3, 0.4, const DeviceGrid(2)), 0.3);
    });
  });

  group('frameIndexFromLocalX', () {
    test('local x converts to frame index without scroll', () {
      expect(
        frameIndexFromLocalX(
          localX: 0,
          horizontalScrollOffset: 0,
          frameCellWidth: 48,
          visibleFrameCount: 10,
        ),
        0,
      );
      expect(
        frameIndexFromLocalX(
          localX: 47.9,
          horizontalScrollOffset: 0,
          frameCellWidth: 48,
          visibleFrameCount: 10,
        ),
        0,
      );
      expect(
        frameIndexFromLocalX(
          localX: 48,
          horizontalScrollOffset: 0,
          frameCellWidth: 48,
          visibleFrameCount: 10,
        ),
        1,
      );
    });

    test('local x converts to frame index with horizontal scroll', () {
      expect(
        frameIndexFromLocalX(
          localX: 0,
          horizontalScrollOffset: 96,
          frameCellWidth: 48,
          visibleFrameCount: 10,
        ),
        2,
      );
    });

    test('frame index clamps below zero', () {
      expect(
        frameIndexFromLocalX(
          localX: -100,
          horizontalScrollOffset: 0,
          frameCellWidth: 48,
          visibleFrameCount: 10,
        ),
        0,
      );
    });

    test('frame index clamps above visible count', () {
      expect(
        frameIndexFromLocalX(
          localX: 10000,
          horizontalScrollOffset: 0,
          frameCellWidth: 48,
          visibleFrameCount: 10,
        ),
        9,
      );
    });

    test('empty visible frame count returns null', () {
      expect(
        frameIndexFromLocalX(
          localX: 0,
          horizontalScrollOffset: 0,
          frameCellWidth: 48,
          visibleFrameCount: 0,
        ),
        isNull,
      );
    });

    test('invalid cell width returns null', () {
      expect(
        frameIndexFromLocalX(
          localX: 0,
          horizontalScrollOffset: 0,
          frameCellWidth: 0,
          visibleFrameCount: 10,
        ),
        isNull,
      );
    });
  });

  group('clampFrameIndex', () {
    test('clamps below zero', () {
      expect(clampFrameIndex(frameIndex: -1, visibleFrameCount: 10), 0);
    });

    test('clamps above visible count', () {
      expect(clampFrameIndex(frameIndex: 99, visibleFrameCount: 10), 9);
    });

    test('returns null for empty visible frame count', () {
      expect(clampFrameIndex(frameIndex: 0, visibleFrameCount: 0), isNull);
    });
  });

  group('frameVisibleX', () {
    test('converts frame index to visible x position', () {
      expect(
        frameVisibleX(
          frameIndex: 20,
          frameStartIndex: 18,
          frameCellWidth: 48,
          leadingFrameSpacerWidth: 96,
        ),
        192,
      );
    });
  });

  group('frameRangeVisibleWidth', () {
    test('converts positive frame range to visible width', () {
      expect(
        frameRangeVisibleWidth(
          startFrameIndex: 10,
          endFrameIndexExclusive: 13,
          frameCellWidth: 48,
        ),
        144,
      );
    });

    test('returns zero for empty or inverted frame ranges', () {
      expect(
        frameRangeVisibleWidth(
          startFrameIndex: 10,
          endFrameIndexExclusive: 10,
          frameCellWidth: 48,
        ),
        0,
      );
      expect(
        frameRangeVisibleWidth(
          startFrameIndex: 13,
          endFrameIndexExclusive: 10,
          frameCellWidth: 48,
        ),
        0,
      );
    });
  });
}
