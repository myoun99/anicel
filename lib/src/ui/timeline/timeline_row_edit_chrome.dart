import 'dart:async';
import 'dart:ui' show ClipOp;
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;

import '../input/eager_pan_gesture_recognizer.dart';
import '../input/hit_gate.dart';
import '../widgets/axis_bar_gesture.dart'
    show
        OwningHorizontalDragGestureRecognizer,
        OwningVerticalDragGestureRecognizer;
import 'axis_turn.dart'
    show endAlong, offsetAlong, partAlong, rectAlong, startAlong;
import 'timeline_edge_auto_pan.dart' show edgeAutoPanApply;

import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_coverage.dart';
import '../../models/timeline_repeat.dart';
import '../../models/track_frame_range.dart' show frameRangesOverlap;
import '../widgets/named.dart';
import '../widgets/panel_flyout.dart';
import 'timeline_cell_style.dart'
    show timelineBlockCornerRadiusAt, timelineDrawingHeldColor;
import 'timeline_block_look.dart'
    show
        TimelineBlockFace,
        TimelineBlockFaces,
        TimelineBlockRow,
        TimelineBlockState,
        timelineBlockRowFacts;
import 'timeline_exposure_comma_drag_handle.dart';
import 'timeline_exposure_comma_drag_policy.dart';
import 'timeline_frame_geometry.dart';
import 'timeline_frame_span_layout.dart' show timelineFrameSpanRect;
import 'timeline_row_run_labels_painter.dart' show timelineRowBlocks;
import 'timeline_run_end_handles.dart';
import 'timeline_grid_shapes.dart' show timelineGridPixelsFrom;
import 'timeline_tile_raster_source.dart' show TimelineRowGrip;
import '../effective_device_pixel_ratio.dart';
import '../text/app_face.dart';
import '../text/app_strings.dart';
import '../text/laid_out_glyph.dart' show styleInked, styleSized;
import '../repaint_props.dart';
import 'memo_token.dart';
import '../theme/app_theme.dart' show AppCursors;

/// One pointer target in a dense row's edit chrome. Its [rect] is the
/// row-local hit area — the same rect the painter draws inside, so there is
/// exactly one geometry for "where is it" and "where do I click it".
sealed class TimelineRowChromeTarget {
  const TimelineRowChromeTarget({required this.id, required this.rect});

  /// Stable identity string. It is the successor of the widget keys these
  /// targets replaced (`run-add-end-<layerId>-<anchor>`, …) and is what
  /// tests address instead of `find.byKey`.
  final String id;

  /// Row-local pointer rect.
  final Rect rect;
}

/// A block's comma-drag grip. Its [rect] is the triangle's own box — the
/// box IS the grip (I-43), so the mark is drawn from it and nothing else.
class TimelineRowGripTarget extends TimelineRowChromeTarget {
  const TimelineRowGripTarget({
    required super.id,
    required super.rect,
    required this.edge,
    required this.blockStartIndex,
    required this.blockOrdinal,
    required this.paperCorner,
  });

  final TimelineBlockEdge edge;
  final int blockStartIndex;
  final int blockOrdinal;

  /// The corner of the paper the grip sits in — the block's own at this
  /// zoom ([blockEdgeGripCornerRadius]).
  final double paperCorner;

  @override
  bool operator ==(Object other) =>
      other is TimelineRowGripTarget &&
      other.id == id &&
      other.rect == rect &&
      other.edge == edge &&
      other.blockStartIndex == blockStartIndex &&
      other.blockOrdinal == blockOrdinal &&
      other.paperCorner == paperCorner;

  @override
  int get hashCode => Object.hash(
    id,
    rect,
    edge,
    blockStartIndex,
    blockOrdinal,
    paperCorner,
  );
}

/// A run edge's [+] half.
class TimelineRowRunAddTarget extends TimelineRowChromeTarget {
  const TimelineRowRunAddTarget({
    required super.id,
    required super.rect,
    required this.side,
    required this.blockStartIndex,
  });

  final TimelineRunEdgeSide side;
  final int blockStartIndex;

  bool get atEnd => side == TimelineRunEdgeSide.end;

  @override
  bool operator ==(Object other) =>
      other is TimelineRowRunAddTarget &&
      other.id == id &&
      other.rect == rect &&
      other.side == side &&
      other.blockStartIndex == blockStartIndex;

  @override
  int get hashCode => Object.hash(id, rect, side, blockStartIndex);
}

/// A run edge's N/H/R property tag half.
class TimelineRowRunTagTarget extends TimelineRowChromeTarget {
  const TimelineRowRunTagTarget({
    required super.id,
    required super.rect,
    required this.side,
    required this.blockStartIndex,
    required this.mode,
    required this.hasPattern,
    required this.letter,
  });

  final TimelineRunEdgeSide side;
  final int blockStartIndex;
  final TimelineRunEdgeMode? mode;
  final bool hasPattern;
  final String letter;

  @override
  bool operator ==(Object other) =>
      other is TimelineRowRunTagTarget &&
      other.id == id &&
      other.rect == rect &&
      other.side == side &&
      other.blockStartIndex == blockStartIndex &&
      other.mode == mode &&
      other.hasPattern == hasPattern;

  @override
  int get hashCode =>
      Object.hash(id, rect, side, blockStartIndex, mode, hasPattern);
}

/// Everything a dense row draws and hit-tests for edit chrome.
class TimelineRowEditChromeModel {
  const TimelineRowEditChromeModel({
    required this.targets,
    required this.patternSpans,
  });

  /// Hit order: EARLIEST wins. Grips lead so the block edges keep their
  /// comma-drag priority over a neighbouring run cluster, exactly as the
  /// Stack order used to give them (grips were mounted last, on top).
  final List<TimelineRowChromeTarget> targets;

  /// Row-local rects of the selection-scoped repeat outlines; drawn under
  /// everything and never a pointer target.
  final List<Rect> patternSpans;

  bool get isEmpty => targets.isEmpty && patternSpans.isEmpty;
}

/// One block a row hangs comma grips on, as the chrome model sees it.
///
/// A SPAN plus which of its two edges are editable — not a `Layer`'s
/// exposure, because a dense row is not only a layer's: the storyboard's
/// cut row hangs the same grips on cuts. Whose blocks these are, and which
/// edges a rule suppresses (ghosts, spill-in starts), is the caller's to
/// decide before it gets here.
typedef TimelineChromeGripBlock = ({
  int ordinal,
  int startIndex,
  int endIndexExclusive,
  bool startGrip,
  bool endGrip,
});

/// A stretch of a row whose ground is not the row's `gripGround` — one of
/// the storyboard cut row's label bands, or a panel's picture on its plate.
typedef TimelineChromeGround = ({Rect rect, Color color});

/// What a row's grips stand on where that is more than one colour: on the
/// storyboard's cut row a triangle crosses a label band into a picture or
/// the plate.
abstract interface class TimelineChromeGrounds {
  /// The grounds under [box] (chrome-local) other than the row's
  /// `gripGround` — disjoint, so a pixel has one.
  List<TimelineChromeGround> under(Rect box);
}

/// A row's grounds as its chrome is handed them: [read] once a paint
/// against the live geometry, and laid down by [laidBy] — so the grips are
/// drawn again exactly where that painter draws again.
///
/// 🚨BY THE PAINTER THAT LAYS THEM DOWN, never by the reader (card
/// a-twirl-repaints-the-film-views-cut-band, 11-22). ↩️The chrome was
/// handed a bare reader and told two of them apart by identity — 「a fresh
/// reader is a fresh picture of the grounds (a label set, a thumbnail
/// arrived), and the rebuild that made it is the only one that knows」.
/// The storyboard's cut row is built again for every edit inside a cut —
/// its presses and its pictures are asked with the cut as it is — so a
/// lane twirled on the camera row painted every grip of the row again, and
/// the row's image was taken again (🔬the whole workspace, three cuts:
/// four twirls, the V row four times — after its blocks had stopped).
@immutable
final class TimelineChromeGroundsOf {
  const TimelineChromeGroundsOf({required this.read, required this.laidBy});

