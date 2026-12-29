import 'dart:async' show FutureOr, unawaited;
import 'dart:collection' show Queue;
import 'dart:convert' show LineSplitter;
import 'dart:ui' show RootIsolateToken;

import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, ValueListenable, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/made_once.dart';
import '../core/telling.dart';
import '../services/persistence/app_support_path.dart';
import 'gpu_adapter_choice.dart';
import 'screen_texture.dart';

/// The app's one GPU engine, opened the first time anything asks — so a
/// test file that never asks opens no device (보드/인프라 2026-11-07: 0.6–1.2
/// s a device, eighteen test files at once on the machine's line) — on the
/// adapter [debugGpuAdapterChoice] names. ⛔No fallback: a test that needs
/// the engine and gets none fails.
// The app opens it after its first frame ([openAppGpuEngine], main.dart),
// for the frame grids' tiles (grid-on-the-engine ⑤); ⏳the tile ledger
// (`EngineTileLedger.instance`) asks once the screen asks it
// (screen-on-the-engine c6).
GpuEngine get appGpuEngine => _its.engine ??= _opener()();

/// One engine of the app's, from before it is opened till the app lets it
/// go ([letTheGoneAppGpuEngineGo]): the engine, the opening of it under
/// way, and — by being this object — what everything kept on it is kept
/// for ([KeptOnTheAppsEngine]). ONE fact, so no two of the three can speak
/// of different engines.
final class _AppsEngine {
  /// [refusals] are what the asks for it before this one were refused by
  /// ([forgetTheAppsEngineWouldNotOpen]).
  _AppsEngine([List<String> refusals = const []]) : refusals = [...refusals];

  GpuEngine? engine;

  /// What each ask to open it was refused by, a line each with when
  /// ([openAppGpuEngine]) — written where the app says what its engine
  /// says as a device goes ([appGpuEngineLossLines]).
  ///
  /// 🔬Card the-screen-stands-again-but-the-apps-own-pictures-do-not
  /// (2026-12-01, the Surface, a driver reset): the engine asked for in
  /// place of the one whose device went would not open, and the file a
  /// loss is written in said 「engine none open」 and no more — the
  /// refusal's words went to the console alone.
  final List<String> refusals;

  /// The engine once [openAppGpuEngine] has opened it and told of it —
  /// handed as itself from then on, not as the future of its opening
  /// ([MadeOnce]).
  final opening = MadeOnce<GpuEngine>();

  /// What holds this engine open once the app has let it go, each asked
  /// then and done once it is through ([holdTheAppsEngineTill]).
  final holds = <Future<void> Function()>[];
}

_AppsEngine _its = _AppsEngine();

/// Whether this isolate can have [appGpuEngine]: a worker cannot — the
/// engine, and the tiles its pool holds, are the main isolate's.
bool get appGpuEngineIsHere => RootIsolateToken.instance != null;

/// ⛔A brush, a stamp and a stroke's picture land on a cel by the engine
/// alone — on its grid ([gpuTileSide]), on the isolate that has it
/// ([appGpuEngineIsHere]); a cel of [tileSize] off that is refused here,
/// not drawn another way (2026-11-14, board
/// `the-off-engine-cpu-commit-lives-only-for-tests`): the app's cels are on
/// that grid, drawn on that isolate, and the CPU route that drew the
/// others was asked by tests alone — 60 files measured that day, each
/// moved onto the engine's grid.
///
/// ↩️A selection was refused off the grid first (2026-11-14, board
/// `a-selection-mask-is-built-on-the-cpu-at-every-move` ④ — 관제's call,
/// handed the night's decisions by 유저 「판단생기면 알아서해줘」, on reading
/// the app's grids and its workers): no road of the app draws under one
/// anywhere else, and a rule of its own off it cut the same selection to
/// other bytes (the CPU's 8-bit fold against the engine's 16-bit cover: 2
/// levels at a feathered edge, measured that day). The CPU folded the
/// selection's mask in there: into a stamp's picture
/// (`clipStampDabToSelection`), a stroke's buffer
/// (`clipStrokePixelsToSelection`) and the live stroke's tiles, a mask a
/// tile.
void drawnByTheEngineAlone(int tileSize) {
  if (tileSize != gpuTileSide || !appGpuEngineIsHere) {
    throw StateError(
      'a cel is drawn by the engine alone, on its $gpuTileSide-pixel grid '
      'on the isolate that has it: not a $tileSize-pixel grid'
      '${appGpuEngineIsHere ? '' : ' on a worker'}',
    );
  }
}

/// Whether the app has opened its engine and that device is gone
/// ([GpuEngine.isGone]) — asked without opening one. Every job is refused
/// from then on, whatever the job: one cause, for what tells a refusal
/// (`EngineRefusals`).
///
/// ⛔NOT WHAT WORK BEGUN ON AN ENGINE ASKS AFTER A WAIT: this speaks of the
/// engine the app has at the moment it is asked, and the app lets a gone
/// one go the turn after it hears of it — by then it is on none, or on
/// the next, and this says no. Such work keeps the engine it began on and
/// asks that ([GpuEngine.isGone]) — ↩️a tip's picture asked here, and was
/// left empty for the run (`BrushTipThumbnails`, 2026-11-13).
/// `test/architecture/a_gone_device_is_asked_of_the_engine_begun_on_test
/// .dart` names every reader.
bool get appGpuEngineIsGone => _its.engine?.isGone ?? false;

