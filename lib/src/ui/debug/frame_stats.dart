import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, FrameTiming, PlatformDispatcher, Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuCompiles;

import '../../core/stroke_by_the_span.dart';
import '../../core/the_longest.dart';
import '../../core/the_newest_kept.dart';
import '../../native/app_gpu_engine.dart' show appGpuEngineOpen;
import '../../native/screen_texture.dart';
import '../../native/screen_turns.dart' show ScreenWaitsRead;
import '../widgets/static_raster.dart';
import '../widgets/still_raster.dart';
import 'engine_behind.dart';
import 'film_frames.dart';
import 'measurement_mode.dart';
import 'pen_into_the_line.dart';
import 'pointer_clock.dart';
import 'row_picture_steps.dart';
import 'screen_asked.dart';
import 'stroke_steps.dart';
import 'ui_frame_parts.dart';
import 'warm_steps.dart';

/// A screen's finish's parts (`ScreenFinish`) in the order the debug
/// window says them, each by the one name it gives that part — on the
/// FINISH bar, the `went` row and the longest frame's row alike: its
/// queue on the engine's thread, the GPU, hearing so, and the canvas's
/// other pictures.
List<(String, T)> finishPartsNamed<T>({
  required T queued,
  required T polled,
  required T heard,
  required T together,
}) => [
  ('queue', queued),
  ('gpu', polled),
  ('heard', heard),
  ('together', together),
];

/// What a screen's finish went to (`ScreenFinish`), each part's p50 and
/// p95 in milliseconds.
typedef FinishWentMillis = ({
  double queuedP50,
  double queuedP95,
  double polledP50,
  double polledP95,
  double heardP50,
  double heardP95,
  double togetherP50,
  double togetherP95,
});

/// What a region has taken since the debug window was last reset — its
/// images and their megapixels — by its name
/// ([FrameStatsSnapshot.regionsTaken]).
typedef RegionTakenSince = ({String region, int takes, double megapixels});

/// One publication of the frame clock: percentiles over a rolling window,
/// plus the two numbers nobody in this app had ever read.
///
/// Why percentiles and not the max/avg the built-in overlay shows: an
/// average over a rolling window cannot tell a flat cost from a rising
/// one — a series climbing through the window produces the same
/// max/avg ratio as a steady one — and a max is one frame, so it moves
/// for reasons that have nothing to do with the change under test. p50
/// says what the session FEELS like and p95 says how bad the bad frames
/// are; a fix that halves the work moves both, and a fix that only
/// hides a spike moves p95 alone.
///
/// And why a saturating counter is deliberately absent: this program has
/// already been misled once by a metric that could only say "not zero
/// yet" (a jank counter with a 45 ms floor is pinned, so halving the
/// cost reads as no change at all).
@immutable
class FrameStatsSnapshot {
  const FrameStatsSnapshot({
    required this.frames,
    required this.frameMean,
    required this.frameTotals,
    required this.screenMean,
    required this.finishMean,
    required this.screenTotals,
    required this.windowSeconds,
    required this.displayHertz,
    this.film,
    required this.rasterP50,
    required this.rasterP95,
    required this.rasterWorst,
    required this.uiP50,
    required this.uiP95,
    required this.uiWorst,
    required this.latencyP50,
    required this.latencyP95,
    required this.buildWaitP50,
    required this.buildWaitP95,
    required this.rasterWaitP50,
    required this.rasterWaitP95,
    required this.screenUpP50,
    required this.screenUpP95,
    required this.screensUpPerSecond,
    required this.screensBehindPerSecond,
    required this.screenLateP50,
    required this.screenLateMax,
    required this.screenDrawP50,
    required this.screenDrawP95,
    required this.screenFinishP50,
    required this.screenFinishP95,
    required this.screenFinishWent,
    required this.screenShowP50,
    required this.screenShowP95,
    required this.screenPath,
    required this.surfaceWaits,
    required this.screenAsked,
    required this.pointsPerSecond,
    required this.packetsPerSecond,
    required this.pointerP50,
    required this.pointerP95,
    required this.pointerMillisPerSecond,
    required this.stepsPerSecond,
    required this.dabsPerStepP50,
    required this.dabsPerStepWorst,
    required this.strokeHeldP50,
    required this.strokeHeldP95,
    required this.strokeUpP50,
    required this.strokeUpP95,
    required this.strokeAlong,
    required this.firstStep,
    required this.firstUpP50,
    required this.firstUpWorst,
    required this.landing,
    required this.penIntoTheLine,
    required this.warmsPerSecond,
    required this.warmP50,
    required this.warmP95,
    required this.rowPictureP50,
    required this.rowPictureP95,
    required this.rowPicturesSinceBig,
    required this.gpuBehind,
    required this.gpuBehindWorst,
    required this.gpuClocked,
    required this.compiles,
    required this.layerCacheCount,
    required this.layerCacheMegabytes,
    required this.pictureCacheCount,
    required this.pictureCacheMegabytes,
    required this.windowMegabytes,
    required this.devicePixelRatio,
    required this.windowPhysicalWidth,
    required this.windowPhysicalHeight,
    required this.bakedSurfaces,
    required this.bakedMegabytes,
    required this.bakesPerSecond,
    required this.bakesEver,
    required this.bakedMegapixelsEver,
    required this.regionsTaken,
    required this.blockedSurfaces,
    required this.blockedArea,
  });

  /// How many frames the window holds. Zero means the app produced none
  /// — Flutter renders on demand, so an idle app reporting nothing is
  /// not a finding.
  final int frames;

  /// The window's frames on average, part by part, in milliseconds: the
  /// wait for the build, the build, the wait for the raster and the raster
  /// — their sum is the latency's mean, so the debug window's bar of a
  /// frame adds up to its whole (card one-debug-window-shows-everything:
  /// 「every sum shows its parts and the rest」). Means, not medians: the
  /// medians of parts add to no frame's whole.
  final ({double buildWait, double build, double rasterWait, double raster})
  frameMean;

