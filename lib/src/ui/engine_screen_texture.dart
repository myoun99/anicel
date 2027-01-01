import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/rendering.dart'
    show
        ContainerLayer,
        Layer,
        MatrixUtils,
        PictureLayer,
        TextureLayer;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'dart:ui'
    show
        BlendMode,
        Canvas,
        FilterQuality,
        Offset,
        Paint,
        PictureRecorder,
        Rect,
        SceneBuilder,
        Size;
import 'package:gpu_engine/gpu_engine.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

import '../native/app_gpu_engine.dart';
import '../native/beneath_the_window.dart' show BeneathTheWindow, PlaceBeneath;
import '../native/screen_texture.dart';

/// How a screen's texture is opened: [ScreenTexture.open]. A test reads one
/// back through [ScreenTexture.debugOnSurface].
@visibleForTesting
Future<ScreenTexture> Function(GpuEngine engine, int width, int height)
debugOpenEngineScreen = ScreenTexture.open;

/// The layer a screen's texture is shown by. A test's draws what the texture
/// holds, read back: `flutter test` shows no texture.
@visibleForTesting
Layer Function({
  required Rect rect,
  required int textureId,
  required FilterQuality filterQuality,
})
debugLayerOfScreen = TextureLayer.new;

/// The step a screen's sides are rounded up to, in device pixels
/// (grid-on-the-engine ④ D1 ⑥, 관제 2026-11-09 08:07 E②): a panel dragged a
/// pixel at a time opens another texture once in this far, not at every
/// pixel.
const int _screenSideStep = 512;

/// Where a box lays the frame up on its texture
/// ([EngineScreenTexture.layerOf], [EngineScreenTexture.standing]): its
/// corner [from] what that frame was drawn for
/// ([ScreenTexture.shownFor]; null where none is up), one texel a device
/// pixel of [devicePixelRatio]. Of a frame seen beneath the window, it is
/// told over which place each frame of the app's laid the hole
/// ([laidOver]) — null where it laid none.
typedef FramePlace = ({
  Offset Function(Object? shownFor) from,
  double devicePixelRatio,
  void Function(PlaceBeneath? over) laidOver,
});

/// THE TEXTURE A BOX OF THE ENGINE'S PIXELS IS SHOWN THROUGH: opened once
/// the app's engine is open ([appGpuEngineOpen]) and the box [asks] for one,
/// its sides rounded up from what is [want]ed, and opened again where that
/// outgrows it — the one it replaces handed on or freed.
///
/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
/// 않고 새 장치를 열어 사본으로 되살린다」 — let go of with the engine it was
/// opened on, and opened again on the next ([StandsOnTheAppsEngine]): a
/// device shows nothing of another's.
final class EngineScreenTexture {
  /// A texture for a box that [asks] for one, [opened] telling that one has
  /// just been opened on an engine, [letGo] that the one open went with its
  /// engine, and [putUp] that a frame the GPU finished is up on it
  /// ([ScreenTexture.putUp]) — the box shows it by a paint, and draws the
  /// newest asked for meanwhile where it is [behind]. Its sides are rounded
  /// up a [sideStep]; one it outgrows is handed to [replaced] where that
  /// shows a frame, else freed once it is shown no more.
  EngineScreenTexture({
    required bool Function() asks,
    required void Function(GpuEngine engine) opened,
    required void Function() letGo,
    required void Function({required bool behind}) putUp,
    int? sideStep,
    void Function(ScreenTexture outgrown)? replaced,
  }) : _asks = asks,
       _opened = opened,
       _letGo = letGo,
       _putUp = putUp,
       _replaced = replaced,
       sideStep = sideStep ?? _screenSideStep;

  final bool Function() _asks;
  final void Function(GpuEngine engine) _opened;
  final void Function() _letGo;
  final void Function({required bool behind}) _putUp;
  final void Function(ScreenTexture outgrown)? _replaced;

  /// The step the texture's sides are rounded up to, in device pixels.
  final int sideStep;

  late final StandsOnTheAppsEngine _onTheEngine = StandsOnTheAppsEngine(
    letGo: _wentWithItsEngine,
    opened: (_) => unawaited(open()),
  );

  /// The texture open, if any.
  ScreenTexture? get texture => _texture;
  ScreenTexture? _texture;

