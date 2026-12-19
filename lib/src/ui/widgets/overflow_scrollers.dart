import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../input/pen_friendly_scroll_controller.dart';
import '../input/scroller_press_hold.dart';
import '../input/wheel_law.dart' show ShortRoomScrollPhysics;
import 'app_scrollbar.dart';

/// A body with a FLOOR: laid out at no less than [minWidth] × [minHeight],
/// and scrolled instead of squeezed when the room is smaller.
///
/// 🚨ONE TREE SHAPE whether the body fits or not (F-103). Both scrollers are
/// always there, around a box that is the room where the room holds the
/// floor and the floor where it does not, so crossing the floor changes how
/// far they scroll, never what the body sits in. Mounted only on the axis
/// that overflowed, crossing the floor changed the parent chain and the
/// body's state was new: a docked viewer read its file again when a
/// neighbour opened (the dock says whose words those were), and a list came
/// back scrolled to the top. With nothing to scroll they take no drag and
/// no wheel (the platform physics accept no user offset at zero extent).
///
/// 🗣️floor-lanes-show-only-when-the-panel-overflows (유저 2026-12-08, the
/// timeline's lane in view: 「필요없는 상황에선 안보이게 할수있나. 없다가
/// 생기는거 허용할테니」): an axis keeps a lane of its own while the room is
/// short of its floor — the bottom for a [minWidth], the right for a
/// [minHeight] — and none while the room holds it. An axis with no floor
/// can never scroll and never has one. ⚠️The user's exception to 「없다가
/// 생기는 UI 금지」 that takes the ROOM away too is THIS lane alone: a
/// list's bar inside a panel keeps its lane, as every other bar does, and
/// only its thumb waits for something to scroll (F-692, 12-10 —
/// [AppScrollbarGeometry]). 🗣️Its Q1 (12-08: 「지금처럼 멈춘다 — 막대는
/// 필요할 때만」): the timeline's and the conte's floors stay, the dock's
/// splitter stopping on them, so their lane comes only in a window too
/// short to give them — the card's other half, those two floors taken
/// away, is not done.
///
/// ↩️the-brush-preset-row-runs-over-on-a-portrait-phone-Q1 (유저 2026-12-04
/// 「최소 크기가 있는 방향에만 레인」) kept it always, its thumb filling the
/// lane while nothing scrolled. ↩️Before that they drew no bar of their own
/// and switched none off: the bar the app's behaviour lays over a scroller
/// stood only where a panel's strip had not switched it off, and on a
/// tablet never down the right — a sideways scroll a narrow screen put the
/// brush library into said nothing (검증/서피스 12-04).
///
/// ⛔The overlay bar is off for THESE TWO scrollers alone: the body gets the
/// behaviour it was given back, so a list inside it keeps its own bar
/// (`PanelScrollbar` says why a config switched off around a body silences
/// everything nested in it).
///
/// ⛔ONE COPY. The dock, the media pool and the import window's table each
/// wrote this — the last one's comment named the second as its model — and
/// only the dock had learned the tree-shape law (card
/// `overflow-escape-three-copies`, 2026-09-28).
///
/// 🚨★★★THE SCROLLERS ARE PEN-FRIENDLY. A `ScrollPosition` ignore-pointers
/// its viewport's CHILDREN for the life of any scroll activity, and the
/// children here are the body itself. So while one of these coasts, a pen
/// or finger landing on the body reaches nothing and the press falls
/// through to whatever is behind. 유저 2026-08-29 「어차피 같은상황에서
/// **타임라인을 옆 패널로 둬도 문제 발생**했단얘기니까」 — whatever is squeezed
/// gets it, so the fix belongs to the thing that squeezes.
///
/// The controllers are THIS State's (F-103), so they live exactly as long as
/// the scroll views they drive. They used to be one pair for a whole dock
/// group, and a keep-alive tab stays built offstage with its scrollers — so
/// two kept tabs that both overflowed put one controller on two views, and
/// `PanelScrollbar`, which reads a controller only while it has exactly one
/// position, stood the shown tab's bar down the next time the dock moved.
class OverflowScrollers extends StatefulWidget {
  const OverflowScrollers({
    super.key,
    this.minWidth = 0,
    this.minHeight = 0,
    this.verticalLane,
    required this.child,
  });

