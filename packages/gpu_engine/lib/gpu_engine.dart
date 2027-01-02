/// Anicel's GPU engine: one wgpu device on the adapter Flutter draws with,
/// the pool the app's tiles are stored in, and its kernels
/// (gpu-engine-skeleton, screen-on-the-engine).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show max, min;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, immutable, visibleForTesting;
import 'package:flutter/services.dart';

import 'src/engine_ffi.dart' as rust;
import 'src/texture_shim.dart' as shim;

/// The Android plugin (android/src/main/kotlin/.../GpuEnginePlugin.kt).
const _plugin = MethodChannel('gpu_engine');

/// The bundles of kernels the app has its engine make off this isolate
/// ([_compiledOff]), by the name the engine knows each by
/// (rust/src/off.rs).
enum _Bundle {
  blurs,
  stroke,
  stampLanding,
  fold,
  ink,
  celPixels,
  floods,
  selectionMasks,
  grid,
  wave,
  compositeShowing,
  gridLay,
  exportWarm,
  chains,
  blurStrips,
  plugin,
}

/// [bundle] made on [engine] by a thread of the engine's own, this isolate
/// going on meanwhile — seconds of it on some devices (`Engine::compiling`
/// has what was measured): what it made, and why where it was refused.
/// [of] is what it is made on (the chains' composite, the warmed export),
/// [flag] a screen's `bgra` or a plug-in's cut, [source] a plug-in's.
///
/// 🚨★★★NOT ON A WORKER ISOLATE (card
/// a-closing-app-waits-out-the-kernels-it-compiles-ahead, 관제 12-13
/// 23:31): each bundle was made in one call on an `Isolate.run`, and the
/// VM, shutting down as the app closed, waited for every isolate to come
/// out of its call — 🔬6.3 s and 8.3 s of a closed app's process, its
/// kernels compiling with no DXIL baked (공통 12-13, the main PC). The
/// engine's thread tells its number through the engine's one door, which
/// tells nothing once the app has gone ([GpuEngine.theAppGoes]).
Future<({Pointer<T> made, String? refused})>
_compiledOff<T extends NativeType>(
  GpuEngine engine,
  _Bundle bundle, {
  Pointer<NativeType>? of,
  bool flag = false,
  List<int> source = const [],
}) async {
  final made = Completer<bool>();
  var off = Pointer<rust.MadeOff>.fromAddress(0);
  _madeOff.handing(
    made,
    (number) => using((arena) {
      final name = utf8.encode(bundle.name);
      off = rust.madeOff(
        engine._engine,
        _bytes(arena, name),
        name.length,
        (of ?? nullptr).cast(),
        flag,
        _bytes(arena, source),
        source.length,
        _madeOff.told,
        number,
      );
      return off == nullptr ? 0 : 1;
    }),
  );
  if (off == nullptr) {
    throw GpuRefused(_lastError());
  }
  try {
    final ok = await made.future;
    return (
      made: rust.madeOffMade(off).cast<T>(),
      refused: ok ? null : _copiedOut(1024, (buffer, capacity) {
        return rust.madeOffRefused(off, buffer, capacity);
      }),
    );
  } finally {
    rust.madeOffFree(off);
  }
}

/// What each bundle made off this isolate is told by ([_compiledOff]).
final _madeOff = _Told<Completer<bool>>((_, made, ok) => made.complete(ok));

extension<T extends NativeType> on ({Pointer<T> made, String? refused}) {
  /// What was made — or why not, thrown as its verb throws it.
  Pointer<T> get orRefused => switch (refused) {
    final String why => throw GpuRefused(why),
    null => made,
  };
}

/// How many kernels the thread that asks has waited for the compile of
/// (rust/src/kernels/shared/mod.rs, `gpu_engine_kernels_built_here`): what
/// a test holds at none on the thread an app's frames are built on
/// (🗣️관제 2026-11-10 18:14, gpu-canonical-store ⑦).
int get debugKernelsCompiledHere => rust.kernelsBuiltHere();

/// How many waits for the GPU the thread that asks has made
/// (rust/src/device.rs, `gpu_engine_waits_here`): what a test holds at
/// none on the thread an app's frames are built on, over work that is to
/// wait there for nothing (🗣️관제 2026-11-12,
/// a-lost-gpu-device-keeps-the-unsaved-tiles: 「UI(또는 래스터) 스레드를
/// 붙잡는가? 붙잡으면 (B) 안에서 엔진 스레드 비동기로 옮긴 뒤 착지한다」).
int get debugWaitsHere => rust.waitsHere();

/// How many times the thread that asks has taken an engine's device in
/// hand (rust/src/device.rs, `gpu_engine_device_entered_here`): what a
/// test holds at none on the thread an app's frames are built on — a
/// verb's body runs on the engine's thread, whatever thread calls it
/// (🗣️유저 2026-11-13, H57-Q1: 「C · 합성 전체를 엔진 스레드로」).
int get debugDeviceEnteredHere => rust.deviceEnteredHere();

/// A job the engine would not do — a C entry answered that it failed, or
/// Flutter gave it no adapter or texture to do it with —, carrying the
/// engine's last error. ⛔Everything this library throws of the device's
/// is one, never a bare [StateError]: named, so an app can tell a job its
/// graphics device refused from what its own code threw, and say so
/// (🗣️gpu-canonical-store-Q14, 유저 2026-11-11: 「공통 알림 창으로 한 번
/// 알린다」).
///
/// Sent as it is from an isolate a kernel is compiled on
/// ([GpuEngine.opening]): it holds its message alone.
base class GpuRefused extends StateError {
  GpuRefused(super.message);

  /// Whether it was refused because the device of the engine that refused
  /// it is gone ([GpuEngine.isGone]) — whichever engine that was: one the
  /// app has let go of refuses so as well, for a job that ends after.
  ///
  /// 🚨READ FROM ITS WORDS, NOT A FIELD (board
  /// a-late-refusal-of-a-let-go-engine-shows-the-restart-window,
  /// 2026-11-17): a refusal reaches the app as its message alone — from a
  /// caller's last error, a body handed over unwaited, a done, and an
  /// isolate's send — and the engine says a gone device in one place, in
  /// these words (rust/src/device.rs, `Refusals::told`), which each of
  /// those carries on.
  bool get ofAGoneDevice => message.contains(_aGoneDevice);

  /// Whether it was refused because what was asked had been freed — by
  /// the holder's words ([_Held.ofIt]), read as [ofAGoneDevice] is: its
  /// words begin with what it was, 'a fold' or 'a plan'.
  bool get ofAFreedHandle => message.contains(_askedAfterItWasFreed);

  /// Whether the job itself is what was refused: the engine that refused
  /// it stands, and nothing it asked of had been freed. Others of that
  /// engine's are done as before — a film's next frame, another cut's.
  bool get ofTheJobItself => !ofAGoneDevice && !ofAFreedHandle;

  /// Whether it was refused as more than a page of this device's tiles
  /// takes at once — a chain run over too many, or over many times as many
  /// where it is run in parts, a row that reads too many
  /// (rust/src/kernels/composite/) —, read as [ofAGoneDevice] is:
  /// asked again, the same job is refused again, whatever memory is free.
  bool get ofMoreThanAPage => message.contains(_aPageHolds);
}

/// What the engine says of a device that is gone, wherever it says it
/// ([GpuRefused.ofAGoneDevice]).
const _aGoneDevice = 'the graphics device is gone';

/// What a holder says of what was asked after it was freed, wherever it
/// says it ([GpuRefused.ofAFreedHandle]).
const _askedAfterItWasFreed = 'was asked after it was freed';

/// What the engine says of a job past what a page of tiles holds, wherever
/// it says it ([GpuRefused.ofMoreThanAPage]).
const _aPageHolds = '; a page holds ';

/// A refusal a thread of the engine's told this isolate with no word of
/// its own — a body handed over unwaited tells only whether it worked —:
/// [what], and that the device is gone where [engine]'s is, in the
/// engine's words ([GpuRefused.ofAGoneDevice] reads them).
GpuRefused _toldRefused(GpuEngine engine, String what) =>
    GpuRefused(engine.isGone ? '$what: $_aGoneDevice' : what);

/// WHY A DEVICE WENT, as far as its engine can tell ([GpuEngine.wentBy]):
/// what the app says of it to the person once it stands on another.
///
/// 🗣️유저 2026-11-11 (a-lost-gpu-device-keeps-the-unsaved-tiles): 「그래픽
/// 장치가 왜 다시시작되었는지는 알수있게. 사용자는 앱 원인인지 다른건지
/// 모르니까 어느정도는 투명하게. 물론 확실하게 모를 가능성 높으니 그 경우
/// 가능성높은 원인을 알려주도록」.
///
/// ⚠️In the engine's order (rust/src/platform/mod.rs, `WENT_*`): the
/// number it answers is the place here.
enum GpuDeviceWent {
  /// Nothing says: Vulkan and Metal name no cause, and D3D12 none for a
  /// device its driver did not take.
  unsaid,

  /// For want of video memory.
  memory,

  /// Over what this app sent it: a job the driver stopped responding
  /// over, or a call it would not take.
  thisApp,

  /// Removed or turned off, or its driver upgraded.
  removal,

  /// Reset over a command badly formed — whose, nothing says.
  reset,

  /// Reset by its driver, which failed.
  driver;

  /// The cause the engine names by [code] — unsaid for one this library
  /// does not know.
  static GpuDeviceWent of(int code) =>
      code >= 0 && code < values.length ? values[code] : unsaid;
}

String _lastError() => _copiedOut(1024, rust.lastError);

/// The text one of the engine's functions copies out: [copy] writes up to
/// [capacity] bytes of its UTF-8 into the buffer it is handed and returns
/// the text's whole length (rust/src/lib.rs, `copy_out`) — what fit is
/// read.
String _copiedOut(
  int capacity,
  int Function(Pointer<Uint8> buffer, int capacity) copy,
) => using((arena) {
  final buffer = arena<Uint8>(capacity);
  final length = copy(buffer, capacity);
  final count = length < capacity ? length : capacity;
  return utf8.decode(buffer.asTypedList(count), allowMalformed: true);
});

/// The entries an array of [count] is allocated, for the C ABI to read
/// [count] of: one at least, since a calloc of nothing may answer null
/// (POSIX), which ffi's allocator throws on.
int _held(int count) => count == 0 ? 1 : count;

/// [bytes] as bytes of [arena]'s, for a call that reads them there —
/// written whole, so never zeroed first ([_readWhole] has why).
Pointer<Uint8> _bytes(Arena arena, List<int> bytes) =>
    arena.using(malloc<Uint8>(_held(bytes.length)), malloc.free)
      ..asTypedList(bytes.length).setAll(0, bytes);

/// The [count] bytes [read] has the engine write whole — or null where it
/// answers false, the engine having written none it stands by — kept where
/// the list keeps them, freed with it: NO STAGE ZEROED FIRST, NO COPY
/// AFTER.
///
/// 🔬2026-11-17, main PC, the float landing test's file — a test's screen
/// is read as each frame of it is laid — 28 s of its 487 zeroing a 63 MB
/// stage and 25 s copying it out (board ci-heaviest-files-draw-on-the-cpu):
/// ffi's `calloc` zeroes on Windows a byte at a time, in Dart
/// (`CallocAllocator._fillMemory`). 🔬Card whole-canvas-pixel-verbs-are-
/// slow-on-a-5000-canvas, 2026-12-04, the desktop's VM: a 5000² 픽셀 위
/// 붙여넣기 spent a fifth of its step zeroing the 100 MB its board was
/// handed up through ([_bytes]), and its 픽셀 복사 read the board back the
/// same way ([_stampPixels]). ↩️Till that day the surface's read alone
/// skipped the stage.
///
/// 🚨THE LIST IS THIS ISOLATE'S — IT MUST NOT LEAVE BY `Isolate.exit`: a
/// native finalizer runs as the isolate that attached it ends, so a list
/// a worker read this way and handed back as it ended is freed under the
/// isolate it was handed to. What any isolate reads ([_readOntoTheHeap])
/// is the Dart heap's. 🔬Card a-fresh-launch-crashed-right-after-its-
/// shaders-were-saved, 2026-12-04: a tip's coverage carried on a worker
/// ([GpuStampCarrier]) was scanned for ink on the UI isolate after the
/// worker had freed it — an access violation, the app gone (Surface,
/// 880c9c149 profile; a probe of `asTypedList(finalizer:)` across
/// `Isolate.run` reproduced it on the main PC).
Uint8List? _readWhole(int count, bool Function(Pointer<Uint8> into) read) {
  final bytes = malloc<Uint8>(_held(count));
  if (!read(bytes)) {
    malloc.free(bytes);
    return null;
  }
  return bytes.asTypedList(count, finalizer: malloc.nativeFree);
}

/// The [count] bytes [read] has the engine write whole — or null where it
/// answers false — on the Dart heap, so the isolate that read them may
/// hand them to another as it ends ([_readWhole] has why): read where no
/// list keeps them, never zeroed first, copied out once.
Uint8List? _readOntoTheHeap(
  int count,
  bool Function(Pointer<Uint8> into) read,
) {
  final bytes = malloc<Uint8>(_held(count));
  try {
    return read(bytes) ? Uint8List.fromList(bytes.asTypedList(count)) : null;
  } finally {
    malloc.free(bytes);
  }
}

/// How a read keeps what the engine wrote: [_readWhole] for this isolate,
/// [_readOntoTheHeap] for any.
typedef _Kept =
    Uint8List? Function(int count, bool Function(Pointer<Uint8> into) read);

/// What a C entry answered — an index, a count —, or its last error thrown
/// where it answered -1.
int _checked(int answer) {
  if (answer < 0) {
    throw GpuRefused(_lastError());
  }
  return answer;
}

/// [textures], as many pointers of [arena]'s.
Pointer<Pointer<rust.DabTexture>> _dabTextures(
  Arena arena,
  List<GpuDabTexture> textures,
) {
  final held = arena<Pointer<rust.DabTexture>>(textures.length);
  for (final (at, GpuDabTexture bitmap) in textures.indexed) {
    held[at] = bitmap._texture;
  }
  return held;
}

/// [rect] — [left, top, right, bottom) — as four words of [arena]'s.
Pointer<Int32> _rect(Arena arena, (int, int, int, int) rect) {
  final (left, top, right, bottom) = rect;
  return arena<Int32>(4)..asTypedList(4).setAll(0, [left, top, right, bottom]);
}

/// [_rect]'s, or null for none.
Pointer<Int32> _rectOrNull(Arena arena, (int, int, int, int)? rect) =>
    rect == null ? nullptr : _rect(arena, rect);

/// [values] as doubles of [arena]'s.
Pointer<Double> _doubles(Arena arena, List<double> values) =>
    arena<Double>(_held(values.length))
      ..asTypedList(values.length).setAll(0, values);

/// [words] as the engine reads a kernel's: a word below nothing as the i32
/// it is.
Pointer<Uint32> _words(Arena arena, List<int> words) =>
    arena<Uint32>(_held(words.length))
      ..asTypedList(words.length).setAll(0, words);

/// [matrix], checked to be `ColorFilter.matrix`'s twenty.
List<double> _twenty(List<double> matrix) {
  if (matrix.length != 20) {
    throw ArgumentError('a colour matrix of ${matrix.length}, not 20');
  }
  return matrix;
}

/// A kernel's submit-to-done time from its C ABI, which gives -1 on
/// failure.
Duration _ran(int nanos) {
  if (nanos < 0) {
    throw GpuRefused(_lastError());
  }
  return Duration(microseconds: nanos ~/ 1000);
}

/// 🚨WHAT ONE ENGINE MADE IS NAMED TO NO OTHER'S JOB. Each engine has a
/// wgpu instance of its own, and wgpu looks what a job names up in the
/// instance the job is on: a buffer of another's is no error it raises —
/// it panics, which ends the process, or, where the two instances' numbers
/// happen to meet, takes another buffer for it (🔬2026-11-13: `Cannot get
/// BufferId(2,2), found other resource BufferId(2,1)` — a picture made on
/// an engine the app had let go, its device gone, carried by the kernels
/// of the one it opened next; 🗣️gpu-canonical-store-Q11, 유저 2026-11-10:
/// 「장치를 잃으면 앱은 꺼지지 않고 새 장치를 열어 사본으로 되살린다」 — an
/// app that opens a second engine in its life is where two meet).
///
/// So what holds something a device made is of ONE engine, this one, and a
/// job names what another object holds through the engine the job is on
/// alone ([GpuEngine._its]), which refuses another's by name. No read of
/// another object's pointer is written any other way
/// (`test/architecture/a_job_names_what_its_own_engine_made_test.dart`).
///
/// ⛔Not one wgpu instance for every engine, which would make of a mixed
/// job an error wgpu raises (↩️weighed 2026-11-13): an adapter whose
/// driver was updated — the commonest loss, and a harmless one — is seen
/// by a DXGI factory made after the update and by none made before
/// (Microsoft Learn, `IDXGIFactory1::IsCurrent`, read that day; ⚠️read,
/// not measured — no test updates a driver), and an engine opened anew
/// makes its instance anew (rust/src/platform).
abstract interface class _OfAnEngine {
  /// The engine what it holds was made on.
  GpuEngine get _engine;
}

/// One wgpu device on the adapter Flutter draws with.
/// A stand of the engine's thread a test holds ([GpuEngine.debugStandHold]).
final class GpuStand {
  GpuStand._(this._stand);

  final Pointer<rust.Stand> _stand;

  /// Lets the stand go, once, and answers whether it still stood: false
  /// once it stood its limit out — what the test asked meanwhile waited
  /// for the engine's thread.
  bool letGo() => rust.engineStandLet(_stand);
}

class GpuEngine {
  GpuEngine._(Pointer<rust.Engine> engine, this.adapterLuid)
    : _given = _Held(engine, 'an engine', freedSays: ': $_aGoneDevice');

  /// Opens on Flutter's own adapter, so what the engine writes lives on
  /// the GPU that shows it: on Windows the one Flutter names by LUID;
  /// elsewhere Flutter names none to a plugin, so the only one there is
  /// (rust/src/device.rs, `open_sole`).
  factory GpuEngine.onFlutterAdapter() {
    if (!Platform.isWindows) {
      return GpuEngine._(_opened(rust.engineOpenSole()), null);
    }
    final luid = shim.flutterAdapterLuid();
    if (luid == 0) {
      throw GpuRefused('Flutter gave no graphics adapter');
    }
    return GpuEngine._(_opened(rust.engineOpen(luid)), luid);
  }

  /// Opens on the platform's first adapter — `flutter test`'s, where no
  /// Flutter names one (rust/src/device.rs, `open_first`).
  factory GpuEngine.onFirstAdapter() =>
      GpuEngine._(_opened(rust.engineOpenFirst()), null);

  /// [open] — one of the factories above — run on an isolate of its own,
  /// the engine coming back by its address, so the caller's isolate goes
  /// on while a device opens (0.6–1.2 s, 보드/인프라 2026-11-07). The device
  /// opens on a thread of the engine's own either way (rust/src/device.rs,
  /// `opened`), but the isolate that asks waits for that thread
  /// (grid-on-the-engine, 관제 2026-11-08 20:54: 「장치는 첫 프레임 뒤에」).
  static Future<GpuEngine> opening(GpuEngine Function() open) async {
    final (address, luid) = await Isolate.run(() {
      final engine = open();
      return (engine._engine.address, engine.adapterLuid);
    });
    return GpuEngine._(Pointer.fromAddress(address), luid);
  }

  /// Lets go of the device the Windows runner made on Flutter's adapter as
  /// the process started, the driver up for the engine's own by the time
  /// it opens (windows/gpu_engine_plugin_c_api.cpp,
  /// `GpuEnginePluginCApiWarmTheDriver`) — nothing elsewhere, nor where no
  /// runner started the process, nor where it is let go already. Asked
  /// once an engine on Flutter's adapter has its device, or would not open:
  /// the driver stays up while one device of the process holds it.
  static void letTheLaunchesDeviceGo() => shim.letTheLaunchesDeviceGo?.call();

  static Pointer<rust.Engine> _opened(Pointer<rust.Engine> engine) {
    if (engine == nullptr) {
      throw GpuRefused(_lastError());
    }
    return engine;
  }

  /// Names [folder] as where each engine opened from now on keeps the
  /// shaders it compiles, for the next launch to hand its driver instead
  /// of compiling them again — on Windows what DXC made, and what the
  /// driver made of each pipeline on it (rust/vendor/wgpu-hal,
  /// compile_cache.rs). 🗣️유저 2026-11-13,
  /// the-wait-window-stands-seven-seconds-on-the-surface-Q1 「디스크 캐시」.
  /// And, [rememberingPasses], which passes its plans ask for: a build whose
  /// shaders are others makes them there as the hand rests, not each under
  /// the hand that first asks for it (rust/src/kernels/composite/
  /// asked_before.rs).
  static void keepShadersIn(String folder, {required bool rememberingPasses}) =>
      using((arena) {
        final bytes = utf8.encode(folder);
        rust.keepShadersIn(
          _bytes(arena, bytes),
          bytes.length,
          rememberingPasses ? 1 : 0,
        );
      });

  /// The app goes: no thread of the engine's tells this isolate anything
  /// from here on (rust/src/told.rs — a listener called once its isolate
  /// has gone ends the process). The engine's plugins say so as Flutter
  /// lets go of them where it does before the isolate goes (Windows,
  /// Android, iOS); ⚠️macOS and Linux shut the engine down with no plugin
  /// told, and an app there says so as its exit is granted. ⛔Not where the
  /// isolate may stay: what it waits for would never come.
  static void theAppGoes() => rust.theAppGoes();

  /// Test seam: tells [number] by [told] through the engine's door
  /// ([theAppGoes]) [millis] after this returns, from a thread of the
  /// engine's own; false where it could make none.
  @visibleForTesting
  static bool debugToldAfter(
    Pointer<NativeFunction<Void Function(Uint64, Bool)>> told,
    int number, {
    required int millis,
  }) => rust.debugToldAfter(told, number, millis);

  /// Has each engine opened from now on compile its shaders for the shader
  /// model [model] names — 60 for 6.0 to 69 for 6.9 —, where its device
  /// goes as high; null, its device's own (rust/src/platform/mod.rs,
  /// `gpu_engine_compile_shaders_as`). D3D12's alone. ⛔The bake's alone
  /// (tool/release_build.sh): the app compiles for its device's model.
  static void compileShadersAs(int? model) => rust.compileShadersAs(model ?? 0);

  /// Test seam: has each engine opened from now on wait [limit] for each
  /// answer of its driver's; null, the app's own (rust/src/device.rs,
  /// `gpu_engine_debug_opens_within` has why a test run asks for more).
  /// Said by the app's opener, which opens a test's engines too.
  static void debugOpensWithin(Duration? limit) =>
      rust.debugOpensWithin(limit?.inSeconds ?? 0);

  /// How long an engine opened now waits for each answer of its driver's.
  @visibleForTesting
  static Duration get debugOpenLimit =>
      Duration(seconds: rust.debugOpenLimit());

  /// 🚨Asked only through [_Held.ofIt], as a pool and a screen are: what
  /// still holds this engine once it is closed — a picture made on it, a
  /// told answer on its way — is refused by name, and reads no freed
  /// memory (card a-test-file-of-two-engines-a-test-grows-past-the-8-gb-cut:
  /// the app closes the engine it let go once its ledger is through,
  /// `letTheGoneAppGpuEngineGo`). Refused as a gone device's job is
  /// ([GpuRefused.ofAGoneDevice]): its device is let go, and a job of it
  /// that ends after the app stands on another is told of no more (board
  /// a-late-refusal-of-a-let-go-engine-shows-the-restart-window).
  Pointer<rust.Engine> get _engine => _given.ofIt;
  final _Held<rust.Engine> _given;

  /// Whether [close] has freed it ([_whyNotDone]).
  bool get _closed => _given.freed;

  /// The adapter's LUID where Flutter names its adapter by one (Windows).
  final int? adapterLuid;
  Pointer<rust.Fill>? _fill;

  Pointer<rust.Fill> get _fillKernel => _fill ??= rust.fillNew(_engine);

  /// [made], for a job on this engine to name — refused by name where
  /// another engine made it ([_OfAnEngine]).
  T _its<T extends _OfAnEngine>(T made) {
    if (!identical(made._engine, this)) {
      throw GpuRefused('a job on one engine named what another engine made');
    }
    return made;
  }

  /// [target]'s texture, for a draw on this engine to write [rect] of —
  /// [left, top, right, bottom), the whole of it where null: what the
  /// target was said to hold is forgotten ([GpuSurface.kept]), and what the
  /// draw writes is counted as changed ([GpuSurface.settle]). Every draw
  /// reaches a target's texture through here.
  Pointer<rust.Texture> _toDrawOn(
    GpuSurface target,
    (int, int, int, int)? rect,
  ) {
    final texture = _its(target)._texture;
    target
      ..kept = null
      .._wrote(rect);
    return texture;
  }

  String get adapterName => _copiedOut(
    256,
    (buffer, capacity) => rust.engineAdapterName(_engine, buffer, capacity),
  );

  /// This process's use of the adapter's memory, as the OS says it
  /// ([GpuVideoMemory]).
  GpuVideoMemory get videoMemory => using((arena) {
    final report = arena<rust.VideoMemoryReport>();
    rust.engineVideoMemory(_engine, report);
    final said = report.ref;
    int? where(int bit, int bytes) => said.flags & bit == 0 ? null : bytes;
    return (
      integrated: said.flags & rust.videoMemoryIntegrated != 0,
      used: where(rust.videoMemoryUsedSaid, said.used),
      budget: where(rust.videoMemoryBudgetSaid, said.budget),
      inSystem: where(rust.videoMemoryInSystemSaid, said.inSystem),
      total: where(rust.videoMemoryTotalSaid, said.total),
    );
  });

  /// What the device's allocator holds of the GPU's memory in blocks
  /// ([GpuAllocatorBlocks]), as it said when it was last read — read again
  /// on the engine's thread at each ask, which waits for none of it: an ask
  /// says what the ask before it had read. Null till one was read, and
  /// where the allocator keeps no such account.
  GpuAllocatorBlocks? get allocatorBlocks => using((arena) {
    final report = arena<rust.BlocksReport>();
    rust.engineBlocks(_engine, report);
    final said = report.ref;
    return said.said == 0
        ? null
        : (
            reserved: said.reserved,
            allocated: said.allocated,
            blocks: said.blocks,
            views: said.views == 0
                ? null
                : (most: said.viewsMost, held: said.views),
          );
  });

  /// The bytes the engine keeps for pictures that are no picture's. Every
  /// [GpuScreen]'s canvas lies in slots of one pool of the engine's, as a
  /// cel's tiles do in a [GpuPool]'s, and a page of it stays made for the
  /// next picture: its slots nobody holds are these —
  /// and the composite's work buffer, kept from one run to the next, and
  /// the buffers its composes run in and its shows are drawn through,
  /// kept from one to the next while a hand is at work and none at rest
  /// ([restsAfter]). Till they
  /// are given back ([givePicturesBackPast]).
  int get idlePictureBytes => rust.picturesIdleBytes(_engine);

  /// The bytes of the pages the engine's pictures have their tiles on,
  /// made — a page whole, its free slots too: what the debug window says
  /// the engine's pictures hold by its own count, beside the census's
  /// holders of them. Read off the engine's thread.
  int get pictureBytes => rust.picturesBytes(_engine);

  /// The bytes of the tiles the engine's pictures hold that none of them
  /// weighs. Screens composed of the same hold one tile for it, weighed by
  /// the screen that made it ([GpuScreen.bytes]); that one let go while
  /// others hold the tile, none of them weighs it — these, till the last
  /// of them lets it go, each as it lies ([GpuScreen.bytes]). What a
  /// budget and the memory census count beside the screens' own bytes;
  /// read off no lock, on any thread.
  int get unownedPictureBytes => rust.picturesUnownedBytes(_engine);

  /// Gives back what the engine keeps for pictures nobody holds till it is
  /// [mostIdle] bytes: the pages of their pool with every slot free, the
  /// last first, then the buffers a compose's rows run first are made in
  /// and then the composite's work buffer — what only makes the next
  /// picture cheaper, as a [GpuPool]'s free pages are
  /// ([GpuPool.giveBackPast]). A page a picture is on stays.
  void givePicturesBackPast(int mostIdle) =>
      rust.picturesGiveBack(_engine, mostIdle);

  /// How long after the last compose handed to an engine, or the last of
  /// an export's frames, the hand is taken to rest: the engine then lets go
  /// of the buffers its composes ran in, its shows were drawn through and
  /// its exports made their frames in, kept for the next
  /// (rust/src/kernels/composite/spares.rs,
  /// `gpu_engine_pictures_rest`). Null where no launch said so — a
  /// test's engine arms no timer, which a widget test's clock would not
  /// end (as the app's `EngineTileLedger.copiesAtRest`).
  ///
  /// 🗣️유저 2026-11-20 23:20 (a-transform-drag-over-folder-rows-draws-a-
  /// frame-in-a-third-of-a-second-Q1 = b): 「손을 떼면 바로 놓는다」 —
  /// 「들고있는게 너무 비효율적인거같은데」. What a drag takes again from
  /// one compose to the next is kept through no rest.
  static Duration? restsAfter;

  /// What lets go once the hand rests ([_handAtWork]).
  Timer? _atRest;

  /// A compose was handed over — [GpuComposite.run], [GpuComposite.show],
  /// [GpuScreen.compose], [GpuScreen.composeOver] — or a move, which keeps
  /// a buffer as they do ([GpuComposite.move]), or a stack shown with a
  /// buffer opened ([GpuScreen.showStack]), or a frame of an export: shot
  /// ([surfaceOfAShot]), made ([GpuExport.stack], [GpuExport.shot]),
  /// converted, read back
  /// ([GpuReadout.mapping]) — each takes a buffer kept: a hand is at work,
  /// and rests once none is for [restsAfter]. The engine takes the rest
  /// in turn behind what it was handed before, this isolate waiting for
  /// none of it.
  void _handAtWork() {
    final rest = restsAfter;
    if (rest == null) {
      return;
    }
    _atRest?.cancel();
    _atRest = Timer(rest, _rests);
  }

  /// The hand rests ([_handAtWork]): the engine lets go of what its
  /// composes kept and folds its pictures' tiles, and tells this isolate
  /// once those folds are through ([_rested]).
  void _rests() =>
      rust.picturesRest(_engine, _rested.told, _rested.kept(this));

  /// The rests on their way ([_rests]), each told by its number once its
  /// folds are through, and whether the engine's pictures were weighed
  /// again by then — not where a hand at work ended the folds, nor where
  /// none ran (rust/src/kernels/pool/mod.rs, `Pictures::rests`).
  static final _rested = _Told<GpuEngine>((_, _, weighed) {
    if (weighed) {
      _picturesWeighedAgain.tick();
    }
  });

  static final _picturesWeighedAgain = _Ticks();

  /// Ticks each time a rest has weighed an engine's pictures again, each
  /// tile as it lies ([GpuScreen.bytes]) — any engine's of this isolate.
  ///
  /// WHAT THE PICTURES WEIGH IS THE ROOM THEIR KEEPERS HAVE: a screen's
  /// bytes are read, not heard, and folded at a rest they read lighter
  /// with nothing told — one that keeps pictures within a line, and rests
  /// for want of room, looks again by this (the app's playback line).
  static Listenable get picturesWeighedAgain => _picturesWeighedAgain;

  /// Test seam: whether anyone hears [picturesWeighedAgain] — what a
  /// keeper let go of must not: the ticks outlive every keeper.
  @visibleForTesting
  static bool get debugPicturesWeighedAgainIsHeard =>
      _picturesWeighedAgain.isHeard;

  /// Test seam: whether a rest is on its way ([_handAtWork]).
  @visibleForTesting
  bool get debugRestOnItsWay => _atRest?.isActive ?? false;

  /// Whether the device is gone — the driver took it away (a reset, an
  /// update, a wake from sleep), or the engine's thread ended under it
  /// (rust/src/device.rs, `Refusals`): every job that waits for it is
  /// refused from then on ([GpuRefused]), and nothing made on this engine
  /// is of use again. Known once a job has waited — the word that a
  /// device is lost comes inside a wait — and, where the device's driver
  /// says that it took one (D3D12), whenever this is asked
  /// (rust/src/device.rs, `Refusals::asks`).
  ///
  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
  /// 유지한다」 — a lost device is not the app's end.
  ///
  /// Closed, it is gone: its device is let go ([close]).
  bool get isGone => _closed || rust.engineGone(_engine);

  /// Whether [close] has been called: nothing of this engine is asked
  /// after but [isGone], which says it is.
  bool get isClosed => _closed;

  /// Why the device went, as far as anything says ([GpuDeviceWent]) —
  /// unsaid while it is there.
  /// Closed, why it went as it was closed ([close]).
  GpuDeviceWent get wentBy =>
      _wentAsClosed ?? GpuDeviceWent.of(rust.engineWentBy(_engine));

  GpuDeviceWent? _wentAsClosed;

  /// What this engine has encoded and not submitted, where anything is
  /// ([leftOpen]) — `left open +MICROS FILE:LINE as-one=N behind=N asked=N`:
  /// since when, how many say more of it comes ([inOneSubmit]), the bodies
  /// behind it, and how many wait to be told of it — then what it submitted
  /// that the GPU has not said it finished, the
  /// oldest first, after the newest eight it has — a line each:
  /// `submit #N at MICROS FILE:LINE dispatches=N groups=N STATE`, STATE
  /// `unfinished`, or `heard=+MICROS done` — how long after it was made
  /// the engine heard it finished — the newest of those `last-done`; its
  /// MICROS on the clock [DateTime.now]'s `microsecondsSinceEpoch` reads.
  /// Asks nothing of the engine's thread or the device: what the app
  /// writes down as a device goes (H63).
  String get unfinishedSubmits => _copiedOut(
    16384,
    (buffer, capacity) => rust.engineUnfinished(_engine, buffer, capacity),
  );

  /// How long what this engine encoded has stood unsubmitted — none where
  /// nothing does: a step's is sent within milliseconds, and nothing is
  /// seen of what stands. Asks nothing of the engine's thread or the device.
  Duration get leftOpen =>
      Duration(microseconds: _closed ? 0 : rust.engineLeftOpen(_engine));

  /// How many submits of this engine the GPU has not said it finished — as
  /// of the device's last poll (rust/src/submits.rs, `Submits::behind`).
  /// Asks nothing of the engine's thread or the device.
  int get submitsBehind => rust.engineSubmitsBehind(_engine);

  /// What this engine's compiler made since it opened, and what ran
  /// meanwhile without it (rust/src/device.rs, `Compiles`) — the frame
  /// statistics' COMPILE line. Asks nothing of the engine's thread or the
  /// device.
  GpuCompiles get compiles => using((arena) {
    final into = arena<Uint64>(6);
    rust.engineCompiles(_engine, into);
    return compilesSaid(into.asTypedList(6));
  });

  /// The compiles [said] in the engine's six words
  /// (rust/src/device.rs, `gpu_engine_compiles`): what [compiles] reads.
  @visibleForTesting
  static GpuCompiles compilesSaid(List<int> said) => (
    made: said[0],
    micros: said[1],
    longestMicros: said[2],
    underWay: said[3],
    stoodIn: said[4],
    // The OS keeps them, and says nothing (rust/src/platform/apple.rs).
    found: said[5] == -1 ? null : said[5],
  );

  /// Whether this engine's device has a clock of its own
  /// (rust/src/clock.rs): what a timed engine tells the GPU's time by
  /// ([took]) — none told where it has not.
  bool get clocked => rust.engineClocked(_engine);

  /// Times this engine from here on, or no longer (rust/src/took.rs):
  /// while it is, each body handed to its thread and each submit is timed
  /// by where in the engine it was made ([took]) — a submit by the GPU's
  /// own clock where the device has one ([clocked]), and waited for by no
  /// one: the engine timed is the engine untimed. Asked for what it is
  /// already, it keeps what it has.
  void timesItsPlaces(bool timed) => rust.engineTimed(_engine, timed);

  /// Makes this engine's pictures — a screen's canvas, a frame's picture
  /// kept for playback — under the composite variant [variant] from here
  /// on ([GpuCompositeVariant]): [GpuCompositeVariant.none], as their
  /// plans lay them, till this says otherwise; each other leaves a part of
  /// the composite's pass out, its pixels wrong, for the debug window to
  /// tell what a device's GPU takes its time on. A picture made under one
  /// is kept apart from one made under another (rust/src/kernels/pool,
  /// `Pictures::made_under`). Asks nothing of the engine's thread or the
  /// device.
  void makesPicturesUnder(GpuCompositeVariant variant) =>
      rust.picturesVariant(_engine, variant.index);

  /// What each place of this engine took since this was last asked
  /// ([GpuPlaceTook]) — none while it is not timed ([timesItsPlaces]).
  /// Asks nothing of the engine's thread or the device.
  List<GpuPlaceTook> took() => placesTook(
    _copiedOut(
      16384,
      (buffer, capacity) => rust.engineTook(_engine, buffer, capacity),
    ),
  );

  /// The places [told] says took anything, as the engine tells them a
  /// line each (rust/src/took.rs, `Took::told`): what [took] reads.
  @visibleForTesting
  static List<GpuPlaceTook> placesTook(String told) => [
    for (final line in told.split('\n'))
      if (_placeTook.firstMatch(line) case final said?)
        (
          whose: GpuPlaceWhose.values.byName(said[1]!),
          place: said[2]!,
          times: int.parse(said[3]!),
          micros: int.parse(said[4]!),
          longest: int.parse(said[5]!),
          groups: int.parse(said[6]!),
        ),
  ];

  /// A line of what the engine's places took. One cut short by the
  /// buffer's room is no line.
  static final RegExp _placeTook = RegExp(
    r'^(cpu|ask|gpu|part) (.+:\d+) times=(\d+) micros=(\d+) longest=(\d+) '
    r'groups=(\d+)$',
  );

  /// Test seam: the error the device raised that no job has been refused
  /// by yet, or null — taken, so no job is refused by it after. An error
  /// on a way that never waits is told to no one, and a test asks as it
  /// ends.
  String? debugTakeNoted() {
    final noted = _copiedOut(
      1024,
      (buffer, capacity) => rust.engineNoted(_engine, buffer, capacity),
    );
    return noted.isEmpty ? null : noted;
  }

  /// How many waits for the GPU passed the engine's limit with its
  /// device standing (rust/src/device.rs, `Refusals::past`) — the GPU at
  /// one job longer than the engine waits for any. ⛔Not read from a
  /// refusal's words: a body handed over unwaited carries none
  /// ([_toldRefused]).
  int get waitsPastTheirLimit => rust.engineLate(_engine);

  /// Test seam: a wait ended past its limit, as the engine ends one the
  /// GPU does not answer — which no test waits out: thrown as that wait's
  /// caller hears it.
  Never debugWaitPastItsLimit() {
    rust.engineWaitLate(_engine);
    throw GpuRefused(_lastError());
  }

  /// Test seam: the device destroyed — the nearest a test comes to a
  /// driver taking it away, which no test does. [isGone] says so once a
  /// job has waited — at once where it went [forMemory], the one cause a
  /// test can name ([wentBy]).
  void debugLose({bool forMemory = false}) =>
      rust.engineLose(_engine, forMemory);

  /// Test seam: the engine's thread stands still in its turn till the
  /// stand handed back is let go ([GpuStand.letGo]), this isolate waiting
  /// for none of it — what a test does meanwhile meets what is handed over
  /// behind it before it has run, however late it asks. ↩️It stood for so
  /// long till 2026-12-04, and a test judged by the wall's clock what it
  /// met (`gpu_engine_stand_hold` has why).
  GpuStand debugStandHold() => GpuStand._(rust.engineStandHold(_engine));

  /// Ends once the GPU has finished all that was submitted on this engine
  /// before it, in turn — nothing submitted after it, whoever by
  /// (`Engine::done_then`'s 🚨) — with no wait on this isolate, which goes
  /// on meanwhile: the engine's
  /// thread for waits does (rust/src/device.rs, `gpu_engine_done_then`) —
  /// and no job of this or any isolate stands behind it. Fails by a
  /// [GpuRefused] naming why where it did not finish — past the engine's
  /// limit, or the device gone — as a wait does; and where a body handed
  /// over unwaited from this isolate's thread since its last done failed,
  /// by the first of those ([GpuScreen.compose], [GpuScreen.showStack]) —
  /// asked of the GPU behind each of them (rust/src/device.rs,
  /// `Engine::done_then`). One asked in the turn a body is handed over is
  /// told of that body.
  ///
  /// 🗣️유저 2026-11-12 (a-float-in-hand-draws-the-frame-as-it-stands-Q2):
  /// a screen's frame is put up as the GPU finishes it, the thread that
  /// builds the app's frames waiting for none of it ([debugWaitsHere]).
  ///
  /// Ends with how the wait went ([GpuWaited]) — null where the engine
  /// kept no word of it — for whoever reads why a frame took as long as it
  /// did (`ScreenTexture`'s finish).
  Future<GpuWaited?> done() =>
      _toldOnce((told, wait) => rust.doneThen(_engine, told, wait));

  /// What [hands] hands the engine, ended by a thread of the engine's
  /// telling `told` of the wait it is handed ([_waits]).
  Future<GpuWaited?> _toldOnce(
    void Function(
      Pointer<NativeFunction<Void Function(Uint64, Bool)>> told,
      int wait,
    )
    hands,
  ) {
    final ended = Completer<GpuWaited?>();
    hands(_waits.told, _waits.kept((ended: ended, engine: this)));
    return ended.future;
  }

  /// Whether Flutter's GPU is through with its frame numbered [frame]
  /// ([FluttersFrames.drawn]) — asked before a surface that frame may read is
  /// drawn over, and waited for by nobody. True where Flutter numbers none.
  bool isThroughWithFlutters(int frame) {
    if (FluttersFrames.debugFrames case final frames?) {
      return frames.through() >= frame;
    }
    return _closed ||
        !FluttersFrames.told ||
        rust.fluttersFrameThrough(_engine, FluttersFrames._fence) >= frame;
  }

  /// What [hands] answers, all it hands the engine — and, [tillTheTurnsEnd],
  /// what the microtasks it asks for hand it — in one submit to the GPU
  /// (rust/src/device.rs, `Engine::together`): sent once the last of it is
  /// handed over, or by what of it is to go at once, a frame's going up
  /// beneath the window ([GpuUnder.show]) or a cut that keeps the device no
  /// longer than a budget. A [done] asked meanwhile is told of that submit.
  ///
  /// ⛔For what comes one behind another while the GPU has nothing else to
  /// begin on — a step of a stroke, a frame drawn: a submit costs the
  /// engine's thread whatever it holds.
  ///
  /// Where [saysAsOne] is off it is handed over as anything else is, each
  /// body sent as the engine is through with it.
  T inOneSubmit<T>(T Function() hands, {bool tillTheTurnsEnd = false}) {
    if (!saysAsOne) {
      return hands();
    }
    rust.engineTogether(_engine, true);
    try {
      return hands();
    } finally {
      tillTheTurnsEnd ? scheduleMicrotask(_allHanded) : _allHanded();
    }
  }

  /// Whether [inOneSubmit] says so to the engine.
  ///
  /// 🚨⛔OFF SINCE 2026-12-26 (관제, for 1117; card the-playhead-stands-still-
  /// in-a-fast-scrub-and-takes-the-ruler-no-more): 🔬검증/서피스, three of some
  /// forty fresh openings scrubbed on the Surface, the whole canvas stood till
  /// a press on something else, a frame's done 100 s in the engine's hands
  /// with nothing of it at the GPU. The engine kept the count of who says so
  /// on the one of its threads that heard it, and another has its turn once a
  /// body between the beginning and the end waits: the beginning stood where
  /// it was, and nothing encoded on that thread was sent from then on.
  /// 🔬Seen: with that count set to 0 in an app that stood the canvas
  /// followed the ruler twelve times of twelve, and with 1 none of twelve.
  /// ↪️The engine keeps it with its turn now (device.rs, `said_as_one`): on
  /// again once more than forty openings scrubbed so on the Surface have not
  /// stood once.
  static bool saysAsOne = false;

  void _allHanded() {
    if (!_closed) {
      rust.engineTogether(_engine, false);
    }
  }

  /// Whether the GPU finished, within [bound], all that was submitted on
  /// this engine before it, in turn — as [done] would end — this isolate
  /// waiting that long and no longer, outside the driver
  /// (rust/src/device.rs, `gpu_engine_done_within`): false past it, and
  /// on an engine closed. Counted as a wait here ([debugWaitsHere]).
  ///
  /// 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3 (유저
  /// 2026-12-04, 「(가) 상한까지만 기다린다」): what the timeline grid's screen
  /// puts its frame up by, in the frame that asked for it.
  bool doneWithin(Duration bound) =>
      !_closed && rust.doneWithin(_engine, bound.inMicroseconds);

  /// Told how each wait on this isolate went as the GPU finished it
  /// ([done]), whoever asked it and on whichever engine.
  static void Function(GpuWaited waited)? heardDone;

  /// How the wait [wait] went where it finished — taken
  /// (rust/src/device.rs, `gpu_engine_done_waited`).
  GpuWaited? _waitedOf(int wait) => _closed
      ? null
      : using((arena) {
          final into = arena<Uint64>(2);
          if (!rust.doneWaited(_engine, wait, into)) {
            return null;
          }
          return (queuedMicros: into[0], polledMicros: into[1]);
        });

  /// The waits on their way ([done]), and how a thread of the engine's
  /// tells this isolate one has ended: by its number, and whether the GPU
  /// finished.
  static final _waits =
      _Told<({Completer<GpuWaited?> ended, GpuEngine engine})>((
        wait,
        asked,
        finished,
      ) {
        if (finished) {
          final waited = asked.engine._waitedOf(wait);
          asked.ended.complete(waited);
          if (waited != null) {
            heardDone?.call(waited);
          }
        } else {
          asked.ended.completeError(GpuRefused(asked.engine._whyNotDone(wait)));
        }
      });

  /// Why the wait [wait] did not end with the GPU done — taken. 🚨Of an
  /// engine closed meanwhile nothing is read: its thread tells the waits
  /// still on their way as it goes, and they come here after it has.
  String _whyNotDone(int wait) {
    if (_closed) {
      return 'the engine was closed before the GPU had finished';
    }
    return _copiedOut(
      1024,
      (buffer, capacity) => rust.doneFailure(_engine, wait, buffer, capacity),
    );
  }

  /// A texture of [width] × [height] 8-bit texels, BGRA when [bgra] — laid
  /// out for the CPU to read too unless [asTheDriverChooses], where the
  /// platform lets that be said: Android alone, where drivers keep such a
  /// buffer uncompressed and so nothing compressed is seen differently by
  /// Flutter's device and the engine's (rust/src/platform/android.rs,
  /// `allocated`). Elsewhere the two are one.
  GpuSurface surface(
    int width,
    int height, {
    required bool bgra,
    bool asTheDriverChooses = false,
  }) => _surfaceOrWhy(
    rust.surfaceNew(_engine, width, height, bgra, !asTheDriverChooses),
    width,
    height,
    bgra: bgra,
    asTheDriverChooses: asTheDriverChooses,
  );

  /// A texture of [width] × [height] 8-bit texels, BGRA when [bgra], for a
  /// frame to be shown on and made of ([GpuExport.shot]), which
  /// nothing else shows: one of the engine's own, kept from the last shot
  /// of the size while a hand is at work ([restsAfter]). What lies on it is
  /// what that shot left: a frame is shown over all of it.
  GpuSurface surfaceOfAShot(int width, int height, {required bool bgra}) {
    _handAtWork();
    return _surfaceOrWhy(
      rust.surfaceOfAShot(_engine, width, height, bgra),
      width,
      height,
      bgra: bgra,
      asTheDriverChooses: false,
    );
  }

  GpuSurface _surfaceOrWhy(
    Pointer<rust.Surface> surface,
    int width,
    int height, {
    required bool bgra,
    required bool asTheDriverChooses,
  }) {
    if (surface == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuSurface._(
      this,
      surface,
      width,
      height,
      bgra,
      asTheDriverChooses: asTheDriverChooses,
    );
  }

  /// 🔬The way a [surface] reaches Flutter's screen on this engine, for the
  /// debug screen — on Android `ahb` where the device makes a screen of an
  /// AHardwareBuffer, else `ahb no — ` and what stands in the way: the
  /// extension, Vulkan 1.1, or the device's answer for a storable image
  /// (rust/src/platform/android.rs, `screen_said`).
  String get screenSaid => _copiedOut(
    1024,
    (buffer, capacity) => rust.screenSaid(_engine, buffer, capacity),
  );

  /// Test seam: the engine keeps none of its kernels, as a launch finds it
  /// (rust/src/device.rs, `Kernels`) — what holds one keeps it, and the
  /// next asked for is compiled.
  void debugForgetKernels() => rust.kernelsForget(_engine);

  /// [ahead], what the engine compiles apart — a composite's own passes,
  /// which no one waits for — waiting till it is through, however it ends:
  /// the compiler is one, and a pass asked for meanwhile takes a second of
  /// it between two of the kernels [ahead] compiles (rust/src/device.rs,
  /// `Apart`).
  ///
  /// ⛔No hold without its letting go (🗣️관제 2026-11-11 06:07: 「잡은 것은
  /// 모든 길에서 놓여야 한다」): a hold left on, no plan would ever run on a
  /// pass of its own. The last let go is what [compilesApartLetGo] waits
  /// for.
  Future<T> whileCompilesApartWait<T>(Future<T> Function() ahead) async {
    rust.apartHold(_engine);
    try {
      return await ahead();
    } finally {
      rust.apartLet(_engine);
      if (rust.apartHeld(_engine) == 0) {
        _apartLetGo?.complete();
        _apartLetGo = null;
      }
    }
  }

  /// Completes once nothing holds what the engine compiles apart
  /// ([whileCompilesApartWait]): where what this isolate has compiled off
  /// it with no one waiting for it — the frame grids' kernels, each row
  /// drawing itself till they are there — stands before it asks for the
  /// compiler.
  ///
  /// 🚨★★★A WAIT FOR A HOLD IS MADE WHERE THE HOLD IS LET GO — on this
  /// isolate, never on a worker. 🐞the-windows-app-stays-after-its-window-
  /// closes (관제 2026-11-16 00:46, the build round's smoke): this waited on
  /// a worker ([Isolate.run]) in the engine (`Apart::wait`), and the app
  /// closed while it compiled ahead what a hand needs never ended — the
  /// isolate that would let go went down first, and the VM waited for the
  /// worker for good. 🔬A release with each worker named, closed 15 s into a
  /// launch of a fresh profile: `waiting for isolate gpu_engine:477 to
  /// check in` past 40 s; closed at 60 s, gone in 0.5 s (공통 2026-11-16).
  /// ⛔So the engine has no verb that waits for a hold: a worker cannot
  /// stand for what only the app's isolate does.
  ///
  /// ⚠️Holds made through this [GpuEngine] are the ones that wake it: the
  /// app holds and waits on its own isolate (`compileAppKernelsAhead`).
  Future<void> compilesApartLetGo() async {
    // A turn of this isolate first: who holds as the engine is told open
    // holds within that turn, and is seen here.
    await Future<void>.delayed(Duration.zero);
    if (rust.apartHeld(_engine) == 0) {
      return;
    }
    await (_apartLetGo ??= Completer<void>()).future;
  }

  /// What [compilesApartLetGo] waits for while a hold is on: completed as
  /// the last is let go ([whileCompilesApartWait]).
  Completer<void>? _apartLetGo;

  /// Test seam: how many hold what the engine compiles apart
  /// ([whileCompilesApartWait]).
  int get debugCompilesApartHeld => rust.apartHeld(_engine);

  /// Frees the device; every surface must be freed first.
  void close() {
    // A rest on its way would be taken on an engine freed.
    _atRest?.cancel();
    final fill = _fill;
    if (fill != null) {
      rust.fillFree(fill);
    }
    _wentAsClosed = wentBy;
    rust.engineClose(_given.letGo());
  }
}

/// What a kernel writes for the screen to show: a texture the compute pass
/// fills and Flutter shows through a [SharedTexture], on every platform.
///
/// ↩️ONE CLASS SINCE ANDROID'S WINDOW WENT (2026-11-23): a sealed target
/// stood over it and the window (`GpuWindow`), the window's images the
/// kernels stored straight into. With the window gone it had one child —
/// two names for one question (관제 2026-11-24, card
/// gpu-target-has-one-child-left) —, folded into it.
class GpuSurface implements _OfAnEngine {
  GpuSurface._(
    this._engine,
    Pointer<rust.Surface> surface,
    this.width,
    this.height,
    this.bgra, {
    required this.asTheDriverChooses,
  }) : _given = _Held(surface, 'a surface');

  @override
  final GpuEngine _engine;

  /// WHAT THE TARGET STILL HOLDS OF THE FRAME DRAWN ON IT LAST, as who drew
  /// it says once it has — read back by who draws on it next, to draw
  /// again only what differs (the app's `EngineStackScreen.show`). Null
  /// where nothing is known of it: never drawn on; drawn on since, every
  /// draw forgetting it as it reaches the texture
  /// ([GpuEngine._toDrawOn]); or a frame drawn on it was given up (the
  /// app's `ScreenTexture.present`) — what the GPU did of a frame it did
  /// not finish is not known, so the next is drawn whole.
  ///
  /// 📍On the target, not kept beside it: a draw that knows nothing of it
  /// — another kernel's, on a texture two share — cannot leave it
  /// standing.
  ///
  /// ↩️NOT KEPT OF A WINDOW WHOSE IMAGES THE KERNELS STORED STRAIGHT INTO
  /// (Android's, on the way builds 1095 to 1097 showed one by): its next
  /// was another of its swapchain's each frame, holding a frame older
  /// than the last by how many it keeps. Every target is one texture of
  /// the engine's own now: a surface (rust/src/platform/android.rs).
  Object? kept;

  /// What the draws since the last [settle] wrote of the target — the box
  /// round all of them, [left, top, right, bottom) —, null where none has.
  (int, int, int, int)? _changed;

  /// [_changed], read by a test.
  (int, int, int, int)? get debugChanged => _changed;

  void _wrote((int, int, int, int)? rect) {
    final (left, top, right, bottom) = rect ?? (0, 0, width, height);
    _changed = switch (_changed) {
      null => (left, top, right, bottom),
      (final l, final t, final r, final b) => (
        min(l, left),
        min(t, top),
        max(r, right),
        max(b, bottom),
      ),
    };
  }

  /// Hands Flutter what the draws since the last settle wrote, where what
  /// it shows of the target is not the texture they write: copied onto
  /// it, submitted, and waited for by none of this — the next
  /// [GpuEngine.done] ends once the copy is done too
  /// (rust/src/platform/mod.rs, `gpu_engine_surface_settle`). Asked once a
  /// frame is drawn, before its done (the app's `ScreenTexture.present`),
  /// on every platform; where the two are one texture — every device but
  /// an Android one whose AHardwareBuffer images take no stores — it
  /// copies nothing.
  ///
  /// 🗣️유저 2026-11-23 (card the-galaxy-tab-canvas-went-slow-on-build-1095-Q9):
  /// 「그 기기만 바뀐 곳을 한 번 옮겨 보여 준다」 — what changed, once.
  void settle() {
    final changed = _changed;
    _changed = null;
    if (changed == null) {
      return;
    }
    using(
      (arena) => rust.surfaceSettle(
        _engine._engine,
        _surface,
        _edges(arena, changed),
      ),
    );
  }

  /// How many times the system's compositor reads it still, seen beneath the
  /// app's window ([GpuUnder.show]): none where that is a copy of it, and
  /// none of what Flutter reads ([SharedTexture.unread]).
  int get unreadBeneath =>
      debugUnreadBeneath?.call(this) ?? rust.surfaceUnread(_surface);

  /// Stands in for the compositor's word in a test: only a tablet's tells.
  @visibleForTesting
  static int Function(GpuSurface surface)? debugUnreadBeneath;

  /// Fills the target with the pattern for [seed] and waits for the GPU;
  /// returns the submit-to-done time.
  Duration fill(int seed) => _ran(
    rust.fillRun(
      _engine._fillKernel,
      _engine._engine,
      _engine._toDrawOn(this, null),
      seed,
    ),
  );

  Pointer<rust.Surface> get _surface => _given.ofIt;
  final _Held<rust.Surface> _given;
  final int width;
  final int height;
  final bool bgra;

  /// The layout it was asked for ([GpuEngine.surface]).
  final bool asTheDriverChooses;

  /// How its buffer was laid out, read back off it: on Android its
  /// AHardwareBuffer's usage — what the driver kept of what was asked —,
  /// empty elsewhere (rust/src/platform/android.rs, `laid_said`).
  String get laidSaid => _copiedOut(
    64,
    (buffer, capacity) => rust.surfaceLaidSaid(_surface, buffer, capacity),
  );

  Pointer<Void> get _handle => rust.surfaceHandle(_surface);

  /// The texture the kernel writes.
  Pointer<rust.Texture> get _texture => rust.surfaceTexture(_surface);

  /// The CRC-32 of the surface's bytes, read back from the GPU — the
  /// fingerprint the ledger `test/fixtures/fingerprints.json` pins.
  int fingerprint() => using((arena) {
    final hash = arena<Uint32>();
    if (!rust.surfaceFingerprint(_engine._engine, _surface, hash)) {
      throw GpuRefused(_lastError());
    }
    return hash.value;
  });

  /// The surface's pixels read back from the GPU: straight from its
  /// texture, premultiplied, RGBA whichever way it is laid, row after row
  /// with nothing between.
  ///
  /// The engine writes them where the list keeps them ([_readWhole]).
  Uint8List read() {
    final count = width * height * 4;
    final pixels =
        _readWhole(
          count,
          (bytes) => rust.surfaceRead(_engine._engine, _surface, bytes, count),
        ) ??
        (throw GpuReadFailed(_lastError()));
    if (bgra) {
      for (var at = 0; at < count; at += 4) {
        final blue = pixels[at];
        pixels[at] = pixels[at + 2];
        pixels[at + 2] = blue;
      }
    }
    return pixels;
  }

  /// What a D3D11 device of Flutter's adapter sees when it opens the
  /// handle, as ANGLE will; null when it cannot open it, and off Windows,
  /// where Flutter draws with no ANGLE.
  ({int format, int bindFlags, int miscFlags})? inspect() => using((arena) {
    if (!Platform.isWindows) {
      return null;
    }
    final format = arena<Uint32>();
    final bindFlags = arena<Uint32>();
    final miscFlags = arena<Uint32>();
    if (!shim.inspectShared(_handle, format, bindFlags, miscFlags)) {
      return null;
    }
    return (
      format: format.value,
      bindFlags: bindFlags.value,
      miscFlags: miscFlags.value,
    );
  });

  /// Frees the surface; Flutter must no longer show it. It goes as the
  /// engine's thread comes to it, behind what was asked of the engine
  /// before, this isolate waiting for none of it.
  void free() => rust.surfaceFree(_given.letGo());
}

/// The side of the tiles a [GpuPool] stores, in texels: a tile is that
/// square of straight RGBA8, [gpuTileBytes] long.
final int gpuTileSide = rust.tileSide();

/// The bytes of a tile a [GpuPool] stores.
final int gpuTileBytes = gpuTileSide * gpuTileSide * 4;

/// Where a [GpuPool] keeps a tile: a slot of one of its pages.
typedef GpuTile = ({int page, int slot});

/// What an engine's compiler made since it opened ([GpuEngine.compiles]):
/// pipelines [made] and the microseconds they took in all, the longest of
/// them, compiles [underWay] now, composite passes run on the pass that
/// takes any plan while their own was still to come ([stoodIn]), and the
/// pipelines the folder it keeps them in answered ([found]) — null where
/// the OS keeps them and says nothing (Apple).
typedef GpuCompiles = ({
  int made,
  int micros,
  int longestMicros,
  int underWay,
  int stoodIn,
  int? found,
});

/// How a wait for the GPU went where it finished ([GpuEngine.done]): the
/// microseconds it stood in turn on the engine's thread behind the bodies
/// handed there before it ([queuedMicros]), and those its poll stood in
/// the driver till the GPU had finished all that was submitted before it —
/// of any caller's ([polledMicros]).
typedef GpuWaited = ({int queuedMicros, int polledMicros});

/// Whose time a place of the engine's is (rust/src/took.rs, `Whose`).
enum GpuPlaceWhose {
  /// The engine's thread's, in the bodies handed over there.
  cpu,

  /// A caller's, asking a call of the engine's thread and waiting for its
  /// answer: from handing it over to the answer, the call's turn behind
  /// the bodies before it and its body both.
  ask,

  /// The GPU's, of the submits made there, by its own clock
  /// ([GpuEngine.clocked]).
  gpu,

  /// A piece of a body, done where it is told by: its time inside the
  /// body's own, told apart from it and summed with nothing — a brush's
  /// paper written onto its plan, ahead of a pile or by one, and a page
  /// made on the device, each by where it was asked.
  part,
}

/// What one place of the engine took since it was last asked
/// ([GpuEngine.took]): [whose] time it is, the [place] (`file:line` in
/// the engine's sources), how many [times], their [micros]econds in all
/// and the [longest] of them, and the workgroups its submits dispatched in
/// all ([groups]; none for a body or an ask).
typedef GpuPlaceTook = ({
  GpuPlaceWhose whose,
  String place,
  int times,
  int micros,
  int longest,
  int groups,
});

/// What the OS says of this process's use of an engine's adapter, in
/// bytes: of its local video memory (`used`), the budget it gives the
/// process there (`budget`), what of its video memory lies in the
/// system's RAM (`inSystem`) and all the adapter's own memory (`total`)
/// — each null where the OS says none (Android and Linux say nothing;
/// Apple, no budget, no RAM apart and no memory of its own) — and whether
/// the adapter is one that shares the system's RAM (`integrated`).
typedef GpuVideoMemory = ({
  bool integrated,
  int? used,
  int? budget,
  int? inSystem,
  int? total,
});

/// What an engine's device allocator holds of the GPU's memory, in bytes:
/// all it has taken in blocks (`reserved`) — what the driver bills the
/// process —, what of them it has handed out (`allocated`), and how many
/// blocks those are. And the views its shaders' heap holds (`held`), the
/// most it has had given out at once (`most`) — null where the device
/// makes no such heap (rust/src/device.rs `VIEWS`).
typedef GpuAllocatorBlocks = ({
  int reserved,
  int allocated,
  int blocks,
  ({int most, int held})? views,
});

/// A tile with nothing on it, as a tile set names one.
const _noTile = 0xFFFFFFFF;

/// [tiles] — a tile set's [columns] × [rows], row by row, null for one with
/// nothing on it — as the words the C ABI names a set by: `page << 16 |
/// slot` each (`TileAt::word`), [_noTile] for none. A plan's tile sets and
/// the ink scan's cel alike.
Pointer<Uint32> _tileWords(
  Arena arena,
  int columns,
  int rows,
  List<GpuTile?> tiles,
) {
  if (tiles.length != columns * rows) {
    throw ArgumentError('$columns × $rows tiles, not ${tiles.length}');
  }
  final words = arena<Uint32>(_held(tiles.length));
  for (var at = 0; at < tiles.length; at++) {
    final tile = tiles[at];
    words[at] = tile == null ? _noTile : tile.page << 16 | tile.slot;
  }
  return words;
}

/// A read back the engine refused: the tiles' bytes never came. Named so a
/// caller can tell it from what its own work threw — a save, from a file
/// that refused it (`SaveFailureCause.engineRead`).
final class GpuReadFailed extends GpuRefused {
  GpuReadFailed(super.message);
}

/// The engine's pages of tiles (rust/src/kernels/pool): each tile stored
/// lands in a fresh slot of its cel and stays there until let go.
class GpuPool implements _OfAnEngine {
  /// A pool on [engine] that makes no page past [mostBytes] — of pages of
  /// [debugTilesAPage] tiles where a test says so, which fills one with
  /// a few; as large as the engine makes them else
  /// (rust/src/kernels/pool/mod.rs, `gpu_engine_pool_new`, has why a
  /// test asks).
  factory GpuPool(GpuEngine engine, int mostBytes, {int? debugTilesAPage}) {
    final pool = rust.poolNew(
      engine._engine,
      debugTilesAPage == null ? _anyPage : debugTilesAPage * gpuTileBytes,
      mostBytes,
    );
    if (pool == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuPool._(engine, pool)
      ..keepToInsteadOfTheOs(debugBudgetTillOneIsSet);
  }

  GpuPool._(this._engine, Pointer<rust.Pool> pool)
    : _given = _Held(pool, 'a pool', asked: () => debugAsked);

  /// Test seam: the budget each pool made keeps to in place of the OS's
  /// till one is set ([keepToInsteadOfTheOs]) — the OS's where null, as in
  /// the app.
  ///
  /// 🗣️관제 2026-11-16 (pool-tests-ride-the-os-vram-budget): 「시험은 기계의
  /// 살아 있는 상태에 기대지 않는다 — OS 예산 자체를 재는 시험이 아니면 시험이
  /// 쓰는 풀은 예산을 스스로 정한다」. The crate's own tests keep to it where
  /// their pools are made (rust/src/kernels/pool/mod.rs,
  /// `BUDGET_TILL_ONE_IS_SET`); the app's tests run the engine as it ships,
  /// so theirs are set here. 🔬The main PC, 11-18 and 11-19 (card
  /// four-engine-tile-tests-redden-only-on-a-busy-machine): a ledger's test
  /// found one page where it made two, and another no slot at all, red
  /// only beside other suites — each red of them again, word for word, in
  /// a pool kept to a budget of none.
  @visibleForTesting
  static int? debugBudgetTillOneIsSet;

  /// Past any page: what leaves a pool's pages as large as the engine
  /// makes them.
  static const int _anyPage = 0x7fffffffffffffff;

  @override
  final GpuEngine _engine;

  /// The engine's pool, for each ask of it — here, and of a job that names
  /// it ([GpuEngine._its]) —; refused by name once it is [free]d
  /// ([_Held]). [release] answers a freed pool as it answers a slot none
  /// holds.
  ///
  /// 🗣️관제 2026-11-24 (card a-pool-release-aborts-on-an-empty-book): a tile
  /// a ledger stored, collected once a test had freed that ledger's pool,
  /// let its slot go (EngineTileLedger `_letGoWithKey`), the engine read a
  /// slot of no book and panicked past the ABI, and the process ended with
  /// it.
  Pointer<rust.Pool> get _pool => _given.ofIt;
  final _Held<rust.Pool> _given;

  /// Whether it was [free]d: what is told of it after asks it nothing.
  bool get _isFreed => _given.freed;

  /// Test seam: called as each ask reaches the engine ([_pool]) — how a
  /// test tells an ask of a freed pool refused from one that went through.
  @visibleForTesting
  static void Function()? debugAsked;

  /// A cel: the tiles stored under it go to pages of theirs first, then to
  /// any page with room (rust/src/kernels/pool/mod.rs).
  int cel() => rust.poolCel(_pool);

  /// Gives [tiles] fresh slots of [cel] and returns where each goes, in
  /// order: all of them, or the first few where the pool is full at the
  /// next. The bytes of each — [gpuTileBytes] at the pointer [bytesOf]
  /// reads of it — are copied there on the engine's thread, this isolate
  /// waiting for none of it (rust/src/kernels/pool/mod.rs,
  /// `gpu_engine_pool_store`, has why): so [tiles], what keeps their bytes
  /// where [bytesOf] says, are held here till that copy has read them, and
  /// the places of a copy that failed are handed to [onUnwritten].
  ///
  /// [read] is told once that copy has read them, written or not — at once
  /// where none was stored: the bytes are the caller's again, to free by
  /// hand (a look's thaw stored as its shell, `EngineTileLedger
  /// .shellsOfLaid`). Those of the tiles past the ones stored were never
  /// the copy's.
  List<GpuTile> store<T extends Object>(
    int cel,
    List<T> tiles,
    Pointer<Uint8> Function(T tile) bytesOf, {
    void Function()? read,
  }) {
    return using((arena) {
      final count = tiles.length;
      final at = arena<Pointer<Uint8>>(_held(count));
      for (var tile = 0; tile < count; tile++) {
        at[tile] = bytesOf(tiles[tile]);
      }
      final pages = arena<Uint16>(_held(count));
      final slots = arena<Uint16>(_held(count));
      // 🚨A REAL HOLD, in what is kept till its copy is told of: a pointer
      // [bytesOf] read keeps nothing alive, and a tile collected meanwhile
      // hands its block to the next tile made (BitmapTile.readPixels).
      // ⛔No assert: it goes from a release build, and so would the hold.
      final stored = _stores.handing(
        (pool: this, held: tiles, read: read),
        (number) => rust.poolStore(
          _pool,
          _engine._engine,
          cel,
          at,
          count,
          pages,
          slots,
          _stores.told,
          number,
        ),
      );
      // None handed over is told of by nothing ([_Told.handing]).
      if (stored <= 0) {
        read?.call();
      }
      return [
        for (var tile = 0; tile < stored; tile++)
          (page: pages[tile], slot: slots[tile]),
      ];
    });
  }

  /// Handed the places whose copy the engine's thread could not write
  /// ([store]): theirs to let go, whose tiles are not there.
  void Function(List<GpuTile> unwritten)? onUnwritten;

  /// What the stores on their way hold ([store]) till their copy has read
  /// them, and how the engine's thread tells this isolate one has: by its
  /// number, and whether it wrote them — and whoever waits to have the
  /// bytes back is told so.
  static final _stores =
      _Told<
        ({GpuPool pool, List<Object> held, void Function()? read})
      >((_, stored, written) {
    stored.read?.call();
    final pool = stored.pool;
    if (written || pool._isFreed) {
      return;
    }
    final unwritten = pool._unwritten();
    if (unwritten.isNotEmpty) {
      pool.onUnwritten?.call(unwritten);
    }
  });

  /// The places stores handed over held and did not write, taken.
  List<GpuTile> _unwritten() => using((arena) {
    const capacity = 256;
    final pages = arena<Uint16>(capacity);
    final slots = arena<Uint16>(capacity);
    return [
      for (
        var taken = rust.poolUnwritten(_pool, pages, slots, capacity);
        taken > 0;
        taken = rust.poolUnwritten(_pool, pages, slots, capacity)
      )
        for (var at = 0; at < taken; at++) (page: pages[at], slot: slots[at]),
    ];
  });

  /// Lets [tile] go; false where no tile is held there — none is, in a
  /// pool freed: a tile collected after its pool went lets go of nothing.
  bool release(GpuTile tile) =>
      !_isFreed && rust.poolRelease(_pool, tile.page, tile.slot);

  /// Hands the engine's thread a fold of the tiles next to fold — [most]
  /// at most, by [kernels] — and gives them their places once it is told,
  /// this isolate waiting for none of it
  /// (rust/src/kernels/pool/folded.rs): a tile folded keeps the place
  /// that names it, and reads as it was. How many it folded — none
  /// where no tile of the pool's is left to fold as it stands, and none
  /// where the fold failed: its tiles stay as they are, the next fold's
  /// to take again.
  ///
  /// [kernels] are handed in compiled, so no fold compiles where it is
  /// asked (`Pool::folds_unwaited` has why); let go meanwhile, they go
  /// behind the fold on the engine's thread.
  Future<int> fold(GpuFold kernels, int most) async {
    final told = Completer<bool>();
    final handed = _folds.handing(
      told,
      (number) => rust.poolFold(
        _pool,
        _engine._engine,
        _engine._its(kernels)._fold,
        most,
        _folds.told,
        number,
      ),
    );
    if (handed == 0) {
      return 0;
    }
    final folded = await told.future;
    // Freed meanwhile, its books went with it — what was folded too. A
    // fold that failed is settled as well: its tiles are the next's.
    if (!_isFreed) {
      rust.poolSettle(_pool, _engine._engine);
    }
    return folded ? handed : 0;
  }

  /// The folds on their way ([fold]), each told by its number once its
  /// tiles are folded — or not, which leaves them as they are: the
  /// settle gives a place to what there is.
  static final _folds = _Told<Completer<bool>>(
    (_, told, folded) => told.complete(folded),
  );

  /// Reads [tiles], each held, back into [into] — [gpuTileBytes] each, in
  /// order: waits for the GPU (rust/src/kernels/pool/mod.rs `Pool::read`).
  void read(List<GpuTile> tiles, Pointer<Uint8> into) => using((arena) {
    final words = _tileWords(arena, tiles.length, 1, tiles);
    if (!rust.poolRead(_pool, _engine._engine, words, tiles.length, into)) {
      throw GpuReadFailed(_lastError());
    }
  });

  /// [tiles], each held, on their way back: their bytes as their slots
  /// hold them now — [gpuTileBytes] each, in order —, gathered and mapped
  /// on a thread of the engine's, with no wait here — nor for that
  /// thread's turn —, and a readout that hands them over a tile a row
  /// ([GpuReadout.rows]) once they are: a slot let go and written over
  /// meanwhile is read as it was (rust/src/kernels/pool/mod.rs
  /// `Pool::read_out_then`). ⚠️It ends the same where the wait was
  /// refused — [GpuReadout.rows] then throws by why, as after
  /// [GpuReadout.mapping]. Thrown at once where a tile is not held.
  ///
  /// 🚨THE ENGINE'S TURN IS NOT WAITED FOR (the-ui-isolate-still-waits-
  /// for-the-gpu-in-places ①, 관제 2026-12-18): the gather went in a body
  /// lent for it, and this isolate stood behind whatever held the engine's
  /// thread — on the Galaxy Tab a 16 s composite, and the app not
  /// answering (검증/메인PC 12-18 17:12).
  Future<GpuReadout> readingOut(List<GpuTile> tiles) => using((arena) {
    final words = _tileWords(arena, tiles.length, 1, tiles);
    final mapped = Completer<void>();
    GpuReadout.debugBeforeMapping?.call();
    var readout = nullptr.cast<rust.Readout>();
    GpuReadout._maps.handing(mapped, (wait) {
      readout = rust.poolReadoutThen(
        _pool,
        _engine._engine,
        words,
        tiles.length,
        GpuReadout._maps.told,
        wait,
      );
      return readout == nullptr ? 0 : 1;
    });
    if (readout == nullptr) {
      throw GpuReadFailed(_lastError());
    }
    final made = GpuReadout._(_engine, readout);
    return mapped.future.then((_) => made);
  });

  /// Makes no page more past [mostBytes]: the pages made stay — till
  /// [giveBackPast] — and the next is made only within it, but the page
  /// a fold's tiles need ([fold]): a pool at its line folds on, and
  /// comes under it (rust/src/kernels/pool/folded.rs,
  /// `Pool::folded_page_to_come`).
  void makeNoPagePast(int mostBytes) => rust.poolMostBytes(_pool, mostBytes);

  /// Keeps to [bytes] in place of the budget the OS gives this process;
  /// the OS's again where null.
  void keepToInsteadOfTheOs(int? bytes) {
    _budgetInstead = bytes;
    rust.poolBudgetInstead(_pool, bytes ?? -1);
  }

  /// What this pool keeps to in place of the OS's budget
  /// ([keepToInsteadOfTheOs]): null where the OS's.
  int? get budgetInstead => _budgetInstead;
  int? _budgetInstead;

  /// Gives back the pages none of whose tiles is held, the last first, till
  /// the pages made hold [mostBytes]; a cel that needs a page again has it
  /// made again (rust/src/kernels/pool/mod.rs).
  void giveBackPast(int mostBytes) =>
      rust.poolGiveBack(_pool, _engine._engine, mostBytes);

  /// Has the engine make this pool's next page ahead of the store that
  /// needs it, where less than half a page is free — its first, where it
  /// has none —, waiting for none of it: what a store asks, asked before
  /// one (rust/src/kernels/pool/mod.rs, `gpu_engine_pool_page_ahead`).
  void pageAhead() => rust.poolPageAhead(_pool, _engine._engine);

  /// The bytes of the pages made, each counted whole — one given back by
  /// the tile's stand-in left in its place.
  int get bytes => rust.poolBytes(_pool);

  /// The bytes of the page made ahead of the store that needs it — none
  /// till it is made. Not among [bytes], which a store's budget counts
  /// (rust/src/kernels/pool/mod.rs).
  int get aheadBytes => rust.poolAheadBytes(_pool);

  /// The bytes of the pages of folded tiles among [bytes]
  /// (rust/src/kernels/pool/mod.rs).
  int get foldedBytes => rust.poolFoldedBytes(_pool);

  /// Frees the pool's pages; before its engine is closed. Asked again, it
  /// is refused as any ask of a freed pool is ([_pool]).
  void free() => rust.poolFree(_given.letGo());
}

/// What the engine handed an object, held by it till it frees it: every
/// ask of it comes through [ofIt], which refuses one freed by name — the
/// pointer goes with the free ([letGo]).
///
/// 🚨★A FREED HANDLE ASKS THE ENGINE NOTHING (관제 2026-11-24): what is
/// asked after a free reads freed memory, and need not crash where it does
/// — 🔬a screen's bytes asked after it was freed (the crate's
/// `screens_composed_of_the_same_hold_one_tile_weighed_once`) read on on
/// Windows and faulted on Linux (card release-2026-11-24), as a pool's let-go
/// had ended a process (card a-pool-release-aborts-on-an-empty-book). The
/// pool's law till then, the screen's with it ([GpuPool], [GpuScreen]).
final class _Held<T extends NativeType> {
  _Held(
    Pointer<T> pointer,
    this._what, {
    void Function()? Function()? asked,
    String freedSays = '',
  }) : _live = pointer,
       _asked = asked,
       _freedSays = freedSays;

  /// What it is, as a refusal names it.
  final String _what;

  /// What a refusal of it freed says besides — an engine's, that its
  /// device is gone ([GpuRefused.ofAGoneDevice]).
  final String _freedSays;

  /// The holder's test seam, told of each ask that reaches the engine — how
  /// a test tells an ask refused from one that went through.
  final void Function()? Function()? _asked;

  /// The pointer while it is not freed; null once it is ([letGo]).
  Pointer<T>? _live;

  /// Whether it was freed ([letGo]).
  bool get freed => _live == null;

  /// The pointer, for an ask of it; refused by name once it is freed.
  Pointer<T> get ofIt {
    final live = _live;
    if (live == null) {
      throw GpuRefused('$_what $_askedAfterItWasFreed$_freedSays');
    }
    _asked?.call()?.call();
    return live;
  }

  /// The pointer for the free that lets it go, refused as any ask is once
  /// it is freed: asked from here on, it names nothing.
  Pointer<T> letGo() {
    final live = ofIt;
    _live = null;
    return live;
  }
}

/// A bitmap dabs read — a tip's or the paper's — kept for the piles that read
/// it, and let go with this object.
final class GpuDabTexture implements Finalizable {
  /// A mask's [alphas], [across] × [down] row after row — a tip's as many
  /// each way —, each read on 0..=1 as its byte over 255
  /// (rust/src/kernels/dab/mod.rs `Texture::of_alphas`).
  factory GpuDabTexture(Uint8List alphas, int across, int down) => _kept(
    using((arena) => rust.dabTextureNew(_bytes(arena, alphas), across, down)),
  );

  /// A tip's [alphas], [side] × [side] row after row, as the summed table
  /// a dab with a box reads ([GpuDab.across]; rust/src/kernels/dab/mod.rs
  /// `Texture::summed`).
  factory GpuDabTexture.summed(Uint8List alphas, int side) => _kept(
    using((arena) => rust.dabSummedTipNew(_bytes(arena, alphas), side)),
  );

  static GpuDabTexture _kept(Pointer<rust.DabTexture> made) {
    if (made == nullptr) {
      throw GpuRefused(_lastError());
    }
    final texture = GpuDabTexture._(made);
    _freed.attach(texture, made.cast());
    return texture;
  }

  GpuDabTexture._(this._texture);

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.DabTexture>)>>(
      rust.dabTextureFree,
    ).cast(),
  );

  final Pointer<rust.DabTexture> _texture;
}

/// A round tip's two tables and how they are read
/// (rust/src/kernels/dab/mod.rs `RoundProfile`) — each made the engine's
/// once, as [GpuDab.evening] is — and a flat one's ramp, `wide` pixels in
/// from `rim`, 0 for none.
typedef GpuRoundTip = ({
  Float64List coverage,
  Float64List pile,
  double scale,
  double reach,
  double inner,
  double rim,
  double wide,
  int rowLength,
});

/// A dab as a stroke piles it (rust/src/kernels/dab/mod.rs `Dab`). Its tip
/// is [round] where that is not null, the bitmap [tip] over [-[radius],
/// [radius]] where that is not — averaged over a box [across] × [down]
/// texels where those are not 0, the tip then a summed table
/// ([GpuDabTexture.summed]) —, else square.
final class GpuDab {
  GpuDab({
    required this.centreX,
    required this.centreY,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.colour,
    required this.opacity,
    required this.flow,
    required this.contrast,
    this.threshold = false,
    this.edgeHeld = false,
    this.erase = false,
    this.second = false,
    this.keepsDarkest = false,
    this.opens = false,
    this.round,
    this.tip,
    this.radius = 0,
    this.cos = 1,
    this.sin = 0,
    this.roundness = 1,
    this.across = 0,
    this.down = 0,
    this.evening,
    this.density,
    this.mixStep,
    this.sweep,
  });

  final double centreX;
  final double centreY;

  /// The pixels it may touch, [left, top, right, bottom).
  final int left;
  final int top;
  final int right;
  final int bottom;

  /// Red, green, blue and alpha, from the low byte.
  final int colour;

  /// The level the dab settles at (dab.wgsl, `dab_source`'s settle).
  ///
  /// 🚨★★★A DAB'S OPACITY IS THE LEVEL IT SETTLES AT (F-205, 유저
  /// 2026-09-28: 「최대 100%로 해두더라도 필압 약하게하면 해당 선들 겹쳐도
  /// 필압에맞춰서 10%만큼만 진해진다」). A dab raises what is under it
  /// TOWARDS its opacity, at its flow, and never past it: the ink its
  /// coverage and flow would lay over nothing, scaled by how much of the way
  /// to the ceiling is left — (o - d) / (1 - d). Over nothing that is
  /// exactly the old alpha, so a first dab lands what it always did; where
  /// dabs pile up they settle at o, not at opaque. ↩️Opacity multiplied the
  /// dab's alpha like flow did, and a light press piled up to the full
  /// slider wherever a stroke crossed itself.
  ///
  /// ⚠️What is under the dab is its STROKE's own pages: a stroke piles up on
  /// nothing and composites once — so d is how far the stroke itself has
  /// got, never the paint below. An opacity of 1 settles at opaque, which is
  /// plain source-over. An ERASE dab keeps the multiplier: it piles up
  /// coverage and erases once, and nothing else raises an alpha.
  ///
  /// 🚨★★★AN EDGE SETTLES LOWER (board a-one-pixel-dab-drops-out-by-where-
  /// it-lies Q4, 유저 2026-10-25 「AA 가장자리는 쌓이지 않는다」): where the
  /// tip's coverage is part edge, the share of it that does not pile
  /// (dab.wgsl `dab_source`) scales the level it settles at, and what it
  /// lays toward it is the share that piles.
  ///
  /// ↩️The law's Dart arithmetic (`settledDabAlpha`) went 2026-12-17 with
  /// the last that laid by it, the brush swatch, which the engine lays now.
  final double opacity;
  final double flow;

  /// A contrast about half; 1 leaves the coverage as it is. Not read where
  /// [threshold] cuts it at half.
  final double contrast;
  final bool threshold;
  final bool edgeHeld;
  final bool erase;

  /// Whether it piles on the stroke's second plane.
  final bool second;

  /// Whether it raises the stroke to its own height and no further, none of
  /// its kind piling on another (dab.wgsl `dab_stamped`).
  final bool keepsDarkest;

  /// Whether it is a mixing stroke's first, which lays bare canvas whole
  /// (dab.wgsl `dab_moved`).
  final bool opens;
  final GpuRoundTip? round;
  final GpuDabTexture? tip;
  final double radius;
  final double cos;
  final double sin;

  /// The tip's minor axis over its major.
  final double roundness;

  /// A bitmap tip's box: its width along the tip's rows and down its
  /// columns, in texels — 0 for none.
  final double across;
  final double down;

  /// The table it lays its share through, 1026 entries, or none — made the
  /// engine's the first time a pile is handed it, and found there by every
  /// pile after ([_tableOf]): ⚠️its entries are read then, and not again.
  final Float64List? evening;

  /// How much of the paper it takes, where it meets the paper.
  final double? density;

  /// The mixing step whose colour it lays in place of [colour]
  /// ([GpuMixStep] — the stroke's chain, from 0), or none.
  final int? mixStep;

  /// The stretch of the stroke it sweeps, or none: it stands where it is.
  final GpuDabSweep? sweep;
}

/// The stretch of the stroke a dab sweeps (rust `Sweep`; dab.wgsl's
/// `dab_source` has the law): where it starts from the dab's centre, the
/// size it starts at as a share of the dab's, and how many stamps are laid
/// along it, the last at the centre — [GpuDab.evening] one's share.
typedef GpuDabSweep = ({
  double backX,
  double backY,
  double startSize,
  int stamps,
});

/// A mixing brush's step as the stroke runs it
/// (rust/src/kernels/dab/mix.rs `Step`): where its dab reads the ground
/// — [centreX], [centreY], [radius] — and what the brush's curves and
/// dice made of its paint (`BrushGroundColorMixer`).
final class GpuMixStep {
  const GpuMixStep({
    required this.centreX,
    required this.centreY,
    required this.radius,
    required this.colour,
    required this.paint,
    required this.pull,
    required this.density,
  });

  final double centreX;
  final double centreY;
  final double radius;

  /// The drawing colour: red, green, blue and alpha, from the low byte.
  final int colour;

  /// The share of the drawing colour in what it lays — the rest is what the
  /// brush carries —, how far that moves toward the canvas under it, and
  /// how thick it lays whatever it holds.
  final double paint;
  final double pull;
  final double density;
}

/// A pile's mixing ([GpuStroke.pile]): the steps met since the last —
/// [first] the first's place in the stroke's chain —, and the cel the
/// stroke's picture is made of, by [blurs] and [composite]: [under] telling
/// the cel's tile at each tile asked, in the order asked, null where the cel
/// has none — on [pool].
typedef GpuMixing = ({
  GpuBlurs blurs,
  GpuComposite composite,
  GpuPool pool,
  List<GpuMixStep> steps,
  int kept,
  int first,
  List<GpuTile?> Function(List<({int column, int row})> ground) under,
});

/// What a landed tile is beside the one under it
/// (rust/src/kernels/write/mod.rs `Change`).
enum GpuChange { same, inked, cleared }

/// A tile a landing was asked for: its [column] and [row] and the cel's tile
/// there, if it has one.
typedef GpuTileAsk = ({int column, int row, GpuTile? under});

/// What a landing made of a tile asked: what it is, where it landed, and
/// the box its ink fills — as a landing that compares is told them
/// (rust/src/kernels/dab/landing.rs, `Landed`). One that does not compare
/// is told neither: each tile [GpuChange.inked], and no box — but for a
/// cel pass's ([GpuCelPassed.land]), which is told each tile's box.
typedef GpuLanded = ({GpuChange change, GpuTile? tile, GpuInkBox? box});

/// [asks] as a landing's call takes them, and what it wrote read back.
List<GpuLanded> _landed(
  List<GpuTileAsk> asks,
  int Function(
    Arena arena,
    Pointer<Int32> asks,
    Pointer<Uint32> under,
    Pointer<Uint32> places,
    Pointer<Uint8> changes,
    Pointer<Int32> inks,
  )
  call,
) => using((arena) {
  final count = asks.length;
  final (:coordinates, :under) = _asked(arena, asks);
  final places = arena<Uint32>(_held(count));
  final changes = arena<Uint8>(_held(count));
  final inks = arena<Int32>(_held(count * 4));
  final landed = call(arena, coordinates, under, places, changes, inks);
  if (landed < 0) {
    throw GpuRefused(_lastError());
  }
  return [
    for (var at = 0; at < landed; at++)
      (
        change: GpuChange.values[changes[at]],
        tile: places[at] == _noTile
            ? null
            : (page: places[at] >> 16, slot: places[at] & 0xFFFF),
        box: _inkBoxAt(inks.asTypedList(landed * 4), at * 4),
      ),
  ];
});

/// [asks] as a landing's call takes them, in [arena]'s: each one's
/// column and row, and the word of the cel's tile under it.
({Pointer<Int32> coordinates, Pointer<Uint32> under}) _asked(
  Arena arena,
  List<GpuTileAsk> asks,
) {
  final count = asks.length;
  final coordinates = arena<Int32>(_held(2 * count));
  final under = arena<Uint32>(_held(count));
  for (var at = 0; at < count; at++) {
    final (:column, :row, under: tile) = asks[at];
    coordinates[2 * at] = column;
    coordinates[2 * at + 1] = row;
    under[at] = tile == null ? _noTile : tile.page << 16 | tile.slot;
  }
  return (coordinates: coordinates, under: under);
}

/// A LANDING FINISHED AND YET TO LAND ([GpuStampLanding.finished],
/// [GpuStampLanding.finishedMask]): what each tile asked is beside the
/// one under it, and the tiles made, kept on the GPU till it is freed —
/// its maker's to land ([landOnItsWay]) and to free.
///
/// 🗣️opening-a-transform-box-holds-the-ui-over-half-a-second (브러시/렌더링
/// 2026-11-20): TWO STEPS, the slots taken at the second. A landing
/// compared gives a slot to the inked alone, and which are inked is the
/// GPU's word, told later; the pool's books are this isolate's, so they
/// are written here once it is told. ⛔Not every tile asked given a slot
/// ahead and the others let go once told: a box of tiles mostly the
/// same would take a page of the pool's for a moment, and a full pool
/// would let go of tiles to make room for slots nothing keeps.
final class GpuFinished {
  GpuFinished._(
    this._engine,
    Pointer<rust.Finished> finished,
    this.changes,
    this.inks,
  ) : _given = _Held(finished, 'a finish') {
    debugKept += 1;
  }

  /// How many are kept on the GPU, finished and not freed: a test's
  /// count of what a landing leaves behind it.
  static int debugKept = 0;

  final GpuEngine _engine;
  Pointer<rust.Finished> get _finished => _given.ofIt;
  final _Held<rust.Finished> _given;

  /// What each tile asked is, in the order they were asked.
  final List<GpuChange> changes;

  /// The box each tile's ink fills, in the order they were asked — null
  /// where it holds none.
  ///
  /// 🗣️유저 2026-11-24 (card the-ui-isolate-still-waits-for-the-gpu-in-
  /// places-Q1 「A 를 커널 안에서 — 비교 커널이 상자도 같이 쓴다」): told
  /// with [changes], by the one test that tells them, so the box a stroke's
  /// tiles frame asks no scan of its own.
  final List<GpuInkBox?> inks;

  /// How many of its tiles take a slot: the inked.
  int get inked => changes.where((one) => one == GpuChange.inked).length;

  /// Gives each inked tile from the [first] inked on a fresh slot of
  /// [cel] of [pool], and hands their putting there to the engine's
  /// thread, this isolate waiting for none of it: the places, in the
  /// inked's order — all, or the first few where [pool] is full at the
  /// next. [unput] is called where they were not put.
  List<GpuTile> landOnItsWay(
    GpuPool pool,
    int cel, {
    int first = 0,
    required void Function() unput,
  }) => using((arena) {
    final places = arena<Uint32>(_held(inked - first));
    final landed = _putsOnTheirWay.handing(
      unput,
      (number) => rust.finishedLandUnwaited(
        _finished,
        _engine._engine,
        _engine._its(pool)._pool,
        cel,
        first,
        places,
        _putsOnTheirWay.told,
        number,
      ),
    );
    return [
      for (var at = 0; at < landed; at++)
        (page: places[at] >> 16, slot: places[at] & 0xFFFF),
    ];
  });

  void free() {
    debugKept -= 1;
    rust.finishedFree(_given.letGo());
  }

  /// The finishes on their way, each told by its number once the GPU has
  /// said what its tiles are — or that it failed —, what it finished
  /// written to [out] first.
  static final _told =
      _Told<
        ({
          Completer<GpuFinished> told,
          GpuEngine engine,
          Pointer<Pointer<rust.Finished>> out,
        })
      >((_, finish, finished) {
        final made = finish.out.value;
        malloc.free(finish.out);
        if (!finished) {
          finish.told.completeError(
            _toldRefused(finish.engine, 'a landing was not finished'),
          );
          return;
        }
        finish.told.complete(
          GpuFinished._(finish.engine, made, _changesOf(made), _inksOf(made)),
        );
      });

  static List<GpuChange> _changesOf(Pointer<rust.Finished> finished) =>
      using((arena) {
        final count = rust.finishedChanges(finished, nullptr);
        final changes = arena<Uint8>(_held(count));
        rust.finishedChanges(finished, changes);
        return [
          for (var at = 0; at < count; at++) GpuChange.values[changes[at]],
        ];
      });

  static List<GpuInkBox?> _inksOf(Pointer<rust.Finished> finished) =>
      using((arena) {
        final count = rust.finishedChanges(finished, nullptr);
        final words = arena<Int32>(_held(count * 4));
        rust.finishedInks(finished, words);
        final read = words.asTypedList(count * 4);
        return [for (var at = 0; at < count; at++) _inkBoxAt(read, at * 4)];
      });

  /// What [handOver] hands the engine's thread — given where to write
  /// what it finished, by what it is told and under what number; false
  /// where it handed nothing over —, finished: told on this isolate,
  /// which waits for none of it.
  static Future<GpuFinished> _of(
    GpuEngine engine,
    bool Function(
      Pointer<Pointer<rust.Finished>> out,
      Pointer<NativeFunction<Void Function(Uint64, Bool)>> told,
      int number,
    )
    handOver,
  ) {
    final told = Completer<GpuFinished>();
    final out = malloc<Pointer<rust.Finished>>()..value = nullptr;
    final handed = _told.handing(
      (told: told, engine: engine, out: out),
      (number) => handOver(out, _told.told, number) ? 1 : 0,
    );
    if (handed == 0) {
      malloc.free(out);
      throw GpuRefused(_lastError());
    }
    return told.future;
  }
}

/// The blur brush's kernels (rust/src/kernels/dab/blur.rs): one set for
/// every stroke — what a stroke cannot go without; the kernels a dab goes
/// by strips with are the engine's, compiled apart ([compilingStrips]).
final class GpuBlurs implements _OfAnEngine {
  /// Compiled on [engine], the caller waiting.
  factory GpuBlurs(GpuEngine engine) =>
      GpuBlurs._(engine, _made(rust.blursNew(engine._engine)));

  GpuBlurs._(this._engine, Pointer<rust.Blurs> blurs)
    : _given = _Held(blurs, 'the blurs');

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuBlurs> opening(GpuEngine engine) async => GpuBlurs._(
    engine,
    (await _compiledOff<rust.Blurs>(engine, _Bundle.blurs)).orRefused,
  );

  /// The kernels a dab goes by strips with compiled on [engine] off this
  /// isolate, the engine's to keep: a stroke goes a pass a dispatch — the
  /// same pixels, slower — till they are, and by strips from its next dabs
  /// (rust/src/kernels/dab/blur.rs, `Dispatches`).
  static Future<void> compilingStrips(GpuEngine engine) async =>
      (await _compiledOff<Void>(engine, _Bundle.blurStrips)).orRefused;

  static Pointer<rust.Blurs> _made(Pointer<rust.Blurs> blurs) {
    if (blurs == nullptr) {
      throw GpuRefused(_lastError());
    }
    return blurs;
  }

  @override
  final GpuEngine _engine;
  Pointer<rust.Blurs> get _blurs => _given.ofIt;
  final _Held<rust.Blurs> _given;

  /// Test seam: whether its next stroke goes by strips — the engine has
  /// their kernels ([compilingStrips]).
  bool get debugGoesByStrips => rust.blursByStrips(_blurs);

  /// The bytes it keeps between its strokes.
  int get bytes => rust.blursBytes(_blurs);

  /// [textures] on the engine ahead of the rubs that read them, as
  /// [GpuStroke.placeAhead] places them on a stroke's.
  void placeAhead(List<GpuDabTexture> textures) => using(
    (arena) => rust.blursPlace(
      _blurs,
      _engine._engine,
      _dabTextures(arena, textures),
      textures.length,
    ),
  );

  /// Test seam: whether [paper] is on the engine for the rubs, asked
  /// behind what was handed to the engine before ([placeAhead]).
  @visibleForTesting
  bool debugHolds(GpuDabTexture paper) =>
      rust.blursHolds(_blurs, _engine._engine, paper._texture);

  /// Lets go of what it keeps between its strokes.
  void letGo() => rust.blursLetGo(_blurs);

  /// Frees the kernels; before their engine is closed.
  void free() => rust.blursFree(_given.letGo());
}

/// [entries] as the engine's table (rust/src/kernels/dab/mod.rs `Table`):
/// made the first time a pile is handed it, kept beside it for every pile
/// after — which finds it on the GPU, written by the first — and let go of
/// with it. A table is one the app builds once and keeps: a share's
/// evening (`eveningTableFor`), a round tip's (`RoundTipProfile`).
///
/// ↩️Till 2026-12-17 each pile copied each table it read, entry by entry,
/// and the engine copied it again and wrote it to the GPU again (card
/// a-pile-sends-a-table-for-every-pace-again).
Pointer<rust.DabTable> _tableOf(Float64List entries) =>
    _pointerOf(_engineTables[entries] ??= GpuDabTable._of(entries));

Pointer<rust.DabTable> _pointerOf(GpuDabTable table) => table._table;

/// Each table a pile was handed, as the engine's.
final Expando<GpuDabTable> _engineTables = Expando('the engine\'s table');

/// Test seam: how many tables the engine was handed ([_tableOf]).
@visibleForTesting
int get debugEngineTablesMade => GpuDabTable._tablesHanded;

/// A dab's table as the engine holds it ([rust.dabTableNew]): made with no
/// engine, as a [GpuDabTexture] is, and freed with what keeps it
/// ([_tableOf]).
final class GpuDabTable implements Finalizable {
  factory GpuDabTable._of(Float64List entries) {
    final made = using(
      (arena) => rust.dabTableNew(_doubles(arena, entries), entries.length),
    );
    if (made == nullptr) {
      throw GpuRefused(_lastError());
    }
    final table = GpuDabTable._(made);
    _freed.attach(table, made.cast());
    _tablesHanded += 1;
    return table;
  }

  GpuDabTable._(this._table);

  static int _tablesHanded = 0;

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.DabTable>)>>(
      rust.dabTableFree,
    ).cast(),
  );

  final Pointer<rust.DabTable> _table;
}

/// A blur brush's dab and the box radius it blurs at
/// (`BrushBlurPicture.blurRadiusOf`).
typedef GpuRub = ({GpuDab dab, int radius});

/// [dabs] as the kernel reads them, held by [arena], each table the
/// engine's ([_tableOf]).
Pointer<rust.DabSpec> _specsOf(Arena arena, List<GpuDab> dabs) {
  final specs = arena<rust.DabSpec>(_held(dabs.length));
  for (var at = 0; at < dabs.length; at++) {
    final dab = dabs[at];
    final round = dab.round;
    specs[at]
      ..centreX = dab.centreX
      ..centreY = dab.centreY
      ..opacity = dab.opacity
      ..flow = dab.flow
      ..contrast = dab.contrast
      ..radius = dab.radius
      ..cos = dab.cos
      ..sin = dab.sin
      ..roundness = dab.roundness
      ..scale = round?.scale ?? 0
      ..reach = round?.reach ?? 0
      ..inner = round?.inner ?? 0
      ..rim = round?.rim ?? 0
      ..wide = round?.wide ?? 0
      ..density = dab.density ?? 0
      ..across = dab.across
      ..down = dab.down
      ..backX = dab.sweep?.backX ?? 0
      ..backY = dab.sweep?.backY ?? 0
      ..startSize = dab.sweep?.startSize ?? 1
      ..texture = dab.tip?._texture ?? nullptr
      ..coverage = round == null ? nullptr : _tableOf(round.coverage)
      ..pile = round == null ? nullptr : _tableOf(round.pile)
      ..evening = dab.evening == null ? nullptr : _tableOf(dab.evening!)
      ..rowLength = round?.rowLength ?? 0
      ..flags =
          (dab.threshold ? 1 : 0) |
          (dab.edgeHeld ? 2 : 0) |
          (dab.erase ? 4 : 0) |
          (dab.second ? 8 : 0) |
          (dab.density != null ? 16 : 0) |
          (dab.keepsDarkest ? 32 : 0) |
          (dab.opens ? 64 : 0)
      ..left = dab.left
      ..top = dab.top
      ..right = dab.right
      ..bottom = dab.bottom
      ..colour = dab.colour
      ..mix = dab.mixStep ?? _noStep
      ..stamps = dab.sweep?.stamps ?? 0;
  }
  return specs;
}

/// `DabSpec::mix` of a dab that lays its own colour (abi.rs `NO_STEP`).
const _noStep = 0xFFFFFFFF;

/// [steps] as the stroke reads them, held by [arena].
Pointer<rust.StepSpec> _stepsOf(Arena arena, List<GpuMixStep> steps) {
  final specs = arena<rust.StepSpec>(_held(steps.length));
  for (var at = 0; at < steps.length; at++) {
    final step = steps[at];
    specs[at]
      ..centreX = step.centreX
      ..centreY = step.centreY
      ..radius = step.radius
      ..paint = step.paint
      ..pull = step.pull
      ..density = step.density
      ..colour = step.colour;
  }
  return specs;
}

/// A stroke's tiles on the GPU and what it makes of a cel
/// (rust/src/kernels/dab/stroke.rs).
class GpuStroke {
  /// A stroke of no tiles on [engine], its kernels compiled.
  factory GpuStroke(GpuEngine engine) =>
      GpuStroke._(engine, _compiled(engine._engine));

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuStroke> opening(GpuEngine engine) async =>
      GpuStroke._(
        engine,
        (await _compiledOff<rust.Stroke>(engine, _Bundle.stroke)).orRefused,
      );

  static Pointer<rust.Stroke> _compiled(Pointer<rust.Engine> on) {
    final stroke = rust.strokeNew(on);
    if (stroke == nullptr) {
      throw GpuRefused(_lastError());
    }
    return stroke;
  }

  GpuStroke._(this._engine, Pointer<rust.Stroke> stroke)
    : _given = _Held(stroke, 'a stroke');

  final GpuEngine _engine;
  Pointer<rust.Stroke> get _stroke => _given.ofIt;
  final _Held<rust.Stroke> _given;

  /// The engine its pages are made on.
  GpuEngine get engine => _engine;

  /// The bytes of the pages made.
  int get bytes => rust.strokeBytes(_stroke);

  /// Piles [dabs], in their order, over [paper] — at [paperScale] px a
  /// texel, met by [paperMode], each dab at its own density, or once by the
  /// whole stroke at [paperOver] of it — with a second tip shown by
  /// [secondMode] at [secondDensity] where the stroke has one. Hands the
  /// work to the engine's thread, waiting for none of it
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_stroke_pile`, has why): a
  /// pile that fails is told by what reads the stroke next — [land],
  /// [landOnItsWay], [mixed].
  ///
  /// Where [mixing] is, the stroke is a mixing brush's: its dabs move a
  /// picture made of the cel toward their colour, as thick as its alpha
  /// says ([landPicture] lands it). Its steps run first, over that picture,
  /// in their order, what the brush carries going on from the pile before —
  /// and each dab that names a step ([GpuDab.mixStep]) lays the colour that
  /// step resolved ([mixed] reads them back).
  ///
  /// The first [kept] of [dabs] stay — all, where none says —, and of
  /// [mixing]'s steps the first [GpuMixing.kept]: the rest are shown till the
  /// next pile, which takes them back whatever it lays, none too
  /// (rust/src/kernels/dab/mod.rs, `Ahead`).
  void pile(
    List<GpuDab> dabs, {
    int? kept,
    GpuDabTexture? paper,
    double paperScale = 1,
    int paperMode = 0,
    double? paperOver,
    int? secondMode,
    double secondDensity = 1,
    GpuMixing? mixing,
  }) => using((arena) {
    final specs = _specsOf(arena, dabs);
    final ground = mixing == null
        ? null
        : _groundOf(arena, mixing, specs, dabs.length);
    rust.strokePile(
      _stroke,
      _engine._engine,
      specs,
      dabs.length,
      kept ?? dabs.length,
      paper?._texture ?? nullptr,
      paperScale,
      paperMode,
      paperOver ?? -1,
      secondMode ?? -1,
      secondDensity,
      ground?.steps ?? nullptr,
      mixing?.steps.length ?? 0,
      mixing?.kept ?? 0,
      mixing?.first ?? 0,
      mixing == null ? nullptr : _engine._its(mixing.blurs)._blurs,
      mixing == null ? nullptr : _engine._its(mixing.composite)._composite,
      mixing == null ? nullptr : _engine._its(mixing.pool)._pool,
      ground?.coordinates ?? nullptr,
      ground?.under ?? nullptr,
      ground?.count ?? 0,
    );
  });

  /// [mixing]'s steps as the pile hands them over, each tile they read and
  /// the [dabs] move — reckoned here of the two alone
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_mix_ground`), no turn of the
  /// engine's waited for — and the cel's tile under each.
  ({
    Pointer<rust.StepSpec> steps,
    Pointer<Int32> coordinates,
    Pointer<Uint32> under,
    int count,
  })
  _groundOf(
    Arena arena,
    GpuMixing mixing,
    Pointer<rust.DabSpec> dabs,
    int dabCount,
  ) {
    final steps = mixing.steps;
    final specs = _stepsOf(arena, steps);
    final (:coordinates, :count) = _tilesRead(
      arena,
      (into, room) => rust.mixGround(
        dabs,
        dabCount,
        specs,
        steps.length,
        into,
        room,
      ),
    );
    final found = mixing.under([
      for (var at = 0; at < count; at++)
        (column: coordinates[2 * at], row: coordinates[2 * at + 1]),
    ]);
    final under = arena<Uint32>(_held(count));
    for (var at = 0; at < count; at++) {
      final tile = found[at];
      under[at] = tile == null ? _noTile : tile.page << 16 | tile.slot;
    }
    return (
      steps: specs,
      coordinates: coordinates,
      under: under,
      count: count,
    );
  }

  /// The colour each of the stroke's first [count] mixing steps laid,
  /// ARGB — read back: the caller waits for all the GPU was handed.
  List<int> mixed(int count) => using((arena) {
    final out = arena<Uint32>(_held(count));
    if (!rust.strokeMixed(_stroke, _engine._engine, out, count)) {
      throw GpuRefused(_lastError());
    }
    return List.of(out.asTypedList(count));
  });

  /// Rubs [rubs], in their order, into the blur brush's picture on this
  /// stroke, over [paper] as [pile]'s: the tiles their blur reads and the
  /// stroke has not read yet are made first of the cel's, which [under]
  /// tells of — asked of every tile the blur reads, reckoned here of the
  /// rubs alone, in the order asked, null where the cel has none. Hands the
  /// work to the engine's thread, waiting for none of it
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_stroke_rub`, has why): a rub
  /// that fails is told by what reads the stroke next — [landPicture],
  /// [landPictureOnItsWay]. The first [kept] of [rubs] stay, as of a
  /// [pile]'s dabs.
  void rub(
    GpuBlurs blurs,
    GpuComposite composite,
    GpuPool pool,
    List<GpuRub> rubs, {
    int? kept,
    required List<GpuTile?> Function(List<({int column, int row})> read)
    under,
    GpuDabTexture? paper,
    double paperScale = 1,
    int paperMode = 0,
  }) => using((arena) {
    final specs = _specsOf(arena, [for (final rub in rubs) rub.dab]);
    final radii = arena<Uint32>(_held(rubs.length));
    radii.asTypedList(rubs.length).setAll(0, [
      for (final rub in rubs) rub.radius,
    ]);
    final (:coordinates, :count) = _rubGround(arena, specs, radii, rubs.length);
    final found = under([
      for (var at = 0; at < count; at++)
        (column: coordinates[2 * at], row: coordinates[2 * at + 1]),
    ]);
    final words = arena<Uint32>(_held(count));
    for (var at = 0; at < count; at++) {
      final tile = found[at];
      words[at] = tile == null ? _noTile : tile.page << 16 | tile.slot;
    }
    rust.strokeRub(
      _stroke,
      _engine._engine,
      _engine._its(blurs)._blurs,
      _engine._its(composite)._composite,
      _engine._its(pool)._pool,
      coordinates,
      words,
      count,
      specs,
      radii,
      rubs.length,
      kept ?? rubs.length,
      paper?._texture ?? nullptr,
      paperScale,
      paperMode,
    );
  });

  /// Every tile the blur of the [count] rubs [specs], at [radii], reads,
  /// as columns and rows — reckoned here of the rubs alone
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_rub_ground`), no turn of the
  /// engine's waited for — and how many.
  static ({Pointer<Int32> coordinates, int count}) _rubGround(
    Arena arena,
    Pointer<rust.DabSpec> specs,
    Pointer<Uint32> radii,
    int count,
  ) => _tilesRead(
    arena,
    (into, room) => _checked(rust.rubGround(specs, radii, count, into, room)),
  );

  /// The tiles [read] writes, as columns and rows, and how many: asked
  /// again with the room it says it takes where the first has too little.
  static ({Pointer<Int32> coordinates, int count}) _tilesRead(
    Arena arena,
    int Function(Pointer<Int32> into, int room) read,
  ) {
    var room = 64;
    while (true) {
      final coordinates = arena<Int32>(2 * room);
      final count = read(coordinates, room);
      if (count <= room) {
        return (coordinates: coordinates, count: count);
      }
      room = count;
    }
  }

  /// The picture [rub] or a mixing [pile] left, finished on the tiles
  /// [asks]: each pixel of the cel moved toward it by [opacity] (65535
  /// whole), a mixing brush's in [mode], under [mask] if any, each result
  /// in a fresh slot of [cel] of [pool] — and compared as [land]'s.
  List<GpuLanded> landPicture(
    GpuBlurs blurs,
    GpuComposite composite,
    GpuPool pool,
    int cel,
    List<GpuTileAsk> asks, {
    int opacity = 65535,
    int mode = GpuBlend.normal,
    GpuMask? mask,
    bool compared = false,
  }) => _landed(
    asks,
    (_, coordinates, under, places, changes, inks) => rust.strokeLandPicture(
      _stroke,
      _engine._engine,
      _engine._its(blurs)._blurs,
      _engine._its(composite)._composite,
      _engine._its(pool)._pool,
      cel,
      coordinates,
      under,
      asks.length,
      opacity,
      mode,
      mask == null ? nullptr : _engine._its(mask)._mask,
      compared,
      places,
      changes,
      inks,
    ),
  );

  /// [landPicture] uncompared — each result [GpuChange.inked], in a fresh slot
  /// — with no wait for the engine's turn, as [landOnItsWay] lands a
  /// stroke: the slots are given here, and the picture finished in them on
  /// the engine's thread, behind its rubs (rust/src/kernels/dab/abi.rs,
  /// `gpu_engine_stroke_land_picture_unwaited`, has why). [unput] is called
  /// where its picture was not put.
  List<GpuLanded> landPictureOnItsWay(
    GpuBlurs blurs,
    GpuComposite composite,
    GpuPool pool,
    int cel,
    List<GpuTileAsk> asks, {
    int opacity = 65535,
    int mode = GpuBlend.normal,
    GpuMask? mask,
    required void Function() unput,
  }) => _landed(
    asks,
    (_, coordinates, under, places, changes, inks) => _putsOnTheirWay.handing(
      unput,
      (number) => rust.strokeLandPictureUnwaited(
        _stroke,
        _engine._engine,
        _engine._its(blurs)._blurs,
        _engine._its(composite)._composite,
        _engine._its(pool)._pool,
        cel,
        coordinates,
        under,
        asks.length,
        opacity,
        mode,
        mask == null ? nullptr : _engine._its(mask)._mask,
        places,
        changes,
        inks,
        _putsOnTheirWay.told,
        number,
      ),
    ),
  );

  /// Lays the stroke on the tiles [asks] at [opacity] (65535 whole) in
  /// [mode], under [mask] if any, each result in a fresh slot of [cel] of
  /// [pool]. Where [compared], a result compares with the tile under it
  /// first — waiting for the GPU — and takes no slot where it is that tile
  /// or has no ink left. As many of [asks], the first, as [pool] has room
  /// for.
  List<GpuLanded> land(
    GpuComposite composite,
    GpuPool pool,
    int cel,
    List<GpuTileAsk> asks, {
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
    bool compared = false,
  }) => _landed(
    asks,
    (_, coordinates, under, places, changes, inks) => rust.strokeLand(
      _stroke,
      _engine._engine,
      _engine._its(composite)._composite,
      _engine._its(pool)._pool,
      cel,
      coordinates,
      under,
      asks.length,
      opacity,
      mode,
      mask == null ? nullptr : _engine._its(mask)._mask,
      compared,
      places,
      changes,
      inks,
    ),
  );

  /// [land] uncompared — each result [GpuChange.inked], in a fresh slot —
  /// with no wait for the engine's turn: the slots are given here, and the
  /// stroke laid in them on the engine's thread, behind its pile
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_stroke_land_unwaited`, has
  /// why): a stroke on its way, whose frame waits for nothing. [unput] is
  /// called where its picture was not put.
  List<GpuLanded> landOnItsWay(
    GpuComposite composite,
    GpuPool pool,
    int cel,
    List<GpuTileAsk> asks, {
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
    required void Function() unput,
  }) => _landed(
    asks,
    (_, coordinates, under, places, changes, inks) => _putsOnTheirWay.handing(
      unput,
      (number) => rust.strokeLandUnwaited(
        _stroke,
        _engine._engine,
        _engine._its(composite)._composite,
        _engine._its(pool)._pool,
        cel,
        coordinates,
        under,
        asks.length,
        opacity,
        mode,
        mask == null ? nullptr : _engine._its(mask)._mask,
        places,
        changes,
        inks,
        _putsOnTheirWay.told,
        number,
      ),
    ),
  );

  /// What each of [tiles] — tiles this stroke's landings put on [pool],
  /// as they are now, each with its ask: the cel's tile under it — is
  /// beside that tile, in their order: asked behind every put handed over
  /// before, with no wait and no slot taken, and told once the GPU has
  /// said (rust/src/kernels/dab/abi.rs,
  /// `gpu_engine_stroke_tiles_told_unwaited`, has why). What it finished:
  /// its [GpuFinished.changes] to read and it to free, its tiles landed by
  /// none. Fails as [GpuRefused] where it was not finished — a tile that
  /// lies folded, or none asked.
  Future<GpuFinished> toldOf(
    GpuPool pool,
    List<(GpuTile, GpuTileAsk)> tiles,
  ) => GpuFinished._of(
    _engine,
    (out, told, number) => using((arena) {
      final (:coordinates, :under) = _asked(arena, [
        for (final (_, ask) in tiles) ask,
      ]);
      rust.strokeTilesToldUnwaited(
        _stroke,
        _engine._engine,
        _engine._its(pool)._pool,
        _tileWords(arena, tiles.length, 1, [
          for (final (tile, _) in tiles) tile,
        ]),
        coordinates,
        under,
        tiles.length,
        out,
        told,
        number,
      );
      return true;
    }),
  );

  /// Clears what the stroke wrote and lets its tiles go; the pages stay.
  void clear() => rust.strokeClear(_stroke, _engine._engine);

  /// [textures] — all a brush reads, in the one call — on the engine ahead of
  /// the piles that read them, so the first writes none of them: handed to
  /// the engine's thread, waiting for none of it (rust/src/kernels/dab/abi.rs, `gpu_engine_stroke_place`, has why).
  /// Of a stroke at rest alone — no pile of it on its way.
  void placeAhead(List<GpuDabTexture> textures) => using(
    (arena) => rust.strokePlace(
      _stroke,
      _engine._engine,
      _dabTextures(arena, textures),
      textures.length,
    ),
  );

  /// Test seam: whether [paper] is on the engine for the piles, asked
  /// behind what was handed to the engine before ([placeAhead]).
  @visibleForTesting
  bool debugHolds(GpuDabTexture paper) =>
      rust.strokeHolds(_stroke, _engine._engine, paper._texture);

  /// Frees the stroke; before its engine is closed.
  void free() => rust.strokeFree(_given.letGo());
}

/// A stamp's picture on the GPU, straight RGBA8: a selection moved lands
/// the same one at each step of the drag, its upload once. Goes with the
/// object.
final class GpuStampPicture implements Finalizable, _OfAnEngine {
  /// [rgba], [width] × [height] row after row.
  factory GpuStampPicture(
    GpuEngine engine,
    Uint8List rgba,
    int width,
    int height,
  ) {
    final made = using((arena) {
      final bytes = _bytes(arena, rgba);
      return rust.stampPictureNew(engine._engine, bytes, width, height);
    });
    return GpuStampPicture._kept(engine, made, width, height);
  }

  /// [made] on [engine], [width] × [height]: let go of with the object.
  factory GpuStampPicture._kept(
    GpuEngine engine,
    Pointer<rust.StampPicture> made,
    int width,
    int height,
  ) {
    if (made == nullptr) {
      throw GpuRefused(_lastError());
    }
    final picture = GpuStampPicture._(engine, made, width, height);
    _freed.attach(picture, made.cast(), externalSize: width * height * 4);
    return picture;
  }

  GpuStampPicture._(this._engine, this._picture, this.width, this.height);

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.StampPicture>)>>(
      rust.stampPictureFree,
    ).cast(),
  );

  /// The bytes of every picture alive, for the memory census.
  static int get liveBytes => rust.stampPictureBytes();

  @override
  final GpuEngine _engine;
  final Pointer<rust.StampPicture> _picture;

  final int width;
  final int height;

  /// Its pixels, row after row, once the GPU has made them: what is asked
  /// of a picture whose bytes nothing here ever held
  /// ([GpuStampLanding.carried]'s). Waits for the GPU.
  Uint8List pixels() =>
      _stampPixels(_engine._engine, _picture, _count, _readWhole);

  /// [pixels] with no wait for the GPU: read on the engine's thread, and
  /// told once they are — kept where the list keeps them, as [pixels]'
  /// ([_readWhole]). Fails as [GpuRefused] where the read does. The picture
  /// is kept till then.
  ///
  /// 🚨card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③
  /// (브러시/렌더링 2026-12-10): what 픽셀 복사 holds is read back for the
  /// next engine alone, and the copy stood for it.
  Future<Uint8List> toldPixels() {
    final told = Completer<Uint8List>();
    final into = malloc<Uint8>(_held(_count));
    _toldPixels.handing((told: told, picture: this, into: into), (number) {
      rust.stampPictureReadUnwaited(
        _engine._engine,
        _picture,
        into,
        _toldPixels.told,
        number,
      );
      return 1;
    });
    return told.future;
  }

  /// The reads on their way ([toldPixels]), each told by its number once
  /// it is written — or that it failed —, the picture kept till then.
  static final _toldPixels =
      _Told<
        ({
          Completer<Uint8List> told,
          GpuStampPicture picture,
          Pointer<Uint8> into,
        })
      >((_, asked, ok) {
        if (!ok) {
          malloc.free(asked.into);
          asked.told.completeError(
            _toldRefused(asked.picture._engine, 'a picture\'s read failed'),
          );
          return;
        }
        asked.told.complete(
          asked.into.asTypedList(
            asked.picture._count,
            finalizer: malloc.nativeFree,
          ),
        );
      });

  int get _count => width * height * 4;
}

/// The [bytes] of [picture] on [engine], once the GPU has made them, kept
/// as [kept] keeps them.
Uint8List _stampPixels(
  Pointer<rust.Engine> engine,
  Pointer<rust.StampPicture> picture,
  int bytes,
  _Kept kept,
) =>
    kept(bytes, (into) => rust.stampPictureRead(engine, picture, into)) ??
    (throw GpuReadFailed(_lastError()));

/// A [GpuStampLanding] as any isolate asks it: plain numbers, its engine's
/// address and its kernels', so a picture's whole carriage crosses to a
/// worker — handed up, carried and read there, every wait for the engine's
/// turn and for the GPU that worker's, not the asker's.
///
/// 🗣️tip-coverage-is-a-second-r1-Q1 (유저 2026-11-12: 「미리 만들어 둔다 —
/// 엔진이 열리면 기다리지 않고 받아 둔다」). ↩️Only the read crossed: the
/// asker handed the picture up and carried it itself, each a turn of the
/// engine's thread it waited for — 🔬behind the band's fill, 77 ms of
/// hands-up and 15 of carriage over the tips' thumbnails a launch makes,
/// as the first stroke went (S5_BA cut 352, main PC, 2026-11-18, board
/// a-tip-thumbnail-waits-for-the-engines-turn).
final class GpuStampCarrier {
  const GpuStampCarrier._(this._engine, this._landing);

  final int _engine;
  final int _landing;

  /// [rgba] — [width] × [height], straight — carried as
  /// [GpuStampLanding.carried] carries a picture of it over a whole output
  /// [columns] × [rows], read onto the heap — the worker that reads them
  /// hands them back as it ends ([_readWhole] has why). ⚠️Waits for the
  /// engine and the GPU.
  Uint8List carriedPixels(
    Uint8List rgba,
    int width,
    int height, {
    required List<double> inverse,
    required double radiusFloor,
    required GpuSampling sampling,
    required int columns,
    required int rows,
  }) {
    if (inverse.length != 9) {
      throw ArgumentError('an inverse of ${inverse.length}, not 9');
    }
    final engine = Pointer<rust.Engine>.fromAddress(_engine);
    final source = using(
      (arena) =>
          rust.stampPictureNew(engine, _bytes(arena, rgba), width, height),
    );
    if (source == nullptr) {
      throw GpuRefused(_lastError());
    }
    try {
      final carried = using(
        (arena) => rust.stampPictureCarried(
          Pointer.fromAddress(_landing),
          engine,
          source,
          _doubles(arena, inverse),
          radiusFloor,
          sampling.id,
          columns,
          rows,
          0,
          0,
          columns,
          rows,
        ),
      );
      if (carried == nullptr) {
        throw GpuRefused(_lastError());
      }
      try {
        return _stampPixels(
          engine,
          carried,
          columns * rows * 4,
          _readOntoTheHeap,
        );
      } finally {
        rust.stampPictureFree(carried);
      }
    } finally {
      rust.stampPictureFree(source);
    }
  }
}

/// What lands a stamp on a cel (rust/src/kernels/dab/stamp.rs).
class GpuStampLanding {
  /// Its kernels compiled on [engine].
  factory GpuStampLanding(GpuEngine engine) =>
      GpuStampLanding._(engine, _compiled(engine._engine));

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuStampLanding> opening(GpuEngine engine) async =>
      GpuStampLanding._(
        engine,
        (await _compiledOff<rust.StampLanding>(
          engine,
          _Bundle.stampLanding,
        )).orRefused,
      );

  static Pointer<rust.StampLanding> _compiled(Pointer<rust.Engine> on) {
    final landing = rust.stampLandingNew(on);
    if (landing == nullptr) {
      throw GpuRefused(_lastError());
    }
    return landing;
  }

  GpuStampLanding._(this._engine, Pointer<rust.StampLanding> landing)
    : _given = _Held(landing, 'a stamp landing');

  final GpuEngine _engine;
  Pointer<rust.StampLanding> get _landing => _given.ofIt;
  final _Held<rust.StampLanding> _given;

  /// The engine it lands and carries on.
  GpuEngine get engine => _engine;

  /// It as any isolate asks it ([GpuStampCarrier]) — for as long as it and
  /// its engine are alive: what carries on a worker holds it till that is
  /// done.
  GpuStampCarrier get carrier =>
      GpuStampCarrier._(_engine._engine.address, _landing.address);

  /// [picture] carried through [inverse] — a point of the output to
  /// [picture]'s, the nine of the app's `ResampleTransform` row after row,
  /// the homogeneous row last — over an output [width] × [height], by R1
  /// with [radiusFloor], sampled as [sampling] says: a new picture of the
  /// whole output, or of its [window] — (left, top, width, height), what of
  /// it shows — whose pixels are the whole's there; nothing where the map
  /// lands nothing. Nothing is waited for — neither the engine's thread nor
  /// the GPU: the picture is handed out at once, laid by a body handed the
  /// engine's thread before any handed after it reads it; what lands it, or
  /// reads it ([GpuStampPicture.pixels]), waits. [GpuRefused] here only
  /// where the window lies past the output or the engine has no such
  /// [sampling]; where the device makes no such picture, what lands or
  /// reads it is refused, and says why (rust/src/kernels/dab/abi.rs,
  /// `warped_unwaited` — H108, 2026-11-30).
  GpuStampPicture carried(
    GpuStampPicture picture, {
    required List<double> inverse,
    required double radiusFloor,
    required GpuSampling sampling,
    required int width,
    required int height,
    (int, int, int, int)? window,
  }) {
    if (inverse.length != 9) {
      throw ArgumentError('an inverse of ${inverse.length}, not 9');
    }
    final (left, top, columns, rows) = window ?? (0, 0, width, height);
    final made = using(
      (arena) => rust.stampPictureCarried(
        _landing,
        _engine._engine,
        _engine._its(picture)._picture,
        _doubles(arena, inverse),
        radiusFloor,
        sampling.id,
        width,
        height,
        left,
        top,
        columns,
        rows,
      ),
    );
    return GpuStampPicture._kept(_engine, made, columns, rows);
  }

  /// [picture], its top-left pixel at [at] on the canvas, through a mesh of
  /// [columns] × [rows] cells whose corners rest at [source] and were
  /// dragged to [destination] — (columns + 1) · (rows + 1) points each, row
  /// after row, an x and a y apiece in canvas pixels — by R1 with
  /// [radiusFloor], sampled as [sampling] says: a new picture of [window]
  /// of the canvas — (left, top, width, height) — each pixel by the map of
  /// the triangle that paints it, nothing where none does (R3). Nothing is
  /// waited for, as [carried] says: [GpuRefused] here only where the engine
  /// has no such [sampling]; where a point or the window is past R3's
  /// reach, or the device makes no such picture, what lands or reads it is
  /// refused, and says why.
  GpuStampPicture meshed(
    GpuStampPicture picture, {
    required (double, double) at,
    required int columns,
    required int rows,
    required List<double> source,
    required List<double> destination,
    required double radiusFloor,
    required GpuSampling sampling,
    required (int, int, int, int) window,
  }) {
    final coordinates = 2 * (columns + 1) * (rows + 1);
    if (source.length != coordinates || destination.length != coordinates) {
      throw ArgumentError(
        'a ${columns}x$rows mesh is $coordinates coordinates a grid, not '
        '${source.length} and ${destination.length}',
      );
    }
    final (left, top, width, height) = window;
    final made = using(
      (arena) => rust.stampPictureMeshed(
        _landing,
        _engine._engine,
        _engine._its(picture)._picture,
        at.$1,
        at.$2,
        columns,
        rows,
        _doubles(arena, source),
        _doubles(arena, destination),
        radiusFloor,
        sampling.id,
        left,
        top,
        width,
        height,
      ),
    );
    return GpuStampPicture._kept(_engine, made, width, height);
  }

  /// Lays [picture], its top-left pixel at ([left], [top]), what of it lies
  /// [within] the canvas's (left, top, right, bottom), on the tiles [asks]
  /// at [opacity] (65535 whole) in [mode], under [mask] if any. Each result
  /// compares with the tile under it, and takes a fresh slot of [cel] of
  /// [pool] where it is neither that tile nor empty. As many of [asks], the
  /// first, as [pool] has room for.
  List<GpuLanded> land(
    GpuComposite composite,
    GpuPool pool,
    int cel,
    GpuStampPicture picture, {
    required int left,
    required int top,
    required (int, int, int, int) within,
    required List<GpuTileAsk> asks,
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
  }) => _landed(
    asks,
    (arena, coordinates, under, places, changes, inks) => rust.stampLand(
      _landing,
      _engine._engine,
      _engine._its(composite)._composite,
      _engine._its(pool)._pool,
      cel,
      _engine._its(picture)._picture,
      left,
      top,
      _rect(arena, within),
      coordinates,
      under,
      asks.length,
      opacity,
      mode,
      mask == null ? nullptr : _engine._its(mask)._mask,
      places,
      changes,
      inks,
    ),
  );

  /// [land] unasked what each result is — each [GpuChange.inked], in a
  /// fresh slot — with no wait for the engine's turn: the slots are given
  /// here, and the picture laid in them on the engine's thread
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_stamp_land_unwaited`, has
  /// why), as a stroke's step is ([GpuStroke.landOnItsWay]). [unput] is
  /// called where its picture was not put.
  List<GpuLanded> landOnItsWay(
    GpuComposite composite,
    GpuPool pool,
    int cel,
    GpuStampPicture picture, {
    required int left,
    required int top,
    required (int, int, int, int) within,
    required List<GpuTileAsk> asks,
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
    required void Function() unput,
  }) => _landed(
    asks,
    (arena, coordinates, under, places, changes, inks) =>
        _putsOnTheirWay.handing(
          unput,
          (number) => rust.stampLandUnwaited(
            _landing,
            _engine._engine,
            _engine._its(composite)._composite,
            _engine._its(pool)._pool,
            cel,
            _engine._its(picture)._picture,
            left,
            top,
            _rect(arena, within),
            coordinates,
            under,
            asks.length,
            opacity,
            mode,
            mask == null ? nullptr : _engine._its(mask)._mask,
            places,
            changes,
            inks,
            _putsOnTheirWay.told,
            number,
          ),
        ),
  );

  /// Lays [coverage] under [paint] on the tiles [asks], as [land] lays a
  /// picture: a pixel it covers at all wholly where [whole], else its byte
  /// for an alpha, at [opacity] in [mode], under [mask] if any. A fill's
  /// pieces in their colour or under their gradient, and a selection's
  /// erase: the selection's own mask, laid by the eraser.
  List<GpuLanded> landMask(
    GpuComposite composite,
    GpuPool pool,
    int cel,
    GpuMask coverage, {
    required GpuPaint paint,
    required bool whole,
    required List<GpuTileAsk> asks,
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
  }) => _landed(
    asks,
    (arena, coordinates, under, places, changes, inks) => rust.stampLandMask(
      _landing,
      _engine._engine,
      _engine._its(composite)._composite,
      _engine._its(pool)._pool,
      cel,
      _engine._its(coverage)._mask,
      _doubles(arena, paint._numbers),
      whole,
      coordinates,
      under,
      asks.length,
      opacity,
      mode,
      mask == null ? nullptr : _engine._its(mask)._mask,
      places,
      changes,
      inks,
    ),
  );

  /// [land] as far as it asks the GPU, with no wait and no slot taken:
  /// [picture] laid on the tiles [asks] — one at least — over the cel's
  /// as [pool] holds them now, handed to the engine's thread, and what
  /// each is beside the tile under it told once the GPU has said
  /// (rust/src/kernels/dab/abi.rs, `gpu_engine_stamp_finish_unwaited`,
  /// has why): the landing finished, its caller's to land
  /// ([GpuFinished.landOnItsWay]) and to free. Fails as [GpuRefused]
  /// where it was not finished.
  Future<GpuFinished> finished(
    GpuComposite composite,
    GpuPool pool,
    GpuStampPicture picture, {
    required int left,
    required int top,
    required (int, int, int, int) within,
    required List<GpuTileAsk> asks,
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
  }) => GpuFinished._of(
    _engine,
    (out, told, number) => using((arena) {
      final (:coordinates, :under) = _asked(arena, asks);
      rust.stampFinishUnwaited(
        _landing,
        _engine._engine,
        _engine._its(composite)._composite,
        _engine._its(pool)._pool,
        _engine._its(picture)._picture,
        left,
        top,
        _rect(arena, within),
        coordinates,
        under,
        asks.length,
        opacity,
        mode,
        mask == null ? nullptr : _engine._its(mask)._mask,
        out,
        told,
        number,
      );
      return true;
    }),
  );

  /// [finished] of [coverage] under [paint], as [landMask] lays one: a
  /// selection's erase, its own mask laid by the eraser.
  Future<GpuFinished> finishedMask(
    GpuComposite composite,
    GpuPool pool,
    GpuMask coverage, {
    required GpuPaint paint,
    required bool whole,
    required List<GpuTileAsk> asks,
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
  }) => GpuFinished._of(
    _engine,
    (out, told, number) => using((arena) {
      final (:coordinates, :under) = _asked(arena, asks);
      return rust.stampFinishMaskUnwaited(
        _landing,
        _engine._engine,
        _engine._its(composite)._composite,
        _engine._its(pool)._pool,
        _engine._its(coverage)._mask,
        _doubles(arena, paint._numbers),
        whole,
        coordinates,
        under,
        asks.length,
        opacity,
        mode,
        mask == null ? nullptr : _engine._its(mask)._mask,
        out,
        told,
        number,
      );
    }),
  );

  /// Frees it; before its engine is closed.
  void free() => rust.stampLandingFree(_given.letGo());
}

/// A law an effect chain makes each pixel's colour another by — that
/// colour, and where it lies, all it reads but the last four: three read
/// the ones a little way round it, one another place ([GpuPlan.chainColour])
/// —, each by the words its kernel's head tells of.
///
/// ⚠️In the engine's order (rust/src/kernels/effects/blur/colour.rs,
/// `Colour::named`): the number it is named by is the place here.
enum GpuColourLaw {
  /// A colour changed where it is chosen (`change.wgsl`): 12 words.
  change,

  /// Each channel through a table of its own (`tables.wgsl`): 512 words,
  /// then the paper's left, top, right and bottom — inside which alone a
  /// clear pixel shows as they make it —, and whether a colour is counted in
  /// whole bytes, 1, or lies between two of them, 0.
  tables,

  /// How brightly it shines past a threshold (`bright.wgsl`), what fx Glow
  /// blurs: 3 words, then the 257 of its light (`linear.wgsl`).
  bright,

  /// A colour that goes from one to another across the picture
  /// (`gradient.wgsl`): the 10 words `effects::gradient_words` names it by.
  gradient,

  /// Grain (`noise.wgsl`): 3 words.
  noise,

  /// What the picture casts, what a shadow blurs: its colour, R|G<<8|B<<16,
  /// how opaque it is there, of 65535 of the picture, how far to the right
  /// and down it falls, 1024 to the pixel, and how much of its own colour a
  /// pixel gives the light that goes through it, of 4096.
  cast,

  /// Every colour turned over in HLS (`hls.wgsl`): 2 words.
  hls,

  /// A colour cut to black and white or to steps (`steps.wgsl`): 2 words.
  steps,

  /// Channels taken from others (`shift.wgsl`): 4 words, then the paper's
  /// left, top, right and bottom, as [tables]'.
  shift,

  /// A colour made a grey by what colour it is (`greys.wgsl`): 14 words,
  /// then OKLab's 514 (`oklab.wgsl`).
  greys,

  /// A colour seen through a coloured glass (`glass.wgsl`): 4 words, then
  /// the 257 of its light (`linear.wgsl`).
  glass,

  /// A colour made stronger where it is weak (`vibrance.wgsl`): 2 words,
  /// then OKLab's 514.
  vibrance,

  /// A pixel taken from the four beside it (`blur/sharpen.wgsl`): 1 word.
  sharpen,

  /// How unlike the picture is on either side by the eight round a pixel, of
  /// what [inLab] puts (`blur/edges.wgsl`): the paper's left, top, right and
  /// bottom — whose edge stands in for what lies past it —, then 2 words.
  edges,

  /// How high the picture stands, as opaque and as bright as it is
  /// (`blur/height.wgsl`), what a relief is lit by ([GpuLaysLaw.relief]): the
  /// paper as [edges]', no other word.
  height,

  /// Each pixel read from another place round a centre, by how far it lies
  /// from it, or along a line (`blur/moved.wgsl`): 18 words, then the 4098
  /// of its table.
  moved,

  /// How much of a pixel a wipe leaves by where on its paper it lies
  /// (`wipe.wgsl`): 13 words, then the 160 of its table.
  wipe,

  /// What stays by how bright it is (`blur/band.wgsl`): 8 words.
  band,

  /// A pixel lifted off the black or the white it is laid on
  /// (`unmult.wgsl`): 4 words.
  unmult,

  /// A pattern of one colour laid over a pixel by where on its paper it lies
  /// (`pattern.wgsl`): 17 words, then the 65 of each of its two tables.
  pattern,

  /// Four colours of four places across the picture
  /// (`four_colours.wgsl`): 13 words, then the 514 of OKLab's table and
  /// where each of the four lies there, three apiece.
  four,

  /// The whole picture laid elsewhere by one map (`blur/placed.wgsl`): 18
  /// words, then the map's nine doubles, each its low word first, and the 65
  /// of a lens's table (`soft.wgsl`).
  placed,

  /// It laid over and over, smaller (`blur/tiled.wgsl`): 19 words.
  tiled,

  /// It bent round its middle, or rolled out again (`blur/polar.wgsl`): 10
  /// words, then the 2050 of its table.
  polar,

  /// It laid a row at a time (`blur/rows.wgsl`): 10 words, then for each of
  /// the two runs of each row three, and two for each end of its spans.
  rows,

  /// The most or the least of it within so far of each pixel
  /// (`blur/disc.wgsl`): whether the most is wanted, then two words for each
  /// pixel within that, 128 of them the most.
  disc,

  /// The paper's rim lit as four slopes (`rim.wgsl`): 11 words.
  rim,

  /// The picture's colours as OKLab has them (`in_lab.wgsl`), what [edges]
  /// goes by: OKLab's 514.
  inLab,

  /// A soft line of two colours over it, or an ellipse's outline
  /// (`beam.wgsl`): 18 words, then 65 that tell its edge and five for each
  /// of 64 lines.
  beam,

  /// A colour under it (`solid.wgsl`): 8 words.
  solid,

  /// Its inks moved by which groups of colours it belongs to
  /// (`selective.wgsl`): one word, OKLab's 514, then 57 of moves.
  selective,

  /// Clouds over a pixel by where it lies (`clouds.wgsl`): 9 words, then
  /// fourteen for each of twenty noises.
  clouds,

  /// Each pixel read from where a noise pushes it (`blur/stirred.wgsl`): 15
  /// words, then fourteen for each of ten noises.
  stirred,

  /// How deep within its picture each pixel lies, as an alpha
  /// (`blur/depth.wgsl`), a step of it: 4 words.
  depth,

  /// How much of each pixel its picture covers, as an alpha
  /// (`blur/covered.wgsl`): 1 word.
  covered,

  /// The picture bent as bicubic patches (`blur/warped.rs`): 10 words, then
  /// where those end and the places they are drawn by as doubles, each its low
  /// word first.
  warped,

  /// Cells over a pixel by where it lies (`cells.wgsl`): 11 words, then
  /// thirteen of a lattice.
  cells,

  /// Lines of one colour over a pixel by where it lies, round a middle or
  /// along one way (`streaks.wgsl`): 19 words, then thirteen of a lattice.
  streaks,

  /// A halftone of a pixel (`screened.wgsl`): 6 words, then the 257 heights
  /// its dots stand over and thirteen of each of three lattices.
  screened,
}

/// A law by which an effect chain lays what an op put with what an op before
/// it was handed ([GpuPlan.chainLays]), each by the words its kernel's file
/// tells of.
///
/// ⚠️In the engine's order (rust/src/kernels/effects/blur/lays.rs,
/// `Lays::named`): the number it is named by is the place here.
enum GpuLaysLaw {
  /// fx Glow's light and the picture it comes of (`blur/glow.wgsl`): 14
  /// words, then OKLab's 514 (`oklab.wgsl`).
  glow,

  /// The picture as opaque as what was put, or, where its word is 1, that
  /// much of as opaque as it is (`blur/matte.wgsl`): 1 word.
  matte,

  /// The picture carried on away from what was put, it blurred, so many
  /// times what the two are apart — the whole of that and its 65535ths —,
  /// less a threshold on the 16-bit scale (`blur/apart.wgsl`): 3 words.
  apart,

  /// Of the picture's colours those of what was put that the first names, a
  /// bit each from red's, and nothing past a rectangle's left, top, right
  /// and bottom (`blur/taken.wgsl`): 5 words.
  taken,

  /// The picture over what was put, as fx Drop Shadow's lies over its shadow
  /// (`blur/over.wgsl`): no word.
  over,

  /// The picture lit by how what was put, it blurred, rises towards a light
  /// (`blur/bevel.wgsl`): 6 words.
  bevel,

  /// The picture, or a middle grey, lit as a surface as high as what was put
  /// — a [GpuColourLaw.height], softened — says (`blur/relief.wgsl`): 4
  /// words, then the paper's left, top, right and bottom.
  relief,

  /// The picture eaten into from its edges, as far as clouds say, by how
  /// deep what was put has each pixel lie (`blur/rough.wgsl`): 16 words, then
  /// fourteen for each of twenty noises.
  rough,
}

/// A law by which another row's picture tells an effect chain what each pixel
/// is ([GpuPlan.chainTold]), each by the words its kernel's file tells of.
///
/// ⚠️In the engine's order (rust/src/kernels/effects/blur/told.rs,
/// `Told::named`): the number it is named by is the place here.
enum GpuToldLaw {
  /// It read from as far off as the row says (`blur/displaced.wgsl`): 11
  /// words.
  displaced,

  /// It as opaque as the row's number lies between two levels
  /// (`blur/matted.wgsl`): 11 words.
  matted,

  /// It lit as a surface as high as the row is bright
  /// (`blur/textured.wgsl`): 7 words, then its light's 257.
  textured,

  /// It blurred as far as the row is bright (`blur/compound.rs`): 7 words.
  blurred,
}

/// The blends the executor has beside the app's table of 1 to 27 — the C
/// engine's stroke ids, which blend.wgsl follows (`BLEND_NORMAL` and on):
/// the app names those itself (brush_stroke_blend.dart), these only the
/// engine has.
abstract final class GpuBlend {
  /// Source over.
  static const int normal = 28;

  /// The eraser: what is there loses the alpha of what lands, its colour
  /// kept — a stroke's.
  static const int erase = 29;

  /// Flutter's `BlendMode.plus`: an adjustment's crossfade adds its second
  /// pass onto its first by it.
  static const int plus = 30;

  /// No blend at all, what lands by itself: a glow's light without its
  /// picture laid onto it ([GpuLaysLaw.glow]).
  static const int alone = 32;
}

/// How a row's pose samples its pixels: R1's modes, by the engine's ids.
enum GpuSampling {
  /// The tent mean — a reduction's.
  blend(0),

  /// The area vote: the one colour covering most of the preimage.
  pick(1),

  /// The one source pixel where the pixel's centre lands.
  nearest(3),

  /// The tent at its floor, however much a pixel spans: the four source
  /// pixels round where its centre lands — Flutter's `FilterQuality.low`.
  bilinear(4);

  const GpuSampling(this.id);

  final int id;

  /// How far from the source pixel a pixel's centre lands in its read
  /// reaches, in source pixels a side, at the most: none for [nearest],
  /// which reads that one; for the others R1's ceiling, 16
  /// (rust/src/kernels/shared/resample.wgsl `RESAMPLE_CEILING` — Blend's
  /// radius, the square a flat reach is told by, and exact Pick's widest
  /// preimage). What a source pixel changed can change of a picture laid
  /// through a pose is read by it (`EngineStackScreen.show`).
  ///
  /// ⚠️The kernel's number said again, not read from it — and a bound,
  /// not what a read reaches at a scale: Blend's tent is as wide as a
  /// pixel spans, this at the most. The pin of a frame shown again where
  /// it changed alone holds it by the texels drawn, and, told as none,
  /// shows on the engine itself what is left undrawn at a half (the
  /// app's `the_engine_screen_shows_the_frame_it_keeps_test.dart`).
  /// 🔬Told as two, a tenth shows it too (2026-11-22, the half's count
  /// of texels out of the way).
  int get reach => this == nearest ? 0 : 16;
}

/// The channel a blur map is read through, by the engine's ids.
enum GpuMapChannel {
  red(0),
  green(1),
  blue(2),
  alpha(3),
  luminance(4);

  const GpuMapChannel(this.id);

  final int id;
}

/// What a blur reads past its paper, by the engine's ids — Resolve's
/// Border Type, the app's menu of four (🗣️I-226-Q4 A, 유저 2026-12-16):
/// nothing; the nearest pixel inside (AE's Repeat Edge Pixels); the pixels
/// inside mirrored about the edge, the edge pixel the first again; the
/// paper's other side (rust/src/kernels/effects/blur/edge.wgsl).
enum GpuEdge {
  black(0),
  replicate(1),
  reflect(2),
  wrapAround(3);

  const GpuEdge(this.id);

  final int id;
}

/// One way of fx Gaussian Blur: its sigma in pixels, and how many pixels
/// either side of a pixel its weights reach — none where the way is not
/// blurred (rust/src/kernels/effects/blur/gaussian.rs).
typedef GpuGaussianWay = ({double sigma, int reach});

/// One pass of a blur along a way — the app's `LineBoxPass` with its maps
/// worked out: `taps` taps, the i-th at centre + M_i·(at − centre) +
/// step·(i − (taps − 1)/2), M_i = each^i · first, a map its columns as the
/// app writes them (rust/src/kernels/effects/blur/line.rs).
typedef GpuLinePass = ({
  int taps,
  (double, double) step,
  (double, double) centre,
  List<double> first,
  List<double> each,
});

/// fx Camera Lens Blur's settings — the app's `IrisGatherPass` but its map
/// (rust/src/kernels/effects/blur/lens.rs): an iris of `sides`, its
/// `roundness` (0 to 1) and `aspect`, its rotation's, half a side's and a
/// whole side's turns as cosine and sine; the `radius` and the `fringe` (0
/// to 500); how soft its circle's edge is (`softness`, 0 to 1) and how big
/// red's, green's and blue's circles are of it (`colours`, past 0 to 1); the
/// light's
/// `gain`, `threshold` and `saturation`, `linear` or not, and how much of
/// its colour what is brighter than white keeps (`preserves`, 0 to 1); and
/// the `paper` it keeps to, if any, and what it reads past it — an edge but
/// [GpuEdge.black], which keeps to none.
typedef GpuLens = ({
  int sides,
  double roundness,
  double aspect,
  (double, double) turn,
  (double, double) halfSide,
  (double, double) side,
  double radius,
  double fringe,
  double softness,
  (double, double, double) colours,
  double gain,
  double threshold,
  double saturation,
  bool linear,
  double preserves,
  ({(int, int, int, int) rect, GpuEdge edge})? paper,
});

/// [lens]'s eighteen doubles, as the engine reads a lens: the iris's
/// roundness and aspect, its turns' cosines and sines, the radius and the
/// fringe, the light's gain, threshold and saturation, and the edge's
/// softness, the three colours' circles and how much of its colour is kept.
Pointer<Double> _lensWords(Arena arena, GpuLens lens) => _doubles(arena, [
  lens.roundness,
  lens.aspect,
  lens.turn.$1,
  lens.turn.$2,
  lens.halfSide.$1,
  lens.halfSide.$2,
  lens.side.$1,
  lens.side.$2,
  lens.radius,
  lens.fringe,
  lens.gain,
  lens.threshold,
  lens.saturation,
  lens.softness,
  lens.colours.$1,
  lens.colours.$2,
  lens.colours.$3,
  lens.preserves,
]);

/// A row's tiles as the engine keeps them for the plans that lay it
/// ([GpuPlan.lays]): [columns] × [rows] canvas tiles whose top-left is
/// column [x0], row [y0] — [tiles] row by row, null for one with nothing on
/// it. Good while each of those slots is its tile's, and let go of with this
/// object; a plan it was laid on keeps its own hold.
///
/// 🚨HANDED OVER ONCE, NOT A PLAN (card a-stroke-trails-three-times-
/// tvpaints, 관제 2026-12-24): a stroke's step plans the whole frame, and
/// every row but the one drawn on is what it was at the step before.
final class GpuTileSet implements Finalizable {
  factory GpuTileSet(
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles,
  ) {
    final made = using(
      (arena) => rust.tileSetNew(
        x0,
        y0,
        columns,
        rows,
        _tileWords(arena, columns, rows, tiles),
      ),
    );
    final set = GpuTileSet._(made);
    _freed.attach(set, made.cast());
    debugMade += 1;
    return set;
  }

  GpuTileSet._(this._set);

  /// Test seam: how many were handed to the engine.
  @visibleForTesting
  static int debugMade = 0;

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.TileSet>)>>(
      rust.tileSetFree,
    ).cast(),
  );

  final Pointer<rust.TileSet> _set;
}

/// A plan the executor runs, built step by step, bottom to top
/// (rust/src/kernels/composite/abi.rs): tile sets of the pool, key chains,
/// colour matrices, effect chains and the blur maps their lens blurs read,
/// and rows, folders, clips and solid colours laying them. The executor
/// checks it where it runs.
class GpuPlan implements _OfAnEngine, Finalizable {
  /// A plan of nothing, for an executor of [engine]'s to run: what it
  /// names is that engine's ([_OfAnEngine]).
  GpuPlan(this._engine)
    : _given = _Held(rust.planNew(_engine._engine), 'a plan'),
      _namesAChain = false;

  @override
  final GpuEngine _engine;

  /// The engine's plan, for each ask of it; refused by name once it is
  /// [free]d ([_Held]) — though the engine lets go of it only once the
  /// weighs on their way have told ([_letGoOnceWeighed]).
  Pointer<rust.Planned> get _plan => _given.ofIt;
  final _Held<rust.Planned> _given;

  /// This plan over [sets] — one in place of each it lays, in the order
  /// they were added ([lays]) —, laying them as it lays its own: the
  /// caller's to [free]. Nothing is added to either from here on, and
  /// neither needs the other.
  ///
  /// 🚨THE REST OF A FRAME'S PLAN IS MADE ONCE (card a-stroke-trails-
  /// three-times-tvpaints, 2026-12-24): a step of a stroke lays the frame
  /// the step before laid, the drawn row's tiles others.
  GpuPlan again(List<GpuTileSet> sets) => using((arena) {
    final named = arena<Pointer<rust.TileSet>>(_held(sets.length));
    for (final (at, set) in sets.indexed) {
      named[at] = set._set;
    }
    final again = rust.planAgain(_engine._engine, _plan, named, sets.length);
    sets.forEach(_reachable);
    if (again == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuPlan._(_engine, again, namesAChain: _namesAChain);
  });

  GpuPlan._(
    this._engine,
    Pointer<rust.Planned> plan, {
    required bool namesAChain,
  }) : _given = _Held(plan, 'a plan'),
      _namesAChain = namesAChain;

  /// Lets go of the plan with this object where nothing [free]s it before:
  /// one kept to be laid [again] for as long as what it is the plan of is.
  void goesWithThis() => _freed.attach(this, _plan.cast(), detach: this);

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.Planned>)>>(
      rust.planFree,
    ).cast(),
  );

  /// Adds [set] and returns the index a row lays it by.
  int lays(GpuTileSet set) => rust.planSet(_plan, set._set);

  /// [lays], for a set this plan alone lays ([GpuTileSet.new] has the
  /// rest).
  int set(int x0, int y0, int columns, int rows, List<GpuTile?> tiles) =>
      lays(GpuTileSet(x0, y0, columns, rows, tiles));

  /// Adds a key chain of no runs and returns the index a row or a chain's
  /// op keys by.
  int keys() => rust.planKeys(_plan);

  /// Adds to key chain [keys] a run of colour keys as the app's tables give
  /// one: for each channel's byte — [red], [green], [blue], 256 words each
  /// — which keys are within their tolerance of it, bit k for key k;
  /// [restores], the keys that give back instead of erasing; and [maps],
  /// each key's 256-byte alpha map, one after another.
  void keyRun(
    int keys, {
    required Uint32List red,
    required Uint32List green,
    required Uint32List blue,
    required int restores,
    required Uint8List maps,
  }) {
    if ([red, green, blue].any((table) => table.length != 256) ||
        maps.length % 256 != 0) {
      throw ArgumentError('tables of 256 words, maps of 256 bytes a key');
    }
    _checked(
      using((arena) {
        Pointer<Uint32> words(Uint32List table) =>
            arena<Uint32>(256)..asTypedList(256).setAll(0, table);
        final bytes = _bytes(arena, maps);
        return rust.planKeyRun(
          _plan,
          keys,
          words(red),
          words(green),
          words(blue),
          restores,
          bytes,
          maps.length ~/ 256,
        );
      }),
    );
  }

  /// Adds the colour matrix of [matrix] — `ColorFilter.matrix`'s twenty —
  /// and returns the index a row or a close runs it by.
  int matrix(List<double> matrix) => _checked(
    using((arena) => rust.planMatrix(_plan, _doubles(arena, _twenty(matrix)))),
  );

  /// Adds an effect chain of no ops over the canvas tiles of [columns] ×
  /// [rows] whose top-left is column [x0], row [y0] — a row's in its own
  /// space, a folder's on the canvas — and returns the index a row or a
  /// close runs it by.
  int chain(int x0, int y0, int columns, int rows) {
    _namesAChain = true;
    return rust.planChain(_plan, x0, y0, columns, rows);
  }

  /// Whether an effect chain was added ([chain]): what the executor runs
  /// its chain kernels for ([GpuComposite.chainsAreToCome]).
  bool get namesAChain => _namesAChain;
  bool _namesAChain;

  /// Adds to effect chain [chain] the colour matrix of [matrix] —
  /// `ColorFilter.matrix`'s twenty.
  void chainMatrix(int chain, List<double> matrix) => _checked(
    using(
      (arena) => rust.planChainMatrix(
        _plan,
        chain,
        _doubles(arena, _twenty(matrix)),
      ),
    ),
  );

  /// Adds to effect chain [chain] a [law] of one pixel's colour, by its
  /// [words] — a word below nothing as the i32 it is. The engine says so
  /// where they are not the law's ([GpuColourLaw]).
  void chainColour(int chain, GpuColourLaw law, List<int> words) => _checked(
    using(
      (arena) => rust.planChainColour(
        _plan,
        chain,
        law.index,
        _words(arena, words),
        words.length,
      ),
    ),
  );

  /// Adds to effect chain [chain] what the op before it put, laid by a [law]
  /// of its [words] with what the op [back] before this one was handed. The
  /// engine says so where they are not the law's ([GpuLaysLaw]).
  void chainLays(
    int chain,
    GpuLaysLaw law,
    List<int> words, {
    required int back,
  }) => _checked(
    using(
      (arena) => rust.planChainLays(
        _plan,
        chain,
        law.index,
        _words(arena, words),
        words.length,
        back,
      ),
    ),
  );

  /// Adds to effect chain [chain] what [row], a map drawn from a row of the
  /// cut ([mapDrawn]), tells of each pixel by [law], which reads [words].
  void chainTold(
    int chain,
    GpuToldLaw law,
    List<int> words, {
    required int row,
  }) => _checked(
    using(
      (arena) => rust.planChainTold(
        _plan,
        chain,
        law.index,
        _words(arena, words),
        words.length,
        row,
      ),
    ),
  );

  /// Adds to effect chain [chain] its mix: what the op before put laid
  /// against what the op [back] before this one was handed — as many as
  /// its effect has ops — or, where [head], what the chain was: an
  /// adjustment's — at [mix] (65535 whole), and at each pixel as much of
  /// it as the picture of map [by] ([mapDrawn]) covers it, where one is
  /// named: an adjustment layer's masks.
  void chainMix(
    int chain,
    int mix, {
    int back = 1,
    bool head = false,
    int? by,
  }) => _checked(
    rust.planChainMix(_plan, chain, mix, head ? 0 : back, by ?? -1),
  );

  /// Adds to effect chain [chain] the runs of key chain [keys], every key
  /// against the alpha of what the op reads.
  void chainKeys(int chain, int keys) =>
      _checked(rust.planChainKeys(_plan, chain, keys));

  /// Holds what effect chain [chain] puts in [held] under [id], the number
  /// the app gives what the chain shows: a run whose hold under [id] keeps
  /// what it put over the chain's tiles lays that, and does not run it.
  void chainHeld(int chain, GpuHeldChains held, int id) => _checked(
    rust.planChainHeld(_plan, chain, _engine._its(held)._held, id),
  );

  /// Adds to effect chain [chain] a read of what the ops before it put:
  /// the picture a step run apart runs over, kept on the device in [read]
  /// once this plan has run — a plug-in's, with [rows], this plan's tile
  /// sets ([set]) of the rows its layer values name, by slot, each kept as
  /// it is stored over the chain's tiles; a camera lens blur's, [unrounded]
  /// as the lens in the chain reads a blur before it, with blur map [map]
  /// ([mapDrawn]) where one is named. What it put goes on to the ops after
  /// it as it is.
  void chainRead(
    int chain,
    GpuChainRead read, {
    List<int> rows = const [],
    int? map,
    bool unrounded = false,
  }) => _checked(
    using((arena) {
      final sets = arena<Uint32>(_held(rows.length))
        ..asTypedList(rows.length).setAll(0, rows);
      return rust.planChainRead(
        _plan,
        chain,
        _engine._its(read)._read,
        sets,
        rows.length,
        map ?? -1,
        unrounded,
      );
    }),
  );

  /// Adds to effect chain [chain] what a plug-in made — this plan's tile
  /// set [made] ([set]), its tiles where the run landed them in the pool
  /// ([GpuPluginMade.land]) — in place of what the ops before it put:
  /// nothing past its tiles.
  ///
  /// 🚨★ONE MAKING, HOWEVER MANY PLANS (ink-trails-further-on-intel-since-
  /// the-screen-waits-for-the-gpu, 관제 2026-11-13 「한 번 만들고 계획마다
  /// 이름만」): a frame is planned again at each write a pen makes, and the
  /// put took the plug-in's bytes each time — copied twice a plan, 25–40 ms
  /// of a write's 33 planned on the Surface Pro 11. Its tiles stay in the
  /// pool: a plan names them.
  void chainPut(int chain, int made) =>
      _checked(rust.planChainPut(_plan, chain, made));

  /// Adds to effect chain [chain] what a lens blur run apart made, as it
  /// made it — [made], of this plan's engine ([GpuComposite.lensRendered])
  /// — in place of what the ops before it put: handed the op after it
  /// unrounded where that takes a plane, rounded to tiles where it takes
  /// tiles or none follows. The plan holds it from here on, and copies none
  /// of it, as [chainPut] names what landed.
  ///
  /// 🗣️lens-blur-sends-every-band-in-one-submit-Q2 a (유저 2026-12-18):
  /// 「16비트로 넘긴다(법 그대로 · 메모리 2배)」. ↩️Landed in the pool and put
  /// by [chainPut] as a plug-in's till then, rounded at the lens's boundary.
  void chainMade(int chain, GpuPluginMade made) =>
      _checked(rust.planChainMade(_plan, chain, _engine._its(made)._made));

  /// Adds to effect chain [chain] a step run apart — a plug-in's, a lens
  /// blur's — that the hold [chain] is named by ([chainHeld]) keeps the
  /// picture of: the run lays what the hold keeps and runs none of the
  /// chain; one whose hold keeps nothing fails, and keeps nothing
  /// (rust/src/kernels/composite/abi.rs `gpu_engine_plan_chain_step_held`
  /// has why).
  void chainStepHeld(int chain) =>
      _checked(rust.planChainStepHeld(_plan, chain));

  /// Adds to effect chain [chain] fx Gaussian Blur, the Gaussian itself a
  /// way a pass, [across] and [down]: reading [picture] — past it as its
  /// [edge] has it — and putting [puts], nothing outside it; both inside
  /// the chain's tiles.
  void chainGaussian(
    int chain, {
    required GpuGaussianWay across,
    required GpuGaussianWay down,
    required (int, int, int, int) picture,
    GpuEdge edge = GpuEdge.black,
    required (int, int, int, int) puts,
  }) => _checked(
    using((arena) {
      final reaches = arena<Uint32>(2)
        ..[0] = across.reach
        ..[1] = down.reach;
      return rust.planChainGaussian(
        _plan,
        chain,
        _doubles(arena, [across.sigma, down.sigma]),
        reaches,
        _rect(arena, picture),
        edge.id,
        _rect(arena, puts),
      );
    }),
  );

  /// Adds to effect chain [chain] fx Fast Box Blur: [times] boxes across,
  /// then as many down, each of its of [radii] — across, then down, in 64ths
  /// of a pixel — either side; reading [picture] and putting [puts] as
  /// [chainGaussian] does.
  void chainBoxes(
    int chain, {
    required (int, int) radii,
    required int times,
    required (int, int, int, int) picture,
    GpuEdge edge = GpuEdge.black,
    required (int, int, int, int) puts,
  }) => _checked(
    using(
      (arena) => rust.planChainBoxes(
        _plan,
        chain,
        arena<Uint32>(2)
          ..[0] = radii.$1
          ..[1] = radii.$2,
        times,
        _rect(arena, picture),
        edge.id,
        _rect(arena, puts),
      ),
    ),
  );

  /// Adds to effect chain [chain] fx Minimax: each pixel the most or the
  /// least of the square that [reaches] so far either side of it, across and
  /// down — [what] of it, bit 0 the most, bits 1 to 4 red's to alpha's, and
  /// bit 5 that the other follows it —; reading [picture] and putting [puts]
  /// as [chainGaussian] does.
  void chainExtremes(
    int chain, {
    required (int, int) reaches,
    required int what,
    required (int, int, int, int) picture,
    GpuEdge edge = GpuEdge.black,
    required (int, int, int, int) puts,
  }) => _checked(
    using(
      (arena) => rust.planChainExtremes(
        _plan,
        chain,
        arena<Uint32>(2)
          ..[0] = reaches.$1
          ..[1] = reaches.$2,
        what,
        _rect(arena, picture),
        edge.id,
        _rect(arena, puts),
      ),
    ),
  );

  /// Adds to effect chain [chain] fx Mosaic: [blocks] across [paper] and
  /// down it, on past it as they go, each the mean of its pixels or, where
  /// it is [sharp], the pixel its middle lies in.
  void chainMosaic(
    int chain,
    (int, int, int, int) paper, {
    required (int, int) blocks,
    required bool sharp,
  }) => _checked(
    using(
      (arena) => rust.planChainMosaic(
        _plan,
        chain,
        _rect(arena, paper),
        arena<Uint32>(2)
          ..[0] = blocks.$1
          ..[1] = blocks.$2,
        sharp ? 1 : 0,
      ),
    ),
  );

  /// Adds to effect chain [chain] fx Median: each colour the middle one of
  /// the square [reach] pixels either way, 1 to 255 — one on [paper]
  /// counting none past it —, and the alpha too where it runs [onAlpha].
  void chainMedian(
    int chain,
    (int, int, int, int) paper, {
    required int reach,
    required bool onAlpha,
  }) => _checked(
    using(
      (arena) => rust.planChainMedian(
        _plan,
        chain,
        _rect(arena, paper),
        reach,
        onAlpha ? 1 : 0,
      ),
    ),
  );

  /// Adds to effect chain [chain] fx Directional or Radial Blur's [passes]
  /// over [plate] — past it as its [edge] has it — inside the chain's
  /// tiles.
  void chainLine(
    int chain,
    (int, int, int, int) plate,
    List<GpuLinePass> passes, {
    GpuEdge edge = GpuEdge.black,
  }) {
    if (passes.any((pass) => pass.first.length != 4 || pass.each.length != 4)) {
      throw ArgumentError('maps of four, column by column');
    }
    _checked(
      using((arena) {
        final taps = arena<Uint32>(_held(passes.length));
        for (var at = 0; at < passes.length; at++) {
          taps[at] = passes[at].taps;
        }
        final maps = _doubles(arena, [
          for (final pass in passes) ...[
            pass.step.$1,
            pass.step.$2,
            pass.centre.$1,
            pass.centre.$2,
            ...pass.first,
            ...pass.each,
          ],
        ]);
        return rust.planChainLine(
          _plan,
          chain,
          _rect(arena, plate),
          edge.id,
          taps,
          maps,
          passes.length,
        );
      }),
    );
  }

  /// Adds to effect chain [chain] fx Camera Lens Blur over [picture] by
  /// [lens], reading blur map [map] if any.
  ///
  /// ⚠️Laid by no plan of the app's: a lens runs apart
  /// ([GpuComposite.lensRendered], 🗣️lens-blur-sends-every-band-in-one-
  /// submit-Q1 a, 2026-12-18). Kept as what the lens run apart is held to
  /// put, pixel for pixel, and for the picture the lens writes wider, still
  /// asked (-Q2).
  void chainLens(
    int chain,
    (int, int, int, int) picture,
    GpuLens lens, {
    int? map,
  }) => _checked(
    using(
      (arena) => rust.planChainLens(
        _plan,
        chain,
        _rect(arena, picture),
        lens.sides,
        _lensWords(arena, lens),
        lens.linear,
        _rectOrNull(arena, lens.paper?.rect),
        (lens.paper?.edge ?? GpuEdge.black).id,
        map ?? -1,
      ),
    ),
  );

  /// Adds a blur map read from the tiles [tiles] holds — over the blur's
  /// own rectangle, as a run over its tiles put them — through [channel],
  /// in focus at [focal] (0 to 255) and inverted where [inverts]; returns
  /// the index a lens blur reads it by. The plan keeps the tiles past
  /// [tiles]' own free.
  int mapLaid(
    GpuComposited tiles, {
    required GpuMapChannel channel,
    required double focal,
    bool inverts = false,
  }) => _checked(
    rust.planMapLaid(
      _plan,
      _engine._its(tiles)._composited,
      channel.id,
      focal,
      inverts,
    ),
  );

  /// How many steps the plan has: where the steps a blur map is drawn
  /// from begin ([mapDrawn]).
  int get steps => rust.planSteps(_plan);

  /// The tiles a screen makes of the plan laid afresh on [pool]'s tiles
  /// over the pixels [extent] — [left, top, right, bottom) —: of those it
  /// lays anything on, each the engine's pictures keep none for yet —
  /// what the picture will weigh in tiles ([GpuScreen.compose],
  /// [GpuScreen.bytes]). One tile for the same input: a frame's paper is
  /// one, and what a kept picture of its cut was made of is none.
  ///
  /// 🚨WEIGHED ON THE ENGINE'S THREAD, IN ITS TURN (F-610, 2026-11-19):
  /// this isolate waits for none of it — the pictures' books are that
  /// thread's to wait for —, and behind the composes handed over before
  /// it, it is weighed against their pictures as kept: a cut's second
  /// against its first, on its way still as this is asked. ↩️Counted on
  /// this isolate till then, every tile the plan lays on: several times
  /// what a picture weighs once a tile is kept once (rust/src/kernels/
  /// composite/kept.rs, `Kept::tiles_made`).
  ///
  /// The plan is read as it is weighed, and its answer off it: [free]d
  /// meanwhile, it is let go of once that has come.
  Future<int> tilesMade(GpuPool pool, (int, int, int, int) extent) {
    final weighed = Completer<int>();
    final plan = _plan;
    using(
      (arena) => rust.planWeigh(
        plan,
        _engine._engine,
        _engine._its(pool)._pool,
        _rect(arena, extent),
        _weighs.told,
        _weighs.kept((weighed: weighed, plan: this, of: plan)),
      ),
    );
    _weighing += 1;
    return weighed.future;
  }

  /// The weighs on their way ([tilesMade]), and how the engine's thread
  /// tells this isolate one has been weighed: its plan reads the answer
  /// off itself ([_weighed]).
  static final _weighs =
      _Told<
        ({Completer<int> weighed, GpuPlan plan, Pointer<rust.Planned> of})
      >(
        (_, asked, told) =>
            asked.plan._weighed(asked.weighed, asked.of, told: told),
      );

  /// A weigh of this plan has run ([tilesMade]): [weighed] answered with
  /// the tiles it counted where it was [told] so, with a refusal where it
  /// was not — read off [of], the plan's pointer as it was weighed, which
  /// is let go of where it was [free]d meanwhile and this was the last on
  /// its way.
  void _weighed(
    Completer<int> weighed,
    Pointer<rust.Planned> of, {
    required bool told,
  }) {
    final tiles = rust.planWeighed(of);
    _weighing -= 1;
    if (_letGoOnceWeighed case final freed? when _weighing == 0) {
      _letGoOf(freed);
      _letGoOnceWeighed = null;
    }
    if (told) {
      weighed.complete(tiles);
    } else {
      weighed.completeError(
        GpuRefused('a plan is weighed over pixels past the grid'),
      );
    }
  }

  /// How many weighs of it are on their way ([tilesMade]).
  int _weighing = 0;

  /// The plan's pointer where it was [free]d while a weigh was on its way:
  /// let go of by the last of them ([_weighed]). 🚨The one read of the
  /// plan past its holder (card every-freed-handle-is-refused-by-name,
  /// 보드/인프라 2026-11-26): a weigh handed over reads it on the engine's
  /// thread till it tells, and its answer is read off it after — the
  /// caller's asks are refused from the free on, the engine's let-go waits.
  Pointer<rust.Planned>? _letGoOnceWeighed;

  /// Takes the plan's steps from step [first] on as the steps a blur map is
  /// drawn from — drawn alone over the blur's rectangle, as they show by
  /// themselves —, read as [mapLaid]'s; returns the index a lens blur
  /// reads it by.
  int mapDrawn(
    int first, {
    required GpuMapChannel channel,
    required double focal,
    bool inverts = false,
  }) => _checked(rust.planMapDrawn(_plan, first, channel.id, focal, inverts));

  /// Adds a row: tile set [set], keyed by key chain [keys] or run through
  /// effect chain [chain] if one is named (not both: a chain's keys are
  /// its ops), posed by [inverse] — canvas pixel to the row's own,
  /// row-major with the homogeneous row last, over an output of [columns]
  /// × [rows] pixels — sampled by [sampling], Blend's radius at least
  /// [radiusFloor], through colour matrix [matrix] if any, laid at
  /// [opacity] (65535 whole) in blend mode [mode] (the engine's id).
  ///
  /// False where its pose lands nothing, so it lays nothing and is left
  /// out.
  bool row({
    required int set,
    required List<double> inverse,
    required GpuSampling sampling,
    required int columns,
    required int rows,
    required int mode,
    int? matrix,
    int? keys,
    int? chain,
    double radiusFloor = 1,
    int opacity = 65535,
  }) {
    if (inverse.length != 9) {
      throw ArgumentError('an inverse of ${inverse.length}, not 9');
    }
    final added = using(
      (arena) => rust.planRow(
        _plan,
        set,
        matrix ?? -1,
        keys ?? -1,
        chain ?? -1,
        _doubles(arena, inverse),
        radiusFloor,
        sampling.id,
        columns,
        rows,
        opacity,
        mode,
      ),
    );
    return _checked(added) == 1;
  }

  /// Opens a transparent buffer — a folder's, a clip's base or its scope —
  /// or, where [opaque], one holding the buffer under it with its alpha
  /// made whole: a clip's scope whose rows blend with the base.
  void open({bool opaque = false}) => rust.planOpen(_plan, opaque);

  /// Opens a buffer holding the one under it as it is — a passing folder's,
  /// whose rows blend with what lies below it ([closeMixed]).
  void openCopy() => rust.planOpenCopy(_plan);

  /// Closes the open buffer onto the one under it at [opacity] in [mode],
  /// through effect chain [chain] if any — an adjustment's mix its last op
  /// ([chainMix]) — then colour matrix [matrix] if any.
  void close({
    required int mode,
    int opacity = 65535,
    int? matrix,
    int? chain,
  }) => rust.planClose(_plan, opacity, mode, matrix ?? -1, chain ?? -1);

  /// Closes the open buffer — opened on nothing, its steps laid in a row's
  /// own space — as that row: drawn over effect chain [chain]'s tiles and
  /// run through it, else over the row's own [tiles] (x0, y0, columns,
  /// rows), and laid as [row] lays a row, posed by [inverse] and the rest.
  ///
  /// False where its pose lands nothing, so it lays nothing: the buffer is
  /// taken out with its steps.
  bool closeRow({
    int? chain,
    (int, int, int, int)? tiles,
    required List<double> inverse,
    required GpuSampling sampling,
    required int columns,
    required int rows,
    required int mode,
    int? matrix,
    double radiusFloor = 1,
    int opacity = 65535,
  }) {
    if (inverse.length != 9) {
      throw ArgumentError('an inverse of ${inverse.length}, not 9');
    }
    final closed = using(
      (arena) => rust.planCloseRow(
        _plan,
        chain ?? -1,
        _rectOrNull(arena, tiles),
        matrix ?? -1,
        _doubles(arena, inverse),
        radiusFloor,
        sampling.id,
        columns,
        rows,
        opacity,
        mode,
      ),
    );
    return _checked(closed) == 1;
  }

  /// Closes a clip's scope onto its base by the base's alpha.
  void closeAtop() => rust.planCloseAtop(_plan);

  /// Closes a matte's picture onto the buffer it cuts, whose alpha stays
  /// where the matte leaves it: at the matte's alpha, or with [luminance] at
  /// how bright it is — nothing where nothing is drawn —, or with [inverted]
  /// at what that leaves of whole.
  void closeMatte({required bool luminance, required bool inverted}) =>
      rust.planCloseMatte(_plan, luminance, inverted);

  /// Closes the open buffer in place of the one under it at [share] of
  /// 65535: what is left is that much of what closes and the rest of what
  /// lay there — no fade, no one laid over the other.
  void closeMixed(int share) => rust.planCloseMixed(_plan, share);

  /// Lays [colour] — straight RGBA8, A<<24|B<<16|G<<8|R — over the canvas
  /// pixels [[left], [top], [right], [bottom]) in normal.
  void solid(int colour, int left, int top, int right, int bottom) =>
      rust.planSolid(_plan, colour, left, top, right, bottom);

  /// Lays the plan's masked steps — its range marks ([mark]) — under
  /// [mask]: one a plan.
  void mask(GpuMask mask) =>
      _checked(rust.planMask(_plan, _engine._its(mask)._mask));

  /// Adds the range a fill held down will cover, as the engine marks it: a
  /// checker of cells of 8 of its row's pixels, white and black at half
  /// alpha, laid in normal under the plan's [mask] — the range — and posed
  /// as [row] poses its row, by [inverse] and the rest; its cells pushed
  /// [shift] of the row's pixels, the press's move. Past the mask's box it
  /// lies whole over [past] — left, top, right, bottom, of the row's
  /// pixels —, where one is told.
  ///
  /// False where its pose lands nothing, so it lays nothing and is left
  /// out.
  bool mark({
    required List<double> inverse,
    required GpuSampling sampling,
    required int columns,
    required int rows,
    (double, double) shift = (0, 0),
    (int, int, int, int)? past,
    double radiusFloor = 1,
  }) {
    if (inverse.length != 9) {
      throw ArgumentError('an inverse of ${inverse.length}, not 9');
    }
    final (dx, dy) = shift;
    Pointer<Int32> edges(Arena arena) => switch (past) {
      null => nullptr,
      (final left, final top, final right, final bottom) =>
        arena<Int32>(4)
          ..asTypedList(4).setAll(0, [left, top, right, bottom]),
    };
    final added = using(
      (arena) => rust.planMark(
        _plan,
        _doubles(arena, inverse),
        radiusFloor,
        sampling.id,
        columns,
        rows,
        (dx * 65536).round(),
        (dy * 65536).round(),
        edges(arena),
      ),
    );
    return _checked(added) == 1;
  }

  /// Lets go of the plan — once its weighs on their way have told, where
  /// any is ([tilesMade]): each reads its answer off the plan.
  void free() {
    final plan = _given.letGo();
    _freed.detach(this);
    if (_weighing == 0) {
      _letGoOf(plan);
    } else {
      _letGoOnceWeighed = plan;
    }
  }

  /// The engine lets go of [plan] — at its [free], or after the last weigh
  /// on its way ([_weighed]).
  static void _letGoOf(Pointer<rust.Planned> plan) {
    debugLetGo?.call();
    rust.planFree(plan);
  }

  /// Test seam: called as the engine lets go of a plan ([_letGoOf]) — how a
  /// test tells a let-go that waited for its weighs from one at the call.
  @visibleForTesting
  static void Function()? debugLetGo;
}

/// The picture an effect chain had come to at a plug-in's step, and the
/// rows the step reads, kept on the device once the plan that names it ran
/// ([GpuPlan.chainRead]) — what the plug-in runs over there
/// ([GpuPlugin.rendered]).
class GpuChainRead implements _OfAnEngine {
  GpuChainRead(this._engine)
    : _given = _Held(rust.chainReadNew(_engine._engine), 'a chain read');

  @override
  final GpuEngine _engine;
  Pointer<rust.ChainRead> get _read => _given.ofIt;
  final _Held<rust.ChainRead> _given;

  /// It as any isolate asks it ([GpuChainReader]) — for as long as it is
  /// not freed.
  GpuChainReader get reader =>
      GpuChainReader._(_engine._engine.address, _read.address);

  /// Frees it; a plan that names it keeps its own hold.
  void free() => rust.chainReadFree(_given.letGo());
}

/// A [GpuChainRead] as any isolate asks it: plain numbers, the engine's
/// address and the read's, so it crosses to a worker — where the wait for
/// the plan that ran through it is that worker's, not the asker's
/// ([debugWaitsHere]).
final class GpuChainReader {
  const GpuChainReader._(this._engine, this._read);

  final int _engine;
  final int _read;

  /// The pixels of [picture] — left, top, right, bottom — of the chain, or
  /// of its row in slot [row], straight RGBA8 row after row; null where no
  /// plan ran through this read, a chain the tiles asked for do not meet
  /// being no chain run, or it keeps no such row. ⚠️Waits for the GPU — a
  /// test's read, and a test's stand-in plug-in's: the app's run reads the
  /// tiles where they lie ([GpuPlugin.rendered]). Onto the heap, as any
  /// isolate reads ([_readWhole] has why).
  Uint8List? pixels((int, int, int, int) picture, {int? row}) =>
      using((arena) {
        final (left, top, right, bottom) = picture;
        final count = (right - left) * (bottom - top) * 4;
        return _readOntoTheHeap(
          count,
          (bytes) => rust.chainReadPixels(
            Pointer.fromAddress(_engine),
            Pointer.fromAddress(_read),
            _rect(arena, picture),
            row ?? -1,
            bytes,
            count,
          ),
        );
      });
}

/// What effect chains put, held past the run that made them
/// (rust/src/kernels/composite/held.rs), under the numbers the app gives
/// them ([GpuPlan.chainHeld]) — for as long as it is not freed, or let go.
class GpuHeldChains implements _OfAnEngine {
  /// Holds of [engine]'s, for its plans to name ([_OfAnEngine]): what a
  /// run put is that engine's, and a plan that finds it under its number
  /// lays it — and that engine lets go of it, on its thread.
  ///
  /// ↩️⏳Till 2026-11-14 a hold was made with no engine, was of none
  /// while it held no number, and outlived the engine an app let go
  /// (1bd028848, the day before). What a hold keeps is let go of on the
  /// thread of the engine it was made for (rust `device::Handed`), and
  /// one kept past its engine had the next one's buffers let go of on
  /// the first one's thread. So the app makes one for each engine
  /// (`EngineChainHolds.heldOf`) — 브러시/렌더링, the user asleep; theirs
  /// to overturn.
  GpuHeldChains(this._engine)
    : _given = _Held(rust.heldNew(_engine._engine), 'the held chains');

  /// The bytes every hold keeps, counted by the engine where a hold keeps
  /// and lets go — on its thread, so one let go of ([letGo]) is counted
  /// off once a [GpuEngine.done] asked after it is told.
  static int get liveBytes => rust.heldBytes();

  @override
  final GpuEngine _engine;

  Pointer<rust.HeldChains> get _held => _given.ofIt;
  final _Held<rust.HeldChains> _given;

  /// The bytes it keeps under [id] — none where it keeps nothing.
  int bytesOf(int id) => rust.heldBytesOf(_held, id);

  /// Lets go of what it keeps under [id], if anything: on the engine's
  /// thread, in turn behind every run handed there before it, this
  /// isolate waiting for none of it (rust/src/device.rs, `posted_of` —
  /// 🔬waited for, each value of a blur dragged held the UI 48–63 ms for
  /// the driver to let one put go, the Surface, 2026-11-20).
  void letGo(int id) => rust.heldLetGo(_held, id);

  /// Frees it; a plan that names it keeps its own hold.
  void free() => rust.heldFree(_given.letGo());
}

/// A mask kept on the GPU (rust/src/kernels/composite/abi.rs): a byte a
/// pixel over its box — a fill range's, in the space of the row it lies on
/// — made once and named by each plan that lays steps under it
/// ([GpuPlan.mask]) till it is freed, or let go of.
class GpuMask implements _OfAnEngine, Finalizable {
  /// [bytes], a byte a pixel row after row over [width] × [height], whose
  /// top-left pixel is ([x], [y]), on [composite]'s engine.
  factory GpuMask(
    GpuComposite composite,
    Uint8List bytes, {
    required int x,
    required int y,
    required int width,
    required int height,
  }) {
    if (bytes.length != width * height) {
      throw ArgumentError('${bytes.length} bytes, not $width × $height');
    }
    final mask = using((arena) {
      final held = _bytes(arena, bytes);
      return rust.maskNew(
        composite._engine._engine,
        held,
        x,
        y,
        width,
        height,
      );
    });
    return GpuMask._kept(composite._engine, mask, width * height);
  }

  /// [made] on [engine], [bytes] a byte a pixel: freed by [free], or with
  /// the object where nothing freed it — a selection's mask lives as long
  /// as the clip that asked for it (the app's `SelectionClip`) holds it, as
  /// a stamp's picture does ([GpuStampPicture]).
  factory GpuMask._kept(
    GpuEngine engine,
    Pointer<rust.MaskPlane> made,
    int bytes,
  ) {
    if (made == nullptr) {
      throw GpuRefused(_lastError());
    }
    final mask = GpuMask._(engine, made, bytes);
    _freed.attach(mask, made.cast(), detach: mask, externalSize: bytes);
    return mask;
  }

  GpuMask._(this._engine, Pointer<rust.MaskPlane> mask, this._length)
    : _given = _Held(mask, 'a mask');

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.MaskPlane>)>>(
      rust.maskFree,
    ).cast(),
  );

  /// The bytes of every mask made and not yet freed, counted by the engine
  /// where it makes and frees them.
  static int get liveBytes => rust.maskBytes();

  @override
  final GpuEngine _engine;

  /// The engine's mask, for each ask of it — here, and of a plan or a
  /// landing that names it —; refused by name once it is [free]d
  /// ([_Held]).
  Pointer<rust.MaskPlane> get _mask => _given.ofIt;
  final _Held<rust.MaskPlane> _given;

  /// Its pixels: a byte each over its box.
  final int _length;

  /// Its bytes, a byte a pixel row after row over its box, once the GPU is
  /// done with what put them. Waits for the GPU.
  // ⚠️No test reaches the throw: a read fails only where the device does.
  Uint8List read() =>
      _readWhole(
        _length,
        (bytes) => rust.maskRead(_engine._engine, _mask, bytes, _length),
      ) ??
      (throw GpuRefused(_lastError()));

  /// Frees the mask now; a plan that names it keeps its own hold. Its
  /// finalizer goes with the let-go: a second free is refused before it
  /// is detached again.
  void free() {
    final mask = _given.letGo();
    _freed.detach(this);
    rust.maskFree(mask);
  }
}

/// The composite variant an engine's pictures are made under
/// ([GpuEngine.makesPicturesUnder]), in the order composite.wgsl numbers
/// them (`composite_variant`): [none] as their plans lay them, and each
/// other a part of the pass left out or done otherwise for a measurement,
/// its pixels wrong but where it says.
enum GpuCompositeVariant {
  /// Every pixel as its plan lays it.
  none,

  /// What a step lays is put on the stack as it is, with no blend.
  noBlend,

  /// Of a tile's rows the first alone is sampled.
  oneRow,

  /// No step is walked and nothing read: each pixel put as nothing.
  noRead,

  /// A row's pixel is its stored tile's word under it, read with no
  /// resampling.
  storedWord,

  /// Every row laid in normal, whatever its blend mode — its pixels right
  /// where every row is normal.
  normalOnly,

  /// The blend's divisions taken through the float unit — the same
  /// quotients, its pixels right.
  floatDivision,
}

/// The executor: plans of the pool's tiles composited on the GPU.
class GpuComposite implements _OfAnEngine {
  /// The executor on [engine], its full pass compiled.
  factory GpuComposite(GpuEngine engine) =>
      GpuComposite._(engine, _compiled(engine._engine));

  /// Compiled on [engine] off this isolate, which goes on meanwhile — and
  /// with it the pass that shows on a screen of BGRA texels where [bgra],
  /// of RGBA else ([GpuEngine.surface]'s), which the
  /// first [show] compiles where it is called else: the thread an app's
  /// frames are built on (🗣️관제 2026-11-10 18:14, gpu-canonical-store ⑦ —
  /// 🔬3.5 s of a stopped UI at the first canvas, Surface Pro 11).
  static Future<GpuComposite> opening(
    GpuEngine engine, {
    required bool bgra,
  }) async => GpuComposite._(
    engine,
    (await _compiledOff<rust.Composite>(
      engine,
      _Bundle.compositeShowing,
      flag: bgra,
    )).orRefused,
  );

  static Pointer<rust.Composite> _compiled(Pointer<rust.Engine> on) =>
      _made(rust.compositeNew(on));

  static Pointer<rust.Composite> _made(Pointer<rust.Composite> composite) {
    if (composite == nullptr) {
      throw GpuRefused(_lastError());
    }
    return composite;
  }

  GpuComposite._(this._engine, Pointer<rust.Composite> composite)
    : _given = _Held(composite, 'a composite');

  @override
  final GpuEngine _engine;
  Pointer<rust.Composite> get _composite => _given.ofIt;
  final _Held<rust.Composite> _given;

  /// The engine it composes on.
  GpuEngine get engine => _engine;

  /// Whether the kernels an effect chain runs on are still to be compiled
  /// by [compileChains]. A plan that names a chain ([GpuPlan.namesAChain])
  /// compiles them where it is run else — all seven, for any chain: 🔬6.5 s
  /// of a stopped UI as S5 opened, Surface Pro 11 (gpu-canonical-store ⑦).
  ///
  /// False once that compile has been through, where it left them
  /// uncompiled too: the plan's run is then what compiles them, and what
  /// says why it cannot — nothing waits for a compile that will not come.
  /// ↩️The engine was asked whether they stood besides (11-10): nothing
  /// makes them stand while a frame would wait but this compile, whose end
  /// says so — with the engine's word turned off no pin moved.
  bool get chainsAreToCome => !_chainsThrough;

  /// The chains made ready off this isolate, which goes on meanwhile —
  /// their kernels compiled, and the engine's pace measured, which their
  /// lens blur and plug-ins cut their work by (rust/src/kernels/composite/
  /// abi.rs `gpu_engine_composite_chains` has why): one compile, however
  /// many ask. ⚠️The executor is freed only once it is done.
  Future<void> compileChains() => _chains ??=
      (debugChainsCompile?.call() ??
              _compiledOff<Void>(_engine, _Bundle.chains, of: _composite))
          .whenComplete(() => _chainsThrough = true);

  /// fx Camera Lens Blur by [lens] over [picture], run apart over what
  /// [read] kept of a chain — a read for a lens ([GpuPlan.chainRead],
  /// `unrounded`, its blur map with it): the chain's rectangle on the
  /// device as the lens in the chain would hand it on — unrounded where a
  /// binding holds it —, told once its last batch is through — or why
  /// not, as [GpuRefused]: an edge none of
  /// the menu's or not the paper's, no plan ran through the read, or the
  /// device failed. Laid against what it read at [mix] (65535 whole), its
  /// effect's own mix — the chain's [GpuPlan.chainMix] after the lens. Waits
  /// for none of it, and nor does the engine's thread
  /// (rust/src/kernels/composite/abi.rs,
  /// `gpu_engine_lens_render_read_unwaited`): it and [read] are its
  /// caller's to keep till it is told. What it made is put by the plans as
  /// it is ([GpuPlan.chainMade]).
  ///
  /// [since] what a run of the same lens over the same picture made, and
  /// the tiles changed under it since: it puts again only what its iris
  /// reaches from them, over what that made (the engine's `LensSince`).
  ///
  /// Once it is [givenUp] no more of it goes to the device, and it is told
  /// as one that failed.
  Future<GpuPluginMade> lensRendered(
    GpuChainRead read,
    (int, int, int, int) picture,
    GpuLens lens, {
    int mix = 65535,
    GpuLensSince? since,
    GpuGivenUp? givenUp,
  }) {
    final over = _engine._its(read)._read;
    // Held through the hand-over (Finalizable), which takes it as it is.
    final made = since?.made;
    final under = made == null
        ? nullptr.cast<rust.PluginMade>()
        : _engine._its(made)._made;
    return GpuPlugin._ranApart(_engine, givenUp, (arena, run, number) {
      final changed = switch (since) {
        null => nullptr.cast<Int32>(),
        (made: _, changed: (:final x0, :final y0, :final columns, :final rows)) =>
          arena<Int32>(4)..asTypedList(4).setAll(0, [x0, y0, columns, rows]),
      };
      return rust.lensRenderReadUnwaited(
        _composite,
        _engine._engine,
        over,
        _rect(arena, picture),
        lens.sides,
        _lensWords(arena, lens),
        lens.linear,
        _rectOrNull(arena, lens.paper?.rect),
        (lens.paper?.edge ?? GpuEdge.black).id,
        mix,
        under,
        changed,
        run.givenUp,
        run.rect,
        run.out,
        GpuPlugin._runs.told,
        number,
      );
    });
  }

  /// Test seam: the compile [compileChains] waits for, in place of the
  /// one off this isolate. A compile that ends in an error is no state
  /// a driver can be put in, and what a frame does once one has is
  /// pinned all the same (🗣️관제 2026-11-11: 「컴파일이 실패한 뒤 … 끝나지
  /// 않는 재시도로 가지 않는지」).
  @visibleForTesting
  static Future<void> Function()? debugChainsCompile;

  Future<void>? _chains;
  bool _chainsThrough = false;

  /// Whether its passes read what a workgroup's tents read of a row once,
  /// into a window the workgroup shares, from here on — off till this says
  /// otherwise. No byte changes either way; a plan's pass with it is
  /// compiled apart the first time one is asked for, the full one standing
  /// in meanwhile (rust/src/kernels/composite, `Composite::window`). Asks
  /// nothing of the engine's thread or the device.
  void readsThroughAWindow(bool windowed) =>
      rust.compositeWindowed(_composite, windowed);

  /// Composites [plan] of [pool]'s tiles over the output [tiles] — canvas
  /// tile columns and rows — with nothing outside the pixels [extent],
  /// [left, top, right, bottom), and submits the work.
  GpuComposited run(
    GpuPool pool,
    GpuPlan plan,
    List<(int, int)> tiles,
    (int, int, int, int) extent,
  ) {
    final out = using((arena) {
      final at = arena<Int32>(_held(2 * tiles.length));
      for (var tile = 0; tile < tiles.length; tile++) {
        at[2 * tile] = tiles[tile].$1;
        at[2 * tile + 1] = tiles[tile].$2;
      }
      return rust.compositeRun(
        _composite,
        _engine._engine,
        _engine._its(pool)._pool,
        _engine._its(plan)._plan,
        at,
        tiles.length,
        _rect(arena, extent),
      );
    });
    _engine._handAtWork();
    if (out == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuComposited._(_engine, out, tiles.length);
  }

  /// Runs [plan]'s chains as a compose of [pool]'s tiles over the pixels
  /// [extent] — [left, top, right, bottom) — runs them first, and
  /// composites nothing of what they put: what a chain reads for the host
  /// is kept ([GpuChainRead]). Submits the work as [GpuScreen.compose]
  /// does, and ends as it does. Nothing is added to [plan] after.
  Future<void> runChains(
    GpuPool pool,
    GpuPlan plan,
    (int, int, int, int) extent,
  ) {
    using(
      (arena) => rust.compositeRunChains(
        _composite,
        _engine._engine,
        _engine._its(pool)._pool,
        _engine._its(plan)._plan,
        _rect(arena, extent),
      ),
    );
    _engine._handAtWork();
    return _engine.done();
  }

  /// Runs the first of [plan]'s chains its hold keeps nothing of yet
  /// ([GpuPlan.chainHeld]), as [runChains] runs them all, and no other —
  /// nothing, where none is left: what it puts is the hold's from here on,
  /// and a compose of [plan] lays it.
  ///
  /// ⚠️No hand waits for it: it goes to the GPU in pieces, and what is handed
  /// over after it goes between them (rust/src/device/behind.rs). Ended by
  /// its own word, not by a [GpuEngine.done] asked after it — and till then
  /// what it reads is written by none.
  Future<void> runAChain(
    GpuPool pool,
    GpuPlan plan,
    (int, int, int, int) extent,
  ) {
    final ended = _engine._toldOnce(
      (told, wait) => using(
        (arena) => rust.compositeRunAChain(
          _composite,
          _engine._engine,
          _engine._its(pool)._pool,
          _engine._its(plan)._plan,
          _rect(arena, extent),
          told,
          wait,
        ),
      ),
    );
    _engine._handAtWork();
    return ended;
  }

  /// Composites [plan] of [pool]'s tiles onto the pixels [rect] of
  /// [target] — [left, top, right, bottom) — leaving the rest of it as it
  /// was, and submits the work, waiting for none of it ([GpuEngine.done]);
  /// returns how many passes it took.
  int show(
    GpuPool pool,
    GpuPlan plan,
    GpuSurface target,
    (int, int, int, int) rect,
  ) {
    final passes = using(
      (arena) => rust.compositeShow(
        _composite,
        _engine._engine,
        _engine._its(pool)._pool,
        _engine._its(plan)._plan,
        _engine._toDrawOn(target, rect),
        _edges(arena, rect),
      ),
    );
    _engine._handAtWork();
    return _checked(passes);
  }

  /// Moves the texels of [target] by [by] — the one at (x, y) to
  /// (x + dx, y + dy) — leaving those the move uncovers as they were, and
  /// submits the work, waiting for none of it ([GpuEngine.done]): what a
  /// screen panned by whole pixels still holds of its frame, put where the
  /// pan takes it before [GpuScreen.showStack] draws the rest (the app's
  /// `EngineStackScreen.show`). It copies through a buffer the engine
  /// keeps while a hand is at work, as a compose's ([GpuEngine.restsAfter]).
  ///
  /// The texels moved are [from]'s where one is named — another target as
  /// large, stored alike, left as it is and holding what it was said to
  /// ([GpuSurface.kept]): the one the frame before was drawn on, where
  /// [target] holds nothing of it (rust/src/kernels/composite/moved.rs).
  void move(GpuSurface target, (int, int) by, {GpuSurface? from}) {
    final (dx, dy) = by;
    // Read, never drawn on: not through [GpuEngine._toDrawOn].
    final read = from == null ? null : _engine._its(from)._texture;
    final drawnOn = _engine._toDrawOn(target, null);
    rust.compositeMove(
      _composite,
      _engine._engine,
      read ?? drawnOn,
      drawnOn,
      dx,
      dy,
    );
    _engine._handAtWork();
  }

  /// Lays [picture] — [pool]'s tiles over a box of canvas tiles as
  /// [GpuPlan.set] takes a set: its top-left column [x0] and row [y0], how
  /// many [columns] and [rows], its [tiles] row by row, null for one with
  /// nothing on it — on the tiles [asks] at [opacity] (65535 whole) in
  /// [mode], under [mask] if any, each result in a fresh slot of [cel] of
  /// [pool], inked: a picture the engine drew landed as a cel's own, with
  /// no wait for the GPU — what nothing compares ([GpuStroke.land]
  /// unasked) —, the engine's turn waited for ([landOnItsWay] waits for
  /// none). As many of [asks], the first, as [pool] has room for.
  List<GpuLanded> land(
    GpuPool pool,
    int cel,
    ({int x0, int y0, int columns, int rows, List<GpuTile?> tiles}) picture,
    List<GpuTileAsk> asks, {
    int opacity = 65535,
    required int mode,
    GpuMask? mask,
  }) => _landed(
    asks,
    (arena, coordinates, under, places, changes, inks) => rust.tilesLand(
      _engine._engine,
      _composite,
      _engine._its(pool)._pool,
      cel,
      picture.x0,
      picture.y0,
      picture.columns,
      picture.rows,
      _tileWords(arena, picture.columns, picture.rows, picture.tiles),
      coordinates,
      under,
      asks.length,
      opacity,
      mode,
      mask == null ? nullptr : _engine._its(mask)._mask,
      places,
      changes,
      inks,
    ),
  );

  /// [land] with no wait for the engine's turn, as [GpuStroke.landOnItsWay]
  /// is to a stroke's: the slots are given here, and [picture] laid in them
  /// on the engine's thread, read as it lies now — its tiles may be let go
  /// at once (rust/src/kernels/dab/abi.rs,
  /// `gpu_engine_tiles_land_unwaited`, has why) — under [mask]'s bytes, a
  /// byte a pixel row after row as a [GpuMask] is made of, which would wait
  /// for that turn itself. [unput] is called where it was not put.
  List<GpuLanded> landOnItsWay(
    GpuPool pool,
    int cel,
    ({int x0, int y0, int columns, int rows, List<GpuTile?> tiles}) picture,
    List<GpuTileAsk> asks, {
    int opacity = 65535,
    required int mode,
    ({Uint8List bytes, int left, int top, int width, int height})? mask,
    required void Function() unput,
  }) => _landed(
    asks,
    (arena, coordinates, under, places, changes, inks) =>
        _putsOnTheirWay.handing(
          unput,
          (number) => rust.tilesLandUnwaited(
            _engine._engine,
            _composite,
            _engine._its(pool)._pool,
            cel,
            picture.x0,
            picture.y0,
            picture.columns,
            picture.rows,
            _tileWords(arena, picture.columns, picture.rows, picture.tiles),
            coordinates,
            under,
            asks.length,
            opacity,
            mode,
            mask == null ? nullptr : _bytes(arena, mask.bytes),
            mask?.left ?? 0,
            mask?.top ?? 0,
            mask?.width ?? 0,
            mask?.height ?? 0,
            places,
            changes,
            inks,
            _putsOnTheirWay.told,
            number,
          ),
        ),
  );

  /// Frees the executor; before its engine is closed.
  void free() => rust.compositeFree(_given.letGo());
}

/// [rect] — [left, top, right, bottom) of a target's pixels — as four
/// unsigned words of [arena]'s.
Pointer<Uint32> _edges(Arena arena, (int, int, int, int) rect) {
  final (left, top, right, bottom) = rect;
  return arena<Uint32>(4)..asTypedList(4).setAll(0, [left, top, right, bottom]);
}

/// A view's sheets (rust/src/kernels/composite/shown.rs): for each run of
/// the screens it shows one over another through one camera, their
/// composite kept at the world's pixels, laid again where
/// what they hold changed — what [GpuScreen.showStack] draws the view's
/// shows from, by the GPU's own filter, handed them from its first show to
/// its last.
///
/// 🗣️유저 2026-12-13 (card the-galaxy-tab-canvas-went-slow-on-build-1095-Q18,
/// 「합성본 한 장을 GPU 필터로 줄이기(구조)」): 🔬on the Galaxy Tab S9 a show
/// went 25–47 ms to 7 ms, an O.L's 47–97 to 11–15 — read between halvings
/// under 50% then, which R1's tent over the sheet's own texels took the
/// place of that day (sheet.rs has why). ⚠️What it costs: the world's
/// pixels once more for each run of screens a view shows at once
/// ([bytes]).
class GpuSheets implements _OfAnEngine {
  /// None yet, for the shows of a view on [_engine].
  GpuSheets(this._engine)
    : _given = _Held(rust.shownNew(_engine._engine), "a view's sheets") {
    _unfreed.add(this);
  }

  @override
  final GpuEngine _engine;

  /// The engine's sheets, for each show handed them; refused by name once
  /// they are [free]d ([_Held]).
  Pointer<rust.ShownSheets> get _sheets => _given.ofIt;
  final _Held<rust.ShownSheets> _given;

  /// The bytes its sheets keep on the GPU, as the last show handed them
  /// left them.
  int get bytes => rust.shownBytes(_sheets);

  /// The bytes of every view's sheets not freed ([bytes]): what the memory
  /// census weighs them by.
  static int get liveBytes {
    var bytes = 0;
    for (final sheets in _unfreed) {
      bytes += sheets.bytes;
    }
    return bytes;
  }

  static final _unfreed = <GpuSheets>{};

  /// How many views' sheets are not freed: what each test asks as it ends
  /// (test/flutter_test_config.dart) — a view's sheets hold the tiles they
  /// were laid from.
  @visibleForTesting
  static int get debugLive => _unfreed.length;

  /// Frees the sheets, waiting for none of the shows handed them ahead,
  /// which still read them: the engine lets go of them behind those.
  void free() {
    _unfreed.remove(this);
    rust.shownFree(_given.letGo());
  }
}

/// A screen of the engine's own beneath the app's window
/// (rust/src/platform/under.rs): a picture shown on it is seen from the
/// compositor's next frame on, in no frame of Flutter's — wherever Flutter
/// lays nothing over it.
class GpuUnder implements _OfAnEngine {
  /// One on [_engine], showing nothing yet. ⛔Refused where the platform has
  /// none or the app shows no window ([GpuRefused]).
  GpuUnder(this._engine) : _given = _Held(_made(_engine), _name) {
    _unfreed.add(this);
  }

  static Pointer<rust.Under> _made(GpuEngine engine) {
    final made = rust.underNew(engine._engine);
    if (made == nullptr) {
      throw GpuRefused(_lastError());
    }
    return made;
  }

  static const String _name = 'a screen beneath the window';

  @override
  final GpuEngine _engine;

  final _Held<rust.Under> _given;

  static final _unfreed = <GpuUnder>{};

  /// How many are not freed: what the tests that show the app's window ask
  /// as they end — in any other none can be made.
  @visibleForTesting
  static int get debugLive => _unfreed.length;

  /// [picture] seen on it, its corner at ([x], [y]) of the window's own
  /// pixels: as it stands once what was handed over before has drawn it, so
  /// it may be drawn on again where the compositor reads it no more
  /// ([GpuSurface.unreadBeneath]). Waited for by none; a failure is told by
  /// the next [GpuEngine.done].
  ///
  /// Nothing is seen through it: nothing Flutter draws lies beneath the
  /// window, so the floor the picture lies on is drawn with it.
  ///
  /// [marked], the spot read last ([reads]) is a little off, check by check:
  /// as no eye tells it from the picture, and [look] does.
  void show(GpuSurface picture, int x, int y, {bool marked = false}) =>
      rust.underShow(
        _engine._engine,
        _given.ofIt,
        _engine._its(picture)._surface,
        x,
        y,
        marked,
      );

  /// How many surfaces more than a screen in the app's own frames one seen
  /// here is drawn on by turns: the compositor holds what it is handed — and
  /// none, where that is a copy.
  static final int surfacesMore = rust.underSurfacesMore();

  /// The side of the spot the window is looked through at, in texels.
  static final int spotSide = rust.underSpotSide();

  /// Whether the spot of [picture] with its corner on the texel ([x], [y])
  /// was read, for it to be [show]n marked: false where it is not whole on
  /// it.
  Future<bool> reads(GpuSurface picture, int x, int y) => _asked(
    (told, number) => rust.underReads(
      _engine._engine,
      _given.ofIt,
      _engine._its(picture)._surface,
      x,
      y,
      told,
      number,
    ),
  );

  /// Whether the app's window shows the spot [show]n marked, read off this
  /// app's own window as the compositor has it — false as well where
  /// something of the app's lies over it.
  Future<bool> look() => _asked(
    (told, number) =>
        rust.underLook(_engine._engine, _given.ofIt, told, number),
  );

  static Future<bool> _asked(
    void Function(
      Pointer<NativeFunction<Void Function(Uint64, Bool)>> told,
      int number,
    )
    ask,
  ) {
    final came = Completer<bool>();
    ask(_asks.told, _asks.kept(came));
    return came.future;
  }

  /// What was asked and not told yet ([reads], [look]).
  static final _asks = _Told<Completer<bool>>(
    (_, came, so) => came.complete(so),
  );

  /// A small picture over what is shown on it, seen nowhere yet. ⛔Refused
  /// where the platform lays none there ([GpuRefused]).
  GpuOver over() => GpuOver._(this);

  /// Frees it, behind what it was shown before.
  void free() {
    _unfreed.remove(this);
    rust.underFree(_given.letGo());
  }
}

/// A small picture over the one a [GpuUnder] shows, seen where that is
/// (rust/src/platform/under.rs, `gpu_engine_under_over`): moved by itself,
/// nothing drawn for it and in no frame of Flutter's.
class GpuOver implements _OfAnEngine {
  GpuOver._(GpuUnder under)
    : _engine = under._engine,
      _given = _Held(_made(under), _name) {
    _unfreed.add(this);
  }

  static Pointer<rust.Over> _made(GpuUnder under) {
    final made = rust.underOver(under._engine._engine, under._given.ofIt);
    if (made == nullptr) {
      throw GpuRefused(_lastError());
    }
    return made;
  }

  static const String _name = 'a picture over the one beneath the window';

  @override
  final GpuEngine _engine;

  final _Held<rust.Over> _given;

  static final _unfreed = <GpuOver>{};

  /// How many are not freed ([GpuUnder.debugLive]).
  @visibleForTesting
  static int get debugLive => _unfreed.length;

  /// [texels] — [width] by [height] of them, four bytes each, their colours
  /// times their alpha — is the picture from here on, wherever it stands.
  /// Waited for by none; a failure is told by the next [GpuEngine.done].
  void lays(Uint8List texels, int width, int height) {
    if (texels.length != width * height * 4 || texels.isEmpty) {
      throw ArgumentError.value(
        texels.length,
        'texels',
        'the bytes of a picture $width by $height',
      );
    }
    rust.overLays(
      _engine._engine,
      _given.ofIt,
      texels.address,
      width,
      height,
    );
  }

  /// Its corner at ([x], [y]) of the window's own pixels, from the
  /// compositor's next frame on. Whether the compositor took it.
  bool stands(int x, int y) => rust.overStands(_given.ofIt, x, y);

  /// It is seen no more, till it [stands] somewhere again. Whether the
  /// compositor took it.
  bool goes() => rust.overGoes(_given.ofIt);

  /// Frees it, behind what it was laid before.
  void free() {
    _unfreed.remove(this);
    rust.overFree(_given.letGo());
  }
}

/// A canvas's screen (rust/src/kernels/composite/screen.rs): the canvas's
/// composite kept at its own pixels, made again where it changed
/// ([compose]), and shown through the camera ([show]) — a pan or a zoom
/// shows what is kept, the canvas's pixels magnified, so what is shown
/// while working is the result (gpu-canonical-store ④⑤).
class GpuScreen implements _OfAnEngine {
  /// The screen of a canvas's composite over the pixels [extent] — [left,
  /// top, right, bottom): the page and what lies past it — on
  /// [composite]'s engine, shown on Blend's radius [radiusFloor] at least,
  /// nothing composed on it yet.
  factory GpuScreen(
    GpuComposite composite,
    (int, int, int, int) extent, {
    double radiusFloor = 1,
  }) {
    final screen = using(
      (arena) => rust.screenNew(
        composite._engine._engine,
        _rect(arena, extent),
        radiusFloor,
      ),
    );
    if (screen == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuScreen._(composite, screen);
  }

  GpuScreen._(this._composite, Pointer<rust.Screen> screen)
    : _given = _Held(screen, 'a screen'),
      _serial = _made++ {
    _unfreed[_serial] = debugNoteWhereMade ? StackTrace.current : null;
  }

  final int _serial;
  final GpuComposite _composite;

  /// The engine's screen, for each ask of it — here, and of a job that
  /// names it as its film ([composeOver]) —; refused by name once it is
  /// [free]d ([_Held]).
  Pointer<rust.Screen> get _screen => _given.ofIt;
  final _Held<rust.Screen> _given;

  @override
  GpuEngine get _engine => _composite._engine;

  /// Composites [plan] of [pool]'s tiles onto the kept canvas over its
  /// tiles that meet the pixels [changed] — [left, top, right, bottom); the
  /// whole canvas the first time — and submits the work: on the engine's
  /// thread, this isolate waiting for none of it. Ends once the GPU has
  /// finished it, or fails by the [GpuRefused] that names why it did not
  /// ([GpuEngine.done], asked as it is handed over). The tiles [changed]
  /// meets none of are kept as they were: where the composite changed is
  /// the caller's to say. Nothing is added to [plan] after.
  ///
  /// 🚨★★THE UI'S THREAD WAITS FOR NO COMPOSE (the-ui-thread-never-enters-
  /// the-driver B1-a, 2026-11-15): 🔬S5_BA cut 352, main PC, the first fill
  /// and a band baked meanwhile — 5 of 437 composes past 16 ms, 73 ms the
  /// longest, a frame moved under a bake 79 ms; the screen's and the
  /// bake's composes alike (rust/src/device.rs, `Engine::posted`).
  Future<void> compose(
    GpuPool pool,
    GpuPlan plan,
    (int, int, int, int) changed,
  ) {
    using(
      (arena) => rust.screenCompose(
        _screen,
        _engine._its(_composite)._composite,
        _engine._engine,
        _engine._its(pool)._pool,
        _engine._its(plan)._plan,
        _rect(arena, changed),
      ),
    );
    _engine._handAtWork();
    return _engine.done();
  }

  /// [compose] onto a canvas nothing is composed on yet, but over its tiles
  /// that meet the pixels [fresh] alone — [left, top, right, bottom) —:
  /// every other tile [film]'s canvas keeps is copied from it as it is.
  /// Over a film nothing is composed on, the whole canvas.
  Future<void> composeOver(
    GpuScreen film,
    GpuPool pool,
    GpuPlan plan,
    (int, int, int, int) fresh,
  ) {
    using(
      (arena) => rust.screenComposeOver(
        _screen,
        _engine._its(film)._screen,
        _engine._its(_composite)._composite,
        _engine._engine,
        _engine._its(pool)._pool,
        _engine._its(plan)._plan,
        _rect(arena, fresh),
      ),
    );
    _engine._handAtWork();
    return _engine.done();
  }

  /// Shows [steps] — screens' canvases, each through its own camera, and
  /// what is laid with them — onto the boxes [rects] of [target]'s pixels —
  /// [left, top, right, bottom) each, ⛔NONE OVER ANOTHER: a step is laid on
  /// every one of them before the next is —, bottom to top, as one picture,
  /// by [composite], [over] over all of it, leaving the rest of it as it
  /// was, and submits the work as [compose] does. Each camera is a screen pixel to its canvas's, sampled by its
  /// step's sampling: the one composite at every scale (F-610-Q4, 유저
  /// 2026-11-19 — the engine's `show_screens` has what a far reduction
  /// costs). ↩️A screen's show took the display's scale too till then, for
  /// the halving stage it read under 1/16.
  ///
  /// 🚨WHY IT DID NOT SHOW IS THE NEXT [GpuEngine.done]'S of this isolate
  /// — the one its frame is put up by (`ScreenTexture.present`), asked in
  /// the turn the frame is drawn: a done asked after another body handed
  /// over in between would answer for that one's too.
  ///
  /// 🗣️유저 (card a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에
  /// 섞어 그린다(근본)」 — the two cuts of an O.L are mixed on one target,
  /// each from its one kept picture, as an export mixes them (the engine's
  /// `show_screens` has what showing each on a texture of its own cost).
  ///
  /// Drawn from [sheets] where a view hands its own — laid again first
  /// where its screens changed since its last show ([GpuSheets]) —; by the
  /// walk over the screens' tiles where it hands none: a show of one frame
  /// keeps nothing for the next.
  static void showStack(
    GpuComposite composite,
    GpuSurface target,
    List<GpuShowStep> steps, {
    required List<(int, int, int, int)> rects,
    GpuSheets? sheets,
    GpuLines? over,
  }) {
    if (rects.isEmpty) {
      return;
    }
    final engine = composite._engine;
    var drawnOn = nullptr.cast<rust.Texture>();
    for (final rect in rects) {
      drawnOn = engine._toDrawOn(target, rect);
    }
    final shown = _spelt(steps);
    using((arena) {
      final (words: lineWords, :turns) = over == null
          ? (words: nullptr, turns: nullptr)
          : over._in(arena);
      rust.screenShowStack(
        _pointersTo(arena, engine, shown.screens),
        shown.screens.length,
        engine._its(composite)._composite,
        engine._engine,
        _words(arena, shown.words),
        shown.words.length,
        _doubles(arena, shown.cameras),
        shown.cameras.length ~/ 6,
        drawnOn,
        _words(arena, [
          for (final (left, top, right, bottom) in rects) ...[
            left,
            top,
            right,
            bottom,
          ],
        ]),
        rects.length,
        sheets == null ? nullptr : engine._its(sheets)._sheets,
        lineWords,
        over == null ? 0 : _lineHead + over.each.length,
        turns,
        over?.turnCount ?? 0,
      );
    });
    // A buffer opened is kept for the next show as a compose's are, till
    // the hand rests (rust/src/kernels/composite/spares.rs) — drawn from
    // [sheets], what it is drawn through; by the walk, what it runs in.
    if (steps.any((step) => step is GpuShowOpen)) {
      engine._handAtWork();
    }
  }

  /// Composites what a show of [steps] shows ([showStack]) onto the kept
  /// canvas over its tiles that meet the pixels [changed] — the whole canvas
  /// the first time —: what that show puts on a target's texels are this
  /// canvas's pixels, for a camera of its own to show. None of its screens
  /// is this one. Submits the work, and ends or fails, as [compose] does.
  Future<void> composeShown(
    List<GpuShowStep> steps,
    (int, int, int, int) changed,
  ) {
    final shown = _spelt(steps);
    using(
      (arena) => rust.screenComposeShown(
        _screen,
        _pointersTo(arena, _engine, shown.screens),
        shown.screens.length,
        _engine._its(_composite)._composite,
        _engine._engine,
        _words(arena, shown.words),
        shown.words.length,
        _doubles(arena, shown.cameras),
        shown.cameras.length ~/ 6,
        _rect(arena, changed),
      ),
    );
    _engine._handAtWork();
    return _engine.done();
  }

  /// [screens], each of [engine]'s, as the C ABI takes them.
  static Pointer<Pointer<rust.Screen>> _pointersTo(
    Arena arena,
    GpuEngine engine,
    List<GpuScreen> screens,
  ) {
    final pointers = arena<Pointer<rust.Screen>>(_held(screens.length));
    for (final (at, screen) in screens.indexed) {
      pointers[at] = engine._its(screen)._screen;
    }
    return pointers;
  }

  /// [steps] as the C ABI spells them (rust/src/kernels/composite/abi.rs,
  /// `gpu_engine_screen_show_stack`): the screens they name, their words and
  /// their cameras.
  static ({List<GpuScreen> screens, List<int> words, List<double> cameras})
  _spelt(List<GpuShowStep> steps) {
    final screens = <GpuScreen>[];
    final words = <int>[];
    final cameras = <double>[];
    for (final step in steps) {
      if (step case GpuShowScreen(:final inverse) when inverse.length != 6) {
        throw ArgumentError('an inverse of ${inverse.length}, not 6');
      }
      words.addAll(switch (step) {
        GpuShowScreen(
          :final screen,
          :final sampling,
          :final opacity,
          :final piece,
        ) =>
          [
            if (piece == null) 0 else 8,
            _placeIn(screens, screen),
            sampling.id,
            opacity,
            if (piece case (final left, final top, final right, final bottom))
              ...[left, top, right, bottom],
          ],
        GpuShowOpen() => const [1],
        GpuShowClose(:final opacity) => [2, opacity],
        GpuShowQuad(
          :final corners,
          paint: GpuQuadPaint(:final light, cell: null),
        ) =>
          [4, light, ..._cornerWords(corners)],
        GpuShowQuad(
          :final corners,
          paint: GpuQuadPaint(
            :final light,
            :final dark,
            :final cell?,
            origin: (final x, final y),
          ),
        ) =>
          [
            5,
            light,
            dark,
            _q8(cell),
            _q8(x),
            _q8(y),
            ..._cornerWords(corners),
          ],
        GpuShowWithin(:final corners) => [6, ..._cornerWords(corners)],
        GpuShowAllBut(:final corners, :final colour) => [
          7,
          colour,
          ..._cornerWords(corners),
        ],
      });
      if (step is GpuShowScreen) {
        cameras.addAll(step.inverse);
      }
    }
    return (screens: screens, words: words, cameras: cameras);
  }

  /// Where [screen] is among [screens], the C ABI's place of it — put
  /// after the others where it is none of them yet: a screen is named
  /// once, however many rows show it.
  static int _placeIn(List<GpuScreen> screens, GpuScreen screen) {
    final at = screens.indexOf(screen);
    if (at >= 0) {
      return at;
    }
    screens.add(screen);
    return screens.length - 1;
  }

  /// The bytes the screen keeps on the GPU — its canvas's: what a budget
  /// and the memory census weigh it by. As of the last of its verbs the
  /// engine has run: one handed over is counted by the time its done is
  /// told ([compose]).
  ///
  /// EACH TILE AS IT LIES (F-610, 2026-11-21): folded at a rest of the
  /// engine's ([GpuEngine.restsAfter]), a tile weighs what the engine
  /// keeps made for it from there on, and the screen is told so by the
  /// engine once that rest's folds are through — with no verb of its own:
  /// a playback's picture nobody composes again reads lighter after the
  /// rest. ↩️A tile's bytes whole for each till then, whatever it lay as:
  /// the memory tab's 「프레임 이미지」 row and the playback's line read
  /// several times what the GPU kept.
  ///
  /// The tiles it MADE, of those it holds (F-610, 유저 2026-11-18 「같은
  /// 타일은 한 벌만」): a tile another screen made of the same input — a
  /// cut's paper, a row no frame of it changes — is held, not made, and is
  /// that screen's to weigh; nobody's once that one is let go
  /// ([GpuEngine.unownedPictureBytes]).
  int get bytes => rust.screenBytes(_screen);

  /// The box round the pixels — [left, top, right, bottom) — where this
  /// screen shows otherwise than [other], each as a [show] handed over now
  /// reads it: the tiles each holds at another slot of the engine's
  /// pictures, empty where none. A slot is one tile's while it is held,
  /// and a tile made again takes one of its own, so a tile both hold at
  /// one slot is the same bytes. Null where the engine does not tell it at
  /// once: a [compose] of either handed over and not yet through, either
  /// laid this moment, nothing composed on one, or the two over other
  /// pixels. Waits for nothing.
  (int, int, int, int)? apartFrom(GpuScreen other) => using((arena) {
    final apart = arena<Int32>(4);
    if (!rust.screensApart(_screen, _engine._its(other)._screen, apart)) {
      return null;
    }
    return (apart[0], apart[1], apart[2], apart[3]);
  });

  /// The bytes of every screen's canvas the engine keeps: each screen's
  /// [bytes], counted off as its [free] returns.
  static int get liveBytes => rust.keptBytes();

  /// Frees the screen; before its executor is. Waits for none of the verbs
  /// handed over ahead of it, which still read it ([compose], [show]): the
  /// engine lets go of it behind them, and its pictures' slots go back to
  /// the pool there — [GpuEngine.idlePictureBytes] counts them by a
  /// [GpuEngine.done] asked after this.
  void free() {
    rust.screenFree(_given.letGo());
    _unfreed.remove(_serial);
  }

  static int _made = 0;

  /// Each screen made and not freed, by the serial it was made at — with
  /// where it was made while [debugNoteWhereMade].
  static final _unfreed = <int, StackTrace?>{};

  /// Whether a screen notes where it was made, for [debugUnfreedSince].
  static bool debugNoteWhereMade = false;

  /// How many screens were made: the serial the next one is made at.
  static int get debugMade => _made;

  /// The screens made at [serial] or after and not freed — where each was
  /// made, or null where [debugNoteWhereMade] was off: what each test asks
  /// as it ends of those it made (test/flutter_test_config.dart). Counted
  /// here, not read off the engine's [liveBytes] — those are counted once a
  /// compose lands, so a screen whose compose a test left in flight read as
  /// none or one by when the engine got to it. ↩️A count of all the
  /// unfreed till the baseline of 2026-11-24: a test that freed one an
  /// earlier test made read as -1, red for the earlier one's.
  ///
  /// 🔬Card the-prerender-scheduler-rests-a-tile-late-on-ci (2026-11-24):
  /// a storyboard cell's picture (frame_shots.dart, `frameOnTheEngine`)
  /// made its screen and frees it after the compose's answer; a widget
  /// test ended first, its fake clock's zone ran no more, and the screen
  /// stayed for the process — its tiles counted by every picture store a
  /// later file of the bundle made.
  static List<StackTrace?> debugUnfreedSince(int serial) => [
    for (final MapEntry(:key, :value) in _unfreed.entries)
      if (key >= serial) value,
  ];
}

/// A quadrilateral's four corners in order, either way round, each (x, y)
/// in a target's texels: a convex one, as the engine takes it
/// (rust/src/kernels/composite/mod.rs, `Outline`).
typedef GpuCorners = (
  (double, double),
  (double, double),
  (double, double),
  (double, double),
);

/// [pixels] on Q.8 — 1/256 of a texel —, as the engine takes a corner, a
/// cell and an origin; refused past what an i32 holds.
int _q8(double pixels) {
  final q8 = (pixels * 256).round();
  if (q8 < -(1 << 31) || q8 >= 1 << 31) {
    throw ArgumentError('$pixels px is past what Q.8 holds');
  }
  return q8;
}

/// [corners] as the C ABI's eight words: x then y of each, on Q.8.
List<int> _cornerWords(GpuCorners corners) {
  final (a, b, c, d) = corners;
  return [
    for (final (x, y) in [a, b, c, d]) ...[_q8(x), _q8(y)],
  ];
}

/// One step of a show of screens onto one target ([GpuScreen.showStack]),
/// bottom to top, on the target's texels — the engine's `ShowStep`
/// (rust/src/kernels/composite/screen.rs).
sealed class GpuShowStep {
  const GpuShowStep();
}

/// [screen]'s canvas through the camera [inverse] — a target texel to the
/// canvas's pixel, the affine `[a, b, c, d, e, f]` — sampled by
/// [sampling], laid in normal at [opacity] (65535 whole) — of its pixels
/// [piece] alone where one is named, [left, top, right, bottom): read past
/// its edges as its edge pixels are, for a target that shows that much and
/// another beside it that shows the next (the engine's `ShowStep::Piece`).
final class GpuShowScreen extends GpuShowStep {
  const GpuShowScreen(
    this.screen, {
    required this.inverse,
    required this.sampling,
    this.opacity = 65535,
    this.piece,
  });

  final GpuScreen screen;
  final (int, int, int, int)? piece;
  final List<double> inverse;
  final GpuSampling sampling;
  final int opacity;
}

/// Opens a transparent buffer over the one on top.
final class GpuShowOpen extends GpuShowStep {
  const GpuShowOpen();
}

/// Closes the buffer on top onto the one under it, in normal at [opacity]
/// (65535 whole): a cut's picture at its strength in an O.L.
final class GpuShowClose extends GpuShowStep {
  const GpuShowClose({this.opacity = 65535});

  final int opacity;
}


/// Lays [paint] over the quadrilateral [corners] in normal, at the coverage
/// its edges leave each texel — whole inside and none past an upright box
/// of whole texels, a solid's bytes there.
final class GpuShowQuad extends GpuShowStep {
  const GpuShowQuad(this.corners, this.paint);

  final GpuCorners corners;
  final GpuQuadPaint paint;
}

/// What a quadrilateral lays ([GpuShowQuad]):
/// a colour, or a checker of two — the engine's `Paint`
/// (rust/src/kernels/composite/mod.rs).
@immutable
final class GpuQuadPaint {
  /// [colour] — straight, `A<<24 | B<<16 | G<<8 | R`, its alpha its
  /// strength.
  const GpuQuadPaint.colour(int colour)
    : light = colour,
      dark = colour,
      cell = null,
      origin = (0, 0);

  /// [dark] where the cell a texel's centre falls in has an odd column +
  /// row, [light] where even — cells [cell] texels a side, their grid
  /// through [origin]: the app's checker of a plane that shows nothing,
  /// 8 logical pixels a cell from the box's corner
  /// (paper_background.dart `paintAbsentPlane`).
  const GpuQuadPaint.checker({
    required this.light,
    required this.dark,
    required double this.cell,
    required this.origin,
  });

  final int light;
  final int dark;

  /// Null for a colour.
  final double? cell;
  final (double, double) origin;

  @override
  bool operator ==(Object other) =>
      other is GpuQuadPaint &&
      other.light == light &&
      other.dark == dark &&
      other.cell == cell &&
      other.origin == origin;

  @override
  int get hashCode => Object.hash(light, dark, cell, origin);
}

/// Cuts the buffer on top to the quadrilateral [corners]: each texel of it
/// at the coverage [GpuShowQuad] lays at, as a clip path cuts a layer.
final class GpuShowWithin extends GpuShowStep {
  const GpuShowWithin(this.corners);

  final GpuCorners corners;
}

/// [colour] — straight, `A<<24 | B<<16 | G<<8 | R` — over all the target but
/// the quadrilateral [corners]: over each texel by what [GpuShowQuad] of it
/// leaves.
final class GpuShowAllBut extends GpuShowStep {
  const GpuShowAllBut(this.corners, this.colour);

  final GpuCorners corners;
  final int colour;
}

/// How many words a show's lines begin with ([GpuLines._in]): how they look.
const int _lineHead = 6;

/// Lines of one look over all of a show ([GpuScreen.showStack]): each a strip
/// [half] either side of it, light, with dashes along it — the ants of a
/// selection as it is drawn (rust/src/kernels/composite/line.rs).
final class GpuLines {
  GpuLines(
    this.each, {
    required this.half,
    required this.period,
    required this.on,
    required this.from,
    required this.light,
    required this.dark,
  }) : assert(
         each.every((line) => line.length % floatsATurn == 0),
         'a turn is $floatsATurn floats',
       );

  /// The floats of a turn: the corner of the strip one side of the line and
  /// the other, x and y of the target's texels each — [half] and half a
  /// texel off it, for its edge —, and how far along the line it is.
  static const int floatsATurn = 5;

  /// Each line's turns, one after another ([floatsATurn]).
  final List<Float32List> each;

  /// Half as wide as a line is, in texels.
  final double half;

  /// The dashes, in texels along a line: [on] of each [period] — the first
  /// beginning [from] before the line does.
  final double period;
  final double on;
  final double from;

  /// Straight, `A<<24 | B<<16 | G<<8 | R`: the line's colour, and its
  /// dashes'.
  final int light;
  final int dark;

  int get turnCount =>
      each.fold(0, (sum, line) => sum + line.length ~/ floatsATurn);

  /// As the C ABI takes them: [_lineHead] words of how they look and one of
  /// how many turns each line has, and the turns.
  ({Pointer<Uint32> words, Pointer<Float> turns}) _in(Arena arena) {
    final words = arena<Uint32>(_lineHead + each.length);
    words.asTypedList(2).setAll(0, [light, dark]);
    (words + 2).cast<Float>().asTypedList(4).setAll(0, [
      half,
      period,
      on,
      from,
    ]);
    final turns = arena<Float>(_held(turnCount * floatsATurn));
    var at = 0;
    for (final (nth, line) in each.indexed) {
      words[_lineHead + nth] = line.length ~/ floatsATurn;
      turns.asTypedList(turnCount * floatsATurn).setAll(at, line);
      at += line.length;
    }
    return (words: words, turns: turns);
  }
}

/// What a run put: its output tiles' pixels, on the GPU.
class GpuComposited implements _OfAnEngine {
  GpuComposited._(this._engine, Pointer<rust.Composited> composited, this.tiles)
    : _given = _Held(composited, 'a composited');

  @override
  final GpuEngine _engine;
  Pointer<rust.Composited> get _composited => _given.ofIt;
  final _Held<rust.Composited> _given;

  /// How many output tiles it put.
  final int tiles;

  /// Its pixels once the GPU is done — straight RGBA8, tile after tile in
  /// the order asked, each [gpuTileSide] rows of [gpuTileSide].
  Uint8List read() =>
      _compositedPixels(_engine._engine, _composited, tiles, _readWhole);

  /// This run as any isolate reads it — till it is freed.
  GpuCompositedReader get reader => GpuCompositedReader._(
    _engine._engine.address,
    _composited.address,
    tiles,
  );

  void free() => rust.compositedFree(_given.letGo());
}

/// A [GpuComposited] as any isolate reads it: plain numbers, the engine's
/// address and the run's, so it crosses to a worker — where the wait for
/// the GPU is that worker's, not the asker's ([debugWaitsHere]), as a
/// [GpuChainReader]'s is.
final class GpuCompositedReader {
  const GpuCompositedReader._(this._engine, this._composited, this._tiles);

  final int _engine;
  final int _composited;
  final int _tiles;

  /// [GpuComposited.read], asked here — onto the heap, so the isolate that
  /// reads it may hand it on as it ends ([_readWhole] has why). ⚠️Waits for
  /// the GPU.
  Uint8List read() => _compositedPixels(
    Pointer.fromAddress(_engine),
    Pointer.fromAddress(_composited),
    _tiles,
    _readOntoTheHeap,
  );
}

/// The pixels [composited] put over its [tiles] on [engine], once the GPU
/// has made them, kept as [kept] keeps them.
Uint8List _compositedPixels(
  Pointer<rust.Engine> engine,
  Pointer<rust.Composited> composited,
  int tiles,
  _Kept kept,
) {
  final count = rust.compositedBytes(tiles);
  // ⚠️No test reaches the throw: a read fails only where the device does.
  return kept(
        count,
        (bytes) => rust.compositedRead(engine, composited, bytes, count),
      ) ??
      (throw GpuRefused(_lastError()));
}

/// The export's conversions of a frame as the screen shows it, on the GPU
/// before its readback (gpu-export-path ①), each pass compiled where it
/// is first asked. A frame is a [GpuShown] ([shot]); the picture is its
/// width × height from the frame's top-left pixel.
///
/// 🚨NONE OF ITS VERBS WAITS FOR THE ENGINE'S THREAD, so none throws by what
/// the engine refuses: a frame refused is told by what reads it — the
/// readout's rows ([GpuReadout.rows]) — and by [GpuShown.standing], which a
/// maker asks before it hands its frame on (rust/src/kernels/export/abi.rs
/// has why, card the-ui-isolate-still-waits-for-the-gpu-in-places).
class GpuExport implements _OfAnEngine {
  /// The export's passes on [engine], none compiled yet.
  GpuExport(GpuEngine engine)
    : _engine = engine,
      _given = _Held(rust.exportNew(engine._engine), 'an export');

  /// The export's passes on [engine], compiled off this isolate: no
  /// frame's first lay, and no file's first conversion of any kind,
  /// compiles where it is asked (🗣️관제 2026-11-10 18:14,
  /// gpu-canonical-store ⑦).
  static Future<GpuExport> opening(GpuEngine engine) async {
    final export = GpuExport(engine);
    await _compiledOff<Void>(
      engine,
      _Bundle.exportWarm,
      of: engine._its(export)._export,
    );
    return export;
  }

  @override
  final GpuEngine _engine;
  Pointer<rust.Export> get _export => _given.ofIt;
  final _Held<rust.Export> _given;

  /// The engine its frames are made on.
  GpuEngine get engine => _engine;

  /// A [width] × [height] frame this export makes: [ground] — straight
  /// RGBA8, A<<24|B<<16|G<<8|R; an alpha of 0 leaves it clear — and
  /// [laid] over it, bottom up, each its size, refused where one is not: a
  /// frame's last picture made on the engine, which the conversions read as
  /// they read a frame shown, and more can be laid over ([lay]).
  GpuShown stack(
    int width,
    int height, {
    int ground = 0,
    List<GpuLaid> laid = const [],
  }) => using((arena) {
    _engine._handAtWork();
    final frames = arena<Pointer<rust.Shown>>(_held(laid.length));
    final strengths = arena<Uint16>(_held(laid.length));
    for (final (at, (:frame, :strength)) in laid.indexed) {
      frames[at] = _engine._its(frame)._shown;
      strengths[at] = strength;
    }
    return GpuShown._(
      this,
      rust.exportStack(
        _export,
        _engine._engine,
        width,
        height,
        ground,
        frames,
        strengths,
        laid.length,
      ),
      width,
      height,
    );
  });

  /// The picture of [width] × [height] from the top-left pixel of
  /// [surface], a shot's ([GpuEngine.surfaceOfAShot]) — a frame as the
  /// screen shows it, premultiplied — laid over [ground] ([stack]'s): a
  /// frame this export makes, for more to be laid over it and for the
  /// conversions — what the canvas shows is what a file is made of, and
  /// nothing crosses to the CPU before a writer's bytes. Each pixel takes
  /// of the picture what [cover] says, all of it where there is none, and
  /// only within the pixels [within] names ([lay]).
  GpuShown shot(
    GpuSurface surface,
    int width,
    int height, {
    int ground = 0,
    GpuCover? cover,
    (int, int, int, int)? within,
  }) {
    _engine._handAtWork();
    return GpuShown._(
      this,
      using(
        (arena) => rust.exportShot(
          _export,
          _engine._engine,
          _engine._its(surface)._surface,
          width,
          height,
          ground,
          cover == null ? nullptr : _engine._its(cover)._cover,
          _rectOrNull(arena, within),
        ),
      ),
      width,
      height,
    );
  }

  /// [rgba] — [width] × [height] premultiplied pixels, four bytes each,
  /// red first, row after row — on the GPU, to lay over a frame ([lay]):
  /// what the app rasters of what it draws over one.
  GpuShown upload(Uint8List rgba, int width, int height) => GpuShown._(
    this,
    using(
      (arena) => rust.exportUpload(
        _engine._engine,
        _bytes(arena, rgba),
        rgba.length,
        width,
        height,
      ),
    ),
    width,
    height,
  );

  /// [alpha] — a byte for each of [width] × [height] pixels, row after
  /// row — on the GPU as a frame's cover ([lay]): how much of what is laid
  /// each pixel takes.
  GpuCover cover(Uint8List alpha, int width, int height) => GpuCover._(
    _engine,
    using(
      (arena) => rust.exportCover(
        _engine._engine,
        _bytes(arena, alpha),
        alpha.length,
        width,
        height,
      ),
    ),
  );

  /// Lays [source], its top-left at ([x], [y]) of [onto], over [onto] at
  /// [opacity] — 65535 whole, as a plan lays a row — each pixel taking of
  /// it what [cover] says, all of it where there is none, and only within
  /// the pixels [within] names — [left, top, right, bottom) — where it
  /// does; and submits the work. [onto] is a frame [stack] made, refused
  /// from here on where this is ([GpuShown.standing]).
  void lay(
    GpuShown onto,
    GpuShown source, {
    int x = 0,
    int y = 0,
    int opacity = 65535,
    GpuCover? cover,
    (int, int, int, int)? within,
  }) => using(
    (arena) => rust.exportLay(
      _export,
      _engine._engine,
      _engine._its(onto)._shown,
      _engine._its(source)._shown,
      x,
      y,
      opacity,
      cover == null ? nullptr : _engine._its(cover)._cover,
      _rectOrNull(arena, within),
    ),
  );

  /// What [frame] — one [stack] made — holds, to read back: its
  /// premultiplied RGBA, red first, row after row with nothing between.
  GpuReadout read(GpuShown frame) => _readout(
    rust.exportRead(
      _engine._engine,
      _engine._its(frame)._shown,
      frame.width,
      frame.height,
    ),
  );

  /// The picture of [width] × [height] in [frame] as an encoder's NV12
  /// frame of [frameWidth] × [frameHeight], rows [stride] bytes apart —
  /// the writer's frame as it opened its encoder: `frameHeight` Y rows,
  /// then `frameHeight / 2` CbCr rows.
  GpuReadout nv12(
    GpuShown frame,
    int width,
    int height, {
    required int frameWidth,
    required int frameHeight,
    required int stride,
  }) => _readout(
    using((arena) {
      final words = [width, height, frameWidth, frameHeight, stride];
      final shape = arena<Uint32>(5)..asTypedList(5).setAll(0, words);
      return rust.exportNv12(
        _export,
        _engine._engine,
        _engine._its(frame)._shown,
        shape,
      );
    }),
  );

  /// The picture of [width] × [height] in [frame] over [ground] —
  /// B<<16|G<<8|R — three bytes a pixel, row after row with nothing
  /// between; its alpha cut at [cut] where a GIF cuts it (null: its
  /// shades; 0: a GIF with no clear colour).
  GpuReadout overGround(
    GpuShown frame,
    int width,
    int height,
    int ground, {
    int? cut,
  }) => _readout(
    rust.exportOverGround(
      _export,
      _engine._engine,
      _engine._its(frame)._shown,
      width,
      height,
      ground,
      cut ?? -1,
    ),
  );

  /// The pixels of the picture of [width] × [height] in [frame] whose
  /// alpha is under [cut]: pixel i is bit i % 8 of byte i ~/ 8, low bit
  /// first, row after row with nothing between.
  GpuReadout clear(GpuShown frame, int width, int height, int cut) => _readout(
    rust.exportClear(
      _export,
      _engine._engine,
      _engine._its(frame)._shown,
      width,
      height,
      cut,
    ),
  );

  /// Whether every pixel of the picture of [width] × [height] in [frame]
  /// is opaque.
  Future<bool> opaque(GpuShown frame, int width, int height) async {
    final readout = _readout(
      rust.exportOpaque(
        _export,
        _engine._engine,
        _engine._its(frame)._shown,
        width,
        height,
      ),
    );
    final word = await readout.take();
    return ByteData.sublistView(word).getUint32(0, Endian.little) == 255;
  }

  /// The rows of a PNG of the picture of [width] × [height] in [frame],
  /// four bytes a pixel, under their filters: each its filter's byte and
  /// its own, [pngRowBytes] from the last.
  GpuReadout pngRgba(GpuShown frame, int width, int height) => _readout(
    rust.exportPngRgba(
      _export,
      _engine._engine,
      _engine._its(frame)._shown,
      width,
      height,
    ),
  );

  /// The picture of [width] × [height] in [frame] straight — four bytes a
  /// pixel, red first, row after row with nothing between: what a writer
  /// that keeps the alpha takes.
  GpuReadout straight(GpuShown frame, int width, int height) => _readout(
    rust.exportStraight(
      _export,
      _engine._engine,
      _engine._its(frame)._shown,
      width,
      height,
    ),
  );

  /// [pngRgba] of the bytes [source] was put for the same picture, which
  /// stay on the GPU, [pixelBytes] a pixel: three, what [overGround] put;
  /// four, what [read] did — the frame's colour as it keeps it, multiplied
  /// by its alpha.
  GpuReadout pngOf(
    GpuReadout source,
    int width,
    int height, {
    required int pixelBytes,
  }) => _readout(
    rust.exportPngOf(
      _export,
      _engine._engine,
      _engine._its(source)._readout,
      width,
      height,
      pixelBytes,
    ),
  );

  /// [pngRgba] for a PNG of four bytes a pixel, from [rgba] — the picture
  /// of [width] × [height] straight, red first, row after row with nothing
  /// between — copied to the GPU as it is: an animated PNG's frame, whose
  /// alpha a frame's premultiplied colour would not carry back as it was.
  GpuReadout pngStraight(Uint8List rgba, int width, int height) =>
      _readout(
        using(
          (arena) => rust.exportPngStraight(
            _export,
            _engine._engine,
            _bytes(arena, rgba),
            rgba.length,
            width,
            height,
          ),
        ),
      );

  /// Where each of a PNG's filtered rows starts from the last's, for a
  /// picture [width] wide of [pixelBytes] a pixel.
  static int pngRowBytes(int width, int pixelBytes) =>
      rust.exportPngRowBytes(width, pixelBytes);

  /// Where each row of an NV12 frame [width] wide ([nv12]) starts from the
  /// last's, the least the pass takes: the width on whole words, as the
  /// pass writes a word at a time.
  static int nv12RowBytes(int width) => (width + 3) & ~3;

  GpuReadout _readout(Pointer<rust.Readout> readout) {
    _engine._handAtWork();
    return GpuReadout._(_engine, readout);
  }

  /// Frees the passes; before their engine is closed.
  void free() => rust.exportFree(_given.letGo());
}

/// A frame laid in one the export makes ([GpuExport.stack]), at its strength:
/// 65535 whole, as a plan lays a row.
typedef GpuLaid = ({GpuShown frame, int strength});

/// A frame as the screen shows it, on the GPU for the export's conversions
/// ([GpuExport.shot]).
class GpuShown implements _OfAnEngine {
  GpuShown._(this.export, Pointer<rust.Shown> shown, this.width, this.height)
    : _given = _Held(shown, 'a shown frame');

  /// The export that made it: what reads it back, converts it and lays
  /// over it — its own engine's, whichever engine the app has by then.
  ///
  /// 🚨A FRAME IS READ BY THE EXPORT THAT MADE IT (card the-screen-stands-
  /// again-but-the-apps-own-pictures-do-not, 관제 2026-12-01 09:51: 「기다린
  /// 뒤 지금의 엔진을 묻는」 자리를 「가족으로 닫을 것」). ↩️What read a frame
  /// asked the app for its export again, after the wait the frame was made
  /// in: a device gone in between, the app on its next engine, and that
  /// engine's export was handed the last one's frame — refused by name
  /// (`a job on one engine named what another engine made`), twelve
  /// readers of one shape.
  final GpuExport export;

  @override
  GpuEngine get _engine => export._engine;
  Pointer<rust.Shown> get _shown => _given.ofIt;
  final _Held<rust.Shown> _given;

  /// Its size in pixels: what it was made as.
  final int width;
  final int height;

  /// It, laid as it is ([GpuExport.stack]).
  GpuLaid get whole => (frame: this, strength: 65535);

  /// Ends once the engine's thread has made it and laid on it what was
  /// asked till now, and throws by why where any of that was refused. This
  /// isolate waits for none of it, and none of it waits for the GPU.
  ///
  /// 🚨WHO MAKES A FRAME FOR ANOTHER ASKS THIS BEFORE HANDING IT ON: a frame
  /// refused is shot again, left out of its film or kept by nothing where
  /// its maker throws (`frameOnTheEngine`, `RefusedFramesOfARun.past`,
  /// `HeldPictures`), and by the time a writer reads it none of them is
  /// there to hear.
  Future<void> standing() async {
    final ended = Completer<void>();
    rust.exportStandsThen(
      _engine._engine,
      _shown,
      _stands.told,
      _stands.kept(ended),
    );
    await ended.future;
    if (!rust.exportStands(_shown)) {
      throw GpuRefused(_lastError());
    }
  }

  static final _stands = _Told<Completer<void>>(
    (_, ended, _) => ended.complete(),
  );

  /// Frees it; before its engine is closed.
  void free() => rust.exportShownFree(_given.letGo());
}

/// How much of what is laid each pixel of a frame takes, on the GPU
/// ([GpuExport.cover]).
class GpuCover implements _OfAnEngine {
  GpuCover._(this._engine, Pointer<rust.Cover> cover)
    : _given = _Held(cover, 'a cover');

  @override
  final GpuEngine _engine;
  Pointer<rust.Cover> get _cover => _given.ofIt;
  final _Held<rust.Cover> _given;

  /// Frees the cover; before its engine is closed.
  void free() => rust.exportCoverFree(_given.letGo());
}

/// What a conversion put: on the GPU until it is mapped, then copied row
/// by row straight into wherever its writer takes it.
///
/// 🚨THERE IS NO WAY TO ITS BYTES THAT WAITS FOR THE GPU HERE: each read
/// is told once a thread of the engine's has waited ([mapping]). ↩️Till
/// 2026-12-28 a read mapped where it was asked, and every one of an
/// export's and a panel's but an animated PNG's stood the app's isolate:
/// 🔬11 ms a picture of 1920 × 1080 on Surface, eight of them at each
/// press of the export window's Image tab (card the-export-windows-image-
/// tab-stands-the-app-a-third-of-a-second; 🗣️유저: 「멈칫은 최대한
/// 근본적으로 해결되면 좋겠어」).
class GpuReadout implements _OfAnEngine {
  GpuReadout._(this._engine, Pointer<rust.Readout> readout)
    : _given = _Held(readout, 'a readout');

  @override
  final GpuEngine _engine;
  Pointer<rust.Readout> get _readout => _given.ofIt;
  final _Held<rust.Readout> _given;

  /// The bytes of the buffer every readout was made of, made and not yet
  /// freed: counted by the engine where it makes and frees them. A readout
  /// is one read's — none stays counted past it.
  static int get liveBytes => rust.readoutLiveBytes();

  /// The bytes of it its writer takes.
  int get bytes => rust.readoutBytes(_readout);

  /// All the bytes of it its writer takes, mapped and copied out as they
  /// lie.
  Future<Uint8List> copy() =>
      copyRows(stride: bytes, rowBytes: bytes, rows: 1);

  /// [rows] rows of [rowBytes] — the first at its start, each [stride]
  /// from the last — mapped and copied out one after another with nothing
  /// between: a PNG's filtered rows without the filling that starts each
  /// on a word ([GpuExport.pngRowBytes]).
  ///
  /// Copied straight to where the list keeps them ([_readWhole]). ↩️Into a
  /// stage zeroed first and out of it again till 2026-12-28: 🔬14.5 ms a
  /// frame of 2340 × 1654 on Surface where the copy itself is 3.4 (card
  /// the-export-windows-image-tab-stands-the-app-a-third-of-a-second).
  Future<Uint8List> copyRows({
    required int stride,
    required int rowBytes,
    required int rows,
  }) async => (await mapped()).copyRows(
    stride: stride,
    rowBytes: rowBytes,
    rows: rows,
  );

  /// Where its bytes lie, once they are mapped ([mapping]): for a worker to
  /// copy out what it presses, this isolate copying none of it — while the
  /// readout is not freed.
  Future<GpuMapped> mapped() async {
    await mapping();
    return GpuMapped._(_readout.address, bytes);
  }

  /// What [work] makes of its bytes, handed where they lie ([mapped]) — and
  /// the readout freed once it has, or once it could not.
  Future<T> lent<T>(Future<T> Function(GpuMapped mapped) work) async {
    try {
      return await work(await mapped());
    } finally {
      free();
    }
  }

  /// [copy], and the readout freed: what a writer takes of one it reads
  /// once.
  Future<Uint8List> take() async {
    try {
      return await copy();
    } finally {
      free();
    }
  }

  /// The rows of a PNG [width] × [height] of [pixelBytes] a pixel that a
  /// filter pass put ([GpuExport.pngRgba], [GpuExport.pngOf],
  /// [GpuExport.pngStraight]) — each its filter's byte and its own, one
  /// after another without the filling that starts each on a word
  /// ([GpuExport.pngRowBytes]) — and the readout freed: what a writer
  /// deflates.
  Future<Uint8List> takePngRows(
    int width,
    int height,
    int pixelBytes,
  ) async {
    try {
      return (await mapped()).copyPngRows(width, height, pixelBytes);
    } finally {
      free();
    }
  }

  /// Maps its bytes — once: a second call finds them mapped — with no
  /// wait on this isolate, which goes on meanwhile: the engine's thread
  /// waits for the GPU, and this ends once it has
  /// (rust/src/kernels/export/abi.rs, `gpu_engine_readout_map_then`).
  /// ⚠️It ends the same where the wait was refused — [rows] then throws
  /// by why. Nothing else is asked of it, nor is it freed, till this has
  /// ended.
  Future<void> mapping() {
    debugBeforeMapping?.call();
    _engine._handAtWork();
    final ended = Completer<void>();
    rust.readoutMapThen(
      _engine._engine,
      _readout,
      _maps.told,
      _maps.kept(ended),
    );
    return ended.future;
  }

  /// The waits on their way ([mapping]), and how a thread of the engine's
  /// tells this isolate one has ended — mapped or not alike: [rows] says
  /// which.
  static final _maps = _Told<Completer<void>>(
    (_, ended, _) => ended.complete(),
  );

  /// Test seam: called before a thread of the engine's is handed the wait
  /// ([mapping], [GpuPool.readingOut]) — how a test has the device go
  /// while a copy is on its way.
  @visibleForTesting
  static void Function()? debugBeforeMapping;

  /// Where its bytes lie, one after another, once it is mapped: for what
  /// copies them itself — a movie's encoder — while this is not freed. One
  /// whose wait was refused ([mapping]) throws by why.
  Pointer<Uint8> get lies {
    final at = rust.readoutLies(_readout);
    return at == nullptr ? throw GpuRefused(_lastError()) : at;
  }

  /// Copies [rows] rows of [rowBytes] — the first at [offset], each
  /// [stride] from the last — into [dst], each [dstStride] from the last.
  /// It is mapped, and the rows end within its [bytes]; one whose wait was
  /// refused ([mapping]) throws by why.
  void rows(
    Pointer<Uint8> dst, {
    required int offset,
    required int stride,
    required int rowBytes,
    required int rows,
    required int dstStride,
  }) {
    final copied = rust.readoutRows(
      _readout,
      offset,
      stride,
      rowBytes,
      rows,
      dst,
      dstStride,
    );
    if (!copied) {
      throw GpuRefused(_lastError());
    }
  }

  void free() => rust.readoutFree(_given.letGo());
}

/// The bytes of a [GpuReadout] that is mapped ([GpuReadout.mapped]), as any
/// isolate copies them out: a worker is handed this and no pixels, and
/// copies what it presses for itself.
///
/// 🔬A frame of 2340 × 1654 on its way to its PNG's worker was copied twice
/// by the isolate the window is drawn on — out of the engine 3.6 ms, into
/// the message 4.5 — and its next frame waited out both (card
/// an-exports-frames-take-the-gpus-memory-anew-each, the Surface, release,
/// 2026-12-30).
///
/// ⚠️Good while its readout is not freed: who hands one over keeps the
/// readout till what it was handed to is done with it ([GpuReadout.lent]).
final class GpuMapped {
  const GpuMapped._(this._address, this.bytes);

  final int _address;

  /// The bytes its writer takes ([GpuReadout.bytes]).
  final int bytes;

  /// Test seam: how many times this isolate has copied one out.
  @visibleForTesting
  static int debugCopied = 0;

  /// All of them, as they lie ([GpuReadout.copy]).
  Uint8List copy() => copyRows(stride: bytes, rowBytes: bytes, rows: 1);

  /// The rows of a PNG, one after another ([GpuReadout.takePngRows]).
  Uint8List copyPngRows(int width, int height, int pixelBytes) => copyRows(
    stride: GpuExport.pngRowBytes(width, pixelBytes),
    rowBytes: 1 + width * pixelBytes,
    rows: height,
  );

  /// [rows] rows of [rowBytes], each [stride] from the last, one after
  /// another ([GpuReadout.copyRows]).
  Uint8List copyRows({
    required int stride,
    required int rowBytes,
    required int rows,
  }) {
    debugCopied += 1;
    final copied = _readWhole(
      rowBytes * rows,
      (into) => rust.readoutRows(
        Pointer.fromAddress(_address),
        0,
        stride,
        rowBytes,
        rows,
        into,
        rowBytes,
      ),
    );
    return copied ?? (throw GpuRefused(_lastError()));
  }
}

/// The box a tile's ink fills: tile-local, the far edges past the last
/// column and row with ink.
typedef GpuInkBox = ({int left, int top, int right, int bottom});

/// A walked tile's ink: where it is on its cel's grid, and its box — null
/// where it holds none.
typedef GpuTileInk = ({int column, int row, GpuInkBox? box});

/// The words the scan puts for a walked tile (cel_pixel/abi.rs's
/// TILE_INK_WORDS): its column and row, then its box's four edges — four 0s
/// where it holds no ink.
const _tileInkWords = 6;

/// The fold and the unfold (rust/src/kernels/fold), compiled: what a pool
/// folds its tiles by ([GpuPool.fold]) — and, kept by the engine, what a
/// read of a tile that lies folded finds there.
class GpuFold implements _OfAnEngine {
  /// Compiled on [engine], the caller waiting.
  factory GpuFold(GpuEngine engine) =>
      GpuFold._(engine, _compiled(engine._engine));

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuFold> opening(GpuEngine engine) async =>
      GpuFold._(
        engine,
        (await _compiledOff<rust.Fold>(engine, _Bundle.fold)).orRefused,
      );

  static Pointer<rust.Fold> _compiled(Pointer<rust.Engine> on) {
    final fold = rust.foldNew(on);
    if (fold == nullptr) {
      throw GpuRefused(_lastError());
    }
    return fold;
  }

  GpuFold._(this._engine, Pointer<rust.Fold> fold)
    : _given = _Held(fold, 'a fold');

  @override
  final GpuEngine _engine;
  Pointer<rust.Fold> get _fold => _given.ofIt;
  final _Held<rust.Fold> _given;

  void free() => rust.foldFree(_given.letGo());
}

/// The ink scan (rust/src/kernels/cel_pixel/ink.rs): where each of a cel's
/// tiles on the pool holds ink, as the app's `TileInkBounds` says it.
class GpuInk {
  /// The scan on [engine], compiled, the caller waiting.
  factory GpuInk(GpuEngine engine) =>
      GpuInk._(engine, _compiled(engine._engine));

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuInk> opening(GpuEngine engine) async =>
      GpuInk._(
        engine,
        (await _compiledOff<rust.Ink>(engine, _Bundle.ink)).orRefused,
      );

  static Pointer<rust.Ink> _compiled(Pointer<rust.Engine> on) {
    final ink = rust.inkNew(on);
    if (ink == nullptr) {
      throw GpuRefused(_lastError());
    }
    return ink;
  }

  GpuInk._(this._engine, Pointer<rust.Ink> ink)
    : _given = _Held(ink, 'an ink');

  final GpuEngine _engine;
  Pointer<rust.Ink> get _ink => _given.ofIt;
  final _Held<rust.Ink> _given;

  /// Each tile of the cel of [columns] × [rows] tiles whose top-left is
  /// column [x0], row [y0] — [tiles] of [pool] row by row, null for one it
  /// has none of — and its ink, in that order, the tiles it has none of
  /// left out. Waits for the GPU.
  List<GpuTileInk> run(
    GpuPool pool,
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles,
  ) => using((arena) {
    final words = _tileWords(arena, columns, rows, tiles);
    final capacity = tiles.nonNulls.length * _tileInkWords;
    final out = arena<Int32>(_held(capacity));
    final walked = rust.inkRun(
      _ink,
      _engine._engine,
      _engine._its(pool)._pool,
      x0,
      y0,
      columns,
      rows,
      words,
      out,
      capacity,
    );
    if (walked < 0) {
      throw GpuRefused(_lastError());
    }
    return _walkedIn(out.asTypedList(capacity), walked);
  });

  /// [run] with no wait: the cel's tiles read where [pool] holds them now,
  /// the scan handed to the engine's thread, and each tile's ink told once
  /// the GPU has written it (rust/src/kernels/cel_pixel/abi.rs,
  /// `gpu_engine_ink_run_unwaited`). Fails as [GpuRefused] where the scan
  /// failed.
  ///
  /// 🗣️관제 2026-11-12 (the UI never waits for the GPU) — card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places. ↩️Gone from
  /// 2026-11-24, a landing telling its own tiles' boxes, till a cel taken
  /// up as a look thawed it asked for it (2026-12-19).
  Future<List<GpuTileInk>> scanned(
    GpuPool pool,
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles,
  ) {
    final told = Completer<List<GpuTileInk>>();
    final capacity = tiles.nonNulls.length * _tileInkWords;
    final out = malloc<Int32>(_held(capacity));
    final walked = malloc<IntPtr>();
    try {
      _scans.handing(
        (
          told: told,
          engine: _engine,
          out: out,
          walked: walked,
          capacity: capacity,
        ),
        (number) => using((arena) {
          rust.inkRunUnwaited(
            _ink,
            _engine._engine,
            _engine._its(pool)._pool,
            x0,
            y0,
            columns,
            rows,
            _tileWords(arena, columns, rows, tiles),
            out,
            capacity,
            walked,
            _scans.told,
            number,
          );
          return 1;
        }),
      );
    } catch (_) {
      // Handed nothing: nothing tells, so nothing frees them but this.
      malloc
        ..free(out)
        ..free(walked);
      rethrow;
    }
    return told.future;
  }

  /// The scans on their way ([scanned]), each told by its number once the
  /// GPU has written its boxes — or that it failed —, how many tiles it
  /// walked written first.
  static final _scans =
      _Told<
        ({
          Completer<List<GpuTileInk>> told,
          GpuEngine engine,
          Pointer<Int32> out,
          Pointer<IntPtr> walked,
          int capacity,
        })
      >((_, scan, scanned) {
        final (:told, :engine, :out, :walked, :capacity) = scan;
        try {
          if (scanned) {
            told.complete(_walkedIn(out.asTypedList(capacity), walked.value));
          } else {
            told.completeError(_toldRefused(engine, 'an ink scan failed'));
          }
        } finally {
          malloc
            ..free(out)
            ..free(walked);
        }
      });

  void free() => rust.inkFree(_given.letGo());
}

/// The first [walked] tiles' ink in [put], as the scan put them.
List<GpuTileInk> _walkedIn(Int32List put, int walked) => [
  for (var tile = 0; tile < walked; tile++)
    _walkedAt(put, tile * _tileInkWords),
];

/// The channel a colour verb writes (rust/src/kernels/cel_pixel/mod.rs
/// `Channel`): its [bytes], byte i at [base] + i × [stride] of a pixel's
/// four, and whether a pixel with no ink takes part.
typedef GpuCelChannel = ({int bytes, int base, int stride, bool takesEmpty});

/// A colour verb's selector: for each channel's byte, 256 words, whether
/// the key's tolerance reaches it (bit 0), and whether the verb keeps what
/// the key names rather than takes it.
typedef GpuCelSelector = ({
  Uint32List red,
  Uint32List green,
  Uint32List blue,
  bool keepsMatches,
});

/// What the pixels taking part in a colour verb take.
sealed class GpuCelIncoming {
  const GpuCelIncoming();
}

/// Going forward: the channel's bytes, one value for every pixel.
final class GpuCelValue extends GpuCelIncoming {
  const GpuCelValue(this.bytes);

  final Uint8List bytes;
}

/// An undo: [count] pixels' channel bytes, the i-th at i × [step] of
/// [bytes].
final class GpuCelRecipe extends GpuCelIncoming {
  const GpuCelRecipe(this.bytes, {required this.step, required this.count});

  final Uint8List bytes;
  final int step;
  final int count;
}

/// An undo by its recipe's runs, one after another in walk order: the r-th
/// run's channel bytes at r × the channel's bytes of [values], and how many
/// pixels it covers, [lengths]\[r] (rust/src/kernels/cel_pixel,
/// `Incoming::Runs` — why they are not laid out).
final class GpuCelRuns extends GpuCelIncoming {
  const GpuCelRuns(this.values, this.lengths);

  final Uint8List values;
  final Uint32List lengths;
}

/// The kernels over a cel's pixels (rust/src/kernels/cel_pixel): the
/// colour verbs' pass and a selection's lift.
final class GpuCelPixels {
  /// Compiled on [engine], the caller waiting.
  factory GpuCelPixels(GpuEngine engine) =>
      GpuCelPixels._(engine, _made(rust.celPixelsNew(engine._engine)));

  GpuCelPixels._(this._engine, Pointer<rust.CelPixels> pixels)
    : _given = _Held(pixels, 'the cel pixels');

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuCelPixels> opening(GpuEngine engine) async =>
      GpuCelPixels._(
        engine,
        (await _compiledOff<rust.CelPixels>(
          engine,
          _Bundle.celPixels,
        )).orRefused,
      );

  static Pointer<rust.CelPixels> _made(Pointer<rust.CelPixels> pixels) {
    if (pixels == nullptr) {
      throw GpuRefused(_lastError());
    }
    return pixels;
  }

  final GpuEngine _engine;
  Pointer<rust.CelPixels> get _pixels => _given.ofIt;
  final _Held<rust.CelPixels> _given;

  /// A colour verb over the cel of [columns] × [rows] tiles whose top-left
  /// is column [x0], row [y0] — [tiles] of [pool] row by row, null for one
  /// not walked —, under [mask] if any. What it left is the caller's to
  /// free. Waits for the GPU.
  GpuCelPassed run(
    GpuPool pool,
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles, {
    required GpuCelChannel channel,
    required GpuCelIncoming incoming,
    GpuMask? mask,
    GpuCelSelector? selector,
    int threshold = 0,
  }) => using((arena) {
    final passed = rust.celPixelsRun(
      _pixels,
      _engine._engine,
      _engine._its(pool)._pool,
      x0,
      y0,
      columns,
      rows,
      _tileWords(arena, columns, rows, tiles),
      mask == null ? nullptr : _engine._its(mask)._mask,
      _verbOf(arena, channel, incoming, selector, threshold),
    );
    if (passed == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuCelPassed._(_engine, passed);
  });

  /// [run] with no wait: the cel's tiles read where [pool] holds them now,
  /// the pass handed to the engine's thread — which waits for no GPU
  /// either —, and what it left told once the GPU has said
  /// (rust/src/kernels/cel_pixel/abi.rs,
  /// `gpu_engine_cel_pixels_run_unwaited`): the caller's to free. Fails as
  /// [GpuRefused] where the pass failed.
  Future<GpuCelPassed> ran(
    GpuPool pool,
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles, {
    required GpuCelChannel channel,
    required GpuCelIncoming incoming,
    GpuMask? mask,
    GpuCelSelector? selector,
    int threshold = 0,
  }) {
    final told = Completer<GpuCelPassed>();
    // The verb's words, read on the engine's thread at each of the pass's
    // steps: let go of once it is told.
    final arena = Arena(malloc);
    final out = arena<Pointer<rust.CelPassed>>()..value = nullptr;
    try {
      _runs.handing(
        (told: told, engine: _engine, out: out, arena: arena),
        (number) {
          rust.celPixelsRunUnwaited(
            _pixels,
            _engine._engine,
            _engine._its(pool)._pool,
            x0,
            y0,
            columns,
            rows,
            _tileWords(arena, columns, rows, tiles),
            mask == null ? nullptr : _engine._its(mask)._mask,
            _verbOf(arena, channel, incoming, selector, threshold),
            out,
            _runs.told,
            number,
          );
          return 1;
        },
      );
    } catch (_) {
      arena.releaseAll();
      rethrow;
    }
    return told.future;
  }

  /// The passes on their way ([ran]), each told by its number once the GPU
  /// has said — or that it failed —, what it left written to [out] first.
  static final _runs =
      _Told<
        ({
          Completer<GpuCelPassed> told,
          GpuEngine engine,
          Pointer<Pointer<rust.CelPassed>> out,
          Arena arena,
        })
      >((_, run, ran) {
        final made = run.out.value;
        run.arena.releaseAll();
        if (!ran) {
          run.told.completeError(
            _toldRefused(run.engine, 'a colour pass failed'),
          );
          return;
        }
        run.told.complete(GpuCelPassed._(run.engine, made));
      });

  /// The verb [run] states, in [arena]'s words as the engine reads it
  /// (rust/src/kernels/cel_pixel/abi.rs, `VerbSpec`).
  static Pointer<rust.VerbSpec> _verbOf(
    Arena arena,
    GpuCelChannel channel,
    GpuCelIncoming incoming,
    GpuCelSelector? selector,
    int threshold,
  ) {
    Pointer<Uint32> table(Uint32List? words) {
      if (words == null) {
        return nullptr;
      }
      if (words.length != 256) {
        throw ArgumentError('a selector\'s tables are 256 words');
      }
      return arena<Uint32>(256)..asTypedList(256).setAll(0, words);
    }

    final bytes = switch (incoming) {
      GpuCelValue(:final bytes) => bytes,
      GpuCelRecipe(:final bytes) => bytes,
      GpuCelRuns(:final values) => values,
    };
    final held = _bytes(arena, bytes);
    final spec = arena<rust.VerbSpec>();
    spec.ref
      ..bytes = channel.bytes
      ..base = channel.base
      ..stride = channel.stride
      ..takesEmpty = channel.takesEmpty ? 1 : 0
      ..threshold = threshold
      ..keepsMatches = selector?.keepsMatches ?? false ? 1 : 0
      ..red = table(selector?.red)
      ..green = table(selector?.green)
      ..blue = table(selector?.blue)
      ..incoming = held
      ..length = bytes.length
      ..lengths = nullptr
      ..runs = 0;
    switch (incoming) {
      case GpuCelValue():
        spec.ref
          ..undo = 0
          ..step = 0
          ..count = 0;
      case GpuCelRecipe(:final step, :final count):
        spec.ref
          ..undo = 1
          ..step = step
          ..count = count;
      case GpuCelRuns(:final lengths):
        spec.ref
          ..undo = 1
          ..step = 0
          ..count = 0
          ..lengths = (arena.using(
            malloc<Uint32>(_held(lengths.length)),
            malloc.free,
          )..asTypedList(lengths.length).setAll(0, lengths))
          ..runs = lengths.length;
    }
    return spec;
  }

  /// What [mask] takes off the cel [run] would walk — a pixel it covers at
  /// all whole where [whole], else its alpha scaled by the coverage —, kept
  /// on the GPU as the picture of its box, [width] × [height], straight
  /// RGBA8: its bytes never read back. Null where it took nothing. Waits for
  /// the GPU to say whether it took any.
  GpuStampPicture? liftPicture(
    GpuPool pool,
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles, {
    required GpuMask mask,
    required bool whole,
    required int width,
    required int height,
  }) => using((arena) {
    final out = arena<Pointer<rust.StampPicture>>();
    final lifted = rust.celPixelsLiftPicture(
      _pixels,
      _engine._engine,
      _engine._its(pool)._pool,
      x0,
      y0,
      columns,
      rows,
      _tileWords(arena, columns, rows, tiles),
      _engine._its(mask)._mask,
      whole,
      out,
    );
    if (lifted < 0) {
      throw GpuRefused(_lastError());
    }
    if (lifted == 0) {
      return null;
    }
    return GpuStampPicture._kept(_engine, out.value, width, height);
  }, malloc);

  /// [liftPicture] with no wait: the cel's tiles read where [pool] holds
  /// them now, the lift handed to the engine's thread, and its picture
  /// handed out here, at once — the pixels it takes, which every call to
  /// the engine after this one finds laid; all clear where it takes none —
  /// and `took` told once the GPU has said whether it took any
  /// (rust/src/kernels/cel_pixel/abi.rs,
  /// `gpu_engine_cel_pixels_lift_picture_unwaited`). `took` fails as
  /// [GpuRefused] where the lift failed, and the picture fails what reads
  /// it.
  ///
  /// 🗣️the-first-stretch-of-a-box-waits-for-the-lift-to-answer
  /// (2026-11-26): ↩️the picture came with `took`, after the GPU's word —
  /// and the box's first step, asked before then, lifted again and waited.
  ({GpuStampPicture picture, Future<bool> took}) lifted(
    GpuPool pool,
    int x0,
    int y0,
    int columns,
    int rows,
    List<GpuTile?> tiles, {
    required GpuMask mask,
    required bool whole,
    required int width,
    required int height,
  }) {
    final told = Completer<bool>();
    final out = malloc<Pointer<rust.StampPicture>>()..value = nullptr;
    final took = malloc<Bool>()..value = false;
    _lifts.handing(
      (told: told, engine: _engine, took: took),
      (number) => using((arena) {
        rust.celPixelsLiftPictureUnwaited(
          _pixels,
          _engine._engine,
          _engine._its(pool)._pool,
          x0,
          y0,
          columns,
          rows,
          _tileWords(arena, columns, rows, tiles),
          _engine._its(mask)._mask,
          whole,
          out,
          took,
          _lifts.told,
          number,
        );
        return 1;
      }),
    );
    final made = out.value;
    malloc.free(out);
    return (
      picture: GpuStampPicture._kept(_engine, made, width, height),
      took: told.future,
    );
  }

  /// The lifts on their way ([lifted]), each told by its number once the
  /// GPU has said whether it took any — or that it failed —, whether it
  /// took any written to [took] first.
  static final _lifts =
      _Told<({Completer<bool> told, GpuEngine engine, Pointer<Bool> took})>((
        _,
        lift,
        lifted,
      ) {
        final took = lift.took.value;
        malloc.free(lift.took);
        if (!lifted) {
          lift.told.completeError(
            _toldRefused(lift.engine, 'a lift failed'),
          );
          return;
        }
        lift.told.complete(took);
      });

  void free() => rust.celPixelsFree(_given.letGo());
}

/// What a colour verb left ([GpuCelPixels.run]): freed by its caller.
final class GpuCelPassed {
  GpuCelPassed._(this._engine, Pointer<rust.CelPassed> passed)
    : _given = _Held(passed, 'a cel passed');

  final GpuEngine _engine;
  Pointer<rust.CelPassed> get _passed => _given.ofIt;
  final _Held<rust.CelPassed> _given;

  /// The tiles walked, in the walk's order.
  List<({int column, int row})> get tiles => using((arena) {
    final walked = rust.celPassedWalked(_passed);
    final words = arena<Int32>(_held(2 * walked));
    rust.celPassedTiles(_passed, words);
    return [
      for (var at = 0; at < walked; at++)
        (column: words[2 * at], row: words[2 * at + 1]),
    ];
  });

  /// What the pixels taking part held, going forward, as runs in the walk's
  /// order: two words a run, its value (the channel's byte i in bits 8i)
  /// and its length. None from an undo.
  Uint32List get runs => using((arena) {
    final count = rust.celPassedRunCount(_passed);
    final words = arena<Uint32>(_held(2 * count));
    rust.celPassedRuns(_passed, words);
    return Uint32List.fromList(words.asTypedList(2 * count));
  });

  /// Puts as many of the walked tiles from [first] on as [asks] names, each
  /// a pixel of took part in, in a fresh slot of [cel], each told the box
  /// its ink fills; as many of them, the first, as [pool] has room for.
  List<GpuLanded> land(
    GpuPool pool,
    int cel,
    int first,
    List<GpuTileAsk> asks,
  ) => _landed(
    asks,
    (arena, _, _, places, changes, inks) => rust.celPassedLand(
      _passed,
      _engine._engine,
      _engine._its(pool)._pool,
      cel,
      first,
      asks.length,
      places,
      changes,
      inks,
    ),
  );

  void free() => rust.celPassedFree(_given.letGo());
}

/// The picture a fill reads (rust/src/kernels/flood/picture.rs): what a
/// plan shows over a box — the screen's with the paper left out, which is
/// its maker's to leave out — kept on the GPU for every press that floods
/// it ([GpuFloods.fill]) and freed by its maker.
final class GpuFloodPicture implements _OfAnEngine {
  /// What [plan] of [pool]'s tiles shows over the pixels [extent] of the
  /// canvas — [left, top, right, bottom), nothing past it. Submits the
  /// work.
  factory GpuFloodPicture(
    GpuComposite composite,
    GpuPool pool,
    GpuPlan plan,
    (int, int, int, int) extent,
  ) {
    final engine = composite._engine;
    return GpuFloodPicture._(
      engine,
      using(
        (arena) => rust.floodPictureNew(
          engine._its(composite)._composite,
          engine._engine,
          engine._its(pool)._pool,
          engine._its(plan)._plan,
          _rect(arena, extent),
        ),
      ),
    );
  }

  /// What [plan] of [pool]'s tiles shows as a space posed on the canvas
  /// reads it, over the pixels [extent] of that space — [left, top, right,
  /// bottom): each what the plan shows where [toCanvas] lands it, the
  /// space's pixel to the canvas's — the nine a row is posed by
  /// ([GpuPlan.row]), row-major with the homogeneous row last — and nothing
  /// past the canvas pixels [within], the world the plan draws in. Submits
  /// the work.
  factory GpuFloodPicture.posed(
    GpuComposite composite,
    GpuPool pool,
    GpuPlan plan,
    (int, int, int, int) extent, {
    required List<double> toCanvas,
    required (int, int, int, int) within,
  }) {
    if (toCanvas.length != 9) {
      throw ArgumentError('a pose of ${toCanvas.length}, not 9');
    }
    final engine = composite._engine;
    return GpuFloodPicture._(
      engine,
      using(
        (arena) => rust.floodPicturePosed(
          engine._its(composite)._composite,
          engine._engine,
          engine._its(pool)._pool,
          engine._its(plan)._plan,
          _doubles(arena, toCanvas),
          _rect(arena, extent),
          _rect(arena, within),
        ),
      ),
    );
  }

  GpuFloodPicture._(this._engine, Pointer<rust.FloodPicture> picture)
    : _given = _Held(picture, 'a flood picture') {
    if (_picture == nullptr) {
      throw GpuRefused(_lastError());
    }
  }

  @override
  final GpuEngine _engine;
  Pointer<rust.FloodPicture> get _picture => _given.ofIt;
  final _Held<rust.FloodPicture> _given;

  void free() => rust.floodPictureFree(_given.letGo());
}

/// A fill finished ([GpuFloods.fill]): its [mask] — a byte a pixel, row
/// after row over [width] × [height] — whose top-left pixel is ([left],
/// [top]) in the space of the picture it flooded.
typedef GpuFilled = ({
  int left,
  int top,
  int width,
  int height,
  Uint8List mask,
});

/// The fill's kernels (rust/src/kernels/flood): the flood's passes and the
/// mask's it is finished by.
final class GpuFloods {
  /// Compiled on [engine], the caller waiting.
  factory GpuFloods(GpuEngine engine) =>
      GpuFloods._(engine, _compiled(engine._engine));

  GpuFloods._(this._engine, Pointer<rust.Floods> floods)
    : _given = _Held(floods, 'the floods');

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuFloods> opening(GpuEngine engine) async =>
      GpuFloods._(
        engine,
        (await _compiledOff<rust.Floods>(engine, _Bundle.floods)).made,
      );

  static Pointer<rust.Floods> _compiled(Pointer<rust.Engine> on) =>
      rust.floodsNew(on);

  /// The bytes of every picture a fill reads ([GpuFloodPicture]) and every
  /// fill finished, made and not yet freed: counted by the engine where it
  /// makes and lets go of them. Each is one press's — none stays counted
  /// past it.
  static int get liveBytes => rust.floodBytes();

  final GpuEngine _engine;
  Pointer<rust.Floods> get _floods => _given.ofIt;
  final _Held<rust.Floods> _given;

  /// The fill a press at ([x], [y]) of [picture]'s space makes: what it
  /// reaches through pixels within [tolerance] of the one pressed —
  /// closing gaps of [gap] pixels where that is not 0 —, grown [expand]
  /// pixels and softened past its outline where [antiAlias]. Flooded,
  /// finished and read on the engine's thread, which waits for the GPU
  /// between none of the flood's rounds, and told once its mask is read
  /// (rust/src/kernels/flood/abi.rs, `gpu_engine_flood_fill_unwaited`).
  /// Fails as [GpuRefused] where the press is refused — off the picture's
  /// box among them. ⚠️[picture] is let go of only once it is told.
  /// ↩️`fill` waited for the GPU till 2026-11-25.
  Future<GpuFilled> filled(
    GpuFloodPicture picture,
    int x,
    int y, {
    required int tolerance,
    required int gap,
    required int expand,
    required bool antiAlias,
  }) {
    final told = Completer<GpuFilled>();
    final out = malloc<Pointer<rust.FloodRead>>()..value = nullptr;
    _fills.handing((told: told, engine: _engine, out: out), (number) {
      rust.floodFillUnwaited(
        _floods,
        _engine._engine,
        _engine._its(picture)._picture,
        x,
        y,
        tolerance,
        gap,
        expand,
        antiAlias,
        out,
        _fills.told,
        number,
      );
      return 1;
    });
    return told.future;
  }

  /// The fills on their way ([filled]), each told by its number once its
  /// mask is read — or that it was refused —, what it read written to
  /// [out] first.
  static final _fills =
      _Told<
        ({
          Completer<GpuFilled> told,
          GpuEngine engine,
          Pointer<Pointer<rust.FloodRead>> out,
        })
      >((_, fill, ok) {
        final read = fill.out.value;
        malloc.free(fill.out);
        if (!ok) {
          fill.told.completeError(_toldRefused(fill.engine, 'a fill failed'));
          return;
        }
        try {
          fill.told.complete(_readOf(read));
        } finally {
          rust.floodReadFree(read);
        }
      });

  /// What a fill told [read]: its box and its mask's bytes, copied.
  static GpuFilled _readOf(Pointer<rust.FloodRead> read) => using((arena) {
    final covers = arena<Int32>(4);
    final bytes = rust.floodRead(read, covers);
    final [left, top, width, height] = covers.asTypedList(4);
    return (
      left: left,
      top: top,
      width: width,
      height: height,
      mask: Uint8List.fromList(bytes.asTypedList(width * height)),
    );
  }, malloc);

  void free() => rust.floodsFree(_given.letGo());
}

/// What a tile of a mask's picture holds ([GpuMaskPlate.kinds]), by the
/// engine's id (`TileKind`, rust/src/kernels/mask/plate.rs).
enum GpuMaskTile {
  /// None of it is covered.
  nothing,

  /// Pixels of its own, which [GpuSelectionMasks.land] makes.
  part,

  /// White whole.
  whole,
}

/// A mask drawn on a row, as a picture: white where its outline holds the
/// pixel, its alpha how much of it, moved out or in (AE's Mask Expansion).
///
/// 🚨ONLY THE TILES ITS OUTLINE PASSES THROUGH ARE MADE ([GpuMaskTile
/// .part]): the rest are all in, or all out, and need no picture of their
/// own ([kinds]).
final class GpuMaskPlate {
  GpuMaskPlate._(this._given);

  /// The shape [ring] draws — x then y, on the canvas, the last joined to
  /// the first, the even-odd rule saying what is in it — moved out
  /// [expansion] 256ths of a pixel (in, below 0), over the tiles of
  /// [within]. Null where it covers none of them. The CPU's work, on this
  /// isolate.
  static GpuMaskPlate? laid(
    Float64List ring, {
    required int expansion,
    required ({int x0, int y0, int columns, int rows}) within,
  }) => using((arena) {
    final box = arena<Int32>(4)
      ..asTypedList(4).setAll(0, [
        within.x0,
        within.y0,
        within.columns,
        within.rows,
      ]);
    final plate = rust.maskPlateNew(
      _doubles(arena, ring),
      ring.length ~/ 2,
      expansion,
      box,
    );
    return plate == nullptr
        ? null
        : GpuMaskPlate._(_Held(plate, 'a mask\'s picture'));
  });

  Pointer<rust.MaskPlate> get _plate => _given.ofIt;
  final _Held<rust.MaskPlate> _given;

  /// The tiles it lies on: the first's column and row, and how many columns
  /// and rows.
  late final ({int x0, int y0, int columns, int rows}) rect = using((arena) {
    final rect = arena<Int32>(4);
    rust.maskPlateRect(_plate, rect);
    final [x0, y0, columns, rows] = rect.asTypedList(4).toList();
    return (x0: x0, y0: y0, columns: columns, rows: rows);
  });

  /// What each tile of [rect] holds, row by row.
  late final List<GpuMaskTile> kinds = using((arena) {
    final count = rect.columns * rect.rows;
    final kinds = arena<Uint8>(_held(count));
    rust.maskPlateKinds(_plate, kinds);
    return [
      for (final kind in kinds.asTypedList(count)) GpuMaskTile.values[kind],
    ];
  });

  void free() => rust.maskPlateFree(_given.letGo());
}

/// A selection's mask made on the engine (rust/src/kernels/mask/abi.rs):
/// its hard mask's passes and its finishing's, one set for every
/// selection.
final class GpuSelectionMasks {
  /// Compiled on [engine], the caller waiting.
  factory GpuSelectionMasks(GpuEngine engine) =>
      GpuSelectionMasks._(engine, _compiled(engine._engine));

  GpuSelectionMasks._(this._engine, Pointer<rust.SelectionMasks> masks)
    : _given = _Held(masks, 'the selection masks');

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuSelectionMasks> opening(GpuEngine engine) async =>
      GpuSelectionMasks._(
        engine,
        (await _compiledOff<rust.SelectionMasks>(
          engine,
          _Bundle.selectionMasks,
        )).made,
      );

  static Pointer<rust.SelectionMasks> _compiled(Pointer<rust.Engine> on) =>
      rust.selectionMasksNew(on);

  final GpuEngine _engine;
  Pointer<rust.SelectionMasks> get _masks => _given.ofIt;
  final _Held<rust.SelectionMasks> _given;

  /// The mask of the selection [program] spells over [points] — the
  /// spelling the engine reads (`steps_of`) — on the pixel box [width] ×
  /// [height] whose top-left pixel is ([x], [y]), finished by [grow],
  /// [feather] and [antiAlias]. Kept on the GPU till it is freed or let
  /// go of; the work is submitted and nothing waits for it.
  GpuMask selection({
    required Uint32List program,
    required Float64List points,
    required int x,
    required int y,
    required int width,
    required int height,
    required int grow,
    required double feather,
    required bool antiAlias,
  }) {
    final mask = using((arena) {
      final words = arena<Uint32>(_held(program.length))
        ..asTypedList(program.length).setAll(0, program);
      return rust.selectionMaskNew(
        _masks,
        _engine._engine,
        words,
        program.length,
        _doubles(arena, points),
        points.length,
        x,
        y,
        width,
        height,
        grow,
        feather,
        antiAlias,
      );
    });
    return GpuMask._kept(_engine, mask, width * height);
  }

  /// Gives each tile of [plate] that [asks] names a fresh slot of [cel] of
  /// [pool], and hands the drawing of them and their putting there to the
  /// engine's thread, as [GpuLetters.land] does a picture of letters: the
  /// plate may be freed once this returns. [unput] is called where they
  /// were not put.
  List<GpuLanded> land(
    GpuMaskPlate plate,
    GpuPool pool,
    int cel,
    List<GpuTileAsk> asks, {
    required void Function() unput,
  }) => _landed(
    asks,
    (_, coordinates, _, places, changes, inks) => _putsOnTheirWay.handing(
      unput,
      (number) => rust.maskPlateLand(
        _masks,
        _engine._engine,
        plate._plate,
        _engine._its(pool)._pool,
        cel,
        coordinates,
        asks.length,
        places,
        changes,
        inks,
        _putsOnTheirWay.told,
        number,
      ),
    ),
  );

  /// [mask] cut by the selection [by] — a fill's range as its mark shows
  /// it under a selection: whole where both take any of the pixel, nothing
  /// elsewhere, over [mask]'s box. Kept on the GPU as [selection]'s masks
  /// are; the work is submitted and nothing waits for it. Refused where
  /// another engine made either ([_OfAnEngine]).
  GpuMask cut(GpuMask mask, GpuMask by) => GpuMask._kept(
    _engine,
    rust.selectionMaskCut(
      _masks,
      _engine._engine,
      _engine._its(mask)._mask,
      _engine._its(by)._mask,
    ),
    mask._length,
  );

  /// The window of [mask] over the pixel box [width] × [height] whose
  /// top-left pixel is ([x], [y]) — canvas pixels, a part of [mask]'s own
  /// box — as a mask of its own, the mask's bytes there: what a verb
  /// reads of a selection where it reads a part of it (a lift over the
  /// ink its tiles hold, which gathers over its mask's box, not over the
  /// selection's whole one). Kept on the GPU as [selection]'s masks are;
  /// the work is submitted and nothing waits for it. Refused where
  /// another engine made [mask] ([_OfAnEngine]), and where the window
  /// holds no pixel or is no part of [mask]'s box.
  GpuMask window(
    GpuMask mask, {
    required int x,
    required int y,
    required int width,
    required int height,
  }) => GpuMask._kept(
    _engine,
    rust.selectionMaskWindow(
      _masks,
      _engine._engine,
      _engine._its(mask)._mask,
      x,
      y,
      width,
      height,
    ),
    width * height,
  );

  /// The AREA [program] spells over [points] on the pixel box [width] ×
  /// [height] whose top-left pixel is ([x], [y]), finished as a fill
  /// finishes what it flooded — grown [expand] generations, softened past
  /// its outline where [antiAlias] — over [parts] of the box alone, and cut
  /// into a mask for each, in their order: a part its left, top, width and
  /// height, canvas pixels. Kept on the GPU as [selection]'s masks are; the
  /// work is submitted and nothing waits for it.
  ///
  /// ⚠️Exact where [parts] hold every pixel the finish leaves any of: what
  /// lies past them is read as nothing (rust `MaskPasses::fill`).
  List<GpuMask> area({
    required Uint32List program,
    required Float64List points,
    required int x,
    required int y,
    required int width,
    required int height,
    required int expand,
    required bool antiAlias,
    required List<({int left, int top, int width, int height})> parts,
  }) => using((arena) {
    final words = arena<Uint32>(_held(program.length))
      ..asTypedList(program.length).setAll(0, program);
    final boxes = arena<Int32>(_held(parts.length * 4));
    final edges = boxes.asTypedList(parts.length * 4);
    for (final (at, part) in parts.indexed) {
      edges
        ..[at * 4] = part.left
        ..[at * 4 + 1] = part.top
        ..[at * 4 + 2] = part.width
        ..[at * 4 + 3] = part.height;
    }
    final planes = arena<Pointer<rust.MaskPlane>>(_held(parts.length));
    final made = rust.areaMasksNew(
      _masks,
      _engine._engine,
      words,
      program.length,
      _doubles(arena, points),
      points.length,
      x,
      y,
      width,
      height,
      expand,
      antiAlias,
      boxes,
      parts.length,
      planes,
    );
    if (!made) {
      throw GpuRefused(_lastError());
    }
    return [
      for (final (at, part) in parts.indexed)
        GpuMask._kept(_engine, planes[at], part.width * part.height),
    ];
  });

  /// The hard mask of the selection [program] spells over [points] on the
  /// pixel box [width] × [height] whose top-left pixel is ([x], [y]), read
  /// back as its runs: a row each, top to bottom, its selected pixels'
  /// starts and ends in turn — columns from the box's left, each end the
  /// first column past its run. Waits for the GPU.
  List<Uint32List> runs({
    required Uint32List program,
    required Float64List points,
    required int x,
    required int y,
    required int width,
    required int height,
  }) => using((arena) {
    final words = arena<Uint32>(_held(program.length))
      ..asTypedList(program.length).setAll(0, program);
    final count = arena<UintPtr>();
    final runs = rust.selectionRuns(
      _masks,
      _engine._engine,
      words,
      program.length,
      _doubles(arena, points),
      points.length,
      x,
      y,
      width,
      height,
      count,
    );
    if (runs == nullptr) {
      throw GpuRefused(_lastError());
    }
    return _rowsOf(runs, height, count.value);
  }, malloc);

  /// [runs] with no wait for the GPU: folded, counted and read on the
  /// engine's thread, and told once they are read
  /// (rust/src/kernels/mask/abi.rs, `gpu_engine_selection_runs_unwaited`).
  /// Fails as [GpuRefused] where the program spells no selection, or a box
  /// or point lies past the reach. 🚨card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places W3 「선택 런」.
  Future<List<Uint32List>> toldRuns({
    required Uint32List program,
    required Float64List points,
    required int x,
    required int y,
    required int width,
    required int height,
  }) {
    final told = Completer<List<Uint32List>>();
    final out = malloc<Pointer<rust.SelectionRuns>>()..value = nullptr;
    final ends = malloc<UintPtr>();
    _toldRuns.handing(
      (told: told, engine: _engine, out: out, ends: ends, height: height),
      (number) => using((arena) {
        final words = arena<Uint32>(_held(program.length))
          ..asTypedList(program.length).setAll(0, program);
        rust.selectionRunsUnwaited(
          _masks,
          _engine._engine,
          words,
          program.length,
          _doubles(arena, points),
          points.length,
          x,
          y,
          width,
          height,
          out,
          ends,
          _toldRuns.told,
          number,
        );
        return 1;
      }, malloc),
    );
    return told.future;
  }

  /// The runs on their way ([toldRuns]), each told by its number once they
  /// are read — or that they were refused —, what was read written to
  /// [out] and [ends] first.
  static final _toldRuns =
      _Told<
        ({
          Completer<List<Uint32List>> told,
          GpuEngine engine,
          Pointer<Pointer<rust.SelectionRuns>> out,
          Pointer<UintPtr> ends,
          int height,
        })
      >((_, asked, ok) {
        final (runs, count) = (asked.out.value, asked.ends.value);
        malloc
          ..free(asked.out)
          ..free(asked.ends);
        if (!ok) {
          asked.told.completeError(
            _toldRefused(asked.engine, 'a selection\'s runs failed'),
          );
          return;
        }
        asked.told.complete(_rowsOf(runs, asked.height, count));
      });

  /// The rows of [runs] over a box [height] rows high, holding [count]
  /// ends — copied, and [runs] freed: what [runs] and [toldRuns] answer.
  static List<Uint32List> _rowsOf(
    Pointer<rust.SelectionRuns> runs,
    int height,
    int count,
  ) => using((arena) {
    try {
      final offsets = arena<Uint32>(height + 1);
      final ends = arena<Uint32>(_held(count));
      rust.selectionRunsRead(runs, offsets, ends);
      final at = offsets.asTypedList(height + 1);
      final all = Uint32List.fromList(ends.asTypedList(count));
      return [
        for (var row = 0; row < height; row += 1)
          Uint32List.sublistView(all, at[row], at[row + 1]),
      ];
    } finally {
      rust.selectionRunsFree(runs);
    }
  }, malloc);

  /// The bytes it keeps between its folds: the bit planes a selection is
  /// folded in, kept for the next.
  int get bytes => rust.selectionMasksBytes(_masks);

  /// Lets go of what it keeps between its folds.
  void letGo() => rust.selectionMasksLetGo(_masks);

  void free() => rust.selectionMasksFree(_given.letGo());
}

/// The faces letters are set in (rust/src/kernels/letters/glyphs.rs): each
/// family's files, the families in the order a letter goes down them —
/// handed over a file at a time ([GpuFacesHanding]).
class GpuFaces {
  GpuFaces._(Pointer<rust.Faces> faces)
    : _given = _Held(faces, 'the faces');

  Pointer<rust.Faces> get _faces => _given.ofIt;
  final _Held<rust.Faces> _given;

  /// These families in the order [order] names them, each by where it
  /// stands in this one — sharing their files, and freed on its own,
  /// before these or after.
  GpuFaces ordered(List<int> order) {
    final faces = using((arena) {
      final at = arena<Uint32>(_held(order.length));
      at.asTypedList(order.length).setAll(0, order);
      return rust.facesOrdered(_faces, at, order.length);
    });
    if (faces == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuFaces._(faces);
  }

  void free() => rust.facesFree(_given.letGo());
}

/// Where a file's bytes lie on the device: the [length] bytes at [offset]
/// of the file at [path] — a whole file from 0 to its end, or on Android a
/// bundled one lying stored in the APK ([GpuFacesHanding.addAt]).
typedef FileSpan = ({String path, int offset, int length});

/// [GpuFaces] being handed to the engine a file at a time: each file
/// mapped by the engine where it is a file on the device ([addAt]), else
/// copied by it as it is [add]ed — once, from where its bytes lie
/// (`gpu_engine_faces_file`) — and the faces set up when all are
/// ([done]).
///
/// ⛔A FILE AT A TIME, so the one copy each file costs can fall where it
/// is read rather than all of them in one stop (35 MB: ~12 ms on the
/// surface, a Noto Sans SC file ~11 MB of it).
///
/// ↩️Till 2026-11-14 every file was copied into a block zeroed for it
/// first, all at once, and the engine copied that: 35 MB three times over,
/// the UI stopped 50–120 ms the first time letters were set (🔬저장, the
/// surface's AOT profiler — board engine-faces-load-35-mb-on-the-ui-thread).
class GpuFacesHanding {
  GpuFacesHanding() : _handed = rust.facesHanded();

  final Pointer<rust.FacesHanded> _handed;

  /// [file], read whole, as one of family [family]'s: 0 first and each one
  /// the last's or the next, so a family's files are added together in the
  /// order its family is.
  void add(int family, Uint8List file) {
    rust.facesFile(_handed, family, file.address, file.length);
    debugFilesHanded += 1;
  }

  /// The file lying at [span] as one of family [family]'s, as [add] hands
  /// one — mapped by the engine, not copied: its bytes are the file's own
  /// pages, which the OS shares with whoever else maps it, and Flutter maps
  /// the app's bundled fonts too (`gpu_engine_faces_file_at`). False, and
  /// nothing handed, where the engine cannot map it: [add] its bytes then.
  ///
  /// 🗣️유저 (engine-fonts-held-twice): 「사본이나 ram에있는걸 최대한
  /// 없애고싶어서」 — 🔬공통 11-21, a Windows release run: [add]'s copy was
  /// the faces' one copy in the process, 35 MB.
  bool addAt(int family, FileSpan span) => using((arena) {
    final bytes = utf8.encode(span.path);
    final mapped = rust.facesFileAt(
      _handed,
      family,
      _bytes(arena, bytes),
      bytes.length,
      span.offset,
      span.length,
    );
    if (mapped) {
      debugFilesHanded += 1;
    }
    return mapped;
  });

  /// Test seam: how many files have been handed ([add], [addAt]), every
  /// handing's.
  @visibleForTesting
  static int debugFilesHanded = 0;

  /// The faces of every file [add]ed — after which this hands nothing more.
  GpuFaces done() {
    final faces = rust.facesOf(_handed);
    if (faces == nullptr) {
      throw GpuRefused(_lastError());
    }
    return GpuFaces._(faces);
  }
}

/// A cluster of letters as the app's layout set it: its text, its box's
/// left and its line's baseline — 64ths of a px.
typedef GpuCluster = ({String text, int x, int y});

/// A PICTURE OF LETTERS (rust/src/kernels/letters): passes bottom to top,
/// each of runs of letters as the app's layout set them and of boxes and
/// lines, set in [GpuFaces] on the GPU into the straight RGBA8 tiles of one
/// rectangle of the grid. Where a shape stands in the layout is the six
/// floats a, b, c, d, e, f: x' = a·x + c·y + e, y' = b·x + d·y + f.
class GpuLetters {
  GpuLetters() : _given = _Held(rust.lettersNew(), 'the letters');

  Pointer<rust.Lettering> get _letters => _given.ofIt;
  final _Held<rust.Lettering> _given;

  /// Begins a pass over the ones before it: its shapes in [colour] —
  /// straight RGBA8, A<<24|B<<16|G<<8|R, its alpha the pass's strength —
  /// cut [hard] or not, filled where [outline] is 0 and else outlined that
  /// wide, 64ths of a px.
  void pass(int colour, {required bool hard, int outline = 0}) =>
      _done(rust.lettersPass(_letters, colour, hard, outline));

  /// Adds to the pass begun last a run of [clusters] in one style — [size]
  /// 64ths of a px — standing in the layout where [at] puts its own space.
  /// [weight] is a `FontWeight`'s value.
  void run(
    List<double> at, {
    required int size,
    required int weight,
    required bool italic,
    required List<GpuCluster> clusters,
  }) => using((arena) {
    final (:text, :length, :ends, :origins) = _clustered(arena, clusters);
    _done(
      rust.lettersRun(
        _letters,
        _floats(arena, _six(at)),
        size,
        weight,
        italic,
        text,
        length,
        ends,
        origins,
        clusters.length,
      ),
    );
  });

  /// Adds to the pass begun last a box or a line — [rect], [left, top,
  /// right, bottom), 64ths of a px — standing in the layout where [at] puts
  /// its own space.
  void rect(List<double> at, (int, int, int, int) rect) => using(
    (arena) => _done(
      rust.lettersRect(_letters, _floats(arena, _six(at)), _rect(arena, rect)),
    ),
  );

  /// Adds to the pass begun last a shape the letters wear — [contours],
  /// closed polygons of corners, each x and y 64ths of a px — covered by
  /// their winding, standing in the layout where [at] puts its own space.
  void contours(List<double> at, List<List<(int, int)>> contours) =>
      using((arena) {
        final count = contours.fold(0, (sum, each) => sum + each.length);
        final corners = arena<Uint32>(_held(contours.length))
          ..asTypedList(contours.length).setAll(0, [
            for (final contour in contours) contour.length,
          ]);
        final points = arena<Int32>(_held(2 * count))
          ..asTypedList(2 * count).setAll(0, [
            for (final contour in contours)
              for (final (x, y) in contour) ...[x, y],
          ]);
        _done(
          rust.lettersContours(
            _letters,
            _floats(arena, _six(at)),
            points,
            corners,
            contours.length,
          ),
        );
      });

  /// The letters set in [faces] and laid on the grid by [toGrid] — the
  /// layout's space to the grid's —, on this isolate's thread, the CPU's
  /// work alone: the rectangle of tiles they cover — its first tile's
  /// column and row, and how many columns and rows of tiles it spans —,
  /// their covers kept for [land]. Null for letters that cover no pixel.
  ({int x0, int y0, int columns, int rows})? cover(
    GpuFaces faces,
    List<double> toGrid,
  ) => using((arena) {
    final rect = arena<Int32>(4)..asTypedList(4).fillRange(0, 4, -1);
    _done(
      rust.lettersCover(
        _letters,
        faces._faces,
        _floats(arena, _six(toGrid)),
        rect,
      ),
    );
    final [x0, y0, columns, rows] = rect.asTypedList(4).toList();
    return columns == 0
        ? null
        : (x0: x0, y0: y0, columns: columns, rows: rows);
  });

  /// Gives each tile of what was covered last ([cover]) that [asks] names
  /// — by its column and row on the grid — a fresh slot of [cel] of
  /// [pool], and hands the laying of their picture by [composite] and its
  /// putting there to the engine's thread, this isolate waiting for none
  /// of it (rust/src/kernels/letters/abi.rs, `gpu_engine_letters_land`,
  /// has why): the engine's alone, as a landing puts what it made. Each
  /// landed is [GpuChange.inked]; as many of [asks], the first, as [pool]
  /// has room for. [unput] is called where their picture was not put.
  List<GpuLanded> land(
    GpuComposite composite,
    GpuPool pool,
    int cel,
    List<GpuTileAsk> asks, {
    required void Function() unput,
  }) {
    final engine = composite._engine;
    return _landed(
      asks,
      (_, coordinates, _, places, changes, inks) => _putsOnTheirWay.handing(
        unput,
        (number) => rust.lettersLand(
          _letters,
          engine._engine,
          engine._its(composite)._composite,
          engine._its(pool)._pool,
          cel,
          coordinates,
          asks.length,
          places,
          changes,
          inks,
          _putsOnTheirWay.told,
          number,
        ),
      ),
    );
  }

  void free() => rust.lettersFree(_given.letGo());
}

/// What is called where the picture of a land on its way was not put —
/// the letters' ([GpuLetters.land]), a stroke's ([GpuStroke.landOnItsWay])
/// —, and how the engine's thread tells this isolate whether it was.
final _putsOnTheirWay = _Told<void Function()>((_, unput, put) {
  if (!put) {
    unput();
  }
});

/// What ticks, and says whether anyone hears it.
final class _Ticks extends ChangeNotifier {
  void tick() => notifyListeners();

  bool get isHeard => hasListeners;
}

/// What a thread of the engine's tells this isolate by a number — a
/// wait ended, a copy written, a picture put — and whether it went well:
/// each [kept] till it is told, and one listener for every number of the
/// kind, [told].
///
/// 🚨It keeps its isolate for as long as one is on its way, and no longer:
/// an isolate with nothing else to do stays for what it asked — let go, it
/// ended under a wait with its readout never freed — and ends once all
/// have come. ⛔Not one listener a number: nothing is made for a number, so
/// none leaves anything to close (↩️one each, closed as its wait ended —
/// a close gone showed in no test, 2026-11-12).
///
/// ↩️Till 2026-11-18 each kind held its map and listener itself — the
/// engine's waits, a pool's stores, a readout's maps and the letters'
/// lands, four of one, the fourth added that morning (rule of three).
final class _Told<T> {
  _Told(this._then);

  /// What is done with what was [kept] under a number once it is told:
  /// the number, what was kept, and whether it went well.
  final void Function(int number, T kept, bool ok) _then;
  final Map<int, T> _waiting = {};
  int _numbered = 0;

  /// The function a thread of the engine's tells by.
  Pointer<NativeFunction<Void Function(Uint64, Bool)>> get told =>
      _listener.nativeFunction;

  late final _listener = NativeCallable<Void Function(Uint64, Bool)>.listener(
    _told,
  );

  /// [waiting] kept till its number is told: the number. Kept before it
  /// is handed over — the engine's thread may tell it before the call that
  /// handed it returns, and its word comes after this isolate's turn.
  int kept(T waiting) {
    final number = _numbered++;
    _waiting[number] = waiting;
    _listener.keepIsolateAlive = true;
    return number;
  }

  /// What [handOver] answers — how many it handed over under the number
  /// it is given, [waiting] [kept] under that number till it is told —, the
  /// number forgotten where none went: a call that handed none over, or
  /// failed (below none, or thrown), is told of by nothing
  /// (`Pool::lands_unwaited`).
  ///
  /// 🚨ONE ROAD (rule of three, 2026-11-18): a pool's store, the letters'
  /// land and a stroke's on its way each kept, handed over and forgot alike
  /// — the third came. ↩️Till then one that threw kept its number, and the
  /// isolate, for good.
  int handing(T waiting, int Function(int number) handOver) {
    final number = kept(waiting);
    var handed = 0;
    try {
      return handed = handOver(number);
    } finally {
      if (handed <= 0) {
        _waiting.remove(number);
        _listener.keepIsolateAlive = _waiting.isNotEmpty;
      }
    }
  }

  void _told(int number, bool ok) {
    final waiting = _waiting.remove(number) as T;
    _listener.keepIsolateAlive = _waiting.isNotEmpty;
    _then(number, waiting, ok);
  }
}

/// [clusters] as a run is handed them, in [arena]'s: their letters as
/// UTF-8, [length] bytes, the i-th ending at `ends[i]` and set at
/// `origins[2i]`, `origins[2i + 1]`.
({
  Pointer<Uint8> text,
  int length,
  Pointer<Uint32> ends,
  Pointer<Int32> origins,
})
_clustered(Arena arena, List<GpuCluster> clusters) {
  final text = <int>[];
  final ends = arena<Uint32>(_held(clusters.length));
  final origins = arena<Int32>(_held(2 * clusters.length));
  for (final (index, cluster) in clusters.indexed) {
    text.addAll(utf8.encode(cluster.text));
    ends[index] = text.length;
    origins[2 * index] = cluster.x;
    origins[2 * index + 1] = cluster.y;
  }
  final bytes = _bytes(arena, text);
  return (text: bytes, length: text.length, ends: ends, origins: origins);
}

/// A WORD OF A FRAME GRID'S TILE (rust/src/kernels/letters/words.rs): its
/// runs as the app's layout set them, rastered into coverage over a box
/// the app says — what the word's bake is averaged from. No GPU is asked:
/// the raster is the engine's, on the CPU, made within the call.
class GpuWord {
  GpuWord() : _given = _Held(rust.wordNew(), 'a word');

  Pointer<rust.Wording> get _word => _given.ofIt;
  final _Held<rust.Wording> _given;

  /// Adds a run of [clusters] in one style — [size] 64ths of a px,
  /// [weight] a `FontWeight`'s value — where the word's layout set it.
  void run({
    required int size,
    required int weight,
    required bool italic,
    required List<GpuCluster> clusters,
  }) => using((arena) {
    final (:text, :length, :ends, :origins) = _clustered(arena, clusters);
    _done(
      rust.wordRun(
        _word,
        size,
        weight,
        italic,
        text,
        length,
        ends,
        origins,
        clusters.length,
      ),
    );
  });

  /// Whether every letter of the word is one some family of [faces] has:
  /// false for a word a letter of which the engine would set as an empty
  /// box, where Flutter sets it in a face of the machine's.
  bool isWholeIn(GpuFaces faces) => rust.wordWhole(_word, faces._faces);

  /// The word set in [faces] and laid by [toRaster] — its layout's space
  /// to the raster's — as coverage over [width] × [height] pixels, a byte
  /// each, row by row: ink past them cut off. Null where the engine
  /// refuses the raster — one of no pixel, or past the longest side it
  /// rasters over.
  Uint8List? raster(
    GpuFaces faces,
    List<double> toRaster, {
    required int width,
    required int height,
  }) => using((arena) {
    final count = width > 0 && height > 0 ? width * height : 0;
    final bytes = arena<Uint8>(_held(count));
    final rastered = rust.wordRaster(
      _word,
      faces._faces,
      _floats(arena, _six(toRaster)),
      width,
      height,
      bytes,
    );
    return rastered ? Uint8List.fromList(bytes.asTypedList(count)) : null;
  }, malloc);

  void free() => rust.wordFree(_given.letGo());
}

/// A word's letters as a frame grid's tile reads them: A8 coverage,
/// [alpha] row by row, [width] across and [height] down.
typedef GpuGridLetters = ({Uint8List alpha, int width, int height});

/// The side of the square atlas a frame grid's batch puts its letters on
/// (rust/src/kernels/timeline/grid `ATLAS_SIDE`), in pixels.
final int gpuGridAtlasSide = rust.gridAtlasSide();

/// A frame grid's [ops] drawn on the CPU, on this thread with no engine —
/// the [width] × [height] pixels of the stream's from ([x], [y]), over
/// clear, straight RGBA8 row by row, with [rim] clear pixels round them:
/// the bytes the grid's pass draws there (held to them over 600 random
/// tiles, rust/src/kernels/timeline/grid/cpu_tests.rs). What a frame must
/// show before its tile is up, the stand-in and the grips.
///
/// [read] is handed the bytes as the engine drew them, and they are gone
/// once it returns: what it makes of them is what this answers — a
/// picture made from them where they lie (the app's
/// `paintTimelineGridShapes`), or a copy.
///
/// 🗣️Only that (card a-fast-vertical-timeline-scroll-paints-row-pictures-
/// a-notch-behind-their-labels Q3, 유저 2026-11-26 「타일은 GPU 셰이더로
/// 되돌리고, CPU 판은 그 프레임에 그려야 하는 것(대신 그리기 · 손잡이)만」): a
/// tile drawn here kept the UI waiting 20-30 times as long as the pass.
///
/// Throws [GpuRefused] for a stream the pass refuses — the writer's fault,
/// which refuses one first — or a letter: the CPU holds no atlas.
T gpuGridDrawnOnCpu<T>(
  Int32List ops, {
  int x = 0,
  int y = 0,
  required int width,
  required int height,
  int rim = 0,
  required T Function(Uint8List rgba) read,
}) => using((arena) {
  final count = (width + 2 * rim) * (height + 2 * rim) * 4;
  // Written whole, the rim too, so never zeroed first ([_readWhole] has
  // why): 1.1% of a zoom step's main isolate zeroed them (F-658, 12-09).
  final bytes = arena.using(malloc<Uint8>(_held(count)), malloc.free);
  final words = arena<Int32>(_held(ops.length));
  words.asTypedList(ops.length).setAll(0, ops);
  final drew = rust.gridCpuDraw(
    x,
    y,
    width,
    height,
    rim,
    words,
    ops.length,
    bytes,
    count,
  );
  if (!drew) {
    throw GpuRefused(_lastError());
  }
  return read(bytes.asTypedList(count));
});

/// WHERE A FRAME GRID'S LETTERS LIE on its batch's atlas: each word once,
/// by its key, on shelves — along a shelf from the left, a shelf as tall
/// as the tallest word on it, the next one under it. What a batch places
/// its letters by ([GpuGridBatch.lettersAt]), and where a caller with no
/// batch reads the places a fresh one would give.
final class GpuGridShelves {
  final _at = <Object, ({int x, int y})>{};

  /// Where the open shelf's next word goes, and the shelf's top and height.
  var _x = 0;
  var _y = 0;
  var _tallest = 0;

  /// Whether [key]'s letters are on the shelves.
  bool holds(Object key) => _at.containsKey(key);

  /// Where each of [words] lies, by its key — each the shelves do not hold
  /// put after the last, in order — or null where they do not all fit:
  /// none is put then.
  Map<K, ({int x, int y})>? place<K extends Object>(
    Map<K, GpuGridLetters> words,
  ) {
    var (x, y, tallest) = (_x, _y, _tallest);
    final placed = <K, ({int x, int y})>{};
    for (final MapEntry(:key, value: (:width, :height, alpha: _))
        in words.entries) {
      if (_at[key] case final at?) {
        placed[key] = at;
        continue;
      }
      if (x + width > gpuGridAtlasSide) {
        (x, y, tallest) = (0, y + tallest, 0);
      }
      if (width > gpuGridAtlasSide || y + height > gpuGridAtlasSide) {
        return null;
      }
      placed[key] = (x: x, y: y);
      x += width;
      tallest = height > tallest ? height : tallest;
    }
    _at.addAll(placed);
    _x = x;
    _y = y;
    _tallest = tallest;
    return placed;
  }

  /// Nothing on the shelves: the next word goes top left.
  void clear() {
    _at.clear();
    _x = 0;
    _y = 0;
    _tallest = 0;
  }
}

/// THE FRAME GRID'S BATCH (rust/src/kernels/timeline/grid): a frame's
/// tiles — each an op stream, `TimelineGridTileOpWriter`'s words — drawn
/// into pictures the engine keeps, and its sounds' waves laid over them,
/// for the view's screen to lay. What it is asked is held till it is
/// flushed, then made, drawn and laid on one trip to the engine and one
/// submit: the first time one of its pictures is laid
/// ([GpuGridLay.lay]) or read ([GpuGridPicture.read]), or its atlas is full
/// ([lettersAt]), or [flush] is called.
///
/// ⛔WHAT DATA CAN REACH IS ANSWERED WHERE IT IS ASKED, a tile at a time: a
/// picture past the device's side ([picture]) and words past the atlas
/// ([lettersAt]) are answered with none, so a flush refuses its batch only
/// for a stream or a view the writer got wrong, or where the device fails
/// (🗣️관제 2026-11-15 07:0x, a-grid-row-paints-its-cells-on-a-canvas-
/// beside-its-tiles: 「묶음 통째 거절이 남는 길은 작성기 버그뿐」 — a whole
/// frame's grid stood where one tile had).
///
/// ↩️A tile and a sound each were a trip and a submit of their own
/// (`GpuGrid.draw`, `GpuWave.draw`), a picture made on a trip of its own
/// and a tile's letters on an atlas made for it alone
/// (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q2, 유저
/// 2026-11-15 「(라) 엔진의 타일당 준비를 걷어내고 다시 잰다」): 🔬a cold
/// tile's 3.3 ms on the main PC, of which the GPU's was 6–10 µs
/// (measure-cold-tiles, 11-15).
class GpuGridBatch {
  /// The passes on [engine], compiled for the pictures it draws — [lost]
  /// called, where given, each time a flush tells it drew nothing
  /// ([GpuGridPicture.isLost]).
  GpuGridBatch(GpuEngine engine, {void Function()? lost})
    : this._(engine, _grid(engine._engine), _wave(engine._engine), lost);

  /// Compiled on [engine] off this isolate, which goes on meanwhile.
  static Future<GpuGridBatch> opening(
    GpuEngine engine, {
    void Function()? lost,
  }) async => GpuGridBatch._(
    engine,
    (await _compiledOff<rust.Grid>(engine, _Bundle.grid)).made,
    (await _compiledOff<rust.Wave>(engine, _Bundle.wave)).made,
    lost,
  );

  static Pointer<rust.Grid> _grid(Pointer<rust.Engine> on) =>
      rust.gridNew(on);

  static Pointer<rust.Wave> _wave(Pointer<rust.Engine> on) =>
      rust.waveNew(on);

  GpuGridBatch._(
    this._engine,
    Pointer<rust.Grid> tiles,
    Pointer<rust.Wave> sounds,
    this._lost,
  ) : _givenTiles = _Held(tiles, 'a grid batch'),
      _givenSounds = _Held(sounds, 'a grid batch');

  final GpuEngine _engine;

  /// Told each time a flush tells it drew nothing.
  final void Function()? _lost;

  /// The engine's two passes, the tiles' and the sounds', each freed: one
  /// holder each, refused by name once the batch is [free]d ([_Held]).
  Pointer<rust.Grid> get _tiles => _givenTiles.ofIt;
  final _Held<rust.Grid> _givenTiles;
  Pointer<rust.Wave> get _sounds => _givenSounds.ofIt;
  final _Held<rust.Wave> _givenSounds;
  final _shelves = GpuGridShelves();

  /// How many times its atlas was started over, counted from 1: what each
  /// flush hands the engine, its words placed under it
  /// ([_startTheAtlasOver]).
  var _letters = 1;

  /// Nothing on the shelves, under a count of its own: what a flush puts
  /// after is put again, and a flush the engine still holds from before —
  /// placed on shelves a failed one was to fill — draws nothing
  /// (rust/src/kernels/timeline/grid/abi.rs, `gpu_engine_grid_flush`'s 🚨).
  void _startTheAtlasOver() {
    _shelves.clear();
    _letters += 1;
  }

  /// The longest side of a picture the device makes.
  late final int mostSide = rust.gridMostSide(_tiles);

  /// What the next flush makes, puts, draws and lays, in order.
  final _pending = <GpuGridPicture>[];
  final _puts = <({int x, int y, GpuGridLetters letters})>[];
  final _drawn = <(GpuGridPicture, Int32List)>[];
  final _waved = <(GpuGridPicture, GpuWavePeaks, GpuWaveView)>[];

  /// How many flushes it has sent the engine.
  int get debugFlushes => _flushes;
  var _flushes = 0;

  /// A clear picture [width] × [height], made at the next flush — or null,
  /// nothing held, for a side past [mostSide]: the caller answers for that
  /// tile. Throws for a side of none.
  GpuGridPicture? picture(int width, int height) {
    if (width < 1 || height < 1) {
      throw ArgumentError('a grid tile $width × $height');
    }
    if (width > mostSide || height > mostSide) {
      return null;
    }
    final picture = GpuGridPicture._(this, width, height);
    _pending.add(picture);
    return picture;
  }

  /// Where each of [words] lies on the atlas, by its key, for a GLYPH op
  /// to read it — put there at the next flush the first time it is asked
  /// for. Where the atlas has no room for them all, what the batch holds is
  /// flushed and the atlas starts over; null, nothing put or flushed, for
  /// more than an empty atlas holds ([gpuGridAtlasSide]): the caller
  /// answers for that tile. Throws for letters whose bytes are not their
  /// box's.
  Map<K, ({int x, int y})>? lettersAt<K extends Object>(
    Map<K, GpuGridLetters> words,
  ) {
    for (final (:alpha, :width, :height) in words.values) {
      if (alpha.length != width * height) {
        // The engine reads width × height bytes of them.
        throw ArgumentError(
          'letters $width × $height of ${alpha.length} bytes',
        );
      }
    }
    var fresh = [
      for (final key in words.keys)
        if (!_shelves.holds(key)) key,
    ];
    var placed = _shelves.place(words);
    if (placed == null) {
      if (GpuGridShelves().place(words) == null) {
        return null;
      }
      flush();
      _startTheAtlasOver();
      fresh = [...words.keys];
      placed = _shelves.place(words)!;
    }
    for (final key in fresh) {
      final (:x, :y) = placed[key]!;
      _puts.add((x: x, y: y, letters: words[key]!));
    }
    return placed;
  }

  /// Draws [ops] into [picture] over clear at the next flush, its letters
  /// read where its GLYPH ops say ([lettersAt]) — the stream as it stands
  /// then.
  void draw(GpuGridPicture picture, Int32List ops) =>
      _drawn.add((_engine._its(picture), ops));

  /// Lays [peaks] over what [picture] holds as [view] shows them at the
  /// next flush, after every tile it draws.
  void wave(GpuGridPicture picture, GpuWavePeaks peaks, GpuWaveView view) =>
      _waved.add((_engine._its(picture), _engine._its(peaks), view));

  /// Makes, puts, draws and lays what it holds, handed to the engine's
  /// thread — its pictures handed back at once and made there, the rest
  /// one body and one submit —, this isolate waiting for none of it: what
  /// reads a picture after comes after it there and on the GPU. Told once
  /// that body has run whether it drew: where it did not — a stream, a view
  /// or letters the passes refuse, a picture the device would not make, or
  /// a flush before it that failed under the same letters — every picture
  /// it made, drew or laid a sound over is lost ([GpuGridPicture.isLost]),
  /// its atlas is started over ([_startTheAtlasOver]) and [_lost] is told:
  /// what holds them draws them again. Throws, nothing handed over, for
  /// streams that end before they begin — its pictures lost all the same,
  /// as where it drew nothing — and it holds nothing after.
  ///
  /// 🚨TOLD BY A WORD OF ITS OWN (card a-grid-screen-present-blocks-the-ui-
  /// thread, 2026-12-08 — the law `Pool::lands_unwaited` keeps): a done is
  /// told of the first body handed over that failed since the last,
  /// whoever asks it — a screen's present, the canvas's, a frame
  /// picture's —, so no batch could tell from one which of its flushes drew
  /// nothing. ↩️A trip this isolate waited for, that threw where it drew
  /// nothing, till then: 🔬it stood 168–214 ms behind a frame's compose on
  /// the Surface Pro 11, in a grid screen's present.
  void flush() {
    if (_pending.isEmpty &&
        _puts.isEmpty &&
        _drawn.isEmpty &&
        _waved.isEmpty) {
      return;
    }
    final pending = [..._pending];
    final puts = [..._puts];
    final drawn = [..._drawn];
    final waved = [..._waved];
    _pending.clear();
    _puts.clear();
    _drawn.clear();
    _waved.clear();
    _flushes += 1;
    final itsPictures = <GpuGridPicture>{
      ...pending,
      for (final (picture, _) in drawn) picture,
      for (final (picture, _, _) in waved) picture,
    }.toList();
    final told = Completer<bool>();
    for (final picture in itsPictures) {
      picture._drawn = told.future;
    }
    try {
      final handed = _toldFlushes.handing(
        (batch: this, pictures: itsPictures, told: told),
        (number) => using((arena) {
          final made = arena<Pointer<rust.GridPicture>>(
            _held(pending.length),
          );
          final sizes = arena<Uint32>(_held(2 * pending.length));
          for (final (index, picture) in pending.indexed) {
            sizes[2 * index] = picture.width;
            sizes[2 * index + 1] = picture.height;
          }
          rust.gridPicturesNew(_engine._engine, sizes, pending.length, made);
          for (final (index, picture) in pending.indexed) {
            _engine._its(picture)._given = _Held(
              made[index],
              'a grid picture',
            );
          }
          final boxes = arena<Uint32>(_held(4 * puts.length));
          final length = puts.fold(
            0,
            (sum, put) => sum + put.letters.alpha.length,
          );
          final bytes = arena<Uint8>(_held(length));
          var end = 0;
          for (final (index, (:x, :y, :letters)) in puts.indexed) {
            boxes
                .asTypedList(4 * puts.length)
                .setAll(4 * index, [x, y, letters.width, letters.height]);
            bytes.asTypedList(length).setAll(end, letters.alpha);
            end += letters.alpha.length;
          }
          final tiles = arena<Pointer<rust.GridPicture>>(
            _held(drawn.length),
          );
          final ends = arena<Uint32>(_held(drawn.length));
          final words = drawn.fold(0, (sum, tile) => sum + tile.$2.length);
          final stream = arena<Int32>(_held(words));
          end = 0;
          for (final (index, (picture, ops)) in drawn.indexed) {
            tiles[index] = _engine._its(picture)._picture;
            stream.asTypedList(words).setAll(end, ops);
            end += ops.length;
            ends[index] = end;
          }
          final under = arena<Pointer<rust.GridPicture>>(
            _held(waved.length),
          );
          final peaks = arena<Pointer<rust.WavePeaks>>(_held(waved.length));
          final views = arena<Int32>(_held(11 * waved.length));
          for (final (index, (picture, sound, view)) in waved.indexed) {
            under[index] = _engine._its(picture)._picture;
            peaks[index] = _engine._its(sound)._peaks;
            views.asTypedList(11 * waved.length).setAll(11 * index, [
              view.along0,
              view.length,
              if (view.vertical) 1 else 0,
              view.frameQ8,
              view.fpsNumerator,
              view.fpsDenominator,
              view.bucketsPerSecond,
              view.leadingFrames,
              view.acrossQ8,
              view.gainQ16,
              view.rgba,
            ]);
          }
          final flushed = rust.gridFlush(
            _tiles,
            _sounds,
            _engine._engine,
            boxes,
            puts.length,
            bytes,
            tiles,
            ends,
            drawn.length,
            stream,
            under,
            peaks,
            views,
            waved.length,
            _letters,
            _toldFlushes.told,
            number,
          );
          // Their peaks are read on the engine's thread: none is let go of
          // before it is handed over — one let go of after goes behind it
          // there (`gpu_engine_wave_peaks_free`) — and a list on the stack
          // keeps nothing alive ([Finalizable] holds a variable).
          for (final (_, sound, _) in waved) {
            _reachable(sound);
          }
          return flushed ? 1 : 0;
        }),
      );
      _done(handed > 0);
    } on Object {
      // Nothing handed over, or not all of it: drawn as a flush that drew
      // nothing is — one road with the one told so (브러시/렌더링 20:4x ⓐ).
      if (!told.isCompleted) {
        _drewNothing(itsPictures);
        told.complete(false);
      }
      rethrow;
    }
  }

  /// The flushes handed over, and what each one tells: where it drew
  /// nothing, its pictures are lost ([_drewNothing]).
  static final _toldFlushes =
      _Told<
        ({
          GpuGridBatch batch,
          List<GpuGridPicture> pictures,
          Completer<bool> told,
        })
      >((
        _,
        flushed,
        drew,
      ) {
        if (!drew) {
          flushed.batch._drewNothing(flushed.pictures);
        }
        flushed.told.complete(drew);
      });

  /// A flush of [pictures] drew nothing: they are lost, and every word is
  /// put again — and whoever holds them is told ([_lost]), after the turn
  /// it is learnt in: a flush that throws does so where it was asked, a
  /// screen's paint among them, and what holds them paints again.
  void _drewNothing(List<GpuGridPicture> pictures) {
    for (final picture in pictures) {
      picture._isLost = true;
    }
    _startTheAtlasOver();
    if (_lost case final lost?) {
      scheduleMicrotask(lost);
    }
  }

  /// The bytes it keeps between its flushes — its letters' atlas, its
  /// planes, the waves' unders — for the memory census: as the last body
  /// on the engine's thread that held them told them, no hand on a pass a
  /// body may hold.
  int get keptBytes => rust.gridKeptBytes(_tiles, _sounds);

  /// What it keeps between its flushes, let go of once what it holds is
  /// flushed: the next makes its own, and puts its letters again.
  void letGoKept() {
    flush();
    rust.gridLetGoKept(_tiles, _sounds, _engine._engine);
    _startTheAtlasOver();
  }

  /// [picture] freed: nothing of it is made, drawn or laid after.
  void _drop(GpuGridPicture picture) {
    _pending.remove(picture);
    _drawn.removeWhere((drawn) => identical(drawn.$1, picture));
    _waved.removeWhere((waved) => identical(waved.$1, picture));
  }

  void free() {
    rust.gridFree(_givenTiles.letGo());
    rust.waveFree(_givenSounds.letGo());
  }
}

/// A frame grid's tile as the engine keeps it: [width] × [height] pixels,
/// straight, asked of a batch ([GpuGridBatch.picture]) and made at its
/// flush, drawn by it and laid by [GpuGridLay.lay].
class GpuGridPicture implements _OfAnEngine {
  GpuGridPicture._(this._batch, this.width, this.height);

  final GpuGridBatch _batch;
  final int width;
  final int height;

  /// Its picture on the engine: none till its batch makes it, there put
  /// in a holder of its own — refused by name once it is [free]d, made or
  /// not ([_Held]).
  _Held<rust.GridPicture> _given = _Held(nullptr, 'a grid picture');

  /// Whether a flush that made, drew or laid a sound over it drew nothing
  /// ([GpuGridBatch.flush]): what it holds is no picture of what it was
  /// asked, and what holds it draws it again — told so by its batch's
  /// `lost`. Once lost, lost: a later flush that drew it well does not take
  /// it back — it is drawn anew all the same, the side that draws more.
  /// ⛔Never kept as drawn: a picture baked wrong and kept, where nothing
  /// tells it, is what the engine's unwaited bodies are not to leave
  /// (브러시/렌더링 2026-12-08 19:02 ⓒ).
  bool get isLost => _isLost;
  var _isLost = false;

  /// Whether the flush that last made, drew or laid a sound over it drew,
  /// once the engine tells it — its batch flushed first where it is unmade:
  /// what a caller that reads it once, not kept to be told it is lost
  /// ([isLost]), waits for before it trusts what it reads.
  Future<bool> get drawn {
    _picture;
    return _drawn;
  }

  late Future<bool> _drawn;

  @override
  GpuEngine get _engine => _batch._engine;

  /// Its picture on the engine: made by flushing its batch where it is not
  /// yet. ⛔No pass is handed a picture its batch holds unmade.
  Pointer<rust.GridPicture> get _picture {
    if (_given.ofIt == nullptr) {
      _batch.flush();
    }
    final made = _given.ofIt;
    if (made == nullptr) {
      throw GpuRefused('a grid tile its batch did not make');
    }
    return made;
  }

  /// Its pixels once the GPU is done — straight RGBA8, row by row.
  Uint8List read() {
    final count = width * height * 4;
    // ⚠️No test reaches the throw: a read fails only where the device does.
    return _readWhole(
          count,
          (bytes) =>
              rust.gridPictureRead(_engine._engine, _picture, bytes, count),
        ) ??
        (throw GpuRefused(_lastError()));
  }

  void free() {
    final made = _given.letGo();
    _batch._drop(this);
    if (made != nullptr) {
      rust.gridPictureFree(made);
    }
  }
}

/// [held] kept alive up to this call ([Finalizable]'s rule).
void _reachable(Finalizable held) {}

/// A tile laid on a view's screen: the part [from] of its [picture], in its
/// pixels, onto the part [onto] of the screen, in the screen's — each
/// (left, top, right, bottom).
typedef GpuGridLaid = ({
  GpuGridPicture picture,
  (double, double, double, double) from,
  (double, double, double, double) onto,
});

/// THE VIEW'S SCREEN OF FRAME GRID TILES (rust/src/kernels/timeline/grid/
/// lay.rs): the tiles a sheet's rows lay, onto what the view shows.
class GpuGridLay {
  /// The pass on [engine], compiled for a screen where it first lays onto
  /// one.
  GpuGridLay(GpuEngine engine)
    : this._(engine, rust.gridLayNew(engine._engine));

  /// The pass compiled on [engine], off this isolate, which goes on
  /// meanwhile, for a screen of BGRA texels where [bgra], of RGBA else —
  /// [GpuEngine.surface]'s.
  static Future<GpuGridLay> opening(
    GpuEngine engine, {
    required bool bgra,
  }) async => GpuGridLay._(
    engine,
    (await _compiledOff<rust.GridLay>(
      engine,
      _Bundle.gridLay,
      flag: bgra,
    )).made,
  );

  GpuGridLay._(this._engine, Pointer<rust.GridLay> lay)
    : _given = _Held(lay, 'a grid lay');

  final GpuEngine _engine;
  Pointer<rust.GridLay> get _lay => _given.ofIt;
  final _Held<rust.GridLay> _given;

  /// The pixels [rect] of [target] — (left, top, right, bottom) — clear,
  /// and each of [laid] over the pixels whose centres its `onto` holds, a
  /// later one over an earlier: handed to the engine's thread, this isolate
  /// waiting for none of it. Its failure — a rect past the target, a tile
  /// laid from past its picture or onto no box, a picture not made — is
  /// this isolate's next done's ([GpuEngine.done]): the one its screen
  /// puts its frame up by.
  ///
  /// 🚨WAITS FOR NO TURN (card a-grid-screen-present-blocks-the-ui-thread,
  /// 2026-12-08 — rust/src/kernels/timeline/grid/abi.rs,
  /// `gpu_engine_grid_lay`). ↩️It waited for its turn of the engine's
  /// thread, and threw where it failed, till then.
  void lay(
    GpuSurface target,
    (int, int, int, int) rect,
    List<GpuGridLaid> laid,
  ) => using((arena) {
    final (left, top, right, bottom) = rect;
    final edges = arena<Uint32>(4)
      ..asTypedList(4).setAll(0, [left, top, right, bottom]);
    final pictures = arena<Pointer<rust.GridPicture>>(_held(laid.length));
    final boxes = arena<Double>(_held(8 * laid.length));
    for (final (index, (:picture, :from, :onto)) in laid.indexed) {
      pictures[index] = _engine._its(picture)._picture;
      final (x0, y0, x1, y1) = from;
      final (u0, v0, u1, v1) = onto;
      boxes
          .asTypedList(8 * laid.length)
          .setAll(8 * index, [x0, y0, x1, y1, u0, v0, u1, v1]);
    }
    rust.gridLay(
      _lay,
      _engine._engine,
      _engine._toDrawOn(target, rect),
      edges,
      pictures,
      boxes,
      laid.length,
    );
  });

  /// The bytes it keeps between its lays — its tiles' records — for the
  /// memory census: as the last body on the engine's thread that held them
  /// told them, no hand on a pass a body may hold.
  int get keptBytes => rust.gridLayKeptBytes(_lay);

  /// What it keeps between its lays, let go of: the next makes its own.
  void letGoKept() => rust.gridLayLetGoKept(_lay, _engine._engine);

  void free() => rust.gridLayFree(_given.letGo());
}

/// Where a strip shows its sound, in the integers the waveform pass takes
/// (rust/src/kernels/timeline/wave `WaveView`): the strip pixel the
/// picture's first column (or row, running down) is; how many pixels long
/// the strip is, a column before its first or past its last showing what
/// the picture holds; pixels a frame, q8;
/// frames a second as a fraction; the peaks' buckets a second; frames into
/// the file before the strip starts; the strip's extent across, q8; the
/// gain, q16 (65536 is 1); the band's straight colour, r | g<<8 | b<<16 |
/// a<<24.
typedef GpuWaveView = ({
  int along0,
  int length,
  bool vertical,
  int frameQ8,
  int fpsNumerator,
  int fpsDenominator,
  int bucketsPerSecond,
  int leadingFrames,
  int acrossQ8,
  int gainQ16,
  int rgba,
});

/// A sound's peaks as the engine keeps them for [GpuGridBatch.wave]:
/// [lanes] lanes of [buckets] q16 peaks — round(min(|s|, 1) · 65535) —
/// each, let go of with the object, as a stamp's picture is
/// ([GpuStampPicture]): they are the sound's as long as the sound is.
final class GpuWavePeaks implements Finalizable, _OfAnEngine {
  /// [peaks]' lanes, all of one length, uploaded once. Throws for none, an
  /// empty one, lanes of different lengths, or more than the pass takes.
  factory GpuWavePeaks(GpuEngine engine, List<Uint16List> peaks) =>
      using((arena) {
        final buckets = peaks.isEmpty ? 0 : peaks.first.length;
        final count = peaks.length * buckets;
        final words = arena<Uint16>(_held(count));
        final all = words.asTypedList(_held(count));
        for (final (lane, values) in peaks.indexed) {
          if (values.length != buckets) {
            throw ArgumentError('lanes of ${values.length} and $buckets');
          }
          all.setAll(lane * buckets, values);
        }
        final made = rust.wavePeaksNew(
          engine._engine,
          words,
          peaks.length,
          buckets,
        );
        if (made == nullptr) {
          throw GpuRefused(_lastError());
        }
        final kept = GpuWavePeaks._(engine, made, peaks.length, buckets);
        // Its chains' bytes (rust WavePeaks::new): the buckets, and as many
        // again in the levels over them.
        _freed.attach(kept, made.cast(), externalSize: count * 2 * 2);
        return kept;
      });

  GpuWavePeaks._(this._engine, this._peaks, this.lanes, this.buckets);

  @override
  final GpuEngine _engine;
  final Pointer<rust.WavePeaks> _peaks;
  final int lanes;
  final int buckets;

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.WavePeaks>)>>(
      rust.wavePeaksFree,
    ).cast(),
  );
}

/// [argb] — a `Color`'s, A<<24|R<<16|G<<8|B — as the engine's colours
/// are: straight RGBA8, A<<24|B<<16|G<<8|R.
int gpuColourOf(int argb) =>
    argb & 0xFF00FF00 | (argb >> 16 & 0xFF) | (argb & 0xFF) << 16;

/// What a mask is laid under ([GpuStampLanding.landMask]): a colour, or a
/// gradient's colour at each pixel — rust/src/kernels/dab/abi.rs's
/// `PaintOf`, a tag and the numbers it reads.
sealed class GpuPaint {
  const GpuPaint();

  List<double> get _numbers;
}

/// [argb] — a `Color`'s — its alpha unread: a mask's byte is the alpha.
final class GpuColour extends GpuPaint {
  const GpuColour(this.argb);

  final int argb;

  @override
  List<double> get _numbers => [0, gpuColourOf(argb).toDouble()];
}

/// The shapes of a [GpuGradient].
enum GpuGradientShape { line, circle }

/// [start] at [from], [end] at [to] and past it — and, along a line,
/// [start] behind [from] —, canvas pixels; each colour a `Color`'s ARGB,
/// straight.
final class GpuGradient extends GpuPaint {
  const GpuGradient({
    required this.shape,
    required this.from,
    required this.to,
    required this.start,
    required this.end,
  });

  final GpuGradientShape shape;
  final (double, double) from;
  final (double, double) to;
  final int start;
  final int end;

  @override
  List<double> get _numbers => [
    1,
    switch (shape) {
      GpuGradientShape.line => 0,
      GpuGradientShape.circle => 1,
    },
    from.$1,
    from.$2,
    to.$1,
    to.$2,
    gpuColourOf(start).toDouble(),
    gpuColourOf(end).toDouble(),
  ];
}

/// [values] as floats of [arena]'s.
Pointer<Float> _floats(Arena arena, List<double> values) =>
    arena<Float>(_held(values.length))
      ..asTypedList(values.length).setAll(0, values);

/// [affine], checked to be the six floats a placement is.
List<double> _six(List<double> affine) {
  if (affine.length != 6) {
    throw ArgumentError('a placement of ${affine.length}, not 6');
  }
  return affine;
}

/// What a C entry answering whether it did answered: nothing, or its last
/// error thrown.
void _done(bool done) {
  if (!done) {
    throw GpuRefused(_lastError());
  }
}

/// The walked tile whose words start at [at] of [words].
GpuTileInk _walkedAt(Int32List words, int at) =>
    (column: words[at], row: words[at + 1], box: _inkBoxAt(words, at + 2));

/// The box whose four words — its left, top, right and bottom
/// (rust/src/kernels/cel_pixel/ink.rs, `InkBox::words`) — start at [at] of
/// [words]: none where they are four 0s, no right past its left.
GpuInkBox? _inkBoxAt(Int32List words, int at) {
  final [left, top, right, bottom] = words.sublist(at, at + 4);
  return right > left
      ? (left: left, top: top, right: right, bottom: bottom)
      : null;
}

/// The closed contours of the pixels [ends] hold — row `r`'s
/// `ends[offsets[r] .. offsets[r + 1]]`, a start and an end in turn,
/// columns from the left of a box [width] wide — on the pixel grid, walked
/// by the engine (rust/src/kernels/mask/contours.rs): contour `c`'s points
/// are `points[2 * starts[c] .. 2 * starts[c + 1]]`, a column and a line in
/// turn from the box's top-left corner, in the order the scan met them. No
/// device is asked. Throws [GpuRefused] where the runs are none of such a
/// box.
({Uint32List starts, Int32List points}) contoursOfRuns({
  required Uint32List offsets,
  required Uint32List ends,
  required int width,
}) => using((arena) {
  final rows = offsets.length - 1;
  final counts = arena<UintPtr>(2);
  final offsetsAt = arena<Uint32>(offsets.length)
    ..asTypedList(offsets.length).setAll(0, offsets);
  final endsAt = arena<Uint32>(_held(ends.length))
    ..asTypedList(ends.length).setAll(0, ends);
  final contours = rust.runContours(
    offsetsAt,
    rows,
    endsAt,
    ends.length,
    width,
    counts,
  );
  if (contours == nullptr) {
    throw GpuRefused(_lastError());
  }
  try {
    final (lines, points) = (counts[0], counts[1]);
    final startsAt = arena<Uint32>(lines + 1);
    final pointsAt = arena<Int32>(_held(2 * points));
    rust.runContoursRead(contours, startsAt, pointsAt);
    return (
      starts: Uint32List.fromList(startsAt.asTypedList(lines + 1)),
      points: Int32List.fromList(pointsAt.asTypedList(2 * points)),
    );
  } finally {
    rust.runContoursFree(contours);
  }
}, malloc);

/// The fingerprint of [bytes] by the engine's own code — for bytes read off
/// Flutter's screen, so they are compared as the GPU's are.
int fingerprintBytes(Uint8List bytes) => using((arena) {
  final buffer = _bytes(arena, bytes);
  return rust.fingerprintBytes(buffer, bytes.length);
});

/// [running] with the first [length] bytes of [bytes] folded in — the CRC
/// [fingerprintBytes] takes, kept as a chunked one is: inverted, starting
/// from `0xFFFFFFFF`. Read where the bytes lie, without a copy.
///
/// ⚠️A slice at a time ([_crcSlice]): a leaf call holds its isolate out of
/// every safepoint while it runs, so one call over a whole file would hold
/// a collection of the isolate group — the UI's among it — for as long.
int crc32Update(int running, Uint8List bytes, int length) {
  var folded = running;
  for (var at = 0; at < length; at += _crcSlice) {
    final slice = Uint8List.sublistView(
      bytes,
      at,
      at + _crcSlice < length ? at + _crcSlice : length,
    );
    folded = rust.crc32Update(folded, slice.address, slice.length);
  }
  return folded;
}

/// The most [crc32Update] reads in one leaf call: a millisecond's worth,
/// well under a frame, at a gigabyte a second.
const int _crcSlice = 1 << 20;

/// A Flutter external texture that shows [front], or [back] once [show]
/// picks slot 1 — every platform's way to the screen: the engine makes the
/// texture, Flutter shows it. Windows', iOS', macOS' and Linux' through
/// the texture shim (src/texture_shim.dart); Android's through the plugin
/// (GpuEnginePlugin.kt, `register`), as a texture of the AHardwareBuffer
/// the surface lives in.
///
/// 🚨ON ANDROID A TEXTURE SHOWS ONE BUFFER FOR ITS LIFE, so it takes no
/// [back]: a picture changes by showing another texture, never under one
/// id (Anicel's Flutter patch 0006, `createHardwareBufferTexture`; card
/// panning-then-pen-jumps-the-android-canvas-a-frame — a buffer swapped
/// under one id was taken up by the raster a frame apart from where the
/// layer tree placed it).
class SharedTexture {
  static Future<SharedTexture> register(
    GpuSurface front, {
    GpuSurface? back,
  }) async {
    if (Platform.isAndroid) {
      if (back != null) {
        throw GpuRefused('an Android texture shows one buffer, not two');
      }
      // A refusal is the plugin's words (GpuEnginePlugin.kt), refused as
      // every platform's is: by name, for the screen to say (the app's
      // ScreenTexture.path). ↩️It came up as the channel's own exception,
      // which no one caught: unhandled, and the debug path row read the way
      // as if it had stood (검증 2026-11-24 01:42, card
      // the-galaxy-tab-canvas-went-slow-on-build-1095).
      final int? id;
      try {
        id = await _plugin.invokeMethod<int>('register', {
          'buffer': front._handle.address,
          'readSignal': Native.addressOf<
            NativeFunction<Void Function(Int64, Int32, Uint64)>
          >(rust.screenRead).address,
        });
      } on PlatformException catch (refused) {
        throw GpuRefused(refused.message ?? refused.code);
      }
      return SharedTexture._(id!);
    }
    final id = shim.textureRegister(
      front._handle,
      back?._handle ?? nullptr,
      front.width,
      front.height,
      front.bgra,
    );
    if (id < 0) {
      throw GpuRefused('Flutter refused the texture');
    }
    return SharedTexture._(id);
  }

  // Kept before Flutter can paint it: nothing is painted of an id till a
  // layer names it, and none can before [register] answers it.
  SharedTexture._(this.id) {
    rust.screenReadsKeep(id);
  }

  final int id;

  /// How many of this texture's paints Flutter's raster has submitted and
  /// its GPU has not yet read (rust/src/screen_reads.rs) — none where
  /// Flutter tells nothing: a stock engine, and every platform's texture
  /// but Android's ([untold]) — Windows' tells of its frames, and not of a
  /// texture ([FluttersFrames]).
  int get unread => rust.screenUnread(id);

  /// Why this platform's texture can tell no read of Flutter's GPU — [unread]
  /// is then always 0 and a screen draws by its frames alone — in the
  /// adapter's own words, for the frame statistics' `wait` line: null where
  /// it tells: Android's by patch 0007, Windows' by patch 0015 where the
  /// Flutter that runs is Anicel's ([FluttersFrames.told]).
  ///
  /// 🗣️관제 2026-11-24 (card every-platform-knows-the-screen-was-read ②,
  /// 유저 11-23 「전플랫폼 최대한 통일하는방향으로」): one law, the Dart
  /// side's (the app's ScreenTurns); an adapter has only how it knows, and
  /// one that cannot says why by name. Each why is read off Flutter 3.47.4's
  /// source (the card's table, 11-24 11:15). Android's GL texture tells too
  /// since patch 0008, by a fence behind each frame — but on OpenGL ES 2,
  /// which has no fences, it tells nothing, and that is not told apart
  /// here: no adapter of Android's knows which context Flutter drew by.
  static String? get untold => untoldOn(
    Platform.operatingSystem,
    flutterTells: FluttersFrames.told,
  );

  /// [untold] on [os], whose Flutter tells what its GPU has read where
  /// [flutterTells] — asked of Windows' alone, the one adapter whose
  /// engine may be stock or Anicel's.
  @visibleForTesting
  static String? untoldOn(String os, {bool flutterTells = false}) =>
      switch (os) {
        'android' => null,
        // Patch 0015: its frames by their numbers, each passed by a fence.
        'windows' when flutterTells => null,
        // A stock engine's: a surface descriptor's release_callback is
        // called as it is bound, before the GPU reads it
        // (windows/external_texture_d3d.cc:112-115).
        'windows' => 'D3D 는 묶을 때 알린다',
        // Populated once a frame is marked available, told nothing after
        // the draw (embedder/embedder_external_texture_gl.cc:45 · 203).
        'linux' => 'FlTextureGL 은 알리지 않는다',
        // copyPixelBuffer hands a buffer over and is told nothing after.
        'macos' || 'ios' => 'FlutterTexture 는 알리지 않는다',
        _ => '알림 없음',
      };

  /// Shows slot 0 (front) or 1 (back) on the next frame. On Android the
  /// texture's one buffer is what it shows each paint: nothing to tell.
  bool show(int slot) => Platform.isAndroid || shim.textureShow(id, slot);

  /// The number of the first of Flutter's frames to read it since [show] —
  /// null till one has, and where Flutter numbers none ([FluttersFrames]).
  int? get firstReadIn {
    if (!FluttersFrames.told) {
      return null;
    }
    final frame = shim.textureFirstReadIn(id);
    return frame == 0 ? null : frame;
  }

  /// Flutter must no longer show the texture — done once Flutter reads
  /// none of it any more, where the platform tells when that is, and at
  /// once where it does not. 🚨THE SURFACES IT WAS REGISTERED WITH ARE
  /// FREED AFTER THAT, NEVER BEFORE (the app's `outOfFluttersHands`).
  ///
  /// Windows tells: an unregistered texture is let go on Flutter's raster
  /// thread, and its completion says so
  /// (flutter_windows_texture_registrar.cc, `UnregisterTexture`). Till
  /// then Flutter may open a surface's shared handle — at the texture's
  /// first paint, not as it is registered (external_texture_d3d.cc,
  /// `handle != last_surface_handle_`) —, and a handle closed under it
  /// fails to open, or, its value given to a surface made since, opens
  /// that one. On Linux nothing tells the plugin when Flutter stops
  /// drawing it (linux/gpu_engine_plugin.cc); ⏳Android's, iOS' and
  /// macOS' are not read for when they let a buffer go.
  Future<void> unregister() {
    rust.screenReadsForget(id);
    if (Platform.isAndroid) {
      unawaited(_plugin.invokeMethod<void>('release', {'textureId': id}));
      return Future.value();
    }
    if (Platform.isWindows) {
      return _LetGoByFlutter.of(id);
    }
    shim.textureUnregister(id);
    return Future.value();
  }
}

/// 🚨FLUTTER'S OWN FRAMES, NUMBERED, AND A FENCE THAT PASSES EACH ONCE ITS
/// GPU IS THROUGH WITH IT: what a screen asks before it draws over a surface
/// one of them reads ([GpuEngine.isThroughWithFlutters]). Windows' alone,
/// where the Flutter that runs is Anicel's — patch 0015, asked by name
/// (windows/gpu_engine_plugin_c_api.cpp).
abstract final class FluttersFrames {
  /// The frames a test has Flutter draw: the number of the last, and of the
  /// last its GPU is through with.
  @visibleForTesting
  static ({int Function() drawn, int Function() through})? debugFrames;

  static Pointer<Void> get _fence =>
      _asked ??= shim.fluttersFramesFence?.call() ?? nullptr;
  static Pointer<Void>? _asked;

  /// Whether there is such a fence.
  static bool get told => debugFrames != null || _fence != nullptr;

  /// The number of the frame Flutter drew last, its commands with the GPU —
  /// 0 where none is [told].
  static int get drawn => switch (debugFrames) {
    final frames? => frames.drawn(),
    null => told ? shim.fluttersFramesDrawn() : 0,
  };
}

/// Windows' textures on their way out of Flutter's hands, each done as
/// Flutter says it reads none of it any more ([SharedTexture.unregister]).
abstract final class _LetGoByFlutter {
  static final Map<int, Completer<void>> _going = {};

  /// Told on Flutter's raster thread — or the one that asked, where
  /// Flutter held no such texture — and heard on this isolate, a turn
  /// later: it keeps no isolate alive for it.
  static final NativeCallable<Void Function(Int64)> _told =
      NativeCallable<Void Function(Int64)>.listener(_heard)
        ..keepIsolateAlive = false;

  static void _heard(int id) => _going.remove(id)?.complete();

  static Future<void> of(int id) {
    final going = _going[id] = Completer<void>();
    shim.textureUnregisterTold(id, _told.nativeFunction);
    return going.future;
  }
}

/// How a plugin's value — four doubles a parameter — becomes the words it
/// reads, beside the floats it may read them as; its index is the engine's
/// code (rust/src/kernels/plugin/abi.rs: WHOLE · FIXED · CHANNELS).
enum GpuPluginValue {
  /// A whole number: a menu's choice, a checkbox's 0 or 1, a layer's slot
  /// or -1.
  whole,

  /// Q.16: a number, an angle, a length in pixels, a point's canvas pixels.
  fixed,

  /// 16 bits a channel: a colour's four, each on 0..=1.
  channels,
}

/// What a plugin is asked with: its values, four doubles a parameter each
/// read as its kind says, the moment — the frame's number, its time in
/// seconds, the frames a second and the output pixels a canvas pixel —,
/// and how large the paper it draws on is, in output pixels.
typedef GpuPluginAsked = ({
  Float64List values,
  List<GpuPluginValue> kinds,
  int frame,
  double time,
  double rate,
  double scale,
  ({int width, int height}) paper,
});

/// How far past itself a plugin reads to each side, in output pixels.
typedef GpuPluginReach = ({int left, int top, int right, int bottom});

/// A GPU fx plugin the device compiled (rust/src/kernels/plugin/abi.rs):
/// asked its reach on the CPU, run over a picture on the device. Each
/// invocation of a run is cut once it spends its share — a count of the
/// plugin's instructions, the same on every device, each pixel's its own
/// (🗣️an-endless-plugin-stalls-the-app-Q19).
class GpuPlugin {
  GpuPlugin._(this._engine, Pointer<rust.Plugin> plugin)
    : _given = _Held(plugin, 'a plugin'),
      readsTheMoment = rust.pluginReadsTheMoment(plugin);

  /// [source], the plugin's WGSL, checked, counted and compiled on
  /// [engine] — or the refusal's words thrown. Where [cut] is false the
  /// device compiles it with no count, so no run of it is cut on the
  /// device (🗣️-Q18 「설정에 『끊지 않음』」).
  factory GpuPlugin.open(GpuEngine engine, String source, {bool cut = true}) =>
      GpuPlugin._(engine, _opened(engine._engine, utf8.encode(source), cut));

  /// [GpuPlugin.open] off this isolate, which goes on meanwhile — the
  /// refusal's words thrown as it ends. 🔬The check and the count alone
  /// (fx_wgsl) took 79 ms of a plugin of 2,000 statements and 934 ms of
  /// one of 8,000, and the device's compile 0.7–11.7 s more (Surface Pro
  /// 11, 11-08 · 11-12): an-endless-plugin-stalls-the-app A5.
  static Future<GpuPlugin> opening(
    GpuEngine engine,
    String source, {
    bool cut = true,
  }) async => GpuPlugin._(
    engine,
    (await _compiledOff<rust.Plugin>(
      engine,
      _Bundle.plugin,
      flag: cut,
      source: utf8.encode(source),
    )).orRefused,
  );

  /// Whether this build reads a plugin that needs the Anicel [version]
  /// names — `1.0.1`, as the SDK's `anicel-fx pack` writes it — by the
  /// SDK's own table; null where [version] names none. No device is asked.
  static bool? readsAnicel(String version) => using((arena) {
    final text = utf8.encode(version);
    return switch (rust.pluginReadsAnicel(_bytes(arena, text), text.length)) {
      1 => true,
      0 => false,
      _ => null,
    };
  });

  /// The open of [source]'s bytes on [on], as [cut] says.
  static Pointer<rust.Plugin> _opened(
    Pointer<rust.Engine> on,
    Uint8List source,
    bool cut,
  ) => using((arena) {
    final at = _bytes(arena, source);
    final plugin = rust.pluginOpen(on, at, source.length, cut);
    if (plugin == nullptr) {
      throw GpuRefused(_lastError());
    }
    return plugin;
  });

  final GpuEngine _engine;
  Pointer<rust.Plugin> get _plugin => _given.ofIt;
  final _Held<rust.Plugin> _given;

  /// Whether the plugin reads the moment — the frame's number or its time
  /// (fx_wgsl's `Kernel::reads_the_moment`): one that does not draws the
  /// same picture of the same values at every frame. Read as it opens.
  final bool readsTheMoment;

  /// The plugin's picture over what [read] kept of a chain — its tiles,
  /// and its rows' as the layers its layer values name, by slot — at
  /// [picture], its place in the plug-in's pixels (the paper's), which lie
  /// [at] from the tiles' grid; with [asked], each pixel spending no more
  /// than [share]: the chain's rectangle of tiles on the device, clear
  /// past the picture and wherever its alpha is 0, told once the last of
  /// its cuts is read — or why not, as [GpuRefused]: a value past what the
  /// plugin reads or a side below 0, no plan ran through the read, the run
  /// cut, or the device failed. A plugin opened not to be cut runs whole,
  /// in chunks sized as [share]'s are. Refused where another engine made
  /// [read] ([_OfAnEngine]). Waits for none of it, and nor does the
  /// engine's thread (rust/src/kernels/plugin/abi.rs,
  /// `gpu_engine_plugin_render_read_unwaited`): it and [read] are its
  /// caller's to keep till it is told.
  ///
  /// [since] a run before it over the same picture, values and moment, the
  /// rectangle it made is of the tiles it drew again — the rest are as
  /// that run made them (the engine's `Since`).
  ///
  /// Once it is [givenUp] no more of it goes to the device, and it is told
  /// as one that failed.
  Future<GpuPluginMade> rendered(
    GpuChainRead read,
    ({int left, int top, int width, int height}) picture,
    (int, int) at,
    GpuPluginAsked asked, {
    required int share,
    GpuPluginSince? since,
    GpuGivenUp? givenUp,
  }) {
    _whole(asked);
    final over = _engine._its(read)._read;
    return _ranApart(_engine, givenUp, (arena, run, number) {
      final (:left, :top, :width, :height) = picture;
      final place = arena<Int32>(4)
        ..asTypedList(4).setAll(0, [left, top, width, height]);
      final (dx, dy) = at;
      final shift = arena<Int32>(2)..asTypedList(2).setAll(0, [dx, dy]);
      final changed = switch (since) {
        null => nullptr.cast<Int32>(),
        (
          changed: (:final x0, :final y0, :final columns, :final rows),
          far: _,
        ) =>
          arena<Int32>(4)..asTypedList(4).setAll(0, [x0, y0, columns, rows]),
      };
      return rust.pluginRenderReadUnwaited(
        _plugin,
        _engine._engine,
        over,
        place,
        shift,
        _doubles(arena, asked.values),
        _kinds(arena, asked.kinds),
        asked.kinds.length,
        _at(arena, asked),
        share,
        changed,
        since?.far ?? 0,
        run.givenUp,
        run.rect,
        run.far,
        run.out,
        _runs.told,
        number,
      );
    });
  }

  /// A step run apart on [engine] — a plug-in's ([rendered]) or a camera
  /// lens blur's ([GpuComposite.lensRendered]) — handed over by [handOver]
  /// with the number it is told by and where it writes what it made: told
  /// once it has, or why not, as [GpuRefused] — refused as it was asked
  /// where [handOver] answers false. Heard, till then, whether it is
  /// [givenUp].
  static Future<GpuPluginMade> _ranApart(
    GpuEngine engine,
    GpuGivenUp? givenUp,
    bool Function(Arena arena, _PluginRun run, int number) handOver,
  ) {
    final run = (
      told: Completer<GpuPluginMade>(),
      engine: engine,
      out: malloc<Pointer<rust.PluginMade>>()..value = nullptr,
      rect: malloc<Int32>(4),
      far: malloc<Uint32>()..value = 0,
      givenUp: malloc<Uint32>()..value = 0,
      heard: givenUp,
    );
    givenUp?._tells(run.givenUp);
    String? refused;
    _runs.handing(
      run,
      (number) => using((arena) {
        if (handOver(arena, run, number)) {
          return 1;
        }
        refused = _lastError();
        return 0;
      }),
    );
    if (refused case final why?) {
      _letGoOf(run);
      return Future.error(GpuRefused(why));
    }
    return run.told.future;
  }

  /// The runs on their way ([_ranApart]), each told by its number once the
  /// last of its cuts is read — or that it failed —, what it made, its
  /// rectangle and how far it read written first.
  static final _runs = _Told<_PluginRun>((_, run, ran) {
    final made = run.out.value;
    final [x0, y0, columns, rows] = run.rect.asTypedList(4);
    final far = run.far.value;
    _letGoOf(run);
    if (!ran) {
      run.told.completeError(
        _toldRefused(run.engine, 'a run apart was cut or failed'),
      );
      return;
    }
    run.told.complete(
      GpuPluginMade._(
        run.engine,
        made,
        (x0: x0, y0: y0, columns: columns, rows: rows),
        far,
      ),
    );
  });

  /// Frees what [run] was written to.
  static void _letGoOf(_PluginRun run) {
    run.heard?._tellsNoMore(run.givenUp);
    malloc
      ..free(run.givenUp)
      ..free(run.out)
      ..free(run.rect)
      ..free(run.far);
  }

  /// How far past itself the plugin reads, for [asked] — spending no more
  /// than [share] — or why not thrown: a moment past what the plugin reads,
  /// or the reach cut.
  GpuPluginReach reach(GpuPluginAsked asked, {required int share}) =>
      using((arena) {
        _whole(asked);
        final sides = arena<Uint32>(4);
        final said = rust.pluginReach(
          _plugin,
          _doubles(arena, asked.values),
          _kinds(arena, asked.kinds),
          asked.kinds.length,
          _at(arena, asked),
          share,
          sides,
        );
        if (!said) {
          throw GpuRefused(_lastError());
        }
        final [left, top, right, bottom] = sides.asTypedList(4);
        return (left: left, top: top, right: right, bottom: bottom);
      });

  /// Throws where [asked] has other than four values a kind: the engine
  /// reads as many as the kinds say.
  static void _whole(GpuPluginAsked asked) {
    if (asked.values.length != 4 * asked.kinds.length) {
      throw ArgumentError(
        '${asked.values.length} values for ${asked.kinds.length} kinds',
      );
    }
  }

  static Pointer<Uint32> _kinds(Arena arena, List<GpuPluginValue> kinds) =>
      arena<Uint32>(_held(kinds.length))
        ..asTypedList(kinds.length).setAll(0, [
          for (final kind in kinds) kind.index,
        ]);

  static Pointer<Double> _at(Arena arena, GpuPluginAsked asked) =>
      _doubles(arena, [
        asked.frame.toDouble(),
        asked.time,
        asked.rate,
        asked.scale,
        asked.paper.width.toDouble(),
        asked.paper.height.toDouble(),
      ]);

  /// Lets the compiled plugin go; it is asked nothing after.
  void free() => rust.pluginFree(_given.letGo());
}

/// What changed of a run's pictures since a run before it over the same
/// picture, values and moment — the tiles under [changed], whose input or
/// layers changed, by the first's column and row on the grid and how many
/// columns and rows — and how far that run read ([GpuPluginMade.far]).
typedef GpuPluginSince = ({
  ({int x0, int y0, int columns, int rows}) changed,
  int far,
});

/// What a lens blur run apart is run since ([GpuComposite.lensRendered]):
/// what a run of the same lens over the same picture [made], and the tiles
/// under [changed] since, as a plug-in's ([GpuPluginSince]) — how far it
/// reads its own to say.
typedef GpuLensSince = ({
  GpuPluginMade made,
  ({int x0, int y0, int columns, int rows}) changed,
});

/// A plug-in's run on its way ([GpuPlugin.rendered]): what it is told by,
/// the engine it is on, and where what it made, its rectangle of tiles and
/// how far its picture read are written.
typedef _PluginRun = ({
  Completer<GpuPluginMade> told,
  GpuEngine engine,
  Pointer<Pointer<rust.PluginMade>> out,
  Pointer<Int32> rect,
  Pointer<Uint32> far,
  Pointer<Uint32> givenUp,
  GpuGivenUp? heard,
});

/// Whether nobody waits any more for the runs apart it is handed to
/// ([GpuPlugin.rendered], [GpuComposite.lensRendered]): given up, no more of
/// one goes to the device than the few chunks on their way, and what is
/// asked after it is begun behind those.
///
/// Or whether nobody does yet: run [ahead] of what they are for, they go to
/// the device in parts no longer than a screen's picture, so that whatever is
/// asked meanwhile stands behind no more than that.
final class GpuGivenUp {
  GpuGivenUp({this.isAhead = false});

  /// Whether nobody waits for them yet.
  final bool isAhead;

  /// Whether it is ([giveUp]).
  bool get isSo => _isSo;
  bool _isSo = false;

  /// The words of the runs on their way, each the engine reads its own.
  final Set<Pointer<Uint32>> _words = {};

  void giveUp() {
    _isSo = true;
    _words.forEach(_says);
  }

  void _tells(Pointer<Uint32> word) {
    _says(word);
    _words.add(word);
  }

  /// Writes [word] as the engine reads it (rust/src/kernels/plugin/pace.rs,
  /// `GivenUp`).
  void _says(Pointer<Uint32> word) => word.value = switch ((_isSo, isAhead)) {
    (true, _) => 1,
    (false, true) => 2,
    (false, false) => 0,
  };

  void _tellsNoMore(Pointer<Uint32> word) => _words.remove(word);
}

/// What a step run apart made over a chain's rectangle, on the GPU: a
/// plug-in's straight RGBA8 tiles of [rect] — the chain's rectangle, or of
/// it the tiles a run since another drew again — to [land]; a lens blur's
/// picture over it, unrounded where a binding holds it, for the plans to
/// put as it is ([GpuPlan.chainMade]). [rect] is its first tile's column
/// and row, and how many columns and rows of tiles it spans.
///
/// Freed by [free], or with the object where nothing freed it: a lens
/// blur's lives as long as the step that keeps it (the app's
/// `FxPluginStages`), and each plan that puts it holds it apart.
class GpuPluginMade implements _OfAnEngine, Finalizable {
  factory GpuPluginMade._(
    GpuEngine engine,
    Pointer<rust.PluginMade> made,
    ({int x0, int y0, int columns, int rows}) rect,
    int far,
  ) {
    final it = GpuPluginMade._of(engine, made, rect, far);
    _freed.attach(
      it,
      made.cast(),
      detach: it,
      externalSize: rust.pluginMadeBytesOf(made),
    );
    return it;
  }

  GpuPluginMade._of(
    this._engine,
    Pointer<rust.PluginMade> made,
    this.rect,
    this.far,
  ) : _given = _Held(made, 'what a plugin made');

  static final NativeFinalizer _freed = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(Pointer<rust.PluginMade>)>>(
      rust.pluginMadeFree,
    ).cast(),
  );

  /// The bytes of what every step run apart made and none freed yet,
  /// counted by the engine where it hands one over and frees it — a
  /// plug-in's freed as it lands, a lens blur's kept.
  static int get liveBytes => rust.pluginMadeBytes();

  @override
  final GpuEngine _engine;
  Pointer<rust.PluginMade> get _made => _given.ofIt;
  final _Held<rust.PluginMade> _given;
  final ({int x0, int y0, int columns, int rows}) rect;

  /// The farthest its picture's pixels asked a picture for from their own,
  /// across or down — what a run since it is told ([GpuPluginSince]).
  final int far;

  /// The engine that made it — what the app asks before it lands or puts
  /// it (`isTheAppsEngine`): what an engine the app let go made lands
  /// nowhere, and no plan puts it.
  GpuEngine get engine => _engine;

  /// Puts each of its tiles [asks] names — by their column and row on the
  /// grid, in [rect] — in a fresh slot of [cel] of [pool], as a landing
  /// puts what it made: the engine's alone, with no wait for the GPU. Each
  /// landed is [GpuChange.inked]. As many of [asks], the first, as [pool]
  /// has room for. A lens blur's lands nowhere: a plan puts it as it is
  /// ([GpuPlan.chainMade]).
  List<GpuLanded> land(GpuPool pool, int cel, List<GpuTileAsk> asks) =>
      _landed(
        asks,
        (_, coordinates, _, places, changes, inks) => rust.pluginMadeLand(
          _engine._engine,
          _made,
          _engine._its(pool)._pool,
          cel,
          coordinates,
          asks.length,
          places,
          changes,
          inks,
        ),
      );

  /// Lets go of it now, on its engine's thread, waiting for none of it —
  /// its finalizer detached.
  void free() {
    final made = _given.letGo();
    _freed.detach(this);
    rust.pluginMadeFree(made);
  }
}
