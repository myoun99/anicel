import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/mac_quit_question.dart';

import '../helpers/source_body.dart';

/// The Mac's red button asks the app to quit and closes nothing, and a quit
/// asked for twice is one question (card a-macs-red-button-shuts-the-window-
/// before-the-app-asks, 2026-12-28).
///
/// A CHANNEL HAS NO COMPILER (`one_channel_dialect_test`), and no test here
/// runs the runner: this reads the parts that must agree. What Dart tells it,
/// and when, is asked in test/native/mac_quit_question_test.dart.
void main() {
  final delegate = File('macos/Runner/AppDelegate.swift').readAsStringSync();
  final window = File(
    'macos/Runner/MainFlutterWindow.swift',
  ).readAsStringSync();
  final binding = File('lib/src/ui/ui_scale_binding.dart').readAsStringSync();

  test('the window\'s close is a quit asked for, and never a close', () {
    final close = sourceBodyOf(window, 'func windowShouldClose(');
    expect(close, contains('NSApp.terminate(sender)'));
    expect(close, contains('return false'));
    expect(close, isNot(contains('return true')));
    expect(
      sourceBodyOf(window, 'override func awakeFromNib()'),
      contains('self.delegate = closeIsQuit'),
    );
  });

  test('every quit goes by the one question, and Flutter puts it', () {
    expect(
      sourceBodyOf(delegate, 'override func applicationShouldTerminate('),
      contains(
        'quitQuestion.ask { super.applicationShouldTerminate(sender) }',
      ),
    );
    final ask = sourceBodyOf(delegate, 'func ask(');
    expect(ask, contains('if stands && !isBeingPut {'));
    expect(ask, contains('return .terminateCancel'));
  });

  test('the runner hears the answer from the window\'s making', () {
    expect(
      sourceBodyOf(window, 'override func awakeFromNib()'),
      contains('quitQuestion.hear('),
    );
    final hear = sourceBodyOf(delegate, 'func hear(');
    expect(hear, contains('name: "${MacQuitQuestion.channel.name}"'));
    expect(hear, contains('case "${MacQuitQuestion.answeredMethod}":'));
    expect(hear, contains('stands = false'));
  });

  test('🚨the user asked, the window comes up from where it was put away — '
      'and again where it was put away with the question on it', () {
    expect(
      sourceBodyOf(window, 'override func awakeFromNib()'),
      contains('binaryMessenger, over: self)'),
    );
    final hear = sourceBodyOf(delegate, 'func hear(');
    final asked = hear.indexOf('case "${MacQuitQuestion.askedMethod}":');
    expect(asked, greaterThan(0));
    expect(
      hear.substring(asked, hear.indexOf('case "', asked + 1)),
      contains('bringUp()'),
    );
    final up = sourceBodyOf(delegate, 'func bringUp(');
    for (final said in [
      'NSApp.unhide(nil)',
      'window.deminiaturize(nil)',
      'window.makeKeyAndOrderFront(nil)',
      'NSApp.activate(ignoringOtherApps: true)',
    ]) {
      expect(up, contains(said));
    }
    expect(sourceBodyOf(delegate, 'func ask('), contains('bringUp()'));
  });

  test('the app\'s binding answers every quit asked of it', () {
    expect(
      sourceBodyOf(binding, 'class AnicelBinding'),
      contains('MacQuitQuestion.answering(super.handleRequestAppExit)'),
    );
  });
}
