import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../debug/measurement_mode.dart';
import '../debug/repaint_cause.dart';
import '../effective_device_pixel_ratio.dart';
import '../present_pacing.dart' show aClockRuns;
import 'drawn_again_when_the_screen_stands.dart';
import 'raster_grid_fit.dart';
import 'static_raster.dart';

/// A region's images taken since the app started, and their bytes
/// ([StillRaster.censusTakenByRegion]).
typedef RegionTaken = ({int takes, int bytes});

/// A REGION of the window drawn from ONE image while it stays the same —
/// the raster cache Impeller does not have.
///
/// ## Why this exists (유저 2026-09-25, raster-cache-when-still-Q1:
/// 「가만히 있는 동안만 한 장으로」)
///
/// Impeller keeps no raster cache and Windows redraws the whole window
/// every frame, so every draw op of every panel is paid again on every
/// frame — 1,446 of them in the user's layout, 898 in the timeline alone,
/// about 13 ms of raster CPU on a frame where nothing moved (09-25, the
/// real app, 2544×1361). A stroke changes the canvas and nothing else, yet
/// the timeline and the side panels were drawn from scratch under every
/// dab. The measurement build that held each dock region as one image once
/// it had stayed the same for three frames drew an idle frame in 2.2 ms
/// instead of 13.5, and a stroke frame in 5.8 ms instead of 19.6. This
/// class, the canvas left out, measured 28.3 → 5.6 ms idle and 37.5 →
/// 14.6 ms mid-stroke, in alternating pairs within one run of the same
/// app on a machine other sessions were loading (09-25).
///
/// ⚠️The price: an image composited from an offscreen is not bit-for-bit
/// what painting in place gives — 225 of 3.46 million window pixels, 221
/// of them by 1/255 and none by more than 5/255, at translucent edges of
/// the panels (the same run). The user took it for the panels. The canvas
/// is the one thing whose pixels may never move
/// (「결과 절대 바뀌면 안되는건 캔버스뿐임」), so a region showing it is
/// never drawn from an image ([enabled]).
///
/// 🚨That last sentence was first written as "no canvas is under one of
/// these", and it was false: the canvas is a TAB, of the floor dock, and
/// the first real-app run found the floor's region holding a 12 MB image of
/// it. The measurement build behind the decision wrapped the floor too. A
/// claim about what a blanket wrapper does NOT cover is checked against
/// the regions it actually made.
///
/// ## How it knows the region has not changed
///
/// ★BY THE LAYER TREE, not by its own paint. [StaticRaster] captures on
/// its own `paint()`, so a repaint boundary below it freezes (its class
/// doc says how) and it has to refuse to bake over one. A dock region is
/// FULL of boundaries — scroll viewports, list items, the timeline's rows —
/// so this one looks one level lower: every frame, Flutter re-adds to the
/// scene exactly the layers under which something changed, and retains the
/// rest. A region that is re-added has changed (or was moved, which the
/// grid fit judges); a region that is retained has not. The image is taken
/// after [stillFrames] frames of being retained — in the frame it changed
/// in while a clock looks ([_StillLayer._waitNow]) — for the next frame, or
/// for the frame itself where only its ticks moved in it; and dropped the
/// moment the region is re-added with a different layer tree
/// ([_StillLayer._signatureOf] says what "different" covers). Where the
/// frames stop before that, it is taken in the gap ([_FrameGap]).
///
/// Content that changes without the layer tree knowing — an external
/// texture, a platform view, a follower pinned to a leader elsewhere, a
/// backdrop filter reading what is behind the region, a layer type this
/// file does not know — makes the region stand down for as long as it
/// holds one, unless it stands under a tick that is always live
/// ([TickSceneLayer.alwaysLive]). A region inside it is one such tick
/// ([_StillLayer]).
///
/// ## Where it is, and where not
///
/// Around each DOCK REGION ([EditorDockHost] — every rail group and the
/// floating bottom region), which is where the measurement found the
/// frames going, the two tool strips and the top strip, the chrome no dock
/// holds, and each capsule on the canvas, in the one dock that opts out
/// ([CanvasCapsule]) — and the looks laid on each sheet inside those
/// (`LiveSheet`), which stand apart ([RenderStillRaster.apart]). Only on
/// Impeller ([cachePays]); on Skia the engine's own
/// raster cache and [StaticRaster]'s bakes stay what they were measured
/// as, and this is a boundary with a clip.
///
/// 🔬The strips came last (F-533, 2026-11-01): they were the most of what
/// a frame still drew, 88 of 186 draws, and a stroke's steps wait behind
/// the frames, so a frame's raster counts for more than itself. Main PC,
/// 144 Hz, S5_BA cut 352 with every row shown, 300 px/s under eighteen
/// suites of tests, the regions on and off in turn in one run, input to
/// raster done p50 / p90 / p99: fitted 56.5 / 74.3 / 146.4 → 46.0 / 60.8 /
/// 85.3 ms, a frame's raster 6.3 → 5.0; at 100% 35.7 / 49.8 / 76.7 → 32.9
/// / 44.7 / 73.2 ms, 6.1 → 5.3. Quiet, p50: 10.0 → 9.8 and 8.7 → 7.9 ms.
/// The capsules on top of them, the same way: fitted 49.6 / 64.3 / 128.0 →
/// 44.0 / 59.2 / 90.6 ms, 5.3 → 4.3; at 100% 34.1 / 45.7 / 70.6 → 30.0 /
/// 43.0 / 60.7 ms, 5.5 → 4.3. Quiet, p50: 9.4 → 9.0 and 7.2 → 6.7 ms.
class StillRaster extends SingleChildRenderObjectWidget {
  const StillRaster({
    super.key,
    required this.debugLabel,
    this.enabled = true,
    required Widget super.child,
  });

  /// Names this region in diagnostics. Use the dock's id.
  final String debugLabel;

  /// False while the region shows content whose pixels may not come from
  /// an image — the canvas. The region paints, and holds no image.
  final bool enabled;

  /// Frames a region has to stay the same for before its image is taken —
  /// the Skia raster cache's own "stable for three frames".
  static const int stillFrames = 3;

  /// The most a region that keeps changing right after its image is taken
  /// has to wait: each image thrown away before it paid for itself doubles
  /// the wait, up to this.
  static const int maxStillFrames = 48;

  /// The frames an image has to live to pay for itself — the snapshot that
  /// took it is a fixed price, whatever the region waited before it.
  ///
  /// ↩️It was twice the wait: a region backed off to [maxStillFrames] had to
  /// keep an image 96 frames before its wait came down again, and a playing
  /// timeline turns a page every ~65 — it waited 48 frames after every
  /// page, and drew from its image on 261 frames of 1,562 (10-12, cut 302,
  /// 144Hz).
  static const int framesToPay = 2 * stillFrames;

  /// Whether the engine keeps no raster cache of its own — the one engine
  /// fact [StaticRaster.capturePays] reads too, asked as its own question:
  /// that one is "does a capture on every change pay", this one is "does a
  /// capture once the region is still pay".
  static bool get cachePays =>
      debugCachePaysOverride ?? ui.ImageFilter.isShaderFilterSupported;

  /// Lets a test take the Impeller branch on the Skia test renderer. Null
  /// asks the engine.
  @visibleForTesting
  static bool? debugCachePaysOverride;

  /// Every attached region, for the memory census and Frame Stats.
  static final Set<RenderStillRaster> census = <RenderStillRaster>{};

  /// Bytes the regions' images hold right now.
  static int get censusBytes {
    var total = 0;
    for (final region in census) {
      total += region.rasterBytes;
    }
    return total;
  }

  /// Images taken since the app started.
  static int get censusCaptures => _capturesEver;
  static int _capturesEver = 0;

  /// The bytes of every image taken since the app started — what the
  /// regions have taken, where [censusBytes] is what they hold now.
  ///
  /// 🔬Two readings of it apart are what a stretch of work retook (검증/서피스
  /// 12-12 02:11, card F-656): the debug window's rate is the slope at the
  /// moment it is read, and a run read after it settles says 0/s.
  static int get censusBytesTaken => _bytesTakenEver;
  static int _bytesTakenEver = 0;

  /// What each region has taken since the app started — its images and
  /// their bytes — by its name ([debugLabel]): two readings apart name the
  /// regions a stretch of work retook, where [censusBytesTaken] sums them.
  ///
  /// 🔬검증/서피스 12-12 11:5x (card F-656): a tool switched retook about
  /// 1 Mpx a time and a stroke and its undos 10–13 Mpx, with the conte on
  /// the floor and off it alike — and the sum could not say whose.
  static Map<String, RegionTaken> get censusTakenByRegion =>
      Map.unmodifiable(_takenByRegion);
  static final _takenByRegion = <String, RegionTaken>{};

  static void _tookBy(
    String region, {
    required int takes,
    required int bytes,
  }) => _takenByRegion.update(
        region,
    (taken) => (takes: taken.takes + takes, bytes: taken.bytes + bytes),
    ifAbsent: () => (takes: takes, bytes: bytes),
  );

  /// [region] told to have taken [takes] images of [bytes] more — a
  /// test's, to lay the debug window's retook row at its longest.
  @visibleForTesting
  static void debugTook(
    String region, {
    required int takes,
    required int bytes,
  }) => _tookBy(region, takes: takes, bytes: bytes);

  /// The frame the last image of ANY region was taken on — one a frame. A
  /// snapshot cost a fixed price on the real Windows app (1.6–2.0 ms of
  /// raster whatever its size, 2026-09-25) and one that grows with its
  /// pixels on the Surface (Impeller GLES, 3567×2166: 5–31 ms, the 18–31 ms
  /// ones 3.0–3.7 M pixels — 10-27, F-244-drag-start), and the regions one
  /// pick changes become still together: taken on the same frame, their
  /// prices landed on it at once.
  static int? _lastCaptureFrame;

  @override
  RenderStillRaster createRenderObject(BuildContext context) =>
      RenderStillRaster(
        debugLabel: debugLabel,
        enabled: enabled,
        devicePixelRatio: EffectiveDevicePixelRatio.of(context),
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderStillRaster renderObject,
  ) {
    renderObject
      ..debugLabel = debugLabel
      ..enabled = enabled
      ..devicePixelRatio = EffectiveDevicePixelRatio.of(context);
  }
}

/// Why a region is being painted instead of drawn from its image.
enum StillStandDown {
  /// Drawn from its image, or about to be.
  none,

  /// Changed within the last few frames — correct, and the common case.
  changing,

  /// Not on this engine ([StillRaster.cachePays]).
  renderer,

  /// Showing content whose pixels may not come from an image
  /// ([StillRaster.enabled]).
  optedOut,

  /// Zero-size box.
  empty,

  /// Rotated or non-uniformly scaled: there is no 1:1 blit.
  unlocatable,

  /// Holds content the layer tree cannot vouch for — a texture, a platform
  /// view, a follower, a backdrop filter, a layer type this file does not
  /// know.
  unvouched,

  /// Pictures that stand apart, too few for an image of them to pay
  /// ([RenderStillRaster.apart]).
  few,

  /// The engine refused the capture.
  captureFailed,
}