  final TimelineChromeGrounds Function() read;

  /// The painter whose paint the grounds are. Two readers answer the same
  /// while it would not repaint ([RepaintOnProps.props], asked of both as
  /// they are compared — what it reads live is read once for the two), and
  /// what it is told to draw again with no build — a picture that landed, a
  /// plate hovered — the chrome is told too: a painter is the [Listenable]
  /// of its own `repaint`.
  final RepaintOnProps laidBy;

  @override
  bool operator ==(Object other) =>
      other is TimelineChromeGroundsOf && other.laidBy.props == laidBy.props;

  @override
  int get hashCode => (TimelineChromeGroundsOf).hashCode;
}

/// [layer]'s blocks as grip material — whatever the row
/// ([timelineRowBlocks]): a transition row's are its spans. Ghost repeat
/// instances are DERIVED, so they carry no timing grips (UI-R8) and are
/// not counted; a spill-in display block's start lives in an earlier cut,
/// so it carries no start grip (UI-R7 #6, TrackSeWindow).
///
/// ↩️A gapless row (the storyboard's) used to carry NO start grips at all,
/// on the reading that every boundary belonged to the trailing edge on its
/// left. I-21 retired that: a lead edge trades frames with the block in
/// front of it, so those boundaries are real front edges again. Only the
/// FIRST real block's is still suppressed ([suppressFirstStartGrip]) — that
/// one is the cut's own start and lives on the storyboard's rows: the cut
/// block's on its V row, and its first panel's on the conte row (I-73).
///
/// ⚠️The first REAL block, not a block at frame 0: a cut an O.L arrives
/// into starts its conte after the のりしろ it owes (F-227), and the frames
/// in front are its first panel held back to the O.L's start — derived, so
/// there is no edge there to grip at all.
List<TimelineChromeGripBlock> timelineLayerGripBlocks(
  Layer layer, {
  bool suppressFirstStartGrip = false,
}) => [
  for (final (ordinal, (start, length)) in timelineRowBlocks(layer).indexed)
    (
      ordinal: ordinal,
      startIndex: start,
      endIndexExclusive: start + length,
      startGrip: !(suppressFirstStartGrip && ordinal == 0),
      endGrip: true,
    ),
];

/// The id of the [edge] grip of the block at [ordinal] of the row [scope]
/// names.
String timelineRowGripId(TimelineBlockEdge edge, String scope, int ordinal) =>
    'block-edge-grip-${edge.name}-$scope-$ordinal';

/// Holds a row's chrome inputs and resolves its edit chrome for whatever
/// geometry is live and the frames it draws, remembering the last one: the
/// comma grips of every visible block plus (layer rows only) each glued
/// run's [+]/property cluster.
///
/// R28 #4 tier 2: these used to be a `Positioned` + `MouseRegion` +
/// `GestureDetector` + `Align` + `Padding` + `Container` PER GRIP and a
/// two-glyph `Column` of `Text` per run edge. A zoom step changes
/// `frameCellWidth`, which invalidates every visible row's memo, and the
/// rows then re-laid-out rows x (blocks + runs) of those boxes — measured
/// as the dominant half of a 736ms zoom step at 24 layers. One model, one
/// painter and one row-level gesture layer replace them.
///
/// 🚨OF THE FRAMES [drawn] ALONE — the window the row draws
/// ([TimelineFrameGeometry.rowDrawnFrames]), or a tile's span — as the
/// row's paint already was (I-22 ③). ↩️It resolved every block of the axis
/// and the paint kept those its window reached: the storyboard's rows span
/// the whole film, and each window crossing of a playback made every grip
/// of it again — 🔬31,500 grips over three rows a crossing on a 1,500-cut
/// file, about 2 MB/s of objects that outlived the young collections and
/// were old garbage, the GC's work for the whole heap (card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file, h36,
/// Surface, 12-03).
///
/// 🚨WHAT IS WALKED OFF THE LAYER IS WALKED ONCE ([_runChrome]) (R28 #4 tier
/// 3 measurement): the glued runs are the expensive part and do NOT depend
/// on the zoom; the rects are arithmetic. One instance per row survives zoom
/// steps, so a step re-derives rects and nothing else. ↩️The runs were read
/// off the blocks again at every ask, this doc notwithstanding — and since
/// the grips are baked with the row's paper every tile asks, every frame:
/// 🔬a wheel over 24 rows of 480 frames built each frame in 20–79 ms, 302 of
/// 526 samples in that walk (card eight-px-scroll-sits-on-the-line, the main
/// PC, profile, 12-27).
class TimelineRowChromeResolver {
  TimelineRowChromeResolver({
    required this.gripBlocks,
    required this.gripIdScope,
    required this.layer,
    required this.baseLayer,
    required this.crossAxisExtent,
    required this.axis,
    required this.includeRunEdges,
    this.gripBand,
  });

  final List<TimelineChromeGripBlock> gripBlocks;
  final String gripIdScope;

  /// The row's layer — needed only for the run-edge half. Null on rows
  /// that have blocks but no runs (the storyboard's cut and conte rows).
  final Layer? layer;
  final Layer? baseLayer;
  final double crossAxisExtent;
  final Axis axis;
  final bool includeRunEdges;

  /// How deep the label bands are on a row whose blocks carry pictures
  /// between two of them — the storyboard's cut row, whose blocks are the
  /// cuts' plates. The triangles stand in those bands alone (I-52 —
  /// [timelineBlockEdgeGripPlacement]). Null on every row whose grips take
  /// half the paper.
  ///
  /// ↩️It was a record, the plate's PAPER: its bands, and the corner the
  /// plate wears at its two ends — a constant 8px until the plate took the
  /// block law (F-219, 유저 2026-09-28), since when a grip's own corner
  /// ([blockEdgeGripCornerRadius]) has been that corner at every zoom, and
  /// the one handed in a second spelling of it. ↩️And before I-73 it named
  /// the frames where a plate starts and ends, while the cut row's blocks
  /// were the PANELS and a grip between two of them stood on the plate's
  /// straight edge.
  final double? gripBand;

  /// The edges of the row's glued runs, whole and in frames.
  late final TimelineRunEdgeChrome _runChrome = switch (layer) {
    final layer? when includeRunEdges => timelineRunEdgeChrome(
      layer: layer,
      baseLayer: baseLayer,
    ),
    _ => TimelineRunEdgeChrome.none,
  };

  TimelineFrameGeometry? _lastGeometry;
  ({int startIndex, int endIndexExclusive})? _lastDrawn;
  TimelineRowEditChromeModel? _lastModel;

  /// Whether [other] would resolve the same models — what the painter of
  /// the row's paper asks before it draws the grips again
  /// ([TimelineRowPaperGrips]).
  ///
  /// 🚨THE LAYERS BY THE CELLS THEY SHOW ([ByItsCells]), as the row's tiles
  /// and the painter over them ask (card
  /// a-rows-own-twirl-retakes-its-band-on-the-timeline, 11-22): the runs
  /// and their edges are read off the blocks, and no fold of the row's.
  /// ↩️By identity: an S row's own lanes twirled made its layer anew, and
  /// its paper — grips and all — was painted again over tiles that stayed.
  bool matches(TimelineRowChromeResolver other) =>
      ByItsCells(other.layer) == ByItsCells(layer) &&
      ByItsCells(other.baseLayer) == ByItsCells(baseLayer) &&
      listEquals(other.gripBlocks, gripBlocks) &&
      other.gripIdScope == gripIdScope &&
      other.crossAxisExtent == crossAxisExtent &&
      other.axis == axis &&
      other.includeRunEdges == includeRunEdges &&
      other.gripBand == gripBand;

