// EVERY PAINTER'S INPUTS ARE ONE VALUE. A changed input repaints; a
// rebuilt-but-equal painter does not; and an input declared to compare by
// IDENTITY repaints even for an equal-by-value instance — the three
// questions `props` answers, asked here of the real painters.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/camera/camera_frame_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/outline_in_hand.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_beat_lines.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_ruler_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';

const _size = CanvasSize(width: 100, height: 100);

CameraFramePainter _camera({double dim = 0.5}) =>
    CameraFramePainter(
      pose: CameraPose(center: CanvasPoint(x: 10, y: 10)),
      cameraFrameSize: _size,
      viewport: CanvasViewport(),
      dimOpacity: dim,
      outlineColor: const Color(0xFF00FF00),
    );

TimelineGridSheetPainter _sheet({
  double cell = 8,
  int fps = 24,
  Color activeRow = const Color(0xFF303030),
}) => TimelineGridSheetPainter(
  frameCellExtent: cell,
  framesPerSecond: fps,
  colorScheme: const ColorScheme.light(),
  ground: const Color(0xFF202020),
  // A FRESH list every call, as every grid build hands one over.
  rows: TimelineGridRows([
    (extent: 28, ground: const Color(0xFF202020)),
    (extent: 28, ground: activeRow),
  ]),
);

SelectionAntsPainter _ants(
  List<CanvasSelectionShape> shapes, {
  List<List<CanvasPoint>> trails = const <List<CanvasPoint>>[],
}) => SelectionAntsPainter(
  repaint: const AlwaysStoppedAnimation<double>(0),
  viewport: CanvasViewport(),
  committed: null,
  screenOffset: Offset.zero,
  outlines: [
    for (final shape in shapes)
      OutlineInHand.of(shape, const Rect.fromLTWH(-100, -100, 300, 300))!,
  ],
  openTrails: trails,
);

void main() {
  group('a changed prop repaints, an equal one does not', () {
    test('CameraFramePainter', () {
      final old = _camera();
      expect(_camera().shouldRepaint(old), isFalse);
      expect(_camera(dim: 0.6).shouldRepaint(old), isTrue);
    });

    test('TimelineGridSheetPainter', () {
      final old = _sheet();
      expect(_sheet().shouldRepaint(old), isFalse);
      expect(_sheet(cell: 9).shouldRepaint(old), isTrue);
      expect(_sheet(fps: 30).shouldRepaint(old), isTrue);
      // I-44: the rows are a VALUE — the grid rebuilds its area for reasons
      // that move no ground (a row window sliding), and a list compared by
      // identity would re-record the content-long sheet every time. A
      // ground that did move repaints.
      expect(
        _sheet(activeRow: const Color(0xFF404040)).shouldRepaint(old),
        isTrue,
      );
    });
  });

  group('a painter with ONE input still declares it', () {
    TimelineFrameRulerPainter ruler({int playbackFrameCount = 30}) =>
        TimelineFrameRulerPainter(
          scale: TimelineRulerScale(
            frameStartIndex: 0,
            frameEndIndexExclusive: 30,
            playbackFrameCount: playbackFrameCount,
            leadingFrameSpacer: 0,
            axis: Axis.horizontal,
            crossExtent: TimelineGridMetrics.defaults.layerRowHeight,
            metrics: TimelineGridMetrics.defaults,
            colorScheme: const ColorScheme.light(),
            face: const TextStyle(),
            numberType: TimelineFrameRulerPainter.numberType,
            secondsFontSize: 9,
          ),
        );

    test(
      'TimelineFrameRulerPainter: a rebuilt equal scale does not repaint',
      () {
        final old = ruler();
        expect(ruler().shouldRepaint(old), isFalse);
        expect(ruler(playbackFrameCount: 20).shouldRepaint(old), isTrue);
      },
    );
  });

  group('an identity-declared prop repaints for an equal-by-value one', () {
    test('BitmapSurfacePainter: two surfaces of the same shape', () {
      // THE LAW `ByIdentity` EXISTS FOR: these two surfaces hold the same
      // (empty) tiles and would compare EQUAL by value, which is exactly
      // the megabytes-per-pointer-move comparison the painter refuses.
      final surface = BitmapSurface(canvasSize: _size);
      final twin = BitmapSurface(canvasSize: _size);
      expect(
        BitmapSurfacePainter(
          surface: surface,
        ).shouldRepaint(BitmapSurfacePainter(surface: surface)),
        isFalse,
      );
      expect(
        BitmapSurfacePainter(
          surface: twin,
        ).shouldRepaint(BitmapSurfacePainter(surface: surface)),
        isTrue,
      );
      // And a plain value prop beside it still decides on its own.
      expect(
        BitmapSurfacePainter(
          surface: surface,
          showTransparentBackground: false,
        ).shouldRepaint(BitmapSurfacePainter(surface: surface)),
        isTrue,
      );
    });
  });

  group('a list-declared prop compares element-wise', () {
    test('SelectionAntsPainter: a rebuilt marquee list is the same input', () {
      final shape = CanvasSelectionShape.rect(
        left: 0,
        top: 0,
        right: 10,
        bottom: 10,
      );
      final old = _ants(<CanvasSelectionShape>[shape]);
      expect(_ants(<CanvasSelectionShape>[shape]).shouldRepaint(old), isFalse);
      expect(_ants(const <CanvasSelectionShape>[]).shouldRepaint(old), isTrue);
    });

    // A trail and every copy a guide makes of it (I-69-Q6): the copies are
    // compared each as it is, so the same trails in a rebuilt list are the
    // same input, and a trail that moved — or one more copy — is not.
    test('SelectionAntsPainter: open trails, each by identity', () {
      final line = [CanvasPoint(x: 1, y: 2), CanvasPoint(x: 30, y: 2)];
      final mirror = [CanvasPoint(x: 99, y: 2), CanvasPoint(x: 70, y: 2)];
      final old = _ants(const [], trails: [line, mirror]);
      expect(
        _ants(const [], trails: [line, mirror]).shouldRepaint(old),
        isFalse,
      );
      expect(
        _ants(const [], trails: [line, [...mirror]]).shouldRepaint(old),
        isTrue,
        reason: 'a fresh trail is a pointer sample that moved',
      );
      expect(_ants(const [], trails: [line]).shouldRepaint(old), isTrue);
    });

    // The handle in hand is drawn another colour (F-586): the same box
    // with another point in hand is another picture.
    test('SelectionAntsPainter: the handles in hand', () {
      SelectionAntsPainter box(List<int> inHand) => SelectionAntsPainter(
        repaint: const AlwaysStoppedAnimation<double>(0),
        viewport: CanvasViewport(),
        committed: null,
        screenOffset: Offset.zero,
        openTrails: const [],
        transformChrome: const (
          box: <Offset>[],
          handles: [Offset(10, 10), Offset(30, 10)],
          anchor: null,
        ),
        handlesInHand: inHand,
      );
      final old = box([0]);
      expect(box([0]).shouldRepaint(old), isFalse);
      expect(box([1]).shouldRepaint(old), isTrue);
      expect(box(const []).shouldRepaint(old), isTrue);
    });
  });
}
