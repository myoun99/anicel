import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../services/input/key_in_the_hand.dart';
import '../../services/input/modifier_keys.dart';
import '../brush/brush_tool_state.dart';
import '../brush/temporary_tool.dart';
import '../canvas/canvas_drag_in_flight.dart';
import '../canvas/canvas_line_hold.dart';
import '../canvas/canvas_under_the_hand.dart';
import '../canvas/canvas_view_hold.dart';
import 'editor_action_registry.dart';
import 'editor_shortcut_bindings.dart';
import 'shortcut_activator_codec.dart'
    show isModifierKey, modifierHeld, modifierKindOf, modifierKinds;
import 'tool_modifier_held.dart';

/// The keys that are HELD rather than pressed (I-15).
///
/// 🗣️유저 2026-09-11: 「손바닥 툴을 만들지는 않음. 다만 단축키에 이동?
/// 추가하는건 추가하고, 기본값을 휠클릭이 아니라 스페이스바로 이동. 그리고
/// 기존 재생단축키가 스페이스바인데 그냥 해제. 스포이드는 그대로 해서
/// 누르는동안 툴 바뀌도록」 — and, while doing it, 「법 하나 통일하는거
/// 유념해줘」.
///
/// ★ONE LAW FOR EVERY HELD INPUT: while it is held its action is in force,
/// and letting go ends it. A pen or mouse button always worked that way
/// (PEN-7a — the tool switches through [TemporaryTool], a wheel click
/// pans); a held key now goes through the same two doors: the eyedropper
/// through [TemporaryTool], the pan and the turn through [CanvasViewHold].
/// The line from the last stroke (I-119) is held the same way, through
/// [CanvasLineHold].
///
/// ⚠️TAKEN on the shortcut road, LET GO on the keyboard's. A press is taken
/// where every shortcut is (`EditorShortcutManager`), so a focused text
/// field keeps its space bar the way it keeps its letters; a release is
/// heard app-wide, because a key let go after the focus moved must still
/// let go.
final class EditorKeyHolds {
  EditorKeyHolds({
    required this.bindings,
    required this.temporaryTool,
    required ValueListenable<bool> strokeLive,
  }) : _strokeLive = strokeLive {
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    CanvasViewHold.reask = _reaskTheView;
    strokeLive.addListener(_onTheEyedroppersGround);
    CanvasDragInFlight.live.addListener(_onTheEyedroppersGround);
    CanvasUnderTheHand.live.addListener(_onTheEyedroppersGround);
    strokeLive.addListener(_onThePress);
    CanvasDragInFlight.live.addListener(_onThePress);
    CanvasUnderTheHand.awaitsTheHand = _awaitsTheHand;
    CanvasUnderTheHand.takeAtThePress = _takeAtThePress;
    // The tool modifiers a canvas reads are the window's keys, as the
    // holds are (F-714-Q4 a).
    ToolModifierKeys.bound = bindings.activatorsFor;
  }

  final EditorShortcutBindings bindings;
  final TemporaryTool temporaryTool;

  /// True while a stroke is being drawn — a press in flight
  /// ([_pressInFlight]).
  ValueListenable<bool> get strokeLive => _strokeLive;
  ValueListenable<bool> _strokeLive;

  /// Whether the canvas is in the middle of a press: a stroke
  /// ([strokeLive]), or a drag on a canvas's layer ([CanvasDragInFlight])
  /// — what a canvas's mapped buttons wait out too (`_busy`). A key that
  /// goes down then is the press's ([_thePresses]).
  ///
  /// 🔎I-110 (검증/서피스 11-17, 실기): Alt pressed while a lasso fill was
  /// traced painted nothing. ↩️A stroke alone, till then.
  bool get _pressInFlight =>
      strokeLive.value || CanvasDragInFlight.live.value;

  /// Whether a held eyedropper waits rather than takes the tool: the hand
  /// is on no canvas ([CanvasUnderTheHand]).
  ///
  /// 🗣️F-658-Q2 (유저 2026-12-08, 「Alt 는 손이 있는 곳의 것」): Alt held with
  /// the pointer on a canvas is the eyedropper; over a timeline's or a
  /// conte's cells it is their zoom alone, the tool as it was — and Alt
  /// held as the pointer comes onto a canvas is the eyedropper then. Where
  /// F-299 (「Alt 를 누르는 동안 스포이트, 어떤 도구를 들었든」) and I-155
  /// (Alt+wheel zooms the timeline and the conte) met at one Alt.
  /// ↩️It took the tool wherever the pointer was, till then: a zoom put the
  /// eyedropper in hand, and landed a box carried on the canvas
  /// (F-615-Q2's landing before a tool changes).
  bool get _eyedropperWaits => !CanvasUnderTheHand.live.value;