  /// The model of the frames the row draws off [windowBucket] under
  /// [geometry] ([TimelineFrameGeometry.rowDrawnFrames]) — kept, and handed
  /// again while both stand: what the row's chrome paints, hit-tests and
  /// tells a screen reader.
  TimelineRowEditChromeModel resolve(
    TimelineFrameGeometry geometry, {
    required ValueListenable<int>? windowBucket,
  }) {
    final drawn = geometry.rowDrawnFrames(windowBucket);
    final cached = _lastModel;
    if (cached != null && _lastGeometry == geometry && _lastDrawn == drawn) {
      return cached;
    }
    final model = modelOf(geometry, drawn: drawn);
    _lastGeometry = geometry;
    _lastDrawn = drawn;
    _lastModel = model;
    return model;
  }

  /// The model of [drawn]'s frames under [geometry], not kept.
  TimelineRowEditChromeModel modelOf(
    TimelineFrameGeometry geometry, {
    required ({int startIndex, int endIndexExclusive}) drawn,
  }) => TimelineRowEditChromeModel(
    targets: [
      ...gripsOf(geometry, drawn: drawn),
      for (final cluster in _runChrome.clusters)
        if (timelineRunReaches(cluster.run, drawn))
          ..._runTargets(cluster, geometry),
    ],
    patternSpans: [
      for (final pattern in _runChrome.patterns)
        if (timelineRunReaches(pattern.run, drawn))
          rectAlong(
            axis,
            along: (
              from: geometry.edgeAt(pattern.frames.startIndex),
              to: geometry.edgeAt(pattern.frames.endIndexExclusive),
            ),
            across: (from: 0, to: crossAxisExtent),
          ),
    ],
  );

  /// The comma grips of the blocks [drawn] reaches under [geometry], and
  /// nothing of the row's runs — what a tile asks as it is laid ahead of its
  /// window or checked ([TimelineRowPaperGrips.gripsIn]).
  List<TimelineRowGripTarget> gripsOf(
    TimelineFrameGeometry geometry, {
    required ({int startIndex, int endIndexExclusive}) drawn,
  }) => [
    for (final block in gripBlocks)
      if (frameRangesOverlap(
        block.startIndex,
        block.endIndexExclusive,
        drawn.startIndex,
        drawn.endIndexExclusive,
      )) ...[
        if (block.startGrip) _gripOf(block, TimelineBlockEdge.start, geometry),
        if (block.endGrip) _gripOf(block, TimelineBlockEdge.end, geometry),
      ],
  ];

  TimelineRowGripTarget _gripOf(
    TimelineChromeGripBlock block,
    TimelineBlockEdge edge,
    TimelineFrameGeometry geometry,
  ) {
    // Placed as a span laid out as a widget is, and resolved the same way.
    final rect = timelineFrameSpanRect(
      timelineBlockEdgeGripPlacement(
        edge: edge,
        block: (
          startIndex: block.startIndex,
          endIndexExclusive: block.endIndexExclusive,
        ),
        crossAxisExtent: crossAxisExtent,
        band: gripBand,
      ),
      geometry,
      crossAxisExtent: crossAxisExtent,
      axis: axis,
    );
    return TimelineRowGripTarget(
      id: timelineRowGripId(edge, gripIdScope, block.ordinal),
      rect: rect,
      edge: edge,
      blockStartIndex: block.startIndex,
      blockOrdinal: block.ordinal,
      paperCorner: blockEdgeGripCornerRadius(
        rect,
        axis: axis,
        frameCellExtent: geometry.frameCellExtent,
      ),
    );
  }

  /// The two halves of [cluster]'s box under [geometry]: its [+] and its
  /// property tag.
  List<TimelineRowChromeTarget> _runTargets(
    TimelineRunEdgeCluster cluster,
    TimelineFrameGeometry geometry,
  ) {
    final (addRect, tagRect) = timelineRunClusterHalves(
      timelineRunClusterRect(
        cluster: cluster,
        geometry: geometry,
        crossAxisExtent: crossAxisExtent,
        axis: axis,
      ),
      axis,
    );
    final row = layer!.id;
    final side = cluster.side.name;
    return [
      TimelineRowRunAddTarget(
        id: 'run-add-$side-$row-${cluster.runKey}',
        rect: addRect,
        side: cluster.side,
        blockStartIndex: cluster.blockStartIndex,
      ),
      TimelineRowRunTagTarget(
        id: 'run-edge-tag-$row-${cluster.runKey}-$side',
        rect: tagRect,
        side: cluster.side,
        blockStartIndex: cluster.blockStartIndex,
        mode: cluster.mode,
        hasPattern: cluster.hasPattern,
        letter: cluster.modeLetter,
      ),
    ];
  }
}

/// Which of a row's grips the pointer rests on, and which it presses or
/// drags — the inks they take ([BlockEdgeGripInk]).
typedef TimelineRowGripState = ({String? hovered, String? dragging});

/// The ink [target] takes in [state], and the face of the block it stands
/// on as its row draws that block ([gripFaces]) — however the grip is
/// drawn: by the row's chrome, or by the painter of its paper
/// ([TimelineRowPaperGrips]).
({BlockEdgeGripInk ink, TimelineBlockFace on}) timelineRowGripLook(
  TimelineRowGripTarget target, {
  required TimelineRowGripState state,
  required Color gripGround,
  required TimelineBlockFaces? gripFaces,
}) => (
  ink: target.id == state.dragging
      ? BlockEdgeGripInk.dragging
      : target.id == state.hovered
      ? BlockEdgeGripInk.hovered
      : BlockEdgeGripInk.rest,
  on:
      gripFaces?.at(target.blockStartIndex, paper: gripGround) ??
      (state: TimelineBlockState.shown, paper: gripGround, ground: null),
);

/// What each block of [row] is, where there is a row — what its grips are
/// drawn on ([timelineRowGripLook]), kept for as long as their drawer is.
TimelineBlockFaces? _gripFacesOf(TimelineBlockRow? row) =>
    row == null ? null : TimelineBlockFaces(row);

/// A row's grips as the painter of its PAPER draws them
/// ([TimelineTileRasterSource.gripsIn]): where [resolver] stands them, in
/// the inks [state] says — told it by the row's chrome, which takes their
/// pointer and draws none of them ([TimelineRowEditChromeLayer.paperGrips]).
@immutable
class TimelineRowPaperGrips {
  TimelineRowPaperGrips({
    required this.resolver,
    required this.state,
    required this.gripGround,
    this.gripRow,
  });

  /// The chrome's own resolver: the grips stand where its targets do.
  final TimelineRowChromeResolver resolver;

  final ValueListenable<TimelineRowGripState> state;

  /// As [TimelineRowEditChromeLayer.gripGround].
  final Color gripGround;

  /// As [TimelineRowEditChromeLayer.gripRow].
  final TimelineBlockRow? gripRow;

  /// What [gripRow]'s blocks are, for as long as the painter of the paper
  /// holds these grips — a zoom step asks them again.
  late final TimelineBlockFaces? _faces = _gripFacesOf(gripRow);

  /// The grips of [span]'s blocks on [frames] whose boxes reach [along] on
  /// [axis], each in the ink [state] gives it now.
  List<TimelineRowGrip> gripsIn(
    TimelineFrameGeometry frames, {
    required Axis axis,
    required ({int startIndex, int endIndexExclusive}) span,
    required ({double from, double to}) along,
  }) {
    final now = state.value;
    return [
      for (final target in resolver.gripsOf(frames, drawn: span))
        if (endAlong(axis, target.rect) > along.from &&
            startAlong(axis, target.rect) < along.to)
          _gripOf(target, now, cellExtent: frames.frameCellExtent),
    ];
  }

