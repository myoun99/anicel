import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/signed_memo.dart';
import '../../models/app_accents.dart' show AppColorMode;
import '../../models/frame.dart' show InbetweenMark, drawingHeadOf;
import '../canvas/flip_hud_model.dart';
import '../text/word_condensation.dart';
import '../theme/app_theme.dart';
import '../theme/text_on_ground.dart' show textOnColor;
import 'head_ring.dart' show headRingLaid, paintHeadRing;
import 'inbetween_mark_painter.dart';
import 'layer_label_controls.dart' show layerKindIcon;
import 'layer_rail_window.dart'
    show LayerRailExtent, LayerRailWindow, layerRailAvailableExtent;
import 'timeline_beat_lines.dart';
import 'timeline_edge_auto_pan.dart'
    show KeptStep, pageKeptAxis, revealKeptAxis, scrollableIsShown;
import 'timeline_cell_style.dart'
    show
        TimelineBlockWordGrowth,
        timelineBlockWordLayout,
        timelineBlockWordStyle;
import 'timeline_frame_coordinate_policy.dart'
    show timelineFrameAt, timelineFrameEdge, timelinePlayheadSpan;
import 'timeline_frame_geometry.dart';
import 'timeline_frame_grid_stack.dart';
import 'timeline_glyph_cache.dart';
import 'timeline_grid_metrics.dart';
import 'timeline_grid_screen.dart';
import 'timeline_playhead.dart' show timelinePlayheadWashColor;
import 'timeline_zoom_anchor_policy.dart'
    show applyZoomAnchoredScroll, zoomAnchoredScrollOffset;
import '../repaint_props.dart';
import '../text/word_bake.dart' show RepaintOnWordBakes;
import '../widgets/tick_layer.dart';
import 'memo_token.dart';

/// The row you are standing on, drawn over the artwork with NO ground under
/// it — what a collapsed frame panel says instead of disappearing.
///
/// 유저 확정 (2026-08-10), and the whole design is in the negative space:
///
///  * **no panel fill, no rail fill, no active-row wash, no seams.** The only
///    ground that survives is the out-of-cut shading, because that one IS the
///    information;
///  * blocks keep a translucent body so they read as paper, and the frame you
///    are standing on is the one thing painted solidly;
///  * an empty stretch prints `x` in its FIRST cell and nothing after —
///    the timesheet's own marker rule, not a box of its own invention;
///  * it never takes a pointer. Pressing it draws on the canvas, which is
///    what is underneath.
///
/// ★The material is [FlipHudSnapshot] — the same snapshot the flip window
/// reads, built from the rows the timeline is actually displaying. That is
/// not a convenience: two summaries of "where am I" built from two sources
/// would drift, and this one would be the one that lies, because the flip is
/// what moves the cursor. It already carries the two rules that would
/// otherwise have to be re-derived here — `emptyRunStartsAt` (where the `x`
/// goes) and `showsKindIcon` (a property lane is not stamped with its
/// owner's glyph).
///
/// ★The RAIL half is the real thing: the caller hands in an actual
/// `TimelineLayerControlsRow(chromeless: true)` — every slot the timeline
/// draws (fx twirl · timesheet · mark · kind · name · eye · opacity · blend ·
/// onion), painted with its ground removed.
///
/// ⛔It deliberately does NOT re-list those slots here. The first version did,
/// from the snapshot's `name` + `kind`, and that was the wrong shape twice
/// over: it showed three of twelve, and it would have needed editing again
/// every time the rail grew a column. Mounting the row means the overlay
/// follows it by construction. [railChild] is null on a property lane, whose
/// rail is a name and a value rather than a control cluster.
/// The folded row's translucency, as ONE number (유저 확정 2026-08-14:
/// 「반투명 = 오버레이 루트 하나, 70%」).
///
/// A constant rather than a literal at the install site because the whole
/// point is that there is only one of it: the two per-cell alphas it replaced
/// were `0x66` and `0x9E`, and having two was the bug.
const double collapsedRowOverlayOpacity = 0.7;

/// What a folded panel lays over the artwork: the open row seen through one
/// glass, letting every press through to the canvas under it.
class FoldedOverArtwork extends StatelessWidget {
  const FoldedOverArtwork({
    super.key,
    required this.child,
  });

  final Widget child;

