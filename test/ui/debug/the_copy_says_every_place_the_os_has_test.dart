import 'package:anicel/src/native/os_input_trace.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:anicel/src/ui/debug/touch_places.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-611 (유저 2026-12-28, an iPhone's finger drawing circles with four
/// flat sides): the phone tells a finger with some 3 points of play along
/// each axis. The copy of the debug window takes every place UIKit has for
/// the newest touch, so one stroke of the user's says whether any of them
/// knows better.
///
/// Driven through the channel, as the runner speaks on it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(
      OsInputTrace.channel,
      (call) async => null,
    );
    InputInspector.visible.value = true;
  });
  tearDown(() {
    InputInspector.reset();
    messenger.setMockMethodCallHandler(OsInputTrace.channel, null);
  });

  Future<void> osSays(Map<String, Object?> event) =>
      messenger.handlePlatformMessage(
        OsInputTrace.channel.name,
        OsInputTrace.channel.codec.encodeMethodCall(
          MethodCall('heard', event),
        ),
        (_) {},
      );

  Map<String, Object?> finger(
    String action,
    double at,
    double x, {
    int contact = 7,
    double? finerX,
    double? windowX,
    List<List<double>> merged = const [],
    List<List<double>> guessed = const [],
  }) => {
    'stream': 'pen',
    'tool': 'finger',
    'action': action,
    't': at ~/ 1000,
    'contact': contact,
    'own': [at, x, 20.0, finerX ?? x, 20.0],
    'window': [windowX ?? x, 20.0],
    'radius': 21.5,
    'merged': merged,
    'guessed': guessed,
  };

  test('a line a message, each sample at its own time since the touch landed',
      () async {
    await osSays(finger('DOWN', 5000, 10));
    await osSays(
      finger(
        'MOVE',
        13330,
        12,
        merged: [
          [9170, 11, 20, 11, 20],
          [13330, 12, 20, 12.25, 20],
        ],
        guessed: [
          [17500, 13, 20.5, 13, 20.5],
        ],
      ),
    );
    await osSays(finger('UP', 14000, 12, finerX: 12.125, windowX: 40));
    expect(TouchPlaces.lines(), [
      'touch places 3 messages',
      '0.00:10.000,20.000 r=21.50 merged guessed',
      '8.33:12.000,20.000 r=21.50 merged 4.17:11.000,20.000 '
          '8.33:12.000,20.000~12.250,20.000 guessed 12.50:13.000,20.500',
      '9.00:12.000,20.000~12.125,20.000 window=40.000,20.000 r=21.50 '
          'merged guessed',
    ]);
  });

  test('the copy button takes them', () async {
    await osSays(finger('DOWN', 5000, 10));
    expect(everyLine(_nothingRead), containsAllInOrder(TouchPlaces.lines()));
  });

  test('the newest touch is followed, and another finger is no part of it',
      () async {
    await osSays(finger('DOWN', 1000, 10));
    await osSays(finger('DOWN', 2000, 50, contact: 8));
    await osSays(finger('MOVE', 3000, 11));
    await osSays(finger('MOVE', 4000, 51, contact: 8));
    expect(TouchPlaces.lines(), [
      'touch places 2 messages',
      '0.00:50.000,20.000 r=21.50 merged guessed',
      '2.00:51.000,20.000 r=21.50 merged guessed',
    ]);
  });

  test('nothing is said where the runner tells no places, nor while the '
      'inspector is away, nor after a clear', () async {
    await osSays(finger('DOWN', 1000, 10)..remove('guessed'));
    expect(TouchPlaces.lines(), isEmpty);
    await osSays(finger('DOWN', 1000, 10));
    expect(TouchPlaces.lines(), hasLength(2));
    InputInspector.clear();
    expect(TouchPlaces.lines(), isEmpty);
    InputInspector.visible.value = false;
    await osSays(finger('DOWN', 1000, 10));
    expect(TouchPlaces.lines(), isEmpty);
  });
}

const DebugReading _nothingRead = (
  stats: null,
  census: MemoryCensus(
    footprintBytes: 0,
    items: [],
    gpuMemoryIsRam: false,
    videoMemory: null,
  ),
  blocks: null,
  stages: null,
  clocked: false,
  paths: [],
  engine: [],
  budgets: [],
  stroke: [],
  press: [],
  caught: [],
);