  TimelineRowGrip _gripOf(
    TimelineRowGripTarget target,
    TimelineRowGripState now, {
    required double cellExtent,
  }) {
    final (:ink, :on) = timelineRowGripLook(
      target,
      state: now,
      gripGround: gripGround,
      gripFaces: _faces,
    );
    return (
      box: target.rect,
      edge: target.edge,
      paperCorner: target.paperCorner,
      color: timelineBlockGripColor(ink, on),
      cellExtent: cellExtent,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TimelineRowPaperGrips &&
      other.resolver.matches(resolver) &&
      identical(other.state, state) &&
      other.gripGround == gripGround &&
      // What of the row its blocks' look reads, as the chrome's own
      // painter compares it — the row's record compared its layer whole,
      // folds and all.
      timelineBlockRowFacts(other.gripRow) == timelineBlockRowFacts(gripRow);

  @override
  int get hashCode =>
      Object.hash(state, gripGround, timelineBlockRowFacts(gripRow));
}

/// Holds a row's [TimelineRowGripState] for as long as the row stands: its
/// chrome tells it ([TimelineRowEditChromeLayer.paperGrips]) and the
/// painter of its paper draws by it ([TimelineRowPaperGrips.state]) — two
/// pieces of one row's stack, neither the other's.
///
/// ↩️F-667 held the block a row's pointer hovers beside it, for the block
/// pictures' grey plate; I-211-Q1 took the grey away, and a hovered block
/// wears the standing wash from the grid's one hover instead.
class TimelineRowGripStateHolder extends StatefulWidget {
  const TimelineRowGripStateHolder({super.key, required this.builder});

  final Widget Function(ValueNotifier<TimelineRowGripState> state) builder;

  @override
  State<TimelineRowGripStateHolder> createState() =>
      _TimelineRowGripStateHolderState();
}

class _TimelineRowGripStateHolderState
    extends State<TimelineRowGripStateHolder> {
  final _state = ValueNotifier<TimelineRowGripState>((
    hovered: null,
    dragging: null,
  ));

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_state);
}

/// Draws a dense row's whole edit chrome in one pass.
class TimelineRowEditChromePainter extends CustomPainter with RepaintOnProps {
  TimelineRowEditChromePainter({
    required this.resolver,
    required this.geometry,
    required this.colorScheme,
    required this.face,
    required this.hoveredId,
    required this.operatingId,
    required this.draggingGripId,
    required this.devicePixelRatio,
    this.gripGround = timelineDrawingHeldColor,
    this.gripGrounds,
    this.gripRow,
    this.windowBucket,
    this.gripsOnPaper = false,
  }) : super(
         repaint: Listenable.merge([
           timelineFrameDrawing(geometry),
           ?windowBucket,
           // Its OWN row's answers: a block that turns empty turns its
           // grips grey (I-129), as its number.
           ?_rowContentRepaint(gripRow),
           // The grounds it stands on, drawn again with no build.
           ?gripGrounds?.laidBy,
         ]),
       );

  static Listenable? _rowContentRepaint(TimelineBlockRow? row) {
    if (row == null) {
      return null;
    }
    return row.content?.revision.forRow(row.layer.id);
  }

  final TimelineRowChromeResolver resolver;

  /// The LIVE frame-axis geometry (R28 #4): a zoom step repaints, never
  /// rebuilds, the row that built this painter.
  final TimelineFrameGeometryHandle geometry;

  /// The row's scroll window, as its cells take it (UI-R15): a paint draws
  /// what the window can show and repaints once per span crossing.
  ///
  /// 🚨I-22 ③: the storyboard's cut row spans the whole film, so its chrome
  /// drew every grip of it — ~900 at ten minutes — whenever it painted, and
  /// at 24px a frame the view shows about twenty of them. Null keeps the
  /// whole row, for a host that shows all of it.
  final ValueListenable<int>? windowBucket;

  /// How far the view reaches along the frames — the live geometry's, so a
  /// widened view repaints the chrome ([TimelineFrameGeometry.viewExtentPx]).
  double get viewportMainExtent => geometry.value.viewExtentPx;

  TimelineRowEditChromeModel get model =>
      resolver.resolve(geometry.value, windowBucket: windowBucket);
  double get frameCellExtent => geometry.value.frameCellExtent;

  final ColorScheme colorScheme;

  /// The app's face the run glyphs are set in (`appFaceOf`).
  final TextStyle face;

  /// The target the pointer rests on; null = nothing hovered.
  final String? hoveredId;

  /// The run target mid-operation (a live [+] drag or an open tag flyout).
  final String? operatingId;

  /// The grip currently being comma-dragged.
  final String? draggingGripId;

  /// The device pixels the grips are drawn on, and their round end's bleed
  /// of one ([paintBlockEdgeGrip]).
  final double devicePixelRatio;

  /// The color of what the grips sit ON (feedback #11, re-picked by the
  /// ground law 2026-08-17) — the row's block paper on a timeline row, the
  /// cut plate on the storyboard's cut row
  /// ([TimelineRowEditChromeLayer.gripGround]).
  final Color gripGround;

  /// Where the grips stand on more than [gripGround], read once a paint
  /// against the live geometry ([TimelineRowEditChromeLayer.gripGrounds]).
  final TimelineChromeGroundsOf? gripGrounds;

  /// The row whose blocks the grips stand on
  /// ([TimelineRowEditChromeLayer.gripRow]).
  final TimelineBlockRow? gripRow;

  /// What [gripRow]'s blocks are, for as long as this painter draws its
  /// grips — a zoom step repaints it and asks them again.
  late final TimelineBlockFaces? _gripFaces = _gripFacesOf(gripRow);

  /// Whether the painter of the row's paper draws its grips
  /// ([TimelineRowEditChromeLayer.paperGrips]) — this one then draws none.
  final bool gripsOnPaper;

  /// Every target of the frames this row draws ([windowBucket]), in hit
  /// order — THE probe surface,
  /// the successor of `find.byKey` on the widgets these replaced.
  List<TimelineRowChromeTarget> get targets => model.targets;

  /// The targets a paint draws: those its window can show ([windowBucket]).
  Iterable<TimelineRowChromeTarget> get targetsInWindow {
    final window = _windowShows();
    return model.targets.where((target) => window(target.rect));
  }

  /// Whether a rect reaches the row-local stretch of the frame axis the
  /// window can show.
  bool Function(Rect rect) _windowShows() {
    final frames = geometry.value;
    final window = frames.rowDrawnFrames(windowBucket);
    final from = frames.edgeAt(window.startIndex);
    final to = frames.edgeAt(window.endIndexExclusive);
    return resolver.axis == Axis.horizontal
        ? (rect) => rect.right > from && rect.left < to
        : (rect) => rect.bottom > from && rect.top < to;
  }

  /// The first target whose rect contains [position]; null = the row's
  /// cells own that pixel.
  TimelineRowChromeTarget? targetAt(Offset position) {
    for (final target in model.targets) {
      if (target.rect.contains(position)) {
        return target;
      }
    }
    return null;
  }

  /// A painter that does not answer is treated as OPAQUE by
  /// [RenderCustomPaint.hitTestSelf] (`painter.hitTest(position) ?? true`).
  /// Left at the default, this row-wide CustomPaint swallows every pointer
  /// the row gets — seeks, double-taps, SE drops, range moves — because the
  /// Stack stops descending to the cells below it. It answers for its
  /// targets and only its targets.
  @override
  bool? hitTest(Offset position) => targetAt(position) != null;

  @override
  void paint(Canvas canvas, Size size) {
    final model = this.model;
    final shows = _windowShows();
    for (final span in model.patternSpans.where(shows)) {
      paintTimelineRunPatternSpan(
        canvas,
        span,
        corner: timelineBlockCornerRadiusAt(
          cellExtent: frameCellExtent,
          crossExtent: resolver.crossAxisExtent,
        ),
        ground: gripGround,
      );
    }
    final glyphSize = timelineRunClusterGlyphSize(frameCellExtent);
    final grounds = gripGrounds?.read();
    for (final target in model.targets.where((target) => shows(target.rect))) {
      switch (target) {
        case TimelineRowGripTarget() when !gripsOnPaper:
          _paintGrip(canvas, target, grounds);
        case TimelineRowGripTarget():
          break;
        case TimelineRowRunAddTarget():
          paintTimelineRunGlyph(
            canvas,
            text: '+',
            slot: target.rect,
            type: _glyphType(
              (glyphSize + 2) * _glyphFitIn(target.rect),
              target.id,
            ),
          );
        case TimelineRowRunTagTarget():
          paintTimelineRunGlyph(
            canvas,
            text: target.letter,
            slot: target.rect,
            type: _glyphType(glyphSize * _glyphFitIn(target.rect), target.id),
          );
      }
    }
  }

