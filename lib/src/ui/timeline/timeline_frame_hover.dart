import 'package:flutter/widgets.dart';

import '../../models/timeline_row_address.dart';
import '../widgets/hover_wash.dart' show HoverWash;
import 'axis_turn.dart' show partAcross, partAlong;
import 'property_lane_model.dart' show TimelineDisplayRow;
import 'timeline_frame_geometry.dart';
import 'timeline_row_edges.dart';

/// WHERE ON THE FRAMES THE POINTER HOVERS (I-211): the frame — what the
/// ruler writes as it writes the playhead's — and the row it stands on,
/// none over the ruler or in a row's room.
///
/// 🗣️I-211-Q1 (유저 2026-12-10): 「프레임영역에 호버해도(빈칸이든 블록이든)
/// 이번에 만든 룰러 호버 시각적피드백 적용하도록. 즉 프레임쪽 빈칸 호버해도
/// 그 위치의 룰러쪽의 숫자 강조색됨. 법통일해서」 — so the ruler and the
/// frame area write ONE hover (`TimelineFrameScrub.frameHover`), and the
/// ruler reads its frame.
typedef TimelineFrameHover = ({int frame, TimelineRowAddress? row});

/// A grid's rows as a hover reads them across the frames: where each
/// stands ([edges]) and the address of the one at an index ([addressOf]) —
/// one question between them, which row stands at a point across.
typedef TimelineHoverRows = ({
  TimelineRowEdges edges,
  TimelineRowAddress? Function(int index) addressOf,
});

/// Where a pointer at [local] hovers over a grid's [rows] — [local] in the
/// rows' own coordinates, the frames running along [axis]: the frame
/// [frames] lays there and the row there — none in a row's room. None past
/// the frames: no frame stands there.
TimelineFrameHover? timelineFrameHoverAt(
  Offset local, {
  required Axis axis,
  required TimelineFrameGeometry frames,
  required TimelineHoverRows rows,
}) {
  final along = partAlong(axis, local);
  final across = partAcross(axis, local);
  if (along < 0) {
    return null;
  }
  final frame = frames.frameIndexAt(along);
  if (!frames.contains(frame)) {
    return null;
  }
  final index = rows.edges.rowAt(across);
  return (frame: frame, row: index == null ? null : rows.addressOf(index));
}

/// [rows]' address at [index] — none past them: a [TimelineHoverRows]'
/// `addressOf` over a grid's display rows.
TimelineRowAddress? Function(int index) timelineDisplayRowAddressOf(
  List<TimelineDisplayRow> rows,
) => (index) => index < rows.length ? rows[index].address : null;

/// THE HOVERED UNIT'S WASH (I-211-Q1) in the frame area: what its host
/// answers for where the pointer stands — the standing wash's own place, from
/// its own code, and the hover's look (`timelineHoverWashDecorationAt`): a
/// hovered block wears what the block the playhead stands on wears, a cell
/// with none the hover's lift; none where it would stand on what the playhead
/// does.
typedef TimelineHoverWash = HoverWash<TimelineFrameHover>;