  /// Each frame of the window's latency, in milliseconds, oldest first —
  /// the debug window's graph.
  final List<double> frameTotals;

  /// The engine's screen frames on average, in milliseconds: the draw, the
  /// finish and the show, which add to a frame's way up — null where no
  /// screen put one up.
  final ({double draw, double finish, double show})? screenMean;

  /// What the finishes that said their parts went to, on average, in
  /// milliseconds — and those same finishes' whole, so what the parts do
  /// not name is the rest. Null where no finish said its parts.
  final ({
    double queued,
    double polled,
    double heard,
    double together,
    double whole,
  })?
  finishMean;

  /// Each screen frame's way up, in milliseconds, oldest first — the debug
  /// window's graph.
  final List<double> screenTotals;

  /// Wall span the window covers, from the first frame's vsync to the
  /// last's. [framesPerSecond] divides by it.
  final double windowSeconds;

  /// The refresh rate the platform says the display runs at
  /// (`FlutterView.display`) — zero where there is no view. Beside
  /// [framesPerSecond]: a panel at 120 that is shown 94 frames a second is
  /// missing frames; one the platform runs at 90 is shown no more.
  ///
  /// 🗣️관제 2026-11-23 23:24 (card the-galaxy-tab-canvas-went-slow-on-build-1095):
  /// 「화면 갱신률(120/94)」 — the photographs of 1101 read 94, and no line
  /// said what the display was asked to run at.
  final double displayHertz;

  /// What the frames that showed a playing run's next film frame cost
  /// beside the refresh period ([FilmFrames.over]) — null where none did.
  final FilmFrameTimes? film;

  final double rasterP50;
  final double rasterP95;
  final double rasterWorst;

  final double uiP50;
  final double uiP95;
  final double uiWorst;

  /// `FrameTiming.totalSpan` — vsync to raster-finish, i.e. the whole
  /// pipeline for one frame. THE latency number, and the one this
  /// codebase had no reader for at all.
  ///
  /// It answers a question the other two structurally cannot: Flutter
  /// pipelines, so build and raster can both sit inside budget while the
  /// end-to-end span runs several frames long. That is the shape of
  /// "animation is smooth but the pen feels behind", which is exactly
  /// how the ink-lag report reads.
  final double latencyP50;
  final double latencyP95;

  /// What of [latencyP50] is neither build nor raster: how long a frame
  /// stood before its build began (`FrameTiming.vsyncOverhead`) — the
  /// thread that builds the app's frames busy with something else: pointer
  /// packets ([pointerMillisPerSecond]), a screen's draw told finished and
  /// shown ([screenShowP50]) —, and how long it stood built before its
  /// raster began — the raster thread still on the frame before.
  ///
  /// 🔬Build 1095 on the Galaxy Tab, panning (유저 2026-11-21, card
  /// the-galaxy-tab-canvas-went-slow-on-build-1095): latency p50 30.3 ms
  /// against raster 9.5 and build 2.6 — some 18 ms a frame in neither,
  /// and no line said which of these two it was.
  final double buildWaitP50;
  final double buildWaitP95;
  final double rasterWaitP50;
  final double rasterWaitP95;

  /// The engine's screens — the canvas, the frame grids: how long their
  /// newest frames took from their draw to being put up
  /// (`ScreenTexture.upMicros`), and how many were put up a second.
  ///
  /// None of it is in the three durations above. A screen's frame is
  /// drawn by the engine, on no thread of Flutter's, and put up when the
  /// GPU has finished it: a canvas can stand three frames behind the pen
  /// while build, raster and latency all read inside budget. 🗣️유저
  /// 2026-11-21, a Galaxy Tab out of reach (card
  /// the-galaxy-tab-canvas-went-slow-on-build-1095): 「팬이나 줌이나
  /// 스트로크가 너무 느려졋어」, and no line here said whose frames were
  /// slow.
  ///
  /// ⚠️The percentiles are over the screens' own newest frames, not over
  /// this window's: with no screen drawing they are what the last ones
  /// took. The rate is a slope over the interval since the last
  /// publication, as [bakesPerSecond] is.
  final double screenUpP50;
  final double screenUpP95;
  final double screensUpPerSecond;

  /// How many of the frames put up a second went up with a newer one asked
  /// for meanwhile (`ScreenTexture.upsBehindCounted`): near
  /// [screensUpPerSecond], the screens are what holds the picture back;
  /// near none, they put up all that was asked of them.
  final double screensBehindPerSecond;

  /// How many frames of the app's after the one that asked for it the
  /// screens' newest frames were first laid ([ScreenFramesLate]):
  /// its p50 and the most — 0 where the frame that asked showed it.
  final int screenLateP50;
  final int screenLateMax;

  /// [screenUpP50] part by part (`ScreenUp`): the draw, the GPU finishing
  /// the frame and this isolate hearing so, and the show. The draw and
  /// the show are on the thread that builds the app's frames, and wait
  /// for nothing there. The show hands Flutter a texture id and copies
  /// nothing, on every platform.
  final double screenDrawP50;
  final double screenDrawP95;
  final double screenFinishP50;
  final double screenFinishP95;

  /// [screenFinishP50]'s parts (`ScreenFinish`), each its p50 and p95
  /// over the frames that said them — null where none did.
  final FinishWentMillis? screenFinishWent;
  final double screenShowP50;
  final double screenShowP95;

  /// `ScreenTexture.path`: the way the newest screen reaches Flutter's
  /// screen, and why it was refused where it was — empty where none has
  /// been opened.
  final String screenPath;

  /// What the screens waited for a buffer Flutter can no longer read, since
  /// the app opened (`ScreenTurns`): how many waits and how long in all,
  /// how many ended by the bound instead of the GPU's word, how many times
  /// a screen's word was cut off — and the word now: told, cut, or none
  /// heard (an engine without 0007, every platform but Android's).
  final ScreenWaitsRead surfaceWaits;

  /// What the newest show of a canvas's screen asked of the engine
  /// (`ScreenAsked.last`): the texels [screenFinishP50] was spent on, and
  /// in which mode. Null till a screen is shown.
  final ScreenAsk? screenAsked;