  /// A run button's glyph type at [fontSize], in the ink its button [id]
  /// wears — one style object a look ([styleSized], [styleInked]), as every
  /// word a paint sets is.
  TextStyle _glyphType(double fontSize, String id) => styleInked(
    styleSized(face, fontSize),
    timelineRunGlyphColor(
      colorScheme,
      hovered: id == hoveredId,
      operating: id == operatingId,
    ),
  );

  /// A run button's glyph keeps to its box ([timelineRunClusterGlyphFit]).
  double _glyphFitIn(Rect slot) => timelineRunClusterGlyphFit(
    slot,
    axis: resolver.axis,
    frameCellExtent: frameCellExtent,
  );

  /// One grip, in the ink the ground law picks for each ground it stands on
  /// ([timelineBlockGripColor]): its block on [gripGround] wherever
  /// [grounds] has nothing under it — as [gripRow] draws that block — and
  /// each region's own colour inside that region.
  ///
  /// 🗣️유저 2026-09-26: 「2여도 흰종이부분에 엣지는 1처럼 제대로 보이게
  /// 가능하지?」 — on the storyboard's black plate a triangle crosses a label
  /// band into a picture or the plate, and one ink vanishes on one of them.
  void _paintGrip(
    Canvas canvas,
    TimelineRowGripTarget target,
    TimelineChromeGrounds? grounds,
  ) {
    final (:ink, :on) = timelineRowGripLook(
      target,
      state: (hovered: hoveredId, dragging: draggingGripId),
      gripGround: gripGround,
      gripFaces: _gripFaces,
    );
    final pixels = timelineGridPixelsFrom(target.rect, devicePixelRatio);
    void triangle(TimelineBlockFace on) => paintBlockEdgeGrip(
      canvas,
      (
        box: target.rect,
        edge: target.edge,
        paperCorner: target.paperCorner,
        color: timelineBlockGripColor(ink, on),
        cellExtent: frameCellExtent,
      ),
      axis: resolver.axis,
      pixels: pixels,
    );
    final under = grounds?.under(target.rect) ?? const [];
    if (under.isEmpty) {
      triangle(on);
      return;
    }
    canvas.save();
    for (final region in under) {
      canvas.clipRect(region.rect, clipOp: ClipOp.difference);
    }
    triangle(on);
    canvas.restore();
    for (final region in under) {
      canvas.save();
      canvas.clipRect(region.rect);
      triangle((state: on.state, paper: region.color, ground: on.ground));
      canvas.restore();
    }
  }

  @override
  // Geometry is absent on purpose — it arrives through `repaint`.
  // Value-compared, never `identical`: a fresh-but-equal instance is
  // the common case on a rebuild (the churn that hid in the rulers).
  Object get props {
    // Resolved ONCE per side: `model` runs the resolver against the live
    // geometry, and the old chain asked for it twice per painter.
    final resolved = model;
    return (
      ByList(resolved.targets),
      ByList(resolved.patternSpans),
      colorScheme,
      face,
      hoveredId,
      operatingId,
      draggingGripId,
      gripGround,
      // By the painter that lays them down ([TimelineChromeGroundsOf]) — a
      // picture that landed arrives through `repaint`.
      gripGrounds,
      timelineBlockRowFacts(gripRow),
      devicePixelRatio,
      ByIdentity(windowBucket),
      gripsOnPaper,
    );
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        // The glyphs these replaced were `Text` widgets, each carrying its own
        // semantics node; dropping them would take the row away from screen
        // readers (tier 1's lesson, applied before it can bite).
        for (final target in model.targets)
          if (target is TimelineRowRunAddTarget)
            CustomPainterSemantics(
              rect: target.rect,
              properties: const SemanticsProperties(
                label: '+',
                textDirection: TextDirection.ltr,
              ),
            )
          else if (target is TimelineRowRunTagTarget)
            CustomPainterSemantics(
              rect: target.rect,
              properties: SemanticsProperties(
                label: target.letter,
                textDirection: TextDirection.ltr,
              ),
            ),
      ];
}

/// A dense row's edit chrome: ONE painter for every grip and run glyph,
/// and ONE gesture layer that routes by hit target.
///
/// The layer fills the row but only ACCEPTS pointers that land on a target
/// ([HitGate]); everything else falls straight through to the range
/// gesture layer and the cells below, which is what the small per-affordance
/// boxes used to do implicitly.
/// The chrome layer's own grip hooks — identity-free on purpose.
///
/// A grip drag is the same gesture whether the block is a layer's exposure
/// or a track's cut; only what it re-times differs. The mount closes over
/// WHOSE row it is (its `LayerId`, its `CutId` by ordinal) and hands the
/// session the right verb, exactly the way the range gesture's row address
/// works.
class TimelineRowGripCallbacks {
  const TimelineRowGripCallbacks({
    required this.onBegin,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
  });

  /// The grips of [layerId]'s row, on the [drag] its host hands every row.
  TimelineRowGripCallbacks.ofRow(
    LayerId layerId,
    TimelineCommaDragCallbacks drag,
  ) : onBegin = ((blockStartIndex, _, edge) =>
          drag.onBegin(layerId, blockStartIndex, edge)),
      onUpdate = drag.onUpdate,
      onEnd = drag.onEnd,
      onCancel = drag.onCancel;

  /// Returns whether the drag may start (e.g. the block still exists).
  final bool Function(
    int blockStartIndex,
    int blockOrdinal,
    TimelineBlockEdge edge,
  )
  onBegin;

  /// Reports the cumulative whole-frame delta since drag start.
  final ValueChanged<int> onUpdate;
  final VoidCallback onEnd;
  final VoidCallback onCancel;
}

/// A grip being dragged: which [edge], and how many of its row's blocks
/// stood [ahead] of and [behind] its own as it was taken.
typedef _GripInHand = ({TimelineBlockEdge edge, int ahead, int behind});

class TimelineRowEditChromeLayer extends StatefulWidget {
  const TimelineRowEditChromeLayer({
    super.key,
    required this.paintName,
    required this.layerId,
    required this.resolver,
    required this.geometry,
    required this.axis,
    required this.grips,
    required this.runEdit,
    this.gripGround = timelineDrawingHeldColor,
    this.gripGrounds,
    this.gripRow,
    this.windowBucket,
    this.paperGrips,
  });

  /// Where the painter of the row's PAPER draws its grips
  /// ([TimelineRowPaperGrips]): this layer takes their pointer, tells it
  /// what the pointer rests on and presses, and draws none of them. Null
  /// where it draws them itself — the storyboard's cut row, whose plate
  /// Flutter paints.
  final ValueNotifier<TimelineRowGripState>? paperGrips;

  /// What a finder calls the [CustomPaint] itself ([Named]): tests read the
  /// painter (and its render box, for target geometry) off it.
  final String paintName;

  /// The row's scroll window, as its cells take it — what the painter draws
  /// ([TimelineRowEditChromePainter.windowBucket]).
  final ValueListenable<int>? windowBucket;

  /// The row's layer — the RUN-edge half's identity. Null on rows whose
  /// blocks are not a layer's (the storyboard's cut row), which is also
  /// why the grip hooks below carry none: whoever mounts this layer knows
  /// whose row it is and closes over it.
  final LayerId? layerId;

  /// Resolves the targets for whatever geometry is live; rebuilt by the row
  /// only when the LAYER changes, never for a zoom step.
  final TimelineRowChromeResolver resolver;

  /// The LIVE frame-axis geometry (R28 #4).
  final TimelineFrameGeometryHandle geometry;

