import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';

import 'axis_turn.dart' show extentAcross, rectAlong;
import 'timeline_playhead.dart' show timelinePlayheadWashColor;
import 'timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge, timelinePlayheadSpan;
import 'timeline_frame_geometry.dart'
    show
        TimelineFrameGeometryHandle,
        paintAlongTheContent,
        timelineFrameDrawing,
        timelineFrameWindowed;
import 'timeline_frame_window.dart';
import '../present_pacing.dart' show tellWithTheFilm;
import '../repaint_props.dart';
import '../theme/app_theme.dart' show AppColors;
import '../widgets/tick_layer.dart';
import 'memo_token.dart';

/// A stretch of frames READY to play — a run does not wait for them — and
/// whether a cel they show could not be read, so they play without it.
///
/// 🗣️유저 2026-10-16 (frame-picture-indicator-Q1 b): 「a + 그 셀이 있는
/// 타임라인 칸에도 빨간 표시」 — a cel whose picture data cannot be read
/// paints its frames' stretch of the bar red, where a whole picture paints
/// it green. ↩️Such a frame was never green and never anything else: the bar
/// asked only whether the picture was there, while the run had stopped
/// waiting for it.
typedef ReadyRun = ({int startIndex, int endIndexExclusive, bool unreadable});

/// [run] at the end of [runs] — joined onto the last one where it starts as
/// that one ends and is as readable.
void appendReadyRun(List<ReadyRun> runs, ReadyRun run) {
  final last = runs.isEmpty ? null : runs.last;
  if (last != null &&
      last.endIndexExclusive == run.startIndex &&
      last.unreadable == run.unreadable) {
    runs.last = (
      startIndex: last.startIndex,
      endIndexExclusive: run.endIndexExclusive,
      unreadable: run.unreadable,
    );
  } else {
    runs.add(run);
  }
}

/// Which stretches of the frames `[start, endExclusive)` are READY to
/// play. Answered once per span of one picture, never per frame: zoomed
/// out to ten minutes a window is ~15,000 frames (I-22).
typedef ReadyRunsIn = List<ReadyRun> Function(int start, int endExclusive);

/// A host's [ReadyRunsIn], one function while the document it reads stands:
/// another function is how a rebuild tells the strip the answer may have
/// moved ([TimelineRulerCursorOverlay]), and a rebuild that moved nothing of
/// it — a row sweep's, which are most of them — tells it nothing.
///
/// 🚨F-26: a host rebuilds for what it shows, and the selection is shown. A
/// sweep over the rail read how ready the whole cut is at every row it
/// crossed: 525ms of a 1,966ms sample on S5 cut 352 (68 rows, debug), the
/// largest single thing a selection did, for a bar it cannot change.
class ReadyRunsOfTheDocument {
  ReadyRunsOfTheDocument(this._read);

  final ReadyRunsIn _read;
  ReadyRunsIn? _standing;
  Object? _project;
  Object? _frames;

  /// The function for [project], immutable, and for whose [frames] the
  /// host's bar answers: a cut's on the timeline, a track's on the film.
  ///
  /// 🚨I-22: not the film's active cut. A scrub crosses the cuts of a track
  /// and the film's bar walks all of them whichever stands: 109ms of the
  /// 2,475ms sixteen presses on its ruler took (S5 cut 352, debug).
  ReadyRunsIn of(Object project, Object? frames) {
    final standing = _standing;
    if (standing != null &&
        identical(project, _project) &&
        frames == _frames) {
      return standing;
    }
    _project = project;
    _frames = frames;
    // A new function is the news: a tear-off of [_read] would compare equal.
    // ignore: unnecessary_lambdas
    return _standing = (start, end) => _read(start, end);
  }
}

