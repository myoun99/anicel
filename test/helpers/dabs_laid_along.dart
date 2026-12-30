import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/services/brush_dab_interpolator.dart';

/// The dabs of the line through [readings], numbered from the first's, laid
/// as a pen's are: the first where it touched, the rest along the way.
List<BrushDab> dabsLaidAlong(
  Iterable<BrushDab> readings, {
  BrushDabInterpolator interpolator = const BrushDabInterpolator(),
  double spacingRatio = 0.25,
}) {
  final walk = BrushDabWalk(interpolator, spacingOf: (_) => spacingRatio);
  final dabs = <BrushDab>[];
  for (final reading in readings) {
    dabs.addAll(
      walk.to(
        reading,
        firstSequence: readings.first.sequence + dabs.length,
      ),
    );
  }
  return dabs;
}
