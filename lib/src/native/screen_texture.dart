import 'dart:async' show Timer, unawaited;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show
        ErrorDescription,
        FlutterError,
        FlutterErrorDetails,
        ValueListenable,
        ValueNotifier,
        visibleForTesting;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/laid_whole.dart';
import '../core/stroke_by_the_span.dart';
import '../core/stroke_times.dart';
import '../core/the_longest.dart';
import '../core/the_newest_kept.dart';
import '../core/ui_work_clock.dart';
import '../ui/debug/playhead_trace.dart' show PlayheadTrace;
import '../ui/debug/press_trace.dart' show PressTrace;
import 'beneath_the_window.dart';
import 'kept_on_its_engine.dart';
import 'out_of_flutters_hands.dart';
import 'screen_turns.dart';

/// A frame of a screen, by the number it was asked for by, what it was
/// drawn for, and where it is seen beneath the window — null in the app's
/// own frames ([ScreenTexture.present]).
typedef _Frame = ({int asked, Object? drawnFor, PlaceBeneath? beneath});

/// 🔬What a frame of a screen took on its way up, in microseconds
/// ([ScreenTexture.upMicros]): its [draw] — handing it to the engine, on the
/// thread that builds the app's frames —, the GPU [finish]ing it and this
/// isolate hearing so, and its [show] — the hand to Flutter, on that
/// thread again. ↩️On Android that thread waited in the draw for the
/// window's next image and in the show for the present, on the way builds
/// 1095 to 1097 showed a window by (rust/src/platform/android.rs).
/// Where the engine said how its done was waited, [went] says what the
/// finish went to ([ScreenFinish]).
typedef ScreenUp = ({int draw, int finish, int show, ScreenFinish? went});

/// 🔬A frame of a screen among the longest the GPU took to finish
/// ([ScreenTexture.longestUps]): what it took ([up]), when it went up —
/// microseconds since 1970, the clock the engine's submits are told by —
/// and what its engine said of its submits then
/// (`GpuEngine.unfinishedSubmits`: the newest it heard finished, each with
/// how long it was out, and every one not finished), empty where it had
/// none to ask.
typedef ScreenLong = ({ScreenUp up, int atMicros, String submits});

/// 🔬What a frame's finish went to, in microseconds — the four parts it is
/// made of: its done stood in turn on the engine's thread behind the
/// bodies handed there before it ([queued]), its poll stood in the driver
/// till the GPU had finished all that was submitted before it ([polled]) —
/// of any caller's, so the GPU's own work and whatever ran before it
/// alike —,
/// this isolate then heard so ([heard]), and the frame waited for the
/// canvas's other pictures to finish with it ([together]).
///
/// 🗣️유저 2026-11-24 (card the-galaxy-tab-canvas-went-slow-on-build-1095,
/// build 1102): a stroke's slowest frame finished in 80 ms where the
/// engine's own GPU and thread took 16 — and the finish was one number,
/// four things in it nothing told apart. 🗣️관제 the same day: 「모든가능성
/// 철저하게 검사해서 디버그화면 만들면되지」.
typedef ScreenFinish = ({int queued, int polled, int heard, int together});

/// 🔬HOW MANY FRAMES OF THE APP'S LATE A SCREEN'S FRAME IS LAID, after the
/// one that asked for it ([ScreenTexture.present]) — the newest of every
/// screen's: 0 where the frame that asked for it showed it, 1 where the
/// next one did; none for one drawn ahead, asked for by no frame. The
/// frame statistics read it (`FrameStats`, Settings ▸ Debug).
///
/// 🔬A frame asked for in a paint goes up once the GPU has finished it,
/// and that is heard only once the frame that asked has been built: a step
/// of a stroke laid in a frame is shown by the frame after (브러시/렌더링
/// 12-03, card push-every-hot-path-to-the-gpus-limit 07:3x). This says how
/// many on the device, not by the code.
abstract final class ScreenFramesLate {
  /// The newest of them, oldest first — [ScreenTexture.upsKept] at the
  /// most.
  static List<int> get newest => List.unmodifiable(_newest);
  static final _newest = TheNewest<int>(ScreenTexture.upsKept);

  /// A frame asked for in the app's frame [begunIn] is up: laid by that
  /// frame where it went up [inItsPaint], by the frame being made where one
  /// is ([_AlternatedTextures._framing]), else by the next.
  static void _up(int begunIn, {required bool inItsPaint}) {
    final begun = _AlternatedTextures._framesBegun;
    final layingIn = inItsPaint || _AlternatedTextures._framing
        ? begun
        : begun + 1;
    _newest.add(layingIn - begunIn);
  }
}

/// What the canvas view shows the engine's screen on: a texture of the
/// view's size in device pixels, and the way a frame drawn on it reaches
/// Flutter (screen-on-the-engine c6) — three surfaces, each a texture of
/// its own, drawn on in turn as Flutter is done reading them
/// ([ScreenTurns]), on every platform. The frame grids show their tiles
/// through one already (`TimelineGridScreenHost`, grid-on-the-engine ④).
///
/// ↩️TILL 2026-11-23 ANDROID ALONE SHOWED A SURFACEPRODUCER'S WINDOW —
/// one texture id for its life, a frame copied whole onto the window's
/// next image as it was put up. 🗣️유저 2026-11-23 「통일을 말한게
/// 언제적인데 아직도 안하고있냔얘기야」 (card
/// the-galaxy-tab-canvas-went-slow-on-build-1095, 길 A): one way. The
/// window also placed a frame's picture a frame apart from where the
/// layer tree put it — the raster took the window's newest image, the
/// tree the place of the frame before (card
/// panning-then-pen-jumps-the-android-canvas-a-frame, H68): a texture's
/// picture changes here by its id alone.
sealed class ScreenTexture with _DrawsAhead {
  ScreenTexture(
    this.width,
    this.height, {
    required int surfaces,
    required Future<GpuWaited?> Function()? done,
    bool Function(Duration bound)? doneWithin,
    GpuEngine? engine,
  }) : _bytes = width * height * 4 * surfaces,
       _done = done,
       _doneWithin = doneWithin,
       _engine = engine {
    _liveBytes += _bytes;
    _opened += 1;
    keepTheMoment(_openedAt);
  }

  /// What every screen open holds, in bytes, for the memory census
  /// (`every_counted_byte_is_censused`, 관제 2026-11-09 08:07 E①).
  static int get liveBytes => _liveBytes;
  static int _liveBytes = 0;

  int _bytes;

  /// It draws on [surfaces] more from here on.
  void _holdsMore(int surfaces) {
    final more = width * height * 4 * surfaces;
    _bytes += more;
    _liveBytes += more;
  }

  /// 🔬The screens' comings and goings, for the file a loss leaves
  /// ([lossLine]): how many have been opened and freed in all, and when
  /// the newest [momentsKept] of each were, in microseconds since 1970 —
  /// the clock the engine's submits are told by.
  ///
  /// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-
  /// driver-on-the-main-pc): 「코드보고도 원인 진단가능하다고 생각하니
  /// 그런부분 알아서 해줘」 — the driver reset as a scrub reached an O.L,
  /// 🔬where a Surface opened and freed a screen's three surfaces at every
  /// frame (검증 12-01 04:17), and the file the loss left said nothing of
  /// the screens: whether one had just been opened or freed could not be
  /// read off it.
  static int _opened = 0;
  static int _freedInAll = 0;
  static final _openedAt = TheNewest<int>(momentsKept);
  static final _freedAt = TheNewest<int>(momentsKept);

  /// How many screens have been opened and freed in all since the app
  /// began: counted at each, whether or not anything times the engine —
  /// what the debug window says of them, opened after the fact
  /// (`engineLines`), and what [lossLine] says.
  static ({int opened, int freed}) get comingsInAll =>
      (opened: _opened, freed: _freedInAll);