class RenderStillRaster extends RenderProxyBox
    with DrawnAgainWhenTheScreenStands, PaintsOnATick {
  RenderStillRaster({
    required this.debugLabel,
    bool enabled = true,
    required double devicePixelRatio,
    this.apart = false,
  }) : _enabled = enabled,
       _devicePixelRatio = devicePixelRatio;

  /// Names this region in diagnostics; carries no behaviour.
  String debugLabel;

  /// Whether what the region holds STANDS APART — small pictures here and
  /// there in a box they leave mostly empty, as the looks laid on a sheet
  /// (`LiveSheet`): each picture is a part of the image of its own, as large
  /// as it reaches, and all of them are put back in one draw. Fixed for the
  /// region's life.
  ///
  /// 🔬Two looks at a dock's two ends would be an image of the dock, held and
  /// laid over it whole in every frame. In parts of their own they are as
  /// large as the two.
  ///
  /// ⚠️Such a region is drawn from an image only from [paysFrom] pictures
  /// on, and it clips nothing to its box: there is none of it in the image.
  final bool apart;

  /// The pictures standing [apart] an image of them pays from. Fewer are
  /// drawn as they are: 🔬a look costs the raster thread about 7 µs a frame
  /// (the Surface, a profile build, 2027-01-02: seventeen of them 0.12 ms),
  /// the one draw that puts an image's parts back about as much, and taking
  /// the image 1.6–2.0 ms (`StillRaster._lastCaptureFrame`) — four pay for
  /// it in the frames of a second.
  static const int paysFrom = 4;

  /// See [StillRaster.enabled]. Turning it off drops the image at once
  /// rather than at the next change.
  bool get enabled => _enabled;
  bool _enabled;
  set enabled(bool value) {
    if (_enabled == value) {
      return;
    }
    _enabled = value;
    _restart();
  }

  double _devicePixelRatio;
  double get devicePixelRatio => _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (_devicePixelRatio == value) {
      return;
    }
    _devicePixelRatio = value;
    markNeedsPaint();
  }

  /// Why the region last painted instead of drawing its image.
  StillStandDown get standDown => _standDown;
  StillStandDown _standDown = StillStandDown.renderer;

  /// How often the region was taken since it attached: cut into its strata,
  /// and what they hold put in an image where they hold anything
  /// ([_Strata.take]).
  @visibleForTesting
  int get debugCaptureCount => _captureCount;
  int _captureCount = 0;

  /// Whether the last scene drew this region from its image — a region
  /// inside another too, which the outer draws live ([_StillLayer]).
  /// ↩️Till 12-12 the outer's image held the inner's pixels, and what the
  /// scene drew a region from was a second reading, up its parents.
  @visibleForTesting
  bool get debugDrawnFromImage => _drawnFromImage;
  bool _drawnFromImage = false;

  /// How many frames drawn from the image asked where the region sits the
  /// full way — a transform to the root — before building the scene,
  /// rather than cheaply.
  @visibleForTesting
  int get debugFullPlacementChecks => _fullPlacementChecks;
  int _fullPlacementChecks = 0;

  /// The moving ticks the region could not draw live between its strata,
  /// each with why — where it stands, and the layer above it whose effect
  /// is the group's.
  List<String> get debugTickRefusals => _tickRefusals;
  List<String> _tickRefusals = const [];

  /// The boxes of the ticks drawn live between the strata, in the order the
  /// region paints them — empty while it paints.
  @visibleForTesting
  List<Size> get debugLiveTicks => [
    for (final (:tick, path: _, reach: _)
        in _layer?._strata?.ticks ?? const <_Tick>[])
      tick.size,
  ];

  /// How the region sat on the device pixel grid when its image was
  /// taken, for tests that need to prove the image was a copy and not a
  /// resample. Null while it paints.
  @visibleForTesting
  Offset? get debugGridShift => _layer?._strata?.fit.shift;

  /// What the region's images hold, in bytes: the one it is drawn from, and
  /// the one thrown away last till it is let go of
  /// ([_StillLayer._thrownAway]).
  int get rasterBytes =>
      (_layer?._strata?.bytes ?? 0) + (_layer?._thrownAway?.bytes ?? 0);

  _StillLayer? get _layer => layer as _StillLayer?;

  @override
  bool get isRepaintBoundary => true;

  /// 🚨THE LAYER TELLS A REGION AROUND IT ITS BOX ([TickSceneLayer.size]):
  /// what the outer paints over it stays over it only where it is told to
  /// touch it ([_Strata._lay]). ↩️It said none — a box of no size, which
  /// nothing touches — so every timeline row, a region inside the dock's,
  /// went over the section bands painted on it once the dock stood still
  /// (card the-section-ui-vanishes-from-the-timeline-and-conte-panels,
  /// 유저 12-12).
  @override
  TickSceneLayer tickOf(Size size) => _StillLayer(this, size);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    StaticRaster.ensureFrameClock();
    StillRaster.census.add(this);
    MeasurementMode.showRepaints.addListener(_restart);
  }

  @override
  void detach() {
    StillRaster.census.remove(this);
    MeasurementMode.showRepaints.removeListener(_restart);
    _layer?._letGo();
    super.detach();
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    StillRaster.census.remove(this);
    MeasurementMode.showRepaints.removeListener(_restart);
    super.dispose();
  }

  @override
  void drawAgainOnTheNewScreen() => _restart();

  void _restart() {
    _layer?._letGo();
    markNeedsPaint();
  }

  final LayerHandle<ClipRectLayer> _clipLayer = LayerHandle<ClipRectLayer>();

  @override
  void paint(PaintingContext context, Offset offset) => apart
      ? super.paint(context, offset)
      : _paintInItsBox(context, offset);

  /// Paints the region, clipped to its own box — the box its image covers,
  /// so the two ways of showing it cannot disagree about what is inside
  /// ([RenderStaticRaster]'s paint-through, for the same reason).
  void _paintInItsBox(PaintingContext context, Offset offset) {
    _clipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
      oldLayer: _clipLayer.layer,
    );
  }

  /// Whether this region may be drawn from an image at all right now, and
  /// if not, why.
  StillStandDown _gate() {
    if (!StillRaster.cachePays) {
      return StillStandDown.renderer;
    }
    if (!_enabled) {
      return StillStandDown.optedOut;
    }
    if (!hasSize || size.isEmpty) {
      return StillStandDown.empty;
    }
    return StillStandDown.none;
  }

  RasterGridFit? _gridFit() =>
      attached ? RasterGridFit.of(this, _devicePixelRatio) : null;

  /// [_gridFit], as its frame's scene is built — the ancestors every region
  /// under them shares multiplied once ([RasterGridFit.ofPainted]).
  RasterGridFit? _paintedGridFit() => attached
      ? RasterGridFit.ofPainted(
          this,
          _devicePixelRatio,
          frame: StaticRaster.debugFrameSerial,
        )
      : null;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('label', debugLabel));
    properties.add(EnumProperty<StillStandDown>('standDown', _standDown));
    properties.add(IntProperty('captures', _captureCount));
  }
}

/// A tick a region draws live between its strata, with the layers between
/// the region and it, and what of the region it can reach
/// ([_Strata._reach]).
typedef _Tick = ({TickSceneLayer tick, List<ContainerLayer> path, Rect reach});

/// A picture of the region's, with the layers between the region and it,
/// and what of the region it can reach ([_Strata._reach]) — or a piece of
/// one, drawn only [within] that box of the region ([_Strata._lay]).
typedef _Leaf = ({
  PictureLayer picture,
  List<ContainerLayer> path,
  Rect reach,
  Rect? within,
});

/// The region's layer: it hands the scene either its children or, while
/// they stay the same, its STRATA — what it paints between one moving tick
/// and the next, each a part of one image — with the moving ticks drawn
/// live between them ([TickSceneLayer]).
///
/// 🚨TO A REGION AROUND IT, IT IS A TICK ALWAYS DRAWN LIVE: what it shows
/// is its own image to keep, never the outer region's. Read as the outer's
/// own pictures, every change of a capsule — and every image it took of
/// itself — moved the tick it stood in, and the outer took its whole image
/// again once that stood still (F-656, 유저 2026-12-06: 「언두하고 다음
/// 스트로크가 멈칫」). 🔬The conte laid on the floor, a tool switched: the
/// brush pill in it took the centre dock's 2736×1742 again — 5.18 Mpx of
/// images a switch, 0.41 drawn live (the test VM's census, 12-12); on the
/// Surface an image of 3.0–3.7 M px took 18–31 ms ([_lastCaptureFrame]).
class _StillLayer extends TickSceneLayer {
  _StillLayer(this._owner, Size size) : super(size: size, alwaysLive: true);

  final RenderStillRaster _owner;

  /// The region's strata as last taken, and what its layer tree was, its
  /// live ticks aside, when they were.
  _Strata? _strata;
  List<Object?>? _imageSignature;

  /// The strata thrown away last ([_drop]), let go of as the next are taken
  /// ([_capture]).
  ///
  /// 🚨NOT IN THE FRAME THAT THROWS THEM AWAY (card zoom-present-waits-half-
  /// the-launches): that frame is the hand's — a notch of the wheel, a press
  /// — and the driver gives a texture's memory back behind a lock, on which
  /// the same frame's own draws wait. The next are taken once the region
  /// stands still, and drawing them is work of the raster thread's that no
  /// frame waits for — but where the region is taken again in the frame it
  /// changed in ([addToScene]), which lets go of them there, as it did.
  /// 🔬The Surface, 120 Hz, the conte zoomed by a notch
  /// every 1.2 s (12-20): 38 of the 39 stacks read while a present took over
  /// 5 ms stood in that lock, another thread giving memory back in 37 of 41;
  /// a notch threw away nine images of 21 MB in its own frame (test VM).
  _Strata? _thrownAway;

  /// What the region's layer tree was, every tick's own layers aside, and
  /// where it sat, the last time it was re-added — a re-add that only a
  /// tick asked for changes nothing that is still.
  List<Object?>? _lastSignature;
  RasterGridFit? _lastFit;

  /// The frame this region was last re-added with a change of its own.
  int _changedAt = 0;

  /// The ticks whose own drawing changed in the frame under way — each
  /// moved alone unless the region changed in it too ([_moving]).
  final List<TickSceneLayer> _changedTicks = [];

  /// The ticks the last walk of the region passed ([_signatureOf]).
  final List<TickSceneLayer> _seenTicks = [];

  /// The frame its current image was taken, for the back-off.
  int? _capturedAt;
  int _stillFramesNeeded = StillRaster.stillFrames;
  bool _watching = false;

  static int get _frame => StaticRaster.debugFrameSerial;

  @override
  void dispose() {
    _letGo();
    super.dispose();
  }

  /// Holds no strata, nor any thrown away.
  void _letGo() {
    _drop();
    _letGoOfTheThrownAway();
  }

  void _letGoOfTheThrownAway() {
    _thrownAway?.dispose();
    _thrownAway = null;
  }