  /// The pointer packets the platform handed over (`PointerClock`): the
  /// points and the packets a second, how long a packet took to be dealt
  /// with, and how many milliseconds of each second went to them — on the
  /// thread that builds the app's frames, between its frames.
  final double pointsPerSecond;
  final double packetsPerSecond;
  final double pointerP50;
  final double pointerP95;
  final double pointerMillisPerSecond;

  /// A stroke's steps (`StrokeSteps`): how many went out a second, the
  /// dabs each carried, how long the first of a step's dabs was held for
  /// it, and how long from that dab to the frame that showed the step up.
  ///
  /// 🗣️유저 2026-11-23 (build 1101, a Galaxy Tab): 「그을수록 같은선안에서
  /// 점점 느려지고 … 선떼고 5초뒤에 그은게 한번에 나오는정도」 — and no line here
  /// said how far behind the pen the stroke stood. ⚠️The dabs, the held
  /// and the up are over the newest steps, not this window's frames: with
  /// no stroke drawn they are the last one's.
  final double stepsPerSecond;
  final int dabsPerStepP50;
  final int dabsPerStepWorst;
  final double strokeHeldP50;
  final double strokeHeldP95;
  final double strokeUpP50;
  final double strokeUpP95;

  /// The newest stroke's steps' up ([strokeUpP50]'s) along it
  /// (`StrokeSteps.newestStrokeUpMicros`): the p50 over its first third and
  /// over its last, and how many steps it took — null under three. A
  /// stroke whose steps come later as it goes on reads later last.
  final ({double first, double last, int steps})? strokeAlong;

  /// A stroke's first step and its landing, apart (`StrokeSteps`): the
  /// newest stroke's first step told whole, how long from the press to the
  /// frame that showed it up over the strokes kept, and the newest landing
  /// — null till one is.
  ///
  /// 🗣️H67 (card the-start-of-every-stroke-stalls-on-the-galaxy-tab): the
  /// start of every stroke stalls, then draws, zoomed past 100% too — and
  /// the lines above ask one step of a stroke's hundreds.
  final FirstStep? firstStep;
  final double firstUpP50;
  final double firstUpWorst;
  final Landing? landing;

  /// The times the newest stroke's pen samples went into its line
  /// ([PenIntoTheLine]) — null till one went in since a press.
  ///
  /// 🐞검증/서피스 2026-12-03 (card every-path-takes-every-point-the-os-saw):
  /// a mouse's line still looped at its first bend, and nothing said
  /// whether the line was handed its samples bunched in time.
  final PenIntoTheLineSaid? penIntoTheLine;

  /// The playback warmer's pictures made a second, and how long each of
  /// the newest took from the ask to its landing ([WarmSteps]) — a frame's
  /// picture made slower than the frame lasts leaves a run behind it.
  ///
  /// 🗣️H74 (card cut-346-plays-with-frames-missing-on-the-galaxy-tab): a
  /// Galaxy Tab played a cut with frames missing once a transformed row
  /// was shown, and no line here said whether for room or for pace.
  /// ⚠️Over the newest pictures, not this window's frames: with nothing
  /// warmed they are the last ones'.
  final double warmsPerSecond;
  final double warmP50;
  final double warmP95;

  /// How long each of a big row's newest pictures took from the ask to its
  /// landing, and what came of them since a row last stood big
  /// ([RowPictureSteps]) — its making, and the rest of the wait for them.
  ///
  /// 🗣️F-639 ① (유저 2026-12-03): 「처음 펼칠 때 그림이 늦게 따라옴」.
  /// ⚠️Over the newest pictures, not this window's frames.
  final double rowPictureP50;
  final double rowPictureP95;
  final RowPicturesSinceBig? rowPicturesSinceBig;

  /// The submits of the app's engine the GPU had not said it finished, as
  /// of the device's last poll (`GpuEngine.submitsBehind`): as this window
  /// was published, and the most read at a frame built since the last
  /// publication — null where no engine is open. Steps piling up on the
  /// GPU climb here while every duration above reads inside budget.
  final int? gpuBehind;
  final int? gpuBehindWorst;

  /// Whether the engine's device stamps a submit's GPU time
  /// (`GpuEngine.clocked`) — what the stage lines' GPU column is read by;
  /// null where no engine is open.
  final bool? gpuClocked;

  /// What the engine's compiler made since it opened (`GpuEngine.compiles`)
  /// — null where no engine is open.
  final GpuCompiles? compiles;


  /// The engine's retained-raster accounting, and the reason this class
  /// exists.
  ///
  /// A `RepaintBoundary` stops a subtree from being re-RECORDED on the
  /// UI thread. It does NOT stop the raster thread from re-executing
  /// that subtree's display list every frame — the pixels survive
  /// between frames only if the engine's raster cache is holding them.
  /// Nothing in Dart can observe that except these four numbers, so
  /// "did the boundary buy us anything" was until now unanswerable, and
  /// the whole retained-UI program turns on the answer.
  ///
  /// Read them like this: counts climbing to a small stable number while
  /// the megabytes sit at roughly (surface area x 4 bytes) means the
  /// engine IS holding pictures across frames. Counts pinned at zero
  /// while raster time stays high means every frame is being redrawn
  /// from scratch and caching has to be done by hand.
  final int layerCacheCount;
  final double layerCacheMegabytes;

  /// ⚠️These two used to report the app's cacheable population MINUS the
  /// four artwork pictures, which carried `willChange: true` and so never
  /// entered the cache at all. R11 retired those hints (R12 put two back
  /// for a few hours, R13 retired them again the same day with the cause
  /// measured — see `canvas_layer_stack_view.dart`), so the artwork can
  /// enter: **a RISE here is the expected reading, not a leak.**
  ///
  /// It is also the only route from Dart to observe whether the artwork
  /// actually did enter, which makes a Windows before/after reading the
  /// cheap positive confirmation that the retirement did what it claims
  /// (the history is in `canvas_layer_stack_view.dart`). ⛔Impeller holds
  /// no picture cache, so on mobile these do not move.
  final int pictureCacheCount;
  final double pictureCacheMegabytes;

