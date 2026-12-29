import '../../models/brush_pressure_curve.dart';
import '../../models/color_strip.dart';
import '../../models/drawn_value.dart';
import '../../models/effect_parameter_spec.dart';
import '../../models/tone_curve.dart';
import '../color/color_hex.dart';

/// [drawn], a curve or a strip of colours, as its lane's value reads and is
/// written ([drawnValueOf]) — a curve's points, how far across and how high,
/// and a strip's stops, how far along and the colour, in hundredths:
/// 「0 0, 25 10, 100 100」 · 「0 #000000, 100 #FFFFFF」.
///
/// ⛔ONE SPELLING, as a colour's is (`formatLaneColorValue`): the lane's cell
/// draws what it reads here, and what its window hands back is written here.
/// Empty for a mask's corners, which the canvas alone edits.
String drawnValueText(DrawnValue drawn) => switch (drawn) {
  ToneCurve(:final points) => [
    for (final point in points) '${_hundredths(point.x)} ${_hundredths(point.y)}',
  ].join(', '),
  ColorStrip(:final stops) => [
    for (final stop in stops)
      '${_hundredths(stop.at)} ${colorHexOf(stop.color)}',
  ].join(', '),
  _ => '',
};

String _hundredths(double share) {
  final told = (share * 100).toStringAsFixed(3);
  return told.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// The value of parameter [spec] that [text] says ([drawnValueText]) — null
/// where it says none.
DrawnValue? drawnValueOf(EffectParameterSpec spec, String text) {
  final told = [
    for (final part in text.split(',')) part.trim().split(RegExp(r'\s+')),
  ];
  if (told.length < 2 || told.any((pair) => pair.length != 2)) {
    return null;
  }
  double? share(String word) => switch (double.tryParse(word)) {
    final number? when number >= 0 && number <= 100 => number / 100,
    _ => null,
  };
  switch (spec.unit) {
    case EffectParameterUnit.curve:
      final points = <BrushCurvePoint>[];
      for (final [across, up] in told) {
        if ((share(across), share(up)) case (final x?, final y?)) {
          points.add(BrushCurvePoint(x, y));
        }
      }
      return points.length == told.length && isACurve(points)
          ? ToneCurve(points)
          : null;
    case EffectParameterUnit.strip:
      final stops = <ColorStop>[];
      for (final [along, hex] in told) {
        if ((share(along), parseColorHex(hex)) case (final at?, final color?)
            when stops.isEmpty || at >= stops.last.at) {
          stops.add((at: at, color: color));
        }
      }
      return stops.length == told.length ? ColorStrip(stops) : null;
    case _:
      return null;
  }
}