/// Why the device of the app's engine went, as far as anything says
/// ([GpuEngine.wentBy]) — unsaid where the app has opened none. Asked
/// before that engine is let go ([letTheGoneAppGpuEngineGo]): what the app
/// says of it once it stands on another (`EngineRefusals`).
GpuDeviceWent get appGpuEngineWentBy =>
    _its.engine?.wentBy ?? GpuDeviceWent.unsaid;

/// How many waits on the app's engine passed their limit with its device
/// standing ([GpuEngine.waitsPastTheirLimit]) — none where the app has
/// opened no engine: asked without opening one.
int get appGpuEngineWaitsPastTheirLimit =>
    _its.engine?.waitsPastTheirLimit ?? 0;

/// What the app's engine says as a device goes, a line each: whether its
/// device is gone and why, how many of its waits passed their limit, then
/// what it handed the GPU and has not heard it finish, after the newest it
/// has ([GpuEngine.unfinishedSubmits]) — asked without opening one — and
/// the screens' comings and goings ([ScreenTexture.lossLine]). Waits on
/// neither the engine's thread nor its device, so it is said of an engine
/// whose device went.
///
/// 🗣️H63 (관제 2026-11-18): a reset of the GPU leaves what the engine had
/// sent it and not had back — written where the app hears a device went
/// (`GpuLossLog`).
List<String> get appGpuEngineLossLines {
  final engine = _its.engine;
  if (engine == null) {
    return ['engine none open', ..._its.refusals, ScreenTexture.lossLine];
  }
  return [
    'engine gone=${engine.isGone} went=${engine.wentBy.name}',
    'engine waits past their limit=${engine.waitsPastTheirLimit}',
    ..._its.refusals,
    ...const LineSplitter().convert(engine.unfinishedSubmits),
    ScreenTexture.lossLine,
  ];
}

/// How many asks to open the app's engine were refused — before it
/// opened, or with none open still ([forgetTheAppsEngineWouldNotOpen]
/// keeps them across each ask).
int get appGpuEngineOpeningsRefused => _its.refusals.length;

/// What the OS says of the app's engine's adapter memory
/// ([GpuEngine.videoMemory]) — null where the app has opened none: asked
/// without opening one, by the memory census (`collectMemoryCensus`).
GpuVideoMemory? get appGpuVideoMemory =>
    debugAppGpuVideoMemory ?? _its.engine?.videoMemory;

/// What [appGpuVideoMemory] says in a test that names the GPU it reads as:
/// a test machine's own GPU — a discrete card, one that shares the RAM, or
/// none — is no premise of a test's.
@visibleForTesting
GpuVideoMemory? debugAppGpuVideoMemory;

/// Whether [engine] is the one the app has now — asked without opening
/// one: what was made on another is not kept for the next use
/// (`EngineStrokes.giveBack`).
bool isTheAppsEngine(GpuEngine engine) => identical(engine, _its.engine);

/// What the app's engine keeps for pictures and no picture holds: the
/// pages of the pool its pictures lie in stay made for the next one
/// ([GpuEngine.idlePictureBytes]). Asked without opening an engine —
/// none is opened for the memory census, nor to hear a warning
/// (`DrawingEngines`).
abstract final class EnginePictures {
  /// Their bytes; none where the app has opened no engine.
  static int get idlePictureBytes => _its.engine?.idlePictureBytes ?? 0;

  /// The bytes of the tiles its pictures hold that none of them weighs
  /// ([GpuEngine.unownedPictureBytes]); none where the app has opened no
  /// engine.
  static int get unownedPictureBytes =>
      _its.engine?.unownedPictureBytes ?? 0;

  /// Gives them back till they are [mostIdle] bytes
  /// ([GpuEngine.givePicturesBackPast]).
  static void giveBackPast(int mostIdle) =>
      _its.engine?.givePicturesBackPast(mostIdle);

  /// Ticks each time a rest has weighed the pictures again, each tile as
  /// it lies ([GpuEngine.picturesWeighedAgain]): what they weigh is the
  /// room a line that keeps them has.
  static Listenable get weighedAgain => GpuEngine.picturesWeighedAgain;
}