  // ★ONE translucency for the whole row (유저 확정 2026-08-14: 「반투명 =
  // 오버레이 루트 하나, 70%」).
  //
  // ⛔It used to be two per-cell alphas inside the cells painter, `0x66`
  // on a block's body and `0x9E` on its edge, which gave the folded row
  // an opacity SCHEME of its own — parts fading by different amounts. It
  // is supposed to be the open row seen through glass, and that is what
  // a single value on the root makes it, by construction.
  //
  // ↩️The 08-10 confirmation 「the frame you are standing on is the one
  // thing painted SOLIDLY」 went with F-212 (유저 2026-09-28: 「현재 블록이나
  // 갭 등 위치를 알리는 실루엣 라인 … 삭제 … 재생 헤드 오버레이로
  // 충분」): the playhead's wash says where you stand, here as on the
  // open row.
  //
  // 🚨A LAYER OF ITS OWN (유저 2026-09-27: 「층 최대한 나눠서 굽는다던가」):
  // the row lies over the artwork with nothing between, so a page turn
  // or a structure rebuild here repainted whatever boundary stood above
  // the workspace. The playhead inside is a tick layer of its own again.
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: Opacity(
        opacity: collapsedRowOverlayOpacity,
        child: child,
      ),
    ),
  );
}

/// What a folded row turns its axis by, as the open panel turns its own:
///
///  * `playhead` — where the playhead stands, in this axis's frames: the
///    same channel the open panel's playhead reads ([PlayheadCursors]);
///  * `playing` — the page turn's gate, as the open grid's (F-110): the
///    playback position, null while nothing plays, so a hand's seek stays
///    the walk's business;
///  * `revealSelectionTick` — the session's "bring the selection back into
///    view" tick (R5), the walk the open grid answers on its frame axis.
typedef CollapsedRowFollows = ({
  ValueListenable<int?> playhead,
  ValueListenable<int?> playing,
  ValueListenable<int> revealSelectionTick,
});

/// Where the strip writes a block's head: the [room] it may use, and how
/// long its first cell is as the frame axis' law laid it (F-220).
typedef _StripWordPlace = ({Rect room, double firstCell});

class CollapsedRowOverlay extends StatefulWidget {
  const CollapsedRowOverlay({
    super.key,
    required this.snapshot,
    required this.rail,
    required this.naturalRailWidth,
    required this.pixelsPerFrame,
    required this.framesPerSecond,
    required this.seLinesRead,
    this.height = defaultHeight,
    this.railChild,
    this.frameRowBuilder,
    this.frameAxisOffset,
    this.drawnFrameCount,
    this.follows,
    this.dashedFrames = const [],
  });

  /// The rail row itself, chromeless — see the class doc. Null on a lane row.
  final Widget? railChild;

  /// How many frames the cut is DRAWN for — the open grid's own number
  /// ([TimelineFrameGridStack.drawnFrameCount]): the out-of-cut wash starts
  /// there, past the のりしろ, not at the snapshot's cut end. Null = no
  /// のりしろ, and the wash starts at the cut end.
  final int? drawnFrameCount;

  /// Where the open grid's FRAME axis stands, in pixels at [pixelsPerFrame]
  /// — the host's own value, the one the grid keeps (F-143). The frame half
  /// is laid out from it, so the folded row shows the frames the open one
  /// was showing. Null = the axis at its start.
  ///
  /// 🚨Written here too (유저 2026-09-27,
  /// folded-row-playhead-during-playback-Q1: 「스크롤이동이나 다 구조적으로
  /// 동기화」): while folded this row is the axis's window on screen, so IT
  /// turns the page under a playing playhead, reveals a walk ([follows])
  /// and re-anchors a zoom — the grids' own laws ([pageKeptAxis],
  /// [revealKeptAxis], [zoomAnchoredScrollOffset]) against the width this
  /// row shows. The grid folded away stands down ([scrollableIsShown]) and
  /// takes the value up again when it lays out (its layout syncs to it).
  final ValueNotifier<double>? frameAxisOffset;

  /// What turns [frameAxisOffset] — see [CollapsedRowFollows]. Null leaves
  /// the axis where the host puts it.
  final CollapsedRowFollows? follows;

  /// The frames whose boundary the row strokes a dash of its own on — the
  /// storyboard's projection rows' cut starts — and the grid under it
  /// leaves to the dash, as the open panel's does
  /// ([TimelineGridRows.dashes], F-347).
  final List<int> dashedFrames;

  /// ⑩ 뿌리 C: the FRAME half, built by the caller from the same row widget
  /// the timeline draws — the other half of "the overlay owns no drawing
  /// code of its own".
  ///
  /// It is a builder rather than a child because the row needs the live
  /// [TimelineFrameGeometryHandle], and only this widget knows how much room
  /// there is: the handle is owned here (its IDENTITY is the row memo's key,
  /// so it must outlive the values it reports) and republished from the
  /// layout below.
  ///
  /// Null falls back to the painter — see [_CollapsedStripPainter].
  final Widget Function(BuildContext, TimelineFrameGeometryHandle)?
  frameRowBuilder;

  final FlipHudSnapshot snapshot;