  final Axis axis;

  /// Comma-drag hooks; null when the row has no grip targets.
  final TimelineRowGripCallbacks? grips;

  /// Run-edge hooks; null when the row has no run targets.
  final TimelineRunEditCallbacks? runEdit;

  /// The color under the grips (feedback #11, re-picked by the ground law
  /// 2026-08-17). The default is the timeline's plain paper; a row whose
  /// blocks wear a color label passes that paper, and the storyboard's cut
  /// row passes its cut plate — the ground wherever [gripGrounds] names
  /// nothing. ↩️It passed the panel-picture ground (B1) while the bands
  /// folded and the pictures filled the block.
  final Color gripGround;

  /// Where the grips stand on more than [gripGround] — null on a row of
  /// one colour. The storyboard's cut row hands its label bands and its
  /// pictures here, over the plate its [gripGround] is.
  final TimelineChromeGroundsOf? gripGrounds;

  /// The row whose blocks the grips stand on, as its blocks are drawn —
  /// a grip on a hidden row's block is dimmed with it, one on an empty
  /// block wears its grey ([timelineBlockGripColor], I-129). Null on the
  /// storyboard's cut row: a cut block is no row's, and has no eye.
  final TimelineBlockRow? gripRow;

  @override
  State<TimelineRowEditChromeLayer> createState() =>
      _TimelineRowEditChromeLayerState();
}

class _TimelineRowEditChromeLayerState
    extends State<TimelineRowEditChromeLayer> {
  String? _hoveredId;
  String? _menuOpenId;

  // The grip comma-drag.
  _GripInHand? _gripInHand;
  double _gripAccumulated = 0;
  int _gripLastReported = 0;

  // The run [+] add drag.
  TimelineRowRunAddTarget? _addTarget;
  double _addAccumulated = 0;
  bool _addDragging = false;

  /// The target the last pointer-down landed on — read by the recognizers
  /// when they win the arena.
  ///
  /// R9 #12: it also drives the PRESSED ink. The accent used to wait for
  /// the drag recognizer to win, which is after the slop — so pressing a
  /// grip and holding still looked like nothing had been grabbed. A press
  /// is an answer the affordance owes immediately, and this Listener is
  /// upstream of the arena, so it can give one.
  TimelineRowChromeTarget? _pressed;

  /// The pressed target's id while the pointer is still down (null once it
  /// lifts) — the release path #12 found missing.
  String? _pressedId;

  /// 🚨★★★THE GRIP'S PRESS IS THE GRIP'S (F-163 재발, 유저 2026-09-23:
  /// 「모서리 클릭해서 위아래 드래그하면 스크롤 작동해버리는거 … 버튼은
  /// 무조건 강한클레임이라는거 감안해서 같은법 적용해줘」).
  ///
  /// The recogniser half of `OwningAxisGrip`, because this layer routes its
  /// presses by rect rather than mounting a widget per grip: it accepts on
  /// the FIRST movement. ↩️A plain one-axis drag sat here after the widget
  /// grips had been fixed — a pull ACROSS the frame axis moved 0 along it,
  /// never reached a threshold, and the timeline's scroller walked over.
  /// ⛔The claim half is not worn here and does not need to be: it answers
  /// pans that ASK, and the only ones that could hear this press are this
  /// layer's own, which the router gives one target per press.
  late final DragGestureRecognizer _gripDrag = widget.axis == Axis.horizontal
      ? OwningHorizontalDragGestureRecognizer(debugOwner: this)
      : OwningVerticalDragGestureRecognizer(debugOwner: this);
  late final TapGestureRecognizer _addTap = TapGestureRecognizer(
    debugOwner: this,
  );
  late final EagerPanGestureRecognizer _addPan = EagerPanGestureRecognizer(
    debugOwner: this,
  );
  late final EagerPanGestureRecognizer _tagPan = EagerPanGestureRecognizer(
    debugOwner: this,
  );

  bool get _horizontal => widget.axis == Axis.horizontal;

  /// 🚨F-15 (유저 2026-08-24): 「프레임 엣지나 +버튼으로 드래그하면서 잡아끌때,
  /// 룰러랑 동일로직으로 보이는영역 넘어가면 스크롤하는거? 따라가는거 적용」.
  ///
  /// The shared apply (D42) the ruler scrub, the row drag and the range
  /// gesture already go through — reaching past the edge scrolls, holding
  /// still at it holds still.
  ///
  /// ⚠️The returned delta MUST be folded into the drag's own travel: content
  /// moving under a stationary pointer is the same thing as the pointer
  /// moving over stationary content, so a travel that ignores it freezes the
  /// moment the view begins to scroll. That is the helper's own warning, and
  /// it is why this returns a number instead of just doing the scroll.
  double _autoPanEdge(DragUpdateDetails details) => edgeAutoPanApply(
    context: context,
    update: details,
    axis: widget.axis,
  );

  @override
  void initState() {
    super.initState();
    // Drag from the DOWN position (R10) — the same rule the [+] pan below
    // has always had. The slop a recognizer spends winning the arena is
    // real travel of the hand; discarding it left the edge ~18px behind
    // the pointer for the WHOLE gesture, which is what the user meant by
    // "어긋난 채로 유지". The grip mounts and the lane key marker were the
    // delta-accumulating frame-axis drags still on Flutter's default; the
    // ruler and rail scrubs read the pointer's absolute position and never
    // cared.
    _gripDrag.dragStartBehavior = DragStartBehavior.down;
    _gripDrag.onStart = (_) => _startGripDrag();
    _gripDrag.onUpdate = (details) => _updateGripDrag(
      partAlong(widget.axis, details.delta) +
          _autoPanEdge(details),
    );
    _gripDrag.onEnd = (_) => _endGripDrag();
    _gripDrag.onCancel = _cancelGripDrag;
    _addTap.onTap = _tapAdd;
    // Drag from the DOWN position: the [+] count must not lose the first
    // cell to the slop.
    _addPan.dragStartBehavior = DragStartBehavior.down;
    // …and start at the first cel it would add, when that comes before the
    // slop (F-238 — on narrow cells a pen's first count was already two).
    _addPan.firstStepAt = (down, now) {
      final target = _pressed;
      final travel = now - down;
      return target is TimelineRowRunAddTarget &&
          _addCountFor(target, partAlong(widget.axis, travel)) != 0;
    };
    _addPan.onStart = (_) => _startAdd();
    _addPan.onUpdate = (details) {
      final panned = _autoPanEdge(details);
      _updateAdd(
        details.delta + offsetAlong(widget.axis, along: panned, across: 0),
      );
    };
    _addPan.onEnd = (_) => _endAdd();
    _addPan.onCancel = _cancelAdd;
    // PEN-12 #3: a drag that starts on the tag must die HERE, not scroll the
    // timeline (every device: a finger press on the tag is the tag's).
    _tagPan.onStart = (_) {};
    _tagPan.onUpdate = (_) {};
    _tagPan.onEnd = (_) {};
    _tagPan.onCancel = () {};
  }

  @override
  void dispose() {
    // What it told the paper goes with it: a grip it last saw hovered is
    // not left wearing that ink. Its holder outlives it — a subtree is
    // let go of from its leaves.
    widget.paperGrips?.value = (hovered: null, dragging: null);
    // A row can unmount mid-drag (its layer scrolls out of the list); the
    // session keeps the preview and the pointer-up never reaches the drag, so
    // land the operation rather than leaking an open session.
    if (_gripInHand != null) {
      widget.grips?.onEnd();
    }
    // …though the listener that heard the pointer down hears it up: there is
    // no ink left for it to let go of.
    _pressedId = null;
    if (_addDragging) {
      final callbacks = widget.runEdit;
      if (callbacks != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => callbacks.onAddEnd(),
        );
      }
    }
    _gripDrag.dispose();
    _addTap.dispose();
    _addPan.dispose();
    _tagPan.dispose();
    super.dispose();
  }

  // ---- grip comma drag ----------------------------------------------

