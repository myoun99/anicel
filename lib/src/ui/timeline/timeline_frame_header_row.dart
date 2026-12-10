import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../text/app_face.dart';
import 'timeline_frame_coordinate_policy.dart' show frameRangeVisibleWidth;
import 'timeline_frame_geometry.dart' show TimelineFrameGeometryHandle;
import 'frame_ruler_view.dart';
import 'ruler_marker_layer.dart';
import 'timeline_frame_ruler_painter.dart';
import 'timeline_ruler_playhead_writing.dart';
import 'timeline_grid_metrics.dart';

/// The frame ruler's header strip (UI-R10 #27, CSP/OpenToonz style): TWO
/// text lines — SECONDS on top (a plain second index at each second
/// boundary, nothing else), frame numbers below. The seconds display
/// toggle changes the BOTTOM line only: seconds mode repeats 1..fps per
/// second, frame mode counts absolute frame numbers.
///
/// PAINTERIZED (UI-R13 #1, the drawing rows' UI-R9 #12b treatment): the
/// whole strip is one CustomPaint — per-frame header widgets are gone,
/// so zoom steps and window shifts rebuild nothing here. Tests probe
/// [TimelineRulerScale.modelAt] / `cellRectFor` through
/// the 'timeline-frame-ruler-paint' key; selection stays on the
/// viewport-level scrub listeners (G8 — the strip is passive and takes no
/// frame of its own).
class TimelineFrameHeaderRow extends StatelessWidget {
  const TimelineFrameHeaderRow({
    super.key,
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
    this.playhead,
    this.hover,
    this.markers,
  });

  /// PRO-TIMELINE scrolling (UI-R15→R16): with these set the painter
  /// windows itself off the quantized bucket — pass the FULL frame
  /// bounds; repaints land once per span crossing.
  final ValueListenable<int>? windowBucket;
  final double viewportMainExtent;

  /// The window box the strip is laid in — its host's rows'
  /// ([TimelineRulerScale.geometry]).
  final TimelineFrameGeometryHandle? geometry;

  final int frameStartIndex;
  final int frameEndIndexExclusive;
  final int playbackFrameCount;
  final double leadingFrameSpacerWidth;
  final double trailingFrameSpacerWidth;
  final TimelineGridMetrics metrics;

  /// The project fps — the seconds line ticks on its boundaries.
  final int framesPerSecond;

  /// How the strip counts ([TimelineRulerScale.rulerView]).
  final FrameRulerView rulerView;

  /// How many frames a page of the cut's X-sheet holds
  /// ([TimelineRulerScale.pages]).
  final TimelineRulerPages? pages;

  /// The playhead the strip writes its own pair at (I-16), on a layer of
  /// its own above the strip — a null VALUE writes none; a strip without
  /// one (null) mounts the writing for its [markers] alone.
  final ValueListenable<int?>? playhead;

  /// The frame a pointer hovers over on the strip (I-209), written as the
  /// playhead's pair is — its scrub's (`TimelineFrameScrub.hover`); null
  /// writes none.
  final ValueListenable<int?>? hover;

  /// The ruler's markers and their verbs (I-169) — over the strip, under
  /// the playhead's writing; null mounts none and opens no menu.
  final RulerMarkerHooks? markers;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final width =
        leadingFrameSpacerWidth +
        frameRangeVisibleWidth(
          startFrameIndex: frameStartIndex,
          endFrameIndexExclusive: frameEndIndexExclusive,
          frameCellWidth: metrics.frameCellWidth,
        ) +
        trailingFrameSpacerWidth;
    final scale = TimelineRulerScale(
      axis: Axis.horizontal,
      frameStartIndex: frameStartIndex,
      frameEndIndexExclusive: frameEndIndexExclusive,
      playbackFrameCount: playbackFrameCount,
      leadingFrameSpacer: leadingFrameSpacerWidth,
      crossExtent: metrics.layerRowHeight,
      metrics: metrics,
      colorScheme: colorScheme,
      face: appFaceOf(DefaultTextStyle.of(context).style),
      numberType: TimelineFrameRulerPainter.numberType,
      secondsFontSize: 9,
      framesPerSecond: framesPerSecond,
      rulerView: rulerView,
      pages: pages,
      windowBucket: windowBucket,
      viewportMainExtent: viewportMainExtent,
      geometry: geometry,
    );
    return SizedBox(
      width: width,
      height: metrics.layerRowHeight,
      child: timelineRulerStripWithWriting(
        strip: CustomPaint(
          key: const ValueKey<String>('timeline-frame-ruler-paint'),
          painter: TimelineFrameRulerPainter(scale: scale),
        ),
        writingKey: const ValueKey<String>('timeline-ruler-playhead-writing'),
        markersKey: const ValueKey<String>('timeline-ruler-markers'),
        writing: TimelineRulerPlayheadWritingPainter(
          scale: scale,
          playhead: playhead,
          hover: hover,
          layout: TimelineFrameRulerPainter.glyphsAt,
          markers: markers,
        ),
      ),
    );
  }
}