  /// Hears [next] instead — the stroke of the project that came on screen.
  ///
  /// 🚨The holds are the WINDOW's and outlive a project tab switch (I-7):
  /// a key held across one must still let go of what it took, so the
  /// shell points this at the new project rather than making another.
  set strokeLive(ValueListenable<bool> next) {
    if (identical(next, _strokeLive)) {
      return;
    }
    _strokeLive
      ..removeListener(_onTheEyedroppersGround)
      ..removeListener(_onThePress);
    _strokeLive = next;
    next
      ..addListener(_onTheEyedroppersGround)
      ..addListener(_onThePress);
    _onTheEyedroppersGround();
    _onThePress();
  }

  final Map<LogicalKeyboardKey, _KeyHold> _held = {};

  /// The keys taken that are no modifier, as each was last pressed
  /// ([_isHeld]).
  final Map<LogicalKeyboardKey, KeyInTheHand> _inTheHand = {};

  /// The presses holding the view, by key, the latest last — kept to be
  /// asked again as the modifiers change under them. 🗣️I-88 (유저
  /// 2026-10-09): 「스페이스바+컨트롤상태에선 회전으로 작동하도록」 — a STATE of
  /// the keys, not an order: Space then the turn's modifier turns, and that
  /// modifier let go pans again. ↩️I-88-Q1 moved the turn to Shift+Space;
  /// the law did not move with it.
  final Map<LogicalKeyboardKey, KeyEvent> _viewPresses = {};

  /// Eyedropper keys held while the eyedropper may not take the tool
  /// ([_eyedropperWaits]): held, and in force the moment it may.
  final Set<LogicalKeyboardKey> _waiting = {};

  /// Keys that went down in the middle of a press ([_pressInFlight]) — a
  /// hold's, or any modifier: the press's until they are let go. They hold
  /// nothing, then or after, and count toward no hold ([_counted]).
  ///
  /// 🗣️F-714-Q3 a (유저 2026-12-16, 「놓을 때까지 도구의 것」): a key
  /// pressed during a drag is the tool's modifier till it is let go; the
  /// hand lifted with it held takes neither the eyedropper nor the view —
  /// the key let go and pressed again does. Whatever the tool, whatever
  /// the key: the meaning of a key is fixed where it went down, as
  /// I-110-Q1's Shift is. ↩️It waited for the press to end and then took
  /// the tool (I-110, 검증/서피스 11-17) — and under the move tool the
  /// eyedropper that came then landed the box the drag had scaled with
  /// that very Alt (F-615-Q2).
  final Set<LogicalKeyboardKey> _thePresses = {};

  /// The modifiers held as the press in flight began, each by its left key
  /// ([modifierKindOf]) — asked of [modifierHeld] then, and each let go of
  /// as none of its kind is held ([_letGoOfKeysNoLongerHeld]).
  ///
  /// 🚨One of them going down again is not the press's ([_goesToThePress]):
  /// under a pen's move Windows' engine lets go of Shift and Ctrl with the
  /// key still down, and hands the key's next repeat on as a new key-down
  /// (card a-held-modifiers-repeat-is-heard-as-a-press) — a Shift held
  /// before the stroke, made the stroke's by that, would take the turn from
  /// the Space after it under a pen and not under a mouse.
  final Set<LogicalKeyboardKey> _heldAsThePressBegan = {};