  void _drop() {
    final capturedAt = _capturedAt;
    if (capturedAt != null) {
      // 🚨An image thrown away before it paid for itself doubles the wait
      // for the next one; one that lived long enough resets it. A region
      // that changes every few frames — a pointer sweeping across a row of
      // buttons — would otherwise be captured after every stillness and
      // dropped before its second use, each capture a whole render of the
      // region on the raster thread. Counted from the CAPTURE, so an image
      // thrown away before it was ever drawn counts as the waste it is.
      final lived = _frame - capturedAt;
      _stillFramesNeeded = lived < StillRaster.framesToPay
          ? (_stillFramesNeeded * 2).clamp(
              StillRaster.stillFrames,
              StillRaster.maxStillFrames,
            )
          : StillRaster.stillFrames;
    }
    _FrameGap.leave(this);
    if (_strata != null) {
      _letGoOfTheThrownAway();
      _thrownAway = _strata;
    }
    _strata = null;
    _imageSignature = null;
    _capturedAt = null;
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    final strata = _strata;
    if (strata != null && _stillShows(strata)) {
      _drawFrom(strata, builder);
      _noteWhoMovedAlone();
      return;
    }
    final dropped = strata != null;
    if (dropped) {
      _drop();
    }
    // 🚨A re-add only a tick asked for changed nothing the strata would
    // hold: the region is still for as long as the rest of it is. One that
    // moved it is a change like any — or a region dragged across the screen
    // would be taken again on every frame of the drag.
    final signature = _signatureOf((_) => true);
    final fit = _owner._gridFit();
    if (signature == null ||
        !listEquals(signature, _lastSignature) ||
        fit != _lastFit) {
      // 🚨A region that stood still long enough for an image taken at the
      // shortest wait to have paid, and was waiting longer, waits that
      // shortest wait again — an image it never took could not say so
      // ([_drop]). Backed off past its own stillness, a region stays there:
      // a playing timeline turned a page every ~65 frames at 144Hz (10-12),
      // and the same page at a lower refresh rate is fewer frames than the
      // most a region waits.
      if (!dropped &&
          _frame - _changedAt >=
              StillRaster.stillFrames + StillRaster.framesToPay) {
        _stillFramesNeeded = StillRaster.stillFrames;
      }
      _changedAt = _frame;
    }
    _lastSignature = signature;
    _lastFit = fit;
    _noteWhoMovedAlone();
    _owner._drawnFromImage = false;
    final gate = _owner._gate();
    _owner._standDown = gate == StillStandDown.none
        ? StillStandDown.changing
        : gate;
    if (gate == StillStandDown.none) {
      // 🚨A REGION RE-ADDED ONCE IT STOOD STILL PAST ITS WAIT IS TAKEN IN
      // THAT FRAME, BEFORE IT IS DRAWN (F-244-drag-start, 10-27). Only its
      // ticks moved: one that stood still when the strata were taken —
      // the rows a block drag carries, at its first step — or a live one
      // gone still drops them, the rest of the region as it was, and the
      // frame's own check took the strata again right AFTER this frame, which
      // was drawn live in between. 🔬On the Surface (profile, Impeller GLES,
      // 3567×2166) that live frame was 26–46 ms of raster and the image after
      // it 18–31, at the start of every block, row, comma and [+] drag. Taken
      // here, the frame is drawn from the new strata, the moving ticks live
      // in them.
      if (_mayTake && _capture()) {
        _drawFrom(_strata!, builder);
        return;
      }
      _watch();
    }
    super.addToScene(builder);
  }

  /// Hands the scene [strata] in place of the region's children.
  void _drawFrom(_Strata strata, ui.SceneBuilder builder) {
    _addWhatChanged();
    engineLayer = builder.pushOffset(
      offset.dx,
      offset.dy,
      oldLayer: engineLayer as ui.OffsetEngineLayer?,
    );
    strata.addTo(builder);
    builder.pop();
    _owner._drawnFromImage = true;
    _owner._standDown = StillStandDown.none;
  }

  /// Adds the region's children as any layer does, to a scene nobody shows:
  /// what changed is added again, what did not is kept — and every live
  /// tick is then what the strata put between them
  /// ([TickSceneLayer._addAsItIs]).
  ///
  /// 🚨OR THE REGION IS ADDED AGAIN IN EVERY FRAME FROM THE FIRST ONE A TICK
  /// MOVED IN (card a-stroke-trails-three-times-tvpaints, 12-22). Flutter
  /// calls a layer added only where its own parent added it: ↩️a live tick
  /// added by the strata alone, and all the layers between it and the
  /// region, stood as changed for as long as the strata did — and the
  /// region with them, up to the window, handed over whole in every frame
  /// of a stroke that changed nothing in it
  /// ([AskedAsTheSceneIsBuilt] has what that cost).
  void _addWhatChanged() {
    final builder = ui.SceneBuilder();
    addChildrenToScene(builder);
    builder.build().dispose();
  }

  /// A tick drawn live has stood still: taken back into its stratum in a
  /// gap in the frames ([_takeInAGap]), never in one — asked in every
  /// frame, as a tick that stands still asks for nothing itself. 🚨And only
  /// in a frame — a scene is built between frames too (an ancestor's
  /// `toImage`, a picture of the screen), and the gap asked there ran on a
  /// clock no frame keeps: a conte pin took a picture under eighteen suites
  /// and read a row taken in its own wait (11-23). [StaticRaster] counts its
  /// capture streak by the same law.
  void _askForTheGap(_Strata strata) {
    if (!strata.live.every(_moving) &&
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      _FrameGap.wait(this);
    }
  }

  /// 🚨Runs on EVERY layer of the tree before every frame's scene is
  /// built, retained or not — the one place this layer hears about a frame
  /// in which only an ANCESTOR moved. That moves the region as a whole
  /// without re-adding this layer, and an image drawn on a new sub-pixel
  /// phase is a resample ([RasterGridFit]), so a region drawn from an
  /// image asks to be re-added whenever it no longer sits where its image
  /// was taken.
  ///
  /// ⚠️Asked cheaply first ([_measurePlacement]): building a transform to
  /// the root for every region on every frame measured ~28 µs a region on
  /// the real Windows app (09-25) and left a matrix behind each time — the
  /// full fit is asked only when the layers above have moved.
  ///
  /// Under a follower the question waits for [addToScene]: a follower's
  /// paint transform is the one it was last ADDED with, so asked here it
  /// is a frame old — the region would show a resample for that frame.
  @override
  void updateSubtreeNeedsAddToScene() {
    final strata = _strata;
    if (strata != null) {
      if (!_measurePlacement()) {
        markNeedsAddToScene();
      } else if (_nowDx != _placedDx ||
          _nowDy != _placedDy ||
          _nowBelowTransforms != _placedBelowTransforms) {
        _owner._fullPlacementChecks += 1;
        if (_owner._paintedGridFit() != strata.fit) {
          markNeedsAddToScene();
        } else {
          _keepPlacement();
        }
      }
      _askForTheGap(strata);
    }
    super.updateSubtreeNeedsAddToScene();
  }

  // Where the layers above put this one: [_measurePlacement] writes the
  // `_now` fields, [_keepPlacement] makes them the `_placed` ones.
  double _nowDx = 0;
  double _nowDy = 0;
  int _nowBelowTransforms = 0;
  double _placedDx = double.nan;
  double _placedDy = double.nan;
  int _placedBelowTransforms = 0;

  /// Where the layers above put this one, into the `_now` fields: the
  /// offsets above summed up to each transform, and each such sum with the
  /// transform that moves it — by identity — folded into one number. A
  /// walk of a few parents that allocates nothing. False when something
  /// above places it by other means — a follower.
  ///
  /// ⚠️Summed only between transforms: under a scale, an ancestor moving
  /// one way and a descendant moving the other by as much leave one sum of
  /// all offsets unchanged while the region moved.
  ///
  /// Its own offset is not in it: that moving re-adds this layer, and
  /// [addToScene] asks the full fit then.
  bool _measurePlacement() {
    var dx = 0.0;
    var dy = 0.0;
    var below = 0;
    for (var layer = parent; layer != null; layer = layer.parent) {
      switch (layer) {
        case FollowerLayer():
          return false;
        case TransformLayer():
          below = Object.hash(
            below,
            dx.hashCode,
            dy.hashCode,
            identityHashCode(layer.transform),
          );
          // A transform layer's own offset lands after its transform.
          dx = layer.offset.dx;
          dy = layer.offset.dy;
        case OffsetLayer():
          dx += layer.offset.dx;
          dy += layer.offset.dy;
        case LeaderLayer():
          dx += layer.offset.dx;
          dy += layer.offset.dy;
        default:
      }
    }
    _nowDx = dx;
    _nowDy = dy;
    _nowBelowTransforms = below;
    return true;
  }

  void _keepPlacement() {
    _placedDx = _nowDx;
    _placedDy = _nowDy;
    _placedBelowTransforms = _nowBelowTransforms;
  }

  /// Whether [strata] still show the region: the gate is open, the region
  /// sits on the same device pixels and the layer tree under it is the one
  /// they were taken of, its live ticks aside.
  ///
  /// 🚨A LIVE TICK THAT STOOD STILL DOES NOT UNDO THE STRATA (card
  /// a-frame-pick-recuts-and-rebakes-the-docks-ticks, 11-22): drawn live it
  /// is drawn right, and it is taken back into its stratum in a gap in the
  /// frames ([_takeInAGap]) — with whatever else stood still by then, in
  /// one image.
  /// ↩️「…and every tick drawn live still moves」: the strata were thrown
  /// away in the frame a tick's [TickSceneLayer._movingFor] ran out and
  /// taken again in it (F-244-drag-start) — each tick by its own count, so
  /// a frame picked on the timeline took the dock's image four times, all
  /// in frames: the pointer coming over the dock (its tab strip's tick),
  /// the pick (the ruler's ticks, the cursor's), and one more as each of
  /// the two ran out while the pointer hovered over the canvas. 🔬The real
  /// app, the main PC, S5_BA cut 352, 144 Hz, laws walked in turn inside
  /// one run: images of the bottom dock taken in a frame, a cycle of pick →
  /// hover / pick → rest / pick → stroke — 4.9 / 5.9 / 8.4, and 4.1 / 2.4 /
  /// 0.5 with the taking back left to a gap; frames over 6.94 ms 300
  /// against 181. The law as it is written here (a tick's own stay with it,
  /// [TickSceneLayer._movedAloneIn]), the same way on 11-23: 6.9 / 5.6 /
  /// 8.1 and 3.2 / 1.6 / 1.0; frames over 6.94 ms 653 against 260, the
  /// median frame of pick → hover 2.49 → 2.69 ms. ⚠️No weak device was
  /// measured: a tick stays live while the frames flow, and what a frame
  /// pays for that there is not known.
  bool _stillShows(_Strata strata) =>
      _owner._gate() == StillStandDown.none &&
      _owner._gridFit() == strata.fit &&
      listEquals(_signatureOf(strata.live.contains), _imageSignature);

  /// Whether [tick] changed what it holds lately WHILE THE REST OF THE
  /// REGION STOOD STILL — in a frame the region had no change of its own
  /// in ([TickSceneLayer._movingIn]). One that changes only with the
  /// region moves with it, and is taken with the rest: a playing
  /// timeline's rows each hold a tick that a page turn moves with the
  /// page, and nothing else.
  /// ↩️Read live for the 48 frames after every page, they were taken into
  /// the strata in an image of their own when those ran out — two images a
  /// page (10-12, cut 302). ↩️Asked as "changed after the region's own
  /// last change", a tick a film frame changed the frame before a page
  /// turn read as standing still: taken into the strata, which the next
  /// film frame threw away — two images a page again, and the first film
  /// frame after every turn drawn live (10-12, cut 302: 55 of 55).
  bool _moving(TickSceneLayer tick) => tick._movingIn(_frame);

  /// Marks the ticks that changed in this frame as moved alone
  /// ([TickSceneLayer._movedAloneIn]), unless the region changed in it
  /// too. A tick looked at for the first time is a layer new to the
  /// region, which is a change of the region's: a tick never moves alone
  /// on its first look.
  void _noteWhoMovedAlone() {
    if (_changedAt != _frame) {
      for (final tick in _changedTicks) {
        tick._movedAloneIn(_frame);
      }
    }
    _changedTicks.clear();
  }

  /// Tells each of the ticks the strata just taken were walked for
  /// ([_seenTicks]) whether they draw it [live]
  /// ([TickSceneLayer._takenIn]).
  void _noteWhoWasTakenBack(Set<TickSceneLayer> live) {
    for (final tick in _seenTicks) {
      tick._takenIn(_frame, live: live.contains(tick));
    }
  }

