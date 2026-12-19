import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/cut_id.dart';
import '../widgets/tick_layer.dart';
import 'frame_ruler_view.dart';
import 'ruler_marker_layer.dart';
import 'timeline_cut_end_handle.dart';
import 'timeline_drag_preview.dart';
import 'timeline_frame_geometry.dart' show TimelineFrameGeometryHandle;
import 'timeline_frame_header_row.dart';
import 'timeline_grid_metrics.dart';
import 'timeline_ruler_cut_end_boundary.dart';
import 'timeline_ruler_norishiro_boundary.dart';

class TimelineFrameRuler extends StatelessWidget {
  const TimelineFrameRuler({
    super.key = const ValueKey<String>('timeline-frame-ruler'),
    required this.frameStartIndex,
    required this.frameEndIndexExclusive,
    required this.playbackFrameCount,
    required this.leadingFrameSpacerWidth,
    required this.trailingFrameSpacerWidth,
    required this.metrics,
    this.framesPerSecond = 24,
    this.rulerView = FrameRulerView.frames,
    this.pages,
    this.windowBucket,
    this.viewportMainExtent = 0,
    this.geometry,
    this.dragPreview,
    this.previewCutId,
    this.movieEndUnder,
    this.endLineDrag,
    this.noriShiro,
    this.axis = Axis.horizontal,
    this.playhead,
    this.hover,
    this.markers,
  });

  final int frameStartIndex;
  final int frameEndIndexExclusive;
  final int playbackFrameCount;
  final double leadingFrameSpacerWidth;
  final double trailingFrameSpacerWidth;
  final TimelineGridMetrics metrics;
  final int framesPerSecond;
  final FrameRulerView rulerView;

  /// How many frames a page of the cut's X-sheet holds
  /// ([TimelineRulerScale.pages]).
  final TimelineRulerPages? pages;

  /// PRO-TIMELINE scrolling (UI-R15→R16): the strip windows itself off
  /// the quantized bucket — pass the full bounds, repaint per crossing.
  final ValueListenable<int>? windowBucket;
  final double viewportMainExtent;

  /// The window box the strip is laid in — its host's rows', handed to the
  /// header row ([TimelineFrameHeaderRow.geometry]).
  final TimelineFrameGeometryHandle? geometry;

  /// End-line live follow (UI-R18 #14): while a trim drag targets
  /// [previewCutId], the ruler's boundary line rides the previewed
  /// duration so it never splits from the body's line. Null = static.
  final ValueListenable<TimelineDragPreview?>? dragPreview;
  final CutId? previewCutId;

  /// Where the MOVIE ends under a drag, when this ruler's end is the movie's
  /// (the storyboard): the ruler's end line rides every drag that moves it
  /// with the strip's (F-18, F-119). Null on a ruler whose end is one cut's.
  final int Function(TimelineDragPreview preview)? movieEndUnder;

  /// The end line's drag — the active cut's end, or the movie's — that the
  /// ruler holds its line by as the frames do (H106, [RulerEndLine]); null
  /// flies the flag held by none.
  final EndLineDrag? endLineDrag;

  /// How many frames the cut is DRAWN for — its 尺 plus the のりしろ a
  /// transition span crossing one of its boundaries asks for — and the word
  /// spelled across the handle. Null (or no further than
  /// [playbackFrameCount]) draws no handle at all, which is every cut nothing
  /// crosses; an empty word keeps the line alone. Asked wherever the ruler
  /// hears a drag, so both ride a transition span dragged over the cut's
  /// boundary (`TimelineGridHooks.noriShiro`).
  final TimelineNoriShiro Function()? noriShiro;

  /// The playhead the ruler writes its own pair at (I-16), handed to the
  /// header row; null mounts no writing.
  final ValueListenable<int?>? playhead;

  /// The frame a pointer hovers over on the ruler (I-209), written as the
  /// playhead's pair is — its scrub's (`TimelineFrameScrub.hover`); null
  /// writes none.
  final ValueListenable<int?>? hover;

  /// The ruler's markers and their verbs (I-169), handed to the header row;
  /// null mounts none.
  final RulerMarkerHooks? markers;

  /// The frame axis direction — horizontal for the timeline ruler, vertical
  /// for the X-sheet's frame-number rail.
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final dragPreview = this.dragPreview;
    return Stack(
      children: [
        TimelineFrameHeaderRow(
          frameStartIndex: frameStartIndex,
          frameEndIndexExclusive: frameEndIndexExclusive,
          playbackFrameCount: playbackFrameCount,
          leadingFrameSpacerWidth: leadingFrameSpacerWidth,
          trailingFrameSpacerWidth: trailingFrameSpacerWidth,
          metrics: metrics,
          framesPerSecond: framesPerSecond,
          rulerView: rulerView,
          pages: pages,
          windowBucket: windowBucket,
          viewportMainExtent: viewportMainExtent,
          geometry: geometry,
          playhead: playhead,
          hover: hover,
          markers: markers,
        ),
        // 🚨F-244: the two marks a drag moves are asked on EVERY step of every
        // drag, so they lay out and paint on a layer of their own — rebuilt
        // bare in the grid's layout scope, a step laid that scope out again
        // and repainted the whole panel around them, the layer rail's
        // controls included.
        // 🚨Drawn live (a-row-pick-breaks-the-timeline-dock-image, 12-18 —
        // [TickLayer.alwaysLive]): a drag moves them, and the conte's ruler
        // is built again for every row picked on its rail (its host prints
        // the rail's row), which lays the layer out again — folded into the
        // dock's image, the pick took the dock again.
        TickOverlay(
          alwaysLive: true,
          children: [
            // The のりしろ boundary UNDER the red line: it marks how much is
            // DRAWN, which is a length, while the red line marks where the cut
            // ends. Both, so the two questions stay two answers.
            //
            // The handle is a LENGTH past the boundary, so it RIDES a live
            // trim rather than standing still —
            // `timelineDrawnEndPreviewFrameCount` is the one function the wash
            // edge and the body's line read too, which is what keeps the three
            // from splitting apart mid-drag.
            TimelineRulerNoriShiro(
              dragPreview: dragPreview,
              cutId: previewCutId,
              movieEndUnder: movieEndUnder,
              playbackFrameCount: playbackFrameCount,
              noriShiro: noriShiro,
              metrics: metrics,
              axis: axis,
            ),
            RulerEndLine(
              playbackFrameCount: playbackFrameCount,
              metrics: metrics,
              dragPreview: dragPreview,
              cutId: previewCutId,
              movieEndUnder: movieEndUnder,
              drag: endLineDrag,
              axis: axis,
            ),
          ],
        ),
      ],
    );
  }
}
