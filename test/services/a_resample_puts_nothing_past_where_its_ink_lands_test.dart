import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/resample/resample_kernel.dart';
import 'package:anicel/src/services/resample/selection_resample.dart'
    show resampleSampling;
import 'package:anicel/src/services/stamp_carry.dart';

import '../helpers/window_of_the_whole.dart';

/// 🗣️H108 (a-big-transform-freezes-and-the-canvas-stops-following,
/// 2026-12-01): a float is resampled only where its ink lands — its ink,
/// grown by the farthest a read reaches (`GpuSampling.reach`), carried
/// through the warp ([StampCarry.landsWithin]) — and the commit lands that
/// window. That is a law only if the whole resample holds nothing past it
/// and the window holds the whole's own bytes:
///
///     whole[window] == narrowed   and   whole past the window == 0
///
/// for every warp a float takes, in both modes, with the ink where it
/// tests the reach: in the middle, against the picture's own edges, and
/// filling a block to its edge.
void main() {
  // The picture stands at (50, 40)–(350, 280) on the canvas.
  const width = 300;
  const height = 240;
  final centre = CanvasPoint(x: 200, y: 160);
  const rect = (left: 50.0, top: 40.0, width: 300.0, height: 240.0);

  /// A picture inked where [inked] says, with a soft ring where it says so.
  BrushDab picture(int? Function(int x, int y) inked) {
    final rgba = Uint8List(width * height * 4);
    for (var y = 0; y < height; y += 1) {
      for (var x = 0; x < width; x += 1) {
        final alpha = inked(x, y);
        if (alpha == null) {
          continue;
        }
        final at = (y * width + x) * 4;
        rgba[at] = (x * 7) & 0xFF;
        rgba[at + 1] = (y * 5) & 0xFF;
        rgba[at + 2] = 0x60;
        rgba[at + 3] = alpha;
      }
    }
    return BrushDab(
      center: centre,
      color: 0xFF000000,
      size: 1,
      opacity: 1,
      flow: 1,
      hardness: 1,
      tipShape: BrushTipShape.square,
      pressure: 1,
      sequence: 0,
      stamp: BrushStampImage(
        id: 'ink',
        width: width,
        height: height,
        rgba: rgba,
      ),
    );
  }

  final pictures = <String, BrushDab>{
    'an eye in the middle': picture((x, y) {
      final r = math.sqrt(math.pow(x - 150, 2) + math.pow(y - 110, 2));
      return r < 10 ? 255 : (r < 12 ? 128 : null);
    }),
    'ink against the picture\'s own edges': picture(
      (x, y) =>
          (x < 3 && y < 80) ||
              (y < 2 && x < 100) ||
              ((x - y).abs() < 2 && x < 60)
          ? 255
          : null,
    ),
    // Inside the mesh's first two cells across and down, reach and all, so
    // a mesh narrows it too: a mesh's window is whole cells.
    'a block inked to its edge': picture(
      (x, y) => x >= 40 && x < 160 && y >= 30 && y < 120 ? 255 : null,
    ),
  };

  /// Where [dab]'s picture holds anything, on the canvas.
  StampRect inkOf(BrushDab dab) {
    final stamp = dab.stamp!;
    var left = stamp.width;
    var top = stamp.height;
    var right = -1;
    var bottom = -1;
    for (var y = 0; y < stamp.height; y += 1) {
      for (var x = 0; x < stamp.width; x += 1) {
        if (stamp.rgba[(y * stamp.width + x) * 4 + 3] != 0) {
          left = math.min(left, x);
          top = math.min(top, y);
          right = math.max(right, x);
          bottom = math.max(bottom, y);
        }
      }
    }
    return (
      left: rect.left + left,
      top: rect.top + top,
      width: (right - left + 1).toDouble(),
      height: (bottom - top + 1).toDouble(),
    );
  }

  final rest = meshRestGrid(rect, columns: 3, rows: 3);
  final carries = <String, StampCarry Function(ResampleMode mode)>{
    'a turn and a scale up': (mode) => AffineCarry(
      SelectionAffine(pivot: centre, sx: 1.4, sy: 1.4, rotationDegrees: 21),
      mode: mode,
    ),
    'a scale down past the tent\'s ceiling': (mode) => AffineCarry(
      SelectionAffine(pivot: centre, sx: 0.06, sy: 0.05, rotationDegrees: 7),
      mode: mode,
    ),
    'a scale up past three': (mode) => AffineCarry(
      SelectionAffine(pivot: centre, sx: 3.2, sy: 2.6, rotationDegrees: -8),
      mode: mode,
    ),
    'a quad': (mode) => QuadCarry(
      base: cornersOfStampRect(rect),
      corners: [
        CanvasPoint(x: 60, y: 20),
        CanvasPoint(x: 380, y: 70),
        CanvasPoint(x: 330, y: 300),
        CanvasPoint(x: 40, y: 260),
      ],
      mode: mode,
    ),
    'a mesh bent inside': (mode) => MeshCarry((
      base: rect,
      columns: 3,
      rows: 3,
      points: [
        for (final (at, point) in rest.indexed)
          switch (at) {
            5 => CanvasPoint(x: point.x + 25, y: point.y - 18),
            10 => CanvasPoint(x: point.x - 30, y: point.y + 12),
            _ => point,
          },
      ],
    ), mode: mode),
  };

  for (final MapEntry(key: inkName, value: dab) in pictures.entries) {
    for (final MapEntry(key: warpName, value: carryOf) in carries.entries) {
      for (final mode in ResampleMode.values) {
        test('$warpName · ${mode.name} · $inkName: the window is the whole\'s, '
            'and the whole holds nothing past it', () {
          final carry = carryOf(mode);
          final ink = inkOf(dab);
          final reach = resampleSampling(mode).reach;
          final lands = carry.landsWithin((
            left: ink.left - reach,
            top: ink.top - reach,
            width: ink.width + 2 * reach,
            height: ink.height + 2 * reach,
          ));
          expect(lands, isNotNull);

          final whole = carry.through(dab);
          final narrowed = carry.through(dab, visible: lands);
          final (:within, :differing, :pastIt) = windowOfTheWhole(
            whole,
            narrowed,
          );

          expect(within, isTrue, reason: 'the window is a part of the whole');
          expect(differing, 0, reason: 'the window holds the whole\'s bytes');
          expect(
            pastIt,
            0,
            reason: 'the whole holds nothing past where the ink lands',
          );
          expect(
            narrowed.stamp!.width * narrowed.stamp!.height,
            lessThan(whole.stamp!.width * whole.stamp!.height),
            reason: 'the window is smaller, or this proves nothing',
          );
        });
      }
    }
  }
}