  /// The timeline's own rail window (`LayerRailId.timeline`), WHOLE.
  ///
  /// 유저 확정: 좁혀놨으면 좁힌 대로 — 「레이어영역의 가로길이같은거 타임라인
  /// 그대로 가져와. 그래야 **열의 규격이 맞을** 거니까」.
  ///
  /// 🚨⛔It used to be a `double` read as `rail?.value ?? layerRailMinimumWindowExtent`,
  /// and that one line is where the columns came apart. A null `value` means
  /// **「자연폭」** — lay the rail out at its own size — and the overlay read
  /// it as **「최소폭」**, which is `layerRailLeadingWidth + 14`: the leading
  /// cluster plus the first letter of the name. That is exactly the
  /// `▸ ▦ ● 🎞 A` the user photographed, and it made three complaints out of
  /// one bug — 「버튼이 없다」, 「길이가 다르다」, 「열이 안 맞는다」. The
  /// buttons were never removed; they were cut off outside the window.
  ///
  /// Taking the object instead of a number means [LayerRailWindow] answers
  /// all three of its questions the way the panel's own rail does: null is
  /// natural, `offset` is the push, and `availableExtent` is the clamp.
  final LayerRailExtent? rail;

  /// The rail's own size when nothing windows it — [TimelineGridMetrics.layerControlsWidth],
  /// the same number `layer_timeline_grid` calls `_naturalRailWidth`.
  final double naturalRailWidth;

  final double pixelsPerFrame;
  final int framesPerSecond;

  /// Whether the folded S row's blocks show their lines in kana — the
  /// project's (`Project.seLinesRead`, I-223).
  final bool seLinesRead;

  /// THE ROW'S OWN HEIGHT (유저 확정 2026-08-21: 「간편오버레이 높이도 해당
  /// 행 높이에따라서 맞춤. 이 높이 맞추는건 타임라인의 간편오버레이든
  /// 동일하게」).
  ///
  /// ⛔It used to be `static const height = timelineLayerRowHeight`, and a
  /// constant cannot be a row's height — it can only be one KIND of row's.
  /// That was invisible while the folded row was always a timeline layer
  /// row (every timeline row is `timelineDisplayRowExtent`, one number),
  /// and wrong the moment the storyboard folded: a V track is as tall as
  /// its own splitter left it. The host asks the row and passes the
  /// answer, so a row height that changes anywhere changes here for free.
  final double height;

  /// The height of a plain timeline layer row — the value the constant
  /// used to be, kept for hosts that mount the overlay without a row to
  /// measure (tests, and the fallback strip).
  static const double defaultHeight = timelineLayerRowHeight;

  @override
  State<CollapsedRowOverlay> createState() => _CollapsedRowOverlayState();
}

class _CollapsedRowOverlayState extends State<CollapsedRowOverlay> {
  /// The fallback window for a host that has no stored one — the same
  /// `?? (owned ??= …)` shape `layer_timeline_grid` uses, and for the same
  /// reason: a fresh [LayerRailExtent] per build would drop the offset every
  /// pass. A default one reports null, which means natural width.
  LayerRailExtent? _ownedRail;

  /// 🚨Owned by the State, not rebuilt per pass: the row memo keys on this
  /// handle's IDENTITY, so a fresh one each build would defeat the repaint
  /// gating it exists for. Republished (value only) from the layout —
  /// `timeline_frame_geometry.dart` spells out why publishing from build is
  /// safe: every listener is a render object.
  final TimelineFrameGeometryHandle _geometry = TimelineFrameGeometryHandle(
    const TimelineFrameGeometry(
      frameCellExtent: 8,
      frameStartIndex: 0,
      frameEndIndexExclusive: 0,
    ),
  );

  /// The axis at frame 0, for a host that keeps no offset — a listenable
  /// that never moves, so the frame half has ONE way to be laid out.
  static const ValueListenable<double> _axisAtItsStart =
      AlwaysStoppedAnimation<double>(0);

  /// How wide the frame half was at its last layout — the window a page or
  /// a walk is measured against. Zero until it has been laid out, which
  /// moves nothing.
  double _viewport = 0;

  @override
  void initState() {
    super.initState();
    _listen(widget.follows);
  }

  @override
  void didUpdateWidget(covariant CollapsedRowOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.follows;
    final now = widget.follows;
    if (!identical(before?.playhead, now?.playhead) ||
        !identical(before?.revealSelectionTick, now?.revealSelectionTick)) {
      _unlisten(before);
      _listen(now);
    }
    // H78: another axis is another place — the cut or the timeline opened
    // brings its own zoom and its own scroll, and the scroll stands where
    // it was left, as the open grid born on it stands.
    if (identical(oldWidget.frameAxisOffset, widget.frameAxisOffset)) {
      _anchorZoom(oldWidget.pixelsPerFrame);
    }
  }

