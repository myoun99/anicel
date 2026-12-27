import 'dart:io';

import 'package:anicel/src/models/pen_trials.dart';
import 'package:anicel/src/native/runners_pen_trials.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// Card every-platforms-pen-is-read-as-near-to-the-tablet-as-it-lets-us: what
/// is tried of the pen that a platform is to be asked for, its runner asks
/// where the app says so ([RunnersPenTrials]) — Android, to hand a pen over
/// the glass on as it does one on it (🔬검증/메인PC 2026-12-26, a Galaxy Tab:
/// it comes once a frame), and iPadOS, for a Pencil within its frames and its
/// pictures sooner.
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is a tablet: it can
/// say the runner asks, and takes it back; what comes of it is the device's to
/// show.
void main() {
  final activity = File(
    'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
  ).readAsStringSync();
  final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
  final channel = '"${RunnersPenTrials.channel.name}"';

  test('each trial a runner is told of is one a platform has, and the runner '
      'of that platform knows it by its name', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final runners = {
      TargetPlatform.android: activity,
      TargetPlatform.iOS: sourceBodyOf(delegate, 'final class PenTrialsWire'),
    };
    final known = <PenTrial>[];
    for (final MapEntry(key: platform, value: runner) in runners.entries) {
      debugDefaultTargetPlatformOverride = platform;
      expect(runner, contains(channel), reason: '$platform');
      for (final trial in RunnersPenTrials.trials.where((one) => one.here())) {
        expect(runner, contains('"${trial.name}"'), reason: '$platform');
        known.add(trial);
      }
    }
    expect(known, RunnersPenTrials.trials);
  });

  test("Android's is asked of Flutter's own view, for every pointer, and "
      'taken back', () {
    expect(
      sourceBodyOf(
        activity.substring(activity.indexOf(channel)),
        'setMethodCallHandler',
      ),
      contains('handHoverOnAtOnce(call.arguments == true)'),
    );
    final body = sourceBodyOf(activity, 'private fun handHoverOnAtOnce(');
    // ⛔The form of the call that lasts is Android 11's: asked of 10, the app
    // goes down.
    expect(body, contains('Build.VERSION.SDK_INT < Build.VERSION_CODES.R'));
    expect(body, contains('findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)'));
    expect(body, contains('requestUnbufferedDispatch('));
    expect(
      body,
      contains(
        'if (on) InputDevice.SOURCE_CLASS_POINTER '
        'else InputDevice.SOURCE_CLASS_NONE',
      ),
    );
  });

  test("the iPad's are each asked by itself, of an iPadOS that has them, and "
      'taken back', () {
    expect(
      sourceBodyOf(delegate, 'func didInitializeImplicitFlutterEngine('),
      contains('penTrials = PenTrialsWire('),
    );
    final wire = sourceBodyOf(delegate, 'final class PenTrialsWire');
    for (final trial in const [
      PenTrial.pencilWithinTheFrame,
      PenTrial.pictureSooner,
    ]) {
      expect(wire, contains(' = "${trial.name}"'));
    }
    final turn = sourceBodyOf(wire, 'private func turn(');
    expect(turn, contains('guard #available(iOS 18.0, *) else { return }'));
    expect(
      turn,
      contains('wantsLowLatencyEventDispatch = on.contains(Self.within)'),
    );
    expect(
      turn,
      contains('wantsImmediatePresentation = on.contains(Self.sooner)'),
    );
    expect(turn, contains('isEnabled = !on.isEmpty'));
  });

  test('…and what came of them is said with each touch', () {
    final wire = sourceBodyOf(delegate, 'final class OsInputWire');
    expect(
      sourceBodyOf(wire, 'func say('),
      contains('Self.frame(of: view)'),
    );
    final frame = sourceBodyOf(wire, 'private static func frame(');
    expect(frame, contains('#available(iOS 18.0, *)'));
    expect(frame, contains('"within": info.isPerformingLowLatencyPhases'));
    expect(frame, contains('"sooner": info.isImmediatePresentationExpected'));
  });
}