  /// What a loss's file says of the screens — how many stand open, their
  /// bytes, the surfaces let go and not freed yet ([surfacesGoing]), how
  /// many screens were opened and freed in all, and when: the newest
  /// [momentsKept] each was opened at, was let go of at, and had its
  /// surfaces freed at ([surfacesFreedAt]), oldest first, `—` where none:
  /// `screens open=N bytes=N surfaces-going=N opened=N freed=N
  /// opened-at=MICROS,… freed-at=MICROS,… surfaces-freed-at=MICROS,…`.
  ///
  /// ↩️It said the last of each alone, and how many there were in the two
  /// seconds before the line was written — 🔬five and six seconds after the
  /// driver's error in the two files read on 2026-12-23 (this card), so none
  /// ever: whether a screen had been let go just before the error could not
  /// be read off either.
  static String get lossLine {
    String moments(Iterable<int> at) => at.isEmpty ? '—' : at.join(',');
    final (:opened, :freed) = comingsInAll;
    return 'screens open=${opened - freed} bytes=$_liveBytes '
        'surfaces-going=$surfacesGoing opened=$opened freed=$freed '
        'opened-at=${moments(_openedAt)} freed-at=${moments(_freedAt)} '
        'surfaces-freed-at=${moments(surfacesFreedAt)}';
  }

  /// 🔬What the newest frames of every screen took from their draw to
  /// being put up, part by part ([ScreenUp]), oldest first, [upsKept] of
  /// them at the most; how many frames have been put up in all
  /// ([upsCounted]), and how many of those with a newer one asked for
  /// meanwhile ([upsBehindCounted]) — a screen behind what is asked of it.
  /// Flutter's own frame times say nothing of these: a screen's frame is
  /// the engine's work, on no thread of Flutter's. The frame statistics
  /// read them (`FrameStats`, Settings ▸ Debug).
  ///
  /// 🗣️유저 2026-11-21, on a Galaxy Tab out of this machine's reach (card
  /// the-galaxy-tab-canvas-went-slow-on-build-1095): 「캔버스조작, 즉
  /// 팬이나 줌이나 스트로크가 너무 느려졋어」 — and nothing the app showed
  /// said which were the slow ones, its screens' frames or Flutter's; nor,
  /// with one figure a frame (build 1096), which part of a screen's frame
  /// — and a build is a day's turn of that tablet.
  static List<ScreenUp> get upMicros => List.unmodifiable(_upMicros);
  static final _upMicros = TheNewest<ScreenUp>(upsKept);

  /// How many frames [upMicros] keeps: seconds of them, at a screen's rate.
  static const int upsKept = 240;

  static int get upsCounted => _upsCounted;
  static int _upsCounted = 0;

  static int get upsBehindCounted => _upsBehindCounted;
  static int _upsBehindCounted = 0;

  /// 🔬Every screen's waits for a surface Flutter can no longer read
  /// ([ScreenTurns]).
  static final ScreenWaits surfaceWaits = ScreenWaits();

  /// 🔬The way the newest screen opened reaches Flutter's screen
  /// ([GpuEngine.screenSaid]: on Android `ahb`, or `ahb no — ` and what
  /// stands in the way) and, where it could not open, why — the last
  /// refusal's own words: empty where none has been opened, as in
  /// `flutter test`. The frame statistics show it (Settings ▸ Debug).
  ///
  /// 🗣️유저 2026-11-23 (card the-galaxy-tab-canvas-went-slow-on-build-1095
  /// ⓑ): 「몇번을 임시빌드로 … 모든가능성 철저하게 검사해서 디버그화면
  /// 만들면되지」 — which way a device's screen went, and why not the other,
  /// read off the device instead of asked of a build.
  static String get path => switch (_refused) {
    null => _said,
    final why => '$_said  refused: $why',
  };
  static String _said = '';
  static String? _refused;

  /// The engine the newest screen was opened on, [path]'s, while it is
  /// live and not gone: what the debug screen checks the way on
  /// (`ScreenCheck`). Held weakly — the app lets an engine go.
  static GpuEngine? get engineOfThePath => switch (_pathsEngine?.target) {
    final engine? when !engine.isClosed && !engine.isGone => engine,
    _ => null,
  };
  static WeakReference<GpuEngine>? _pathsEngine;

  /// Test seam: a screen opened [said] that way — refused for [refused],
  /// where named.
  @visibleForTesting
  static void debugPathIs(String said, {String? refused}) {
    _said = said;
    _refused = refused;
  }

  /// 🔬Who is told what each place of a screen's engine took of each frame
  /// as it goes up ([GpuEngine.took]: since the frame before it went up,
  /// on whatever screen of that engine) — and while anyone is, each
  /// screen's engine is timed as its next frame is drawn
  /// ([GpuEngine.timesItsPlaces]), and no longer once no one is. The
  /// frame statistics' stages (`EngineStages`, Settings ▸ Debug).
  ///
  /// A timed engine waits for nothing to be timed (rust/src/took.rs): its
  /// frames are an untimed one's.
  static void Function(ScreenUp up, List<GpuPlaceTook> took)? tookAsItWentUp;

  /// The engine this screen's frames are drawn on: the one timed
  /// ([tookAsItWentUp]). None where a test reads a surface back with no
  /// engine named ([debugOnSurface]).
  final GpuEngine? _engine;

  static void _wentUp(ScreenUp up, String Function() submits) {
    StrokeByTheSpan.did(StrokeDid.up);
    PressTrace.pictureWentUp();
    _upsCounted += 1;
    _upMicros.add(up);
    longestUps.tell(
      up.finish,
      () => (
        up: up,
        atMicros: DateTime.now().microsecondsSinceEpoch,
        submits: submits(),
      ),
    );
  }

  /// What [engine] says of its submits now — nothing where there is
  /// none to ask.
  static String _submitsOf(GpuEngine? engine) =>
      engine == null || engine.isClosed ? '' : engine.unfinishedSubmits;

  /// 🔬The frames of every screen the GPU took the longest to finish
  /// since they were last forgotten, the longest first ([ScreenLong]):
  /// kept at each frame put up, whether or not anything times the engine
  /// — what the debug window says of them, opened after the fact
  /// (`engineLines`).
  ///
  /// 🗣️관제 2026-12-01 (card the-first-stroke-on-a-cel-just-moved-to-
  /// stalls-a-fifth-of-a-second): 「릴리스 · 창 없이 가를 숫자」. 🔬The
  /// stall — a fifth of a second on the thread that draws the app's
  /// screen, four first strokes of nine on a Surface Pro 11 — came only
  /// with the debug window shut, and [upMicros] holds the newest
  /// [upsKept] frames: a second or two of them, gone by the time the
  /// window is opened. Whether a frame of a screen's was as long on the
  /// GPU then, and what the engine had sent it, is what tells the
  /// engine's work from Flutter's own.
  static final TheLongest<ScreenLong> longestUps = TheLongest(longestKept);

  /// How many of the longest are kept.
  static const int longestKept = 8;

  /// Test seam: a frame put up as [up] says — [behind], with a newer one
  /// asked for meanwhile; its engine saying [submits] of its submits.
  @visibleForTesting
  static void debugWentUp(
    ScreenUp up, {
    bool behind = false,
    String submits = '',
  }) {
    _wentUp(up, () => submits);
    if (behind) {
      _upsBehindCounted += 1;
    }
  }

  /// Test seam: no frame put up yet.
  @visibleForTesting
  static void debugForgetUps() {
    _upMicros.clear();
    ScreenFramesLate._newest.clear();
    longestUps.forget();
    _upsCounted = 0;
    _upsBehindCounted = 0;
    surfaceWaits
      ..waits = 0
      ..waitMicros = 0
      ..readsPastTheBound = 0
      ..cuts = 0
      ..screensCut = 0
      ..heard = false
      ..untold = null;
  }

  /// A texture of [width] × [height] device pixels on [engine] — and the
  /// way it reaches Flutter's screen, or why it could not, told [path].
  static Future<ScreenTexture> open(
    GpuEngine engine,
    int width,
    int height,
  ) async {
    _said = engine.screenSaid;
    _pathsEngine = WeakReference(engine);
    try {
      final opened = await _AlternatedTextures.open(engine, width, height);
      surfaceWaits.untold = SharedTexture.untold;
      _refused = null;
      return opened;
    } on GpuRefused catch (refused) {
      _refused = refused.message;
      rethrow;
    }
  }

  /// Whether this platform's screens are laid BGRA, RGBA else: Apple's
  /// Flutter shows 32BGRA alone among RGB layouts
  /// (rust/src/platform/apple.rs), Linux's GL texture is GL_RGBA8 alone
  /// (rust/src/platform/linux.rs), Android's AHardwareBuffer is RGBA
  /// (rust/src/platform/android.rs), and on Windows the screen's bytes
  /// matched the GPU's in BGRA and not in RGBA (gpu-engine-feasibility ⑤,
  /// three runs: BGRA MATCH 3ed77c11, RGBA MISMATCH e20eea22).
  ///
  /// One fact for the screens and for the kernels compiled ahead of them
  /// (`appGpuCompositeKernels`, `appGpuGridKernels`): a pass that shows on
  /// a screen is compiled per layout, so a second answer is a second
  /// compile where the first screen is shown (🗣️관제 2026-11-10 18:14,
  /// gpu-canonical-store ⑦).
  static final bool bgra = !Platform.isLinux && !Platform.isAndroid;