  /// What the texture has to hold, in device pixels.
  /// The size the texture is to hold, in device pixels.
  (int, int) wanted = (0, 0);

  /// The size a texture is being opened at.
  (int, int)? _opening;
  bool _stopped = false;

  /// Whether the texture open holds what is wanted.
  bool get holdsWhatIsWanted {
    final (width, height) = wanted;
    final texture = _texture;
    return texture != null &&
        texture.width >= width &&
        texture.height >= height;
  }

  /// 🚨A BOX THAT TAKES ANOTHER'S PLACE TAKES ITS TEXTURE: [left] — one the
  /// box before this one left showing its frame ([PicturesLeftUp]) — is
  /// this box's own from here on where it is the very one that would be
  /// opened now ([_toOpen]). Nothing is opened, and what it shows stands
  /// till this box's own frame is up on it ([ScreenTexture.present]: the
  /// last frame put up stands meanwhile). False where it is not — another
  /// size, one being opened already, the box not asking — and [left] is
  /// the caller's still.
  ///
  /// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-
  /// driver-on-the-main-pc): 「이 ol부분 자주 무겁거나 튕기는거같은데」 ·
  /// 「코드보고도 원인 진단가능하다고 생각하니 그런부분 알아서 해줘」.
  /// ↩️It stood on what was left and opened a texture of its own beside
  /// it, the one left freed once its own showed a frame. 🔬A step across
  /// the middle of an O.L — the cut stood on passing from one of its two
  /// to the other, the partner's unit keyed by its cut — opened a screen
  /// the size of the canvas and freed one (브러시/렌더링's probe and 공통's
  /// whole-app run, no window, 12-01: three surfaces of 4608×3584, 198 MB
  /// opened and 198 MB let go at each crossing) — as the screens that take
  /// each other's place at a cut a run crosses and at Play and Stop do
  /// ([PicturesLeftUp]).
  bool took(ScreenTexture left) {
    if (_stopped ||
        _texture != null ||
        _toOpen != (left.width, left.height)) {
      return false;
    }
    _texture = left..putUp = _putUp;
    return true;
  }

  /// The frame up on the texture open, by a layer laid at [place]: null
  /// where none has been presented on it.
  Layer? standing(FramePlace place) {
    final texture = _texture;
    return texture == null || !texture.showsAFrame
        ? null
        : layerOf(texture, place);
  }

  /// A rect as big as [texture] around [shown], on device pixels: what it
  /// spares of the texture half to either side, on an axis where it spares
  /// any — from its start where it is the bigger. Where what is shown goes
  /// one [way] along an axis (1 on, -1 back), three quarters of it lie that
  /// way ([shareAhead]).
  static Rect windowOf(
    ScreenTexture texture,
    Rect shown, {
    Offset way = Offset.zero,
  }) {
    double startOf(double from, double to, int side, double way) =>
        from -
        (math.max(side - (to - from), 0) * (1 - shareAhead(way)))
            .floorToDouble();

    return Rect.fromLTWH(
      startOf(shown.left, shown.right, texture.width, way.dx),
      startOf(shown.top, shown.bottom, texture.height, way.dy),
      texture.width.toDouble(),
      texture.height.toDouble(),
    );
  }

  /// How much of what a texture spares lies on past what is shown, which
  /// goes [way] along the axis: half where it goes neither, three quarters
  /// where it goes on, a quarter where it goes back. ⛔Not all of it: the
  /// first step back would find none.
  static double shareAhead(double way) => 0.5 + way / 4;

  /// What [texture] shows now, laid at [place] — a box's own, or the
  /// picture another left up for it ([PicturesLeftUp]). Of a frame seen
  /// beneath the window ([ScreenTexture.shownBeneath]) that is a hole in
  /// what Flutter has drawn there, for it to be seen through, for as long
  /// as it stands where the hole is ([SeenThroughAHole]) — and so is a spot
  /// of one it is looked through at ([ScreenTexture.lookedThroughAt]).
  static Layer layerOf(ScreenTexture texture, FramePlace place) {
    Rect texels(int x, int y, int width, int height) =>
        place.from(texture.shownFor) +
            Offset(x / place.devicePixelRatio, y / place.devicePixelRatio) &
        Size(width / place.devicePixelRatio, height / place.devicePixelRatio);
    final rect = texels(0, 0, texture.width, texture.height);
    if (texture.shownBeneath != null) {
      return SeenThroughAHole(texture, rect, place.laidOver);
    }
    final shown = shownOver(rect, texture.textureId.value);
    return switch (texture.lookedThroughAt) {
      null => shown,
      (place: final beneath, spot: (final x, final y)) =>
        ContainerLayer()
          ..append(shown)
          ..append(
            LookedThrough(
              texels(x, y, GpuUnder.spotSide, GpuUnder.spotSide),
              rect.topLeft,
              beneath,
            ),
          ),
    };
  }

