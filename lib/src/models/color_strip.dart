import '../core/argb_channels.dart';
import '../core/collection_equality.dart';
import 'drawn_value.dart';
import 'property_track_cut.dart' show sameNumber;

/// One colour of a [ColorStrip]: [color], opaque, as far along it as [at],
/// 0…1.
typedef ColorStop = ({double at, int color});

/// A STRIP OF COLOURS from one end to the other — fx Gradient Map's Colors:
/// each stop's colour at its own place, straight between two as they are
/// stored (SVG 2 §14.2, as fx Gradient Ramp's), and an end's on past it.
///
/// 🚨As they are STORED, not in OKLab as four colours over a picture are
/// (`FourColors`): what is laid along this strip is how bright a pixel is,
/// so black to white has to come out as the grey that went in.
final class ColorStrip implements DrawnValue {
  /// Of [stops], two at least, none before the one it comes after.
  const ColorStrip(this.stops);

  final List<ColorStop> stops;

  /// How much of one channel of its colour lies at each place along it, both
  /// 0…1 — [of] the channel's byte of a colour.
  double Function(double along) channel(int Function(int argb) of) {
    final shades = [for (final stop in stops) of(stop.color) / 255];
    return (along) {
      final next = stops.indexWhere((stop) => along < stop.at);
      if (next <= 0) {
        return next == 0 ? shades.first : shades.last;
      }
      final from = stops[next - 1].at;
      final on = (along - from) / (stops[next].at - from);
      return shades[next - 1] + (shades[next] - shades[next - 1]) * on;
    };
  }

  /// Its colour [along] it, to the nearest byte.
  int colorAt(double along) {
    int byte(int Function(int argb) of) => (channel(of)(along) * 255).round();
    return argbOf(
      red: byte(argbRed),
      green: byte(argbGreen),
      blue: byte(argbBlue),
    );
  }

  /// Whether its colours at [places], in any order, are all there is to it:
  /// every stop of it comes out as it is, drawn by those.
  bool isToldAt(List<double> places) {
    final told = ColorStrip([
      for (final at in places.toList()..sort()) (at: at, color: colorAt(at)),
    ]);
    return stops.every((stop) => told.colorAt(stop.at) == stop.color);
  }

  /// Stop by stop — and between two of unlike counts, colour by colour over
  /// every place either has one at, which draws each of them as it is.
  @override
  ColorStrip towards(covariant ColorStrip next, double t) {
    final (from, to) = stops.length == next.stops.length
        ? (this, next)
        : (_over(next), next._over(this));
    int walked(int a, int b) => (a + (b - a) * t).round();
    return ColorStrip([
      for (final (at, stop) in from.stops.indexed)
        (
          at: stop.at + (to.stops[at].at - stop.at) * t,
          color: argbOf(
            red: walked(argbRed(stop.color), argbRed(to.stops[at].color)),
            green: walked(argbGreen(stop.color), argbGreen(to.stops[at].color)),
            blue: walked(argbBlue(stop.color), argbBlue(to.stops[at].color)),
          ),
        ),
    ]);
  }

  /// This strip, drawn as it is, with as many stops wherever [other] has
  /// any as it has there: two at one place are a hard edge.
  ColorStrip _over(ColorStrip other) {
    Iterable<double> of(ColorStrip strip) => strip.stops.map((stop) => stop.at);
    return ColorStrip([
      for (final at in placesOfBoth(of(this), of(other))) ...[
        ...stops.where((stop) => stop.at == at),
        for (
          var more = stops.where((stop) => stop.at == at).length;
          more < other.stops.where((stop) => stop.at == at).length;
          more += 1
        )
          (at: at, color: colorAt(at)),
      ],
    ]);
  }

  @override
  bool isAbout(covariant ColorStrip other) => listsMatch(
    stops,
    other.stops,
    (one, other) => sameNumber(one.at, other.at) && one.color == other.color,
  );

  /// Where each lies and its colour, in turn.
  @override
  List<num> toJson() => [
    for (final stop in stops) ...[stop.at, stop.color],
  ];

  factory ColorStrip.fromJson(Object? json) {
    final told = (json! as List<dynamic>).cast<num>();
    return ColorStrip([
      for (var at = 0; at + 1 < told.length; at += 2)
        (at: told[at].toDouble(), color: told[at + 1].toInt()),
    ]);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ColorStrip && listEquals(other.stops, stops);

  @override
  int get hashCode => Object.hashAll(stops);

  @override
  String toString() => 'ColorStrip($stops)';
}
