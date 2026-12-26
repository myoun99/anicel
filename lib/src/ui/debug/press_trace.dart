import 'package:flutter/gestures.dart';

/// What a control says of a press it holds.
enum PressWord {
  /// It took the press as its own.
  took,

  /// It heard the press lift.
  lifted,

  /// It did what a press on it does.
  acted,
}

/// Where a press on a control went, for the input inspector (F-748) — said
/// by the one place a control's press is held and answered (`PressClaim`),
/// and by the one a picture of the engine's goes up at (`ScreenTexture`).
///
/// A leaf: it imports nothing of the app, so the claim can speak here
/// without importing the inspector, whose card is made of controls that
/// claim their presses (an import loop). The inspector plugs [sink] in while
/// it is shown; with it hidden the words go nowhere.
abstract final class PressTrace {
  /// Where the words go — null while the inspector is hidden.
  static void Function(PressWord word, PointerEvent event)? sink;

  static void said(PressWord word, PointerEvent event) =>
      sink?.call(word, event);

  /// Who is told of each picture put up — null while the inspector is
  /// hidden.
  static void Function()? pictureSink;

  /// A picture of the engine's was handed to Flutter now.
  static void pictureWentUp() => pictureSink?.call();
}