  /// What one window-sized RGBA surface costs, so a cache total has
  /// something to be divided by. Without it, "495 MB" is unreadable.
  final double windowMegabytes;

  /// The view's scale factor and its size in DEVICE pixels.
  ///
  /// 🚨 The missing denominator behind the missing denominator. Every
  /// estimate this program has made about a cache entry is of the form
  /// `bounds × dpr²` — and the dpr was never measured once. A whole round
  /// of arithmetic ran parameterised by a number nobody had read, and the
  /// one time it was back-solved out of a byte total it came to 1.38,
  /// which is not a scale factor Windows offers.
  ///
  /// Printed as the raw triple rather than the derived logical size so it
  /// stays legible when the two disagree: a display list recorded at
  /// LOGICAL size and an entry allocated at DEVICE size differ by exactly
  /// this factor, and telling those two apart is the whole job.
  final double devicePixelRatio;
  final double windowPhysicalWidth;
  final double windowPhysicalHeight;

  /// What OUR baked panels cost, which the engine's counters above will
  /// never show — a `StaticRaster` bake and a `StillRaster` region's still
  /// image are ordinary `ui.Image`s the app holds, not cache entries.
  ///
  /// Qt warns about exactly our usage for the identical mechanism
  /// (`layer.enabled`: `w × h × 4` per layer, batching lost, "a scene
  /// with many layered items may have performance problems"), and we
  /// install bakes on blanket funnels so a new panel gets one for free.
  /// A default whose price is invisible is a default that gets abused.
  final int bakedSurfaces;
  final double bakedMegabytes;

  /// Bakes per second across every surface.
  ///
  /// This is the number that says the fix is not working: a baked panel
  /// should re-bake when it CHANGES, so a few per second is a person
  /// editing and sixty is a panel re-baking on the pointer. Blender gets
  /// this for free — its `do_draw` tag is set by named notifiers, so
  /// "who dirtied this region and why" is auditable. Ours is implicit in
  /// whether Flutter ran `paint()`, so the rate is the most we can say.
  final double bakesPerSecond;

  /// Bakes taken since the app started, and the megapixels of the regions'
  /// images among them ([StillRaster.censusBytesTaken]) — totals, so two
  /// readings apart say what the work between them retook, where
  /// [bakesPerSecond] says only what the moment of reading did (🔬검증/서피스
  /// 12-12 02:11, card F-656: 0.0/s in all 47 records, each read once the
  /// hand had settled).
  final int bakesEver;
  final double bakedMegapixelsEver;

  /// What each region has taken since the window was last reset
  /// ([FrameStats.reset]), by its name, most megapixels first, the regions
  /// that took none left out ([StillRaster.censusTakenByRegion]): a reset,
  /// the work, and the window names whose images the work retook, where
  /// [bakedMegapixelsEver] sums them since the app started (🔬검증/서피스
  /// 12-12 11:5x, card F-656). Since a reset, not since the start, as the
  /// row tells the first of them alone — ↩️since the start the first were
  /// the regions the opening took, and the work's few lay under them.
  final List<RegionTakenSince> regionsTaken;

  /// Surfaces painting through for a reason that could be fixed, and the
  /// screen area they cover in logical px².
  ///
  /// 🚨 A blocked panel is pixel-identical to a free one, so this is the
  /// only thing that reports it without turning a debug mode on. It was
  /// missing, and three panels went a whole round paying full price.
  final int blockedSurfaces;
  final double blockedArea;

  double get framesPerSecond => windowSeconds <= 0 ? 0 : frames / windowSeconds;

  @override
  String toString() =>
      'FrameStatsSnapshot(frames: $frames, raster p50 $rasterP50 '
      'p95 $rasterP95, ui p50 $uiP50 p95 $uiP95, latency p50 $latencyP50 '
      'p95 $latencyP95, layerCache $layerCacheCount, '
      'pictureCache $pictureCacheCount)';
}

/// The app's frame-clock recorder (Settings ▸ Frame Stats).
///
/// The fourth measurement switch, and the one that reads the numbers the
/// built-in overlay does not have. The overlay is the engine's own and
/// shows max/avg of two durations; this shows percentiles of three —
/// raster, UI, and END-TO-END LATENCY — plus the raster cache counts.
///
/// It is also the honest instrument in a way the overlay cannot be: the
/// overlay is two full-width bar graphs that change every single frame,
/// composited into the very scene whose raster time it reports, so it is
/// inside its own number. This draws a column of text at 4 Hz behind a
/// repaint boundary. When the two disagree, believe this one.
///
/// Registration lives in `main()` and NOT in the merged
/// `ListenableBuilder` around `MaterialApp` — that builder re-runs
/// whenever the accent colour changes, and registering there would add a
/// duplicate callback each time.
abstract final class FrameStats {
  /// How many frames the rolling window keeps. 240 is about four seconds
  /// at 60 Hz and two at 120 — long enough that p95 means something,
  /// short enough that the window still tracks what the hand is doing
  /// rather than averaging over a whole session.
  @visibleForTesting
  static const int windowFrames = 240;

  /// How often the readout republishes. Deliberately slow: the point of
  /// this instrument is to not be part of what it measures, and a
  /// readout that rebuilds every frame is the mistake the built-in
  /// overlay makes. Four times a second is faster than anyone can read
  /// and slower than anything it could perturb.
  ///
  /// The clock for it is the FRAME timestamps, not a `Timer` — an
  /// instrument that wakes on its own schedule manufactures frames when
  /// the app would otherwise be asleep, and manufacturing frames is the
  /// exact thing under investigation. Driving off the frames means the
  /// readout moves only while something is already moving, and an idle
  /// app leaves the last window on screen to be read.
  @visibleForTesting
  static const Duration publishInterval = Duration(milliseconds: 250);

