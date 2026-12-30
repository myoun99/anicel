import 'package:flutter/widgets.dart';

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/transform_track.dart' show TransformPose;
import '../../services/canvas_color_sampler.dart';
import 'effect_colour_marks.dart';
import 'effect_marks_shown.dart';
import 'row_transform_box.dart';

/// Where what a hand does to an effect's marks goes: a [point] and a
/// [colour] by its id, and the [values] a mark carried to a point of the
/// canvas makes — each shown while it goes and written once, let go.
typedef EffectMarkLandings = ({
  RowBoxLanding<CanvasPoint> Function(String id) point,
  RowBoxLanding<CanvasPoint> Function(
    Map<String, double> Function(CanvasPoint onCanvas) valuesAt,
  )
  values,
  RowBoxLanding<int> Function(String id) colour,
});

/// THE MARKS AN EFFECT'S VALUES ARE TOUCHED BY, on the canvas: a point's
/// cross (I-132-Q12 b), the one a row's anchor point is placed with; the
/// squares, discs and lines of its lengths and angles; and at the picture's
/// foot the strips and the colours of what is of no place
/// ([EffectMarksShown]).
class EffectMarksBox extends StatefulWidget {
  const EffectMarksBox({
    required this.marks,
    required this.landings,
    required this.openSampler,
    required this.onCancelled,
    required this.pasteboard,
    required this.viewport,
    this.tangents = const [],
    super.key,
  });

  final EffectMarksShown marks;
  final EffectMarkLandings landings;
  final CanvasColourSamplerOpener openSampler;

  /// A drag let go where it began, or taken away: what it showed goes.
  final VoidCallback onCancelled;

  final PasteboardWall pasteboard;
  final CanvasViewport viewport;
  final List<RowBoxTangent> tangents;

  @override
  State<EffectMarksBox> createState() => _EffectMarksBoxState();
}

class _EffectMarksBoxState extends State<EffectMarksBox> {
  late final ReadingOfAPress _reading = ReadingOfAPress(
    () => widget.openSampler(),
  );

  void _cancelled() {
    _reading.close();
    widget.onCancelled();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final EffectMarksBox(:marks, :landings, :viewport) = widget;
      final laid = marks.laidOn(viewport, room.biggest);
      return Stack(
        fit: StackFit.expand,
        children: [
          RowTransformBox(
            // A mark frames nothing: it stands alone, as a row's anchor does
            // over a row with nothing drawn.
            corners: const [],
            pose: TransformPose(
              center: marks.points.firstOrNull?.at ?? CanvasPoint(x: 0, y: 0),
            ),
            pasteboard: widget.pasteboard,
            viewport: viewport,
            onCancelled: _cancelled,
            crosses: [
              for (final (:id, :at) in marks.points)
                (at: at, value: at, landing: landings.point(id)),
            ],
            marks: [for (final mark in laid.carried) _markOf(mark)],
            guides: laid.guides,
            tangents: widget.tangents,
          ),
          for (final (:id, :argb, :at) in laid.swatches)
            CanvasSwatch(
              id: id,
              argb: argb,
              at: at,
              landing: landings.colour(id),
            ),
        ],
      );
    },
  );

  RowBoxMark _markOf(EffectMarkCarried mark) => (
    shape: mark.shape,
    at: mark.at,
    aside: mark.aside,
    share: mark.share ?? 0,
    colour: switch (mark.argb) {
      null => null,
      final argb => Color(argb),
    },
    landing: switch (mark.valuesAt) {
      null => _reading.takenBy(
        widget.landings.colour(mark.handle.value!),
        none: widget.onCancelled,
      ),
      final valuesAt => widget.landings.values(valuesAt),
    },
  );
}
