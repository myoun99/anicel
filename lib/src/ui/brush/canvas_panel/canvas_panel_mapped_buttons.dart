part of '../brush_canvas_panel.dart';

/// WHAT A MAPPED BUTTON AND THE PEN'S TAIL DO UNDER EVERY TOOL — the
/// history verbs a pen or mouse button fires, the pick it holds the
/// eyedropper for, the tail's hold on the tool, and the way in for a press
/// that erases — read where every press on the canvas passes, so one code
/// answers under every tool, with or without a cel to draw on.
///
/// 🗣️F-299 (유저 2026-10-05): 「어떤 도구 들고있던 규칙 만들지말고 법 통일해서
/// 작동하도록」.
///
/// ↩️These lived in the DRAWING VIEW (PEN-7a · PEN-11 · R26 #19/#20 ·
/// R27 #17), which hears a press only while a drawing tool is armed over a
/// cel. Under the selection, the transform, the cut, the shape fill and the
/// guide — whose layers lie over it — and on a frame with no cel, a button
/// mapped to the eyedropper did nothing (measured 2026-10-06: four roads to
/// the eyedropper × ten tools).
///
/// The line is [canvasMappedActionDraws]. A mapped press that DRAWS — the
/// eraser's — stays the drawing view's: the stroke starts with that press
/// and carries the erase in its own settings. One that does not is read
/// here, as the pan already was one layer up
/// ([CanvasViewportGestureLayer]).
///
/// 🚨What is read here of a press that erases is only WHERE IT GOES. Under
/// the tools whose layer lies over the drawing view, that view hears
/// neither the press nor the pen turned over in the air — so this hands it
/// the press ([_handOver]) and reads the tail ([_syncTail]), and the view
/// erases with its own code, as it does where it hears them itself.
///
/// ⛔A hold is the TOOL, held (유저 2026-09-11, I-15: 「누르는동안 툴
/// 바뀌도록. 툴 바껴서 해당툴을 사용한다는 심플한 규칙」). The pick it makes
/// is the eyedropper's own ([_CanvasPanelTap.eyedropperPick]), and whatever
/// a change of tool does to the tool in hand it does here too — nothing in
/// this file asks which tool that is.
class _CanvasPanelMappedButtons {
  _CanvasPanelMappedButtons(this._state);

  final _BrushCanvasPanelState _state;

  /// The pick in flight — a button's, or a held key's press
  /// ([_KeyPick]); null when none is.
  ///
  /// ONE field for the ways it is engaged — a press while the pen hovers, a
  /// press in contact, a press a key's eyedropper took — because a pick is
  /// one or another: the contact takes over a hover-engaged hold (R26
  /// #19/#20: one hold session, one release). ↩️They were two sets of
  /// fields, the hover's cleared by hand where the contact took over.
  _MappedPick? _pick;

  /// Buttons seen on the latest HOVER event — the hover-press edge's memory
  /// (PEN-11: the S-Pen and Wacom report a barrel press while the pen
  /// hovers, and a rising mapped button acts without needing contact — the
  /// S-Pen's hover window blocks touch, so the pen carries its own undo).
  int _lastHoverButtons = 0;

  /// Buttons last seen in CONTACT, per pointer — the in-contact counterpart
  /// of [_lastHoverButtons] (R27 #17).
  final Map<int, int> _lastContactButtons = {};

  /// The presses handed to the drawing view ([_handOver]) — each pointer
  /// from its down to its lift. Whether it draws with one is the view's
  /// to say, as of a press it hears: it draws one stroke at a time.
  final Set<int> _handedOver = <int>{};

  /// Whether this canvas reads [event]'s buttons at all: a finger has none,
  /// and content that takes no tool takes no mapped button either
  /// (playback — T28-c 「뭘 누르든 입력이 존재하면 정지」,
  /// [BrushCanvasPanel.toolInputEnabled]).
  bool _reads(PointerEvent event) =>
      _state.widget.toolInputEnabled &&
      event.kind != PointerDeviceKind.touch;

  /// A stroke on this canvas, or a drag on any canvas's layer, is in
  /// flight ([CanvasDragInFlight] — the window's held keys read the same
  /// answer). Nothing here takes the tool from under one.
  ///
  /// ↩️It read this canvas's selection drag and its finger modifier (a part
  /// of that drag), not the text's, the stamp's or a guide handle's — and a
  /// held key read none of them (I-110).
  bool get _busy => _state._strokeActive || CanvasDragInFlight.live.value;

  bool get _penTail => _state._toolHolds.penTail;

  /// The tail is read on every hover sample and at every contact this
  /// canvas hears: that is what makes turning the pen over — not touching
  /// down with it — the moment the eraser arrives, under every tool.
  void _syncTail() => _state._toolHolds.syncPenTail(
    hold: _state.widget.onTemporaryToolHold,
    release: _state.widget.onTemporaryToolRelease,
  );