  /// The frames the region stands still before its image is taken.
  ///
  /// 🚨WHILE A CLOCK RUNS, THE SHORTEST WAIT IS NONE (유저 2026-10-11:
  /// 「144hz든 몇이든 확실하게 근본/구조적으로 해결하도록」). A page turn is
  /// drawn the frame after the film frame that carried the playhead out,
  /// and the next film frame can come the refresh after it — at 60Hz a
  /// 24fps film changes every two or three — so an image taken after a wait
  /// comes after that film frame, and it draws the whole region live.
  /// 🔬10-12, cut 302 at 144Hz: the first film frame after a turn came 2–5
  /// frames after it, the image 4 — 22 of 24 drawn live, their raster p50
  /// 12ms against 6 from the image. Taken in the turn's own frame, the image
  /// is rendered right after that frame, in the quiet before the film's.
  /// What a wait guards — a region changed again a frame or two later — the
  /// back-off still does: only the shortest wait is taken off, and a region
  /// a run keeps changing waits what its thrown-away image taught it.
  /// ↩️Read off the frame being one asked for to look in till 2026-12-28:
  /// a baked word and a steadied line look too, and are no film.
  int get _waitNow =>
      _stillFramesNeeded -
      (aClockRuns() ? StillRaster.stillFrames : 0);

  /// Whether an image taken now may be first drawn in the frame [_frame]
  /// reads: the region has stood still past its wait by then, and no other
  /// region's image is first drawn in it ([StillRaster._lastCaptureFrame]).
  bool get _mayTake =>
      _frame - _changedAt > _waitNow &&
      StillRaster._lastCaptureFrame != _frame;

  /// Whether the region is owed an image: on screen, holding none, and
  /// allowed one ([RenderStillRaster._gate]).
  bool get _owedAnImage =>
      attached && _strata == null && _owner._gate() == StillStandDown.none;

  /// Whether this region's check takes its image in the checks of the
  /// frame under way ([_watch]), unless it gives way ([_givesWayTo]).
  ///
  /// ⛔Not asked whether it is owed one ([_owedAnImage]): one told no or
  /// gone empty since its check was asked for has changed, and one taken
  /// in a gap has its image first drawn in this frame — neither may take
  /// (the mutants of F-533's fix, 2026-11-07).
  bool get _takesNow => _watching && _mayTake;

  /// Whether a region around this one is drawn from its image.
  bool get _insideAnImage {
    for (var layer = parent; layer != null; layer = layer.parent) {
      if (layer is _StillLayer && layer._strata != null) {
        return true;
      }
    }
    return false;
  }

  /// Whether this region gives its turn to one of [waiting], the regions
  /// taking theirs in the same turn.
  ///
  /// 🚨THE ROWS OF A DOCK GO AFTER THE STRIPS BESIDE IT (F-533,
  /// 2026-11-07): one image a frame, and a region inside one that has its
  /// image comes after those inside none. 🔬When every row of the
  /// timeline's dock became a region of its own (a-live-dock-frame-costs-
  /// a-whole-draw-Q1), HomePage at rest drew `dock:bottom` from its image
  /// from its 12th frame, and its twelve rows took frames 12–23, one each;
  /// the right tool strip, waiting since the 3rd, was taken in the 24th.
  /// ↩️The reason given was that an inner region's image pays only once
  /// the outer is drawn live. The outer draws the inner live since 12-12
  /// ([_StillLayer]), so it pays in the frame after it like any other: what
  /// the order keeps is how soon the strips are drawn from theirs. 🔬12-19,
  /// the order taken out: after 24 frames the right tool strip was still
  /// drawn live, rows taken before it (`dock_still_raster_test`).
  bool _givesWayTo(Iterable<_StillLayer> waiting) =>
      _insideAnImage && waiting.any((other) => !other._insideAnImage);

  /// The regions whose checks take their images in the frame under way.
  static Iterable<_StillLayer> _takingNow() => StillRaster.census
      .map((region) => region._layer)
      .whereType<_StillLayer>()
      .where((layer) => layer._takesNow);

  void _watch() {
    if (_watching) {
      return;
    }
    _watching = true;
    void check(Duration _) {
      _watching = false;
      if (!_owedAnImage) {
        return;
      }
      // The frame clock ticks after the scene is built, so [_frame] here
      // already reads the next frame — the one that draws what is taken.
      if (_mayTake && !_givesWayTo(_takingNow())) {
        if (_capture()) {
          // The scene still holds the children: re-add this layer so the
          // next frame draws the strata instead.
          //
          // ⛔NOT A FRAME OF ITS OWN (2026-09-25, H40). One asked for here
          // shows nothing new — the image is of what is already on screen —
          // and its frame counted as still for every other region, which
          // then took ITS image and asked for another: a brush pick with the
          // settings open grew nine frames longer, ~20 ms more of UI thread,
          // and the images taken in a row landed on the stroke that followed
          // (worst frame 48 → 63 ms). The next frame that comes anyway draws
          // it.
          markNeedsAddToScene();
        }
        return;
      }
      _watching = true;
      _FrameGap.wait(this);
      SchedulerBinding.instance.addPostFrameCallback(check);
    }

    SchedulerBinding.instance.addPostFrameCallback(check);
  }

  /// Takes the region in a gap in the frames ([_FrameGap]), for the next
  /// frame that comes anyway: one owed its image, or one drawn from strata
  /// in which a live tick has stood still — taken again with that tick in
  /// its stratum ([_stillShows]). Whether it took one.
  bool _takeInAGap() {
    final strata = _strata;
    final isDue = strata == null
        ? _owedAnImage
        : attached &&
              _owner._gate() == StillStandDown.none &&
              !strata.live.every(_moving);
    if (!isDue || !_capture()) {
      return false;
    }
    // The strata it replaces: thrown away for no change of the region's, so
    // the wait learns nothing from them ([_drop]).
    strata?.dispose();
    markNeedsAddToScene();
    return _strata?.image != null;
  }

  /// Takes the region's strata as the scene last had it — every stratum a
  /// part of ONE image, aligned to the device pixel grid — for the frame
  /// [_frame] reads to show; false where the region cannot be taken.
  ///
  /// The ticks drawn live are the ones moving ([_moving]): a tick that
  /// is not is painted into its stratum like anything else, and its
  /// moving later is a change of the region's.
  bool _capture() {
    _letGoOfTheThrownAway();
    final fit = _owner._gridFit();
    if (fit == null) {
      _owner._standDown = StillStandDown.unlocatable;
      return false;
    }
    final layout = _Strata.layoutOf(this, _moving, fit, apart: _owner.apart);
    if (layout.apart && layout.strata.length < RenderStillRaster.paysFrom) {
      _owner._standDown = StillStandDown.few;
      return false;
    }
    _owner._tickRefusals = layout.refusals;
    final signature = layout.refusals.isEmpty
        ? _signatureOf(layout.live.contains)
        : null;
    if (signature == null) {
      _owner._standDown = StillStandDown.unvouched;
      return false;
    }
    try {
      if (!supportsRasterization()) {
        _owner._standDown = StillStandDown.unvouched;
        return false;
      }
      final strata = _strata = _Strata.take(
        layout,
        _owner.size,
        fit,
        tint: MeasurementMode.showRepaints.value
            ? MeasurementMode.repaintTint(_owner._captureCount)
            : null,
      );
      _owner._captureCount += 1;
      if (_measurePlacement()) {
        _keepPlacement();
      }
      _imageSignature = signature;
      _capturedAt = _frame;
      _noteWhoWasTakenBack(layout.live);
      if (strata.image != null) {
        _noteTheImage(strata.bytes);
      }
      _FrameGap.leave(this);
    } on Object catch (error, stack) {
      _refused(error, stack);
      return false;
    }
    return true;
  }

  /// An image of [bytes] was taken in this frame: the frame's one
  /// ([StillRaster._lastCaptureFrame]), and counted.
  void _noteTheImage(int bytes) {
    StillRaster._lastCaptureFrame = _frame;
    StillRaster._capturesEver += 1;
    StillRaster._bytesTakenEver += bytes;
    StillRaster._tookBy(_owner.debugLabel, takes: 1, bytes: bytes);
    // 🔬A region's image is a bake too, told by its cause as a surface's
    // is (검증/서피스 12-11 13:2x, card F-656): on Impeller it is the only
    // kind there is, and the debug window's bakes said `none` in all 562
    // records kept — none of them counted.
    if (RepaintCause.collecting) {
      RepaintCause.tally(RepaintCause.attribute());
    }
  }

  /// Painting is always available and always correct, so a refused capture
  /// costs the saving and nothing else — but it is reported.
  void _refused(Object error, StackTrace stack) {
    _owner._standDown = StillStandDown.captureFailed;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'anicel',
        context: ErrorDescription(
          'taking the image of StillRaster(${_owner.debugLabel}) — '
          'painting instead',
        ),
      ),
    );
  }

  /// What the region's layer tree IS, as values to compare — every layer
  /// by identity, and every property a layer can change in place (Flutter
  /// re-adds a layer whose property changes, and this is what says the
  /// re-add changed something). A tick [live] says is drawn live counts by
  /// itself and its place, not by what it draws. Null when the tree holds
  /// content that can change with no layer knowing — then there is nothing
  /// to vouch for.
  ///
  /// Each tick it passes is told what it draws ITSELF
  /// ([TickSceneLayer._looked]) — a tick inside it counted by itself and its
  /// place, not by what it draws — which is how the region knows which of
  /// its ticks move: one moves when its own drawing changes, whichever ticks
  /// inside it the region draws live. ↩️It was told what it held as the walk
  /// counted it, the ticks inside it in or out by [live], so an outer tick
  /// read as moved whenever two walks asked with different ticks live.
  List<Object?>? _signatureOf(bool Function(TickSceneLayer tick) live) {
    final region = <Object?>[];
    _seenTicks.clear();
    // [own]: what the nearest tick around [layer] draws itself.
    bool walk(Layer layer, List<Object?> out, List<Object?>? own) {
      own?.add(layer);
      out.add(layer);
      if (layer case TickSceneLayer(:final offset)) {
        if (layer.alwaysLive) {
          return true;
        }
        _seenTicks.add(layer);
        final held = <Object?>[offset];
        final itsOwn = <Object?>[offset];
        for (var child = layer.firstChild;
            child != null;
            child = child.nextSibling) {
          if (!walk(child, held, itsOwn)) {
            return false;
          }
        }
        if (layer._looked(itsOwn)) {
          _changedTicks.add(layer);
        }
        if (!live(layer)) {
          out.addAll(held);
        }
        return true;
      }
      final from = out.length;
      switch (layer) {
        case PictureLayer(:final picture):
          out.add(picture);
        // A backdrop filter draws what is BEHIND the region, which an
        // image of the region alone does not even contain.
        case TextureLayer() ||
            PlatformViewLayer() ||
            PerformanceOverlayLayer() ||
            FollowerLayer() ||
            BackdropFilterLayer():
          return false;
        // A leader only says where it is — for followers elsewhere, which
        // find it through the layer tree whether or not it was re-added.
        // What it draws is its children.
        case LeaderLayer(:final offset):
          out.add(offset);
        case TransformLayer(:final transform, :final offset):
          out
            ..add(offset)
            ..addAll(transform?.storage ?? const <double>[]);
        case OpacityLayer(:final alpha, :final offset):
          out
            ..add(alpha)
            ..add(offset);
        case ImageFilterLayer(:final imageFilter, :final offset):
          out
            ..add(imageFilter)
            ..add(offset);
        case OffsetLayer(:final offset):
          out.add(offset);
        case ClipRectLayer(:final clipRect, :final clipBehavior):
          out
            ..add(clipRect)
            ..add(clipBehavior);
        case ClipRRectLayer(:final clipRRect, :final clipBehavior):
          out
            ..add(clipRRect)
            ..add(clipBehavior);
        case ClipRSuperellipseLayer(
          :final clipRSuperellipse,
          :final clipBehavior,
        ):
          out
            ..add(clipRSuperellipse)
            ..add(clipBehavior);
        case ClipPathLayer(:final clipPath, :final clipBehavior):
          out
            ..add(clipPath)
            ..add(clipBehavior);
        case ColorFilterLayer(:final colorFilter):
          out.add(colorFilter);
        case ShaderMaskLayer(:final shader, :final maskRect, :final blendMode):
          out
            ..add(shader)
            ..add(maskRect)
            ..add(blendMode);
        case AnnotatedRegionLayer():
          break;
        case ContainerLayer() when layer.runtimeType == ContainerLayer:
          break;
        default:
          // A layer type this file does not know could change what it
          // draws in a way nothing here would compare.
          return false;
      }
      own?.addAll(out.getRange(from, out.length));
      if (layer is ContainerLayer) {
        for (var child = layer.firstChild;
            child != null;
            child = child.nextSibling) {
          if (!walk(child, out, own)) {
            return false;
          }
        }
      }
      return true;
    }

    for (var child = firstChild; child != null; child = child.nextSibling) {
      if (!walk(child, region, null)) {
        return null;
      }
    }
    return region;
  }
}