/// Lets go of the app's engine, its device gone ([appGpuEngineIsGone]) —
/// of nothing where it is not: the next ask opens another ([appGpuEngine],
/// [openAppGpuEngine]), what was kept on this one is made again on that
/// ([KeptOnTheAppsEngine]), and [appGpuEngineOpen] says none is open till
/// then.
///
/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
/// 유지한다」 — 「장치를 잃으면 앱은 꺼지지 않고 새 장치를 열어 사본으로
/// 되살린다」.
///
/// ⛔NOT CLOSED. A tile this engine made keeps its ledger, the ledger its
/// pool and this engine, and such a tile is read through them once more —
/// as the picture it landed on (`EngineTileLedger`) — and lets its slot go
/// there whenever it is collected; a stamp's picture made here is asked
/// for its bytes the same way. Closed, each of those would be at memory
/// given back (`gpu_engine_close` frees the engine whole). What stays is
/// one engine whose device the driver took, once a loss.
///
/// 🚨…TILL WHAT HOLDS IT IS THROUGH (card a-test-file-of-two-engines-a-test-
/// grows-past-the-8-gb-cut, 관제 2026-11-25): each that holds it
/// ([holdTheAppsEngineTill] — the ledger) is asked here, and the engine is
/// closed once all are done: the ledger's last tile read or collected, its
/// pool freed. What still holds the engine then — a stamp's picture, a
/// told answer on its way — is refused by name, asking nothing of it
/// (`GpuEngine`, as a pool and a screen are). ↩️What stayed was not one
/// engine but one a loss, each with its pool: 🔬twelve losses took the app
/// 639 → 4256 MB (보드/인프라, 11-25).
///
/// ⚠️BETWEEN FRAMES: what stands on a screen is told as this returns
/// ([StandsOnTheAppsEngine]) and marks its box to paint, which no phase of
/// a frame may.
///
/// Asked where the app opens another in its place
/// (`openTheAppsEngineAgain`), the five that stand on a screen all hearing
/// (관제 2026-11-11 22:35: 「(C3) 는 다섯이 다 선 뒤」).
void letTheGoneAppGpuEngineGo() {
  if (!appGpuEngineIsGone) {
    return;
  }
  final gone = _its;
  _its = _AppsEngine();
  _opened.letGo();
  unawaited(_closedOnceThrough(gone));
}

/// [gone]'s engine closed once what holds it is through
/// ([holdTheAppsEngineTill]).
Future<void> _closedOnceThrough(_AppsEngine gone) async {
  await Future.wait([for (final through in gone.holds) through()]);
  final engine = gone.engine;
  if (engine != null && !engine.isClosed) {
    engine.close();
  }
}

/// Holds the app's engine open, once the app lets it go
/// ([letTheGoneAppGpuEngineGo]), till [through] — asked then — is done:
/// what was made on it and reads through it still (`EngineTileLedger`).
void holdTheAppsEngineTill(Future<void> Function() through) =>
    _its.holds.add(through);

/// What stands on a screen of what [appGpuEngine] made — the texture a box
/// is shown through, a stroke on its way, the grids' tiles, the frames'
/// pictures — and is let go of with that engine
/// ([letTheGoneAppGpuEngineGo]). Unlike a cache ([KeptOnTheAppsEngine]) it
/// is told: it has something to lay again, and a box to paint.
///
/// 🚨ONE SEAM, FOR EVERY ONE OF THEM (관제 2026-11-11 22:35: 「`appGpuEngineOpen`
/// 을 듣는 이음매 하나를 두고 다섯이 그것을 쓰게 하라」): [letGo] where the app
/// lets its engine go, [opened] at each engine it opens — the first too.
final class StandsOnTheAppsEngine {
  StandsOnTheAppsEngine({
    required void Function() letGo,
    void Function(GpuEngine engine)? opened,
  }) : _letGo = letGo,
       _opened = opened;

  final void Function() _letGo;
  final void Function(GpuEngine engine)? _opened;

  /// Hears from here on, till [stop].
  void start() => appGpuEngineOpen.addListener(_heard);

  void stop() => appGpuEngineOpen.removeListener(_heard);

  void _heard() {
    final engine = appGpuEngineOpen.value;
    if (engine == null) {
      _letGo();
    } else {
      _opened?.call(engine);
    }
  }
}

/// What was made on [appGpuEngine] and is kept: the app's while that
/// engine is, and kept no longer once the app has let that engine go
/// ([letTheGoneAppGpuEngineGo]). What asks then makes it again, on the
/// engine the app has by then.
///
/// 🚨EVERY CACHE OF WHAT THE ENGINE MADE IS ONE OF THESE — a set of
/// kernels ([AppKernels]), the strokes at rest (`EngineStrokes`), the
/// frame's tools (`appEngineFrameTools`), the tile ledger and its pool
/// (`EngineTileLedger.instance`), the stamps' pictures
/// (`EngineStampPictures`): what one device made, the next refuses.
/// ⛔Not by listening ([appGpuEngineOpen]): a cache that forgot to listen
/// would hand out what the last engine made, and nothing would say so
/// till a job was refused. Asked here, it cannot. What stands on a screen
/// is not a cache and does listen ([StandsOnTheAppsEngine]): it has a
/// picture to lay again.
///
/// ⛔WHAT AN ENGINE LET GO MADE IS LEFT WITH IT, NOT FREED: what else was
/// made there may hold it still and free itself after — a screen its
/// executor (`GpuScreen`: 「before its executor is」), a tile its ledger —
/// and a kernel freed under one would be at memory given back. It stays
/// as that engine stays, once a loss ([forget], asked for, frees).
final class KeptOnTheAppsEngine<T extends Object> {
  /// [free] frees what [forget] lets go; nothing does where null.
  KeptOnTheAppsEngine([this._free]);

  final void Function(T)? _free;
  MadeOnce<T>? _kept;
  _AppsEngine? _on;

  /// What is kept on the engine the app has now, made or on its way — none
  /// yet where what was kept is another engine's.
  MadeOnce<T> get _onTheEngineNow {
    if (!identical(_on, _its)) {
      _kept = MadeOnce(_free);
      _on = _its;
    }
    return _kept!;
  }

  /// What is kept, null where nothing is.
  T? get orNull => _onTheEngineNow.orNull;

  /// What is kept — [make]'s, kept from now, where nothing is.
  T of(T Function() make) {
    final kept = _onTheEngineNow;
    return kept.orNull ?? kept.keep(make());
  }

