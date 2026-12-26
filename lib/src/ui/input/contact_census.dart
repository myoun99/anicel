import 'package:flutter/gestures.dart';

import 'presses_on_hold.dart';

/// 🚨★★★**IS A CONTACT DOWN — the one answer, and every way it learns that
/// a press is over.** The undo and redo doors refuse while one is at work
/// (`HistoryVerbs.contactIsDown`, 유저 F-173 「도구를 사용중이면
/// 언두/리두 작동불가」), and the autosave clock holds a fire for any.
///
/// Fed by the global pointer route, which hears every event and joins no
/// hit test. A pointer comes off it by its lift or its cancel, and nothing
/// else — and a lift can be LOST on the way. Then it said yes for good and
/// every undo door stayed shut (F-232): 🗣️유저 2026-10-02 「언두
/// 안먹는다는거, 그 뒤로 2번 발생했어. 둘 다 해결은 동일하게
/// 프로젝트설정 버튼 누르는 식으로 해결」 · 「가능하면 근본/구조적으로
/// 해결해줘」. The settings menu cured it because a route coming CANCELS
/// every pointer the Navigator saw go down. So the census learns from
/// everything that proves a press over, and lets go of that press the way
/// the route does — by cancelling it:
///
///   * the window loses the OS's focus — what is pressed here will be let
///     go somewhere else, where this window never hears it
///     ([letGoOfEverything]);
///   * a pen or a mouse HOVERS, or presses again — that hand is up, so a
///     press of it still held lost its lift ([note]). A pen that leaves the
///     tablet's range comes back as a NEW pointer, so the press it left
///     never hears its own lift. ↩️A pen in the air said the same of the
///     mouse (F-232, 10-09) — that press was the pen's echo, which no
///     longer comes in (`PenEchoes`, F-400).
///
/// The cancel reaches what the press reached, so a stroke in flight ends
/// the way a cancelled stroke ends, and the census hears the cancel like
/// any other — ONE way off it.
class ContactCensus {
  ContactCensus({void Function(int pointer)? cancel})
    : _cancel = cancel ?? GestureBinding.instance.cancelPointer;

  final void Function(int pointer) _cancel;

  /// Every pointer down, by the event it went down with: its kind — a pen
  /// or a mouse that hovers says its own hand is not down — and its time.
  final Map<int, PointerDownEvent> _down = {};

  /// The time of the last event heard, on the events' own clock.
  Duration _lastHeard = Duration.zero;

  /// Whether any contact is down — a finger, a pen, a mouse button.
  bool get anyDown => _down.isNotEmpty;

  /// Whether any contact down has reached what it presses. One held on its
  /// way there (`PressesOnHold`) has begun nothing yet, and what was asked
  /// before it is done before it.
  ///
  /// ↩️The undo's door asked [anyDown]: an undo in line, its turn come while
  /// the pen was down on the stroke held after it, was refused and lost
  /// (2026-12-27, card an-undo-pressed-between-two-quick-strokes-is-lost-
  /// while-a-frame-comes).
  bool get anyAtWork => _down.values.any((down) => !PressesOnHold.holds(down));

  /// WHAT is down, for the input inspector: each contact's kind and
  /// pointer, and how long before the last event heard it went down.
  ///
  /// 🗣️F-232 (유저 2026-10-03): 「같은 상황에서 마우스로 캔버스 클릭하면
  /// 해결하는걸론 바꼈는데 펜으로는 아무리 클릭해도 해결안되」 — the press
  /// that lost its lift is of SOME kind, and which one was never measured
  /// (the law below lets a hand go only by its own hand). The press that
  /// stays is the one whose age only grows; a screenshot of this line at
  /// the moment undo does nothing says its kind. ↩️It said `mouse` (유저
  /// 2026-10-09): the pen's own echo (F-400) — see [_letGoOfLostLifts].
  String get held => _down.isEmpty
      ? 'none'
      : [
          for (final down in _down.entries)
            '${down.value.kind.name}#${down.key} '
                '+${_secondsSince(down.value.timeStamp)}s',
        ].join(' · ');

  String _secondsSince(Duration since) =>
      ((_lastHeard - since).inMilliseconds / 1000).toStringAsFixed(1);

  /// One event off the global pointer route.
  void note(PointerEvent event) {
    _lastHeard = event.timeStamp;
    if (event is PointerHoverEvent || event is PointerDownEvent) {
      _letGoOfLostLifts(event);
    }
    if (event is PointerDownEvent) {
      _down[event.pointer] = event;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
    }
  }

  /// The window lost the OS's focus: every press lets go.
  void letGoOfEverything() => _down.keys.toList().forEach(_cancel);

  /// ⛔By HAND, not by pointer or device: the pen comes back under another
  /// id. ⛔Fingers are left alone — many land at once, and one landing says
  /// nothing about another still down. ⛔And a hand says nothing of
  /// another.
  ///
  /// 🚨NOR A PRESS OF ONE THAT CAME AFTER IT, by the events' own clock: a
  /// press held for its frame is handed to the binding again late
  /// (`PressesOnHold`), and is heard here after presses that came after it.
  /// 🐞Heard as a press of the hand's now, it cancelled the one that was
  /// down (검증/서피스 2026-12-27, card a-save-leaves-out-strokes-still-held-
  /// and-says-nothing): a colour or a tool pressed while strokes were held
  /// took nothing as it was let up, and the stroke the pen was on ended
  /// where it stood.
  ///
  /// ↩️F-232 (유저 2026-10-09, the census line the moment undo did nothing
  /// — `mouse#5027 +5.1s` held while only the pen moved) had a pen in the
  /// air let go of a MOUSE press too. That press was the pen's own echo
  /// (F-400, 2026-10-18): Windows reports the pen as a mouse as well, and
  /// the engine makes each such report with a button a press it never
  /// lifts. The echo no longer comes in (`PenEchoes`), and the rule it
  /// needed cancelled every echo a pen's drag had taken — the red `touch
  /// cancel` rows — so the rule went with it.
  void _letGoOfLostLifts(PointerEvent event) {
    final hand = _oneContactHand(event.kind);
    if (hand == null) {
      return;
    }
    final hovering = event is PointerHoverEvent;
    // A hover is no contact at all, its own pointer included; a press is
    // the contact now, and every OTHER press of its hand is lost.
    bool isLost(PointerDownEvent down) =>
        _oneContactHand(down.kind) == hand &&
        down.timeStamp <= event.timeStamp &&
        (hovering || down.pointer != event.pointer);

    _down.values
        .where(isLost)
        .map((down) => down.pointer)
        .toList()
        .forEach(_cancel);
  }

  /// The hand a pointer kind is, when that hand holds ONE contact at a time:
  /// a mouse has one set of buttons, a pen one tip — its eraser end is the
  /// same pen. Null for the rest.
  static PointerDeviceKind? _oneContactHand(PointerDeviceKind kind) =>
      switch (kind) {
        PointerDeviceKind.mouse => PointerDeviceKind.mouse,
        PointerDeviceKind.stylus ||
        PointerDeviceKind.invertedStylus => PointerDeviceKind.stylus,
        _ => null,
      };
}
