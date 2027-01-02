import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/windows_key_state.dart'
    show vkControl, vkMenu, vkShift;
import 'package:anicel/src/services/input/key_in_the_hand.dart';
import 'package:anicel/src/services/input/modifier_keys.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/temporary_tool.dart';
import 'package:anicel/src/ui/canvas/canvas_line_hold.dart';
import 'package:anicel/src/ui/canvas/canvas_press.dart';
import 'package:anicel/src/ui/canvas/canvas_under_the_hand.dart';
import 'package:anicel/src/ui/canvas/canvas_view_hold.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_key_funnel.dart';
import 'package:anicel/src/ui/shortcuts/editor_key_holds.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart'
    show modifiersAloneActivator;
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';

import '../../helpers/a_hold_over.dart';

/// 🗣️I-15 (유저 2026-09-11): 「단축키에 이동? 추가 … 기본값을 … 스페이스바로
/// 이동 … 스포이드는 그대로 해서 누르는동안 툴 바뀌도록. 툴 바껴서 해당툴을
/// 사용한다는 심플한 규칙」 — one law for every held input: while it is held
/// its action is in force, and letting go ends it.
///
/// The road is the shell's own: the shortcut manager with the holds on it,
/// a focus inside, and the keyboard's real events.
void main() {
  late ToolHoldMemory memory;
  late ValueNotifier<BrushToolState> tool;
  late ValueNotifier<bool> strokeLive;
  late EditorShortcutBindings bindings;
  late EditorKeyHolds holds;

  /// Whether the test took the shell away itself ([shellGoesAway]) — the
  /// holds are disposed once.
  var shellGone = false;

  /// The shell goes away: its holds are disposed.
  void shellGoesAway() {
    shellGone = true;
    holds.dispose();
  }

  Widget road(Widget focused) => MaterialApp(
    home: Shortcuts.manager(
      manager: EditorShortcutManager(
        keys: () => bindings.shortcuts,
        onHoldKey: holds.engage,
      ),
      child: Material(child: focused),
    ),
  );

  /// What stands for a canvas the hand is on ([CanvasUnderTheHand]).
  final aCanvas = Object();

  Future<void> pumpRoad(
    WidgetTester tester, {
    Widget Function()? focused,
    bool handOnACanvas = true,
  }) async {
    memory = ToolHoldMemory();
    tool = ValueNotifier(BrushToolState.defaults);
    addTearDown(tool.dispose);
    strokeLive = ValueNotifier(false);
    addTearDown(strokeLive.dispose);
    // The registry's own keys — an install opens on Clip Studio's (I-63-Q5).
    bindings = EditorShortcutBindings()..setPreset(ShortcutPreset.anicel);
    holds = EditorKeyHolds(
      bindings: bindings,
      temporaryTool: holdOver(tool, memory: memory),
      strokeLive: strokeLive,
    );
    // The hand on a canvas, where Alt is the eyedropper (F-658-Q2).
    CanvasUnderTheHand.report(aCanvas, aimed: handOnACanvas);
    addTearDown(() => CanvasUnderTheHand.report(aCanvas, aimed: false));
    shellGone = false;
    addTearDown(() {
      if (!shellGone) {
        holds.dispose();
      }
    });
    await tester.pumpWidget(
      road(
        focused?.call() ??
            const Focus(autofocus: true, child: SizedBox.expand()),
      ),
    );
    await tester.pump();
  }

  testWidgets('Space held is the pan: taken whole, repeats and all — and '
      'letting go lets go', (tester) async {
    await pumpRoad(tester);
    expect(CanvasViewHold.held.value, isNull);

    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.space), isTrue);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    expect(await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space), isTrue);
    expect(CanvasViewHold.held.value, ViewHold.pan);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
  });

  /// 🐛Card a-held-key-sent-without-its-scan-code-is-never-let-go (the
  /// Surface's hand, 2026-12-27): a Space a program pressed with no scan code
  /// held the view for good, and every stroke after it moved the view.
  testWidgets('🚨a key whose release the app is never handed is let go at the '
      'next move of the hand, and not before', (tester) async {
    addTearDown(() => KeyInTheHand.debugIsDownNow = null);
    await pumpRoad(tester);
    final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: Offset.zero);
    addTearDown(hand.removePointer);
    for (final (key, holds) in [
      (LogicalKeyboardKey.space, () => CanvasViewHold.held.value != null),
      (LogicalKeyboardKey.keyV, () => CanvasLineHold.held.value),
    ]) {
      var down = true;
      KeyInTheHand.debugIsDownNow = (_) => down;
      await tester.sendKeyDownEvent(key);
      await hand.moveBy(const Offset(3, 0));
      expect(holds(), isTrue, reason: '$key');

      down = false;
      expect(holds(), isTrue, reason: '⛔premise: nobody told of $key');
      await hand.moveBy(const Offset(3, 0));
      expect(holds(), isFalse, reason: '$key');

      await tester.sendKeyUpEvent(key);
      KeyInTheHand.debugIsDownNow = null;
    }
  });

  // The same card, held: 검증/서피스 2027-01-02, 「누르고 있는 동안 화면이 안
  // 끌리고 획이 그어진다」.
  testWidgets('🚨a key the record lost as it went down is held for as long as '
      'the keyboard says it is down', (tester) async {
    addTearDown(() => KeyInTheHand.debugIsDownNow = null);
    await pumpRoad(tester);
    final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: Offset.zero);
    addTearDown(hand.removePointer);
    // As Windows' engine hands it over: the key and the release of another
    // key of its place at once, both in the record before the shortcuts hear
    // the press.
    const nowhere = PhysicalKeyboardKey(0x1600000000);
    void pressedAt(LogicalKeyboardKey other) {
      const press = KeyDownEvent(
        physicalKey: nowhere,
        logicalKey: LogicalKeyboardKey.space,
        timeStamp: Duration.zero,
      );
      HardwareKeyboard.instance
        ..handleKeyEvent(press)
        ..handleKeyEvent(
          KeyUpEvent(
            physicalKey: nowhere,
            logicalKey: other,
            timeStamp: Duration.zero,
            synthesized: true,
          ),
        );
      expect(holds.engage(press), KeyEventResult.handled);
    }

    // The Korean keyboard's and the Japanese one's.
    for (final other in [
      LogicalKeyboardKey.controlRight,
      LogicalKeyboardKey.capsLock,
    ]) {
      var down = true;
      KeyInTheHand.debugIsDownNow = (_) => down;
      pressedAt(other);
      for (var moves = 0; moves < 3; moves += 1) {
        await hand.moveBy(const Offset(3, 0));
        expect(CanvasViewHold.held.value, ViewHold.pan, reason: '$other');
      }
      down = false;
      await hand.moveBy(const Offset(3, 0));
      expect(CanvasViewHold.held.value, isNull, reason: '$other');
    }

    // Where no keyboard can be asked, one that is in neither is not down.
    KeyInTheHand.debugIsDownNow = null;
    pressedAt(LogicalKeyboardKey.controlRight);
    await hand.moveBy(const Offset(3, 0));
    expect(CanvasViewHold.held.value, isNull);
  });

  testWidgets('a key that went down in a stroke and whose release the app is '
      'never handed is the next press\'s own again', (tester) async {
    addTearDown(() => KeyInTheHand.debugIsDownNow = null);
    await pumpRoad(tester);
    var down = true;
    KeyInTheHand.debugIsDownNow = (_) => down;
    strokeLive.value = true;
    // A program's, from a place of its own: the keyboard's comes after it.
    const elsewhere = PhysicalKeyboardKey.keyB;
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.space,
      physicalKey: elsewhere,
    );
    strokeLive.value = false;
    down = false;
    final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: Offset.zero);
    addTearDown(hand.removePointer);
    await hand.moveBy(const Offset(3, 0));
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.space,
      physicalKey: elsewhere,
    );

    down = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await hand.moveBy(const Offset(3, 0));
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
  });

  // 🗣️I-88 (유저 2026-10-09): 「지금 스페이스바는 이동이니까
  // 스페이스바+컨트롤상태에선 회전으로 작동하도록」 — and ↩️I-88-Q1
  // (2026-10-10): 「Anicel 배치도 Shift+Space」.
  testWidgets('Shift+Space held turns the view — taken whole, and letting go '
      'lets go', (tester) async {
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.space), isTrue);
    expect(CanvasViewHold.held.value, ViewHold.turn);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  testWidgets('the pan and the turn are a STATE of the keys: Shift pressed '
      'under a held Space turns, and let go pans again', (tester) async {
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.pan);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(CanvasViewHold.held.value, ViewHold.turn);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(CanvasViewHold.held.value, ViewHold.pan);

    // A modifier that makes the press neither keeps the hold as it is —
    // Ctrl among them, the turn's key until I-88-Q1.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(
      CanvasViewHold.held.value,
      isNull,
      reason: 'Shift with no view key held holds nothing',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  // 🗣️I-61 (유저 2026-10-16): 「마우스던 펜이던 … 그림 그리는 동작이라면
  // 해야하는건데」 — on Windows a pen's or a finger's move lets go of Shift
  // in the engine's record with the key still down, and the real release
  // that comes after is dropped: no event says so (`ModifierKeys`).
  testWidgets('🚨Shift+Space stays the turn when the engine lets go of Shift '
      'under a pen — and let go with no key event, the next press pans', (
    tester,
  ) async {
    var windowsHoldsShift = false;
    ModifierKeys.debugWindowsKeyDown = (key) =>
        key == vkShift && windowsHoldsShift;
    addTearDown(() => ModifierKeys.debugWindowsKeyDown = null);
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(canvasPressPans(kPrimaryButton), isTrue);

    // Shift pressed under the held Space, then the engine lets go of it at
    // the pen's next move — and then the hand does, unheard.
    Future<void> shiftUnderAPen() async {
      windowsHoldsShift = true;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(CanvasViewHold.held.value, ViewHold.turn);
      expect(canvasPressTurns(kPrimaryButton), isTrue);
      expect(canvasPressPans(kPrimaryButton), isFalse);
      windowsHoldsShift = false;
      expect(CanvasViewHold.held.value, ViewHold.turn, reason: 'premise');
    }

    // Each press reader asks first once, so neither leans on the other's
    // asking.
    await shiftUnderAPen();
    expect(canvasPressTurns(kPrimaryButton), isFalse);
    await shiftUnderAPen();
    expect(canvasPressPans(kPrimaryButton), isTrue);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(canvasPressMovesTheView(kPrimaryButton), isFalse);
  });

  testWidgets('a focused text field keeps its space bar — no pan', (
    tester,
  ) async {
    await pumpRoad(tester, focused: () => const TextField(autofocus: true));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
  });

  // 🗣️a-focused-button-is-not-pressed-by-enter-or-space-Q1 = move (유저
  // 2026-12-17: 「Space 는 이동 — Enter 만 버튼」): where the editor's keys
  // are laid, a held key wins over the button the keyboard is on — F-450-Q1's
  // 「Space 로 눌린다」 gives way here. The button is pressed by Enter.
  testWidgets('🚨a button with the keyboard on it does not take the space '
      'bar: Space held is the pan, and the button is not pressed', (
    tester,
  ) async {
    final pressed = <String>[];
    await pumpRoad(
      tester,
      focused: () => FilledButton(
        autofocus: true,
        onPressed: () => pressed.add('出力'),
        child: const Text('出力'),
      ),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(CanvasViewHold.held.value, isNull);
    expect(pressed, isEmpty);
  });

  testWidgets('the pan follows its binding: moved to Z, Z holds it and Space '
      'does not — a chord it was not bound as is not it, and two keys '
      'bound to it are one hold', (tester) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.canvasPanHold, const [
      SingleActivator(LogicalKeyboardKey.keyZ),
      SingleActivator(LogicalKeyboardKey.keyX),
    ]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    // The character a real keyboard types here — a typed form for letters
    // would take exactly this for Z.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ, character: 'Z');
    expect(CanvasViewHold.held.value, isNull, reason: 'Shift+Z is not Z');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    expect(CanvasViewHold.held.value, ViewHold.pan, reason: 'X still holds it');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    expect(CanvasViewHold.held.value, isNull);
  });

  // 🚨A KEY IS THE CHARACTER IT TYPES (a-key-is-the-character-it-types): a
  // held key asks the same forms the shortcut map is built from. On a JIS
  // keyboard `'` is Shift+7 — `7` with Shift held, typing `'`.
  testWidgets('the pan moved to `\'` is held by a JIS Shift+7', (
    tester,
  ) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.canvasPanHold, const [
      SingleActivator(LogicalKeyboardKey.quoteSingle),
    ]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.digit7, character: "'");
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.digit7);
    expect(CanvasViewHold.held.value, isNull, reason: 'letting go lets go');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  // 🗣️a-turn-outlives-the-alt-let-go-under-tvpaint-keys-Q1 a (유저
  // 2026-12-16, 「더 눌려도 그대로」): a hold is held while its keys are,
  // more held or not. ↩️Shift+Space was nobody's with the turn unbound —
  // a key pressed with a modifier past its own pressed nothing.
  testWidgets('Shift+Space with the turn unbound is the pan — Shift more '
      'than its keys', (tester) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.canvasRotateHold, const []);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space, character: ' ');
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  // The ties of -Q1 a's 「키가 더 많은 홀드가 이긴다」, which no preset
  // reaches — each holds the view with keys of its own count — and keys
  // rebound to one count do: both are kept from before it (59fe01c9c~1),
  // which asked the turn first and let the latest press set the view.
  testWidgets('one press that is the turn and the pan with as many keys is '
      'the turn', (tester) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.canvasPanHold, const [
      SingleActivator(LogicalKeyboardKey.space, control: true),
    ]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space, character: ' ');
    expect(CanvasViewHold.held.value, ViewHold.turn);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(
      CanvasViewHold.held.value,
      ViewHold.pan,
      reason: 'premise: Ctrl+Space alone is the pan',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  });

  testWidgets('two presses holding the view with as many keys: the latest '
      'holds it, in either order', (tester) async {
    await pumpRoad(tester);
    bindings
      ..setActivators(EditorActionIds.canvasPanHold, const [
        SingleActivator(LogicalKeyboardKey.keyH),
      ])
      ..setActivators(EditorActionIds.canvasRotateHold, const [
        SingleActivator(LogicalKeyboardKey.keyR),
      ]);

    for (final (first, second, latest) in [
      (LogicalKeyboardKey.keyH, LogicalKeyboardKey.keyR, ViewHold.turn),
      (LogicalKeyboardKey.keyR, LogicalKeyboardKey.keyH, ViewHold.pan),
    ]) {
      await tester.sendKeyDownEvent(first);
      await tester.sendKeyDownEvent(second);
      expect(CanvasViewHold.held.value, latest, reason: '$first, then $second');
      await tester.sendKeyUpEvent(second);
      await tester.sendKeyUpEvent(first);
      expect(CanvasViewHold.held.value, isNull);
    }
  });

  /// 🗣️F-299 (유저 2026-10-05): 「채우기 도구인상태에서 스포이드 단축키로 도구
  /// 안바뀜. **어떤 도구 들고있던 규칙 만들지말고 법 통일해서 작동하도록**」.
  /// ↩️The hold took only over the brush, the eraser and the bucket.
  ///
  /// 🗣️F-714-Q1 (유저 2026-12-16 「겹치는경우는 그냥 b로」): the three
  /// tools whose drag reads Alt hand an Alt held BEFORE a press to the
  /// hold too — pressed during the drag, it is theirs. ↩️They kept it
  /// (F-299-Q1, F-672-Q1).
  testWidgets('🚨Alt IS the eyedropper while held, whatever tool is in hand '
      '— the select, move and shape tools too; letting go returns the '
      'tool it replaced', (tester) async {
    await pumpRoad(tester);
    for (final inHand in CanvasTool.values) {
      tool.value = tool.value.copyWith(tool: inHand);
      expect(
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft),
        isFalse,
        reason: 'Alt passes on — it still modifies what it is held with',
      );
      expect(tool.value.tool, CanvasTool.eyedropper, reason: '$inHand');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(tool.value.tool, inHand);
      expect(memory.sprangFrom, isNull);
    }
  });

  // 🗣️F-658-Q2 (유저 2026-12-08): 「Alt 는 손이 있는 곳의 것」 — Alt held
  // with the pointer on a canvas is the eyedropper; over a timeline's or a
  // conte's cells it is their zoom alone, the tool as it was; held as the
  // pointer comes onto a canvas, the eyedropper then.
  testWidgets('🚨Alt held with the hand on no canvas leaves the tool as it '
      'was; coming onto one it is the eyedropper, and leaving every one '
      'gives the tool back', (tester) async {
    await pumpRoad(tester, handOnACanvas: false);

    expect(
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft),
      isFalse,
      reason: 'Alt passes on — the zoom under the hand still reads it',
    );
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush);
    expect(memory.sprangFrom, isNull, reason: 'no hold was taken');

    CanvasUnderTheHand.report(aCanvas, aimed: true);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper);

    CanvasUnderTheHand.report(aCanvas, aimed: false);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush);

    CanvasUnderTheHand.report(aCanvas, aimed: true);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper, reason: 'and back on');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);
  });

  testWidgets('an Alt let go before the hand came onto a canvas takes '
      'nothing when it comes', (tester) async {
    await pumpRoad(tester, handOnACanvas: false);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);

    CanvasUnderTheHand.report(aCanvas, aimed: true);
    await tester.pump();

    expect(tool.value.tool, CanvasTool.brush);
  });

  testWidgets('a press in flight still has its tool when the hand comes '
      'onto a canvas with Alt held — the eyedropper waits for its end', (
    tester,
  ) async {
    await pumpRoad(tester, handOnACanvas: false);
    // Held before the press (a key pressed in it is the press's —
    // F-714-Q3 a), waiting for the hand.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    strokeLive.value = true;
    CanvasUnderTheHand.report(aCanvas, aimed: true);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush);

    strokeLive.value = false;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  });

  testWidgets('a press in flight keeps the eyedropper when the hand leaves '
      'every canvas with Alt held — the tool comes back at its end', (
    tester,
  ) async {
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper, reason: '⛔premise');
    strokeLive.value = true;
    CanvasUnderTheHand.report(aCanvas, aimed: false);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper);

    strokeLive.value = false;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  });

  testWidgets('both Alt keys are one hold — the tool returns only when the '
      'last of them lets go', (tester) async {
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
    expect(tool.value.tool, CanvasTool.eyedropper);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
    expect(
      tool.value.tool,
      CanvasTool.eyedropper,
      reason: 'the left Alt still holds it',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);
  });

  // 🗣️F-714-Q3 a (유저 2026-12-16, 「놓을 때까지 도구의 것」): a key that
  // goes down in the middle of a press is the press's till it is let go.
  // ↩️It waited for the stroke to end and then took the tool (I-110,
  // 검증/서피스 11-17).
  testWidgets('🚨an Alt that comes down mid-stroke is the stroke\'s till '
      'it is let go — the stroke ends and nothing is taken; pressed '
      'again, it is the eyedropper', (tester) async {
    await pumpRoad(tester);
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);

    strokeLive.value = false;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush, reason: 'the hand up, Alt held');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.eyedropper, reason: 'pressed again');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);
  });

  testWidgets('a Space that comes down mid-stroke is spent on the stroke — '
      'no pan for the press after it, till it is pressed again', (
    tester,
  ) async {
    await pumpRoad(tester);
    strokeLive.value = true;
    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.space), isTrue);
    expect(CanvasViewHold.held.value, isNull);
    strokeLive.value = false;
    await tester.pump();
    expect(CanvasViewHold.held.value, isNull, reason: 'the hand up');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.pan, reason: 'again');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
  });

  testWidgets('a Shift that locks a stroke stays the stroke\'s — the Space '
      'after it pans, and the Shift pressed again turns', (tester) async {
    await pumpRoad(tester);
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    strokeLive.value = false;
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    expect(CanvasViewHold.held.value, ViewHold.turn);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
  });

  // Card a-held-modifiers-repeat-is-heard-as-a-press: under a pen's move
  // Windows' engine lets go of Shift with the key still down, and hands the
  // key's next repeat on as a new key-down (`ModifierKeys`).
  testWidgets('🚨a Shift held before the stroke and gone down again under '
      'the pen is not the stroke\'s — the Space after it turns', (
    tester,
  ) async {
    var windowsHoldsShift = true;
    ModifierKeys.debugWindowsKeyDown = (key) =>
        key == vkShift && windowsHoldsShift;
    addTearDown(() => ModifierKeys.debugWindowsKeyDown = null);
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    strokeLive.value = true;
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    strokeLive.value = false;
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.turn);
    windowsHoldsShift = false;
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
  });

  testWidgets('a Shift held before the stroke, let go in it and pressed '
      'again, is the stroke\'s — the Space after it pans', (tester) async {
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    strokeLive.value = true;
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    strokeLive.value = false;
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
  });

  testWidgets('a stroke that ends inside a TEARDOWN — a panel unmounting '
      'mid-stroke — switches the tool after it, never inside it', (
    tester,
  ) async {
    Widget deck({required bool panel}) => Column(
      children: [
        const Focus(autofocus: true, child: SizedBox(height: 10)),
        ValueListenableBuilder<BrushToolState>(
          valueListenable: tool,
          builder: (context, state, _) => Text(state.tool.name),
        ),
        if (panel) _EndsTheStrokeOnDispose(strokeLive),
      ],
    );
    await pumpRoad(
      tester,
      focused: () => deck(panel: true),
      handOnACanvas: false,
    );
    // Held before the press, waiting for the hand — which comes onto a
    // canvas in the middle of the stroke (F-714-Q3 a: a key pressed in
    // it would be the stroke's).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    strokeLive.value = true;
    CanvasUnderTheHand.report(aCanvas, aimed: true);
    await tester.pump();
    expect(find.text(CanvasTool.brush.name), findsOneWidget);

    await tester.pumpWidget(road(deck(panel: false)));
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(find.text(CanvasTool.eyedropper.name), findsOneWidget);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();
    expect(find.text(CanvasTool.brush.name), findsOneWidget);
  });

  testWidgets('a held key and a held pen button share ONE road: when they '
      'overlap, the tool from before either of them comes back', (
    tester,
  ) async {
    await pumpRoad(tester);
    // PEN-7a: the barrel button mapped to the eraser, held.
    final penButton = holdOver(tool, memory: memory);
    penButton.hold(CanvasTool.eraser);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.eyedropper);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);
    penButton.release(keep: false);
    expect(tool.value.tool, CanvasTool.brush);

    // A mapping that KEEPS the tool leaves it in hand.
    penButton.hold(CanvasTool.eraser);
    penButton.release(keep: true);
    expect(tool.value.tool, CanvasTool.eraser);
    expect(memory.sprangFrom, isNull);
  });

  testWidgets('🚨F-232: a window that loses the OS\'s focus lets go of every '
      'hold — the pan AND the eyedropper — because the key will be let go '
      'where this window never hears it', (tester) async {
    await pumpRoad(tester);
    tool.value = tool.value.copyWith(tool: CanvasTool.brush);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(CanvasViewHold.held.value, ViewHold.pan);
    expect(tool.value.tool, CanvasTool.eyedropper, reason: 'fixture');

    holds.letGoOfEverything();

    expect(CanvasViewHold.held.value, isNull);
    expect(tool.value.tool, CanvasTool.brush, reason: 'the tool it replaced');
    // The releases the other app got are never heard; one that does come
    // back later finds nothing to end.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(tool.value.tool, CanvasTool.brush);
  });

  testWidgets('and an Alt that came down mid-stroke, the stroke\'s, is let '
      'go of too', (tester) async {
    await pumpRoad(tester);
    tool.value = tool.value.copyWith(tool: CanvasTool.brush);
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush, reason: 'fixture: the stroke\'s');

    holds.letGoOfEverything();
    strokeLive.value = false;
    await tester.pump();

    expect(
      tool.value.tool,
      CanvasTool.brush,
      reason: 'a key the window lost is not taken when the stroke ends',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  });

  // 🗣️I-119 (유저 2026-10-21): 「… 누르고있으면 저번에 찍은 마지막 dab? 점
  // 부터 현재 호버중인 커서까지 라이브로 직선 보여주고」 — I-119-Q1 put it on
  // a key of its own (Z), I-119-Q2: 「도중에 … 키를 떼면 취소임」, and
  // I-119-Q6 (유저 2026-12-18) moved it: 「모든 프리셋 직선 V로」.
  testWidgets('V held is the line from the last stroke: taken whole, repeats '
      'and all — and letting go lets go', (tester) async {
    await pumpRoad(tester);
    expect(CanvasLineHold.held.value, isFalse);

    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV), isTrue);
    expect(CanvasLineHold.held.value, isTrue);
    expect(await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyV), isTrue);
    expect(CanvasLineHold.held.value, isTrue);
    expect(CanvasViewHold.held.value, isNull, reason: 'it holds no view');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
    expect(CanvasLineHold.held.value, isFalse);
  });

  testWidgets('⛔Ctrl+V is the paste, not the line — and Shift+V, no '
      'action''s own, is the line still: Shift held first takes its eight '
      'ways (「정확히 묶인 쪽이 먼저」)', (tester) async {
    await pumpRoad(tester);
    for (final (modifier, line) in [
      (LogicalKeyboardKey.controlLeft, false),
      (LogicalKeyboardKey.shiftLeft, true),
    ]) {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
      expect(CanvasLineHold.held.value, line, reason: '$modifier');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(modifier);
    }
  });

  testWidgets('a focused text field keeps its V — no line', (tester) async {
    await pumpRoad(tester, focused: () => const TextField(autofocus: true));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
    expect(CanvasLineHold.held.value, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);
  });

  testWidgets('the line follows its binding, and a window that loses the '
      'OS\'s focus or a shell that goes away lets go of it', (tester) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.canvasLineHold, const [
      SingleActivator(LogicalKeyboardKey.keyL),
    ]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyV);
    expect(CanvasLineHold.held.value, isFalse, reason: 'V is not it now');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyV);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyL);
    expect(CanvasLineHold.held.value, isTrue);
    holds.letGoOfEverything();
    expect(CanvasLineHold.held.value, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyL);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyL);
    expect(CanvasLineHold.held.value, isTrue);
    shellGoesAway();
    expect(CanvasLineHold.held.value, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyL);
  });

  testWidgets('a shell that goes away lets go of the pan', (tester) async {
    await pumpRoad(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, ViewHold.pan);

    shellGoesAway();
    expect(CanvasViewHold.held.value, isNull);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    expect(CanvasViewHold.held.value, isNull);
  });

  testWidgets('🚨I-7: pointed at another project\'s stroke, the holds wait on '
      'THAT one — the one they left no longer counts', (tester) async {
    await pumpRoad(tester);
    final onScreen = ValueNotifier(true);
    addTearDown(onScreen.dispose);
    holds.strokeLive = onScreen;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush, reason: 'its stroke is live');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);

    onScreen.value = false;
    strokeLive.value = true;
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(
      tool.value.tool,
      CanvasTool.eyedropper,
      reason: 'the project behind drawing a stroke takes no key',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    strokeLive.value = false;
    expect(tool.value.tool, CanvasTool.brush);
  });

  // 🗣️F-603 (유저 2026-11-16): 「tvp의 캔버스 누르는동안 이동 단축키는
  // alt인데 비어있음. … 이미 쓰는거있으면 옮기거나」.
  group("under TVPaint's keys, the view is held on modifiers alone", () {
    /// The road under TVPaint's keys — the turn on the program's own
    /// Ctrl+Alt (F-603-Q2).
    Future<void> pumpTvpaint(WidgetTester tester) async {
      await pumpRoad(tester);
      bindings.setPreset(ShortcutPreset.tvpaint);
      await tester.pumpWidget(
        road(const Focus(autofocus: true, child: SizedBox.expand())),
      );
      await tester.pump();
    }

    testWidgets('🚨Alt held pans, and passes on — it still modifies what it '
        'is held with; letting go lets go', (tester) async {
      await pumpTvpaint(tester);
      expect(
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft),
        isFalse,
      );
      expect(CanvasViewHold.held.value, ViewHold.pan);
      expect(
        tool.value.tool,
        CanvasTool.brush,
        reason: "Clip Studio's eyedropper on Alt has no key here",
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, isNull);
    });

    testWidgets('a turn held on Ctrl+Alt is a STATE of the keys, whichever '
        'went down first — and Ctrl let go pans again', (tester) async {
      await pumpTvpaint(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(CanvasViewHold.held.value, isNull, reason: 'Ctrl alone is not');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, ViewHold.turn);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(CanvasViewHold.held.value, ViewHold.pan);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlRight);
      expect(CanvasViewHold.held.value, ViewHold.turn);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, isNull);
    });

    // 🗣️F-714-Q3 a: the pan is no wait-and-take either.
    testWidgets('🚨an Alt that comes down mid-stroke pans nothing — not '
        'the press after it either, till it is pressed again', (
      tester,
    ) async {
      await pumpTvpaint(tester);
      strokeLive.value = true;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, isNull);
      strokeLive.value = false;
      await tester.pump();
      expect(CanvasViewHold.held.value, isNull, reason: 'the hand up');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, ViewHold.pan, reason: 'again');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    });

    // 🗣️F-714 (유저 2026-12-16): 「tvp기반 단축키, alt가 캔버스 팬일때,
    // 변형중에 alt로 팬하려 해도 동작안함」 — and -Q1 b: held before a
    // press, the pan and the turn are the press's whatever tool is in
    // hand. ↩️The select, move and shape tools kept every Alt from them.
    testWidgets('🚨the pan, and a turn on Ctrl+Alt in either order, hold '
        'whatever tool is in hand — the three whose drag reads Alt too', (
      tester,
    ) async {
      await pumpTvpaint(tester);
      for (final inHand in CanvasTool.values) {
        tool.value = tool.value.copyWith(tool: inHand);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        expect(CanvasViewHold.held.value, ViewHold.pan, reason: '$inHand');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        expect(
          CanvasViewHold.held.value,
          ViewHold.turn,
          reason: '$inHand, Ctrl after',
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(CanvasViewHold.held.value, ViewHold.pan, reason: '$inHand');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        expect(CanvasViewHold.held.value, isNull, reason: '$inHand');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
        expect(
          CanvasViewHold.held.value,
          ViewHold.turn,
          reason: '$inHand, Alt after',
        );
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
        expect(CanvasViewHold.held.value, isNull, reason: '$inHand');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }
    });

    // Card a-held-modifiers-repeat-is-heard-as-a-press: on Windows a pen's
    // move lets go of Ctrl in the engine's record with the key still down,
    // and the release that comes after is dropped (`ModifierKeys`).
    testWidgets('🚨a turn held on Ctrl+Alt stays when the engine lets go of '
        'Ctrl under a pen — and Ctrl let go unheard is found at the pen\'s '
        'next move, which pans again', (tester) async {
      var windowsHolds = {vkMenu, vkControl};
      ModifierKeys.debugWindowsKeyDown = (key) => windowsHolds.contains(key);
      addTearDown(() => ModifierKeys.debugWindowsKeyDown = null);
      await pumpTvpaint(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(CanvasViewHold.held.value, ViewHold.turn);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(
        CanvasViewHold.held.value,
        ViewHold.turn,
        reason: 'the key-up the engine made up',
      );

      windowsHolds = {vkMenu};
      expect(CanvasViewHold.held.value, ViewHold.turn, reason: 'premise');
      final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await pen.addPointer(location: const Offset(5, 5));
      await pen.moveTo(const Offset(6, 6));
      expect(CanvasViewHold.held.value, ViewHold.pan);

      windowsHolds = {};
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, isNull);
      await pen.removePointer();
    });
  });


  // 🗣️F-603-Q1 (유저 2026-11-16): 「뗐을 때 — 그 사이에 다른 키나 클릭이
  // 없었으면 발동」. The shell's road whole: the funnel a bound key runs
  // into, the holds hearing every key and pointer before it.
  group('a pressed action on modifiers alone runs as they are let go', () {
    late List<String> ran;

    Future<void> pumpFunnel(
      WidgetTester tester,
      Map<String, SingleActivator> keys,
    ) async {
      await pumpRoad(tester);
      keys.forEach((id, key) => bindings.setActivators(id, [key]));
      ran = [];
      await tester.pumpWidget(
        MaterialApp(
          home: EditorKeyFunnel(
            road: (
              bindings: bindings,
              onHoldKey: holds.engage,
              invoke: ran.add,
            ),
            child: const Material(
              child: Focus(autofocus: true, child: SizedBox.expand()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    const undo = EditorActionIds.undo;
    const redo = EditorActionIds.redo;

    testWidgets('🚨Ctrl let go with nothing after it runs Ctrl alone\'s — at '
        'the release, not the press', (tester) async {
      await pumpFunnel(tester, {undo: modifiersAloneActivator(control: true)});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(ran, isEmpty, reason: 'Ctrl+Z goes through Ctrl on its way');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ran, [undo]);
    });

    testWidgets('a key after it, or a click, and Ctrl alone runs nothing', (
      tester,
    ) async {
      await pumpFunnel(tester, {undo: modifiersAloneActivator(control: true)});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ran, isEmpty, reason: 'Ctrl+F9');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tapAt(const Offset(10, 10));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ran, isEmpty, reason: 'a Ctrl+click');
    });

    testWidgets('Ctrl+Alt let go runs Ctrl+Alt\'s — not Ctrl\'s, nor Alt\'s '
        'as the other comes up after', (tester) async {
      await pumpFunnel(tester, {
        undo: modifiersAloneActivator(control: true),
        redo: modifiersAloneActivator(control: true, alt: true),
      });
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ran, [redo]);
    });

    testWidgets('🚨a Ctrl key-up the engine makes up under a pen, the key '
        'still down, runs nothing', (tester) async {
      ModifierKeys.debugWindowsKeyDown = (key) => key == vkControl;
      addTearDown(() => ModifierKeys.debugWindowsKeyDown = null);
      await pumpFunnel(tester, {undo: modifiersAloneActivator(control: true)});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ran, isEmpty);
    });
  });
  testWidgets('the eyedropper follows its binding: moved off Alt, Alt holds '
      'nothing and its key holds it', (tester) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.eyedropperHold, const [
      SingleActivator(LogicalKeyboardKey.keyQ),
    ]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);

    expect(
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyQ),
      isTrue,
      reason: 'a key that is no modifier is spent on its hold',
    );
    expect(tool.value.tool, CanvasTool.eyedropper);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyQ);
    expect(tool.value.tool, CanvasTool.brush);
  });

  // 🗣️I-88 (유저 2026-10-09): 「스페이스바+컨트롤상태에선 회전」 — the
  // keys held are a STATE, not an order. 🗣️-Q1 a of card
  // a-turn-outlives-the-alt-let-go-under-tvpaint-keys (유저 2026-12-16):
  // 「더 눌려도 그대로 — 키가 더 많은 홀드가 이긴다」. ↩️Thirteen sets of
  // these four keys held one thing pressed in one order and another in
  // another (measured 12-16), and a turn outlived its Alt.
  group('🚨every set of Space · Shift · Alt · Ctrl, held down in every '
      'order and let go in every order, holds what the set holds', () {
    const keys = [
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.controlLeft,
    ];

    /// What [held] holds under [preset] — spelled from the keys each
    /// preset binds, not asked of the code.
    String holds(ShortcutPreset preset, Set<LogicalKeyboardKey> held) {
      bool down(LogicalKeyboardKey key) => held.contains(key);
      final (base, turn, eyedropper) = switch (preset) {
        // The pan on Alt, the turn on Ctrl+Alt; no eyedropper among them.
        ShortcutPreset.tvpaint => (
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.controlLeft,
          null,
        ),
        // The pan on Space, the turn on Shift+Space, the eyedropper on Alt.
        _ => (
          LogicalKeyboardKey.space,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.altLeft,
        ),
      };
      final view = !down(base) ? '-' : (down(turn) ? 'turn' : 'pan');
      return '$view/${eyedropper != null && down(eyedropper) ? 'eye' : '-'}';
    }

    List<List<LogicalKeyboardKey>> orders(List<LogicalKeyboardKey> set) => [
      if (set.isEmpty) [],
      for (final key in set)
        for (final rest in orders([...set]..remove(key))) [key, ...rest],
    ];

    for (final preset in ShortcutPreset.values) {
      testWidgets(preset.name, (tester) async {
        await pumpRoad(tester);
        bindings.setPreset(preset);
        await tester.pump();
        String now() =>
            '${CanvasViewHold.held.value?.name ?? '-'}/'
            '${tool.value.tool == CanvasTool.eyedropper ? 'eye' : '-'}';
        for (var mask = 1; mask < 1 << keys.length; mask += 1) {
          final set = [
            for (var i = 0; i < keys.length; i += 1)
              if (mask & (1 << i) != 0) keys[i],
          ];
          for (final down in orders(set)) {
            for (final up in orders(set)) {
              final held = <LogicalKeyboardKey>{};
              for (final key in down) {
                await tester.sendKeyDownEvent(key);
                held.add(key);
                expect(now(), holds(preset, held), reason: 'down $down');
              }
              for (final key in up) {
                await tester.sendKeyUpEvent(key);
                held.remove(key);
                expect(
                  now(),
                  held.isEmpty ? '-/-' : holds(preset, held),
                  reason: 'down $down, up $up',
                );
              }
            }
          }
        }
        expect(tool.value.tool, CanvasTool.brush);
      });
    }
  });
}

/// What the canvas panel does on the way out: a mid-stroke teardown lets
/// go of the stroke.
class _EndsTheStrokeOnDispose extends StatefulWidget {
  const _EndsTheStrokeOnDispose(this.strokeLive);

  final ValueNotifier<bool> strokeLive;

  @override
  State<_EndsTheStrokeOnDispose> createState() =>
      _EndsTheStrokeOnDisposeState();
}

class _EndsTheStrokeOnDisposeState extends State<_EndsTheStrokeOnDispose> {
  @override
  void dispose() {
    widget.strokeLive.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