  void _startGripDrag() {
    final target = _pressed;
    final callbacks = widget.grips;
    if (target is! TimelineRowGripTarget || callbacks == null) {
      return;
    }
    if (!callbacks.onBegin(
      target.blockStartIndex,
      target.blockOrdinal,
      target.edge,
    )) {
      return;
    }
    final blocks = widget.resolver.gripBlocks;
    final at = blocks.indexWhere(
      (block) => block.ordinal == target.blockOrdinal,
    );
    setState(() {
      _gripInHand = (
        edge: target.edge,
        ahead: at,
        behind: blocks.length - 1 - at,
      );
      _gripAccumulated = 0;
      _gripLastReported = 0;
    });
  }

  /// The id the grip in hand goes by NOW — null where the drag has taken its
  /// block and every one behind it.
  ///
  /// 🚨A block is named by its place on the row, and a front edge takes the
  /// blocks it is pulled over (I-179, I-237): forward, those ahead of its
  /// own, so its block is counted from the row's end; back, those behind, so
  /// from its start. A back edge takes none, either way. ↩️It went by the
  /// name it was pressed under, and the next block's grip wore the accent
  /// from the first block taken on.
  String? get _gripInHandId {
    final inHand = _gripInHand;
    if (inHand == null) {
      return null;
    }
    final (:edge, :ahead, :behind) = inHand;
    final blocks = widget.resolver.gripBlocks;
    final at = _gripLastReported < 0 ? blocks.length - 1 - behind : ahead;
    return at < 0 || at >= blocks.length
        ? null
        : timelineRowGripId(
            edge,
            widget.resolver.gripIdScope,
            blocks[at].ordinal,
          );
  }

  void _updateGripDrag(double delta) {
    if (_gripInHand == null) {
      return;
    }
    _gripAccumulated += delta;
    final frames = commaDragFrameDelta(
      accumulatedDelta: _gripAccumulated,
      frameCellExtent: widget.geometry.value.frameCellExtent,
    );
    if (frames == _gripLastReported) {
      return;
    }
    _gripLastReported = frames;
    widget.grips?.onUpdate(frames);
  }

  void _endGripDrag() {
    if (_gripInHand == null) {
      return;
    }
    // The pointer rests on the grip it lets go of, by the name that goes by
    // now.
    final hovered = _hoveredId == null ? null : _gripInHandId;
    setState(() {
      _gripInHand = null;
      _hoveredId = hovered;
    });
    widget.grips?.onEnd();
  }

  void _cancelGripDrag() {
    if (_gripInHand == null) {
      return;
    }
    setState(() => _gripInHand = null);
    widget.grips?.onCancel();
  }

  // ---- run [+] add ---------------------------------------------------

  /// Opens the add handshake for the [+] under the press: the pressed
  /// target, the run-edit callbacks and the row's layer must all be there,
  /// and the host must accept `onAddBegin`. Null when any of that refuses —
  /// the tap and the drag both start here and part only afterwards.
  ({TimelineRowRunAddTarget target, TimelineRunEditCallbacks callbacks})?
  _beginAddAtPressed() {
    final target = _pressed;
    final callbacks = widget.runEdit;
    final layerId = widget.layerId;
    if (target is! TimelineRowRunAddTarget ||
        callbacks == null ||
        layerId == null) {
      return null;
    }
    if (!callbacks.onAddBegin(
      layerId,
      target.blockStartIndex,
      atEnd: target.atEnd,
    )) {
      return null;
    }
    return (target: target, callbacks: callbacks);
  }

  void _startAdd() {
    final begun = _beginAddAtPressed();
    if (begun == null) {
      return;
    }
    setState(() {
      _addTarget = begun.target;
      _addDragging = true;
      _addAccumulated = 0;
    });
  }

  void _updateAdd(Offset delta) {
    final target = _addTarget;
    if (!_addDragging || target == null) {
      return;
    }
    _addAccumulated += partAlong(widget.axis, delta);
    widget.runEdit?.onAddUpdate(_addCountFor(target, _addAccumulated));
  }

  /// How many cels a [+] drag of [travel] along the frame axis adds: whole
  /// cells, counted only outward from the run's edge.
  int _addCountFor(TimelineRowRunAddTarget target, double travel) {
    final frames = commaDragFrameDelta(
      accumulatedDelta: travel,
      frameCellExtent: widget.geometry.value.frameCellExtent,
    );
    return target.atEnd
        ? (frames < 0 ? 0 : frames)
        : (frames > 0 ? 0 : -frames);
  }

  void _endAdd() {
    if (!_addDragging) {
      return;
    }
    setState(() {
      _addDragging = false;
      _addTarget = null;
    });
    widget.runEdit?.onAddEnd();
  }

  void _cancelAdd() {
    if (!_addDragging) {
      return;
    }
    setState(() {
      _addDragging = false;
      _addTarget = null;
    });
    widget.runEdit?.onAddCancel();
  }

  /// A plain tap adds exactly ONE cel beside the run (UI-R17 #4) — the drag
  /// flow with a fixed count of 1, committed immediately.
  void _tapAdd() {
    if (_addDragging) {
      return;
    }
    final begun = _beginAddAtPressed();
    if (begun == null) {
      return;
    }
    begun.callbacks.onAddUpdate(1);
    begun.callbacks.onAddEnd();
  }

  // ---- run property tag ----------------------------------------------

  Future<void> _openModeFlyout(TimelineRowRunTagTarget target) async {
    final callbacks = widget.runEdit;
    final layerId = widget.layerId;
    if (callbacks == null || layerId == null) {
      return;
    }
    setState(() => _menuOpenId = target.id);
    await _showEdgeModes(context, target, callbacks, layerId);
    if (mounted) {
      setState(() => _menuOpenId = null);
    }
  }

  // ---- routing --------------------------------------------------------

  /// The targets for the LIVE geometry. Read through the resolver, never
  /// captured: this layer does not rebuild on a zoom step, so a snapshot
  /// taken at build time would hit-test yesterday's rects.
  List<TimelineRowChromeTarget> get _targets =>
      widget.resolver
          .resolve(widget.geometry.value, windowBucket: widget.windowBucket)
          .targets;

  TimelineRowChromeTarget? _targetAt(Offset position) {
    for (final target in _targets) {
      if (target.rect.contains(position)) {
        return target;
      }
    }
    return null;
  }

  void _handlePointerDown(PointerDownEvent event) {
    final target = _targetAt(event.localPosition);
    _pressed = target;
    if (target is TimelineRowGripTarget && _pressedId != target.id) {
      setState(() => _pressedId = target.id);
    }
    switch (target) {
      case null:
        return;
      case TimelineRowGripTarget():
        _gripDrag.addPointer(event);
      case TimelineRowRunAddTarget():
        // Tap = add ONE cel (UI-R17 #4); a drag keeps the count-preview
        // flow. Both take every device — PEN-12 #6 gave the TAP every device
        // and left the finger's PAN to the scroll, which is the half 09-23
        // took back (「버튼은 무조건 강한클레임」, see build()).
        _addTap.addPointer(event);
        _addPan.addPointer(event);
      case TimelineRowRunTagTarget():
        _tagPan.addPointer(event);
        _tagPress = (pointer: event.pointer, id: target.id);
    }
  }

  /// The pointer that pressed a tag, and which tag.
  ({int pointer, String id})? _tagPress;

  /// Opens the pressed tag's flyout where the pointer comes up on it still —
  /// when every button off the rail acts ([PressFire.upInside], 유저
  /// 2026-08-30); one let go of elsewhere does nothing. Heard from the raw
  /// pointer: [_tagPan] holds the arena.
  ///
  /// ↩️It opened on the press (UI-R10 #2, 07-17), from before that law: a
  /// pen that set out from the tag to sweep a range got the menu.
  void _handlePointerUp(PointerUpEvent event) {
    _releasePress();
    final press = _tagPress;
    if (press == null || press.pointer != event.pointer) {
      return;
    }
    _tagPress = null;
    final target = _targetAt(event.localPosition);
    if (target is TimelineRowRunTagTarget && target.id == press.id) {
      unawaited(_openModeFlyout(target));
    }
  }

