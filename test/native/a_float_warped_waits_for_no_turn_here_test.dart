// The first warp compiles the stamp landing's kernels: tens of seconds on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/native/app_gpu_engine.dart' show appGpuEngine;
import 'package:anicel/src/services/canvas_selection.dart'
    show meshRestGrid, stampRectOf, transformStampDab, transformStampDabMesh;
import 'package:anicel/src/services/selection_affine.dart';

/// 🚨A FLOAT WARPED WAITS FOR NO TURN OF THE ENGINE'S THREAD HERE (H108,
/// card a-big-transform-freezes-and-the-canvas-stops-following,
/// 2026-11-30): its resample is handed back at once
/// (`EngineStampPictures.carried` · `.meshed` — rust `warped_unwaited`),
/// laid by a body handed the engine's thread, and what reads it reads what
/// that body laid.
///
/// ↩️Each step of a box over a frame range warped a float a row in one
/// turn of the UI's thread, and each waited there behind the landing the
/// float before it had handed the engine's thread — 🔬3.1 ms a float, up
/// to 61, the loop stopped up to 119 ms a step with seven floats (Surface
/// Pro 11, profile, S5_BA cut 352).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A picture whose every pixel says where in it it lies.
  BrushStampImage placed(int side) => BrushStampImage(
    id: 'placed',
    width: side,
    height: side,
    rgba: Uint8List.fromList([
      for (var y = 0; y < side; y += 1)
        for (var x = 0; x < side; x += 1) ...[x * 8, y * 8, 128, 255],
    ]),
  );

  final float = BrushDab(
    center: CanvasPoint(x: 100, y: 80),
    color: 0xFFFFFFFF,
    size: 24,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 0,
    stamp: placed(24),
  );

  // Turned and scaled: no move, every pixel a resample.
  final turned = SelectionAffine(
    pivot: float.center,
    sx: 1.3,
    sy: 0.9,
    rotationDegrees: 17,
  );
  final rest = meshRestGrid(stampRectOf(float)!, columns: 2, rows: 2);
  // One node dragged: a warp no affine makes.
  final bent = [
    for (var i = 0; i < rest.length; i += 1)
      if (i == 4) CanvasPoint(x: rest[i].x + 5, y: rest[i].y - 3) else rest[i],
  ];

  BrushDab turn() => transformStampDab(float, turned);
  BrushDab bend() => transformStampDabMesh(
    float,
    columns: 2,
    rows: 2,
    points: bent,
    base: stampRectOf(float),
  );

  test('🚨a float turned and a float bent are handed back with the engine\'s '
      'thread standing still, and read as their bodies lay them', () async {
    // ⛔premise: the kernels compiled, and what each warp lays read — the
    // engine's thread's work, which stands still below.
    final (turnedOnce, bentOnce) = (turn(), bend());
    final turnedPixels = turnedOnce.stamp!.rgba;
    final bentPixels = bentOnce.stamp!.rgba;
    expect(
      turnedPixels.any((byte) => byte != 0),
      isTrue,
      reason: '⛔CONTROL: the turn lays the picture',
    );
    expect(bentPixels.any((byte) => byte != 0), isTrue);
    await appGpuEngine.done();
    appGpuEngine.debugStandStill(const Duration(seconds: 2));
    final asked = Stopwatch()..start();

    final (turnedStanding, bentStanding) = (turn(), bend());

    expect(
      asked.elapsed,
      lessThan(const Duration(seconds: 1)),
      reason: 'a turn of the engine\'s thread waited for',
    );
    // Read behind the stand and the warps' bodies: what they laid.
    expect(turnedStanding.stamp!.rgba, turnedPixels);
    expect(bentStanding.stamp!.rgba, bentPixels);
    await appGpuEngine.done();
  });
}