  /// What is kept, at once where it is — else made by [make] off the turn
  /// that asks, one making however many ask while it goes, and kept as it
  /// is made ([MadeOnce]: handed from then on as itself, never as the
  /// future of its making).
  ///
  /// The app let its engine go while [make] made it on that engine: what it
  /// made is that engine's — freed — and the app's is asked the same way.
  Future<T> once(Future<T> Function() make) {
    final its = _its;
    return _onTheEngineNow.of(() async {
      final made = await make();
      if (identical(its, _its)) {
        return made;
      }
      _free?.call(made);
      return once(make);
    });
  }

  /// Lets go of what is kept, freed — the memory is tight, or a test
  /// starts as a launch does.
  void forget() {
    final kept = orNull;
    _kept = null;
    _on = null;
    if (kept != null) {
      _free?.call(kept);
    }
  }
}

/// Test seam: the error the app's engine raised that no job has been
/// refused by, taken ([GpuEngine.debugTakeNoted]) — null where there is
/// none, where no engine is open, and where its device is gone, which
/// raises one at every use of what was made on it. What every test is
/// asked as it ends (`flutter_test_config.dart`): till 2026-11-11 such an
/// error ended the process where it was raised, and now it waits for a job
/// that waits.
@visibleForTesting
String? debugTakeAppGpuEngineNoted() {
  final engine = _its.engine;
  return engine == null || engine.isGone ? null : engine.debugTakeNoted();
}

/// Test seam: ends once the GPU has finished all that was handed to the
/// app's engine ([GpuEngine.done]) — at once where none is open or its
/// device is gone. What every test waits for as it ends, before it is
/// asked of the screens it made (`flutter_test_config.dart`): a lay on the
/// engine's clock lands by then, and frees what its store let go of
/// meanwhile.
@visibleForTesting
Future<void> debugAppGpuEngineDone() async {
  final engine = _its.engine;
  if (engine != null && !engine.isGone) {
    await engine.done();
  }
}

/// Test seam: whether anything has asked for the app's engine since the
/// app last let one go — opened it or begun to ([openAppGpuEngine]), or
/// made it at once ([appGpuEngine]). [appGpuEngineOpen] says only the
/// first once it is done.
@visibleForTesting
bool get debugAppGpuEngineAskedFor =>
    _its.engine != null || _its.opening.isAsked;

/// A set of kernels on [appGpuEngine], one for the app: compiled here the
/// first time anything asks, if [warm] has not got there first — and
/// again on the next engine, once the app lets this one go
/// ([KeptOnTheAppsEngine]).
final class AppKernels<T extends Object> {
  AppKernels(this._here, this._off, void Function(T) free)
    : _kept = KeptOnTheAppsEngine(free);

  /// Test seam: [warm] compiles on this isolate, as [kept] does. A widget
  /// test's clock is pumped, and lends a compile on another isolate no real
  /// time to finish in (`flutter_test_config.dart`).
  @visibleForTesting
  static bool debugCompileHere = false;

  final T Function(GpuEngine) _here;
  final Future<T> Function(GpuEngine) _off;

  final KeptOnTheAppsEngine<T> _kept;

  T get kept => _kept.of(() => _here(appGpuEngine));

  /// [kept] where it has been compiled, null till then.
  T? get compiled => _kept.orNull;

  /// [kept] where it has been compiled, at once — else once [warm] has
  /// compiled it: what a use that must not compile on this isolate waits
  /// on.
  ///
  /// ⚠️Not [warm]'s future where there is no need: what is compiled is
  /// handed with no turn waited. ↩️Till 2026-11-23 [warm] handed the future
  /// it was made once and kept by, and a future made under a widget test's
  /// faked clock tells one awaited in real time (`runAsync`) that it is
  /// done only when the faked clock is pumped — an export's frame waited
  /// for it for good. [warm] hands what is compiled as itself now
  /// ([KeptOnTheAppsEngine.once]).
  FutureOr<T> get ready => _kept.orNull ?? warm();

  /// [kept] compiled off this isolate, at once where it is compiled already:
  /// ahead of a first use that would otherwise wait with the app frozen.
  /// One compile, however many ask: what needs the kernels asks as the
  /// launch does, and waits on the same one (🗣️관제 2026-11-10 18:14,
  /// gpu-canonical-store ⑦). Asked for the other way while it compiled
  /// ([kept]), the app keeps one ([MadeOnce.keep]).
  Future<T> warm() => _kept.once(_warmed);

  Future<T> _warmed() async =>
      debugCompileHere ? kept : await _off(appGpuEngine);

  /// Test seam: gone, as at launch — and with it every kernel the engine
  /// keeps ([GpuEngine.debugForgetKernels]), or the set would be made
  /// again of those, with nothing to compile.
  ///
  /// 🚨FREED, AND WHAT KEPT IT FROM BEFORE HOLDS A FREED ONE: the frame
  /// tools keep the composite (`appEngineFrameTools`), and a frame laid with
  /// them after it was forgotten waited for good on the engine's thread
  /// (card bundled-files-find-the-engine-already-open ③, 2026-11-23). A
  /// test of the first compile of a set something keeps starts from no
  /// engine (`theAppHasNoEngineYet`), as a launch does.
  void debugForget() {
    _kept.forget();
    _its.engine?.debugForgetKernels();
  }
}