  /// A surface of [width] × [height] on [engine] for a frame to be shown on
  /// and copied from — a picture for a file, a panel's ([GpuEngine
  /// .surfaceOfAShot]) —, its texels laid as this platform's screens' are:
  /// the pass that shows on it is the screens'.
  static GpuSurface surfaceOfAShot(GpuEngine engine, int width, int height) =>
      engine.surfaceOfAShot(width, height, bgra: bgra);

  /// A surface of [width] × [height] on [engine], made as this platform's
  /// screens are: what the debug screen's check shows and reads back.
  static GpuSurface surfaceOf(
    GpuEngine engine,
    int width,
    int height, {
    bool asTheDriverChooses = false,
  }) => engine.surface(
    width,
    height,
    bgra: bgra,
    asTheDriverChooses: asTheDriverChooses,
  );

  /// [surface] alone, presented onto and shown by no texture Flutter
  /// knows: what a test reads a screen back from ([GpuSurface.fingerprint])
  /// — `flutter test` registers no texture. The surface stays the test's;
  /// [id] is the texture id its layer names, and [nextId] the one a frame
  /// presented goes on to show by, [id] again unless named.
  ///
  /// A frame drawn on it is shown as soon as it is drawn, where no [done]
  /// is named: a test reads the surface back, and a read waits for the GPU
  /// as a read does. Named, a frame is shown once [done] has ended — the
  /// way the app's textures show it ([GpuEngine.done]).
  @visibleForTesting
  factory ScreenTexture.debugOnSurface(
    GpuSurface surface, {
    int id,
    int? nextId,
    Future<GpuWaited?> Function()? done,
    bool Function(Duration bound)? doneWithin,
    GpuEngine? engine,
  }) =
      _SurfaceTexture;

  /// [surfaces], by the texture id each is shown by, drawn on in turn — a
  /// frame on the next of them, shown by that one's id — as the app's
  /// screens draw on three (`ScreenTurns`): what a test reads a frame back
  /// from that was drawn on a surface holding another frame's
  /// ([drawnOnLast]). As [debugOnSurface] in all else.
  @visibleForTesting
  factory ScreenTexture.debugInTurn(
    Map<int, GpuSurface> surfaces, {
    Future<GpuWaited?> Function()? done,
    bool Function(Duration bound)? doneWithin,
    GpuEngine? engine,
    bool Function()? readByFlutter,
  }) =
      _SurfaceTexture.inTurn;

  /// The app's own screen on [surfaces], each shown by the texture of its
  /// place in [textures]: no `flutter test` registers one. [more] makes
  /// what it draws on besides, once a frame of its is seen beneath the
  /// window, and [oneMore] once one lacked a read.
  @visibleForTesting
  factory ScreenTexture.debugAlternated(
    List<GpuSurface> surfaces,
    List<SharedTexture> textures,
    GpuEngine engine, {
    Future<ScreenSurfaces> Function()? more,
    Future<ScreenSurfaces> Function()? oneMore,
  }) => _AlternatedTextures._(
    (surfaces: surfaces, textures: textures),
    surfaces.first.width,
    surfaces.first.height,
    engine,
    more: more,
    oneMore: oneMore,
  );

  final int width;
  final int height;

  /// The id a `Texture` widget shows the frame last put up by.
  ValueListenable<int> get textureId;

  /// What the frame put up was drawn for ([present]).
  Object? get shownFor => _frames.shown?.drawnFor;

  /// What the frame drawn last was drawn for — the one the GPU has still
  /// to finish, else the one up: null where none has been drawn, or the
  /// one drawn was never finished and none is up.
  Object? get drawnLastFor => (_frames.laying ?? _frames.shown)?.drawnFor;

  /// Where the frame up is seen beneath the window, its corner at that pixel
  /// of the window's — null where Flutter shows it, or none is up.
  PlaceBeneath? get shownBeneath =>
      _risen == shownAsked ? null : _frames.shown?.beneath;

  /// Whether the frame up was drawn to be seen beneath the window, risen
  /// from there since or not ([risesFromBeneath]).
  bool get isDrawnToBeBeneath => _frames.shown?.beneath != null;

  /// Whether the frame begun last was: the one being drawn, else the one up.
  bool get wasLastDrawnToBeBeneath =>
      (_frames.laying ?? _frames.shown)?.beneath != null;

  /// The frame up, seen beneath the window till now, is Flutter's to show
  /// from here on: the very picture seen there, on the surface it was drawn
  /// on — whole, for the frame after it is drawn on another
  /// ([ScreenTurns.shown]).
  ///
  /// 🚨★★★WHAT TAKES THE PLACE OF THE PICTURE SEEN BENEATH HOLDS ITS INK
  /// ALREADY (관제 2026-12-23: 「한 화면이 떠나는 조건은 센 프레임 수가
  /// 아니라, 다른 화면이 같은 잉크를 담고 실제로 섰다는 사실이어야 합니다」):
  /// nothing is drawn for it, and nothing waited for.
  ///
  /// ⚠️Up before the GPU was through with it ([_upAsItGoes]), it is waited
  /// for here, bounded: Flutter reads it on a device of its own, in no order
  /// with ours.
  void risesFromBeneath() {
    if (shownBeneath == null) {
      return;
    }
    if (_going != null) {
      _doneWithin?.call(
        const Duration(microseconds: ScreenTurns.readBoundMicros),
      );
    }
    _risen = shownAsked;
    _showTheOneUp();
    BeneathTheWindow.left(this);
  }

  /// Which frame, seen beneath the window till then, rose
  /// ([risesFromBeneath]).
  int? _risen;

  /// Whether no frame of Flutter's shown from here on is one laid before the
  /// frame up was: one that shows it is drawn, its GPU through with that one
  /// — or it is seen beneath the window, through the hole the last of them
  /// laid. False where Flutter does not say.
  bool get isShownByNow => shownBeneath != null || _isReadByFluttersGpu;

  /// Whether Flutter's GPU has read the frame up in one of its frames.
  bool get _isReadByFluttersGpu => false;

  /// Whether a frame of its can be seen beneath the window now
  /// ([BeneathTheWindow]).
  bool get goesBeneath => BeneathTheWindow.takes(this, _engine);

  /// Whether one can be once no other screen's is ([BeneathTheWindow.isSeen]).
  bool get mayGoBeneath => BeneathTheWindow.isSeen(_engine);

  /// Whether the window is to be looked through at a spot of a frame that
  /// stands still ([looksThrough]).
  bool get isToBeLookedThrough =>
      _lookedThrough != shownAsked && BeneathTheWindow.asksForALook(_engine);

  /// Has the window looked through at [spot], a spot's corner on the frame
  /// up, which stands at [place] — once, however often the frame that stands
  /// still is laid, and once more after a rest where nothing was found
  /// ([BeneathTheWindow.untilTheNextLook]). [layAgain] has it laid again, a
  /// hole over the spot or none ([lookedThroughAt]).
  ///
  /// 🚨NOT THE NEXT FRAME'S ALONE TO ASK: a look can fall on what lies over
  /// the canvas for a moment — a window of the app's that fades as it goes,
  /// a panel over that spot —, and a canvas at rest draws no other frame
  /// till the first stroke, which then goes up in the app's own (card
  /// the-first-strokes-after-the-app-opens-run-twelve-ms-later).
  void looksThrough({
    required PlaceBeneath place,
    required (int, int) spot,
    required void Function() layAgain,
  }) => unawaited(_looksThrough(place, spot, layAgain));