/// What a region paints, cut into strata at the ticks drawn live: each
/// stratum's pictures with the layers above them, the ticks between the
/// strata — as a list and as a set — and the live ticks that could not be
/// cut out, each with why; and whether each stratum is one picture that
/// stands apart ([RenderStillRaster.apart]).
typedef _Layout = ({
  List<List<_Leaf>> strata,
  List<_Tick> ticks,
  Set<TickSceneLayer> live,
  List<String> refusals,
  bool apart,
});

/// Where each stratum's part sits in the one image, in the pieces it was
/// cut into — none for a stratum that reaches nothing — and the image's
/// size, in device pixels.
typedef _Packing = ({List<List<_Piece>> pieces, Size size});

/// A piece of a stratum's part: the device pixels [from] it holds, put at
/// [at] in the one image.
typedef _Piece = ({Rect from, Offset at});

/// The regions owed an image, for the gap when the frames stop.
///
/// 🚨A REGION STANDS STILL WHETHER FRAMES COME OR NOT (F-533, 2026-11-01).
/// A wait counted in frames is counted only by the frames something else
/// asks for, and [_StillLayer._watch] asks for none (its ⛔, H40). So a
/// region changed by a click, a hover or a pen lifting, its frames over
/// with the change, waited through the whole gap, and the next stroke paid:
/// its first frames drew the region whole, and the image landed on the one
/// after, in the ink a stroke is felt by. 🔬Main PC, 144 Hz, S5_BA cut 352
/// with every row shown, a tool picked 400 ms before each stroke, the gap
/// off and on in turn in one run: under eighteen suites of tests the first
/// ink 122.5 → 75.7 ms, the first four frames' raster 7.4 7.9 8.7 7.6 → 3.9
/// 4.7 4.1 4.3 ms; quiet 3.0 2.3 1.8 1.7 → 1.6 1.1 1.1 1.0 ms, the first
/// ink no different (23.9, 25.7). The stroke after a pen lift that changed
/// the timeline: 9.3 8.1 8.8 → 3.9 1.1 1.0 ms.
///
/// So once no frame has come for a [_step], the region that has waited
/// longest is taken, one a [_step], for the next frame that comes — those
/// inside another's after the rest, as in the frames
/// ([_StillLayer._givesWayTo]). That asks for no frame either, and lands
/// on none. A region that backed off waits as many more steps as it would
/// have frames, so what changes every so often is not taken every time.
///
/// 🚨A STEP IS ONE IMAGE'S, AND A REGION THAT TAKES NONE USES UP NONE
/// (2027-01-02). ↩️It did, and every sheet of looks has two such regions
/// while its looks are few ([StillStandDown.few]): 🔬the envelope's view
/// pill, its brush switched on, was still drawn live where the switch
/// before had it from its image — 318 pixels apart by 1/255, which
/// `the_brush_switch_repaints_nothing_test` saw on Impeller.
abstract final class _FrameGap {
  /// The quiet a region waiting the shortest wait needs: its
  /// [StillRaster.stillFrames] at 60Hz. It is what keeps two images apart
  /// too — the dearest on the Surface are 18–31 ms
  /// ([StillRaster._lastCaptureFrame]).
  static const Duration _step = Duration(milliseconds: 50);

  static final Set<_StillLayer> _owed = <_StillLayer>{};
  static Timer? _timer;

  /// The steps gone by since the last frame.
  static int _quiet = 0;

  /// [layer] saw a frame and is still owed its image: the quiet starts
  /// over.
  static void wait(_StillLayer layer) {
    _owed.add(layer);
    _quiet = 0;
    _timer?.cancel();
    _timer = Timer(_step, _stepped);
  }

  /// [layer] is owed nothing, or is gone.
  static void leave(_StillLayer layer) {
    if (_owed.remove(layer) && _owed.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }

  static void _stepped() {
    _timer = null;
    // A frame is on its way: the regions hear it, and wait from there.
    if (SchedulerBinding.instance.hasScheduledFrame) {
      return;
    }
    _quiet += 1;
    final waited = _quiet * StillRaster.stillFrames;
    final ready = [
      for (final layer in _owed)
        if (waited >= layer._stillFramesNeeded) layer,
    ];
    while (ready.isNotEmpty) {
      final next = ready.firstWhere((layer) => !layer._givesWayTo(ready));
      ready.remove(next);
      _owed.remove(next);
      if (next._takeInAGap()) {
        break;
      }
    }
    if (_owed.isNotEmpty) {
      _timer = Timer(_step, _stepped);
    }
  }
}

/// How a still region's strata are laid in its one image ([_Strata.take]).
abstract final class _StrataPacking {
  /// The device pixels each stratum's pictures reach in a region of [size],
  /// or wherever they stand where that is null — its parts of the image,
  /// none for one that reaches none: one box of them all, but where a box of
  /// two would hold [_spared] pixels that neither reaches. No two of a
  /// stratum's share a pixel, so none is put back twice.
  ///
  /// ↩️Each stratum's was one box of all its pictures (till 2027-01-02): a
  /// scrollbar at a page's side, the band under it and the pill at its head,
  /// three small pictures over a live layer, were a page more in the image.
  /// 🔬The timesheet's dock at 3 device pixels: 8.0 MB, now 5.3.
  static List<List<Rect>> partsOf(
    List<List<_Leaf>> strata,
    Size? size,
    RasterGridFit fit,
  ) {
    final whole = size == null
        ? Rect.largest
        : fit.devicePixelsOf(Offset.zero & size);
    return [
      for (final leaves in strata)
        _apart([
          for (final leaf in leaves)
            if (!leaf.reach.isEmpty)
              if (fit.devicePixelsOf(leaf.reach).intersect(whole)
                  case final device when !device.isEmpty)
                device,
        ]),
    ];
  }

  /// [reached] in as few boxes as hold it with fewer than [_spared] pixels
  /// to a box that it does not reach, none sharing a pixel with another.
  static List<Rect> _apart(List<Rect> reached) {
    final apart = <Rect>[];
    for (var box in reached) {
      for (var i = 0; i < apart.length;) {
        final both = box.expandToInclude(apart[i]);
        final more = _area(both) - _area(box) - _area(apart[i]);
        if (more < _spared || box.overlaps(apart[i])) {
          apart.removeAt(i);
          box = both;
          i = 0;
        } else {
          i += 1;
        }
      }
      apart.add(box);
    }
    return apart;
  }

  static double _area(Rect box) => box.width * box.height;

  /// How many pixels a part of its own has to spare the image: what is drawn
  /// once more for every part, in each frame, is worth a quarter of a
  /// megabyte.
  static const double _spared = 65536;

  /// Where each of [parts] goes in the one image, and the image's size: the
  /// parts tallest first, each where its top ends lowest along the skyline
  /// the ones before it left ([_skyline]), at whichever of a few widths
  /// leaves the image smallest — the widest part's, that with the tallest
  /// of the others beside it, one more at a time, and that with the columns
  /// alone beside it (a page's scrollbar) — whole, or with every part wider
  /// than the room beside the widest cut in two where its halves fit that
  /// room ([_cut]).
  ///
  /// ↩️Each went beside the parts before it or under all of them, whichever
  /// left the image smaller, and a band a sheet lays its row in (card a-
  /// drag-holds-more-than-the-dock-once-on-master, 11-25) went under the
  /// region's whole part, the image as wide as the region and the grid's
  /// screen together: the timeline dock's image in a drag was 7.84M pixels
  /// for 6.72M of parts, 10.3M in a comma's. ↩️Before 10-27 each went under
  /// the one before, and a narrow stratum stacked under a wide one took the
  /// wide one's whole width.
  static _Packing packed(List<List<Rect>> parts) {
    final whole = [
      for (final (i, its) in parts.indexed)
        for (final part in its) (stratum: i, from: part),
    ]..sort((a, b) => _taller(a.from, b.from));
    if (whole.isEmpty) {
      return (
        pieces: List<List<_Piece>>.generate(parts.length, (_) => []),
        size: Size.zero,
      );
    }
    final widest = whole.reduce((a, b) => b.from.width > a.from.width ? b : a);
    // 🚨BY WHAT IT IS, NO TWO ALIKE (a stratum's parts share no pixel): a
    // part is a record, and a record has no identity to ask — compiled ahead
    // of time `identical` told the widest apart from itself (H108's measure
    // found the shape, 2026-11-30).
    final widths = <double>{widest.from.width};
    var beside = widest.from.width;
    var columns = widest.from.width;
    for (final part in whole) {
      if (part != widest) {
        beside += part.from.width;
        widths.add(beside);
        if (part.from.width * 4 < part.from.height) {
          columns += part.from.width;
        }
      }
    }
    widths.add(columns);
    _Packing? best;
    for (final width in widths) {
      final room = width - widest.from.width;
      final cut = _cut(whole, widest, room);
      // A cut that cuts nothing is the whole again, packed alike.
      for (final pieces in [whole, if (cut.length > whole.length) cut]) {
        final packing = _skyline(
          parts.length,
          pieces,
          width,
          under: best == null ? null : best.size.width * best.size.height,
        );
        if (packing != null) {
          best = packing;
        }
      }
    }
    return best!;
  }

  /// [parts] with each but [widest] that is wider than [room] cut into its
  /// two halves where they fit it — tallest first still.
  static List<({int stratum, Rect from})> _cut(
    List<({int stratum, Rect from})> parts,
    ({int stratum, Rect from}) widest,
    double room,
  ) => [
    for (final part in parts)
      if (part == widest ||
          part.from.width <= room ||
          (part.from.width / 2).ceilToDouble() > room)
        part
      else ...[
        (
          stratum: part.stratum,
          from: Rect.fromLTRB(
            part.from.left,
            part.from.top,
            part.from.left + (part.from.width / 2).ceilToDouble(),
            part.from.bottom,
          ),
        ),
        (
          stratum: part.stratum,
          from: Rect.fromLTRB(
            part.from.left + (part.from.width / 2).ceilToDouble(),
            part.from.top,
            part.from.right,
            part.from.bottom,
          ),
        ),
      ],
  ];

  /// The taller of two parts first, the wider of two as tall.
  static int _taller(Rect a, Rect b) {
    final height = b.height.compareTo(a.height);
    return height != 0 ? height : b.width.compareTo(a.width);
  }

