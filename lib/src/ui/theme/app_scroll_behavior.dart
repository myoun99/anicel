import 'package:flutter/gestures.dart'
    show GestureVelocityTrackerBuilder, PointerDeviceKind, PointerDownEvent;
import 'package:flutter/material.dart';

import '../input/scroller_press_hold.dart';
import '../input/two_axis_drag.dart' show SheetScrollPhysics;
import '../panels/panel_scrollbar.dart';

/// The app's scroll behaviour: ONE scrollbar vocabulary, everywhere.
///
/// The app had two species living side by side and nobody had counted
/// them. `MaterialScrollBehavior.buildScrollbar` puts a framework
/// `Scrollbar` on every vertical scrollable on a desktop platform, so some
/// thirty surfaces — panel bodies, dialog bodies, the media list, the
/// preset grid, popup menus — wore Flutter's bar while the timeline rails,
/// the canvas panbars and the three [PanelScrollbar] callers wore ours.
/// They diverged in the one way a hand notices: our thumb is 4px in every
/// state and the framework's grew to 6 under the pointer (유저, R4:
/// 호버중에 크기가 커지는데? 안커지도록 — and that came from our own
/// `ScrollbarThemeData`, not from Flutter's defaults).
///
/// What every scrollable gets here is [PanelScrollbar], which is the shape
/// the user asked for by name (「띠 패널 스크롤바처럼」):
///
///  * **It exists only while it can scroll.** Presence is the signal.
///    ⛔This is not the framework's fade — the bar follows the CONTENT and
///    never the clock, so an overflowing surface shows its bar for as long
///    as it overflows.
///  * **Constant thickness.** Nothing about it moves when you touch it.
///  * **Colour is the whole state machine**, and it lights accent on
///    pointer-DOWN rather than waiting for a drag to start.
///  * **It costs no layout.** The lane lies over the content's end edge, so
///    a surface that fits pays nothing for a bar it does not have.
///
/// ★It bars BOTH axes, which Flutter never has
/// (`MaterialScrollBehavior.buildScrollbar` returns the child unchanged for
/// `Axis.horizontal`), so the sideways scroll a narrow rail puts the conte
/// and the timesheet into finally says so. 유저 확정: 내용에만 — the four
/// places where a horizontal scroller is a COMPRESSED TOOL STRIP rather
/// than content opt out by hand, because a 12px lane laid across a 30px
/// toolbar takes the bottom third of every button in it.
///
/// ⚠️Surfaces it provably cannot reach build their own `Scrollbar` inside
/// the framework — `DropdownButton`'s menu and `MenuAnchor`'s panel wrap
/// themselves in `copyWith(scrollbars: false)` to do it, and the About
/// dialog's license page does too. The app opens only the last of them now
/// (every picker is the shared flyout since F-230). `ScrollbarThemeData` in
/// [buildAppTheme] is their only styling, and it is kept in step with this
/// on purpose rather than left as dead prose.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  /// 🚨★★★ONE RULE FOR EVERY DEVICE (유저 2026-08-29): 「펜/마우스/터치를
  /// 스크롤 경쟁을 완벽하게 해결. 즉 셋 다 취급 통일하고 슬라이더위에서
  /// 조작은 슬라이더만 조작하게하고 **스크롤 애초에 발동 안 하도록**」.
  ///
  /// The framework leaves the mouse out because on a text-selecting page a
  /// mouse drag means selection. This app is not that page: a mouse drag on
  /// empty space is a scroll, and 유저 asked for it by name —
  /// 「마우스로 드래그로 스크롤하면 편하니까 넣고싶은거고」.
  ///
  /// 🪦IT CAME BACK OUT ONCE, and the reason is worth keeping because it is
  /// what the whole press-claim design had to answer. Flutter's
  /// `computeHitSlop` hardcodes a MOUSE to `kPrecisePointerHitSlop` — ONE
  /// pixel — and ignores the gesture settings for that kind alone, so a
  /// `Scrollable` that takes mouse drags wins the arena a pixel into any
  /// click. 🧪Measured then: a 2px mouse shake scrolled 1.0 and fired ZERO
  /// taps, which is 유저 2026-08-30 「**펜마우스만 그자리에서 손떼야
  /// 작동함**」.
  ///
  /// ⛔A THRESHOLD WAS NOT THE ANSWER, and 유저 said so: 「왜 18px 이딴규칙
  /// 설정하려고하는거지? 그게아니라 **클릭이 버튼이면 스크롤 절대
  /// 발생안하게한다**고. 다음 클릭으로 빈공간을 제대로 클릭해야 스크롤
  /// 발생하는거라고」. Raising the claim's slop only meant the scroller won
  /// the pixel first.
  ///
  /// ★What made this safe is that a claimed control no longer needs the
  /// gesture arena at all: [ControlPressClaim] takes the drag at whatever
  /// distance the device really uses and fires the button itself, on the
  /// press for a swipe column and on the release-inside for everything else.
  /// So the mouse is in, and a click that wobbles is still a click.
  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
  };

  /// 🚨★★★F-202 — every scroller in the app is offered its presses here, so
  /// a press that lands in one is held for it against any scroller running
  /// across it ([holdThePressForItsScroller] — 유저: 「안에서 동작하는
  /// 스크롤이나 드래그는 절대 밖으로 안새게」).
  ///
  /// ⚠️It rides the tracker builder because nothing else reaches EVERY
  /// scroller: the scrollbar and overscroll hooks are switched off by
  /// `copyWith` (the strip of panels takes `scrollbars: false`, the timeline
  /// grids `overscroll: false`), and a scroller's recogniser takes no other
  /// input from its behaviour at the moment it takes a press. The tracker it
  /// hands back is the platform's, untouched.
  @override
  GestureVelocityTrackerBuilder velocityTrackerBuilder(BuildContext context) {
    final track = super.velocityTrackerBuilder(context);
    return (event) {
      if (event is PointerDownEvent) {
        holdThePressForItsScroller(context, event, track);
      }
      return track(event);
    };
  }

  /// 🗣️I-155 — a sheet's scrollers leave a notch turned with Alt to the
  /// sheet's zoom ([SheetScrollPhysics]). Here for the tracker's reason above:
  /// a sheet's frames sit under configurations read off a context above
  /// the sheet, and only what this behaviour hands every scroller reaches
  /// them all.
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      SheetScrollPhysics(parent: super.getScrollPhysics(context));

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    // ⛔NOT A MOBILE VERTICAL VIEW, and not for symmetry with Flutter — for
    // a reason that makes the alternative impossible. On the mobile
    // platforms a vertical scroll view with no controller of its own
    // inherits the ROUTE's `PrimaryScrollController`
    // (`PrimaryScrollController.shouldInherit`), so every such view on a
    // page shares ONE controller. A bar that reads that controller cannot
    // tell which of them it is over — and reading `position` at all throws
    // once two are attached. The guard inside [PanelScrollbar] keeps that
    // from taking the frame down, but the honest consequence is that the bar
    // would simply never appear there, and a rule that silently does not
    // apply is worse than one that says where it applies.
    //
    // A HORIZONTAL view inherits nothing: the route hands its controller to
    // the vertical axis alone (`automaticallyInheritForAxes`, which the app
    // leaves at its default), so a sideways scroller always reads its own,
    // and is barred on every device (🗣️F-502, 유저 2026-10-29: 「알약쪽
    // 줄어들면 바로 스크롤바 생기게. 갤탭에서 확인한바 안생김. 알약이든
    // 뭐든 줄어들어서 잘리면」). ↩️It was desktop only, both axes — so on a
    // tablet a command bar's pills and zoom were cut away with nothing to
    // say so.
    //
    // 🔜Barring mobile's vertical views properly means reading the metrics
    // off each scrollable's own `ScrollMetricsNotification` instead of off
    // a controller. That is a real change and it is not this round's.
    final axis = axisDirectionToAxis(details.direction);
    switch (getPlatform(context)) {
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        break;
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        if (axis == Axis.vertical) {
          return child;
        }
    }
    final controller = details.controller;
    if (controller == null) {
      // Not reachable from a real `Scrollable` — it always passes its
      // effective controller, falling back to one it owns — but a hand-made
      // `ScrollableDetails` may not, and a bar with nothing to read is
      // worse than no bar.
      return child;
    }
    // ⛔NEVER inside a text field. `EditableText` scrolls itself when it is
    // multiline and DELEGATES the scrollbar decision to us
    // (`copyWith(scrollbars: _isMultiline)`), so without this the conte's
    // action field, the timesheet memo and every multiline prompt would
    // grow a lane down their right edge — and the lane hit-tests opaque, so
    // it would swallow the taps that put the caret at the end of a line.
    // A text field says "there is more" with its own caret and text; it
    // does not need a bar to.
    if (context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return child;
    }
    return PanelScrollbar(controller: controller, axis: axis, child: child);
  }
}