  Future<void> _looksThrough(
    PlaceBeneath place,
    (int, int) spot,
    void Function() layAgain,
  ) async {
    _nextLook?.cancel();
    final up = _drawnOnLast;
    if (up == null || _frames.laying != null) {
      return;
    }
    final asked = _lookedThrough = shownAsked;
    bool stands() =>
        !_freed &&
        _frames.laying == null &&
        shownAsked == asked &&
        shownBeneath == null;
    await BeneathTheWindow.looksThrough(this, _engine, (
      picture: up,
      place: place,
      spot: spot,
      stands: stands,
      layAgain: layAgain,
    ));
    if (stands() && BeneathTheWindow.asksForALook(_engine)) {
      _nextLook = Timer(BeneathTheWindow.untilTheNextLook, () {
        if (stands()) {
          _lookedThrough = null;
          layAgain();
        }
      });
    }
  }

  Timer? _nextLook;

  /// The frame looked through last, by its number.
  int? _lookedThrough;

  /// Where on the frame up the spot is that a hole is to be laid over now,
  /// and where the picture beneath it stands — null where it is looked
  /// through at none, and over a frame that came after the one that lies
  /// beneath marked: the hole would show the one before.
  ({PlaceBeneath place, (int, int) spot})? get lookedThroughAt =>
      _lookedThrough == shownAsked
      ? BeneathTheWindow.lookedThroughAt(this)
      : null;

  /// What the target the frame begun last was drawn on holds of it, as who
  /// drew it said ([GpuSurface.kept]) — that frame's, the one
  /// [drawnLastFor] tells of, or nothing known: none where it was given up
  /// ([present]), and none of the frame up after it.
  Object? get drawnLastKept => _drawnOnLast?.kept;

  /// The target the frame begun last was drawn on, null where none has
  /// been: what the next frame takes from, where its own target holds
  /// nothing of it (`EngineStackScreen.show`'s `last`). As the next is
  /// begun, the GPU has finished this one, or finishes it before that one
  /// ([_upAsItGoes]) — or it was given up and holds nothing known
  /// ([GpuSurface.kept]).
  GpuSurface? get drawnOnLast => _drawnOnLast;

  /// Ends once the GPU has finished what a frame submitted, with how the
  /// wait went ([GpuWaited]): null where a frame is shown as soon as it is
  /// drawn ([debugOnSurface]).
  final Future<GpuWaited?> Function()? _done;

  /// Whether the GPU finished, within a bound, all that a frame submitted —
  /// this isolate waiting that long and no longer ([GpuEngine.doneWithin]):
  /// what puts a frame up in the paint that asked for it ([present]'s
  /// `upWithin`). Null where none can be waited for so.
  final bool Function(Duration bound)? _doneWithin;

  /// How the done of the frame begun last went, and when — since its draw
  /// began — this isolate heard it ([ScreenFinish]). Frames are drawn one
  /// at a time ([_frames]) and each is put up only once its done is heard —
  /// but those up as they go, which keep no word here ([_upAsItGoes]) —, so
  /// what is here as one is put up is its own.
  ({GpuWaited? waited, int heard})? _itsDone;

  /// 🚨★★★A FRAME IS PUT UP ONCE THE GPU HAS FINISHED IT, and the last one
  /// put up stands meanwhile ([LaidWhole] — the shape tool's law, I-69-Q4ⓒ):
  /// the frames asked for, the one being drawn and the one Flutter shows.
  ///
  /// 🗣️a-float-in-hand-draws-the-frame-as-it-stands-Q2 (유저 2026-11-12):
  /// 「z로 직선 그을때나 같은 규칙. ui로서는 바로 작동하지만 정확함을 요구하는
  /// 그림은 끝나는대로 준비함 … 어긋나는거 ok」 — the box, its handles and the
  /// cursor follow the pen, drawn by Flutter; under them the screen shows
  /// the frame the GPU finished last. ↩️[present] waited for the GPU on the
  /// thread that builds the app's frames, every frame: 🔬on the Surface Pro
  /// 11 ≈19 ms of a frame's 22 while a float was dragged over the whole of
  /// S5 cut 352 — UI, input and every other paint held up with it.
  late final LaidWhole<int, _Frame> _frames = LaidWhole(
    begin: _begin,
    holds: (laid, asked) => laid.asked == asked,
  );
  int _asked = 0;

  /// The number the frame asked of this screen last was asked by
  /// ([present]) — 0 where none was. A box that takes the screen over from
  /// another (`EngineScreenTexture.took`) tells its own frames by it: the
  /// ones asked after.
  int get askedLast => _asked;

  /// The number the frame up was asked by ([askedLast]) — 0 where none is
  /// up.
  int get shownAsked => _frames.shown?.asked ?? 0;

  /// Whether a frame asked for is on its way up: being drawn, or waiting
  /// for a surface to be drawn on ([_surfaceTaken]).
  bool get comesUp => _frames.laying != null || _waitsForASurface;

  /// Since the draw of the frame begun last began, and how long that draw
  /// took ([upMicros]).
  Stopwatch _sinceItsDraw = Stopwatch();
  int _itsDrawMicros = 0;

  /// The frame of the app's the frame begun last was begun in
  /// ([ScreenFramesLate]).
  int _itsFrameBegun = 0;

  /// The target the frame begun last was drawn on: the one a frame the
  /// GPU did not finish leaves holding nothing known ([GpuSurface.kept]).
  /// Frames are drawn one at a time ([_frames]), so it is that frame's
  /// till the next is begun.
  GpuSurface? _drawnOnLast;

  /// The frame up that the GPU has still to be through with, by its number
  /// ([_upAsItGoes]) — null where it is through with the one up.
  int? _going;

  /// Whether the GPU was no longer about the frame heard done last than that
  /// frame was on its way there ([_weigh]).
  bool _gpuKeepsUp = false;

  /// The frame being begun: its draw, what it is drawn for, and where it is
  /// to be seen beneath the window.
  ({
    void Function(GpuSurface next) draw,
    Object? drawnFor,
    PlaceBeneath? beneath,
  })?
  _beginning;

  /// Told once a frame the GPU finished is up — and whether another was
  /// asked for meanwhile: that one is drawn where it is asked for again
  /// ([present]), at a paint, as every frame is.
  void Function({required bool behind})? putUp;

  bool _freed = false;

  @override
  ScreenTexture get _screen => this;

  /// [draw]s the next frame onto what Flutter is not showing — what it was
  /// drawn for told by [drawnFor] — and puts it up once the GPU has
  /// finished it, telling [putUp]. [draw] submits its work and waits for
  /// none of it ([GpuScreen.showStack], [GpuGridLay.lay]). Asked while one is
  /// being drawn, it draws nothing: the newest asked is drawn once that one
  /// is up, where it is presented again.
  ///
  /// 🚨A frame that cannot be drawn or finished — the GPU past the
  /// engine's limit (`Engine::wait`), the device gone — leaves Flutter
  /// showing what it showed and is reported by name, and whatever is
  /// painting goes on. 🗣️관제 2026-11-08, after a pin stood 13 minutes in
  /// that wait: 「멈춘 화면보다 이름 있는 실패」.
  ///
  /// When the frame finished goes up, [upTogether] says, told the GPU's
  /// done — as soon as it is, where none is named: what puts up the
  /// pictures of one canvas together (`PicturesUpTogether`).
  ///
  /// 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3 (유저
  /// 2026-12-04, 「(가) 상한까지만 기다린다」): WHERE [upWithin] IS NAMED, A
  /// FRAME THE GPU FINISHES WITHIN IT IS UP IN THE PAINT THAT ASKED FOR IT —
  /// this isolate waiting that long and no longer ([GpuEngine.doneWithin]),
  /// and [putUp] told nothing: who asked shows it now. One the GPU has not
  /// finished by then goes up once it has, as every frame does. The grid's
  /// screen names it (`_RenderGridScreen._layAt`); the canvas keeps the law
  /// above.
  ///
  /// WHERE [beneath] IS NAMED, THE FRAME IS SEEN BENEATH THE WINDOW, at
  /// that place ([BeneathTheWindow], which says whether one can be) — from
  /// the compositor's next frame on, whatever
  /// the app's frames do. All else is as it was: one at a time, up once the
  /// GPU has finished it, and Flutter shows the one before till then — but
  /// that one drawn where the one up stands already may be up as it goes, and
  /// [goesAhead] is told of it then ([_upAsItGoes]). Where none is named,
  /// none is.
  void present(
    void Function(GpuSurface next) draw, {
    Object? drawnFor,
    Future<void> Function(Future<void> done)? upTogether,
    Duration? upWithin,
    PlaceBeneath? beneath,
    void Function(Future<void> through)? goesAhead,
  }) {
    assert(
      upWithin == null || upTogether == null,
      'a frame up in its paint is up alone',
    );
    StrokeByTheSpan.did(StrokeDid.asked);
    final overTheOneUp = beneath != null && beneath == shownBeneath;
    _beginning = (draw: draw, drawnFor: drawnFor, beneath: beneath);
    final bool began;
    try {
      if (_frames.laying == null && !_surfaceTaken()) {
        // None Flutter is done reading: it is drawn where it is asked for
        // again, once one is — told as a frame up behind ([putUp]).
        return;
      }
      began = UiWorkClock.timed(UiWork.screens, () => _frames.ask(++_asked));
    } on StateError catch (error, stack) {
      _report(error, stack);
      return;
    } finally {
      _beginning = null;
    }
    if (!began) {
      return;
    }
    final itsDone = _done;
    if (itsDone == null) {
      // Up in the paint that drew it, which shows it: nobody to tell.
      _putUp(inItsPaint: true);
      return;
    }
    final done = beneath == null ? itsDone : () => _timed(itsDone());
    if (upWithin != null && (_doneWithin?.call(upWithin) ?? false)) {
      _itsDone = (waited: null, heard: _sinceItsDraw.elapsedMicroseconds);
      _putUp(inItsPaint: true);
      return;
    }
    if (overTheOneUp && _gpuKeepsUp && goesAhead != null) {
      _upAsItGoes(done, goesAhead);
      return;
    }
    _putUpOnceDone(done, upTogether);
  }

