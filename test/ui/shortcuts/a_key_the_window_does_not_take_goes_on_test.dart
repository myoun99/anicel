import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_key_funnel.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';

/// 🔬a-focused-button-is-not-pressed-by-enter-or-space (검증/서피스
/// 12-17): the keyboard on the export window's 出力, Enter pressed nothing.
/// A key the window lays the editor's keys round (I-127) but does not
/// admit is no action there: it goes on as if unbound, and Enter presses
/// the button the keyboard is on — 🗣️F-450 · F-450-Q1 (유저 2026-10-23
/// 「통일 — 아이콘 버튼도 Enter · Space 로 눌린다」) · F-479.
void main() {
  /// A button with the keyboard on it under a funnel of the editor's keys
  /// that admits what [admits] says, and is [enabled]. Answers the presses
  /// of the button and the actions the road ran.
  Future<({List<String> pressed, List<String> ran})> pumpFunnel(
    WidgetTester tester, {
    required bool Function(String actionId) admits,
    bool enabled = true,
  }) async {
    final bindings = EditorShortcutBindings();
    addTearDown(bindings.dispose);
    final pressed = <String>[];
    final ran = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: EditorKeyFunnel(
          road: (
            bindings: bindings,
            onHoldKey: (_) => KeyEventResult.ignored,
            invoke: ran.add,
          ),
          enabled: enabled,
          admits: admits,
          child: Center(
            child: FilledButton(
              autofocus: true,
              onPressed: () => pressed.add('出力'),
              child: const Text('出力'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (pressed: pressed, ran: ran);
  }

  bool none(String actionId) => false;

  testWidgets('🚨a key bound to an action the window does not take presses '
      'the button the keyboard is on: Enter, the number pad\'s too', (
    tester,
  ) async {
    final (:pressed, :ran) = await pumpFunnel(tester, admits: none);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(pressed, ['出力']);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(pressed, ['出力', '出力']);
    expect(ran, isEmpty, reason: '확정 is not the window\'s');
  });

  testWidgets('an action the window takes runs, as ever — the key is its', (
    tester,
  ) async {
    final (:pressed, :ran) = await pumpFunnel(
      tester,
      admits: (actionId) => actionId == EditorActionIds.confirm,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(ran, [EditorActionIds.confirm]);
    expect(pressed, isEmpty);
  });

  // I-153-Q2: an export under way moves no list — a key the window binds
  // goes on to none of its own while it runs, whatever the window takes
  // when it does not: a window that takes no 확정 (the export window's
  // shape) is where the running funnel has work to do (검증/메인PC 12-17:
  // with every key taken, a funnel that let the untaken through passed).
  for (final (takes, admits) in [
    ('every key', (String _) => true),
    ('no key', none),
    (
      'every key but 확정',
      (String actionId) => actionId != EditorActionIds.confirm,
    ),
  ]) {
    testWidgets('a window taking $takes, while it runs, stops every key it '
        'binds there: Enter runs nothing and presses nothing', (tester) async {
      final (:pressed, :ran) = await pumpFunnel(
        tester,
        admits: admits,
        enabled: false,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(pressed, isEmpty);
      expect(ran, isEmpty);
    });
  }
}