  /// The layer showing the frame up of the texture [textureId] over [rect]
  /// — every screen of the engine's, the canvas's and the frame grids',
  /// through the one seam a test reads a screen back by
  /// ([debugLayerOfScreen]): `flutter test` shows no texture.
  static Layer shownOver(Rect rect, int textureId) => debugLayerOfScreen(
    rect: rect,
    textureId: textureId,
    filterQuality: FilterQuality.none,
  );

  /// Hears of the app's engine from here on — again after a [stop]: a box
  /// taken off and put back asks for its texture again ([open]).
  ///
  /// 🚨frame-timing-overlay-hides-the-canvas (검증 2026-11-15: 「캔버스 자리가
  /// 통째로 어둡다 … 새 프로젝트를 열면 다시 그려진다」): a tree moved under
  /// another parent — the app rebuilt round it as the frame timing overlay
  /// is turned on — detaches its boxes and attaches them again. ↩️This only
  /// heard again: [stop] had marked the texture stopped for good, every
  /// open after it freed what it opened, and the canvas stayed dark till its
  /// boxes were made anew.
  void start() {
    _stopped = false;
    _onTheEngine.start();
  }

  /// Hears no more, and lets go of the texture — and of one on its way,
  /// which is freed as it comes.
  void stop() {
    _stopped = true;
    _opening = null;
    _onTheEngine.stop();
    _freed();
  }

  /// [stop], keeping the texture where it shows a frame: what the box
  /// showed last, the caller's now — left up for the screen that takes the
  /// box's place ([PicturesLeftUp]). Null where it showed none.
  ScreenTexture? stopLeavingItsFrame() {
    final texture = _texture;
    final up = texture != null && texture.showsAFrame;
    if (up) {
      _texture = null;
    }
    stop();
    return up ? texture : null;
  }

  /// The engine the texture was opened on is the app's no more: neither is
  /// the texture the box's, nor one being opened there, and the box is told.
  void _wentWithItsEngine() {
    _opening = null;
    _freed();
    _letGo();
  }

  /// The texture open is the box's no more, freed once it is shown no more.
  void _freed() {
    final texture = _texture;
    _texture = null;
    unawaited(texture?.free());
  }

  int _steppedUp(int side) => (side + sideStep - 1) ~/ sideStep * sideStep;

  /// The size to open a texture at: null where one is being opened at it,
  /// or none is to be — the engine shut, the box not asking, nothing to
  /// show, or the one held holds it.
  (int, int)? get _toOpen {
    final (width, height) = wanted;
    if (appGpuEngineOpen.value == null ||
        !_asks() ||
        holdsWhatIsWanted ||
        width <= 0 ||
        height <= 0) {
      return null;
    }
    final size = (_steppedUp(width), _steppedUp(height));
    return size == _opening ? null : size;
  }

  /// Opens the texture [_toOpen] says; the one it replaces is handed on
  /// ([replaced]) or freed once it is shown no more.
  ///
  /// 🚨ASKED AS A FRAME OF THE APP'S IS LAID OUT, IT IS OPENED ONCE THAT FRAME
  /// IS MADE: what is opened comes after the frame either way, so making it
  /// there only held the frame up. 🔬Card a-frames-build-takes-a-fifth-of-a-
  /// second-under-the-hand (12-31, S5_BA cut 352, main PC): its surfaces took
  /// 2–4 ms of the frame that crossed into a cut in 7 of 23, and 4–5 ms of
  /// one that came back to another project in 6 of 7.
  Future<void> open() async {
    final engine = appGpuEngineOpen.value;
    final asked = _toOpen;
    if (engine == null || asked == null) {
      return;
    }
    final held = _texture;
    _opening = asked;
    // ⚠️Asked of the engine too: one opened on an engine let go meanwhile
    // comes at the size the next is being opened at.
    bool isStillAsked() =>
        !_stopped &&
        _opening == asked &&
        identical(engine, appGpuEngineOpen.value);
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      await scheduler.endOfFrame;
      if (!isStillAsked()) {
        return;
      }
    }
    final (width, height) = asked;
    final opened = await debugOpenEngineScreen(engine, width, height);
    if (!isStillAsked()) {
      await opened.free();
      return;
    }
    _opening = null;
    _texture = opened..putUp = _putUp;
    // What the outgrown one shows stands till the new one shows its own.
    final handedOn = held != null && held.showsAFrame ? _replaced : null;
    handedOn?.call(held!);
    _opened(engine);
    if (handedOn == null) {
      await held?.free();
    }
  }
}