/// The executor on [appGpuEngine]: one for the frames and the strokes alike.
/// Warmed for the first frame's picture, with the pass that shows on this
/// platform's screens ([ScreenTexture.bgra]): 🔬1.7–6 s cold on the main PC
/// (11-06) and 8.3 s beside a busy test line (11-10).
GpuComposite get appGpuComposite => appGpuCompositeKernels.kept;
final appGpuCompositeKernels = AppKernels<GpuComposite>(
  GpuComposite.new,
  (engine) => GpuComposite.opening(engine, bgra: ScreenTexture.bgra),
  (composite) => composite.free(),
);

/// The export's passes on [appGpuEngine]: what a frame's last picture is
/// laid with, and what turns it into a writer's bytes (gpu-export-path ①),
/// warmed for the first frame a panel or a file is made of: the lay pass
/// and every conversion a writer asks, compiled off this isolate
/// ([GpuExport.opening]).
///
/// 🚨ASKED TO MAKE A FRAME, NEVER TO READ ONE: a frame is read, converted
/// and laid over by the export that made it ([GpuShown.export]) — what
/// the app has by the time a writer comes to a frame may be the next
/// engine's. ↩️A getter of the app's export of now (`appGpuExport`) stood
/// here, and a dozen readers asked it of frames made before a wait
/// (`test/architecture/a_frame_is_read_by_its_own_export_test.dart`).
final appGpuExportKernels = AppKernels<GpuExport>(
  GpuExport.new,
  (engine) => GpuExport.opening(engine, bgra: ScreenTexture.bgra),
  (export) => export.free(),
);

/// [here]'s answer where a test compiles on this isolate
/// ([AppKernels.debugCompileHere]), [off]'s everywhere else: what the app
/// compiles of its own on its engine — a plug-in's build, opened as a frame
/// first asks for it (`InstalledFxPlugins.runnerFor`) or as it is installed
/// — is compiled off the isolate its frames are built on, as its kernels
/// are ([AppKernels.warm]).
FutureOr<T> compiledHereOrOff<T>(
  T Function() here,
  Future<T> Function() off,
) => AppKernels.debugCompileHere ? here() : off();

/// A frame not laid: its plan names an effect chain whose kernels are still
/// to be compiled, and a plan run compiles them where it is run — the thread
/// the app's frames are built on (🗣️관제 2026-11-10 18:14,
/// gpu-canonical-store ⑦: 「선 = UI 스레드가 직접 하는 커널 컴파일 0개」;
/// 🔬the seven were 6.5 s of a stopped UI as S5 opened, Surface Pro 11).
/// Thrown in place of that run, the compile under way off this isolate
/// ([compiled]): what was laying the frame lays it again once that is done
/// — a route that can wait by waiting (`FxPluginStages.recordedThrough`), a
/// screen in its paint by staying on the picture it showed
/// (`FramePictureView`). A plug-in still opening is one more such compile
/// ([FrameKernelsToCome.forAPlugin]).
final class FrameKernelsToCome implements Exception {
  FrameKernelsToCome._(this.compiled);

  /// The compile, off this isolate: one, however many wait.
  final Future<void> compiled;

  /// Throws one where [plan], about to be run on [composite], names a chain
  /// whose kernels are still to come. Never where a test compiles on this
  /// isolate ([AppKernels.debugCompileHere]): the run compiles them there,
  /// as it always did.
  static void throwIfNamedBy(GpuPlan plan, GpuComposite composite) {
    if (plan.namesAChain &&
        composite.chainsAreToCome &&
        !AppKernels.debugCompileHere) {
      throw FrameKernelsToCome._(composite.compileChains());
    }
  }

  /// One for a step of a plug-in whose build is still being opened off this
  /// isolate ([compiled] — `FxPluginRunner.toCome`): it waits for that, as
  /// a chain does for its kernels.
  ///
  /// 🗣️관제 2026-11-12 22:25 (an-endless-plugin-stalls-the-app ④): 「새
  /// 상태 없이 FrameKernelsToCome 법에 태운다」 — 🔬the open stopped the UI
  /// at a plugin's first frame for its check and its device's compile
  /// (Surface Pro 11: a check of 2,000 statements 79 ms, of 8,000 934 ms,
  /// 11-12; a compile 0.7–11.7 s, 11-08). None is under way where a test
  /// compiles on this isolate: a plugin opens as it is asked there.
  FrameKernelsToCome.forAPlugin(this.compiled);

  @override
  String toString() =>
      'FrameKernelsToCome: a frame whose effect chains wait for their '
      'kernels to be compiled';
}