  /// [pieces] of [strata] strata packed in turn into an image [width]
  /// wide: each where its top ends lowest over the tops the pieces before
  /// it left (the skyline), the lowest such place, then the leftmost —
  /// null where its image would be no smaller than [under].
  ///
  /// 🚨GIVEN UP ONCE IT CANNOT WIN (card a-still-layer-gap-capture-takes-
  /// a-timer-turn-after-every-cut-stand, 관제 2026-12-18): the image's
  /// width and height only grow as pieces are laid, so once their product
  /// reaches the smallest image so far, no piece after can make this one
  /// smaller — and only a smaller one is taken ([packed]). ↩️Every width
  /// was packed to its last piece: a dock packs at its widest part's
  /// width, and 68 rows tried 136 more, every piece of each.
  static _Packing? _skyline(
    int strata,
    List<({int stratum, Rect from})> pieces,
    double width, {
    double? under,
  }) {
    final skyline = _Skyline();
    final placed = List<List<_Piece>>.generate(strata, (_) => []);
    var used = 0.0;
    var height = 0.0;
    for (final (:stratum, :from) in pieces) {
      final place = skyline.lowest(from.width, width);
      placed[stratum].add((from: from, at: place));
      final right = place.dx + from.width;
      final bottom = place.dy + from.height;
      used = used > right ? used : right;
      height = height > bottom ? height : bottom;
      if (under != null && used * height >= under) {
        return null;
      }
      skyline.raise(place.dx, right, bottom);
    }
    return (pieces: placed, size: Size(used, height));
  }

  /// How many skyline steps the packings read since a test last counted
  /// ([debugStrataPacking]) — debug builds only.
  static int _stepsRead = 0;
}

/// A packing's skyline as steps, left to right: where each starts and how
/// far down it stands — kept in place as each piece is laid on it.
///
/// 🚨IN PLACE, NOT ANEW A PIECE (card a-still-layer-gap-capture-takes-a-
/// timer-turn-after-every-cut-stand, 관제 2026-12-18): a region's packing
/// lays every part once for each width it tries, and a dock has a part a
/// row — 137 parts and as many widths for 68 rows. ↩️Each piece laid made
/// the steps anew, a record a step: 🔬the Surface, a profile build, S5_BA
/// cut 352's 68 rows — a timer turn of 6–12 ms after a cut stood or the
/// wheel turned a notch, 40 of its 47 samples in the packing and the
/// collector often in it (검증/서피스 12-18).
final class _Skyline {
  final List<double> _xs = [0];
  final List<double> _ys = [0];

  /// What [lowest] keeps of the run it reads, made once.
  final List<int> _held = [];

  /// Where a piece [wide] across goes on this skyline of an image [width]
  /// wide: at the start of a step, where the steps it would stand over
  /// stand least far down — the leftmost of those as low.
  ///
  /// 🚨EACH STEP IS READ ONCE A PIECE (card a-play-jump-start-frame-packs-
  /// every-row-region-since-the-section-fix, 12-13). The steps a piece
  /// stands over are a run, and from one place to the next both ends of
  /// the run only move right — so how far down the run stands is kept as
  /// it moves, the steps it holds in the order they stand, each lower than
  /// the one before. ↩️Every place read every step again: a region told
  /// the boxes of the regions in it (c37ee300d) keeps what it paints over
  /// each above it, a part a row, and the timeline dock's 27 parts took
  /// 3.5 ms of a play-jump's start frame where its 13 had taken 1.0 (test
  /// VM).
  Offset lowest(double wide, double width) {
    final xs = _xs;
    final ys = _ys;
    final steps = xs.length;
    Offset? place;
    // The run from [first] up to [past]; [held] the steps in it that stand
    // further down than every step after them, from [head] on.
    var first = 0;
    var past = 0;
    final held = _held..clear();
    var head = 0;
    for (var step = 0; step < steps; step += 1) {
      final x = xs[step];
      final right = x + wide;
      if (right > width) {
        break;
      }
      while (past < steps && xs[past] < right) {
        assert(() {
          _StrataPacking._stepsRead += 1;
          return true;
        }());
        while (held.length > head && ys[held.last] <= ys[past]) {
          held.removeLast();
        }
        held.add(past);
        past += 1;
      }
      while (first < past && (first + 1 < steps ? xs[first + 1] : width) <= x) {
        first += 1;
      }
      while (held.length > head && held[head] < first) {
        head += 1;
      }
      final y = held.length > head ? ys[held[head]] : 0.0;
      if (place == null || y < place.dy) {
        place = Offset(x, y);
      }
    }
    return place!;
  }

  /// [left] to [right] raised to [bottom]: the steps it covers stand for
  /// one step at [left], and where no step starts at [right], one does
  /// there as far down as the last of them stood.
  void raise(double left, double right, double bottom) {
    final xs = _xs;
    final ys = _ys;
    var first = 0;
    while (first < xs.length && xs[first] < left) {
      first += 1;
    }
    var past = first;
    while (past < xs.length && xs[past] < right) {
      past += 1;
    }
    var over = past;
    while (over < xs.length && xs[over] <= right) {
      over += 1;
    }
    final after = over > 0 ? ys[over - 1] : 0.0;
    final startsAtRight = over > past;
    xs.removeRange(first, past);
    ys.removeRange(first, past);
    xs.insert(first, left);
    ys.insert(first, bottom);
    if (!startsAtRight) {
      xs.insert(first + 1, right);
      ys.insert(first + 1, after);
    }
  }
}

/// How a still region lays [parts] — each stratum's, none for one that
/// paints nothing — in its one image ([_StrataPacking.packed]): where each
/// stratum's pieces go, the image's size, and how many skyline steps the
/// packing read to say so (debug builds only).
@visibleForTesting
({List<List<({Rect from, Offset at})>> pieces, Size size, int stepsRead})
debugStrataPacking(List<List<Rect>> parts) {
  _StrataPacking._stepsRead = 0;
  final (:pieces, :size) = _StrataPacking.packed(parts);
  return (pieces: pieces, size: size, stepsRead: _StrataPacking._stepsRead);
}

/// A region's STRATA as taken — what it paints between one live tick and
/// the next, each a part of ONE image — and the ticks drawn live between
/// them: how they are taken and handed to the scene. [_StillLayer] says
/// when.
class _Strata {
  _Strata._({
    required this.image,
    required List<ui.Picture?> pictures,
    required this.ticks,
    required this.live,
    required this.fit,
  }) : _pictures = pictures;

  /// The one image every stratum is a part of — none where no stratum
  /// paints anything ([take]).
  final ui.Image? image;

  /// A picture per stratum that puts its part of [image] back, null where
  /// the stratum paints nothing — one more than [ticks]. Where each is one
  /// picture that stands apart, one for them all
  /// ([RenderStillRaster.apart]).
  final List<ui.Picture?> _pictures;

  /// The ticks drawn live between the strata, in the order the region
  /// paints them — and the same ticks as a set, for the signature.
  final List<_Tick> ticks;
  final Set<TickSceneLayer> live;

  /// Where the region sat on the device pixel grid when they were taken.
  final RasterGridFit fit;

  /// What [image] holds, in bytes.
  int get bytes => switch (image) {
    final image? => image.width * image.height * 4,
    null => 0,
  };

  /// The pictures [region] paints in the order it paints them, cut into
  /// strata at every tick [live] says is drawn live, each picture in the
  /// lowest stratum it can be drawn in ([_lay]) — with a refusal where a
  /// live tick stands under a layer whose effect is the GROUP's (a fade, a
  /// filter, a mask): cut there, the group would be drawn as parts. What
  /// each reaches is told on the device pixels of [fit] ([_reach]).
  ///
  /// Where they stand [apart], each picture is a stratum
  /// ([RenderStillRaster.apart]), and nothing among them ticks.
  static _Layout layoutOf(
    ContainerLayer region,
    bool Function(TickSceneLayer tick) live,
    RasterGridFit fit, {
    required bool apart,
  }) {
    final strata = <List<_Leaf>>[if (!apart) []];
    final ticks = <_Tick>[];
    final drawnLive = <TickSceneLayer>{};
    final refusals = <String>[];
    final path = <ContainerLayer>[];
    // A tick moving is drawn live WHOLE, the ticks inside it with it. One
    // that moves only because a tick inside it does is not moving — a tick
    // is asked what it draws itself ([_StillLayer._signatureOf]) — and the
    // walk goes on into it to that one. ↩️The innermost moving tick was
    // always the one drawn live, and an outer tick that moved on its own
    // was taken into the strata it left again on its next move: the
    // timeline's command bar, changing with every film frame, held ticks
    // that moved too, and the playing timeline took its image five times in
    // fifteen frames (10-12).
    void visit(Layer layer, Matrix4 toRegion, Rect clip) {
      switch (layer) {
        case TickSceneLayer() when live(layer):
          assert(!apart, 'a tick among pictures that stand apart');
          final under = path.where((above) => !_splits(above));
          if (under.isNotEmpty) {
            refusals.add(
              '${_spot(layer.offset & layer.size)} (${layer.debugCreator}): '
              'under ${under.first.runtimeType}',
            );
          }
          // Its box, not what it holds now: what it holds changes on every
          // frame it is drawn live.
          ticks.add((
            tick: layer,
            path: List.of(path),
            reach: _reach(toRegion, layer.offset & layer.size, clip, fit),
          ));
          drawnLive.add(layer);
          strata.add([]);
        case PictureLayer():
          final leaf = (
            picture: layer,
            path: List.of(path),
            reach: _reach(toRegion, layer.canvasBounds, clip, fit),
            within: null,
          );
          if (apart) {
            strata.add([leaf]);
          } else {
            _lay(leaf, strata, ticks, strata.length - 1);
          }
        case ContainerLayer():
          final inner = _inside(layer, toRegion);
          final within = _clipped(layer, toRegion, clip);
          path.add(layer);
          for (var child = layer.firstChild;
              child != null;
              child = child.nextSibling) {
            visit(child, inner, within);
          }
          path.removeLast();
        default:
      }
    }

    for (var child = region.firstChild;
        child != null;
        child = child.nextSibling) {
      visit(child, Matrix4.identity(), Rect.largest);
    }
    return (
      strata: strata,
      ticks: ticks,
      live: drawnLive,
      refusals: refusals,
      apart: apart,
    );
  }

  /// Where [layer] puts its children, from where it stands in the region.
  static Matrix4 _inside(ContainerLayer layer, Matrix4 toRegion) {
    final inner = toRegion.clone();
    switch (layer) {
      case TransformLayer(:final transform, :final offset):
        inner
          ..translateByDouble(offset.dx, offset.dy, 0, 1)
          ..multiply(transform ?? Matrix4.identity());
      case OffsetLayer(:final offset) || LeaderLayer(:final offset):
        inner.translateByDouble(offset.dx, offset.dy, 0, 1);
      default:
    }
    return inner;
  }

  /// Whether what stands under [layer] can be drawn in parts as the region
  /// had it — a tick live apart from its strata, a picture in a lower
  /// stratum than the one it was painted in — because what [layer] does to
  /// its children is done to each part alike. A fade, a filter or a mask is
  /// done to the GROUP: drawn apart, overlapping parts would show through
  /// each other.
  static bool _splits(ContainerLayer layer) => switch (layer) {
    OpacityLayer(:final alpha) => alpha == null || alpha == 255,
    ColorFilterLayer() ||
    ImageFilterLayer() ||
    ShaderMaskLayer() ||
    BackdropFilterLayer() => false,
    _ => true,
  };

