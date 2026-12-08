import 'package:flutter/widgets.dart';

import '../../models/block_move_ends.dart';
import '../theme/app_theme.dart';
import 'axis_turn.dart';
import 'timeline_cell_style.dart' show timelineSelectedFrameBorderColor;

/// The frame area a block move's lines are laid in: the [axis] its frames
/// run along, where a frame's edge stands on it ([alongOf]), and how far
/// across its rows reach — all of them ([across]) and one ([acrossRow]).
typedef BlockMoveLinesArea = ({
  Axis axis,
  double Function(int frame) alongOf,
  ({double start, double extent}) across,
  ({double start, double extent}) Function(int row) acrossRow,
});

/// [ends] as the lines a frame area stacks over its rows, one law for
/// every panel a block is moved on: a line down the whole area at each
/// outer end, and a line across one row where a block of it meets its
/// neighbour short of them. A line stands in the selection's accent, and
/// in the snap line's colour, twice as thick, where blocks meet
/// ([AppColors.snapLine] — 「붙었다」, as a carried key's snap line says
/// it on a header graph).
List<Widget> blockMoveEndLines(BlockMoveEnds ends, BlockMoveLinesArea area) => [
  _line(area, (
    key: 'block-move-start',
    frame: ends.start,
    meets: ends.startTouches,
  ), area.across),
  _line(area, (
    key: 'block-move-end',
    frame: ends.endExclusive,
    meets: ends.endTouches,
  ), area.across),
  for (final (:row, :frame) in ends.innerTouches)
    _line(area, (
      key: 'block-move-touch-$row-$frame',
      frame: frame,
      meets: true,
    ), area.acrossRow(row)),
];

/// How thick a line stands where nothing meets — and twice it where
/// blocks do.
const double _lineThickness = 1;

Widget _line(
  BlockMoveLinesArea area,
  ({String key, int frame, bool meets}) line,
  ({double start, double extent}) across,
) {
  final thickness = line.meets ? _lineThickness * 2 : _lineThickness;
  return placedAlong(
    area.axis,
    along: area.alongOf(line.frame) - thickness / 2,
    across: across.start,
    alongExtent: thickness,
    acrossExtent: across.extent,
    child: ColoredBox(
      key: ValueKey<String>(line.key),
      color: line.meets
          ? AppColors.snapLine
          : timelineSelectedFrameBorderColor,
    ),
  );
}