  /// 🚨★★★A STEP SEEN BENEATH THE WINDOW IS UP AS IT GOES TO THE GPU, where
  /// the one up stands there already: [present]'s road for it. The compositor
  /// shows it once the GPU is through with it, whatever this isolate does by
  /// then, and whatever is drawn after it comes after it on the GPU too —
  /// nothing of it is left for this isolate to do. So the next may be drawn
  /// meanwhile; how many go at once is [goesAhead]'s to say, told of each by
  /// when the GPU is through with it (`PicturesUpTogether.goesAhead`).
  ///
  /// 🗣️유저 2026-12-25 (card the-line-stands-within-ten-ms-of-the-pen): 「펜
  /// 따라오는거 1자리수도 가능한가? 진짜 극한으로하면」. ↩️Each was up once this
  /// isolate had heard the GPU was through with it, and the next waited for
  /// that: 🔬on a busy machine (2026-12-26, a cut of 63 rows, 1200 px/s) the
  /// line stood 2.8 ± 0.6 ms further behind the pen for it.
  ///
  /// ⛔ONLY WHERE THE GPU KEEPS UP ([_weigh]): where it is what a step waits
  /// for, one begun beside another only stands behind it there, holding
  /// samples older than those it would hold begun later.
  void _upAsItGoes(
    Future<GpuWaited?> Function() done,
    void Function(Future<void> through) goesAhead,
  ) {
    final (since, draw, on) = (_sinceItsDraw, _itsDrawMicros, _drawnOnLast);
    final through = done();
    goesAhead(through);
    if (!_standsUp(inItsPaint: true)) {
      return;
    }
    final asked = _going = shownAsked;
    void isThrough() => _going = _going == asked ? null : _going;
    unawaited(
      through.then(
        (waited) {
          isThrough();
          _weigh(draw, waited);
          final own = since.elapsedMicroseconds - draw;
          _tellItWentUp(
            asked: asked,
            inItsPaint: true,
            up: (
              draw: draw,
              finish: own,
              show: 0,
              went: _finishWent(waited, own: own, together: 0),
            ),
          );
        },
        onError: (Object error, StackTrace stack) {
          isThrough();
          _failedBeneath(error, stack, on);
          if (!_freed) {
            // What stands there is not known: drawn again, by the app.
            putUp?.call(behind: true);
          }
        },
      ),
    );
  }

  /// [through], a frame's seen beneath the window: when the GPU was through
  /// with it is told to the stroke whose step it shows ([StrokeTimes]).
  static Future<GpuWaited?> _timed(Future<GpuWaited?> through) {
    if (StrokeTimes.goesUp() case final up?) {
      final asked = StrokeTimes.now;
      through.then((waited) {
        if (waited case (:final queuedMicros, :final polledMicros)) {
          up(asked + queuedMicros + polledMicros);
        }
      }).ignore();
    }
    return through;
  }

  /// Weighs the frame heard done last, [draw] microseconds in this isolate's
  /// hands: whether the GPU was no longer about it than it was on its way
  /// there — in those hands, and behind what the engine's thread had before
  /// it. A frame that says nothing of its wait is one the GPU was behind on.
  ///
  /// Two at once put a step up sooner while none of them stands behind the
  /// other for long: with the GPU at no more than half of a step's way, the
  /// next comes to it as it gets through with the one before.
  void _weigh(int draw, GpuWaited? waited) => _gpuKeepsUp =
      waited != null && waited.polledMicros <= draw + waited.queuedMicros;

  /// A frame that was to be seen beneath the window, drawn [on] that target,
  /// was not finished: none goes there again, and the next drawn on its
  /// target is drawn whole — what the GPU did of it is not known.
  void _failedBeneath(Object error, StackTrace stack, GpuSurface? on) {
    _report(error, stack);
    BeneathTheWindow.refused();
    on?.kept = null;
  }

  /// Puts the frame begun last up once the GPU has finished it — told by
  /// [done], up with the pictures [upTogether] holds where it is named —
  /// and tells [putUp]: [present]'s road for a frame not up in its paint.
  void _putUpOnceDone(
    Future<GpuWaited?> Function() done,
    Future<void> Function(Future<void> done)? upTogether,
  ) {
    final finished = done().then((waited) {
      _itsDone = (waited: waited, heard: _sinceItsDraw.elapsedMicroseconds);
      _weigh(_itsDrawMicros, waited);
    });
    unawaited(
      (upTogether?.call(finished) ?? finished).then(
        (_) {
          if (_freed) {
            return;
          }
          _putUp(inItsPaint: false);
          final behind = _frames.behind;
          if (behind) {
            _upsBehindCounted += 1;
          }
          putUp?.call(behind: behind);
        },
        onError: (Object error, StackTrace stack) {
          _report(error, stack);
          if (_frames.laying?.beneath != null) {
            BeneathTheWindow.refused();
          }
          // What the GPU did of a frame it did not finish is not known:
          // the next drawn on its target is drawn whole.
          _drawnOnLast?.kept = null;
          if (_freed) {
            return;
          }
          // Given up whether or not anyone is told: a call on no one runs
          // none of its arguments, and the frame stayed the one being
          // drawn — nothing after it began (2026-11-22).
          final behind = _frames.layingGivenUp();
          putUp?.call(behind: behind);
        },
      ),
    );
  }

  _Frame _begin(int asked) {
    StrokeByTheSpan.did(StrokeDid.begun);
    final (:draw, :drawnFor, :beneath) = _beginning!;
    _engine?.timesItsPlaces(tookAsItWentUp != null);
    _sinceItsDraw = Stopwatch()..start();
    void drawn(GpuSurface next) {
      _drawnOnLast = next;
      draw(next);
      // What the frame wrote, handed over where Flutter shows another
      // texture than the one drawn on ([GpuSurface.settle]) — before the
      // done the frame goes up by.
      next.settle();
      if (beneath != null) {
        BeneathTheWindow.show(this, _engine, next, beneath);
        _isSeenBeneath();
      }
    }

    // What its pictures are composed by and what shows them go to the GPU as
    // one ([GpuEngine.inOneSubmit]).
    final engine = _engine;
    engine == null || engine.isClosed
        ? _draw(drawn)
        : engine.inOneSubmit(() => _draw(drawn));
    _itsDrawMicros = _sinceItsDraw.elapsedMicroseconds;
    _itsFrameBegun = _AlternatedTextures._framesBegun;
    return (asked: asked, drawnFor: drawnFor, beneath: beneath);
  }

  void _putUp({required bool inItsPaint}) {
    final heard = _sinceItsDraw.elapsedMicroseconds;
    if (!_standsUp(inItsPaint: inItsPaint)) {
      return;
    }
    final itsDone = _itsDone;
    _tellItWentUp(
      asked: shownAsked,
      inItsPaint: inItsPaint,
      up: (
        draw: _itsDrawMicros,
        finish: heard - _itsDrawMicros,
        show: _sinceItsDraw.elapsedMicroseconds - heard,
        went: itsDone == null
            ? null
            : _finishWent(
                itsDone.waited,
                own: itsDone.heard - _itsDrawMicros,
                together: heard - itsDone.heard,
              ),
      ),
    );
  }