  /// The pointer lifted (or the system took it): the press ink lets go.
  /// A drag that started keeps its own accent through [_gripInHand] until
  /// the drag itself ends.
  void _releasePress() {
    if (_pressedId == null) {
      return;
    }
    setState(() => _pressedId = null);
  }

  void _handleHover(Offset position) {
    final id = _targetAt(position)?.id;
    if (id != _hoveredId) {
      setState(() => _hoveredId = id);
    }
  }

  /// PEN-11: device gesture settings — manual recognizers do not inject
  /// them (kTouchSlop 18 vs device ~8), so they are refreshed on every build
  /// like GestureDetector does.
  ///
  /// ⛔NO DEVICE FILTER on anything here: every target is a CONTROL, and a
  /// press on a control is the control's on every device (유저 08-29:
  /// 「터치 좌표가 버튼인데 거기서 움직였다고 스크롤이 발생하는게 심각한
  /// 버그야」 · 09-23: 「버튼은 무조건 강한클레임」). ↩️The grip and the [+]
  /// pan took the timeline's edit-pan devices (UI-R22F), so while one finger
  /// scrolls the timeline a finger on them was handed to the scroller — the
  /// 「finger resting to scroll」 case the user has called an assumption. The
  /// range gesture beneath keeps that policy: empty cells are the SURFACE,
  /// not a control.
  void _refreshGestureSettings(BuildContext context) {
    final gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
    _gripDrag.gestureSettings = gestureSettings;
    _addTap.gestureSettings = gestureSettings;
    _addPan.gestureSettings = gestureSettings;
    _tagPan.gestureSettings = gestureSettings;
  }

  MouseCursor get _cursor {
    final hovered = _hoveredId;
    if (hovered == null) {
      return MouseCursor.defer;
    }
    for (final target in _targets) {
      if (target.id != hovered) {
        continue;
      }
      return switch (target) {
        TimelineRowRunTagTarget() => AppCursors.pressWhen(live: true),
        _ =>
          _horizontal
              ? SystemMouseCursors.resizeColumn
              : SystemMouseCursors.resizeRow,
      };
    }
    return MouseCursor.defer;
  }

  @override
  Widget build(BuildContext context) {
    _refreshGestureSettings(context);
    // 🚨A LAYER OF ITS OWN (유저 2026-09-27: 「층 최대한 나눠서 굽는다던가」).
    // The chrome repaints on every window-bucket crossing — it draws only
    // the targets its window can show — and with no boundary of its own
    // that repaint climbed to the row's layer and re-recorded the whole
    // row with it, every gesture layer and overlay included: a page turn
    // re-recorded 1,134 render objects over 27 rows (measured 2026-10-11).
    // The cells already stand on a boundary of their own
    // ([timelineRowCellsPaintArea]); this was the one painter that follows
    // the bucket and did not.
    return RepaintBoundary(child: _painted(context));
  }

  Widget _painted(BuildContext context) =>
      Named(widget.paintName, child: _paint(context));

  CustomPaint _paint(BuildContext context) {
    // R9 #12: pressed reads as engaged from the pointer DOWN, not from the
    // moment the drag recognizer wins.
    // A drag holds the pointer, and what it rested on may have been taken by
    // it ([_gripInHandId]): nothing reads as hovered until it lets go.
    final inHand = _gripInHand != null;
    final dragging = inHand ? _gripInHandId : _pressedId;
    final hovered = inHand ? null : _hoveredId;
    // Told as it is built, in the frame it changed: the paper's grips take
    // the ink in the same frame as everything this layer draws.
    widget.paperGrips?.value = (hovered: hovered, dragging: dragging);
    return CustomPaint(
      painter: TimelineRowEditChromePainter(
        resolver: widget.resolver,
        geometry: widget.geometry,
        colorScheme: Theme.of(context).colorScheme,
        face: appFaceOf(DefaultTextStyle.of(context).style),
        hoveredId: hovered,
        operatingId: _addDragging ? _addTarget?.id : _menuOpenId,
        draggingGripId: dragging,
        devicePixelRatio: EffectiveDevicePixelRatio.of(context),
        gripGround: widget.gripGround,
        gripGrounds: widget.gripGrounds,
        gripRow: widget.gripRow,
        windowBucket: widget.windowBucket,
        gripsOnPaper: widget.paperGrips != null,
      ),
      child: HitGate(
        // Off-target pixels belong to the cells: the gate keeps the
        // row-wide layer from swallowing seeks and range drags.
        admits: (position) => _targetAt(position) != null,
        child: MouseRegion(
          cursor: _cursor,
          // ENTER as well as hover: a pointer can come to rest on a target
          // through a scroll or a relayout, with no move event to follow —
          // the per-affordance MouseRegions this replaced lit up on enter.
          onEnter: (event) => _handleHover(event.localPosition),
          onHover: (event) => _handleHover(event.localPosition),
          onExit: (_) {
            if (_hoveredId != null) {
              setState(() => _hoveredId = null);
            }
          },
          child: Listener(
            // The whole cluster/grip zone swallows pointer-downs (UI-R10
            // #12 — a near-miss must not seek the playhead below).
            behavior: HitTestBehavior.opaque,
            onPointerDown: _handlePointerDown,
            onPointerUp: _handlePointerUp,
            onPointerCancel: (_) => _releasePress(),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// The flyout of a run edge's modes at its tag [target], what is picked
/// told to [callbacks] — ending once it is closed.
Future<void> _showEdgeModes(
  BuildContext context,
  TimelineRowRunTagTarget target,
  TimelineRunEditCallbacks callbacks,
  LayerId layerId,
) {
  void pick(TimelineRunEdgeMode? mode, {bool scopeToSelection = false}) =>
      callbacks.onEdgeModeSelected(
        layerId,
        target.blockStartIndex,
        target.side,
        mode,
        scopeToSelection: scopeToSelection,
      );
  // Whether the LIVE selection can scope a pattern right now (UI-R19 #2):
  // the explicit entry replaces the old silent capture — "Repeat" now
  // ALWAYS means the whole run.
  final selectionScopes =
      callbacks.canScopeToSelection?.call(
        layerId,
        target.blockStartIndex,
        target.side,
      ) ??
      false;
  return showPanelFlyout(
    context,
    // The tag has no widget of its own to anchor on any more, so the
    // shared flyout takes the painted rect instead (still ONE popup
    // shell — no surface-local copy).
    anchorRect: target.rect,
    entries: [
      PanelFlyoutItem(
        keyValue: 'run-edge-mode-none',
        label: AppText.strings.tlRunEdgeNone,
        selected: target.mode == null,
        onSelected: () => pick(null),
      ),
      PanelFlyoutItem(
        keyValue: 'run-edge-mode-hold',
        label: AppText.strings.tlRunEdgeHold,
        selected: target.mode == TimelineRunEdgeMode.hold,
        onSelected: () => pick(TimelineRunEdgeMode.hold),
      ),
      PanelFlyoutItem(
        keyValue: 'run-edge-mode-repeat',
        label: AppText.strings.tlRepeat,
        selected:
            target.mode == TimelineRunEdgeMode.repeat && !target.hasPattern,
        onSelected: () => pick(TimelineRunEdgeMode.repeat),
      ),
      // Listed while a selection can scope it — or one already does (the
      // current row doubles as the "this edge repeats a SELECTION"
      // status).
      if (selectionScopes || target.hasPattern)
        PanelFlyoutItem(
          keyValue: 'run-edge-mode-repeat-selection',
          label: AppText.strings.tlRepeatSelection,
          selected:
              target.mode == TimelineRunEdgeMode.repeat && target.hasPattern,
          onSelected: () =>
              pick(TimelineRunEdgeMode.repeat, scopeToSelection: true),
        ),
    ],
  );
}
