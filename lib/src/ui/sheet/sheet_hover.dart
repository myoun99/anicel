import 'package:flutter/material.dart';

import '../theme/app_theme.dart' show AppShapes;
import '../timeline/timeline_cell_style.dart' show timelineStandingWashColor;
import '../widgets/hover_wash.dart' show Wash, hoverLiftOf;

/// What a place on a sheet of paper wears while a pointer hovers it — the
/// frame area's hover, laid on paper.
///
/// 🗣️F-756 (유저 2026-12-30): 「평소엔 지금이랑 똑같은데 호버하면 버튼모양대로
/// 뭔가 반투명한 바탕이 되고 커서도 손가락커서」 · 「대사나 내용쪽도 호버시
/// 뭔가 바탕색 … 이런 호버 시각적피드백은 타임라인이랑 같은 사상임」.
enum SheetHoverLook {
  /// A button printed on the paper: the lift, in a control's shape.
  button,

  /// A cell a block's words stand in: what a hovered block wears.
  block,

  /// A cell with none: the lift, in the cell's square.
  blank;

  /// The wash over [place], on the screen.
  Wash over(Rect place) => (
    rect: place,
    decoration: switch (this) {
      button => ShapeDecoration(
        color: _lift,
        shape: AppShapes.control(place.shortestSide),
      ),
      block => BoxDecoration(color: timelineStandingWashColor),
      blank => BoxDecoration(color: _lift),
    },
  );

  /// The paper's ink, as thin as the frame area's lift.
  static final Color _lift = hoverLiftOf(Colors.black);
}

/// A place on a sheet that says when a pointer is over it: [hover] holds its
/// [name] while one is.
class SheetHoverSpot extends StatelessWidget {
  const SheetHoverSpot({
    super.key,
    required this.name,
    required this.hover,
    this.cursor = MouseCursor.defer,
    required this.child,
  });

  final String name;
  final ValueNotifier<String?> hover;
  final MouseCursor cursor;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: cursor,
    onEnter: (_) => hover.value = name,
    onExit: (_) {
      if (hover.value == name) {
        hover.value = null;
      }
    },
    child: child,
  );
}
