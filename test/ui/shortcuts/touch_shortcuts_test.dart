import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/input/holds_presses.dart';
import 'package:anicel/src/ui/input/presses_on_hold.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/shortcuts/touch_shortcuts.dart';

import '../../helpers/project_scratch_folder.dart';

/// R11-⑨: multi-finger touch shortcuts — the gesture recognizer, the
/// per-action bindings (defaults + overrides + persistence payload) and
/// the conflict surface.
void main() {
  group('TouchShortcutLayer', () {
    Future<List<TouchGesture>> pumpAndPerform(
      WidgetTester tester, {
      required int fingers,
      Duration hold = Duration.zero,
      Offset drift = Offset.zero,
    }) async {
      final fired = <TouchGesture>[];
      await tester.pumpWidget(
        MaterialApp(
          home: TouchShortcutLayer(
            onGesture: fired.add,
            child: const ColoredBox(color: Colors.black),
          ),
        ),
      );
      final gestures = [
        for (var finger = 0; finger < fingers; finger += 1)
          await tester.startGesture(Offset(100.0 + finger * 60, 200)),
      ];
      if (drift != Offset.zero) {
        await gestures.first.moveBy(drift);
      }
      if (hold > Duration.zero) {
        await tester.pump(hold);
      }
      for (final gesture in gestures) {
        // The recognizer measures EVENT timestamps; test events default to
        // zero, so the hold rides the up-event's stamp.
        await gesture.up(timeStamp: hold);
      }
      await tester.pump();
      return fired;
    }

    testWidgets('two/three/four-finger taps resolve', (tester) async {
      expect(await pumpAndPerform(tester, fingers: 2), [
        TouchGesture.twoFingerTap,
      ]);
      expect(await pumpAndPerform(tester, fingers: 3), [
        TouchGesture.threeFingerTap,
      ]);
      expect(await pumpAndPerform(tester, fingers: 4), [
        TouchGesture.fourFingerTap,
      ]);
    });

    testWidgets('a held release resolves to the hold gesture', (tester) async {
      expect(
        await pumpAndPerform(
          tester,
          fingers: 2,
          hold: const Duration(milliseconds: 700),
        ),
        [TouchGesture.twoFingerLongPress],
      );
    });

    testWidgets('movement (a pinch) and single fingers fire nothing', (
      tester,
    ) async {
      expect(
        await pumpAndPerform(tester, fingers: 2, drift: const Offset(60, 0)),
        isEmpty,
      );
      expect(await pumpAndPerform(tester, fingers: 1), isEmpty);
    });

    // Card an-undo-pressed-between-two-quick-strokes-is-lost-while-a-frame-
    // comes (2026-12-27): what is held under this lands a second time.
    for (final midway in [false, true]) {
      testWidgets('🚨fingers held on their way and handed on '
          '${midway ? 'with one still down' : 'once they are up'} make one '
          'gesture', (tester) async {
        final fired = <TouchGesture>[];
        final held = PressesOnHold();
        var holds = true;
        final hands = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            home: TouchShortcutLayer(
              onGesture: fired.add,
              child: HoldsPresses(
                held: held,
                holds: (_) => holds,
                onHeld: hands.add,
                child: const ColoredBox(color: Colors.black),
              ),
            ),
          ),
        );
        void handOn() {
          holds = false;
          held.handOn(hands.single);
        }

        final one = await tester.startGesture(const Offset(100, 200));
        final other = await tester.startGesture(const Offset(160, 200));
        await one.up();
        if (midway) {
          handOn();
        }
        await other.up();
        await tester.pump();
        expect(fired, [TouchGesture.twoFingerTap]);
        if (!midway) {
          handOn();
          await tester.pump();
        }

        expect(fired, [TouchGesture.twoFingerTap]);
      });
    }
  });

  group('touch bindings', () {
    test('defaults: two-finger tap = undo, three-finger tap = redo, '
        'four-finger tap = play/pause (PEN-7b)', () {
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);
      expect(
        bindings.actionIdForTouchGesture(TouchGesture.twoFingerTap),
        EditorActionIds.undo,
      );
      expect(
        bindings.actionIdForTouchGesture(TouchGesture.threeFingerTap),
        EditorActionIds.redo,
      );
      expect(
        bindings.actionIdForTouchGesture(TouchGesture.fourFingerTap),
        EditorActionIds.playbackToggle,
      );
    });

    test('overrides bind, unbind and reset; conflicts surface', () {
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);

      bindings.setTouchGesture(
        EditorActionIds.playbackToggle,
        TouchGesture.fourFingerTap,
      );
      expect(
        bindings.actionIdForTouchGesture(TouchGesture.fourFingerTap),
        EditorActionIds.playbackToggle,
      );

      // Binding the same gesture elsewhere surfaces BOTH as conflicted.
      bindings.setTouchGesture(
        EditorActionIds.onionSkinToggle,
        TouchGesture.fourFingerTap,
      );
      expect(
        bindings.touchConflictedActionIds,
        containsAll([
          EditorActionIds.playbackToggle,
          EditorActionIds.onionSkinToggle,
        ]),
      );

      // Explicit unbind kills a DEFAULT binding.
      bindings.setTouchGesture(EditorActionIds.undo, null);
      expect(
        bindings.actionIdForTouchGesture(TouchGesture.twoFingerTap),
        isNull,
      );
      bindings.resetAction(EditorActionIds.undo);
      expect(
        bindings.actionIdForTouchGesture(TouchGesture.twoFingerTap),
        EditorActionIds.undo,
      );
    });

    test('a gesture bound and one unbound come back at the '
        'next launch', () async {
      final directory = await Directory.systemTemp.createTemp('touch-test');
      deleteAfterSessionEnds(directory);
      final path = '${directory.path}/overrides.json';
      final bindings = EditorShortcutBindings(
        store: ShortcutSettingsStore(filePath: path),
      );
      addTearDown(bindings.dispose);
      // No action holds a two-finger hold out of the box.
      bindings.setTouchGesture(
        EditorActionIds.onionSkinToggle,
        TouchGesture.twoFingerLongPress,
      );
      // An unbind is an answer too: the default must not be back.
      bindings.setTouchGesture(EditorActionIds.undo, null);
      await bindings.pendingPersist;

      final restored = EditorShortcutBindings(
        store: ShortcutSettingsStore(filePath: path),
      );
      addTearDown(restored.dispose);
      await restored.restore();
      expect(
        restored.actionIdForTouchGesture(TouchGesture.twoFingerLongPress),
        EditorActionIds.onionSkinToggle,
      );
      expect(
        restored.actionIdForTouchGesture(TouchGesture.twoFingerTap),
        isNull,
      );
    });
  });
}