/// Declares a scrollable to be CHROME rather than content, so the app's
/// scrollbar stays off it.
///
/// The users are compressed tool strips — a panel header's trailing
/// controls, a dialog's tab row. They scroll as an escape valve when the
/// window squeezes them, and a bar there is not information: it is a lane
/// lying across a 30px row of buttons, eating the bottom third of each
/// one's target.
///
/// 유저 확정 (R4): 가로 스크롤은 내용에만. Content that overflows sideways —
/// a sheet laid out at its own minimum width inside a narrow rail — keeps
/// its bar, because there the bar is the only thing that says the rest of
/// the page is out there.
///
/// ★THE FRAME PANELS' COMMAND BAR IS NOT ON THIS LIST (🗣️유저 2026-12-13,
/// the-squeezed-pill-row-wears-the-thin-bar-again: 「줄어들면 그냥 전처럼
/// 스크롤바 띄우는데 … 공용에 있는거 얇은거 쓰고」): a 36px row of 28px
/// pills, the one strip whose buttons the user watches disappear as the
/// region narrows, wears the app's bar in the thin lane while it overflows
/// (`timeline_command_bar.dart` says where). ↩️It left the list on
/// 2026-08-10 (「버튼 사라지기 시작하면 생기는 스크롤바」, and F-502 10-29 on
/// every device), came back for F-685 (12-10: 「그냥 삭제 … 빈공간
/// 드래그해서 스크롤가능하니까」), and left again.
class UnbarredScrollable extends StatelessWidget {
  const UnbarredScrollable({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
    child: child,
  );
}
