import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the Mac's runner is told of a quit the app is asked about: that the
/// question has its answer.
///
/// While one stands the runner turns away every other asking — a double click
/// on the red button, ⌘Q twice — which Flutter would take for a 「yes」 to the
/// question on screen (`QuitQuestion`, macos/Runner/AppDelegate.swift).
abstract final class MacQuitQuestion {
  /// Spelled again in `AppDelegate.swift`;
  /// `the_macs_red_button_asks_before_it_closes_test.dart` reads both.
  static const channel = MethodChannel('anicel/quit_question');
  static const answeredMethod = 'answered';

  /// The answer to [question], and the runner told of it.
  ///
  /// 🚨A 「yes」 is told BEFORE it is given: Flutter quits on hearing it, by
  /// asking once more, and that asking has to find no question standing. A
  /// 「no」 is told AFTER: till Flutter has heard it, one more asking ends the
  /// app.
  static Future<AppExitResponse> answering(
    Future<AppExitResponse> Function() question,
  ) async {
    final answer = await question();
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      switch (answer) {
        case AppExitResponse.exit:
          unawaited(_tell());
        case AppExitResponse.cancel:
          Timer.run(() => unawaited(_tell()));
      }
    }
    return answer;
  }

  static Future<void> _tell() async {
    try {
      await channel.invokeMethod<void>(answeredMethod);
    } on Exception {
      // A runner that keeps no question: nothing to be told.
    }
  }
}