/// The frame grids' passes on [appGpuEngine], for every grid: the batch
/// that draws a tile and lays a sound's wave over it
/// (the-waveform-is-drawn-on-the-cpu-beside-its-kernel, 2026-11-14), a
/// frame's tiles at a time, and the pass that lays them on a screen. Warmed
/// before
/// a row lays on a screen (`TimelineGridScreenHost`), so the first one
/// compiles nothing on the thread the app's frames are built on (🗣️관제
/// 2026-11-10 18:14, gpu-canonical-store ⑦ — 🔬the lay pass's two entries
/// were the first 2.9–3.5 s of a stopped UI at launch on the Surface Pro
/// 11).
///
/// Behind what the app compiles ahead for a hand
/// ([GpuEngine.compilesApartLetGo]): no row waits for them, each drawing
/// its cells itself till they are there. 🔬Asked for by the first screen
/// as the engine opened, they stood ahead of a stroke's — 0.43–0.59 s of
/// the lay pass before the first of them on the Surface Pro 11
/// (2026-11-11 06:41), 3.2 s of it on the main PC.
final appGpuGridKernels =
    AppKernels<({GpuGridBatch batch, GpuGridLay lay})>(
      (engine) => (
        batch: GpuGridBatch(engine, lost: AppGpuGridBatch._lost.tell),
        lay: GpuGridLay(engine),
      ),
      (engine) async {
        await engine.compilesApartLetGo();
        return (
          batch: await GpuGridBatch.opening(
            engine,
            lost: AppGpuGridBatch._lost.tell,
          ),
          lay: await GpuGridLay.opening(engine, bgra: ScreenTexture.bgra),
        );
      },
      (kernels) {
        kernels.batch.free();
        kernels.lay.free();
      },
    );

/// What the frame grids' batch keeps between its flushes, for the memory
/// census and for the OS's word that memory is tight.
abstract final class AppGpuGridBatch {
  /// Its letters' atlas, its planes and its waves' unders — and the
  /// records its lays put on the screens.
  static int get keptGridBytes {
    final kernels = appGpuGridKernels.compiled;
    return kernels == null
        ? 0
        : kernels.batch.keptBytes + kernels.lay.keptBytes;
  }

  /// Memory is tight: what it keeps goes, once what it holds is drawn —
  /// and what its lays keep.
  static void letGoKept() {
    final kernels = appGpuGridKernels.compiled;
    kernels?.batch.letGoKept();
    kernels?.lay.letGoKept();
  }

  /// Told where a flush of its drew nothing: what holds a picture it made
  /// or drew then ([GpuGridPicture.isLost]) draws it again — the grids'
  /// tiles, a sound's wave band.
  static Listenable get picturesLost => _lost;
  static final _lost = Telling();

  /// What it holds, handed to the engine now ([GpuGridBatch.flush]) — none
  /// where it is not compiled: nothing was asked of it.
  ///
  /// 🗣️F-658-Q3 (유저 2026-12-08, 「칸마다 진짜 그림을 빠르게 — 구조로」):
  /// ASKED AS EACH GRID ROW HAS PAINTED (timeline_grid_screen.dart,
  /// `_RenderGridScreenSlot._paintRow`), so what the row asked is baked
  /// while the frame goes on painting and building its scene. ↩️Till then
  /// the batch went over with the lay — a picture its batch holds unmade
  /// flushes it there (`GpuGridPicture._picture`), as the scene is built
  /// (`_RenderGridScreen._composited`) — and a zoom step's bake and its lay
  /// ran one after the other within the lay's bound
  /// (`_RenderGridScreen.upWithin`): past it in about half the steps, where
  /// the rows drew what it lacked themselves on the CPU, 26–30 ms more of
  /// that frame's build, the GPU's done heard after it. 🔬Surface Pro 11,
  /// the user's OP, the conte panel zoomed 40 steps, the same build either
  /// way (12-09): a step's first lay up in its frame 14 → 38 of 38, a notch
  /// to its true picture 51.7 → 24.2 ms at the median (62.1 → 30.2 at the
  /// 90th), the last row's tiles handed over 5.0 ms before the lay. ⚠️Its
  /// cost is the engine's thread's: a flush there took some 0.55 ms
  /// whatever it held — measured with the engine timing each submit on the
  /// GPU, part of which may be the timing's own (브러시/렌더링, 12-09
  /// 02:06) —, and a step's six rows that baked made six: its flushes'
  /// bodies 0.7 → 3.5 ms a step, off the thread frames are built on.
  static void handOver() => appGpuGridKernels.compiled?.batch.flush();
}

/// What lands a stamp on [appGpuEngine]. Warmed for the first fill or paste.
GpuStampLanding get appGpuStampLanding => appGpuStampLandingKernels.kept;
final appGpuStampLandingKernels = AppKernels<GpuStampLanding>(
  GpuStampLanding.new,
  GpuStampLanding.opening,
  (landing) => landing.free(),
);

/// The fold's kernels on [appGpuEngine] (F-610): what the app's ledger
/// folds its pool's tiles by once a hand rests
/// (`EngineTileLedger.foldABatch`). Compiled by the list a launch runs,
/// off this isolate (`compileAppKernelsAhead`), and never where a fold is
/// asked: the ledger folds nothing till they are there
/// ([AppKernels.compiled]).
final appGpuFoldKernels = AppKernels<GpuFold>(
  GpuFold.new,
  GpuFold.opening,
  (fold) => fold.free(),
);

/// How [debugGpuAdapterChoice] opens the engine — read on this isolate:
/// one [GpuEngine.opening] runs has its own, at the choice's default — its
/// shaders' folder named first ([appShaderFolder]).
///
/// ⛔EVERY OPENING OF THE APP'S ENGINE NAMES THE FOLDER, the one
/// [appGpuEngine] makes without a word too. ↩️[openAppGpuEngine] alone
/// named it till 2026-11-13, the day the folder came: an engine a test
/// opened by asking for it kept nothing, and compiled every kernel it drew
/// with (board two-tests-spend-the-wait-windows-minute-under-load).
GpuEngine Function() _opener() {
  // ⛔Not in the folder a machine's test runs share: each would make at its
  // first rest what all of them asked for.
  GpuEngine.keepShadersIn(
    appShaderFolder(),
    rememberingPasses: debugAppShaderFolder == null,
  );
  if (debugAppGpuEngineOpensWithin case final limit?) {
    GpuEngine.debugOpensWithin(limit);
  }
  return debugAppGpuEngineOpener ?? switch (debugGpuAdapterChoice) {
    GpuAdapterChoice.flutters => GpuEngine.onFlutterAdapter,
    GpuAdapterChoice.first => GpuEngine.onFirstAdapter,
  };
}

