import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/cut_id.dart';
import '../repaint_props.dart';
import '../theme/app_theme.dart';
import 'axis_turn.dart';
import 'ruler_marker_layer.dart'
    show rulerMarkerBandShare, rulerMarkerNotchShare;
import 'timeline_cut_end_boundary_line.dart';
import 'timeline_cut_end_handle.dart';
import 'timeline_drag_preview.dart';
import 'timeline_frame_range_policy.dart' show timelineCutEndBoundaryX;
import 'timeline_grid_metrics.dart';

class TimelineRulerCutEndBoundary extends StatelessWidget {
  const TimelineRulerCutEndBoundary({
    super.key = const ValueKey<String>('timeline-cut-end-boundary-ruler'),
    required this.left,
    this.axis = Axis.horizontal,
  });

  /// Main-axis offset of the boundary line (x when horizontal, y when
  /// vertical) — the shared `timelineCutEndBoundaryX` result.
  final double left;

  /// The frame axis direction: a vertical line in the horizontal ruler, a
  /// horizontal line in the X-sheet frame-number rail.
  final Axis axis;

  @override
  Widget build(BuildContext context) =>
      timelineCutEndBoundaryLine(left: left, axis: axis);
}

/// How far past its line a ruler's end line is held — the breadth the
/// frames' own grip has ([TimelineCutEndDragHandle]) — and the flag flown
/// there.
const double rulerEndGripExtent = 12;

/// Where a frame ruler's film stops — the timeline's ruler, the X-sheet's
/// rail and the conte panel's ruler alike: the red line across it, the FLAG
/// it flies in the markers' band ([rulerMarkerBandShare]) on the side past
/// the end, the line its pole — and, where the line can be dragged
/// ([drag]), the grip both are held by.
///
/// 🗣️H106 (유저 2026-11-30): 「엔드라인에 드래그 가능한거처럼 보이는 깃발이라던가
/// 넣기. 그리고 깃발은 룰러 위쪽줄에 위치해서 엔드라인자체가 진짜
/// 깃발처럼보이게. 그리고 룰러쪽도 이제 엔드라인 끌어서 조절가능하게」.
///
/// The flag is ALWAYS flown: a line no drag holds (no cut active) still
/// stands the one way — only the grip is the drag's. The grip is the strip
/// from the line out over the flag, the ruler's whole breadth: the frames
/// before the line are the cut's, so the last one's cell keeps its scrub and
/// its markers whole — the side the conte panel's strips hold their end
/// line by. A press there is the line's (the control law): the ruler under
/// it never scrubs.
///
/// ⛔ONE for the three rulers. ↩️The ruler and the rail each followed a drag
/// with a line of their own — two copies of one reading.
class RulerEndLine extends StatelessWidget {
  const RulerEndLine({
    super.key,
    required this.playbackFrameCount,
    required this.metrics,
    this.dragPreview,
    this.cutId,
    this.movieEndUnder,
    this.drag,
    this.axis = Axis.horizontal,
  });

  /// Where the film stops when nothing is in flight.
  final int playbackFrameCount;
  final TimelineGridMetrics metrics;

  /// The drag channel the line follows — a trim of [cutId], or on a ruler
  /// whose end is the movie's, whatever [movieEndUnder] says. With neither,
  /// no drag moves the line.
  final ValueListenable<TimelineDragPreview?>? dragPreview;
  final CutId? cutId;
  final int Function(TimelineDragPreview preview)? movieEndUnder;

  /// The line's drag; null where none holds it.
  final EndLineDrag? drag;

  /// The frame axis: across for the rulers, down for the rail.
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final dragPreview = this.dragPreview;
    if (dragPreview == null || (cutId == null && movieEndUnder == null)) {
      return _standingUnder(null);
    }
    return ValueListenableBuilder<TimelineDragPreview?>(
      valueListenable: dragPreview,
      builder: (context, preview, _) => _standingUnder(preview),
    );
  }

  /// The line, its flag and its grip as [preview] leaves them.
  Widget _standingUnder(TimelineDragPreview? preview) {
    final at = timelineCutEndBoundaryX(
      playbackFrameCount: timelineCutEndPreviewFrameCount(
        preview: preview,
        cutId: cutId,
        movieEndUnder: movieEndUnder,
        playbackFrameCount: playbackFrameCount,
      ),
      metrics: metrics,
    );
    final flag = CustomPaint(
      key: const ValueKey<String>('ruler-end-flag'),
      painter: RulerEndFlagPainter(axis: axis),
    );
    final drag = this.drag;
    return Positioned.fill(
      child: Stack(
        children: [
          TimelineRulerCutEndBoundary(left: at, axis: axis),
          stripAlong(
            axis,
            along: at,
            alongExtent: rulerEndGripExtent,
            child: drag == null
                ? IgnorePointer(child: flag)
                : WholeFramesGrip.endLine(
                    axis: axis,
                    cellExtent: metrics.frameCellWidth,
                    drag: drag,
                    child: flag,
                  ),
          ),
        ],
      ),
    );
  }
}

/// The flag's outline in a [box] the grip's size: from its pole — the
/// box's near edge, where the line stands — to the far edge, over the
/// markers' band of the ruler's breadth, the tail of a marker's ribbon cut
/// into its fly ([rulerMarkerNotchShare]): the markers' flag, flown.
///
/// ↩️A pennant (▶) first: where the line stands on a second — a cut of 24
/// or 48 frames — the next second's number stood under the flag's slanted
/// edge and showed past it. A swallowtail covers its pole's side whole.
Path rulerEndFlagOutline(Axis axis, Size box) {
  final along = extentAlong(axis, box);
  final band = extentAcross(axis, box) * rulerMarkerBandShare;
  Offset at(double along, double across) =>
      offsetAlong(axis, along: along, across: across);
  return Path()..addPolygon([
    at(0, 0),
    at(along, 0),
    at(along * (1 - rulerMarkerNotchShare), band / 2),
    at(along, band),
    at(0, band),
  ], true);
}

/// The end line's flag, in the line's red ([rulerEndFlagOutline]). Public
/// for the test probe.
class RulerEndFlagPainter extends CustomPainter with RepaintOnProps {
  RulerEndFlagPainter({required this.axis});

  final Axis axis;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      rulerEndFlagOutline(axis, size),
      Paint()..color = AppColors.danger,
    );
  }

  @override
  Object get props => axis;
}