  /// The published window. Null until enough frames have arrived.
  static final ValueNotifier<FrameStatsSnapshot?> latest =
      ValueNotifier<FrameStatsSnapshot?>(null);

  /// The bake counter at the previous publication, so the rate is a
  /// slope. −1 means "no previous reading", which reports 0 rather than
  /// a spike made of the whole session's history.
  ///
  /// 🚨 Paired with the frame timestamp it was read at, because a slope
  /// needs BOTH ends of the same interval. The first version of this
  /// divided a delta accumulated since the last publish (250 ms) by the
  /// whole window's wall span (240 frames — seconds), which under-reports
  /// by the ratio between them: more than 20x once the window is full.
  /// An instrument that answers "0.0/s" whatever is happening is worse
  /// than no instrument, because it gets believed.
  static int _lastCaptureTotal = -1;
  static int? _lastCaptureVsync;

  /// What the screens and the pointer clock had counted at the previous
  /// publication — read at [_lastCaptureVsync], as the bakes' total is —,
  /// and null where there is none before.
  static ({
    int ups,
    int upsBehind,
    int packets,
    int points,
    int pointerMicros,
    int steps,
    int pictures,
  })?
  _lastCounted;

  /// The most submits behind read at a frame built since the last
  /// publication ([FrameStatsSnapshot.gpuBehindWorst]) — null till one is.
  static int? _behindWorst;

  static final List<FrameTiming> _window = <FrameTiming>[];
  static bool _installed = false;
  static int? _lastPublishedVsync;

  /// How many times [install] actually registered. The guard it proves
  /// is the one this app has been bitten by before: a callback added
  /// from a widget `build` stacks a fresh copy on every rebuild, and a
  /// duplicated timings callback would count every frame twice.
  @visibleForTesting
  static int debugRegistrations = 0;

  /// Registers the timings callback exactly once. Call from `main()`
  /// before `runApp`.
  ///
  /// The callback stays registered for the process lifetime even while
  /// the switch is off — `addTimingsCallback` costs one list append per
  /// frame batch on the engine side, and the alternative (adding and
  /// removing it on toggle) risks the classic double-register. The
  /// gating is on ACCUMULATION instead, one bool per batch.
  static void install() {
    if (_installed) {
      return;
    }
    _installed = true;
    debugRegistrations += 1;
    SchedulerBinding.instance.addTimingsCallback(_record);
    // At each frame built, not at each batch of timings: a release build
    // hands those over a few times a second.
    SchedulerBinding.instance.addPersistentFrameCallback((_) {
      StrokeByTheSpan.did(StrokeDid.frames);
      if (MeasurementMode.debugWindow.value) {
        _readBehind();
      }
    });
    MeasurementMode.debugWindow.addListener(_onEnabledChanged);
    _onEnabledChanged();
  }

  static void _onEnabledChanged() {
    if (!MeasurementMode.debugWindow.value) {
      reset();
    }
  }

  static void _record(List<FrameTiming> timings) {
    _tellTheLongest(timings);
    if (!MeasurementMode.debugWindow.value || timings.isEmpty) {
      return;
    }
    debugFeed(timings);
    final now = _window.last.timestampInMicroseconds(FramePhase.vsyncStart);
    final since = _lastPublishedVsync;
    if (since == null || now - since >= publishInterval.inMicroseconds) {
      _lastPublishedVsync = now;
      publish();
    }
  }

  /// Recomputes [latest] from the current window. The publish timer
  /// calls this; tests call it directly.
  @visibleForTesting
  static void publish() {
    latest.value = _window.isEmpty ? null : _summarize(_window);
  }

  /// Drives the real callback body, for tests: window, throttle and
  /// publish together. [debugFeed] fills the window without publishing;
  /// this is the whole path the engine takes.
  @visibleForTesting
  static void debugRecord(List<FrameTiming> timings) => _record(timings);

  /// Feeds synthetic frames, for tests. Bypasses the enable switch so a
  /// test does not have to flip global state to exercise the maths.
  @visibleForTesting
  static void debugFeed(List<FrameTiming> timings) {
    _window.addAll(timings);
    cutToTheNewest(_window, windowFrames);
  }

  /// Test hygiene: empties the window and unpublishes. Does NOT
  /// unregister the callback — installation is once per process by
  /// contract, and a test that could undo it would let the next test
  /// double-register. The debug window's reset begins its window again
  /// by it too.
  static void reset() {
    _window.clear();
    _regionsAtReset = StillRaster.censusTakenByRegion;
    FilmFrames.reset();
    _lastPublishedVsync = null;
    // The slope's previous reading has to go too. Leaving it behind
    // makes the next publish subtract a total from another session (or
    // another test) and report a rate that never happened.
    _lastCaptureTotal = -1;
    _lastCaptureVsync = null;
    _lastCounted = null;
    _behindWorst = null;
    PointerClock.forget();
    StrokeSteps.forget();
    WarmSteps.forget();
    RowPictureSteps.forget();
    PenIntoTheLine.forget();
    latest.value = null;
  }

  /// What each region had taken when the window was last reset.
  static Map<String, RegionTaken> _regionsAtReset = const {};

  /// [StillRaster.censusTakenByRegion] since [reset], most megapixels
  /// first.
  static List<RegionTakenSince> _regionsTaken() => [
    for (final MapEntry(key: region, value: (:takes, :bytes))
        in StillRaster.censusTakenByRegion.entries)
      if (_regionsAtReset[region] case final at
          when takes > (at?.takes ?? 0))
        (
          region: region,
          takes: takes - (at?.takes ?? 0),
          megapixels: (bytes - (at?.bytes ?? 0)) / 4 / 1e6,
        ),
  ]..sort((a, b) => b.megapixels.compareTo(a.megapixels));

  /// One window-sized RGBA surface, in megabytes.
  ///
  /// 🚨 The yardstick the cache line was missing. `picture cache 16 /
  /// 495.3 MB` read as an alarm for a while; it is ~31 MB an entry, and a
  /// maximised window on a 4K display at 150% has a client area of about
  /// 8.0 Mpx = 30.6 MB. One entry per viewport, which is the least
  /// surprising thing a picture cache could be doing. The panic came from
  /// dividing by a number nobody had.
  static double _windowMegabytes() {
    final size = _viewPhysicalSize();
    return size.width * size.height * 4 / 1024 / 1024;
  }