/// [appGpuEngine] once [openAppGpuEngine] has opened it, null till then —
/// and again from the app letting one go till the next is open
/// ([letTheGoneAppGpuEngineGo]): what the app's screens on the engine wait
/// for, drawing as they did before it till it is there (grid-on-the-engine
/// ④, 관제 2026-11-08 20:54: 「열리기 전엔 모든 스팬이 지금의 차가운 스팬처럼
/// 클래식 — 없다가 생기는 것 없음 · 장치는 첫 프레임 뒤에」).
///
/// 🗣️And its driver before it (관제 2026-12-02 23:42, card a-warm-launch-
/// takes-a-second-longer-than-build-1105): 「엔진의 장치는 첫 프레임 뒤 ·
/// 드라이버만 시작 직후 미리」 — the engine's device still opens here, after
/// the first frame; the Windows runner brings the driver up as the process
/// starts, by a device of no use but that, held till this one opens
/// ([_letTheLaunchesDeviceGo]). 11-08 kept a device's opening (0.6–1.2 s)
/// off the launch; the driver's first device was most of it. 🔬The Surface
/// Pro 11, 12-02, second launches alternated, medians of 11: ready at
/// 2.33 s, not 3.22 s — the window 60 ms and the first frame 50–60 ms
/// later, the engine's own device then 0–1 ms.
ValueListenable<GpuEngine?> get appGpuEngineOpen => _opened;
final _Open _opened = _Open();

/// [appGpuEngineOpen]'s word: told of each engine opened, and of each let
/// go — one never said to be open too. [appGpuEngine] opens one without a
/// word, and what stands on it is let go of all the same
/// ([StandsOnTheAppsEngine]); a value that goes from null to null tells no
/// one.
///
/// 🚨A WORD REACHES EVERY ONE THAT HEARS BEFORE THE NEXT IS TOLD: one said
/// while another is being told waits its turn ([_toTell]), and [value] is
/// the word being told till all have heard it. What hears reads [value]
/// to know which word it is ([StandsOnTheAppsEngine]), so a word told
/// inside the telling of another changed what the rest heard.
/// 🔬2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-driver-on-
/// the-main-pc; the whole editor on a drawn cel, its device lost, the app
/// opening another by the launch's path): a session's caches, told the
/// engine went, read the cel — the ledger made its tile again and the
/// stroke took the next engine by the first ask ([appGpuEngine]) — and a
/// frame's view told next asked for its tools ([openAppGpuEngine]), which
/// said that engine open there and then. Every screen told after them
/// read an engine open and never heard its own went: the canvas and the
/// grids kept the textures of the engine let go, each frame after was
/// refused (「a job on one engine named what another engine made」, 39 of
/// 40 steps) and the refusal was told the user.
final class _Open extends ChangeNotifier
    implements ValueListenable<GpuEngine?> {
  @override
  GpuEngine? get value => _value;
  GpuEngine? _value;

  /// The words still to tell, the oldest first, and whether one is being
  /// told now.
  final Queue<GpuEngine?> _toTell = Queue();
  bool _telling = false;

  void opened(GpuEngine engine) => _tell(engine);

  void letGo() => _tell(null);

  void _tell(GpuEngine? word) {
    _toTell.add(word);
    if (_telling) {
      return;
    }
    _telling = true;
    try {
      while (_toTell.isNotEmpty) {
        _value = _toTell.removeFirst();
        notifyListeners();
      }
    } finally {
      _telling = false;
    }
  }
}

/// Where the app's engines keep the shaders they compile, for the next
/// launch ([GpuEngine.keepShadersIn]): `<container>/ShaderCache` — or
/// [debugAppShaderFolder], where a test run names one.
String appShaderFolder() =>
    debugAppShaderFolder ??
    testRedirectedAppSupportPath('ShaderCache', sandbox: 'shaders');

/// Test seam: the folder in place of [appShaderFolder]'s own, for the
/// engines opened from then on. A test run's own container is new and is
/// removed as the run ends, so what a run kept there no later run found:
/// the runs of a machine name one folder of theirs
/// (`flutter_test_config.dart` says what was measured), and a pin of what
/// an engine keeps names an empty one.
@visibleForTesting
String? debugAppShaderFolder;

/// Test seam: how long the engines opened from then on wait for each answer
/// of the driver's ([GpuEngine.debugOpensWithin]); null, the app's own
/// thirty seconds.
@visibleForTesting
Duration? debugAppGpuEngineOpensWithin;