  /// A zoom step re-anchors the axis on THIS window, by the open grids' own
  /// law ([zoomAnchoredScrollOffset]): the playhead stays where it stands on
  /// screen when it is in view. The grid folded away stands down on a zoom
  /// ([applyZoomAnchoredScroll]) — it anchored from a scroll position no
  /// page had moved.
  ///
  /// Written here, mid-build, on purpose: this row's frame half is the only
  /// listener that builds off the axis, and it is below this build; the
  /// first frame at the new zoom already stands where it should.
  void _anchorZoom(double oldPixelsPerFrame) {
    final axis = widget.frameAxisOffset;
    if (axis == null ||
        oldPixelsPerFrame == widget.pixelsPerFrame ||
        oldPixelsPerFrame <= 0) {
      return;
    }
    axis.value = zoomAnchoredScrollOffset(
      oldOffset: axis.value,
      oldPixelsPerFrame: oldPixelsPerFrame,
      newPixelsPerFrame: widget.pixelsPerFrame,
      viewportExtent: _viewport,
      anchorFrame: widget.follows?.playhead.value,
    );
  }

  @override
  void dispose() {
    _unlisten(widget.follows);
    _geometry.dispose();
    super.dispose();
  }

  void _listen(CollapsedRowFollows? follows) {
    follows?.playhead.addListener(_handlePlaybackPage);
    follows?.revealSelectionTick.addListener(_handleRevealSelection);
  }

  void _unlisten(CollapsedRowFollows? follows) {
    follows?.playhead.removeListener(_handlePlaybackPage);
    follows?.revealSelectionTick.removeListener(_handleRevealSelection);
  }

  /// F-110 on this row's own window: a playing playhead that leaves it turns
  /// the page, and nothing moves while nothing plays.
  void _handlePlaybackPage() {
    if (widget.follows?.playing.value == null) {
      return;
    }
    _moveAxis(pageKeptAxis);
  }