/// A frame ruler's MOVING layer: the current-frame tint and the green
/// cached-range bar, painted OVER the static header cells and driven by
/// [CustomPainter.repaint] — so a playhead tick, a warming frame or a cel
/// edit repaints this thin strip instead of re-recording the ruler's
/// labels and grid lines.
///
/// The split matters twice over:
///
/// - **Cost.** The static strip lays out a glyph per labeled frame. Keeping
///   the cursor tint in it meant every seek re-recorded all of that; here a
///   seek draws two rects.
/// - **Correctness.** Whether a frame is READY is DERIVED state — the
///   playback composite self-validates against a signature, so nothing
///   raises an "invalidated" event when a cel is edited. There is no token
///   a gated painter could compare. The only honest answer is to keep the
///   read cheap and re-read it on every signal that can change it, which is
///   what [repaintSignal] carries (a picture laid or let go of, a cel edited,
///   a hand letting go of a count put off under it:
///   `PlaybackCacheBudget.readinessMoved`) alongside the playhead — and to
///   REPAINT only when what it read differs from what it drew
///   ([TimelineRulerCursorOverlay]'s gate, F-166).
///
/// Shared by the storyboard ruler and the timeline ruler (it was the
/// storyboard's private painter first).
class TimelineRulerCursorOverlayPainter extends CustomPainter
    with RepaintOnProps {
  TimelineRulerCursorOverlayPainter({
    required this.playhead,
    required Listenable? repaintSignal,
    required this.windowBucket,
    required this.viewportMainExtent,
    required this.renderedFrames,
    required this.cellWidth,
    required this.readyRunsIn,
    this.axis = Axis.horizontal,
    this.geometry,
    this.onPaintedRuns,
    this.runsToDraw,
  }) : super(
         repaint: Listenable.merge([
           ?playhead,
           ?repaintSignal,
           windowBucket,
           if (geometry != null) timelineFrameDrawing(geometry),
         ]),
       );

  /// The window box the strip is laid in — its host's rows' (Q8), as the
  /// ruler's own is ([TimelineRulerScale.geometry]): in one it draws its
  /// window whole, not cut where the axis ends, and the axis' end a drag
  /// past it grows repaints none of it. Null, as long as its axis.
  final TimelineFrameGeometryHandle? geometry;

  /// Whether the strip draws its window whole ([_visibleWindow]).
  bool get _drawsItsWindow =>
      geometry?.value.rowDrawsItsWindow(windowBucket) ?? false;

  /// Told the ready runs each paint drew — what the overlay's gate compares
  /// a signal's answer against.
  final void Function(List<ReadyRun> runs)? onPaintedRuns;

  /// The runs a paint draws, when something keeps the last reading — null
  /// reads them afresh ([readyRuns]).
  ///
  /// 🚨I-22 ③: a playback tick repaints this strip for the tint alone, and
  /// every paint used to read how ready the whole window is (the storyboard
  /// at 0.16px, profile build: 50ms of a 908ms tick sample). What turns a
  /// frame ready or not arrives on the signal, and the gate reads again
  /// there ([TimelineRulerCursorOverlay]).
  final List<ReadyRun> Function()? runsToDraw;

  /// The FRAME axis. Horizontal rulers (timeline, storyboard) run frames
  /// left-to-right and hug the bar to the bottom edge; the X-sheet rail runs
  /// them top-to-bottom with the cells to its right, so the bar hugs the
  /// right edge instead. One widget, both orientations (the Axis policy the
  /// rest of the timeline follows).
  final Axis axis;

  /// The frame the tint follows; a null VALUE draws no tint (the
  /// storyboard's "no playhead" state).
  final ValueListenable<int?>? playhead;

  /// UI-R15→R16 self-windowing: paint covers the bucket-derived slice of
  /// the full-bounds strip (repaint once per span crossing).
  final ValueListenable<int> windowBucket;
  final double viewportMainExtent;
  final int renderedFrames;
  final double cellWidth;
  final ReadyRunsIn? readyRunsIn;

  /// The AE-style ready-range green (the header cells' own strip color).
  static const Color readyBarColor = Color(0xFF54B435);

  /// A ready run with a cel that could not be read ([ReadyRun.unreadable])
  /// — the red the reference button wears for a file it cannot read.
  static Color get unreadableBarColor => AppColors.danger;

  /// The strip's thickness along the ruler's bottom edge.
  ///
  /// 🗣️F-246 (유저 2026-09-30): 「재생준비완료인 초록띠가 너무 세로가 두꺼움.
  /// 지금의 절반정도로 얇게」. ↩️3px.
  static const double readyBarThickness = 1.5;

  ({int startIndex, int endIndexExclusive}) _visibleWindow() =>
      _drawsItsWindow
      ? geometry!.value.rowDrawnFrames(windowBucket)
      : visibleFrameWindowFor(
          bucket: windowBucket,
          viewportMainExtent: viewportMainExtent,
          cellExtent: cellWidth,
          frameStartIndex: 0,
          frameEndIndexExclusive: renderedFrames,
        );

  /// The ready RUNS this overlay would draw — the probe surface tests read
  /// instead of scraping the canvas.
  ///
  /// B1: the runs cover the whole RENDERED window — there is no
  /// content-end clamp, deliberately (유저 2026-08-16: 「왜 콘텐츠끝너머가
  /// 초록이되면 안되는거지? 재생가능한거잖아」). Past the drawings the
  /// predicate answers "ready by definition", and clamping the bar here
  /// would repaint that answer as "not ready" — the exact lie the
  /// two-kind law retired.
  List<ReadyRun> readyRuns() {
    final runsIn = readyRunsIn;
    if (runsIn == null) {
      return const [];
    }
    final window = _visibleWindow();
    return runsIn(window.startIndex, window.endIndexExclusive);
  }

  /// What is known of the ready runs once the window has moved on from
  /// [known]: what was read stands as it was read, and only what the window
  /// uncovered past it is asked — the two one span then, so a window that
  /// comes back over frames read before asks nothing of them. A window
  /// apart from it is read on its own.
  ///
  /// 🚨I-22 ②: a fast scroll moves the window on every frame, and every
  /// move read all of it — 161ms of the 374ms a fast scroll's frames took
  /// (24 rows, 480 frames, 8px a frame, profile build), the largest thing
  /// in them. What turned a frame ready or not in between arrives on the
  /// signal, which reads the whole window again ([_ReadyRunsGate.recheck]).
  ///
  /// 🔬F-658 (2026-12-09, Surface Pro 11, the user's OP, the conte zoomed
  /// in and out a notch at a time): a step in shrinks the window and the
  /// step out grows it again. ↩️What was known was cut to the window shown,
  /// so every step out asked again what the step in had let go of — 1.2%
  /// of the UI thread across a step.
  _ReadyRunsRead _readyRunsKnownOver(_ReadyRunsRead known) {
    final window = _visibleWindow();
    final runsIn = readyRunsIn;
    if (runsIn == null) {
      return (window: window, runs: const []);
    }
    final (startIndex: from, endIndexExclusive: to) = known.window;
    if (window.endIndexExclusive < from || to < window.startIndex) {
      return (
        window: window,
        runs: runsIn(window.startIndex, window.endIndexExclusive),
      );
    }
    final runs = <ReadyRun>[];
    if (window.startIndex < from) {
      for (final run in runsIn(window.startIndex, from)) {
        appendReadyRun(runs, run);
      }
    }
    for (final run in known.runs) {
      appendReadyRun(runs, run);
    }
    if (to < window.endIndexExclusive) {
      for (final run in runsIn(to, window.endIndexExclusive)) {
        appendReadyRun(runs, run);
      }
    }
    return (
      window: (
        startIndex: math.min(from, window.startIndex),
        endIndexExclusive: math.max(to, window.endIndexExclusive),
      ),
      runs: runs,
    );
  }

  /// The frame the tint marks, or null when it is outside the window (the
  /// probe surface for "which frame does the ruler show as current").
  int? tintedFrame() {
    final frame = playhead?.value;
    if (frame == null) {
      return null;
    }
    return frameWindowContains(_visibleWindow(), frame) ? frame : null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // In a window box the canvas begins at the window's origin: the frames
    // are laid where the content has them ([paintAlongTheContent]).
    paintAlongTheContent(
      canvas,
      geometry: geometry,
      axis: axis,
      paint: () => _paintFrames(canvas, size),
    );
  }

  void _paintFrames(Canvas canvas, Size size) {
    final barPaint = Paint()..color = readyBarColor;
    final barStart = extentAcross(axis, size) - readyBarThickness;
    final unreadablePaint = Paint()..color = unreadableBarColor;
    final runs = runsToDraw?.call() ?? readyRuns();
    onPaintedRuns?.call(runs);
    for (final run in runs) {
      final start = timelineFrameEdge(run.startIndex, cellWidth);
      final extent = timelineFrameEdge(run.endIndexExclusive, cellWidth) - start;
      canvas.drawRect(
        rectAlong(
          axis,
          along: (from: start, to: start + extent),
          across: (from: barStart, to: barStart + readyBarThickness),
        ),
        run.unreadable ? unreadablePaint : barPaint,
      );
    }

    final frame = tintedFrame();
    if (frame != null) {
      // The grids' playhead, on the ruler's cell (F-212).
      final (:start, :end) = timelinePlayheadSpan(frame, cellWidth);
      canvas.drawRect(
        rectAlong(
          axis,
          along: (from: start, to: end),
          across: (from: 0, to: extentAcross(axis, size)),
        ),
        Paint()..color = timelinePlayheadWashColor,
      );
    }
  }

  @override
  Object get props => (
    ByIdentity(windowBucket),
    viewportMainExtent,
    // Where the axis ends draws nothing of a strip that draws its window
    // whole: a drag past the end grows it a screen at a time (Q8).
    _drawsItsWindow ? null : renderedFrames,
    ByIdentity(geometry),
    cellWidth,
    axis,
    ByIdentity(playhead),
    // VALUE-compared, not identity: a method tear-off (`session.isCached`)
    // is a fresh object every build but compares EQUAL, so `identical`
    // here would repaint on every unrelated rebuild — the churn that hid
    // in the ruler painters.
    readyRunsIn,
  );
}