  void hover(PointerHoverEvent event) {
    if (!_reads(event)) {
      return;
    }
    _syncTail();
    final buttons = canvasPressButtons(event);
    final before = _lastHoverButtons;
    _lastHoverButtons = buttons;
    final pick = _pick;
    if (pick is _HoverPick && (before & ~buttons & pick.buttons) != 0) {
      _letGo(pick);
    }
    final pressed = canvasMappedButtonBits(buttons & ~before);
    final mapping = canvasMappingForButtons(pressed, penTailActive: _penTail);
    switch (mapping?.action) {
      case CanvasPointerAction.undo:
        _state.widget.onInvokeAction?.call(EditorActionIds.undo);
      case CanvasPointerAction.redo:
        _state.widget.onInvokeAction?.call(EditorActionIds.redo);
      case CanvasPointerAction.eyedropper:
        // R26 #19/#20: the pen's barrel button is a right-click that never
        // touches the surface — it produces no pointer DOWN — and the tool
        // switch is what brings the eyedropper's cursor and live swatch
        // up. The pick itself happens on contact ([down]).
        if (_pick == null) {
          _hold(_HoverPick(mapping!.release, pressed));
        }
      case CanvasPointerAction.eraser ||
          CanvasPointerAction.pan ||
          CanvasPointerAction.none ||
          null:
        break;
    }
  }

  void down(PointerDownEvent event) {
    if (_takenByTheKeys(event)) {
      return;
    }
    if (!_reads(event)) {
      return;
    }
    // 🚨A press that landed on a control is that control's (CLAUDE.md,
    // `control_press_claim`) — this listener is an ancestor of every
    // control floating on the canvas, so the claim is already recorded.
    if (controlOwnsTap(event.pointer)) {
      return;
    }
    if (_busy) {
      return;
    }
    _syncTail();
    final mapping = canvasMappingFor(event, penTailActive: _penTail);
    if (mapping == null) {
      // No button — or a tail that speaks over one: a pen turned
      // tail-down erases with its contact. ⛔Not asked for the primary
      // bit: the view does not ask it of a tail's press it hears
      // either (`mappedErase`), and a driver that reports the tail's
      // contact as its own switch need not set it.
      if (_state._toolHolds.penTailErases) {
        _handOver(event);
      }
      return;
    }
    if (_pick case _ContactPick() || _KeyPick()) {
      return;
    }
    switch (mapping.action) {
      case CanvasPointerAction.undo:
        // Not again when the press already fired from the hover edge and
        // the tip then touched with the button still held.
        if (!_heldSinceHover(event)) {
          _state.widget.onInvokeAction?.call(EditorActionIds.undo);
        }
      case CanvasPointerAction.redo:
        if (!_heldSinceHover(event)) {
          _state.widget.onInvokeAction?.call(EditorActionIds.redo);
        }
      case CanvasPointerAction.eyedropper:
        _hold(_ContactPick(mapping.release, event.pointer));
        _pickAt(event);
      // The eraser's press draws: the drawing view's, heard or handed.
      case CanvasPointerAction.eraser:
        _handOver(event);
      // The pan is the viewport gesture layer's.
      case CanvasPointerAction.pan || CanvasPointerAction.none:
        break;
    }
  }

  /// A press onto this canvas while a held eyedropper waits for the hand
  /// ([CanvasUnderTheHand.awaitsTheHand]) IS the hand: the key takes the
  /// tool at the press, and the press picks with it — as a button's press
  /// in contact does, but for the hold, which stays the key's. The tool's
  /// layers were never hit by it ([_PanelBuild._toolsHeard]); the
  /// eyedropper's own come a frame later, off this press's path.
  ///
  /// 🗣️유저 2026-12-08 21:0x: 「손이 있는 곳」은 호버와 누름이 같다 — Alt 를
  /// 쥔 채 캔버스를 누르면 호버가 없어도 그 누름이 스포이트. 누름 시작에
  /// 정하고, 누름 중에 도구를 바꾸지 않는다. The hand is what the census
  /// aims with ([_BrushCanvasPanelState._isTheHand]) — a finger too, where
  /// it draws.
  bool _takenByTheKeys(PointerDownEvent event) {
    if (!_state.widget.toolInputEnabled ||
        !_state._isTheHand(event) ||
        controlOwnsTap(event.pointer) ||
        !CanvasUnderTheHand.takeAtThePress()) {
      return false;
    }
    _pick = _KeyPick(event.pointer);
    _pickAt(event);
    return true;
  }

  /// Hands the drawing view a press that erases, when it could not hear it
  /// itself — the layer of the tool in hand took it. What the view makes of
  /// it is the view's: the hold on the tool, the stroke, its landing.
  void _handOver(PointerDownEvent event) {
    final holds = _state._toolHolds;
    final door = holds.handOver;
    if (door == null || holds.heardByTheView.contains(event.pointer)) {
      return;
    }
    _handedOver.add(event.pointer);
    door(event);
  }

  bool _heldSinceHover(PointerDownEvent event) =>
      (_lastHoverButtons & canvasMappedButtonBits(canvasPressButtons(event))) !=
      0;