  /// R5's walk on this row's own window — after the frame the selection
  /// moved in, as the open grid answers it.
  void _handleRevealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _moveAxis(revealKeptAxis);
      }
    });
  }

  void _moveAxis(void Function(KeptStep axis) law) {
    final offset = widget.frameAxisOffset;
    final frame = widget.follows?.playhead.value;
    if (offset == null || frame == null) {
      return;
    }
    law((
      offset: offset,
      viewport: _viewport,
      extent: widget.pixelsPerFrame,
      at: frame,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = widget.snapshot;
    final row = snapshot.currentRow;
    if (row == null || snapshot.isEmpty) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    return FoldedOverArtwork(
      child: SizedBox(
        height: widget.height,
        // ★The rail window is CLAMPED to the room that exists. The stored
        // width is the splitter's answer for a panel as wide as the region,
        // and the collapsed row is laid over a region that can be pulled
        // narrower than that — an inflexible 434 beside an `Expanded` then
        // overflows by the difference rather than yielding, which is exactly
        // what the region tests caught. Clamping keeps the rail model's own
        // rule: the window never exceeds what there is to window.
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ★THE RAIL MODEL, from the widget that owns it rather than
              // rebuilt by hand: 「레일은 자기 자연 크기로 눕고, 스플리터는
              // 그 위의 창을 정하고, 꼬리가 그냥 잘린다」.
              //
              // ⛔This was a `SizedBox(min(railWidth, maxWidth))` wrapping a
              // `ClipRect` + `OverflowBox` — the same three jobs
              // [LayerRailWindow] does, spelled out a second time. The copy
              // could not answer the one question that mattered: a stored
              // extent of null means NATURAL, and only the window widget
              // knows that. `availableExtent` carries over the clamp the
              // `min()` was doing, which is what keeps a narrowed region
              // from overflowing — the open grid's own, so in a dock as
              // narrow as a side's the frames keep their two cells here
              // too (F-771).
              LayerRailWindow(
                axis: Axis.horizontal,
                rail: widget.rail ?? (_ownedRail ??= LayerRailExtent()),
                naturalExtent: widget.naturalRailWidth,
                availableExtent: layerRailAvailableExtent(
                  constraints,
                  railAxis: Axis.horizontal,
                  scrollbarLaneExtent: timelineVerticalScrollbarWidth,
                ),
                child: _haloed(
                  context,
                  // A layer row is the REAL row, chromeless. A property
                  // lane is its name and its value, which is what the rail
                  // shows there — so the caller hands null instead.
                  widget.railChild ?? _rail(row, colorScheme),
                ),
              ),
              Expanded(
                child: ClipRect(
                  child: LayoutBuilder(
                    builder: (context, frameConstraints) {
                      _viewport = frameConstraints.maxWidth;
                      return ValueListenableBuilder<double>(
                        valueListenable:
                            widget.frameAxisOffset ?? _axisAtItsStart,
                        builder: (context, origin, _) => _frameHalf(
                          context,
                          row,
                          viewport: frameConstraints.maxWidth,
                          origin: origin,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The FRAME half: a viewport onto the row, standing where the open
  /// grid's frame axis stands.
  ///
  /// 🚨★★F-143 (유저 2026-09-16): 「꽤 오른쪽으로 스크롤한채로 접으면
  /// 간편오버레이는 첫 인덱스쪽을 보여주고있어서」. This half was laid out
  /// from frame 0 whatever the grid had been showing — `frameStartIndex: 0`
  /// was written here as a constant.
  ///
  /// ⛔ONE ORIGIN FOR EVERYTHING IN IT. The row, the grid sheet under it
  /// and the fallback strip are all laid out from the same
  /// first frame, and the one sub-cell remainder slides them together — the
  /// open grid's scroll view moves its content as one piece, and so does
  /// this. A painter handed the offset on its own is the one that drifts
  /// the day the others change.
  ///
  /// ⚠️The content begins at the first VISIBLE frame rather than at 0, one
  /// viewport (plus the partial cell) wide, so what is painted stays one
  /// screenful however far the axis has been scrolled — the open grid's
  /// rows window themselves for the same reason.
  ///
  /// [row] is the one the build already found standing — handed over rather
  /// than looked up again, so the two cannot disagree about it.
  Widget _frameHalf(
    BuildContext context,
    FlipHudRow row, {
    required double viewport,
    required double origin,
  }) {
    final snapshot = widget.snapshot;
    final cell = widget.pixelsPerFrame;
    final at = math.max(0.0, origin);
    final first = cell <= 0 ? 0 : (at / cell).floor();
    final shift = cell <= 0 ? 0.0 : at - first * cell;
    final width = viewport + math.max(0.0, cell);
    final build = widget.frameRowBuilder;
    final Widget content;
    if (build == null) {
      content = _CollapsedStrip(
        snapshot: snapshot,
        row: row,
        // The live playhead when the host hands one over; a host that does
        // not (a bare mount) shows where the snapshot stood.
        playhead:
            widget.follows?.playhead ??
            AlwaysStoppedAnimation<int?>(snapshot.frameIndex),
        pixelsPerFrame: cell,
        baseTextStyle: DefaultTextStyle.of(context).style,
        frameStartIndex: first,
      );
    } else {
      // Republished per layout, value only — the handle's identity is what
      // the row memo keys on.
      _geometry.value = TimelineFrameGeometry(
        frameCellExtent: cell,
        frameStartIndex: first,
        frameEndIndexExclusive: cell <= 0
            ? first
            : first + (width / cell).ceil(),
      );
      content = build(context, _geometry);
    }
    // 🚨THE GRID, UNDER WHATEVER STANDS HERE — the timeline's own sheet, the
    // one the panel draws. A row does not rule its own frames (every plain
    // per-cell border is `Colors.transparent` on purpose — 「the GRID OVERLAY
    // owns every plain per-cell line now」), so a row without it has none,
    // and chromeless mode was once wrongly blamed for erasing them.
    //
    // ↩️It used to be laid OVER the row here, while the open panel had put
    // it under since D32 — and the row drew its own lines as well, so this
    // strip carried two grids. I-44 (「합친다 — 그리드 한 장」): one sheet,
    // under the row, as in the panel. The fallback strip draws on it too; it
    // used to walk the same boundaries with a loop of its own.
    //
    // ⛔NO GROUND in its law: the row lies over the ARTWORK (유저 확정
    // 2026-08-10: 「프레임셀쪽은 바탕색은 싹 없애고 그리드선 띄우고 … 반투명」),
    // so the lines stay the law's raw ink, no row is painted a colour, no
    // seam is ruled — and an unworked block's paper, with nothing to be
    // pre-blended onto, stays translucent (the cost the user took with I-44:
    // here alone the lines show faintly through it).
    final sheet = TimelineGridSheet(
      key: const ValueKey<String>('collapsed-grid-sheet'),
      frameCellExtent: cell,
      frameStartIndex: first,
      rows: TimelineGridRows(
        const [],
        dashes: [
          for (final frame in widget.dashedFrames)
            (frame: frame, from: 0, to: widget.height),
        ],
      ),
    );
    return OverflowBox(
      alignment: Alignment.centerLeft,
      minWidth: width,
      maxWidth: width,
      child: Transform.translate(
        offset: Offset(-shift, 0),
        child: TimelineGridLaw(
          ground: null,
          framesPerSecond: widget.framesPerSecond,
          seLinesRead: widget.seLinesRead,
          child: switch (snapshot.playbackFrameCount) {
            // A snapshot with no cut end — the storyboard's track — has
            // nowhere the film stops, and the open storyboard shades none.
            null => Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(child: sheet),
                TimelineGridScreenHost(child: content),
              ],
            ),
            final playback => _whereTheFilmStops(
              sheet: sheet,
              content: content,
              cell: cell,
              stops: (
                cut: playback - first,
                drawn: switch (widget.drawnFrameCount) {
                  final drawn? => drawn - first,
                  null => null,
                },
              ),
            ),
          },
        ),
      ),
    );
  }

  /// WHERE THE FILM STOPS, stated over whatever stands here by the open
  /// grid's own stack ([TimelineFrameGridStack]): the grid sheet under the
  /// row, and over it the out-of-cut wash from the DRAWN end (유저
  /// 2026-08-11), the のりしろ mark and the cut-end line — so this is the open
  /// row seen through glass here too, and `one_cut_end_stack_test` keeps it
  /// the ONE stack that says so.
  ///
  /// 🚨The 08-10 design keeps ONE ground, and it is this wash: 「the only
  /// ground that survives is the out-of-cut shading, because that one IS the
  /// information」. ⛔It used to be the fallback strip's alone, painted from
  /// the cut end in a colour of its own beside a cut line of its own — and
  /// the folded row that mounts the REAL row (every folded timeline row since
  /// ⑩ 뿌리 C) painted neither, so the one ground the design kept was on the
  /// one path nobody saw.
  ///
  /// [stops] — the cut end and the drawn end — are counted from the first
  /// frame laid out here, which is this stack's origin: it lays every
  /// overlay at a frame count times the cell from its own left edge.
  Widget _whereTheFilmStops({
    required Widget sheet,
    required Widget content,
    required double cell,
    required ({int cut, int? drawn}) stops,
  }) => TimelineFrameGridStack(
    gridSheet: sheet,
    rowsBody: SizedBox.expand(child: content),
    // The cursor is the row's own layer — the real row mounts
    // [TimelineCursorLayer], the strip paints its own — so the stack's
    // playhead slot stands empty.
    playheadExtent: 0,
    playhead: const SizedBox.shrink(),
    frameCellExtent: cell,
    playbackFrameCount: stops.cut,
    noriShiro: switch (stops.drawn) {
      final drawn? => () => (drawnFrameCount: drawn, label: ''),
      null => null,
    },
  );

  /// ⑩ 🚫NO HALO (유저 확정 2026-08-12): 「버튼 쪽 그림자(할로) 삭제.
  /// **흰캔버스에서 안보이든말든 신경쓰지말고 그냥 없애.** 간편 오버레이에서
  /// **다신 존재 안 하도록.** 입체감 없이 평면처럼 보이게 하고 싶은 거야」.
  ///
  /// It was two stacked shadows, argued for as legibility over a bright
  /// sheet. The user has read that argument and declined it: FLAT is the
  /// look, and being hard to read on white paper is the price they chose.
  ///
  /// ⛔Do not bring it back under another name — a plate, a scrim, a blur.
  /// The instruction is about the LOOK, not about this particular shadow.
  static const List<Shadow> _halo = [];

  /// Still the ONE place this overlay's ink is decided, so anything that
  /// ever changes it changes here rather than in six call sites.
  Widget _haloed(BuildContext context, Widget child) => IconTheme.merge(
    data: const IconThemeData(shadows: _halo),
    child: DefaultTextStyle.merge(
      style: const TextStyle(shadows: _halo),
      child: child,
    ),
  );

  Widget _rail(FlipHudRow row, ColorScheme colorScheme) {
    const shadows = _halo;
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(
        children: [
          if (row.showsKindIcon) ...[
            Icon(
              layerKindIcon(row.kind),
              size: 14,
              color: colorScheme.primary,
              shadows: shadows,
            ),
            const SizedBox(width: 5),
          ] else
            // A lane's name is indented under its owner's, exactly as the
            // rail indents it.
            const SizedBox(width: 19),
          Flexible(
            child: Text(
              row.name,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.text,
                shadows: shadows,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The fallback strip, following the playhead it is handed (유저 2026-09-27,
/// folded-row-playhead-during-playback-Q1: 「재생헤드나 인덱스나 … 다 구조적으로
/// 동기화」): it drew the snapshot's frame, which a playing film — or a
/// scrub, which moves no snapshot either — left behind.
///
/// Split by what moves how often (「층 최대한 나눠서 굽는다던가」): the blocks
/// and their marks never move with the playhead, and the playhead is a tick
/// layer of its own.
class _CollapsedStrip extends StatelessWidget {
  const _CollapsedStrip({
    required this.snapshot,
    required this.row,
    required this.playhead,
    required this.pixelsPerFrame,
    required this.baseTextStyle,
    required this.frameStartIndex,
  });

  final FlipHudSnapshot snapshot;
  final FlipHudRow row;

  /// Where the playhead stands, in the frames the snapshot counts.
  final ValueListenable<int?> playhead;

  final double pixelsPerFrame;
  final TextStyle baseTextStyle;
  final int frameStartIndex;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      CustomPaint(
        key: const ValueKey<String>('collapsed-strip'),
        painter: _CollapsedStripPainter(
          snapshot: snapshot,
          row: row,
          pixelsPerFrame: pixelsPerFrame,
          baseTextStyle: baseTextStyle,
          frameStartIndex: frameStartIndex,
          unnamedMark: TimelineGridLaw.unnamedMarkOf(context),
        ),
      ),
      TickLayer(
        child: CustomPaint(
          key: const ValueKey<String>('collapsed-strip-playhead'),
          painter: _CollapsedStripPlayheadPainter(
            playhead: playhead,
            pixelsPerFrame: pixelsPerFrame,
            frameStartIndex: frameStartIndex,
          ),
        ),
      ),
    ],
  );
}

/// The strip's playhead — the grids' own column ([timelinePlayheadSpan],
/// [timelinePlayheadWashColor]). Repaints on the playhead itself, a tick at
/// a time.
///
/// 🗣️F-212 (유저 2026-09-28): 「현재 블록이나 갭 등 위치를 알리는 실루엣
/// 라인 … 삭제하고싶음. 현재 재생헤드의 세로 바탕색 오버레이만으로 충분」.
/// ↩️A 2px accent line at the frame's leading edge, and between blocks the
/// one cell it stood on, filled and outlined.
class _CollapsedStripPlayheadPainter extends CustomPainter
    with RepaintOnProps {
  _CollapsedStripPlayheadPainter({
    required this.playhead,
    required this.pixelsPerFrame,
    required this.frameStartIndex,
  }) : super(repaint: playhead);

  final ValueListenable<int?> playhead;
  final double pixelsPerFrame;
  final int frameStartIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final current = playhead.value;
    if (current == null || pixelsPerFrame <= 0) {
      return;
    }
    final origin = timelineFrameEdge(frameStartIndex, pixelsPerFrame);
    final (:start, :end) = timelinePlayheadSpan(current, pixelsPerFrame);
    canvas.drawRect(
      Rect.fromLTRB(start - origin, 0, end - origin, size.height),
      Paint()..color = timelinePlayheadWashColor,
    );
  }

  @override
  Object get props => (playhead, pixelsPerFrame, frameStartIndex);
}

class _CollapsedStripPainter extends CustomPainter
    with RepaintOnProps, RepaintOnWordBakes {
  const _CollapsedStripPainter({
    required this.snapshot,
    required this.row,
    required this.pixelsPerFrame,
    required this.baseTextStyle,
    required this.unnamedMark,
    this.frameStartIndex = 0,
  });

  final FlipHudSnapshot snapshot;
  final FlipHudRow row;
  final double pixelsPerFrame;

  /// The mark a drawing with no name wears — the host law's
  /// ([TimelineGridLaw], Preferences ▸ Display, F-489).
  final InbetweenMark unnamedMark;

  /// The ambient text style — the app's face for the strip's words.
  final TextStyle baseTextStyle;

  /// The frame at this painter's left edge — the grid sheet's convention
  /// ([TimelineGridSheetPainter.frameStartIndex]), so the strip and the
  /// row it stands in for share one origin (F-143).
  final int frameStartIndex;

  @override
  void paintWords(Canvas canvas, Size size) {
    if (pixelsPerFrame <= 0) {
      return;
    }
    // Positions stay ABSOLUTE (frame × cell) and the canvas moves instead,
    // so no drawing below learns about the origin — the same way a scroll
    // view moves its content rather than its children's arithmetic.
    canvas
      ..save()
      ..translate(-timelineFrameEdge(frameStartIndex, pixelsPerFrame), 0);
    _paintFrom(canvas, size);
    canvas.restore();
  }

  void _paintFrom(Canvas canvas, Size size) {
    final first = frameStartIndex;
    double x(int frame) => timelineFrameEdge(frame, pixelsPerFrame);
    final visibleFrames =
        timelineFrameAt(x(first) + size.width, pixelsPerFrame) + 2;
    final right = x(first) + size.width;

    // The grid is not this painter's: the timeline's own sheet lies under
    // it ([TimelineGridSheet], I-44) — this strip used to walk the same
    // boundaries with a loop of its own. Nor is where the film stops: the
    // wash and the cut-end line are the open grid's stack, laid over this
    // strip and the real row alike ([_CollapsedRowOverlayState
    // ._whereTheFilmStops]).

    // THE BLOCKS — a translucent body so they read as paper, an outline
    // so they read as blocks, and their name. Uncovered stretches print the
    // sheet's `x` in their FIRST cell and nothing after.
    for (final run in row.runs) {
      final left = x(run.startIndex);
      if (left > right) {
        break;
      }
      final rect = Rect.fromLTRB(
        left + 1,
        4,
        x(run.endIndexExclusive) - 1,
        size.height - 4,
      );
      if (rect.right <= x(first) || rect.width <= 0) {
        continue;
      }
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2));
      // Every block the same: where you stand is the playhead's alone
      // (F-212). ↩️The block under the playhead was filled and outlined
      // in the accent.
      canvas.drawRRect(rrect, Paint()..color = _plate.withAlpha(0x66));
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _plate.withAlpha(0x9E),
      );
      final head = drawingHeadOf(
        run.label,
        kind: row.kind,
        unnamedMark: unnamedMark,
        headMark: run.headMark,
      );
      final mark = head.mark;
      // The block's first cell as the law laid it (F-220).
      final place = (room: rect, firstCell: x(run.startIndex + 1) - left);
      if (mark != null) {
        _headMark(canvas, place, mark);
      } else if (head.word.isNotEmpty) {
        _label(canvas, place, head.word, ring: head.ring);
      }
    }

    // The SELECTION when the cursor is not on a block, and the playhead, are
    // the tick layer's ([_CollapsedStripPlayheadPainter]).
    //
    // The `x` markers. An empty stretch starts at frame 0 or where a run
    // ends, so only those are asked — never the strip frame by frame (I-22:
    // the ten-minute floor puts ~10,000 frames in it).
    for (final frame in {
      0,
      for (final run in row.runs) run.endIndexExclusive,
    }) {
      // `holdsDrawings` and the playback range are the cells painter's own
      // two conditions for the marker; borrowed rather than re-decided.
      if (frame >= first &&
          frame < visibleFrames &&
          row.holdsDrawings &&
          !snapshot.outsidePlayback(frame) &&
          row.emptyRunStartsAt(frame)) {
        _label(
          canvas,
          (
            room: Rect.fromLTRB(x(frame), 0, x(frame + 1), size.height),
            firstCell: x(frame + 1) - x(frame),
          ),
          'x',
          color: _plate.withAlpha(0xB8),
        );
      }
    }
  }

  /// A word of the strip, by the law every block word keeps: its type at
  /// every zoom, laid by F-96 from the first cell of its room and narrowed
  /// only past the room (B, 유저 2026-09-24: 「뭐든」).
  ///
  /// ↩️It was set in a monospace face of its own and VANISHED once its room
  /// was under 10px — against 「절대 안 사라지도록」 (R26 #38), which holds
  /// for every word a block writes.
  void _label(
    Canvas canvas,
    _StripWordPlace place,
    String text, {
    Color? color,
    InbetweenMark? ring,
  }) {
    final room = place.room;
    final look = timelineBlockWordStyle(
      baseTextStyle,
      ink: color ?? _headInk,
      fontSize: _labelFontSize,
      bold: false,
    );
    // Its letter gaps give way first, then it narrows (F-234-Q1).
    final set = timelineWordSetOnto(
      text,
      // One style object a look, as every word a paint sets is
      // (`styleInked`).
      _haloed.resolve(
        look,
        null,
        // ⑩: flat here too — see [_halo]. The frame half had its own copy
        // of the shadow, which is exactly how a look that was supposed to
        // be gone survives a deletion.
        () => look.copyWith(shadows: _CollapsedRowOverlayState._halo),
      ),
      room.width,
    );
    final slot = (
      axis: Axis.horizontal,
      room: room,
      cellStart: room.left,
      cellExtent: math.min(place.firstCell, room.width),
      growth: TimelineBlockWordGrowth.towardBlockEnd,
      acrossAlignment: 0.0,
    );
    if (ring == null) {
      final layout = timelineBlockWordLayout(set.glyph.size, slot);
      paintFittedText(canvas, set.glyph, layout.origin, layout.fit);
      return;
    }
    // In its drawing's head ring (I-185), the two laid as one word.
    final laid = headRingLaid(set.glyph.size, slot);
    paintHeadRing(canvas, ring, laid.box, color ?? _headInk);
    paintFittedText(canvas, set.glyph, laid.word, laid.fit);
  }

  /// The [mark] a block with no cel number wears where [_label] would lay
  /// its name: its first cell, at the size of the strip's type.
  void _headMark(Canvas canvas, _StripWordPlace place, InbetweenMark mark) {
    final room = place.room;
    final cell = math.min(place.firstCell, room.width);
    paintInbetweenMark(canvas, mark, (
      center: Offset(room.left + cell / 2, room.center.dy),
      size: timelineInbetweenMarkSize(
        _labelFontSize,
        cell: Size(cell, room.height),
      ),
    ), _headInk);
  }

  /// The strip's type — its own size, the one law every block word keeps.
  static const double _labelFontSize = 9.5;

  /// What a block's head is written in — its name, or its mark: the ink the
  /// chrome takes, black on the light palette (I-143).
  static Color get _headInk => textOnColor(AppColors.surface).withAlpha(0xF2);

  /// A block's plate on the strip, laid at an alpha: the warm white on the
  /// dark palette, and on the light one the dark it turns to (the mockup's,
  /// I-143-Q3).
  static Color get _plate => switch (AppColors.mode) {
    AppColorMode.dark => const Color(0xFFE9E7E2),
    AppColorMode.light => const Color(0xFF24272A),
  };

  @override
  Object get props =>
      (
        snapshot,
        ByIdentity(row),
        pixelsPerFrame,
        baseTextStyle,
        unnamedMark,
        frameStartIndex,
      );
}

/// A block word's look, flat ([_CollapsedRowOverlayState._halo]) — one
/// object a look.
final SignedMemo<Null, TextStyle> _haloed = SignedMemo('a look made flat');