/// The overlay, mounted the way both rulers want it: pointer-transparent
/// and on its own raster layer, so its repaints never touch the static
/// strip underneath.
///
/// 🚨ITS [repaintSignal] IS GATED (F-166, 2026-09-26). The signal
/// fires once per frame the prerender lays, and between two strokes it
/// walks the whole cut, nearly every frame of it already green — yet every
/// tick repainted this strip, and a repaint anywhere in the timeline dock
/// throws the dock's still image away. Measured on the real app (cut 301):
/// the overlay repainted every ~0.1 s between strokes, the dock's wait for
/// stillness backed off to its ceiling, and the next stroke then painted
/// the whole timeline on every frame (17–21 ms of raster against 4–5).
/// Each tick now re-reads the runs and asks for a paint only when they
/// differ from the runs last DRAWN — not the runs last read, or a read
/// that no paint followed would leave the screen stale. While a run's clock
/// goes they are read, and drawn, with the film ([tellWithTheFilm]): its
/// playhead repaints the strip then whatever they say.
class TimelineRulerCursorOverlay extends StatefulWidget {
  const TimelineRulerCursorOverlay({
    super.key,
    required this.keyValue,
    required this.playhead,
    required this.repaintSignal,
    required this.windowBucket,
    required this.viewportMainExtent,
    required this.renderedFrames,
    required this.cellWidth,
    required this.readyRunsIn,
    this.axis = Axis.horizontal,
    this.geometry,
  });