/// Opens [appGpuEngine] off this isolate ([GpuEngine.opening]) — at once
/// where it is open already — and tells [appGpuEngineOpen]. The app asks
/// after its first frame; a test that shows the engine's screens asks for
/// itself.
///
/// 🔬Handed as the engine once it is open, not as the future of its
/// opening ([MadeOnce]): the shell's test opened it in its own widget test,
/// and every file bundled after it waited on that future in its
/// `setUpAll` for good (card an-engine-setup-hangs-in-a-batch, 2026-11-23).
Future<GpuEngine> openAppGpuEngine() {
  final its = _its;
  return its.opening.of(() async {
    final GpuEngine opened;
    try {
      opened = its.engine ?? await _opening();
    } on Object catch (refused) {
      // Kept for the file a loss is written in, and thrown on: it ends
      // where every error of the app's ends.
      its.refusals.add('engine not opened ${_clock()}: $refused');
      rethrow;
    } finally {
      _letTheLaunchesDeviceGo();
    }
    // Asked the other way while this one opened: the app keeps one.
    final engine = its.engine ??= opened;
    if (!identical(engine, opened)) {
      opened.close();
    }
    // Let go while it opened, its device gone: not the app's to tell of.
    if (identical(its, _its)) {
      _opened.opened(engine);
    }
    return engine;
  });
}

/// The time of day now, to the millisecond — as a loss's own line says
/// it (`GpuLossLog`).
String _clock() => DateTime.now().toIso8601String().substring(11, 23);

/// Forgets that the app's engine would not open, so the next ask opens
/// anew — nothing where no opening was refused, or an engine is there.
///
/// An opening that was refused is kept as an engine is ([MadeOnce]: each
/// ask after it is told the same refusal), and so is all that was asked
/// of that engine meanwhile ([KeptOnTheAppsEngine]) — the frames' tools,
/// a set of kernels —, each with its own refusal. So it is another
/// engine of the app's that is asked for, nothing kept for it yet: what
/// the asks before it were refused by goes with it
/// ([_AppsEngine.refusals]).
///
/// For the app asking again for an engine in place of one whose device
/// went (`openTheAppsEngineAgain`). ⚠️An engine [appGpuEngine] opened
/// without a word after the refusal is not this one's to tell of: the
/// opening stays refused, and no screen hears of that engine.
void forgetTheAppsEngineWouldNotOpen() {
  if (_its.engine == null && _its.opening.failedBy != null) {
    _its = _AppsEngine(_its.refusals);
  }
}

/// An engine opened off this isolate — or on it, where a test asks
/// ([debugOpenAppGpuEngineHere]), told a microtask later all the same: what
/// hears it is never told inside the build or paint that asked.
Future<GpuEngine> _opening() async {
  if (debugOpenAppGpuEngineHere) {
    return _opener()();
  }
  return GpuEngine.opening(_opener());
}

/// Lets go of the device the runner made on Flutter's adapter as the
/// process started ([GpuEngine.letTheLaunchesDeviceGo]) — once: the first
/// ask of [openAppGpuEngine] to end takes it, opened or refused, and every
/// one after finds nothing to let go. The engine's own device holds the
/// driver from then; one that would not open has no use for it (관제
/// 2026-12-02 23:42: 「GpuEngine.opening 이 돌아온 뒤 · 실패해도 finally ·
/// 놓기는 한 번만」).
///
/// ⚠️There, where the app asks for its engine after its first frame, and
/// not in [_opening]: [appGpuEngine] may have opened it without a word
/// before, and then no opening of [openAppGpuEngine]'s runs.
void _letTheLaunchesDeviceGo() {
  final letGo = _theLaunchesDevice;
  _theLaunchesDevice = null;
  letGo?.call();
}

void Function()? _theLaunchesDevice = GpuEngine.letTheLaunchesDeviceGo;

/// Test seam: what [openAppGpuEngine] lets go of from now on in place of
/// the runner's device, null for none — a `flutter test` process, which no
/// runner started, has none to let go of either way
/// ([GpuEngine.letTheLaunchesDeviceGo]).
@visibleForTesting
void debugTheLaunchesDeviceIs(void Function()? letGo) =>
    _theLaunchesDevice = letGo;

/// Test seam: [openAppGpuEngine] opens the engine on this isolate, as
/// [AppKernels.debugCompileHere] compiles its kernels. A widget test's
/// clock is pumped, and lends an opening on another isolate no real time to
/// finish in: the first test of a file asked for the engine and never had
/// it, and the canvas it showed never stood (🗣️a-process-first-test-never-
/// sees-the-canvas-stand-Q1 = 「시험에서는 엔진을 그 자리에서 연다」, 유저
/// 2026-11-20).
///
/// 🔬AND AN OPENING ON ANOTHER ISOLATE OUTLIVES THE WIDGET TEST THAT ASKED
/// FOR IT (an-engine-setup-hangs-in-a-batch, 2026-11-21): the process keeps
/// the opening ([openAppGpuEngine]), and what came back after that test
/// ended went on on the clock of a test nobody pumps any more — the next
/// test to wait for it in real time waited for good. Measured: a widget
/// test that asked and ended without a pump, then a test that waited —
/// stuck 20 s of 20 opened there, 0 ms opened here. A process that runs
/// many files (bundled) meets it wherever one asks and the next waits.
@visibleForTesting
bool debugOpenAppGpuEngineHere = false;

/// Test seam: how the app's engine is opened, in place of the adapter
/// [debugGpuAdapterChoice] names — a driver that refuses a device has
/// nothing to stand in for it but an opener that throws.
@visibleForTesting
GpuEngine Function()? debugAppGpuEngineOpener;