/// The frame up of [_texture], seen beneath the window, as Flutter's frames
/// have it over [_rect]: a hole.
///
/// 🚨★★★A HOLE IS LAID ONLY OVER THE PICTURE THAT STANDS BENEATH IT, and
/// where it does not stand there Flutter shows it itself
/// ([ScreenTexture.risesFromBeneath]) — in the same frame, whatever moved
/// it: the view's pan, a panel that opened, a box moved with all round it
/// and asked for no paint; and once nothing may be seen there any more
/// ([ScreenTexture.goesBeneath]): the switch thrown, or a frame that failed
/// there. ⚖️Asked as the frame is put together, for only then is it known
/// where in the window everything of it lies; and asked of the place alone,
/// so that no cause has to be told (관제 2026-12-23: 「창을 옮기거나 패널을
/// 열 때」). ↩️Moved, the hole went at once and the picture
/// beneath it a frame or two later: till then it was a hole over the
/// picture's old place, and past its edge over nothing.
final class SeenThroughAHole extends _LaysAHole {
  SeenThroughAHole(this._texture, super.hole, this._laidOver);

  final ScreenTexture _texture;
  final void Function(PlaceBeneath? over) _laidOver;

  /// Risen, the picture itself is laid till the box is painted again.
  @override
  void addToScene(SceneBuilder builder) {
    final beneath = _texture.shownBeneath;
    if (beneath != null &&
        !(_texture.goesBeneath && _standsOver(beneath, _over.topLeft))) {
      BeneathTheWindow.probe?.call('rises t${identityHashCode(_texture) % 9973} goes=${_texture.goesBeneath} beneath=$beneath over=${_over.topLeft}');
      _texture.risesFromBeneath();
      _laid = EngineScreenTexture.shownOver(_over, _texture.textureId.value);
    }
    final laid = _laid ??= _hole;
    laid.addToScene(builder);
    _laidOver(identical(laid, _hole) ? beneath : null);
  }
}

/// A hole over the spot of a frame the window is looked through at
/// ([ScreenTexture.lookedThroughAt]), Flutter showing the rest: laid where
/// the picture beneath stands under that frame, and else not at all.
final class LookedThrough extends _LaysAHole {
  LookedThrough(super.hole, this._frame, this._place);

  /// The corner of the frame the spot is of.
  final Offset _frame;
  final PlaceBeneath _place;

  @override
  void addToScene(SceneBuilder builder) {
    _laid = _standsOver(_place, _frame) ? _hole : null;
    _laid?.addToScene(builder);
  }
}

/// A layer that lays a hole [_over] a rect, asked as each frame is put
/// together whether the picture it is to show stands beneath it
/// ([SeenThroughAHole]).
sealed class _LaysAHole extends Layer {
  _LaysAHole(this._over) {
    final recorder = PictureRecorder();
    Canvas(recorder).drawRect(_over, Paint()..blendMode = BlendMode.clear);
    _hole.picture = recorder.endRecording();
  }

  final Rect _over;
  late final PictureLayer _hole = PictureLayer(_over);

  /// What the app's last frame laid here: the hole, or what stands in its
  /// place.
  @visibleForTesting
  Layer? get laid => _laid;
  Layer? _laid;

  @override
  bool get alwaysNeedsAddToScene => true;

