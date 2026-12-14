import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/convex_clip.dart' show convexContains;
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/camera_projection_matrix.dart';
import 'package:anicel/src/services/viewport_transform_matrix.dart';
import 'package:anicel/src/ui/playback/camera_shot.dart';

/// 🚨A RUN IS CUT ON WHOLE PIXELS (playback-picture-is-not-the-canvas-picture,
/// 유저 10-13: 「배율따라서 끝에 흰 선」).
///
/// The canvas draws its own edge — a pixel it covers in part is its to draw,
/// by the display law — so the cut a run is seen through lies past it: out
/// to the whole device pixels around the outline, cut hard; a turned
/// outline, which has no whole pixels to grow to, a pixel's diagonal out
/// and still anti-aliased. `a_run_draws_the_picture_the_canvas_draws_test`
/// holds the screens that read it to the canvas standing still.
void main() {
  test('a level outline goes out to the whole pixels around it, cut hard', () {
    // At 1.25 its corners are device (0.125, 0.25) and (59.875, 37.875):
    // each inside a pixel.
    final (:corners, :behavior) = shotClipOnScreen(
      const [
        Offset(0.1, 0.2),
        Offset(47.9, 0.2),
        Offset(47.9, 30.3),
        Offset(0.1, 30.3),
      ],
      1.25,
      edgeBlended: true,
    );

    expect(corners, const [
      Offset.zero,
      Offset(48, 0),
      Offset(48, 30.4),
      Offset(0, 30.4),
    ]);
    expect(behavior, Clip.hardEdge);
  });

  test('an outline already on whole pixels is cut where it lies', () {
    // Device (5, 1) and (60, 38).
    const whole = [
      Offset(4, 0.8),
      Offset(48, 0.8),
      Offset(48, 30.4),
      Offset(4, 30.4),
    ];

    expect(shotClipOnScreen(whole, 1.25, edgeBlended: true).corners, whole);
    expect(shotClipOnScreen(whole, 1.25, edgeBlended: false).corners, whole);
  });

  test('🔬1110\'s CI: an outline whose picture\'s edge is not blended is cut '
      'where the pixel centres say, as its last texel is — at 125% the '
      'camera at rest takes no column past the canvas', () {
    // At 1.25 its corners are device (0.125, 0.25) and (59.875, 37.875):
    // the pixels whose centres lie inside, 0 to 59 across and 0 to 37 down.
    expect(
      shotClipOnScreen(
        const [
          Offset(0.1, 0.2),
          Offset(47.9, 0.2),
          Offset(47.9, 30.3),
          Offset(0.1, 30.3),
        ],
        1.25,
        edgeBlended: false,
      ).corners,
      const [Offset.zero, Offset(48, 0), Offset(48, 30.4), Offset(0, 30.4)],
    );

    const canvasSize = CanvasSize(width: 300, height: 190);
    final view = CanvasViewport(zoom: 1);
    final atRest = CameraPose(center: CanvasPoint(x: 150, y: 95));
    final shot = (
      pose: atRest,
      frameSize: canvasSize,
      frameView: viewportAfter(
        view,
        cameraProjectionMatrix(atRest, canvasSize),
      ),
      landing: PictureLanding.fitted,
    );
    // Fitted, the picture is moved an eighth of a pixel by the snap's
    // phase: its right edge at device 375.125, its last column 374.
    final cut = cutToOnScreen(shotOutlines(view, shot, canvasSize), 1.25)!;
    expect(cut.corners[2].dx * 1.25, 375, reason: 'not 376: none past it');
    expect(cut.corners[2].dy * 1.25, 238, reason: 'its foot row\'s centre in');
  });

  test('🗣️F-695: a camera\'s frame goes in to the whole pixels within it on '
      'the sides that lie inside the canvas — a window, nothing past it — '
      'and out on the others, as a shot does', () {
    // At 1.25 its corners are device (0.125, 0.25) and (59.875, 37.875).
    const frame = [
      Offset(0.1, 0.2),
      Offset(47.9, 0.2),
      Offset(47.9, 30.3),
      Offset(0.1, 30.3),
    ];

    expect(
      frameClipOnScreen(
        frame,
        1.25,
        inside: const [false, true, false, true],
        edgeBlended: true,
      ),
      const [
        Offset(0.8, 0),
        Offset(47.2, 0),
        Offset(47.2, 30.4),
        Offset(0.8, 30.4),
      ],
      reason: 'the right and the left in, the top and the bottom out',
    );
    expect(
      frameClipOnScreen(
        frame,
        1.25,
        inside: List.filled(4, false),
        edgeBlended: true,
      ),
      shotClipOnScreen(frame, 1.25, edgeBlended: true).corners,
      reason: 'a frame on the canvas\'s edge, or past it, cut as a shot is',
    );
  });

  test('🗣️F-695: a camera\'s frame is cut in on a side that lies inside '
      'the canvas, and out on one that shares the canvas\'s edge pixel — '
      'the canvas\'s own edge, whose pixel is the picture\'s', () {
    const canvasSize = CanvasSize(width: 300, height: 190);
    const ratio = 1.25;
    final view = CanvasViewport(zoom: 0.3);
    // A device pixel on the canvas.
    const pixel = 1 / (0.3 * ratio);
    // Where the frame lands on the screen, its sides between device pixels.
    const frame = [
      Offset(0.1, 0.2),
      Offset(47.9, 0.2),
      Offset(47.9, 30.3),
      Offset(0.1, 30.3),
    ];
    // The camera the canvas's size, moved [left] of the middle: its left
    // side past the canvas, its right [left] inside it.
    List<Offset> cutOf(double left) {
      final pose = CameraPose(center: CanvasPoint(x: 150 - left, y: 95));
      final shot = (
        pose: pose,
        frameSize: canvasSize,
        frameView: viewportAfter(
          view,
          cameraProjectionMatrix(pose, canvasSize),
        ),
        landing: PictureLanding.smooth,
      );
      return cameraFrameOutline(view, shot, canvasSize).cut!(frame, ratio);
    }

    final out = shotClipOnScreen(frame, ratio, edgeBlended: true).corners;
    expect(cutOf(0), out, reason: 'at rest, on the canvas\'s edges: out');
    expect(
      cutOf(0.3 * pixel),
      out,
      reason: 'a side within a pixel of the canvas\'s edge is its edge',
    );
    final inOnTheRight = cutOf(4 * pixel);
    expect(
      inOnTheRight[1].dx,
      lessThan(out[1].dx),
      reason: 'a side inside the canvas is cut in',
    );
    expect(
      [inOnTheRight[0], inOnTheRight[3]],
      [out[0], out[3]],
      reason: 'and the sides past the canvas or on its edge, out',
    );
  });

  test('a turned outline goes out a pixel\'s diagonal, anti-aliased', () {
    // |x − 5| + |y − 5| ≤ 4 at ratio 2: each edge out by √2 / 2 — to ≤ 5.
    final (:corners, :behavior) = shotClipOnScreen(
      const [Offset(5, 1), Offset(9, 5), Offset(5, 9), Offset(1, 5)],
      2,
      edgeBlended: false,
    );

    expect(behavior, Clip.antiAlias);
    expect(convexContains(corners, const Offset(5, 0.01)), isTrue);
    expect(convexContains(corners, const Offset(5, -0.01)), isFalse);
    expect(convexContains(corners, const Offset(2.51, 2.51)), isTrue);
    expect(convexContains(corners, const Offset(2.49, 2.49)), isFalse);
  });
}