  /// The frame begun last is the one up from here on. Never let go of
  /// unseen: each frame is asked for by a number of its own, so what is up is
  /// never of the one asked for last.
  bool _standsUp({required bool inItsPaint}) {
    if (_frames.laid() == null) {
      return false;
    }
    ScreenFramesLate._up(_itsFrameBegun, inItsPaint: inItsPaint);
    _show();
    if (shownBeneath == null) {
      BeneathTheWindow.left(this);
    }
    return _showsAFrame = true;
  }

  /// Tells of the frame [asked] for by that number, which the GPU is through
  /// with, what it took on its way [up].
  void _tellItWentUp({
    required int asked,
    required bool inItsPaint,
    required ScreenUp up,
  }) {
    _wentUp(up, () => _submitsOf(_engine));
    PlayheadTrace.screenWentUp(
      this,
      asked: asked,
      inItsPaint: inItsPaint,
      took: up,
    );
    final (told, engine) = (tookAsItWentUp, _engine);
    if (told != null && engine != null) {
      told(up, engine.took());
    }
  }

  /// What the finish of a frame went to ([ScreenFinish]): its [own], from its
  /// draw till its done was heard, by how the engine [waited] for it — null
  /// where it kept no word of that — and [together], till the canvas's other
  /// pictures were finished with it.
  static ScreenFinish? _finishWent(
    GpuWaited? waited, {
    required int own,
    required int together,
  }) {
    if (waited == null) {
      return null;
    }
    final (:queuedMicros, :polledMicros) = waited;
    return (
      queued: queuedMicros,
      polled: polledMicros,
      heard: own - queuedMicros - polledMicros,
      together: together,
    );
  }

  /// A frame of its goes beneath the window.
  void _isSeenBeneath() {}

  /// Whether a surface the next frame can be drawn on is taken — else it
  /// waits for one ([ScreenTurns]).
  bool _surfaceTaken();

  /// Whether it waits for one so.
  bool get _waitsForASurface;

  /// [draw] onto the surface taken.
  void _draw(void Function(GpuSurface next) draw);

  /// What was drawn last is what Flutter shows — or what is seen beneath
  /// the window ([shownBeneath]), Flutter showing none of it.
  void _show();

  /// Flutter shows the frame up ([risesFromBeneath]).
  void _showTheOneUp();

  /// Whether a frame has been presented: till one is, [textureId] shows
  /// nothing drawn.
  bool get showsAFrame => _showsAFrame;
  bool _showsAFrame = false;

  /// Test seam: how many frames have been drawn on this screen, where a
  /// test reads it back ([debugOnSurface]) — null on the app's own.
  @visibleForTesting
  int? get debugFramesDrawn => null;

  /// What the frames drawn on it by [engine] are drawn from, kept between
  /// them ([GpuSheets]): made at the first frame that asks, made again for
  /// a frame of another engine, and freed with it — a test's screen
  /// ([debugOnSurface]) as the app's.
  GpuSheets sheetsOn(GpuEngine engine) => _sheets.of(engine);

  final _sheets = KeptOnItsEngine<GpuEngine, GpuSheets>(
    GpuSheets.new,
    (sheets) => sheets.free(),
  );

  /// Frees the texture, once Flutter shows it no more — a frame the GPU
  /// is still drawing put up nowhere, though where the GPU fails it that
  /// is reported by name as ever ([present]).
  Future<void> free() {
    _sheets.free();
    _nextLook?.cancel();
    _freed = true;
    BeneathTheWindow.left(this);
    _liveBytes -= _bytes;
    _freedInAll += 1;
    keepTheMoment(_freedAt);
    return _free();
  }

  Future<void> _free();
}

/// A frame of a screen that could not be drawn or finished, reported by
/// name ([ScreenTexture.present]).
void _report(Object error, StackTrace stack) => FlutterError.reportError(
  FlutterErrorDetails(
    exception: error,
    stack: stack,
    library: 'screen texture',
    context: ErrorDescription('drawing the next frame of a screen'),
  ),
);

/// 🚨A FRAME DRAWN AHEAD OF WHERE A SCREEN WILL STAND, put up the moment it
/// stands there ([putUpAhead]) — the frame up from then on, as a frame put
/// up is: made without being laid by [ScreenTexture.present], it stands as
/// what is asked for ([LaidWhole.stand]), and a frame being laid meanwhile
/// is let go of unseen once whole.
///
/// 🔬Card a-page-turn-while-playing-takes-a-long-frame-on-the-surface
/// (관제 12-01): a page a playing run turns to was laid in the frame it
/// turned in, and up only once the GPU had finished it, so every row of
/// that frame drew its cells itself — 53–78 pictures drawn on the CPU and
/// sent up in one frame (Surface Pro 11, 150%, S5_BA cut 352), the frames
/// that first drew them 21–53 ms in the render pass. Drawn ahead, it is up
/// in the frame the turn comes in.
///
/// On a surface Flutter does not show, taken out of the turn while it holds
/// it ([ScreenTurns.hold]). ⚠️Put up past [ScreenTexture._putUp]: what a
/// frame took on its way up ([ScreenTexture.upMicros]) counts no frame
/// drawn ahead, whose draw was seconds before it went up (브러시/렌더링
/// 12-01 14:14).
mixin _DrawsAhead {
  /// The screen it draws ahead on: itself.
  ScreenTexture get _screen;

  /// Draws a frame ahead for [drawnFor]: false where none is taken — none
  /// free, a frame being drawn ([ScreenTexture.present] draws one at a
  /// time), or one held already. [whole] is told once the GPU is through
  /// with it, or refused it — whether or not it is held by then; now, where
  /// a frame is shown as soon as it is drawn.
  ///
  /// What [draw] throws comes out of here, nothing held.
  bool drawAhead(
    void Function(GpuSurface next) draw, {
    required Object drawnFor,
    void Function()? whole,
  }) {
    final screen = _screen;
    if (screen._freed ||
        _ahead != null ||
        screen._frames.laying != null ||
        !_aheadTaken()) {
      return false;
    }
    final ahead = _ahead = _Ahead(drawnFor);
    try {
      _drawAhead((next) {
        ahead.on = next;
        draw(next);
        next.settle();
      });
    } on Object {
      letGoOfAhead();
      rethrow;
    }
    final done = screen._done;
    if (done == null) {
      ahead.finished = true;
      whole?.call();
      return true;
    }
    unawaited(
      done().then(
        (_) {
          ahead.finished = true;
          whole?.call();
        },
        onError: (Object error, StackTrace stack) {
          _report(error, stack);
          if (identical(_ahead, ahead)) {
            letGoOfAhead();
          }
          whole?.call();
        },
      ),
    );
    return true;
  }

  /// What the frame drawn ahead was drawn for, once the GPU has finished
  /// it — null where none is held, or it is not finished yet.
  Object? get aheadFor => switch (_ahead) {
    _Ahead(:final drawnFor, finished: true) => drawnFor,
    _ => null,
  };

  /// The target the frame drawn ahead is on, once the GPU has finished it —
  /// null as [aheadFor] is.
  GpuSurface? get aheadOn => switch (_ahead) {
    _Ahead(:final on, finished: true) => on,
    _ => null,
  };

  /// The frame drawn ahead is up — the one [ScreenTexture.shownFor] tells
  /// from here on, [standingFor] what it stands for by now where that is not
  /// all it was drawn for — where the GPU has finished it: false, and
  /// nothing changed, where it has not or none is held.
  bool putUpAhead({Object? standingFor}) {
    final (screen, ahead) = (_screen, _ahead);
    if (screen._freed || ahead == null || !ahead.finished) {
      return false;
    }
    _ahead = null;
    final asked = ++screen._asked;
    screen._frames.stand((
      asked: asked,
      drawnFor: standingFor ?? ahead.drawnFor,
      beneath: null,
    ), asked);
    // What the next frame takes from, and what a pan is served by.
    screen._drawnOnLast = ahead.on;
    _showAhead();
    BeneathTheWindow.left(screen);
    screen._showsAFrame = true;
    return true;
  }

  /// The frame drawn ahead, unseen, is let go of: its surface is drawn on
  /// in turn again.
  void letGoOfAhead() {
    if (_ahead == null) {
      return;
    }
    _ahead = null;
    _releaseAhead();
  }

  _Ahead? _ahead;

  /// Whether a surface a frame drawn ahead can be drawn on is taken and
  /// held ([drawAhead]) — none waited for.
  bool _aheadTaken();

  /// [draw] onto the surface held for the frame ahead.
  void _drawAhead(void Function(GpuSurface next) draw);

  /// What was drawn ahead is what Flutter shows.
  void _showAhead();

  /// The surface held for the frame ahead is in the turn again.
  void _releaseAhead();
}