  void move(PointerMoveEvent event) {
    if (_handedOver.contains(event.pointer)) {
      _state._toolHolds.handOver?.call(event);
      return;
    }
    // A held pick samples LIVE along the whole drag (PEN-7a: 「누르는 동안
    // 해당 색을 뽑는다」) — 유저 확정, one law for every dropper: 「클릭중이면
    // 색 바뀌도록 … 같은법으로. 드래그중 계속샘플」. The key's press too, by
    // whatever pointer it came: a finger reads no buttons.
    if (_pick case _KeyPick(:final pointer) when pointer == event.pointer) {
      _pickAt(event);
      return;
    }
    if (!_reads(event) || controlOwnsTap(event.pointer)) {
      return;
    }
    _riseInContact(event);
    if (_pick case _ContactPick(:final pointer) when pointer == event.pointer) {
      _pickAt(event);
    }
  }

  /// R27 #17: a mapped button can also rise DURING contact — some pen
  /// drivers report the barrel bit a moment after the tip lands rather than
  /// on the down event, and the hover edge never sees it then. Only while
  /// nothing is in flight, so a live stroke or drag is never hijacked
  /// mid-line.
  void _riseInContact(PointerMoveEvent event) {
    final buttons = canvasPressButtons(event);
    final before = _lastContactButtons[event.pointer] ?? 0;
    _lastContactButtons[event.pointer] = buttons;
    final pressed = canvasMappedButtonBits(buttons & ~before);
    if (pressed == 0 || _pick != null || _busy) {
      return;
    }
    final mapping = canvasMappingForButtons(pressed, penTailActive: _penTail);
    if (mapping?.action == CanvasPointerAction.eyedropper) {
      _hold(_ContactPick(mapping!.release, event.pointer));
    }
  }

  /// [event]'s pointer is gone — lifted or cancelled.
  ///
  /// ⛔Behind no gate: what a press took, its ending gives back, whatever
  /// the canvas has become since (F-232 — an ending that stood behind a
  /// gate left the tool held).
  void up(PointerEvent event) {
    _state._letGoOfReading(event.pointer);
    if (_handedOver.remove(event.pointer)) {
      _state._toolHolds.handOver?.call(event);
    }
    _lastContactButtons.remove(event.pointer);
    switch (_pick) {
      case final _ContactPick pick when pick.pointer == event.pointer:
        _letGo(pick);
      // The tool is the key's to give back — as it lets go, or the hand
      // leaves every canvas.
      case _KeyPick(:final pointer) when pointer == event.pointer:
        _pick = null;
      case _:
        break;
    }
  }

  /// Takes the tool for [pick] — through the shell's one hold, the same a
  /// held key takes it through ([TemporaryTool]), so the cursor, the panels
  /// and the per-tool settings follow.
  void _hold(_ButtonPick pick) {
    _pick = pick;
    _state._toolHolds.pick = true;
    _state.widget.onTemporaryToolHold?.call(CanvasTool.eyedropper);
  }

  /// Ends [pick]'s hold: the tool springs back, or stays, as the mapping
  /// says.
  void _letGo(_ButtonPick pick) {
    final keep = pick.release == CanvasPointerRelease.keep;
    _pick = null;
    _state._toolHolds.pick = false;
    _state.widget.onTemporaryToolRelease?.call(keep: keep);
  }

  /// The eyedropper's pick at [event] — made with the eyedropper in hand:
  /// none where the hold brought it nowhere (a host without the tool
  /// channel), or where a press still waiting for its landing comes first
  /// (`PaintToolStateNotifier.spring`).
  ///
  /// ↩️Over a range moved in the box the press landed the range behind
  /// 확정's window and picked nothing (F-615-Q1 · Q2, read as of every
  /// press that brings a tool) — until a hold came to put nothing down
  /// (a-lone-alt-tap-leaves-the-held-range-deaf-Q1): the box stays, and the
  /// press picks what is shown.
  void _pickAt(PointerEvent event) {
    if (_state._brush.tool != CanvasTool.eyedropper) {
      return;
    }
    _state._tap.eyedropperPick(event.pointer)?.call(
      _state._viewportState.canvasPointOf(event),
    );
  }
}

/// A pick in flight on this canvas — one at a time.
sealed class _MappedPick {
  const _MappedPick();
}

/// A pick a mapped button holds the tool for, and what the tool does when
/// it lets go.
sealed class _ButtonPick extends _MappedPick {
  const _ButtonPick(this.release);

  final CanvasPointerRelease release;
}

/// Engaged by a press while the pen HOVERS: it ends when those [buttons]
/// come up again in hover — or a contact takes it over.
final class _HoverPick extends _ButtonPick {
  const _HoverPick(super.release, this.buttons);

  final int buttons;
}

/// Engaged in CONTACT: it ends when [pointer] lifts.
final class _ContactPick extends _ButtonPick {
  const _ContactPick(super.release, this.pointer);

  final int pointer;
}

/// The press a held key's waiting eyedropper took — see
/// [_CanvasPanelMappedButtons._takenByTheKeys]. It picks till [pointer]
/// lifts, and holds nothing: the KEY holds the tool. ⛔Not a
/// [_ButtonPick]: a second hold would have the one hold ([TemporaryTool])
/// spring back at the lift, under a key still held.
final class _KeyPick extends _MappedPick {
  const _KeyPick(this.pointer);

  final int pointer;
}