  /// 🗣️F-714-Q1 (유저 2026-12-16: 「겹치는경우는 그냥 b로. 우선순위 동작을
  /// 할당한다고 하는느낌」): a key that holds holds whatever tool is in
  /// hand. Held BEFORE a press, the press is the hold's — the pan, the
  /// turn, the eyedropper; pressed DURING one, the key is the press's
  /// ([_thePresses]) and the tool reads it as its own modifier, as the
  /// transform's far corner and the shape's centre read Alt at every move.
  /// ↩️A tool whose drag read Alt — the select, move and shape tools —
  /// kept every Alt from the holds: F-299-Q1's answer for the eyedropper
  /// (「Alt 가 그 도구의 자기 수정자가 아닌 곳 전부에서」), stretched to the
  /// pan with F-603 (3b6043439) though nobody had asked it of the pan —
  /// so under TVPaint's keys the transform never panned (F-714). F-672-Q1
  /// (2026-12-09 「지금대로」) had kept the eyedropper's half of it.
  ///
  /// A key event on the shortcut road. HANDLED when its key holds anything
  /// — the space bar then does nothing else, its repeats included — but
  /// for a modifier, which passes on because it still modifies whatever it
  /// is held with: the eyedropper's Alt, and the pan's under TVPaint's keys
  /// (F-603).
  KeyEventResult engage(KeyEvent event) {
    final key = event.logicalKey;
    if (event is! KeyDownEvent || _takes(key)) {
      return _takes(key) ? _taken(key) : KeyEventResult.ignored;
    }
    final hold = _holdOf(event);
    final pressed = _goesToThePress(key, hold);
    if (!pressed && hold == null) {
      return KeyEventResult.ignored;
    }
    if (!isModifierKey(key)) {
      _inTheHand[key] = KeyInTheHand(event);
    }
    if (pressed) {
      _thePresses.add(key);
      return _taken(key);
    }
    switch (hold!) {
      case _KeyHold.view:
        _held[key] = _KeyHold.view;
        _viewPresses[key] = event;
        CanvasViewHold.held.value = _viewNow();
      case _KeyHold.line:
        _held[key] = _KeyHold.line;
        CanvasLineHold.held.value = true;
      case _KeyHold.eyedropper:
        if (_eyedropperWaits) {
          _waiting.add(key);
        } else {
          _holdEyedropper(key);
        }
    }
    return _taken(key);
  }

  /// Whether [key], gone down now, is the press's ([_thePresses]): a press
  /// is in flight, and [key] is a hold's — or any modifier, a Shift that
  /// locks a stroke's line turning no Space into the turn after it — but
  /// not a modifier held as the press began ([_heldAsThePressBegan]).
  bool _goesToThePress(LogicalKeyboardKey key, _KeyHold? hold) =>
      _pressInFlight &&
      (hold != null || isModifierKey(key)) &&
      !_heldAsThePressBegan.contains(modifierKindOf(key));

  /// Whether [key] holds anything, waits to, or is a press's.
  bool _takes(LogicalKeyboardKey key) =>
      _held.containsKey(key) ||
      _waiting.contains(key) ||
      _thePresses.contains(key);

  /// What [engage] answers for a key that holds: the key is spent — but a
  /// modifier's passes on.
  static KeyEventResult _taken(LogicalKeyboardKey key) =>
      isModifierKey(key) ? KeyEventResult.ignored : KeyEventResult.handled;

  /// What [press] holds — the view, the line or the eyedropper — or null.
  ///
  /// 🗣️a-turn-outlives-the-alt-let-go-under-tvpaint-keys-Q1 a (유저
  /// 2026-12-16, 「더 눌려도 그대로 — 키가 더 많은 홀드가 이긴다」): a hold
  /// is pressed while its keys are held, more modifiers held or not
  /// ([_chordOf]) — but where another action's own key is [press] as it
  /// is held, that action wins (「정확히 묶인 쪽이 먼저」): Shift+Z is
  /// 「처음으로」, not the line. ↩️A hold was pressed by its keys exactly,
  /// so the keys held in one order held what the same keys in another
  /// did not (I-88's 「키의 상태」 broken thirteen ways, measured 12-16).
  _KeyHold? _holdOf(KeyEvent press) {
    final (hold, chord) = switch (_viewHoldOf(press)) {
      final view? => (_KeyHold.view, view.chord),
      null => switch (_chordOf(EditorActionIds.canvasLineHold, press)) {
        final line? => (_KeyHold.line, line),
        null => (
          _KeyHold.eyedropper,
          _chordOf(EditorActionIds.eyedropperHold, press),
        ),
      },
    };
    if (chord == null || (!chord.whole && _anotherActionPresses(press))) {
      return null;
    }
    return hold;
  }

