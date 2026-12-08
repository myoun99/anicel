import 'package:flutter/gestures.dart' show PointerDeviceKind, kPrimaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/windows_key_state.dart'
    show vkControl, vkMenu, vkShift;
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
        shortcuts: bindings.shortcuts,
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
      tool: tool,
      temporaryTool: TemporaryTool(
        memory: memory,
        current: () => tool.value,
        bring: (held) => tool.value = tool.value.copyWith(tool: held),
      ),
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

  testWidgets('⛔Shift+Space is still not the pan — the typed form is for a '
      'printed character a layout puts on Shift, and a space is none', (
    tester,
  ) async {
    await pumpRoad(tester);
    // ↩️I-88-Q1 put the turn on Shift+Space: with the turn unbound,
    // Shift+Space is nobody's — and still not Space.
    bindings.setActivators(EditorActionIds.canvasRotateHold, const []);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space, character: ' ');
    expect(
      CanvasViewHold.held.value,
      isNull,
      reason: 'Shift+Space is not Space',
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });

  /// 🗣️F-299 (유저 2026-10-05): 「채우기 도구인상태에서 스포이드 단축키로 도구
  /// 안바뀜. **어떤 도구 들고있던 규칙 만들지말고 법 통일해서 작동하도록**」.
  /// ↩️The hold took only over the brush, the eraser and the bucket.
  testWidgets('🚨Alt IS the eyedropper while held, whatever tool is in hand; '
      'letting go returns the tool it replaced', (tester) async {
    expect(
      {..._whereAltIsTheEyedropper, ..._whereAltIsTheToolsOwn},
      CanvasTool.values.toSet(),
      reason: 'a new tool has to say where its Alt goes',
    );
    await pumpRoad(tester);
    for (final inHand in _whereAltIsTheEyedropper) {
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
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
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

  testWidgets('the three tools whose own drag reads Alt keep it — the '
      'selection subtracts with it, the transform scales about the far '
      'corner (F-299-Q1), the shape tool draws from the centre (I-190-Q2)', (
    tester,
  ) async {
    await pumpRoad(tester);
    for (final own in _whereAltIsTheToolsOwn) {
      tool.value = tool.value.copyWith(tool: own);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(tool.value.tool, own);
      expect(memory.sprangFrom, isNull, reason: 'no hold was taken');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(tool.value.tool, own);
    }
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

  testWidgets('an Alt that comes down mid-stroke never takes the live line '
      '— it takes hold when the stroke ends, and not before', (tester) async {
    await pumpRoad(tester);
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);

    // A stroke that ends and a new one that starts before the wait
    // resolved: the new one is live, so the wait goes on.
    strokeLive.value = false;
    strokeLive.value = true;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush);

    strokeLive.value = false;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush);

    // Let go mid-stroke, and nothing is left waiting.
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    strokeLive.value = false;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.brush);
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
    await pumpRoad(tester, focused: () => deck(panel: true));
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);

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
    final penButton = TemporaryTool(
      memory: memory,
      current: () => tool.value,
      bring: (held) => tool.value = tool.value.copyWith(tool: held),
    );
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

  testWidgets('and an Alt that came down mid-stroke, still waiting for the '
      'stroke to end, is let go of too', (tester) async {
    await pumpRoad(tester);
    tool.value = tool.value.copyWith(tool: CanvasTool.brush);
    strokeLive.value = true;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    expect(tool.value.tool, CanvasTool.brush, reason: 'fixture: it waits');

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
  // a key of its own (Z), I-119-Q2: 「도중에 … 키를 떼면 취소임」.
  testWidgets('Z held is the line from the last stroke: taken whole, repeats '
      'and all — and letting go lets go', (tester) async {
    await pumpRoad(tester);
    expect(CanvasLineHold.held.value, isFalse);

    expect(await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ), isTrue);
    expect(CanvasLineHold.held.value, isTrue);
    expect(await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyZ), isTrue);
    expect(CanvasLineHold.held.value, isTrue);
    expect(CanvasViewHold.held.value, isNull, reason: 'it holds no view');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
    expect(CanvasLineHold.held.value, isFalse);
  });

  testWidgets('⛔Shift+Z is 「처음으로」, not the line — and Ctrl+Z is the '
      'undo', (tester) async {
    await pumpRoad(tester);
    for (final modifier in [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.controlLeft,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
      expect(CanvasLineHold.held.value, isFalse, reason: '$modifier');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(modifier);
    }
  });

  testWidgets('a focused text field keeps its Z — no line', (tester) async {
    await pumpRoad(tester, focused: () => const TextField(autofocus: true));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    expect(CanvasLineHold.held.value, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);
  });

  testWidgets('the line follows its binding, and a window that loses the '
      'OS\'s focus or a shell that goes away lets go of it', (tester) async {
    await pumpRoad(tester);
    bindings.setActivators(EditorActionIds.canvasLineHold, const [
      SingleActivator(LogicalKeyboardKey.keyL),
    ]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyZ);
    expect(CanvasLineHold.held.value, isFalse, reason: 'Z is not it now');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyZ);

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

    strokeLive.value = true;
    strokeLive.value = false;
    await tester.pump();
    expect(
      tool.value.tool,
      CanvasTool.brush,
      reason: 'the project behind finishing a stroke frees nothing',
    );

    onScreen.value = false;
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eyedropper);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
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

    testWidgets('⛔Alt with another key is that key, not the pan', (
      tester,
    ) async {
      await pumpTvpaint(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(CanvasViewHold.held.value, isNull, reason: 'Shift+Alt is not');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    });

    testWidgets('🚨the tools whose own drag reads Alt keep it from whatever '
        'Alt holds — the pan, and a turn on Ctrl+Alt in either order '
        '(F-299-Q1)', (tester) async {
      await pumpTvpaint(tester);
      for (final own in _whereAltIsTheToolsOwn) {
        tool.value = tool.value.copyWith(tool: own);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        expect(CanvasViewHold.held.value, isNull, reason: '$own');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        expect(CanvasViewHold.held.value, isNull, reason: '$own, Ctrl after');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altRight);
        expect(CanvasViewHold.held.value, isNull, reason: '$own, Alt after');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altRight);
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
}

/// Every tool but the three below — spelled out, so that a tool added later
/// is in neither list until someone has said which it belongs in.
const _whereAltIsTheEyedropper = [
  CanvasTool.brush,
  CanvasTool.eraser,
  CanvasTool.eyedropper,
  CanvasTool.fill,
  CanvasTool.fillShape,
  CanvasTool.guide,
  CanvasTool.cut,
  CanvasTool.cutStamp,
  CanvasTool.cutWhole,
  CanvasTool.text,
];

/// The tools whose own drag reads Alt: the selection (subtract; with Shift,
/// intersect), the transform (scale about the far corner) and the shape tool
/// (a box drawn from its centre, I-190-Q2).
const _whereAltIsTheToolsOwn = [
  CanvasTool.select,
  CanvasTool.move,
  CanvasTool.shape,
];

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
