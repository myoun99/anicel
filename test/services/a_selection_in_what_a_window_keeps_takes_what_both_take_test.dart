// The first mask on the engine compiles its executor: 40 s on a machine
// this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';

/// A sheet's window keeps what is drawn to its own box, and what is drawn
/// on the sheet is kept to what is selected there: a window with a
/// selection over it takes what BOTH take ([SelectionClip.both]) — a soft
/// edge as soft as the two leave it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 60, height: 40);
  final wall = canvas.pasteboardAt(PasteboardReach.none);

  SelectionClip clip(
    double left,
    double top,
    double right,
    double bottom, {
    SelectionMaskOptions options = SelectionMaskOptions.none,
  }) => SelectionClip.of(
    CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(
        left: left,
        top: top,
        right: right,
        bottom: bottom,
      ),
    ),
    wall: wall,
    options: options,
  );

  List<int> maskOf(SelectionClip clip) =>
      clip.maskFor(left: 0, top: 0, width: 60, height: 40);

  test('hard against hard, it is the box the two share', () {
    final both = SelectionClip.both(clip(4, 6, 40, 30), clip(20, 2, 55, 20))!;
    final shared = clip(20, 6, 40, 20);
    expect(both.box, shared.box);
    expect(maskOf(both), maskOf(shared));
    expect(
      both.mayCover(
        DirtyRegion(left: 0, top: 0, rightExclusive: 20, bottomExclusive: 40),
      ),
      isFalse,
    );
  });

  test('a soft edge keeps its softness inside the other, and is cut off at '
      'its edge', () {
    const soft = SelectionMaskOptions(featherPx: 6);
    final feathered = maskOf(clip(10, 10, 40, 30, options: soft));
    final both = SelectionClip.both(
      clip(10, 10, 40, 30, options: soft),
      clip(0, 0, 12, 40),
    )!;
    final mask = maskOf(both);
    expect(
      [
        for (var i = 0; i < mask.length; i += 1)
          if (i % 60 < 12) feathered[i] else 0,
      ],
      mask,
    );
    expect(mask.any((byte) => byte > 0 && byte < 255), isTrue);
  });

  test('two soft edges over one pixel leave the share of the one that the '
      'other lets through', () {
    const soft = SelectionMaskOptions(featherPx: 8);
    final a = clip(0, 0, 30, 40, options: soft);
    final b = clip(28, 0, 60, 40, options: soft);
    final (alone, other) = (maskOf(a), maskOf(b));
    final both = maskOf(SelectionClip.both(a, b)!);
    const middle = 20 * 60 + 29;
    expect(alone[middle], inExclusiveRange(0, 255));
    expect(other[middle], inExclusiveRange(0, 255));
    expect(both[middle], closeTo(alone[middle] * other[middle] / 255, 1));
    expect(both[middle], lessThan(math.min(alone[middle], other[middle])));
  });

  test('two that meet nowhere take nothing at all', () {
    expect(SelectionClip.both(clip(0, 0, 10, 10), clip(12, 0, 20, 10)), isNull);
  });
}
