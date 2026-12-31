import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the Mac's runner is told of a quit the app is asked about: that the
/// user is asked, and that the question has its answer.
///
/// While one stands the runner turns away every other asking — a double click
/// on the red button, ⌘Q twice — which Flutter would take for a 「yes」 to the
/// question on screen (`QuitQuestion`, macos/Runner/AppDelegate.swift).
abstract final class MacQuitQuestion {
  /// Spelled again in `AppDelegate.swift`;
  /// `the_macs_red_button_asks_before_it_closes_test.dart` reads both.
  static const channel = MethodChannel('anicel/quit_question');
  static const askedMethod = 'asked';
  static const answeredMethod = 'answered';

  /// The user is about to be asked, or what is in hand is about to land
  /// first: the runner brings the window up, wherever it was put away — a
  /// hidden window draws no frame, and what waits for one would wait on.
  ///
  /// Of a quit alone: a tab closed by hand asks the same, and is no quit.
  static void asked() {
    if (_stands && defaultTargetPlatform == TargetPlatform.macOS) {
      unawaited(_tell(askedMethod));
    }
  }

  static bool _stands = false;

  /// The answer to [question], and the runner told of it.
  ///
  /// 🚨A 「yes」 is told BEFORE it is given: Flutter quits on hearing it, by
  /// asking once more, and that asking has to find no question standing. A
  /// 「no」 is told AFTER: till Flutter has heard it, one more asking ends the
  /// app.
  static Future<AppExitResponse> answering(
    Future<AppExitResponse> Function() question,
  ) async {
    _stands = true;
    final AppExitResponse answer;
    try {
      answer = await question();
    } finally {
      _stands = false;
    }
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      switch (answer) {
        case AppExitResponse.exit:
          unawaited(_tell(answeredMethod));
        case AppExitResponse.cancel:
          Timer.run(() => unawaited(_tell(answeredMethod)));
      }
    }
    return answer;
  }

  static Future<void> _tell(String method) async {
    try {
      await channel.invokeMethod<void>(method);
    } on Exception {
      // A runner that keeps no question: nothing to be told.
    }
  }
}
