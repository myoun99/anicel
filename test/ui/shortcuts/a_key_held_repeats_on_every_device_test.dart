import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/windows_key_state.dart';
import 'package:anicel/src/services/input/modifier_keys.dart';
import 'package:anicel/src/ui/debug/key_trace.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/held_key_repeats.dart';

/// 🔬Card a-held-flip-key-steps-once-on-the-ipad (H100): an iPad's engine
/// sends a key's press and release and no repeat between, while the other
/// four send the OS's — so a shortcut held repeats by the app's own clock
/// ([HeldKeyRepeats]), the same with the OS's repeats and without.
class _Step extends Intent {
  const _Step();
}

/// An intent no action takes.
class _Unbound extends Intent {
  const _Unbound();
}

/// [_Step]'s action, turned off.
class _StepOff extends Action<_Step> {
  @override
  bool isEnabled(_Step intent) => false;

  @override
  Object? invoke(_Step intent) => null;
}

/// The pace a test's OS says — none, so the app's own.
const _unsaid = HeldKeyRepeats.unsaid;

void main() {
  /// Each act of the bound key — true for one a repeat runs.
  ///
  /// [eatsTheRelease] stands a node between the focus and the shortcuts
  /// that takes a key's release before they hear it; [focused] has the
  /// focus.
  Future<List<bool>> pumpBound(
    WidgetTester tester, {
    bool eatsTheRelease = false,
    Map<ShortcutActivator, Intent> shortcuts = const {
      SingleActivator(LogicalKeyboardKey.keyX): _Step(),
    },
    Widget focused = const Focus(autofocus: true, child: SizedBox()),
  }) async {
    final acts = <bool>[];
    Object? act(Intent _) {
      acts.add(EditorShortcutManager.actsForARepeat);
      return null;
    }

    final bound = Shortcuts.manager(
      manager: EditorShortcutManager(keys: () => shortcuts),
      child: Actions(
        actions: {
          _Step: CallbackAction<_Step>(onInvoke: act),
          EditorActionIntent: CallbackAction<EditorActionIntent>(
            onInvoke: act,
          ),
        },
        child: Focus(
          onKeyEvent: (_, event) => eatsTheRelease && event is KeyUpEvent
              ? KeyEventResult.handled
              : KeyEventResult.ignored,
          child: focused,
        ),
      ),
    );
    await tester.pumpWidget(MaterialApp(home: bound));
    await tester.pump();
    return acts;
  }

  /// The key down is held [more], and what came due meanwhile is asked for —
  /// on the second frame after it (`onceTheHandIsHeard`).
  Future<void> heldFor(WidgetTester tester, Duration more) async {
    await tester.pump(more);
    await tester.pump();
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
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
  }

  testWidgets('🎯a key held repeats with no repeat from the OS — an '
      'iPad\'s — from its delay on, and stops once let go', (tester) async {
    final acts = await pumpBound(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    expect(acts, [false], reason: 'the press acts at once');
    await heldFor(tester, _unsaid.delay - const Duration(milliseconds: 1));
    expect(acts, [false], reason: 'no repeat before the delay');
    await heldFor(tester, const Duration(milliseconds: 1));
    expect(acts, [false, true], reason: 'the first repeat, at the delay');
    await heldFor(tester, _unsaid.interval * 30);
    expect(acts.length, 32, reason: 'thirty more in thirty intervals');
    expect(acts.skip(1), everyElement(isTrue));

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await heldFor(tester, _unsaid.delay * 4);
    expect(acts.length, 32, reason: 'let go, it repeats no more');
  });

  // 🐛(card a-sweep-begun-in-a-stall-opens-the-rows-menu, 2026-12-25): what
  // the hand did while the app stood still is heard after its clocks ring.
  testWidgets('🎯a key let go while the app stood still repeats nothing — not '
      'at its delay, nor once more on its way', (tester) async {
    final acts = await pumpBound(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await tester.binding.delayed(_unsaid.delay * 1.02);
    // The frame that was on its way.
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(acts, [false]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await heldFor(tester, _unsaid.delay);
    expect(acts, [false, false, true], reason: '⛔전제: it repeats');
    await tester.binding.delayed(_unsaid.interval);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await tester.pump();
    expect(acts.length, 3);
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
      await heldFor(tester, const Duration(milliseconds: 249));
      expect(acts, [false], reason: 'no repeat before the OS\'s delay');
      await heldFor(tester, const Duration(milliseconds: 1));
      expect(acts, [false, true], reason: 'the first, at the OS\'s delay');
      await heldFor(tester, const Duration(milliseconds: 500));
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
      await heldFor(tester, const Duration(seconds: 2));
      expect(acts, [false]);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    });
  });

  testWidgets('a key let go where the shortcuts do not hear it stops '
      'repeating — taken on its way, as a gate takes one', (tester) async {
    final acts = await pumpBound(tester, eatsTheRelease: true);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await heldFor(tester, _unsaid.delay * 2);

    expect(acts, [false]);
  });

  testWidgets('a key pressed while another is held is held in its place, '
      'as a keyboard repeats the last key pressed', (tester) async {
    final acts = await pumpBound(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ);
    await heldFor(tester, _unsaid.delay * 2);
    expect(acts, [false], reason: 'Q binds nothing: nothing repeats');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
  });

  testWidgets('a key\'s own binding is found before one that reads any '
      'key, as Flutter\'s own shortcuts find it', (tester) async {
    final acts = await pumpBound(
      tester,
      shortcuts: {
        const CharacterActivator('x'): const _Unbound(),
        const SingleActivator(LogicalKeyboardKey.keyX): const _Step(),
      },
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX, character: 'x');
    expect(acts, [false]);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
  });

  testWidgets('a key whose action is off is left to the rest, and repeats '
      'nothing, as Flutter\'s own shortcuts leave it', (tester) async {
    final acts = await pumpBound(
      tester,
      focused: Actions(
        actions: {_Step: _StepOff()},
        child: const Focus(autofocus: true, child: SizedBox()),
      ),
    );

    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX), isFalse);
    await heldFor(tester, _unsaid.delay * 2);
    expect(acts, isEmpty);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
  });

  /// 🗣️F-661 (유저 2026-12-07): 「스트로크중 어떨때는 컨트롤z 꾹눌러서 여러
  /// 언두 가능한데, 어떤때는 안되서 한번한번씩 눌러야함 … 원인불명」. On
  /// Windows a pen in range lets go of Ctrl in the engine's record at each
  /// move it makes, with the key still down ([ModifierKeys]), and puts it
  /// back at the next key the engine sends — so with the pen away a Ctrl+Z
  /// held walked on, and with it near stepped once.
  group('Ctrl held under a pen on Windows (F-661)', () {
    var windowsHoldsCtrl = true;
    setUp(() {
      windowsHoldsCtrl = true;
      ModifierKeys.debugWindowsKeyDown =
          (key) => windowsHoldsCtrl && key == vkControl;
    });
    tearDown(() => ModifierKeys.debugWindowsKeyDown = null);

    /// The engine putting its record of Ctrl in step — a key event no key
    /// made ([KeyEvent.synthesized]): Windows' lets go of Ctrl at a pen's
    /// move (`SyncModifiersIfNeeded`) and puts it back before the next key
    /// it sends (`SynchronizeCriticalPressedStates`) — handed in where the
    /// engine hands its keys.
    Future<void> engineSays(WidgetTester tester, ui.KeyEventType type) async {
      tester.binding.platformDispatcher.onKeyData!(
        ui.KeyData(
          timeStamp: Duration.zero,
          type: type,
          physical: PhysicalKeyboardKey.controlLeft.usbHidUsage,
          logical: LogicalKeyboardKey.controlLeft.keyId,
          character: null,
          synthesized: true,
        ),
      );
      await tester.pump();
    }

    /// Ctrl and [key] pressed and held, the first with a pen near.
    Future<void> holdUnderAPen(
      WidgetTester tester,
      LogicalKeyboardKey key,
    ) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(key);
      await engineSays(tester, ui.KeyEventType.up);
    }

    const ctrlX = {
      SingleActivator(LogicalKeyboardKey.keyX, control: true): _Step(),
    };

    testWidgets('🎯a Ctrl+X held repeats on with the record\'s Ctrl let go '
        'of, and stops once Windows lets go of it too', (tester) async {
      final acts = await pumpBound(tester, shortcuts: ctrlX);

      await holdUnderAPen(tester, LogicalKeyboardKey.keyX);
      await heldFor(tester, _unsaid.delay + _unsaid.interval * 10);
      expect(acts, [false, ...List.filled(11, true)]);

      windowsHoldsCtrl = false;
      await heldFor(tester, _unsaid.interval * 10);
      expect(acts.length, 12, reason: 'a bare X presses nothing');

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    });

    testWidgets('🎯Ctrl put back by the engine is no key pressed in X\'s '
        'place: a Ctrl+X held repeats on', (tester) async {
      final acts = await pumpBound(tester, shortcuts: ctrlX);

      await holdUnderAPen(tester, LogicalKeyboardKey.keyX);
      await engineSays(tester, ui.KeyEventType.down);
      expect(
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyX),
        isTrue,
        reason: 'the OS\'s repeat it came before is said already',
      );
      await heldFor(tester, _unsaid.delay + _unsaid.interval * 10);
      expect(acts.length, 12);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    testWidgets('the input inspector\'s line names what a repeat under a pen '
        'ran', (tester) async {
      final lines = <String>[];
      KeyTrace.sink = lines.add;
      addTearDown(() => KeyTrace.sink = null);
      await pumpBound(
        tester,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.keyX, control: true):
              EditorActionIntent('undo'),
        },
      );

      await holdUnderAPen(tester, LogicalKeyboardKey.keyX);
      await heldFor(tester, _unsaid.delay);
      expect(lines.last, endsWith('Key X (repeat) → undo (handled)'));

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    });

    testWidgets('a Ctrl+S held where a text field has the focus repeats '
        'on — no bare S the field keeps', (tester) async {
      final acts = await pumpBound(
        tester,
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.keyS, control: true): _Step(),
        },
        focused: const Material(child: TextField(autofocus: true)),
      );

      await holdUnderAPen(tester, LogicalKeyboardKey.keyS);
      await heldFor(tester, _unsaid.delay + _unsaid.interval * 10);
      expect(acts.length, 12);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyS);
    });
  });
}