/// A frame drawn ahead ([_DrawsAhead.drawAhead]): what it was drawn for,
/// and whether the GPU has finished it.
final class _Ahead {
  _Ahead(this.drawnFor);

  final Object drawnFor;

  /// The target it is drawn on, from its draw on.
  GpuSurface? on;
  bool finished = false;
}

/// What a screen is drawn on by turns, and the texture Flutter shows each by.
typedef ScreenSurfaces = ({
  List<GpuSurface> surfaces,
  List<SharedTexture> textures,
});

/// 🚨A TEXTURE A SURFACE, EACH REGISTERED ONCE, the widget switching between
/// them (gpu-engine-feasibility ⑤ — 보드/인프라, 11-06 03:00, an RTX 4080,
/// release, three runs): Flutter opens a texture again only when its
/// handle changes (external_texture_d3d.cc:84), so one texture's two slots
/// opened a handle at every frame — raster p50 0.99 · 1.18 · 0.86 ms
/// against 0.78 · 0.65 · 0.56 ms for two textures —, and one surface alone
/// is written while Flutter may still read it. Which is drawn on next is
/// [ScreenTurns]'s: three, as Flutter's own producer keeps.
final class _AlternatedTextures extends ScreenTexture {
  static Future<_AlternatedTextures> open(
    GpuEngine engine,
    int width,
    int height,
  ) async {
    Future<ScreenSurfaces> made(int many) => _made(engine, width, height, many);
    final more = GpuUnder.surfacesMore;
    return _AlternatedTextures._(
      await made(_surfacesKept),
      width,
      height,
      engine,
      more: more == 0 ? null : () => made(more),
      oneMore: () => made(1),
    );
  }

  /// What is made before a refusal is let go of: a screen half made is
  /// none.
  static Future<ScreenSurfaces> _made(
    GpuEngine engine,
    int width,
    int height,
    int many,
  ) async {
    final surfaces = <GpuSurface>[];
    final textures = <SharedTexture>[];
    try {
      for (var i = 0; i < many; i++) {
        surfaces.add(engine.surface(width, height, bgra: ScreenTexture.bgra));
      }
      for (final surface in surfaces) {
        textures.add(await SharedTexture.register(surface));
      }
    } on Object {
      unawaited(outOfFluttersHands(textures, surfaces));
      rethrow;
    }
    return (surfaces: surfaces, textures: textures);
  }

  _AlternatedTextures._(
    this._on,
    int width,
    int height,
    GpuEngine engine, {
    required Future<ScreenSurfaces> Function()? more,
    required Future<ScreenSurfaces> Function()? oneMore,
  }) : _more = more,
      _oneMore = oneMore,
      _shown = ValueNotifier(_on.textures.first.id),
      super(
        width,
        height,
        surfaces: _on.surfaces.length,
        done: engine.done,
        doneWithin: engine.doneWithin,
        engine: engine,
      ) {
    // The first texture is the one the widget names till a frame is up: in
    // Flutter's trees from the start, no frame is drawn on it first.
    _turns.shown(0, _framesBegun);
    _open += 1;
  }

  /// The one shown, the one let go of last and the one drawn on
  /// ([ScreenTurns]).
  static const int _surfacesKept = 3;

  /// Grown once, where the compositor holds surfaces too ([_isSeenBeneath]).
  final ScreenSurfaces _on;
  final ValueNotifier<int> _shown;

  /// How those are made that it draws on besides once a frame of its is seen
  /// beneath the window ([GpuUnder.surfacesMore]): none where there are
  /// none, or they are made.
  Future<ScreenSurfaces> Function()? _more;

  /// The compositor holds what it shows and what it is to show next, and
  /// with those out of the turn a step would wait for one: made at the first
  /// frame that goes there, for a screen whose frames never do has no use
  /// of them.
  @override
  void _isSeenBeneath() {
    if (_more case final more?) {
      _more = null;
      unawaited(_drawsOnMore(more()));
    }
  }

  /// How the one is made that it draws on besides once a frame of its lacked
  /// a read alone ([ScreenTurns.lacksARead]): none once it is.
  ///
  /// 🗣️관제 2026-12-24 (card a-fast-scrub-shows-pictures-of-frames-ahead):
  /// 「묻고, 다 읽힌 것에만 그리고, 모자랄 때만 한 장 더」. ⛔Not from the start:
  /// a screen whose reader is never behind has no use of it. ⛔And not a wait
  /// for the reader, by the app or on the GPU's queue: under load a stroke
  /// went up 12 times a second by the one, not 30.
  Future<ScreenSurfaces> Function()? _oneMore;

  void _lacked() {
    if (_oneMore case final oneMore? when _turns.lacksARead) {
      _oneMore = null;
      unawaited(_drawsOnMore(oneMore()));
    }
  }

  Future<void> _drawsOnMore(Future<ScreenSurfaces> more) async {
    final ScreenSurfaces made;
    try {
      made = await more;
    } on GpuRefused {
      // On those it has, then: a step waits at times.
      return;
    }
    final (:surfaces, :textures) = made;
    if (_freed) {
      await outOfFluttersHands(textures, surfaces);
      return;
    }
    _on.surfaces.addAll(surfaces);
    _on.textures.addAll(textures);
    _turns.grow(surfaces.length);
    _holdsMore(surfaces.length);
  }

  late final ScreenTurns _turns = ScreenTurns(
    _on.surfaces.length,
    unread: (surface) =>
        _on.textures[surface].unread +
        _on.surfaces[surface].unreadBeneath +
        (_isReadByFlutter(surface) ? 1 : 0),
    micros: () => _clock.elapsedMicroseconds,
    counted: ScreenTexture.surfaceWaits,
  );

  /// Whether Flutter's GPU may still read [surface] by the last of its frames
  /// that shows it ([FluttersFrames], Windows'): submitted, and under load
  /// still to be drawn. Drawn over then, that frame showed a picture some
  /// frames later in its place (card
  /// a-fast-scrub-shows-pictures-of-frames-ahead). One whose last such frame
  /// has yet to begin is held back by the frames alone, whatever this says
  /// ([ScreenTurns.take]).
  bool _isReadByFlutter(int surface) => switch (_turns.submittedBy(surface)) {
    null => false,
    final frame => !_engine!.isThroughWithFlutters(
      _drawnAsFramesBegan.by(frame),
    ),
  };

  @override
  bool get _isReadByFluttersGpu => switch (_on.textures[_up].firstReadIn) {
    null => false,
    final frame => _engine!.isThroughWithFlutters(frame),
  };

  /// The surface the next frame is drawn on ([_surfaceTaken]).
  int _next = 0;

  /// The surface the frame up is on.
  int _up = 0;

  @override
  ValueListenable<int> get textureId => _shown;

  @override
  bool _surfaceTaken() {
    _ticking();
    if (_turns.take(_framesBegun) case final surface?) {
      _next = surface;
      return true;
    }
    _lacked();
    if (_waiting.add(this)) {
      _looksAgain();
    }
    return false;
  }

  /// Whether what it waits for is the compositor's read alone, of a surface
  /// seen beneath the window till another was: no frame of the app's brings
  /// that, and none is asked for.
  ///
  /// 🔬A frame was, at each such wait, till 2026-12-30 (Galaxy Tab, 21
  /// strokes, a cursor over the canvas): 178 frames of the app's that drew
  /// nothing new, each on the GPU the next steps waited for (card
  /// a-stroke-is-timed-from-the-pens-touch-on-every-device).
  bool get _waitsForTheCompositorAlone => switch (_turns.lacked) {
    null => false,
    final surface =>
      _on.textures[surface].unread == 0 && !_isReadByFlutter(surface),
  };

  @override
  bool get _waitsForASurface => _waiting.contains(this);

  @override
  void _draw(void Function(GpuSurface next) draw) => draw(_on.surfaces[_next]);

  @override
  void _show() => _showOn(_next);