  final Axis axis;

  /// The window box the strip is laid in
  /// ([TimelineRulerCursorOverlayPainter.geometry]).
  final TimelineFrameGeometryHandle? geometry;
  final String keyValue;
  final ValueListenable<int?>? playhead;
  final Listenable? repaintSignal;
  final ValueListenable<int> windowBucket;
  final double viewportMainExtent;
  final int renderedFrames;
  final double cellWidth;
  final ReadyRunsIn? readyRunsIn;

  @override
  State<TimelineRulerCursorOverlay> createState() =>
      _TimelineRulerCursorOverlayState();
}

class _TimelineRulerCursorOverlayState
    extends State<TimelineRulerCursorOverlay> {
  late final _ReadyRunsGate _gate = _ReadyRunsGate(() => _painter);
  late TimelineRulerCursorOverlayPainter _painter;
  Widget? _built;

  @override
  void initState() {
    super.initState();
    widget.repaintSignal?.addListener(_readinessMoved);
  }

  @override
  void didUpdateWidget(covariant TimelineRulerCursorOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaintSignal != widget.repaintSignal) {
      oldWidget.repaintSignal?.removeListener(_readinessMoved);
      widget.repaintSignal?.addListener(_readinessMoved);
    }
  }

  void _readinessMoved() => tellWithTheFilm(_recheck);

  void _recheck() {
    if (mounted) {
      _gate.recheck();
    }
  }

  @override
  void dispose() {
    widget.repaintSignal?.removeListener(_readinessMoved);
    _gate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final painter = TimelineRulerCursorOverlayPainter(
      playhead: widget.playhead,
      repaintSignal: _gate,
      windowBucket: widget.windowBucket,
      viewportMainExtent: widget.viewportMainExtent,
      renderedFrames: widget.renderedFrames,
      cellWidth: widget.cellWidth,
      readyRunsIn: widget.readyRunsIn,
      axis: widget.axis,
      geometry: widget.geometry,
      onPaintedRuns: _gate.drew,
      runsToDraw: _gate.runsToDraw,
    );
    // The same strip handed back whole: a new child round the same inputs
    // would lay its layer out and paint it ([TickLayer]), and that paint
    // reads, for a host that rebuilt for something else.
    final built = _built;
    if (built != null && !painter.shouldRepaint(_painter)) {
      return built;
    }
    // Another function is what says the answer may have moved
    // ([ReadyRunsOfTheDocument]): read it anew. A rebuild round the same one
    // has moved the window alone — a zoom step's cell width, a resize — and
    // the window's move asks only what it uncovered past what it knows
    // ([TimelineRulerCursorOverlayPainter._readyRunsKnownOver]).
    //
    // 🔬F-658 (2026-12-09, Surface Pro 11, the user's OP, the conte zoomed
    // a notch at a time): every rebuild read the whole window again, and a
    // zoom step is one — 1.7–2.0% of the UI thread across a step, the most
    // at the lowest zoom, where the window holds the most frames.
    if (built != null && painter.readyRunsIn != _painter.readyRunsIn) {
      _gate.forget();
    }
    _painter = painter;
    return _built = timelineFrameWindowed(
      geometry: widget.geometry,
      axis: widget.axis,
      child: IgnorePointer(
        // What a tick moves, on the one layer every tick rides (I-22 ③).
        // 🚨Drawn live: a pick moves it
        // (a-row-pick-breaks-the-timeline-dock-image, 12-18 —
        // [TickLayer.alwaysLive]).
        child: TickLayer(
          alwaysLive: true,
          child: CustomPaint(
            key: ValueKey<String>(widget.keyValue),
            painter: painter,
          ),
        ),
      ),
    );
  }
}