  final double minWidth;
  final double minHeight;

  /// The right lane's width where the body says one — the bar that moves it
  /// up and down; the lane its scope gives where null.
  ///
  /// 🗣️F-440 (유저 2026-10-23): 「타임라인/콘티패널쪽은 세로 이동을 두꺼운거,
  /// 가로를 얇은것」 — the timeline's and the conte's floor move them up and
  /// down too. ↩️Their right lane stood at the dock's thin 8, under the 5
  /// the region's edge grip lies over (F-452 lets it lie over their bars
  /// because those are thick): a pointer on the thumb's middle took the
  /// grip, and three pixels of the bar were left to it.
  final double? verticalLane;
  final Widget child;

  @override
  State<OverflowScrollers> createState() => _OverflowScrollersState();
}

class _OverflowScrollersState extends State<OverflowScrollers> {
  final ScrollController _vertical = PenFriendlyScrollController();
  final ScrollController _horizontal = PenFriendlyScrollController();

  @override
  void initState() {
    super.initState();
    // One surface scrolled two ways, not a scroller inside a scroller.
    scrollTogether(_horizontal, _vertical);
  }

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  /// The room as it was given on an axis where it holds the floor, and
  /// exactly the floor on an axis where it does not.
  BoxConstraints _floored(BoxConstraints room) => BoxConstraints(
    minWidth: room.maxWidth < widget.minWidth ? widget.minWidth : room.minWidth,
    maxWidth: math.max(room.maxWidth, widget.minWidth),
    minHeight: room.maxHeight < widget.minHeight
        ? widget.minHeight
        : room.minHeight,
    maxHeight: math.max(room.maxHeight, widget.minHeight),
  );

  /// The lanes [room] needs: [across] thick along the bottom where it is
  /// narrower than the width's floor, [down] wide down the right where it
  /// is shorter than the height's — each counted with the other's taken out
  /// of it, so a lane that takes the room the other axis had leaves that
  /// one short too.
  ({double right, double bottom}) _lanesFor(
    BoxConstraints room, {
    required double across,
    required double down,
  }) {
    var right = 0.0;
    var bottom = 0.0;
    // Twice: a lane only ever comes, so the second pass is the last.
    for (var pass = 0; pass < 2; pass++) {
      bottom = room.maxWidth - right < widget.minWidth ? across : 0.0;
      right = room.maxHeight - bottom < widget.minHeight ? down : 0.0;
    }
    return (right: right, bottom: bottom);
  }

  @override
  Widget build(BuildContext context) {
    final lane = AppScrollbarLaneScope.of(context);
    final behavior = ScrollConfiguration.of(context);
    return LayoutBuilder(
      builder: (context, room) => _laid(
        behavior,
        _lanesFor(room, across: lane, down: widget.verticalLane ?? lane),
      ),
    );
  }

  Widget _laid(
    ScrollBehavior behavior,
    ({double right, double bottom}) lanes,
  ) {
    final (:right, :bottom) = lanes;
    // A STACK whose first child is always the body's, so a lane coming or
    // going — the room crossing the floor, a dock tab folded to no floor —
    // changes a padding and not the body's parent chain (F-103).
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Padding(
          padding: EdgeInsets.only(right: right, bottom: bottom),
          child: LayoutBuilder(
            builder: (context, constraints) => ScrollConfiguration(
              behavior: behavior.copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _horizontal,
                scrollDirection: Axis.horizontal,
                child: SingleChildScrollView(
                  controller: _vertical,
                  physics: const ShortRoomScrollPhysics(),
                  child: ScrollConfiguration(
                    behavior: behavior,
                    child: ConstrainedBox(
                      constraints: _floored(constraints),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (right > 0)
          Positioned(
            top: 0,
            right: 0,
            bottom: bottom,
            width: right,
            child: AppControllerScrollbar(
              controller: _vertical,
              axis: Axis.vertical,
            ),
          ),
        if (bottom > 0)
          Positioned(
            left: 0,
            right: right,
            bottom: 0,
            height: bottom,
            child: AppControllerScrollbar(
              controller: _horizontal,
              axis: Axis.horizontal,
            ),
          ),
      ],
    );
  }
}