  /// What [press] holds the view for, with the modifiers as they stand —
  /// the turn or the pan, whichever is pressed with more keys (the turn
  /// where they tie) — or null.
  ({ViewHold view, _Chord chord})? _viewHoldOf(KeyEvent press) {
    final turn = _chordOf(EditorActionIds.canvasRotateHold, press);
    final pan = _chordOf(EditorActionIds.canvasPanHold, press);
    if (turn != null && (pan == null || turn.keys >= pan.keys)) {
      return (view: ViewHold.turn, chord: turn);
    }
    return pan == null ? null : (view: ViewHold.pan, chord: pan);
  }

  /// The view the held keys hold now: of every press holding it, the one
  /// pressed with the most keys, the latest where they tie — or none.
  ViewHold? _viewNow() {
    ({ViewHold view, _Chord chord})? most;
    for (final press in _viewPresses.values) {
      final answer = _viewHoldOf(press);
      if (answer != null &&
          (most == null || answer.chord.keys >= most.chord.keys)) {
        most = answer;
      }
    }
    return most?.view;
  }

  /// The keys [press] presses [actionId] with — its own, and the
  /// modifiers it asks for among those counted ([_counted]), the others
  /// left out; [_Chord.whole] when none was. Null where it does not.
  _Chord? _chordOf(String actionId, KeyEvent press) {
    final counted = _counted();
    for (final kept in _fewerAndFewer(counted)) {
      if (bindings.presses(actionId, press, keyboard: _HeldOnly(kept))) {
        return (
          keys: kept.length + (isModifierKey(press.logicalKey) ? 0 : 1),
          whole: kept.length == counted.length,
        );
      }
    }
    return null;
  }

  /// The modifiers held that count toward a hold, each as its left key —
  /// but one a press took ([_thePresses]), on either side.
  Set<LogicalKeyboardKey> _counted() => {
    for (final kind in modifierKinds)
      if (modifierHeld(kind) &&
          !_thePresses.any((key) => modifierKindOf(key) == kind))
        kind,
  };

  /// Whether another action's own key is [press] as it is held.
  bool _anotherActionPresses(KeyEvent press) => bindings.shortcuts.keys.any(
    (activator) => activator.accepts(press, ModifierKeys.keyboard),
  );

  /// The eyedropper takes hold whatever tool is in hand (F-299, F-714-Q1).
  void _holdEyedropper(LogicalKeyboardKey key) {
    _held[key] = _KeyHold.eyedropper;
    temporaryTool.hold(CanvasTool.eyedropper);
  }

  /// A press came or went ([_pressInFlight]), or the hand came onto a canvas
  /// or left every one ([CanvasUnderTheHand]): the held eyedropper settles
  /// ([_settleTheEyedropper]).
  ///
  /// ⚠️Not now: a stroke or a drag also ends inside a TEARDOWN (a panel
  /// unmounting mid-stroke lets go of it), and a canvas tells its aim as it
  /// goes; switching the tool there would rebuild a tree that is being
  /// taken down.
  void _onTheEyedroppersGround() => scheduleMicrotask(_settleTheEyedropper);

  /// A press came or went ([_pressInFlight]): the modifiers held as it
  /// began are noted ([_heldAsThePressBegan]) — none, where none is in
  /// flight.
  void _onThePress() {
    _heldAsThePressBegan
      ..clear()
      ..addAll(_pressInFlight ? modifierKinds.where(modifierHeld) : const []);
  }

  /// A held eyedropper follows the hand, but never under a press — a press
  /// in flight keeps the tool it began with: taken where the hand is on a
  /// canvas, given back — waiting again — where it is on none.
  void _settleTheEyedropper() {
    if (_pressInFlight) {
      return;
    }
    if (CanvasUnderTheHand.live.value) {
      _takeTheWaiting();
      return;
    }
    final held = [
      for (final MapEntry(:key, :value) in _held.entries)
        if (value == _KeyHold.eyedropper) key,
    ];
    if (held.isEmpty) {
      return;
    }
    for (final key in held) {
      _held.remove(key);
      _waiting.add(key);
    }
    _end(_KeyHold.eyedropper);
  }

  /// Every eyedropper key that waits takes the tool.
  void _takeTheWaiting() {
    final waiting = [..._waiting];
    _waiting.clear();
    waiting.forEach(_holdEyedropper);
  }