  /// 🚨A PICTURE IS DRAWN UNDER EVERY LIVE TICK IT DOES NOT TOUCH (10-27,
  /// F-244-drag-start ③): which of two things is drawn first shows only
  /// where they overlap. A stratum was every picture painted between two
  /// live ticks, its part of the image the box all of them reach — so a
  /// splitter, two scrollbars and the dock's tab strip, painted after the
  /// timeline's cursor, made the top stratum as tall as the region, and
  /// with the ground and the rows under it the image was 2.9–3.6 times the
  /// region it shows (🔬the Surface: 3.0–3.7M pixels for a dock of 1.02M,
  /// taken in 11–60 ms at each drag's start — 저장 10-27). [leaf] goes down
  /// past a live tick, and past the pictures already in the stratum above
  /// that tick, only where it touches none of them, so nothing that
  /// overlaps is drawn in another order; and never out of a group whose
  /// effect is the group's ([_splits]).
  ///
  /// ⚠️As good as the reach: a picture reaches its boundary's whole box,
  /// whatever it drew (a picture says no more of itself), so a mark painted
  /// after a tick in a large boundary still holds its stratum at that box.
  /// Such a mark gets a layer of its own size — the timeline's frame area
  /// edge, cut-end line and out-of-cut wash, and the dock's tab strip
  /// (10-27).
  ///
  /// 🚨WHERE IT TOUCHES A LIVE TICK, IT IS CUT AT THE TICK'S BOX (11-25,
  /// card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again):
  /// by the same law, the piece of [leaf] inside the box stays over the
  /// tick, and the pieces around it go on down ([_around]) — each the
  /// picture drawn within its own box ([_Leaf.within]). ↩️A picture that
  /// touched a tick anywhere stayed over it whole: the few ops a large
  /// boundary paints after a scrollbar's sheet made a part of the region's
  /// whole size for every bar, and with the canvas's two panbars the
  /// timesheet's image was 3600×18984 — which the engine would not take.
  /// ⚠️The price is a picture drawn once more for each piece, in the image
  /// only.
  ///
  /// 🚨AND WHERE IT TOUCHES A PICTURE OVER THAT TICK, AT THAT PICTURE'S BOX
  /// (11-30, card dock-pixels-differ-between-runs-at-one-scroll-position-
  /// on-the-surface): the law once more — the piece inside the box stays
  /// over that picture, in its stratum, and the pieces around it go on
  /// down from there. ↩️A picture that touched one stayed with it whole.
  /// Told on whole device pixels ([_reach]), what stands edge to edge
  /// inside a pixel touches, and whole, the timeline dock's image grew
  /// from 1.64 to 2.51 times its region at a ratio of 0.9, 1.1 or 1.35;
  /// cut, it is 1.69 there, and the images of the whole workspace are 3–4%
  /// smaller at every ratio than they were told by the boxes and kept
  /// whole. ⚠️In more pieces: 124 pictures over 23 images became 176 at a
  /// ratio the boxes land on whole pixels at, 197 where they do not
  /// (🔬the workspace in a test, 1600×900, at 0.9 · 1 · 1.1 · 1.25 · 1.35 ·
  /// 1.5).
  static void _lay(
    _Leaf leaf,
    List<List<_Leaf>> strata,
    List<_Tick> ticks,
    int from,
  ) {
    var at = from;
    if (leaf.path.every(_splits)) {
      while (at > 0) {
        // What it is drawn after here and shares a pixel with: a picture
        // already in this stratum, or else the tick under it.
        final above = strata[at]
            .where((above) => _touch(leaf.reach, above.reach))
            .firstOrNull
            ?.reach;
        final tick = ticks[at - 1].reach;
        final over = above ?? (_touch(leaf.reach, tick) ? tick : null);
        if (over != null) {
          final inside = leaf.reach.intersect(over);
          if (inside == leaf.reach) {
            break;
          }
          strata[at].add(_cut(leaf, inside));
          for (final rest in _around(leaf.reach, inside)) {
            _lay(_cut(leaf, rest), strata, ticks, above == null ? at - 1 : at);
          }
          return;
        }
        at -= 1;
      }
    }
    strata[at].add(leaf);
  }

  /// The piece of [leaf] drawn within [box].
  static _Leaf _cut(_Leaf leaf, Rect box) =>
      (picture: leaf.picture, path: leaf.path, reach: box, within: box);

  /// What of [whole] lies outside [hole], a box of it: the bands above and
  /// below it as wide as [whole], and those beside it as tall as [hole].
  static List<Rect> _around(Rect whole, Rect hole) => [
    if (hole.top > whole.top)
      Rect.fromLTRB(whole.left, whole.top, whole.right, hole.top),
    if (hole.bottom < whole.bottom)
      Rect.fromLTRB(whole.left, hole.bottom, whole.right, whole.bottom),
    if (hole.left > whole.left)
      Rect.fromLTRB(whole.left, hole.top, hole.left, hole.bottom),
    if (hole.right < whole.right)
      Rect.fromLTRB(hole.right, hole.top, whole.right, hole.bottom),
  ];

  /// What [bounds], put in the region by [toRegion], can show of it: the
  /// device pixels they land on, cut to [clip] — whole pixels, outward, in
  /// the region's own units ([fit]) — empty where nothing of them shows.
  ///
  /// 🚨WHOLE DEVICE PIXELS, SO TWO THAT SHARE ONE TOUCH ([_touch]) — card
  /// a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-behind-
  /// their-labels, the frames at rest (검증 t12–t16 at 0.9): the timeline's
  /// layer bar stands beside the frame grid's screen, their boxes edge to
  /// edge at 411.3 device pixels, and the thumb's edge is in pixel 411 with
  /// the screen's first column. ↩️Where they landed, as they are laid out:
  /// boxes edge to edge overlap nowhere, so the thumb went down under the
  /// screen's tick ([_lay]) and the dock's image showed that pixel the
  /// screen's alone, where the dock drawn live — after its first scroll —
  /// shows the thumb's edge over it: 45/56/57 at rest before a scroll,
  /// 54/62/65 ever after. 🔬A picture after a live tick, edge to edge with
  /// it at 51.3: that pixel 77/125/53 drawn live, 23/179/53 from the image;
  /// at a whole pixel, the same. 🗣️유저 2026-11-07 (dock-pixels-differ-
  /// between-runs-at-one-scroll-position-on-the-surface-Q2): 「원인을 재서
  /// 그림 가장자리를 라이브와 맞춘다」.
  static Rect _reach(
    Matrix4 toRegion,
    Rect bounds,
    Rect clip,
    RasterGridFit fit,
  ) {
    final reach = MatrixUtils.transformRect(toRegion, bounds).intersect(clip);
    return reach.isEmpty
        ? Rect.zero
        : fit.logicalOf(fit.devicePixelsOf(reach));
  }

  /// [clip] cut again to what [layer] clips its children to, from where it
  /// stands in the region.
  static Rect _clipped(ContainerLayer layer, Matrix4 toRegion, Rect clip) {
    final cut = switch (layer) {
      ClipRectLayer(:final clipRect?, :final clipBehavior)
          when clipBehavior != Clip.none =>
        clipRect,
      ClipRRectLayer(:final clipRRect?, :final clipBehavior)
          when clipBehavior != Clip.none =>
        clipRRect.outerRect,
      ClipRSuperellipseLayer(:final clipRSuperellipse?, :final clipBehavior)
          when clipBehavior != Clip.none =>
        clipRSuperellipse.outerRect,
      ClipPathLayer(:final clipPath?, :final clipBehavior)
          when clipBehavior != Clip.none =>
        clipPath.getBounds(),
      _ => null,
    };
    return cut == null
        ? clip
        : clip.intersect(MatrixUtils.transformRect(toRegion, cut));
  }

  /// Whether two reaches share a pixel — never where either is empty.
  static bool _touch(Rect a, Rect b) =>
      !a.isEmpty && !b.isEmpty && a.overlaps(b);

  /// [layout]'s strata drawn into ONE image — each its own part of it, cut
  /// to the device pixels its pictures reach ([_StrataPacking.packed] says
  /// where) — and a picture per stratum that puts its part back where it
  /// was taken, 1:1 ([fit]), with [tint] over each where the repaints are
  /// shown.
  ///
  /// ⛔One image, not one a stratum: a snapshot costs a price of its own on
  /// the raster thread besides its pixels (1.6–2.0 ms on the real Windows
  /// app whatever its size, 09-25; on the Surface the pixels outweigh it —
  /// [StillRaster._lastCaptureFrame]), and a region cut at every tick has
  /// several strata.
  ///
  /// ⚠️What stands over a tick that is always live is taken like the rest: a
  /// frame grid's rows stand over the grid's screen, and a picture reaches its
  /// boundary's whole box ([_lay]), so the image holds what of the grid the
  /// dock shows a second time — 1.52 times the dock (11-09). ⛔Drawn as
  /// painted instead, in no image, it costs the raster twice what the part of
  /// the image saves: 🔬a stroke on S5_BA's cut 352 (main PC, profile), p50
  /// 1.7–2.2 → 3.5–3.7 ms quiet, 4.0–4.7 → 8.4–11.1 under 18 test processes.
  ///
  /// 🚨NO IMAGE OF NOTHING: a region whose live ticks are all it paints has
  /// none. A row of a panel is one tick, and a pointer coming onto any of
  /// its buttons cuts it out. ↩️An image of one pixel was taken of what was
  /// left, at the price a snapshot has whatever its size, for every row a
  /// pointer came onto (till 2027-01-02).
  static _Strata take(
    _Layout layout,
    Size size,
    RasterGridFit fit, {
    Color? tint,
  }) {
    final parts = _StrataPacking.partsOf(
      layout.strata,
      layout.apart ? null : size,
      fit,
    );
    final packing = _StrataPacking.packed(parts);
    final image = packing.size.isEmpty
        ? null
        : _imageOf(layout.strata, packing, fit);
    ui.Picture? putBack(Iterable<_Piece> pieces, Iterable<Rect> reached) {
      if (image == null || reached.isEmpty) {
        return null;
      }
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      fit.blitParts(canvas, image, [
        for (final (:from, :at) in pieces)
          (from: at & from.size, onto: fit.logicalOf(from)),
      ]);
      if (tint != null) {
        // 🗣️유저 11-22 (a-docks-repaint-tint-covers-its-rows-own-Q1):
        // 「지금대로 — 독이 다시 뜨면 독 안 전부가 그 색」 — the rows a dock
        // holds are tinted with it, not spared: they were rastered again
        // with it. Which row took its own picture is the probe's to say
        // (StillRaster.census), not the tint's.
        for (final device in reached) {
          canvas.drawRect(fit.logicalOf(device), Paint()..color = tint);
        }
      }
      return recorder.endRecording();
    }

    return _Strata._(
      image: image,
      pictures: layout.apart
          ? [
              putBack(
                packing.pieces.expand((its) => its),
                parts.expand((its) => its),
              ),
            ]
          : [
              for (final (i, its) in parts.indexed)
                putBack(packing.pieces[i], its),
            ],
      ticks: layout.ticks,
      live: layout.live,
      fit: fit,
    );
  }

  /// [strata] drawn in one image, each part of them where [packing] puts it.
  static ui.Image _imageOf(
    List<List<_Leaf>> strata,
    _Packing packing,
    RasterGridFit fit,
  ) {
    final builder = ui.SceneBuilder();
    for (var i = 0; i < strata.length; i += 1) {
      for (final (:from, :at) in packing.pieces[i]) {
        final place =
            Matrix4.translationValues(at.dx - from.left, at.dy - from.top, 0)
              ..scaleByDouble(fit.scale, fit.scale, 1, 1)
              ..translateByDouble(fit.shift.dx, fit.shift.dy, 0, 1);
        builder
          ..pushTransform(place.storage)
          ..pushClipRect(fit.logicalOf(from));
        _addLeaves(builder, strata[i]);
        builder
          ..pop()
          ..pop();
      }
    }
    final scene = builder.build();
    try {
      return scene.toImageSync(
        packing.size.width.round().clamp(1, 1 << 15),
        packing.size.height.round().clamp(1, 1 << 15),
      );
    } finally {
      scene.dispose();
    }
  }

  /// The strata in the order the region paints them, each live tick drawn
  /// between the two it stands between.
  void addTo(ui.SceneBuilder builder) {
    for (var i = 0; i < _pictures.length; i += 1) {
      final stratum = _pictures[i];
      if (stratum != null) {
        builder.addPicture(Offset.zero, stratum);
      }
      if (i < ticks.length) {
        _addTick(builder, ticks[i]);
      }
    }
  }

  void dispose() {
    for (final stratum in _pictures) {
      stratum?.dispose();
    }
    image?.dispose();
  }