  @override
  void _showTheOneUp() => _showOn(_up);

  void _showOn(int surface) {
    final byFlutter = shownBeneath == null;
    if (byFlutter) {
      final texture = _on.textures[surface];
      texture.show(0);
      _shown.value = texture.id;
    }
    _up = surface;
    _turns.shown(surface, _framesBegun, byFlutter: byFlutter);
  }

  /// The surface held for the frame drawn ahead ([ScreenTurns.hold]).
  int? _aheadOn;

  // Taken only where one is to be had now: a frame ahead waits for none.
  @override
  bool _aheadTaken() {
    _ticking();
    if (!_turns.wouldTake(_framesBegun)) {
      return false;
    }
    final surface = _turns.take(_framesBegun)!;
    _turns.hold(surface);
    _aheadOn = surface;
    return true;
  }

  @override
  void _drawAhead(void Function(GpuSurface next) draw) =>
      draw(_on.surfaces[_aheadOn!]);

  @override
  void _showAhead() {
    final surface = _aheadOn!;
    _aheadOn = null;
    _showOn(surface);
  }

  @override
  void _releaseAhead() {
    _aheadOn = null;
    _turns.release();
  }

  /// 🚨THE FRAMES OF THE APP'S BEGUN, counted as each begins — what
  /// [ScreenTurns] reads a frame's pipeline by: a frame of Dart's begins as
  /// Flutter's animator begins one (animator.cc:95-110), its transient
  /// callbacks first, before any paint of it, so a surface taken at a paint
  /// reads the count of the frame it is in. ⚠️A warm-up frame
  /// (`scheduleWarmUpFrame`) begins with no animator's: none comes after a
  /// screen has opened but a hot reload's, in a debug build.
  static int _framesBegun = 0;

  /// What of Flutter's was drawn as each of them began ([_isReadByFlutter]).
  static final DrawnAsFramesBegan _drawnAsFramesBegan = DrawnAsFramesBegan();

  /// Whether a frame of the app's is being made: from its begin
  /// ([_framesBegun]) till its post-frame callbacks, its paint done — a
  /// frame put up meanwhile is laid by its paint, one put up between
  /// frames by the next ([ScreenFramesLate]).
  static bool _framing = false;

  static void _framed(Duration _) => _framing = false;

  static int? _tick;
  static final Stopwatch _clock = Stopwatch()..start();

  /// The screens waiting for a surface: told where one is to be had, as a
  /// frame begins or between two ([_looksAgain]) — as a frame up behind, so
  /// they draw where asked again ([putUp]).
  static final Set<_AlternatedTextures> _waiting = {};
  static int _open = 0;

  /// The next look for them between two frames of the app's.
  static Timer? _look;

  /// How long a screen that waits for the compositor alone waits for each
  /// look: the compositor lets go of a surface on a beat of its own, and
  /// tells nobody.
  static const Duration _betweenLooks = Duration(milliseconds: 1);

  /// Sees to it that those waiting are looked at again: in the app's next
  /// frame, asked for, where one waits for that — and between two frames
  /// where one waits for the compositor.
  static void _looksAgain() {
    if (_waiting.any((screen) => !screen._waitsForTheCompositorAlone)) {
      SchedulerBinding.instance.scheduleFrame();
    }
    if (_waiting.any((screen) => screen._waitsForTheCompositorAlone)) {
      _look ??= Timer(_betweenLooks, _looks);
    }
  }

  /// Never while the app draws no frames — put behind another, its window
  /// gone: nothing of it is to be seen then, and the frame that comes as it
  /// is back looks first (상담 2027-01-01). Asked as the look comes: the app
  /// may have gone behind since it was set.
  static void _looks() {
    _look = null;
    if (SchedulerBinding.instance.framesEnabled) {
      _tellThoseThatWait();
      _looksAgain();
    }
  }

  static void _tellThoseThatWait() {
    for (final screen in [..._waiting]) {
      if (screen._turns.wouldTake(_framesBegun)) {
        _waiting.remove(screen);
        screen.putUp?.call(behind: true);
      }
    }
  }

  static void _ticking() {
    _tick ??= SchedulerBinding.instance.scheduleFrameCallback(
      _ticked,
      scheduleNewFrame: false,
    );
  }

  static void _ticked(Duration _) {
    _tick = null;
    _framesBegun += 1;
    _drawnAsFramesBegan.began(_framesBegun, FluttersFrames.drawn);
    _framing = true;
    SchedulerBinding.instance.addPostFrameCallback(_framed);
    _tellThoseThatWait();
    if (_open > 0) {
      _ticking();
      // Frames go on while one waits for them: the frames and the clock
      // free it.
      _looksAgain();
    }
  }

  @override
  Future<void> _free() async {
    _waiting.remove(this);
    if (_waiting.isEmpty) {
      _look?.cancel();
      _look = null;
    }
    _turns.dispose();
    _open -= 1;
    if (_open == 0 && _tick != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(_tick!);
      _tick = null;
    }
    await outOfFluttersHands(_on.textures, _on.surfaces);
    _shown.dispose();
  }
}

final class _SurfaceTexture extends ScreenTexture {
  _SurfaceTexture(
    GpuSurface surface, {
    int id = 0,
    int? nextId,
    super.done,
    super.doneWithin,
    super.engine,
  }) : _readByFlutter = null,
       _surfaces = [surface],
       _shownBy = [nextId ?? id],
       _id = ValueNotifier(id),
       super(surface.width, surface.height, surfaces: 1);

  _SurfaceTexture.inTurn(
    Map<int, GpuSurface> surfaces, {
    super.done,
    super.doneWithin,
    super.engine,
    bool Function()? readByFlutter,
  }) : _readByFlutter = readByFlutter,
       _surfaces = [...surfaces.values],
       _shownBy = [...surfaces.keys],
       _id = ValueNotifier(surfaces.keys.first),
       super(
         surfaces.values.first.width,
         surfaces.values.first.height,
         surfaces: surfaces.length,
       );

  /// Whether the frame up is read by Flutter's GPU, as a test says.
  final bool Function()? _readByFlutter;

  @override
  bool get _isReadByFluttersGpu => _readByFlutter?.call() ?? false;

  /// The surfaces its frames are drawn on, in turn, and the texture id a
  /// frame drawn on each is shown by.
  final List<GpuSurface> _surfaces;
  final List<int> _shownBy;
  final ValueNotifier<int> _id;

  /// Which of [_surfaces] the frame drawn last is on, and which the one up.
  int _turn = 0;
  int _up = 0;

  @override
  ValueListenable<int> get textureId => _id;

  @override
  int? get debugFramesDrawn => _framesDrawn;
  int _framesDrawn = 0;

  // One surface, read back by a test: nothing of Flutter's reads it.
  @override
  bool _surfaceTaken() => true;

  @override
  bool get _waitsForASurface => false;

  @override
  void _draw(void Function(GpuSurface next) draw) {
    // In turn, past the one a frame ahead is on and the one up — a frame
    // drawn ahead goes up out of the turn —, as the app's turn passes them
    // (`ScreenTurns._pick`): on one surface, that one.
    final up = showsAFrame ? _up : null;
    var turn = _framesDrawn % _surfaces.length;
    for (var passed = 1; passed < _surfaces.length; passed += 1) {
      if (turn != _aheadTurn && turn != up) {
        break;
      }
      turn = (turn + 1) % _surfaces.length;
    }
    _turn = turn;
    _framesDrawn += 1;
    draw(_surfaces[_turn]);
  }

  @override
  void _show() {
    _up = _turn;
    if (shownBeneath == null) {
      _showTheOneUp();
    }
  }

  @override
  void _showTheOneUp() => _id.value = _shownBy[_up];

  /// The surface the frame drawn ahead is on: the one after the frame
  /// drawn last, where there is another.
  int? _aheadTurn;

  @override
  bool _aheadTaken() {
    if (_surfaces.length < 2) {
      return false;
    }
    _aheadTurn = (_turn + 1) % _surfaces.length;
    return true;
  }

  @override
  void _drawAhead(void Function(GpuSurface next) draw) =>
      draw(_surfaces[_aheadTurn!]);

  @override
  void _showAhead() {
    _turn = _aheadTurn!;
    _aheadTurn = null;
    _show();
  }

  @override
  void _releaseAhead() => _aheadTurn = null;

  @override
  Future<void> _free() async => _id.dispose();
}