  /// The view's device-pixel size, or zero when there is no implicit view
  /// (headless tests). Zero reads as "not measured" everywhere it lands.
  static Size _viewPhysicalSize() =>
      PlatformDispatcher.instance.implicitView?.physicalSize ?? Size.zero;

  /// RAW on purpose: this readout is labelled "view dpr" and reports the
  /// display itself. Geometry reads the EFFECTIVE ratio instead (view ×
  /// UI scale — see `EffectiveDevicePixelRatio`), and this static
  /// recorder has no context to reach that from anyway.
  static double _devicePixelRatio() =>
      PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 0;

  static double _displayHertz() =>
      PlatformDispatcher.instance.implicitView?.display.refreshRate ?? 0;

  /// The submits behind now ([EngineBehind]), kept where the most since the
  /// last publication ([_behindWorst]) — null where no engine is open.
  static int? _readBehind() {
    final behind = EngineBehind.now;
    if (behind != null && behind > (_behindWorst ?? -1)) {
      _behindWorst = behind;
    }
    if (behind != null && behind > 0) {
      behindMost.tell(
        behind,
        () => (
          atMicros: DateTime.now().microsecondsSinceEpoch,
          submits: EngineBehind.submits,
        ),
      );
    }
    return behind;
  }

  /// 🔬The most submits the engine was behind at a frame built since the
  /// longest were last forgotten ([forgetTheLongest]) — [TheLongest]'s
  /// `micros` its count —, when, and what the engine said of its submits
  /// then ([EngineBehind.submits]): whose they were.
  ///
  /// 🗣️관제 2026-12-01 (card a-transform-drag-over-folder-rows-draws-a-
  /// frame-in-a-third-of-a-second): 🔬a Surface Pro 11 read 「GPU behind
  /// max 7」 on the first drag of a transform and never after, and the
  /// figure names no submit — 「최악값이 새로 서는 순간 engine
  /// .unfinishedSubmits 를 한 번 찍어 디버그 창 한 줄」.
  static final TheLongest<({int atMicros, String submits})> behindMost =
      TheLongest(1);

  /// 🔬The frames Flutter took the longest to raster since the longest
  /// were last forgotten ([forgetTheLongest]), the longest first — each
  /// with when its raster began, in microseconds since 1970, and what
  /// its build took. Kept of every frame, the debug window shown or not
  /// ([ScreenTexture.longestUps] has why): a stall of the thread that
  /// draws the screen is one of these, and the screens' longest beside
  /// it say whether the GPU was at the engine's work then.
  static final TheLongest<({int atMicros, int buildMicros})> longestRasters =
      TheLongest(ScreenTexture.longestKept);

  /// 🔬The frames whose build took the longest since the longest were last
  /// forgotten ([forgetTheLongest]), the longest first — each with when its
  /// build began, in microseconds since 1970. Kept of every frame, the
  /// debug window shown or not, as [longestRasters] are. A frame's build is
  /// the part of it the UI's thread does — its animations, build, layout,
  /// paint and the scene handed on (`FrameTiming.buildDuration`); what runs
  /// once the scene has gone (post-frame callbacks) and an event dealt with
  /// between frames are in no frame's build.
  ///
  /// 🔬브러시/렌더링 2026-12-08 (card F-656, 유저 「언두하고 다음 스트로크가
  /// 멈칫」): a step through the test VM put an undo's work on the UI's
  /// thread at 40–130 ms and a tool change's at 40–330 (debug JIT), and a
  /// Surface run on a copy of the user's file read nothing of it — this
  /// window said rasters and screens, and the UI's thread held up is
  /// neither.
  static final TheLongest<({int atMicros})> longestBuilds = TheLongest(
    ScreenTexture.longestKept,
  );

  static void _tellTheLongest(List<FrameTiming> timings) {
    for (final timing in timings) {
      StrokeByTheSpan.didAt(
        StrokeDid.rasters,
        _onTheWallClock(
          timing.timestampInMicroseconds(FramePhase.rasterFinish),
        ),
      );
      longestBuilds.tell(
        timing.buildDuration.inMicroseconds,
        () => (
          atMicros: _onTheWallClock(
            timing.timestampInMicroseconds(FramePhase.buildStart),
          ),
        ),
      );
      longestRasters.tell(
        timing.rasterDuration.inMicroseconds,
        () => (
          atMicros: _onTheWallClock(
            timing.timestampInMicroseconds(FramePhase.rasterStart),
          ),
          buildMicros: timing.buildDuration.inMicroseconds,
        ),
      );
    }
  }

  /// [stamp] — a frame's, on the clock [Timeline.now] reads — in
  /// microseconds since 1970.
  static int _onTheWallClock(int stamp) =>
      DateTime.now().microsecondsSinceEpoch - (Timeline.now - stamp);

  /// The longest forgotten — the pointer's waits
  /// ([PointerClock.longestWaits]), Flutter's frames ([longestBuilds],
  /// [longestRasters]), the screens' ([ScreenTexture.longestUps]) and the
  /// most the engine was behind ([behindMost]): the debug window's reset,
  /// and no other — ⚠️not [reset], which the window shut calls too, and
  /// they are read with the window opened after what they are of.
  static void forgetTheLongest() {
    PointerClock.longestWaits.forget();
    longestBuilds.forget();
    UiFrameClock.longest.forget();
    longestRasters.forget();
    ScreenTexture.longestUps.forget();
    behindMost.forget();
  }

