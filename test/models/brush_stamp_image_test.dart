import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/dirty_region.dart';

/// The stamp's landing rect is ONE arithmetic (round 8 of the audit): the
/// commit's stamp blend, the fill preview, the float hold and the
/// landed-ink painter all used to spell `(centre - size / 2).round()` by
/// hand, and the float hold's comment confessed it — "by the same
/// arithmetic the stamp blend uses".
void main() {
  BrushStampImage stamp({required int width, required int height}) =>
      BrushStampImage(
        id: 'stamp',
        width: width,
        height: height,
        rgba: Uint8List(width * height * 4),
      );

  group('BrushStampImage.landingRect', () {
    test('is the integer top-left ROUNDED from the centre, one stamp size '
        'wide and tall', () {
      // width 3: 5 - 1.5 = 3.5, a half, lands right at 4; height 4: 5 - 2
      // = 3 exactly.
      expect(
        stamp(width: 3, height: 4).landingRect(CanvasPoint(x: 5, y: 5)),
        DirtyRegion(left: 4, top: 3, rightExclusive: 7, bottomExclusive: 7),
      );
    });

    test('a dab centred at left + w/2, top + h/2 lands EXACTLY at (left, '
        'top) — the lift-then-drop round trip', () {
      final image = stamp(width: 7, height: 5);
      for (final (left, top) in const [(0, 0), (13, 4), (-9, -21), (100, 3)]) {
        expect(
          image.landingRect(CanvasPoint(x: left + 7 / 2, y: top + 5 / 2)),
          DirtyRegion(
            left: left,
            top: top,
            rightExclusive: left + 7,
            bottomExclusive: top + 5,
          ),
          reason: 'placed at ($left, $top)',
        );
      }
    });

    test('lands in the PASTEBOARD too: a negative half lands right, as a '
        'positive one does', () {
      // -1.5 - 1 = -2.5 lands at -2, not away from zero at -3; -2 - 1 = -3
      // exactly.
      expect(
        stamp(width: 2, height: 2).landingRect(CanvasPoint(x: -1.5, y: -2)),
        DirtyRegion(left: -2, top: -3, rightExclusive: 0, bottomExclusive: -1),
      );
    });

    test('🚨a move lands every stamp the same whole pixels on, either side '
        'of zero', () {
      // Corners a whole pixel apart, across zero: by `round()` -0.5 landed
      // at -1 and 0.5 at 1, so a typed half moved two stamps of one
      // picture by different pixels.
      final image = stamp(width: 1, height: 1);
      DirtyRegion at(double corner) =>
          image.landingRect(CanvasPoint(x: corner + 0.5, y: corner + 0.5));
      const apart = [
        [-3.5, -1.5, -0.5, 0.5, 2.5],
        [-2.0, -1.0, 0.0, 1.0, 3.0],
      ];
      for (final corners in apart) {
        for (final move in const [-2.5, -1.5, -0.5, 0.5, 1.0, 2.5]) {
          final moved = {
            for (final corner in corners)
              (
                at(corner + move).left - at(corner).left,
                at(corner + move).top - at(corner).top,
              ),
          };
          expect(moved, hasLength(1), reason: '$corners by $move: $moved');
        }
      }
    });
  });

  /// A stamp whose bytes are held elsewhere (`BrushStampImage.read`): the
  /// engine's picture of a stamp carried through a placement, which lands
  /// without its bytes ever coming to the CPU. What only counts or names it
  /// must not be what reads them.
  /// 🔬Card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas (2026-12-04):
  /// a 5000² copy copied the 100 MB it had just read back, and held both.
  test('a stamp keeps the very bytes it is handed — no second copy of '
      'the picture', () {
    final bytes = Uint8List(3 * 2 * 4)..[0] = 9;

    final image = BrushStampImage(id: 'kept', width: 3, height: 2, rgba: bytes);

    expect(identical(image.rgba, bytes), isTrue);
  });

  group('BrushStampImage.read', () {
    ({BrushStampImage stamp, int Function() reads}) held({
      int width = 3,
      int height = 2,
      int? bytes,
    }) {
      var reads = 0;
      return (
        stamp: BrushStampImage.read(
          id: 'held',
          width: width,
          height: height,
          rgba: () {
            reads += 1;
            return Uint8List(bytes ?? width * height * 4)..[0] = 7;
          },
        ),
        reads: () => reads,
      );
    }

    test('reads its bytes when they are first asked for, and once', () {
      final (:stamp, :reads) = held();

      expect(reads(), 0);
      expect(stamp.rgba.first, 7);
      expect(identical(stamp.rgba, stamp.rgba), isTrue);
      expect(reads(), 1);
    });

    // F-627 (2026-12-01): what a census counts a stamp by.
    test('none of its bytes are here till they are asked for, all of them '
        'after — and asking how many reads nothing', () {
      final (:stamp, :reads) = held();

      expect(stamp.bytesHere, 0);
      expect(reads(), 0);
      stamp.rgba;
      expect(stamp.bytesHere, 3 * 2 * 4);
      expect(reads(), 1);
    });

    test('a stamp made of its bytes holds them all from the first', () {
      final stamp = BrushStampImage(
        id: 'made',
        width: 3,
        height: 2,
        rgba: Uint8List(24),
      );
      expect(stamp.bytesHere, 24);
    });

    test('its size, its landing, its hash and its own identity read '
        'nothing', () {
      final (:stamp, :reads) = held();

      stamp.landingRect(CanvasPoint(x: 5, y: 5));
      stamp.hashCode;
      stamp.toString();
      expect(stamp == stamp, isTrue);
      expect(<BrushStampImage>{stamp, stamp}, hasLength(1));
      expect(reads(), 0);
    });

    test('hashes as a stamp of the same name and size does', () {
      expect(
        held().stamp.hashCode,
        BrushStampImage(
          id: 'held',
          width: 3,
          height: 2,
          rgba: Uint8List(24),
        ).hashCode,
      );
    });

    test('bytes that are not its size are refused where they are read', () {
      final (:stamp, reads: _) = held(bytes: 20);

      expect(() => stamp.rgba, throwsArgumentError);
    });

    test('is named and sized as any stamp is', () {
      Uint8List none() => Uint8List(0);
      expect(
        () => BrushStampImage.read(id: '', width: 1, height: 1, rgba: none),
        throwsArgumentError,
      );
      expect(
        () => BrushStampImage.read(id: 'a', width: 0, height: 1, rgba: none),
        throwsArgumentError,
      );
    });
  });
}
