import 'property_track.dart' show KeyValueSpace;

/// A VALUE DRAWN BY HAND and kept as what it is, no number: a mask's corners
/// (`MaskPath`), a curve ([ToneCurve]) and a strip of colours ([ColorStrip])
/// — what `LayerEffect.handDrawn` keys.
///
/// Each says how it goes to another of its own kind, and that is all a lane
/// asks of one: a key of any of them is made, moved, named, copied, cut and
/// baked by the one code.
abstract interface class DrawnValue {
  /// This one [t] of its way to [next], a value of its own kind.
  DrawnValue towards(DrawnValue next, double t);

  /// Whether [other] is this one but for what a sum may be out by.
  bool isAbout(DrawnValue other);

  /// As a project writes it.
  Object toJson();
}

/// A drawn value's [KeyValueSpace]: as each goes to the next
/// ([DrawnValue.towards]) — and no third has a place between two of them.
const KeyValueSpace<DrawnValue> drawnValueKeySpace = KeyValueSpace(
  lerp: _walked,
);

DrawnValue _walked(DrawnValue a, DrawnValue b, double t) => a.towards(b, t);

/// Every place [ones] or [others] are at, once each and in order: where two
/// drawn values of unlike counts are both told whole.
List<double> placesOfBoth(Iterable<double> ones, Iterable<double> others) =>
    {...ones, ...others}.toList()..sort();