  /// Whether a held eyedropper waits for the hand rather than for a press
  /// in flight ([CanvasUnderTheHand.awaitsTheHand]) — asked at a press's hit
  /// test, so it changes nothing.
  bool _awaitsTheHand() => _waiting.isNotEmpty && !_pressInFlight;

  /// A press came onto a canvas: the hand is there, and an eyedropper that
  /// waited for it takes the tool now — not on the settle's turn, which
  /// comes after the press has gone to the tool in hand
  /// ([CanvasUnderTheHand.takeAtThePress]).
  bool _takeAtThePress() {
    if (!_awaitsTheHand()) {
      return false;
    }
    _takeTheWaiting();
    return true;
  }

  /// Every key let go, app-wide — and every modifier that goes down or up
  /// under a held view key, which asks that key's press again. Heard for
  /// the road's modifiers pressed alone too ([EditorShortcutBindings.lone]),
  /// before the key reaches a focus. Never consumes.
  bool _onKey(KeyEvent event) {
    bindings.lone.hearKey(event);
    _letGoOfKeysNoLongerHeld();
    final key = event.logicalKey;
    if (isModifierKey(key)) {
      _reaskTheView();
    }
    return false;
  }

  /// Every pointer event, app-wide — where a key let go with no key event
  /// is found ([_letGoOfKeysNoLongerHeld]), and the view press
  /// asked again for it, as at a key's; and heard for the road's modifiers
  /// pressed alone, which a press comes after.
  void _onPointer(PointerEvent event) {
    bindings.lone.hearPointer(event);
    if (_letGoOfKeysNoLongerHeld()) {
      _reaskTheView();
    }
  }

  /// [key] lets go of what it holds or waits to.
  void _letGoOf(LogicalKeyboardKey key) {
    _waiting.remove(key);
    _thePresses.remove(key);
    _viewPresses.remove(key);
    final hold = _held.remove(key);
    if (hold == _KeyHold.view) {
      CanvasViewHold.held.value = _viewNow();
    } else if (hold != null) {
      _end(hold);
    }
  }

  /// Every key that holds or waits lets go once it is held no more
  /// ([_isHeld]) — asked at every key and pointer event, not read off its
  /// own key-up — whether any did.
  ///
  /// 🚨Card a-held-modifiers-repeat-is-heard-as-a-press: under a pen's or a
  /// finger's move Windows' engine lets go of Shift and Ctrl with the key
  /// still down, and drops the real release that comes after — a hold
  /// taken on Ctrl (F-603: modifiers alone hold too) let go at the first,
  /// and outlived the second. Both Alt keys, or both Ctrl keys, are one
  /// modifier: neither lets go while the other is held.
  bool _letGoOfKeysNoLongerHeld() {
    _heldAsThePressBegan.removeWhere((kind) => !modifierHeld(kind));
    final letGo = [
      for (final key in {..._held.keys, ..._waiting, ..._thePresses})
        if (!_isHeld(key)) key,
    ];
    letGo.forEach(_letGoOf);
    return letGo.isNotEmpty;
  }

  /// Whether [key], taken, is held still: a modifier as [modifierHeld] says,
  /// any other as the keyboard does ([KeyInTheHand]).
  ///
  /// 🚨Card a-held-key-sent-without-its-scan-code-is-never-let-go: the
  /// release of a Space a program pressed with no scan code is never handed
  /// to the app, and every stroke after it moved the view. ↩️A key that is
  /// no modifier let go at its key-up alone.
  bool _isHeld(LogicalKeyboardKey key) =>
      isModifierKey(key) ? modifierHeld(key) : _inTheHand[key]!.isDown;

  /// The held keys asked again, with the modifiers as they are held now:
  /// when one goes down or up, and when a press reads the hold
  /// ([CanvasViewHold.atThePress]) — a modifier let go unheard lets go of
  /// what it held, and the view is what the keys held now hold
  /// ([_viewNow]) — none, where none is pressed. ↩️A modifier that turned
  /// the press into neither kept the hold as it was (10-10, for an Alt
  /// under Space): under TVPaint's keys the turn outlived its Alt, held on
  /// Ctrl alone (card a-turn-outlives-the-alt-let-go-under-tvpaint-keys).
  void _reaskTheView() {
    _letGoOfKeysNoLongerHeld();
    if (_viewPresses.isEmpty) {
      return;
    }
    CanvasViewHold.held.value = _viewNow();
  }