  static FrameStatsSnapshot _summarize(List<FrameTiming> window) {
    // A figure of each of the window's frames, in microseconds, sorted for
    // its percentiles.
    List<int> sorted(int Function(FrameTiming timing) micros) =>
        [for (final timing in window) micros(timing)]..sort();
    final raster = sorted((timing) => timing.rasterDuration.inMicroseconds);
    final ui = sorted((timing) => timing.buildDuration.inMicroseconds);
    final latency = sorted((timing) => timing.totalSpan.inMicroseconds);
    final buildWait = sorted((timing) => timing.vsyncOverhead.inMicroseconds);
    final rasterWait = sorted(
      (timing) =>
          timing.timestampInMicroseconds(FramePhase.rasterStart) -
          timing.timestampInMicroseconds(FramePhase.buildFinish),
    );

    // The window's wall span, taken from the frame timestamps rather
    // than a clock read: they share one epoch, and using them keeps the
    // fps figure honest when frames arrive in a batch.
    final firstVsync = window.first.timestampInMicroseconds(
      FramePhase.vsyncStart,
    );
    final lastVsync = window.last.timestampInMicroseconds(
      FramePhase.vsyncStart,
    );
    final spanSeconds = window.length < 2
        ? 0.0
        : (lastVsync - firstVsync) / Duration.microsecondsPerSecond;

    // The cache figures are a level, not a duration: the last frame's
    // reading is the current state of the cache, so averaging them
    // would blur a cache that is filling into one that is half full.
    final last = window.last;

    // Bakes are a COUNTER, so the useful reading is its slope — the
    // delta between two readings over the time between those same two
    // readings. Both ends come from frame timestamps, the same epoch the
    // fps figure uses, so bakes/s approaching fps still means a surface
    // is re-baking on the pointer instead of on a change.
    //
    // A dock region's still image is a bake too (2026-09-25): on Impeller
    // it is the only kind there is, so leaving it out would read 0/s on
    // exactly the engine the regions work on.
    final captures = StaticRaster.censusCaptures + StillRaster.censusCaptures;
    final bakedBytes = StaticRaster.censusBytes + StillRaster.censusBytes;
    final previousTotal = _lastCaptureTotal;
    final previousVsync = _lastCaptureVsync;
    _lastCaptureTotal = captures;
    _lastCaptureVsync = lastVsync;
    final rateSeconds = previousVsync == null
        ? 0.0
        : (lastVsync - previousVsync) / Duration.microsecondsPerSecond;
    final bakesPerSecond = previousTotal < 0 || rateSeconds <= 0
        ? 0.0
        : (captures - previousTotal) / rateSeconds;

    final ups = ScreenTexture.upMicros;
    final late = [...ScreenFramesLate.newest]..sort();
    final upWholes = [for (final up in ups) up.draw + up.finish + up.show]
      ..sort();
    final upDraws = [for (final up in ups) up.draw]..sort();
    final upFinishes = [for (final up in ups) up.finish]..sort();
    final upShows = [for (final up in ups) up.show]..sort();
    final wents = [for (final up in ups) ?up.went];
    List<int> partOf(int Function(ScreenFinish went) part) =>
        [for (final went in wents) part(went)]..sort();
    final engine = appGpuEngineOpen.value;
    final compiles = engine?.compiles;
    final packets = [...PointerClock.packetMicros]..sort();
    final dabs = [...StrokeSteps.dabsKept]..sort();
    final held = [...StrokeSteps.heldMicros]..sort();
    final strokeUps = [...StrokeSteps.upMicros]..sort();
    final warms = [...WarmSteps.madeMicros]..sort();
    final rowPictures = [...RowPictureSteps.madeMicros]..sort();
    final firstUps = [...StrokeSteps.firstUpMicros]..sort();
    final behind = _readBehind();
    final behindWorst = _behindWorst;
    _behindWorst = null;

    // Counters all, read as the bakes' total is: each one's slope over the
    // interval since the last publication.
    final counted = (
      ups: ScreenTexture.upsCounted,
      upsBehind: ScreenTexture.upsBehindCounted,
      packets: PointerClock.packetsCounted,
      points: PointerClock.pointsCounted,
      pointerMicros: PointerClock.microsCounted,
      steps: StrokeSteps.stepsCounted,
      pictures: WarmSteps.picturesCounted,
    );
    final before = _lastCounted;
    _lastCounted = counted;
    double aSecond(int now, int? then) =>
        then == null || rateSeconds <= 0 ? 0.0 : (now - then) / rateSeconds;

    double mean(Iterable<int> micros) => micros.isEmpty
        ? 0
        : micros.fold(0, (sum, each) => sum + each) / micros.length / 1000;
    return FrameStatsSnapshot(
      frames: window.length,
      frameMean: (
        buildWait: mean(buildWait),
        build: mean(ui),
        rasterWait: mean(rasterWait),
        raster: mean(raster),
      ),
      frameTotals: [
        for (final timing in window) timing.totalSpan.inMicroseconds / 1000,
      ],
      screenMean: ups.isEmpty
          ? null
          : (
              draw: mean(upDraws),
              finish: mean(upFinishes),
              show: mean(upShows),
            ),
      finishMean: wents.isEmpty
          ? null
          : (
              queued: mean(partOf((went) => went.queued)),
              polled: mean(partOf((went) => went.polled)),
              heard: mean(partOf((went) => went.heard)),
              together: mean(partOf((went) => went.together)),
              whole: mean([
                for (final up in ups)
                  if (up.went != null) up.finish,
              ]),
            ),
      screenTotals: [
        for (final up in ups) (up.draw + up.finish + up.show) / 1000,
      ],
      windowSeconds: spanSeconds,
      displayHertz: _displayHertz(),
      film: FilmFrames.over(window, hertz: _displayHertz()),
      rasterP50: percentileMillis(raster, 0.50),
      rasterP95: percentileMillis(raster, 0.95),
      rasterWorst: percentileMillis(raster, 1.0),
      uiP50: percentileMillis(ui, 0.50),
      uiP95: percentileMillis(ui, 0.95),
      uiWorst: percentileMillis(ui, 1.0),
      latencyP50: percentileMillis(latency, 0.50),
      latencyP95: percentileMillis(latency, 0.95),
      buildWaitP50: percentileMillis(buildWait, 0.50),
      buildWaitP95: percentileMillis(buildWait, 0.95),
      rasterWaitP50: percentileMillis(rasterWait, 0.50),
      rasterWaitP95: percentileMillis(rasterWait, 0.95),
      screenUpP50: percentileMillis(upWholes, 0.50),
      screenUpP95: percentileMillis(upWholes, 0.95),
      screensUpPerSecond: aSecond(counted.ups, before?.ups),
      screensBehindPerSecond: aSecond(counted.upsBehind, before?.upsBehind),
      screenLateP50: _ranked(late, 0.50),
      screenLateMax: late.isEmpty ? 0 : late.last,
      screenDrawP50: percentileMillis(upDraws, 0.50),
      screenDrawP95: percentileMillis(upDraws, 0.95),
      screenFinishP50: percentileMillis(upFinishes, 0.50),
      screenFinishP95: percentileMillis(upFinishes, 0.95),
      screenFinishWent: wents.isEmpty
          ? null
          : _finishWentOf(
              queued: partOf((went) => went.queued),
              polled: partOf((went) => went.polled),
              heard: partOf((went) => went.heard),
              together: partOf((went) => went.together),
            ),
      screenShowP50: percentileMillis(upShows, 0.50),
      screenShowP95: percentileMillis(upShows, 0.95),
      screenPath: ScreenTexture.path,
      surfaceWaits: ScreenTexture.surfaceWaits.read,
      screenAsked: ScreenAsked.last,
      pointsPerSecond: aSecond(counted.points, before?.points),
      packetsPerSecond: aSecond(counted.packets, before?.packets),
      pointerP50: percentileMillis(packets, 0.50),
      pointerP95: percentileMillis(packets, 0.95),
      pointerMillisPerSecond:
          aSecond(counted.pointerMicros, before?.pointerMicros) / 1000,
      stepsPerSecond: aSecond(counted.steps, before?.steps),
      dabsPerStepP50: _ranked(dabs, 0.50),
      dabsPerStepWorst: _ranked(dabs, 1.0),
      strokeHeldP50: percentileMillis(held, 0.50),
      strokeHeldP95: percentileMillis(held, 0.95),
      strokeUpP50: percentileMillis(strokeUps, 0.50),
      strokeUpP95: percentileMillis(strokeUps, 0.95),
      strokeAlong: _alongTheStroke(StrokeSteps.newestStrokeUpMicros),
      firstStep: StrokeSteps.firstStep,
      firstUpP50: percentileMillis(firstUps, 0.50),
      firstUpWorst: percentileMillis(firstUps, 1.0),
      landing: StrokeSteps.landing,
      penIntoTheLine: PenIntoTheLine.newest,
      warmsPerSecond: aSecond(counted.pictures, before?.pictures),
      warmP50: percentileMillis(warms, 0.50),
      warmP95: percentileMillis(warms, 0.95),
      rowPictureP50: percentileMillis(rowPictures, 0.50),
      rowPictureP95: percentileMillis(rowPictures, 0.95),
      rowPicturesSinceBig: RowPictureSteps.sinceBig,
      gpuBehind: behind,
      gpuBehindWorst: behindWorst,
      gpuClocked: engine?.clocked,
      compiles: compiles,
      layerCacheCount: last.layerCacheCount,
      layerCacheMegabytes: last.layerCacheMegabytes,
      pictureCacheCount: last.pictureCacheCount,
      pictureCacheMegabytes: last.pictureCacheMegabytes,
      windowMegabytes: _windowMegabytes(),
      devicePixelRatio: _devicePixelRatio(),
      windowPhysicalWidth: _viewPhysicalSize().width,
      windowPhysicalHeight: _viewPhysicalSize().height,
      bakedSurfaces: StaticRaster.census.length + StillRaster.census.length,
      bakedMegabytes: bakedBytes / 1024.0 / 1024.0,
      bakesPerSecond: bakesPerSecond,
      bakesEver: captures,
      bakedMegapixelsEver: StillRaster.censusBytesTaken / 4 / 1e6,
      regionsTaken: _regionsTaken(),
      blockedSurfaces: StaticRaster.censusAvoidableCost.$1,
      blockedArea: StaticRaster.censusAvoidableCost.$2,
    );
  }

