import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show StackedQuad, stackCornersOf;
import 'package:anicel/src/ui/canvas/stage_planes_painter.dart';
import 'package:anicel/src/ui/playback/stage_plane_parts.dart';

/// The stage's floor must clip to its own box, and the reason is memory
/// rather than appearance.
///
/// 🚨 Seen through the camera the floor is laid through the view, so on the
/// box it reaches as far as the view takes the camera's frame. Measured
/// when the editing canvas's pasteboard was laid by Flutter so — three
/// canvas widths and heights today, 7020 x 4962 units at the default cut
/// size (five, 11700 x 8270, when the figures below were measured; the
/// showing margin went at F-114) — a `CustomPaint` clips nothing, so the
/// display list's BOUNDS were that whole quad, and the engine sizes a
/// raster cache entry from bounds x transform:
///
///     369 MiB  x  zoom²  x  dpr²
///
/// ⚠️ The constant is the CUT canvas (`defaultCutCanvasSize`, 2340 x
/// 1654), not the camera's 1920 x 1080 — this painter is handed
/// `widget.canvasSize`. The camera size gives 197.75 MiB and misses by a
/// factor of two; with dpr since measured at 1.0, the corrected figure
/// lands within 5% of both real-app readings.
///
/// Measured on the real app: the picture cache reached ~1 GB on an EMPTY
/// project, tracked zoom² exactly, and fell off a cliff where the
/// allocation finally failed. Closing one panel that mounts a
/// `BrushCanvasPanel` gave back 369 MB.
///
/// ⚠️ **A pixel test cannot see this.** Everything past the box is
/// composited away either way, so a screenshot is identical before and
/// after — which is exactly why it survived so long. The assertion has to
/// be about what the painter RECORDS, so this drives it with a spy canvas
/// and asks two things: that the clip is pushed before anything is drawn,
/// and that a plane it draws genuinely reaches past the box. The second is
/// the anti-vacuity half: if the planes already fitted, the clip would be
/// decoration and this test would prove nothing.
///
/// ↩️The planes were a path of the view's corners until they took the
/// view's transform (stage-planes-are-not-pan-snapped, 2026-10-23), so the
/// spy follows the transform to see where each rect lands.
class _SpyCanvas implements Canvas {
  final List<String> ops = <String>[];
  Rect? clip;

  /// Each rect drawn, in the space it was drawn in.
  final List<Rect> rects = <Rect>[];

  /// Each rect drawn, where it lands on the box.
  final List<Rect> landed = <Rect>[];
  final _saved = <Matrix4>[];
  var _transform = Matrix4.identity();

  @override
  void save() {
    ops.add('save');
    _saved.add(_transform.clone());
  }

  @override
  void restore() {
    ops.add('restore');
    _transform = _saved.removeLast();
  }

  @override
  void translate(double dx, double dy) =>
      _transform = _transform.multiplied(Matrix4.translationValues(dx, dy, 0));

  @override
  void scale(double sx, [double? sy]) => _transform = _transform.multiplied(
    Matrix4.diagonal3Values(sx, sy ?? sx, 1),
  );

  @override
  void rotate(double radians) =>
      _transform = _transform.multiplied(Matrix4.rotationZ(radians));

  @override
  void transform(Float64List matrix4) =>
      _transform = _transform.multiplied(Matrix4.fromFloat64List(matrix4));

  @override
  Float64List getTransform() => Float64List.fromList(_transform.storage);

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {
    ops.add('clipRect');
    clip ??= rect;
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    ops.add('drawRect');
    rects.add(rect);
    landed.add(MatrixUtils.transformRect(_transform, rect));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    ops.add(invocation.memberName.toString());
    return null;
  }
}

void main() {
  testWidgets('the stage\'s floor clips to its own box before drawing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();

    expect(
      [
        for (final paint in tester.widgetList<CustomPaint>(
          find.byType(CustomPaint),
        ))
          if (paint.painter case final StageFloorPainter floor) floor,
      ],
      isNotEmpty,
      reason: 'LIVENESS: the workspace\'s canvas panels lay the floor',
    );

    // A box much smaller than the camera's frame through a view zoomed in,
    // which is the situation on screen: the panel is a few hundred logical
    // pixels and the frame thousands of canvas units across.
    const box = Size(400, 300);
    final painters = [
      for (final none in [false, true])
        StageFloorPainter(
          backdrop: (color: const Color(0xFF2040C0), none: none),
          camera: (
            frameSize: const CanvasSize(width: 1920, height: 1080),
            viewport: CanvasViewport(zoom: 2, panX: -300, panY: -200),
          ),
        ),
    ];

    var laidOnTheCanvas = 0;
    for (final painter in painters) {
      final spy = _SpyCanvas();
      painter.paint(spy, box);

      expect(
        spy.clip,
        Offset.zero & box,
        reason:
            '$painter recorded a display list whose bounds are the whole '
            'pasteboard. The engine sizes a raster cache entry from those '
            'bounds times the transform, which measured at hundreds of MB '
            'for one drawPath.\nOps: ${spy.ops}',
      );

      final firstClip = spy.ops.indexOf('clipRect');
      final firstDraw = spy.ops.indexWhere((op) => op.startsWith('draw'));
      expect(
        firstClip,
        lessThan(firstDraw),
        reason: 'the clip has to be pushed before anything is recorded',
      );

      // The anti-vacuity half, where a plane is laid on the canvas at all
      // — the letterbox is the box itself.
      final onTheCanvas = spy.landed.where(
        (rect) => rect != Offset.zero & box,
      );
      if (onTheCanvas.isNotEmpty) {
        laidOnTheCanvas += 1;
        expect(
          onTheCanvas.any(
            (rect) =>
                rect.left < 0 ||
                rect.top < 0 ||
                rect.right > box.width ||
                rect.bottom > box.height,
          ),
          isTrue,
          reason:
              'every plane already fitted inside the box, so the clip above '
              'is not what makes the bounds small and this test is not '
              'measuring anything. Landed: $onTheCanvas vs box: $box',
        );
      }
    }
    expect(
      laidOnTheCanvas,
      greaterThan(0),
      reason: 'LIVENESS: the floor lays the camera\'s frame, or the '
          'anti-vacuity half above measured nothing',
    );
  });

  /// 🚨I-109: the pasteboard's plane stops where ink stops — at the wall
  /// of the size in use, and at the paper when it is off (F-114's one
  /// wall: 「법 나뉘어져있는거같으니 통일」).
  test('the pasteboard plane reaches the wall of the size in use', () {
    const canvasSize = CanvasSize(width: 400, height: 200);
    for (final reach in PasteboardReach.values) {
      final parts = stagePlaneParts(
        (
          pasteboard: (color: const Color(0xFF808080), none: false),
          reach: reach,
          paperNone: false,
        ),
        (
          canvasSize: canvasSize,
          shot: null,
          view: CanvasViewport(),
          devicePixelRatio: 1,
        ),
      );
      expect(
        [
          for (final part in parts)
            if (part case StackedQuad(:final corners, :final landing))
              (corners, landing),
        ],
        [
          (
            stackCornersOf(canvasSize.pasteboardAt(reach).rect),
            PictureLanding.fitted,
          ),
        ],
        reason: '$reach',
      );
    }
  });
}