  /// Ends [hold] — unless another key still holds it.
  void _end(_KeyHold hold) {
    if (_held.containsValue(hold)) {
      return;
    }
    switch (hold) {
      case _KeyHold.view:
        CanvasViewHold.held.value = null;
      case _KeyHold.line:
        CanvasLineHold.held.value = false;
      case _KeyHold.eyedropper:
        temporaryTool.release(keep: false);
    }
  }

  /// Every hold ends — the window lost the OS's focus, and a key let go
  /// while another app has it is never heard here ([_onKey] hears every
  /// release this window gets, and that one it does not get).
  void letGoOfEverything() {
    _waiting.clear();
    _thePresses.clear();
    _viewPresses.clear();
    final holds = {..._held.values};
    _held.clear();
    holds.forEach(_end);
  }

  /// A shell that goes away holds nothing. The view's hold is app-wide, so
  /// it lets go; a switched tool goes with the shell that owns it — putting
  /// it back would rebuild a tree that is being taken down.
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    if (CanvasViewHold.reask == _reaskTheView) {
      CanvasViewHold.reask = null;
    }
    _strokeLive
      ..removeListener(_onTheEyedroppersGround)
      ..removeListener(_onThePress);
    CanvasDragInFlight.live
      ..removeListener(_onTheEyedroppersGround)
      ..removeListener(_onThePress);
    CanvasUnderTheHand.live.removeListener(_onTheEyedroppersGround);
    if (CanvasUnderTheHand.awaitsTheHand == _awaitsTheHand) {
      CanvasUnderTheHand.awaitsTheHand = () => false;
      CanvasUnderTheHand.takeAtThePress = () => false;
    }
    if (ToolModifierKeys.bound == bindings.activatorsFor) {
      ToolModifierKeys.bound = null;
    }
    _waiting.clear();
    _thePresses.clear();
    _heldAsThePressBegan.clear();
    _viewPresses.clear();
    _held.clear();
    CanvasViewHold.held.value = null;
    CanvasLineHold.held.value = false;
  }
}

/// What a held key stands for while it is down — the view (a pan or a
/// turn, [CanvasViewHold]), the line from the last stroke
/// ([CanvasLineHold]) or the eyedropper.
enum _KeyHold { view, line, eyedropper }

/// The keys a hold is pressed with ([EditorKeyHolds._chordOf]) — how
/// many, and whether they are every counted modifier held.
typedef _Chord = ({int keys, bool whole});

/// Every part of [keys], the most first.
Iterable<Set<LogicalKeyboardKey>> _fewerAndFewer(
  Set<LogicalKeyboardKey> keys,
) {
  final all = keys.toList();
  final parts = [
    for (var mask = 0; mask < 1 << all.length; mask += 1)
      {
        for (var i = 0; i < all.length; i += 1)
          if (mask & (1 << i) != 0) all[i],
      },
  ];
  return parts..sort((a, b) => b.length.compareTo(a.length));
}

/// The keyboard as held ([ModifierKeys.keyboard]) with [kept] alone of
/// its modifiers — what a hold is asked with, the others left out.
///
/// ⚠️A view to be read, as [ModifierKeys.keyboard] is.
final class _HeldOnly extends HardwareKeyboard {
  _HeldOnly(this.kept);

  final Set<LogicalKeyboardKey> kept;

  HardwareKeyboard get _held => ModifierKeys.keyboard;

  @override
  Set<LogicalKeyboardKey> get logicalKeysPressed => {
    for (final key in _held.logicalKeysPressed)
      if (!isModifierKey(key)) key,
    ...kept,
  };

  @override
  bool isLogicalKeyPressed(LogicalKeyboardKey key) =>
      logicalKeysPressed.contains(key);

  @override
  Set<PhysicalKeyboardKey> get physicalKeysPressed =>
      _held.physicalKeysPressed;

  @override
  bool isPhysicalKeyPressed(PhysicalKeyboardKey key) =>
      _held.isPhysicalKeyPressed(key);

  @override
  LogicalKeyboardKey? lookUpLayout(PhysicalKeyboardKey physicalKey) =>
      _held.lookUpLayout(physicalKey);

  @override
  Set<KeyboardLockMode> get lockModesEnabled => _held.lockModesEnabled;
}