  /// Nearest-rank percentile over a SORTED list of microseconds, in
  /// milliseconds. Same index arithmetic the brush lab already uses, so
  /// numbers from the two instruments can be compared directly.
  /// [FrameStatsSnapshot.strokeAlong] of [ups], a stroke's in order.
  static ({double first, double last, int steps})? _alongTheStroke(
    List<int> ups,
  ) {
    final third = ups.length ~/ 3;
    if (third == 0) {
      return null;
    }
    double p50Of(Iterable<int> part) =>
        percentileMillis([...part]..sort(), 0.50);
    return (
      first: p50Of(ups.take(third)),
      last: p50Of(ups.skip(ups.length - third)),
      steps: ups.length,
    );
  }

  /// The p50 and p95 of each part of a finish, sorted.
  static FinishWentMillis _finishWentOf({
    required List<int> queued,
    required List<int> polled,
    required List<int> heard,
    required List<int> together,
  }) => (
    queuedP50: percentileMillis(queued, 0.50),
    queuedP95: percentileMillis(queued, 0.95),
    polledP50: percentileMillis(polled, 0.50),
    polledP95: percentileMillis(polled, 0.95),
    heardP50: percentileMillis(heard, 0.50),
    heardP95: percentileMillis(heard, 0.95),
    togetherP50: percentileMillis(together, 0.50),
    togetherP95: percentileMillis(together, 0.95),
  );

  /// The nearest-rank percentile [p] of [sortedMicros], in milliseconds —
  /// zero where it is empty.
  static double percentileMillis(List<int> sortedMicros, double p) =>
      _ranked(sortedMicros, p) / 1000.0;

  /// The nearest-rank percentile [p] of [sorted] — zero where it is empty.
  static int _ranked(List<int> sorted, double p) =>
      sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * p).round()];
}
