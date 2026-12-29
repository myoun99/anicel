import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../models/timeline_row_address.dart';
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

/// A wash: where it stands and what it wears — a box's, or the shape of
/// what it lies over (a V row's cut, `storyboardCutWashOn`).
typedef TimelineWash = ({Rect rect, Decoration decoration});

/// [wash] on [canvas]: what it wears, over where it stands — a layer's
/// one way to paint a wash it is handed rather than lays as a box.
void paintTimelineWash(Canvas canvas, TimelineWash wash) {
  final painter = wash.decoration.createBoxPainter();
  painter.paint(
    canvas,
    wash.rect.topLeft,
    ImageConfiguration(size: wash.rect.size),
  );
  painter.dispose();
}

/// THE HOVERED UNIT'S WASH (I-211-Q1): what [washOf] answers for where
/// [hover] stands — the standing wash's own place, from its own code, and
/// the hover's look (`timelineHoverWashDecorationAt`): a hovered block
/// wears what the block the playhead stands on wears, a cell with none the
/// hover's lift; none where it would stand on what the playhead does.
///
/// 🚨A HOVER MOVES NO BUILD: painted alone, in a layer of its own — the
/// hover is all that moves it (`HeldHover`). 🔬The rulers' hover, the same
/// way: a frame crossed built nothing and painted its writing alone (I-211
/// census).
class TimelineHoverWash extends StatefulWidget {
  const TimelineHoverWash({
    super.key,
    required this.hover,
    required this.washOf,
  });

  final ValueListenable<TimelineFrameHover?> hover;

  /// The wash where the pointer hovers — at the host's standing wash's
  /// place, where the playhead does not stand.
  final TimelineWash? Function(TimelineFrameHover hover) washOf;

  @override
  State<TimelineHoverWash> createState() => _TimelineHoverWashState();
}

class _TimelineHoverWashState extends State<TimelineHoverWash> {
  /// What its layer shows — one for every painter it is built with.
  final _ShownWash _shown = _ShownWash();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _TimelineHoverWashPainter(
          hover: widget.hover,
          washOf: widget.washOf,
          shown: _shown,
        ),
      ),
    ),
  );
}

/// The wash a [TimelineHoverWash]'s layer shows, as its last paint left it.
final class _ShownWash {
  TimelineWash? wash;
  bool painted = false;
}

class _TimelineHoverWashPainter extends CustomPainter {
  _TimelineHoverWashPainter({
    required this.hover,
    required this.washOf,
    required this.shown,
  }) : super(repaint: hover);

  final ValueListenable<TimelineFrameHover?> hover;
  final TimelineWash? Function(TimelineFrameHover hover) washOf;
  final _ShownWash shown;

  TimelineWash? get _wash {
    final at = hover.value;
    return at == null ? null : washOf(at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final wash = _wash;
    shown
      ..wash = wash
      ..painted = true;
    if (wash != null) {
      paintTimelineWash(canvas, wash);
    }
  }

  /// 🚨Built again with its host at every playhead move — a playing tick
  /// among them — it repaints only where the wash it draws changed.
  ///
  /// ⛔Never asks [old] for its wash: [old]'s [washOf] answers off the
  /// host as it was built then. 🔬The conte's held its track's old copy,
  /// and asked again after a drag laid the cuts anew it looked that track
  /// up in the new project and found none (I-211, 2026-12-10). The wash
  /// the layer shows ([shown]) is what is compared.
  @override
  bool shouldRepaint(_TimelineHoverWashPainter old) =>
      old.hover != hover || !old.shown.painted || old.shown.wash != _wash;

  /// It says nothing to a screen reader — asked, the framework takes
  /// [shouldRepaint] for the answer, and the wash was found once more.
  @override
  bool shouldRebuildSemantics(_TimelineHoverWashPainter old) => false;
}