  /// [leaves] added as the region had them — each under its layers, pushed
  /// again where the one before stood under others; a piece of a picture
  /// under its own clip, around them all ([_lay]).
  static void _addLeaves(ui.SceneBuilder builder, List<_Leaf> leaves) {
    final pushed = <ContainerLayer>[];
    final counted = <bool>[];
    void popTo(int depth) {
      while (pushed.length > depth) {
        pushed.removeLast();
        if (counted.removeLast()) {
          builder.pop();
        }
      }
    }

    for (final (:picture, :path, reach: _, :within) in leaves) {
      var common = 0;
      while (within == null &&
          common < pushed.length &&
          common < path.length &&
          identical(pushed[common], path[common])) {
        common += 1;
      }
      popTo(common);
      if (within != null) {
        builder.pushClipRect(within, clipBehavior: Clip.hardEdge);
      }
      for (var i = common; i < path.length; i += 1) {
        pushed.add(path[i]);
        counted.add(_push(builder, path[i]));
      }
      builder.addPicture(
        Offset.zero,
        picture.picture!,
        isComplexHint: picture.isComplexHint,
        willChangeHint: picture.willChangeHint,
      );
      if (within != null) {
        popTo(0);
        builder.pop();
      }
    }
    popTo(0);
  }

  /// [tick] drawn live, under the layers the region had above it — pushed
  /// again as the region pushed them, so it is clipped, moved and faded as
  /// it was in place.
  static void _addTick(ui.SceneBuilder builder, _Tick tick) {
    var pushed = 0;
    for (final layer in tick.path) {
      if (_push(builder, layer)) {
        pushed += 1;
      }
    }
    tick.tick._addAsItIs(builder);
    for (var i = 0; i < pushed; i += 1) {
      builder.pop();
    }
  }

  /// Pushes what [layer] does to its children, as its own `addToScene`
  /// would — false for a layer that pushes nothing.
  static bool _push(ui.SceneBuilder builder, ContainerLayer layer) {
    switch (layer) {
      case ClipRectLayer(:final clipRect?, :final clipBehavior)
          when clipBehavior != Clip.none:
        builder.pushClipRect(clipRect, clipBehavior: clipBehavior);
      case ClipRRectLayer(:final clipRRect?, :final clipBehavior)
          when clipBehavior != Clip.none:
        builder.pushClipRRect(clipRRect, clipBehavior: clipBehavior);
      case ClipRSuperellipseLayer(
            :final clipRSuperellipse?,
            :final clipBehavior,
          )
          when clipBehavior != Clip.none:
        builder.pushClipRSuperellipse(
          clipRSuperellipse,
          clipBehavior: clipBehavior,
        );
      case ClipPathLayer(:final clipPath?, :final clipBehavior)
          when clipBehavior != Clip.none:
        builder.pushClipPath(clipPath, clipBehavior: clipBehavior);
      case OpacityLayer(:final alpha?, :final offset):
        builder.pushOpacity(alpha, offset: offset);
      case ColorFilterLayer(:final colorFilter?):
        builder.pushColorFilter(colorFilter);
      case ImageFilterLayer(:final imageFilter?, :final offset):
        builder.pushImageFilter(imageFilter, offset: offset);
      case ShaderMaskLayer(:final shader?, :final maskRect?, :final blendMode?):
        builder.pushShaderMask(shader, maskRect, blendMode);
      case TransformLayer(:final transform?, :final offset):
        builder.pushTransform(
          (Matrix4.translationValues(offset.dx, offset.dy, 0)
                ..multiply(transform))
              .storage,
        );
      case OffsetLayer(:final offset) || LeaderLayer(:final offset):
        builder.pushOffset(offset.dx, offset.dy);
      default:
        return false;
    }
    return true;
  }

  /// [rect] in numbers — read the same in a profile build, where a [Rect]
  /// does not say what it is.
  static String _spot(Rect rect) =>
      '(${rect.left.round()}, ${rect.top.round()}) '
      '${rect.width.round()}×${rect.height.round()}';
}

/// A repaint boundary whose own layer is a tick ([TickSceneLayer]) — made
/// as large as the box, and told the box again every time it is laid.
mixin PaintsOnATick on RenderBox {
  /// The tick it lays the first time, as large as [size].
  TickSceneLayer tickOf(Size size);

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OffsetLayer? oldLayer,
  }) => switch (oldLayer) {
    final TickSceneLayer tick => tick.._size = size,
    _ => tickOf(size),
  };
}

/// 🚨WHAT A TICK MOVES IS DRAWN LIVE BETWEEN A STILL REGION'S STRATA, NOT IN
/// THEM (10-12, [TickLayer]'s layer): a cut playing changed the timeline's
/// dock on every film frame — its cursor, its playhead's writing, its
/// counter, each on a tick layer of its own — so the region was never still
/// and every frame drew all of it again. 🔬While a cut played the side
/// rails came from their images on 75 frames of 75 and the timeline's dock
/// on none; with the timeline folded, a playing frame's raster ran about
/// 1.5ms shorter (the user's layout, cut 302, 144Hz).
///
/// A still region is cut at every tick that is moving — that changed what
/// it holds within the last few dozen frames — and each part between two of
/// them is a part of the one image the region keeps, so everything that
/// overlaps is drawn in the order it was painted in, the ticks live in
/// their places (what touches nothing above it goes lower,
/// [_Strata._lay]). ↩️The
/// first way drew every tick OVER one image of everything else, and a tick
/// something painted after it covered had to stay in the image: a picture
/// layer's bounds are its boundary's whole box, not what it drew, so nearly
/// every tick in the timeline read as covered and the region was never
/// still (10-12).
class TickSceneLayer extends OffsetLayer {
  TickSceneLayer({required Size size, this.alwaysLive = false}) : _size = size;

  /// 🚨Drawn live between its region's strata in every frame, and not
  /// looked into: what it holds is not the region's image to keep, and
  /// says nothing of what it shows. A texture is this — the frame grid's
  /// screen (`timeline_grid_screen.dart`) drew a dock live for as long as it
  /// showed one, 🔬the raster's p50 0.80 → 2.45 ms under a stroke on a dock
  /// that did not change (S5_BA's cut 352, the main PC, 11-09). So is a
  /// region inside a region, which keeps an image of its own ([_StillLayer]).
  final bool alwaysLive;

  /// The box the tick paints in, at [offset] — what the region lays the
  /// pictures painted around it by ([_Strata._lay]).
  ///
  /// 🚨NO TICK WITHOUT ITS BOX, AND NONE HOLDING A BOX IT NO LONGER HAS
  /// (card a-tick-layer-can-be-made-without-its-box, 관제 12-13): it is
  /// made with one, and a boundary laying it again tells it its own
  /// ([PaintsOnATick]) — nowhere else is it written. ↩️It was a field of
  /// no size every maker had to set itself, six of them; the region inside
  /// a region did not (85914c92f), and the section bands painted over the
  /// rows went under them (the-section-ui-vanishes-from-the-timeline-and-
  /// conte-panels, 유저 12-12).
  Size get size => _size;
  Size _size;

  /// What the tick held the last time its region looked — its place, its
  /// layers and their pictures, as values — and the last frame it changed
  /// in ALONE, the rest of its region standing still ([_StillLayer._moving]).
  ///
  /// ⛔Not the frames it was added to a scene in: a tick is added again
  /// whenever anything under it changes, and a region drawing it live adds
  /// it on every frame itself.
  List<Object?>? _held;
  int _movedAloneAt = -_movingFor - 1;

  /// How long a tick that changed stays one that moves: a film frame's
  /// tick changes every few refreshes, a row's tile landing once.
  static const int _movingFor = StillRaster.maxStillFrames;

  /// The longest a tick stays one that moves, having learned
  /// ([_movedAloneIn]) — as far past the shortest as a region's wait goes
  /// past its own ([StillRaster.maxStillFrames]).
  static const int _movingForMost =
      _movingFor * (StillRaster.maxStillFrames ~/ StillRaster.stillFrames);

  /// How long the tick stays one that moves after it moved alone — longer
  /// where it was taken back and moved again before that paid
  /// ([_movedAloneIn]).
  int _staysMovingFor = _movingFor;

  /// Whether the strata last taken draw the tick live, and the frame they
  /// took it back into its stratum — null while it is drawn live, and for
  /// one that never was ([_takenIn]).
  bool _drawnLive = false;
  int? _takenBackAt;

  /// Whether the tick moved alone in the frames it stays one that moves
  /// for, counted back from [frame] — or is one always drawn live.
  bool _movingIn(int frame) =>
      alwaysLive || frame - _movedAloneAt <= _staysMovingFor;

  /// [frame] is one the tick changed in ALONE, the rest of its region
  /// standing still ([_StillLayer._noteWhoMovedAlone]).
  ///
  /// 🚨A TICK TAKEN BACK THAT MOVES AGAIN BEFORE THAT PAID STAYS LIVE TWICE
  /// AS LONG THE NEXT TIME; ONE THAT PAID, THE SHORTEST AGAIN (card
  /// a-frame-pick-recuts-and-rebakes-the-docks-ticks, 11-22) — the law a
  /// region's own image goes by (`_StillLayer._drop`), a tick at a time.
  /// Taken back into its stratum, a tick's next move is a change of the
  /// region's: the strata are thrown away and taken again in that frame
  /// (F-244-drag-start). The ruler's ticks and the cursor's move at every
  /// pick, the dock's tab strip's whenever the pointer comes over the dock
  /// — taken back in the rest after one pick, they cost the next pick an
  /// image in its frame, each. 🔬The real app, the main PC, S5_BA cut 352,
  /// 144 Hz, pick → 0.6 s hover → 1.5 s rest: 2.4 images of the bottom dock
  /// a cycle taken in a frame with the taking back left to a gap alone, 1.1
  /// with a tick's stay doubled each time it moved again. The law as it is
  /// written here, the same way on 11-23, 28 cycles a law, pick → hover /
  /// rest / stroke: 3.7 / 2.3 / 1.5 with the gap alone and 3.2 / 1.6 / 1.0
  /// with this; frames over 6.94 ms 365 against 260; no median frame
  /// longer but the rest's (2.60 → 2.68 ms). A stay changed 25 times in
  /// 120 cycles, and stood for cycles each time: the tab strip's, at 192
  /// frames, was not taken back in the rest at all.
  /// ⛔Not weight to take out for how seldom it changes: the gap alone was
  /// measured beside it, and takes more images.
  /// ⛔Not doubled alone: a stay that only grows ends with every tick drawn
  /// live in every frame (🔬the same run, every tick live: the raster's
  /// median 0.93 → 2.71 ms a frame, frames over 6.94 ms 300 → 663).
  void _movedAloneIn(int frame) {
    final takenBackAt = _takenBackAt;
    if (takenBackAt != null) {
      _staysMovingFor = frame - takenBackAt < StillRaster.framesToPay
          ? (_staysMovingFor * 2).clamp(_movingFor, _movingForMost)
          : _movingFor;
      _takenBackAt = null;
    }
    _movedAloneAt = frame;
  }

  /// The strata taken in [frame] draw the tick [live] — or take it back
  /// into its stratum, where they drew it live until now.
  void _takenIn(int frame, {required bool live}) {
    if (live) {
      _drawnLive = true;
      _takenBackAt = null;
    } else if (_drawnLive) {
      _drawnLive = false;
      _takenBackAt = frame;
    }
  }

  /// Adds the tick as its region just added it
  /// ([_StillLayer._addWhatChanged]).
  void _addAsItIs(ui.SceneBuilder builder) =>
      builder.addRetained(engineLayer!);

  /// Whether what the tick holds changed since its region last looked.
  bool _looked(List<Object?> held) {
    if (listEquals(held, _held)) {
      return false;
    }
    _held = held;
    return true;
  }
}
