// Bindings to the texture shim, which every platform whose engine makes
// the texture Flutter shows exports by the same names: the Windows plugin
// DLL Flutter loads beside the runner (windows/gpu_engine_plugin_c_api.cpp),
// the iOS and macOS pod compiled into the app (darwin/Classes/
// GpuEnginePlugin.m) and the Linux plugin library the runner links
// (linux/gpu_engine_plugin.cc).
import 'dart:ffi';
import 'dart:io';

final DynamicLibrary _shim = Platform.isWindows
    ? DynamicLibrary.open('gpu_engine_plugin.dll')
    : Platform.isLinux
    ? DynamicLibrary.open('libgpu_engine_plugin.so')
    : DynamicLibrary.process();

/// Windows' alone: Flutter names its adapter by LUID only there.
final int Function() flutterAdapterLuid = _shim
    .lookupFunction<Uint64 Function(), int Function()>(
      'gpu_engine_flutter_adapter_luid',
    );

/// Windows' alone: lets go of the device the runner had the shim make as
/// the process started (GpuEnginePluginCApiWarmTheDriver) — nothing where
/// none is held. Null in a process no runner started, which loaded no
/// shim: looked for among the modules loaded ([DynamicLibrary.process]),
/// not opened by name, which throws where the DLL is not there
/// (`flutter test`'s).
final void Function()? letTheLaunchesDeviceGo =
    _isLoadedWith(_letTheLaunchesDeviceGo)
    ? _shim.lookupFunction<Void Function(), void Function()>(
        _letTheLaunchesDeviceGo,
      )
    : null;

const _letTheLaunchesDeviceGo = 'gpu_engine_let_the_launches_device_go';

/// Whether a runner has loaded Windows' shim, with [symbol] in it.
bool _isLoadedWith(String symbol) =>
    Platform.isWindows && DynamicLibrary.process().providesSymbol(symbol);

final int Function(Pointer<Void>, Pointer<Void>, int, int, bool)
textureRegister = _shim
    .lookupFunction<
      Int64 Function(Pointer<Void>, Pointer<Void>, Uint32, Uint32, Bool),
      int Function(Pointer<Void>, Pointer<Void>, int, int, bool)
    >('gpu_engine_texture_register');

final bool Function(int, int) textureShow = _shim
    .lookupFunction<Bool Function(Int64, Int32), bool Function(int, int)>(
      'gpu_engine_texture_show',
    );

/// Windows' alone: the number of the first of Flutter's frames to read the
/// texture since it was shown last ([textureShow]) — 0 till one has.
final int Function(int) textureFirstReadIn = _shim
    .lookupFunction<Uint64 Function(Int64), int Function(int)>(
      'gpu_engine_texture_first_read_in',
    );

/// Windows' alone: the fence that passes each of Flutter's frames once its
/// GPU has drawn it (Anicel's patch 0015) — a null pointer on a stock
/// engine, no function in a process no runner started
/// ([letTheLaunchesDeviceGo]).
final Pointer<Void> Function()? fluttersFramesFence =
    _isLoadedWith(_fluttersFramesFence)
    ? _shim.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
        _fluttersFramesFence,
      )
    : null;

const _fluttersFramesFence = 'gpu_engine_flutters_frames_fence';

/// Windows' alone: the number of the frame Flutter drew last.
final int Function() fluttersFramesDrawn = _shim
    .lookupFunction<Uint64 Function(), int Function()>(
      'gpu_engine_flutters_frames_drawn',
      isLeaf: true,
    );

/// Linux', iOS' and macOS': Windows' is told when Flutter has let the
/// texture go ([textureUnregisterTold]).
final void Function(int) textureUnregister = _shim
    .lookupFunction<Void Function(Int64), void Function(int)>(
      'gpu_engine_texture_unregister',
    );

/// Windows' alone: takes the texture out of Flutter's hands and tells the
/// function its id once Flutter reads none of it any more — on Flutter's
/// raster thread, or the one that asks where Flutter holds no such
/// texture.
final void Function(int, Pointer<NativeFunction<Void Function(Int64)>>)
textureUnregisterTold = _shim
    .lookupFunction<
      Void Function(Int64, Pointer<NativeFunction<Void Function(Int64)>>),
      void Function(int, Pointer<NativeFunction<Void Function(Int64)>>)
    >('gpu_engine_texture_unregister_told');

/// Windows' alone: what ANGLE's D3D11 sees of a shared handle.
final bool Function(
  Pointer<Void>,
  Pointer<Uint32>,
  Pointer<Uint32>,
  Pointer<Uint32>,
)
inspectShared = _shim
    .lookupFunction<
      Bool Function(
        Pointer<Void>,
        Pointer<Uint32>,
        Pointer<Uint32>,
        Pointer<Uint32>,
      ),
      bool Function(
        Pointer<Void>,
        Pointer<Uint32>,
        Pointer<Uint32>,
        Pointer<Uint32>,
      )
    >('gpu_engine_inspect_shared');
