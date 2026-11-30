import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/held_key_repeats.dart';

/// 🔬Card a-held-flip-key-steps-once-on-the-ipad (H100): an iPad's engine
/// sends a key's press and release and no repeat between, while the other
/// four send the OS's — so a shortcut held repeats by the app's own clock
/// ([HeldKeyRepeats]), the same with the OS's repeats and without.
class _Step extends Intent {
  const _Step();
}

/// The pace a test's OS says — none, so the app's own.
const _unsaid = HeldKeyRepeats.unsaid;

void main() {
  /// Each act of the bound key — true for one a repeat runs.
  ///
  /// [eatsTheRelease] stands a node between the focus and the shortcuts
  /// that takes a key's release before they hear it.
  Future<List<bool>> pumpBound(
    WidgetTester tester, {
    bool eatsTheRelease = false,
  }) async {
    final acts = <bool>[];
    final bound = Shortcuts.manager(
      manager: EditorShortcutManager(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.keyX): _Step(),
        },
      ),
      child: Actions(
        actions: {
          _Step: CallbackAction<_Step>(
            onInvoke: (_) {
              acts.add(EditorShortcutManager.actsForARepeat);
              return null;
            },
          ),
        },
        child: Focus(
          onKeyEvent: (_, event) => eatsTheRelease && event is KeyUpEvent
              ? KeyEventResult.handled
              : KeyEventResult.ignored,
          child: const Focus(autofocus: true, child: SizedBox()),
        ),
      ),
    );
    await tester.pumpWidget(MaterialApp(home: bound));
    await tester.pump();
    return acts;
  }

  /// Holds the key for [held], the OS repeating it every [osRepeat] where
  /// it does, and lets it go.
  Future<void> hold(
    WidgetTester tester,
    Duration held, {
    Duration? osRepeat,
  }) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    final tick = osRepeat ?? held;
    for (var at = Duration.zero; at < held; at += tick) {
      await tester.pump(tick);
      if (osRepeat != null) {
        expect(
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyX),
          isTrue,
          reason: 'the OS is told its repeat was taken — a Mac beeps at one '
              'that is not',
        );
      }
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
  }

  testWidgets('🎯a key held repeats with no repeat from the OS — an '
      'iPad\'s — from its delay on, and stops once let go', (tester) async {
    final acts = await pumpBound(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    expect(acts, [false], reason: 'the press acts at once');
    await tester.pump(_unsaid.delay - const Duration(milliseconds: 1));
    expect(acts, [false], reason: 'no repeat before the delay');
    await tester.pump(const Duration(milliseconds: 1));
    expect(acts, [false, true], reason: 'the first repeat, at the delay');
    await tester.pump(_unsaid.interval * 30);
    expect(acts.length, 32, reason: 'thirty more in thirty intervals');
    expect(acts.skip(1), everyElement(isTrue));

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await tester.pump(_unsaid.delay * 4);
    expect(acts.length, 32, reason: 'let go, it repeats no more');
  });

  testWidgets('🎯the OS\'s repeats add nothing: held as long, a key repeats '
      'as often with them as without', (tester) async {
    final acts = await pumpBound(tester);
    const held = Duration(seconds: 2);

    await hold(tester, held);
    final without = acts.length;
    acts.clear();
    await hold(tester, held, osRepeat: const Duration(milliseconds: 20));

    expect(without, greaterThan(30), reason: '⛔전제: it repeated');
    expect(acts.length, without);
  });

  group('at the OS\'s pace (Q1 = app-os-pace)', () {
    tearDown(() => HeldKeyRepeats.debugOsPace = null);

    testWidgets('🎯a key held repeats as late and as often as the OS\'s '
        'keyboard settings say', (tester) async {
      HeldKeyRepeats.debugOsPace = () async => (
        repeats: true,
        delay: const Duration(milliseconds: 250),
        interval: const Duration(milliseconds: 100),
      );
      final acts = await pumpBound(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
      await tester.pump(const Duration(milliseconds: 249));
      expect(acts, [false], reason: 'no repeat before the OS\'s delay');
      await tester.pump(const Duration(milliseconds: 1));
      expect(acts, [false, true], reason: 'the first, at the OS\'s delay');
      await tester.pump(const Duration(milliseconds: 500));
      expect(acts.length, 7, reason: 'five more, one every 100 ms');

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    });

    testWidgets('a key the OS says does not repeat does not', (tester) async {
      HeldKeyRepeats.debugOsPace = () async => (
        repeats: false,
        delay: const Duration(milliseconds: 250),
        interval: const Duration(milliseconds: 100),
      );
      final acts = await pumpBound(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
      await tester.pump(const Duration(seconds: 2));
      expect(acts, [false]);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    });
  });

  testWidgets('a key let go where the shortcuts do not hear it stops '
      'repeating — taken on its way, as a gate takes one', (tester) async {
    final acts = await pumpBound(tester, eatsTheRelease: true);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await tester.pump(_unsaid.delay * 2);

    expect(acts, [false]);
  });

  testWidgets('a key pressed while another is held is held in its place, '
      'as a keyboard repeats the last key pressed', (tester) async {
    final acts = await pumpBound(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
    await tester.pump(_unsaid.delay * 2);
    expect(acts, [false], reason: 'Q binds nothing: nothing repeats');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
  });
}
