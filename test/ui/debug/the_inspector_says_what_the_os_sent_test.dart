import 'package:anicel/src/native/os_input_trace.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️H85 (유저 2026-11-25, Galaxy Tab: 「S펜으로 호버만 하는데 가끔 클릭이
/// 들어가 선이 그어지거나 설정이 열린다」 — the inspector reads it as a
/// `stylus down`). Beside the events the app heard, the inspector says what
/// the OS handed the window: one place for the pen and one for the keys on
/// every platform (관제 2026-11-25), `-` while its runner says nothing, and
/// a line for each tool or key and action once it speaks — stamped with the
/// OS's time, which the app's events are stamped with too.
///
/// Driven through the channel itself, as the runner speaks on it.
void main() {
  tearDown(InputInspector.reset);

  /// What the runner was told, `watch` by `watch`.
  late List<Object?> watched;

  Future<void> pumpPanel(WidgetTester tester) async {
    watched = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      OsInputTrace.channel,
      (call) async {
        if (call.method == 'watch') {
          watched.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        OsInputTrace.channel,
        null,
      ),
    );
    InputInspector.visible.value = true;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: InputInspectorPanel(),
          ),
        ),
      ),
    );
  }

  /// The runner says [event] on the channel.
  Future<void> osSays(WidgetTester tester, Map<String, Object?> event) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      OsInputTrace.channel.name,
      OsInputTrace.channel.codec.encodeMethodCall(MethodCall('heard', event)),
      (_) {},
    );
    await tester.pump();
  }

  Map<String, Object?> pen(String action, double pressure, int t) => {
    'stream': 'pen',
    'tool': 'stylus',
    'action': action,
    'pressure': pressure,
    'least': 0.0,
    'most': 1.0,
    'buttons': 0,
    'flags': 0,
    'source': 0x5002,
    't': t,
    'x': 812.4,
    'y': 300.6,
  };

  Map<String, Object?> key(String name, String action, int t) => {
    'stream': 'key',
    'key': name,
    'action': action,
    'repeat': 0,
    'scan': 33,
    'flags': 8,
    'meta': 0,
    'device': 5,
    'source': 0x101,
    't': t,
  };

  String? lineOf(WidgetTester tester, String slot) {
    final found = find.byKey(ValueKey<String>('input-inspector-os-$slot'));
    return found.evaluate().isEmpty ? null : tester.widget<Text>(found).data;
  }

  testWidgets('🎯each stream keeps its place, saying - while the OS said '
      'nothing', (tester) async {
    await pumpPanel(tester);
    await tester.pump();

    expect(lineOf(tester, 'pen'), 'os pen -');
    expect(lineOf(tester, 'key'), 'os key -');
  });

  testWidgets('🎯what the OS said is a line for each tool or key and action, '
      'the latest of each, on the OS\'s clock', (tester) async {
    await pumpPanel(tester);
    await osSays(tester, pen('HOVER_EXIT', 0, 1000));
    await osSays(tester, pen('DOWN', 0.04, 1004));
    await osSays(tester, key('F', 'DOWN', 900));

    expect(lineOf(tester, 'pen'), isNull, reason: 'its place, filled');
    expect(
      lineOf(tester, 'pen stylus HOVER_EXIT'),
      'os pen @1000 stylus HOVER_EXIT p=0.00 [0.0–1.0] btn=0x0 flags=0x0 '
      'src=0x5002 (812,301)',
    );
    expect(
      lineOf(tester, 'pen stylus DOWN'),
      'os pen @1004 stylus DOWN p=0.04 [0.0–1.0] btn=0x0 flags=0x0 '
      'src=0x5002 (812,301)',
    );
    expect(
      lineOf(tester, 'key F DOWN'),
      'os key @900 F DOWN rep=0 scan=33 flags=0x8 meta=0x0 dev=5 src=0x101',
    );
    expect(lineOf(tester, 'key F UP'), isNull, reason: 'no lift was said');

    await osSays(tester, pen('DOWN', 0.31, 2000));
    expect(
      lineOf(tester, 'pen stylus DOWN'),
      startsWith('os pen @2000 stylus DOWN p=0.31'),
      reason: 'its slot keeps the latest',
    );
    expect(
      lineOf(tester, 'pen stylus HOVER_EXIT'),
      startsWith('os pen @1000'),
    );

    InputInspector.clear();
    await tester.pump();
    expect(lineOf(tester, 'pen'), 'os pen -', reason: '⟲ clears it');
  });

  testWidgets('the app\'s own event is stamped on the clock the OS\'s are', (
    tester,
  ) async {
    await pumpPanel(tester);
    InputInspector.record(
      const PointerDownEvent(
        kind: PointerDeviceKind.stylus,
        timeStamp: Duration(milliseconds: 1004),
      ),
    );
    await tester.pump();

    expect(
      tester
          .widget<Text>(
            find.byKey(
              const ValueKey<String>('input-inspector-event-stylus down'),
            ),
          )
          .data,
      endsWith(' @1004'),
    );
  });

  testWidgets('🎯the runner is told to speak while the inspector is shown, '
      'and to stop when it is not', (tester) async {
    await pumpPanel(tester);
    await tester.pump();
    expect(watched, [true]);

    InputInspector.visible.value = false;
    await tester.pump();
    expect(watched, [true, false]);

    await osSays(tester, pen('DOWN', 0.5, 3000));
    expect(
      InputInspector.os,
      isEmpty,
      reason: 'nothing is heard while hidden',
    );
  });
}
