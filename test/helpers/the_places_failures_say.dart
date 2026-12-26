import 'package:anicel/src/native/engine_refusals.dart';
import 'package:flutter/foundation.dart';

/// Hears, from here on, the frame each failure reported is said to be of
/// ([FailureOfAPlace]) — null for one that says none — and passes the
/// failure on to what heard it before.
///
/// ⛔`stop` BEFORE ANYTHING IS EXPECTED: a failed expectation is reported
/// through this same door, and the binding hangs on one it did not hear
/// from its own.
({List<RefusedPlace?> said, void Function() stop}) hearTheirPlaces() {
  final said = <RefusedPlace?>[];
  final heard = FlutterError.onError;
  FlutterError.onError = (details) {
    said.add(details is FailureOfAPlace ? details.place : null);
    heard?.call(details);
  };
  return (said: said, stop: () => FlutterError.onError = heard);
}