/// The runs of a [window], read.
typedef _ReadyRunsRead = ({
  ({int startIndex, int endIndexExclusive}) window,
  List<ReadyRun> runs,
});

/// The overlay's [TimelineRulerCursorOverlay.repaintSignal], passed on
/// only when the ready runs the current painter reads differ from the runs
/// it last drew.
///
/// And the runs a paint draws: what is known of the window shown, while
/// nothing that could move it has come — a signal, or a rebuild round
/// another function; another window asks for what it uncovered past what is
/// known ([TimelineRulerCursorOverlayPainter._readyRunsKnownOver]).
class _ReadyRunsGate extends ChangeNotifier {
  _ReadyRunsGate(this._painter);

  final TimelineRulerCursorOverlayPainter Function() _painter;
  List<ReadyRun>? _drawn;

  /// What has been read since the last signal — the windows shown, one
  /// span, as wide as they reached.
  _ReadyRunsRead? _known;

  /// The window last asked for, and what is known of it.
  _ReadyRunsRead? _shown;

  void drew(List<ReadyRun> runs) => _drawn = runs;

  void forget() {
    _known = null;
    _shown = null;
  }

  List<ReadyRun> runsToDraw() {
    final painter = _painter();
    final window = painter._visibleWindow();
    final shown = _shown;
    if (shown != null && shown.window == window) {
      return shown.runs;
    }
    final known = switch (_known) {
      null => (window: window, runs: painter.readyRuns()),
      final known when _spans(known.window, window) => known,
      final known => painter._readyRunsKnownOver(known),
    };
    _known = known;
    final runs = [
      for (final run in known.runs)
        if (run.startIndex < window.endIndexExclusive &&
            window.startIndex < run.endIndexExclusive)
          (
            startIndex: math.max(run.startIndex, window.startIndex),
            endIndexExclusive: math.min(
              run.endIndexExclusive,
              window.endIndexExclusive,
            ),
            unreadable: run.unreadable,
          ),
    ];
    _shown = (window: window, runs: runs);
    return runs;
  }

  /// Whether [outer] holds all of [inner].
  static bool _spans(
    ({int startIndex, int endIndexExclusive}) outer,
    ({int startIndex, int endIndexExclusive}) inner,
  ) =>
      outer.startIndex <= inner.startIndex &&
      inner.endIndexExclusive <= outer.endIndexExclusive;

  void recheck() {
    forget();
    final drawn = _drawn;
    if (drawn != null && listEquals(drawn, runsToDraw())) {
      return;
    }
    notifyListeners();
  }
}
