import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/native/qa_audio_device.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/output_at_rest.dart';

import '../helpers/settle_async.dart';

/// 🗣️an-open-anicel-keeps-the-mac-awake-Q1 (유저 2026-12-29): 「5분 동안
/// 쓰지 않으면 놓고, 다시 만지면 연다」 — over the whole app, on the engine's
/// null output (`PlaybackRig.debugTransportOutput`).
void main() {
  setUp(QaAudioDevice.debugResetForTests);
  tearDown(() {
    QaAudioDevice.instance?.close();
    QaAudioDevice.debugResetForTests();
  });

  const almost = Duration(minutes: 4, seconds: 30);
  // Past the look that finds the rest.
  final theRest =
      OutputAtRest.after + OutputAtRest.look * 2 - almost;

  Future<void> pass(WidgetTester tester, Duration time) async {
    for (var left = time; left > Duration.zero; left -= OutputAtRest.look) {
      await tester.pump(OutputAtRest.look);
    }
  }

  /// The app over a project that keeps the null output open.
  Future<QaAudioDevice> up(WidgetTester tester) async {
    final device = QaAudioDevice.instance!;
    expect(device.open(useNullBackend: true), greaterThan(0));
    device.close();
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final rig = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
        .playbackRig;
    rig.debugTransportOutput = () => device;
    rig.audioDeviceTransport.openAhead();
    await opens(tester, device);
    return device;
  }

  testWidgets('🚨left alone it lets the output go, and the first press opens '
      'it again', (tester) async {
    final device = await up(tester);
    await pass(tester, almost);
    expect(device.isOpen, isTrue, reason: 'not before its time');
    await pass(tester, theRest);
    expect(device.isOpen, isFalse);

    await tester.tapAt(const Offset(2, 2));
    await opens(tester, device);
  });

  testWidgets('🚨a key is a touch as well: it puts the rest off, and ends it', (
    tester,
  ) async {
    final device = await up(tester);
    await pass(tester, almost);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await pass(tester, almost);
    expect(device.isOpen, isTrue, reason: 'counted from the key');
    await pass(tester, theRest);
    expect(device.isOpen, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await opens(tester, device);
  });

  testWidgets('🚨while something sounds it is kept, whoever plays it, and '
      'the rest is counted from its end', (tester) async {
    final device = await up(tester);
    final run = device.play(startSample: 0);
    await pass(tester, OutputAtRest.after * 3);
    expect(device.isOpen, isTrue);
    expect(device.isPlaying, isTrue, reason: 'nor silenced');

    device.stopRun(run);
    await pass(tester, almost);
    expect(device.isOpen, isTrue);
    await pass(tester, theRest);
    expect(device.isOpen, isFalse);
  });

  testWidgets('🚨a hand held where it stands is no rest', (tester) async {
    final device = await up(tester);
    final pen = await tester.startGesture(const Offset(2, 2));
    await pass(tester, OutputAtRest.after * 3);
    expect(device.isOpen, isTrue);
    await pen.up();
  });

  testWidgets('an output opened with nobody at the app is let go too', (
    tester,
  ) async {
    final device = await up(tester);
    await pass(tester, almost + theRest);
    expect(device.isOpen, isFalse, reason: '⛔premise');
    tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session
        .playbackRig
        .audioDeviceTransport
        .openAhead();
    await opens(tester, device);
    await pass(tester, OutputAtRest.look * 2);
    expect(device.isOpen, isFalse);
  });
}

Future<void> opens(WidgetTester tester, QaAudioDevice device) async {
  expect(
    await settleAsync(tester, () => device.isOpen && !device.isOpening),
    isTrue,
    reason: 'the output opens',
  );
}