  /// Whether [corner], in this layer's own space, lies in the window where
  /// [place] is: on its pixel, which a box between two pixels rounds to.
  bool _standsOver(PlaceBeneath place, Offset corner) {
    final around = <Layer>[this];
    for (var layer = parent; layer != null; layer = layer.parent) {
      around.add(layer);
    }
    final toTheWindow = Matrix4.identity();
    for (var at = around.length - 1; at > 0; at -= 1) {
      (around[at] as ContainerLayer).applyTransform(
        around[at - 1],
        toTheWindow,
      );
    }
    final at = MatrixUtils.transformPoint(toTheWindow, corner);
    const within = 0.5 + 1e-3;
    return (at.dx - place.x).abs() <= within &&
        (at.dy - place.y).abs() <= within;
  }

  @override
  void dispose() {
    _hole.dispose();
    super.dispose();
  }
}

/// 🚨★★★THE CANVAS'S PICTURE STANDS TILL THE SCREEN THAT TAKES ITS PLACE
/// PUTS ONE UP — the screen's own law ([ScreenTexture.present]: the last
/// frame put up stands meanwhile) across a screen made anew.
///
/// 🗣️F-365-Q2 (유저 2026-10-15): 「컷을 넘을 때도 직전 그림을 남기고」, and
/// F-599 (유저 2026-11-16): the conte's run showed a black frame on the
/// canvas at every cut it crossed. 🔬Measured on the Surface Pro 11 (S5 cut
/// 352 into 353): the film's unit of the cut coming in is a screen of its
/// own, and for its first paints it had nothing up — no texture yet, then
/// none of its frames finished — so the stage's floor showed through. The
/// same at Play and at Stop, where the editing canvas's screen and the
/// film's take each other's place.
///
/// The picture handed on is the canvas's own, on its paper
/// ([DemandedPicture.paintPaper]): the editing canvas's frame and the film's
/// stage — never the ghosts laid over it, nor a track over the stage. A
/// screen let go of leaves what it showed last here, and one that has put
/// none up yet stands on it till it has; what no screen takes in the frame
/// it was left in is freed after it. ⚠️Where two were left in one frame,
/// which stands for which is not known: neither is taken, and the screens
/// that come show their floor till they are up, as they did.
///
/// ⛔NOT KEPT PAST THAT FRAME — NOT WHILE ANOTHER TAB SHOWS ([_sweep]): the
/// canvas taken down whole (another tab picked, another project's canvas
/// shown) lets its screens go, and comes back on its floor — a dark grey
/// frame (🔬검증/서피스 12-01: 80–110 ms on the Surface). 🗣️유저 2026-12-01,
/// card a-dark-grey-frame-shows-for-a-moment-on-coming-back-to-a-tab: Q1
/// had the canvas keep the one picture it left and stand on it as it came
/// back; Q3 took that out the same day — 「뺀다 — 떠나면 전처럼 다 놓는다」 ·
/// 「하나하나가 소중하니까」. Not even one screen is held while it is away (a
/// side of the panel's device pixels + 384, rounded up to 512, × 4 bytes:
/// 25–37 MB on a tablet, 36.7 MB on the Surface maximized): the grey frame
/// is the cost the user took. ⛔Nor is the paper's colour laid first (Q1's
/// third way, not chosen).
final class PicturesLeftUp {
  final List<({ScreenTexture texture, GpuEngine? engine})> _left = [];
  bool _sweepAsked = false;

  /// [texture] — up on a screen of the canvas's picture let go of — kept
  /// for the screen that takes its place, till this frame is over.
  void left(ScreenTexture texture) {
    texture.putUp = null;
    _left.add((texture: texture, engine: appGpuEngineOpen.value));
    if (_sweepAsked) {
      return;
    }
    _sweepAsked = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _sweep());
  }

  /// The picture left up this frame for a screen of the canvas's picture
  /// that has none up, now that screen's — its own to draw on where it is
  /// the texture it would open ([EngineScreenTexture.took]), else its to
  /// stand on and free —: null where none was, or more than one, or it was
  /// left on an engine the app has let go.
  ScreenTexture? take() {
    if (_left.length != 1 ||
        !identical(_left.single.engine, appGpuEngineOpen.value)) {
      return null;
    }
    return _left.removeLast().texture;
  }

  // Whether its canvas stays or went away with its tab: freed (유저 12-01
  // Q3, the class's ⛔).
  void _sweep() {
    _sweepAsked = false;
    for (final (:texture, engine: _) in _left) {
      unawaited(texture.free());
    }
    _left.clear();
  }
}
