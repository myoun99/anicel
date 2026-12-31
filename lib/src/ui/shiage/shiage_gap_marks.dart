import 'package:flutter/widgets.dart';

import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../services/paint_gaps.dart';
import '../../services/pixel_marks.dart' show semiTransparentMark;
import '../camera/under_the_cameras_dim.dart';
import '../canvas/canvas_viewport_offset.dart';
import '../repaint_props.dart';
import 'shiage_cels.dart';
import 'shiage_view.dart';

/// The holes left unpainted in the cels [view]'s checks look at, each
/// boxed red over the canvas (🗣️I-213 ③, 「빈 틈 표시를 벡터 UI 빨간
/// 사각형으로」 — [paintGapsOf]). Found again as the cels move and as the
/// thickness is set, the box found last standing till the next are
/// ([ShiageCelsRead]).
class ShiageGapMarks extends StatelessWidget {
  const ShiageGapMarks({
    super.key,
    required this.view,
    required this.cels,
    required this.canvas,
    required this.viewport,
  });

  final ShiageView view;
  final ShiageCels cels;
  final CanvasSize canvas;
  final CanvasViewport viewport;

  @override
  Widget build(BuildContext context) => ShiageCelsRead<List<PaintGap>>(
    view: view,
    cels: cels,
    by: (view.gapThickness, canvas),
    read: (cels, giveWay) => paintGapsOf(
      cels,
      canvas: canvas,
      most: view.gapThickness,
      giveWay: giveWay,
    ),
    none: const [],
    builder: (context, gaps) => SeenThroughTheDim(
      child: CustomPaint(
        key: const ValueKey<String>('shiage-gap-marks'),
        painter: ShiageGapMarksPainter(gaps: gaps, viewport: viewport),
      ),
    ),
  );
}

/// [gaps] boxed as the screen shows the canvas through [viewport]: each a
/// line [line] of the screen's pixels wide whatever the zoom, [room] of
/// them off the hole all round — a hole a pixel wide shows at any zoom.
/// Red as the semi-transparent pixels are marked ([semiTransparentMark]):
/// the colour the finishing checks call a fault in.
class ShiageGapMarksPainter extends CustomPainter with RepaintOnProps {
  ShiageGapMarksPainter({required this.gaps, required this.viewport});

  final List<PaintGap> gaps;
  final CanvasViewport viewport;

  static const double line = 1.5;
  static const double room = 3;

  @override
  Object get props => (gaps, viewport);

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = line
      ..color = Color(semiTransparentMark.argb);
    final off = room / viewport.zoom;
    Offset at(num x, num y) => viewport.canvasToViewportOffset(
      CanvasPoint(x: x.toDouble(), y: y.toDouble()),
    );
    for (final gap in gaps) {
      final (left, top) = (gap.left - off, gap.top - off);
      final (right, bottom) = (gap.right + off, gap.bottom + off);
      canvas.drawPath(
        Path()..addPolygon([
          at(left, top),
          at(right, top),
          at(right, bottom),
          at(left, bottom),
        ], true),
        ink,
      );
    }
  }
}
