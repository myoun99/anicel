import 'package:anicel/src/models/brush_dab.dart';

/// How [narrowed] stands against [whole] — two resamples of one stamp
/// through one warp, the first asked for a window of the second: whether
/// it lies within it, how many of its bytes differ from the whole's where
/// it lies, and how many bytes the whole holds past it that are not 0.
({bool within, int differing, int pastIt}) windowOfTheWhole(
  BrushDab whole,
  BrushDab narrowed,
) {
  final wholeStamp = whole.stamp!;
  final narrowedStamp = narrowed.stamp!;
  final wholeLeft = (whole.center.x - wholeStamp.width / 2).round();
  final wholeTop = (whole.center.y - wholeStamp.height / 2).round();
  final left = (narrowed.center.x - narrowedStamp.width / 2).round();
  final top = (narrowed.center.y - narrowedStamp.height / 2).round();
  final wholeBytes = wholeStamp.rgba;
  final narrowedBytes = narrowedStamp.rgba;
  var differing = 0;
  var pastIt = 0;
  for (var y = 0; y < wholeStamp.height; y += 1) {
    for (var x = 0; x < wholeStamp.width; x += 1) {
      final at = (y * wholeStamp.width + x) * 4;
      final inX = wholeLeft + x - left;
      final inY = wholeTop + y - top;
      final inside =
          inX >= 0 &&
          inY >= 0 &&
          inX < narrowedStamp.width &&
          inY < narrowedStamp.height;
      for (var byte = 0; byte < 4; byte += 1) {
        final held = wholeBytes[at + byte];
        if (!inside) {
          if (held != 0) {
            pastIt += 1;
          }
        } else if (held !=
            narrowedBytes[(inY * narrowedStamp.width + inX) * 4 + byte]) {
          differing += 1;
        }
      }
    }
  }
  return (
    within:
        left >= wholeLeft &&
        top >= wholeTop &&
        left + narrowedStamp.width <= wholeLeft + wholeStamp.width &&
        top + narrowedStamp.height <= wholeTop + wholeStamp.height,
    differing: differing,
    pastIt: pastIt,
  );
}
