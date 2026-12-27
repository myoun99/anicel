#ifndef FLUTTER_PLUGIN_GPU_ENGINE_PLUGIN_C_API_H_
#define FLUTTER_PLUGIN_GPU_ENGINE_PLUGIN_C_API_H_

#include <flutter_plugin_registrar.h>
#include <flutter_windows.h>

#include <stdint.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define FLUTTER_PLUGIN_EXPORT __declspec(dllexport)
#else
#define FLUTTER_PLUGIN_EXPORT __declspec(dllimport)
#endif

#if defined(__cplusplus)
extern "C" {
#endif

FLUTTER_PLUGIN_EXPORT void GpuEnginePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);

// Called by the runner as the process starts, before Flutter's engine is
// made: makes a D3D12 device on the adapter |preference| has Flutter take,
// on a thread of its own, and holds it -- so the driver is up when the GPU
// engine opens its own device there -- till Dart lets it go
// (gpu_engine_let_the_launches_device_go) or Flutter names another
// adapter as it registers this plugin.
FLUTTER_PLUGIN_EXPORT void GpuEnginePluginCApiWarmTheDriver(
    FlutterDesktopGpuPreference preference);

// Called by the runner on the platform thread once Flutter's screen stands
// again after its context was lost (patch 0005): asks Flutter again which
// adapter it draws with -- a driver reset gives the GPU a new LUID -- so
// gpu_engine_flutter_adapter_luid names the one it stands on now.
FLUTTER_PLUGIN_EXPORT void GpuEnginePluginCApiTheScreenStoodAgain(void);

// Bound from Dart with dart:ffi (lib/src/texture_shim.dart).

// The LUID of the adapter Flutter draws with, high part in the upper 32
// bits; 0 when Flutter gave none.
FLUTTER_PLUGIN_EXPORT uint64_t gpu_engine_flutter_adapter_luid(void);

// Lets go of the device GpuEnginePluginCApiWarmTheDriver made, and of any
// it is still making -- nothing where none is held.
FLUTTER_PLUGIN_EXPORT void gpu_engine_let_the_launches_device_go(void);

// Registers a texture Flutter reads from DXGI shared handle |front|, or
// from |back| once gpu_engine_texture_show picks slot 1 (|back| may be
// null). |bgra| names the texels' order. Returns the texture id, or -1.
FLUTTER_PLUGIN_EXPORT int64_t gpu_engine_texture_register(void* front,
                                                          void* back,
                                                          uint32_t width,
                                                          uint32_t height,
                                                          bool bgra);

// Shows slot 0 (front) or 1 (back) on the next frame.
FLUTTER_PLUGIN_EXPORT bool gpu_engine_texture_show(int64_t texture_id,
                                                   int32_t slot);

// The number of the first of Flutter's frames to read the texture since
// gpu_engine_texture_show showed it last, as
// gpu_engine_flutters_frames_drawn counts them -- 0 till one has.
FLUTTER_PLUGIN_EXPORT uint64_t gpu_engine_texture_first_read_in(
    int64_t texture_id);

// Takes the texture out of Flutter's hands and tells |done| its id once
// Flutter reads none of it any more -- on Flutter's raster thread, or here
// where Flutter holds no such texture: the shared handles it was registered
// with may be closed from then, not before (Flutter opens a handle at the
// texture's first paint, external_texture_d3d.cc).
FLUTTER_PLUGIN_EXPORT void gpu_engine_texture_unregister_told(
    int64_t texture_id,
    void (*done)(int64_t));

// The NT handle of the fence that passes each of Flutter's frames once its
// GPU has drawn it (Anicel's patch 0015): Flutter's own, not to be closed.
// Asked for by name, so a stock flutter_windows.dll answers null.
FLUTTER_PLUGIN_EXPORT void* gpu_engine_flutters_frames_fence(void);

// The number of the frame Flutter drew last, its commands with the GPU -- 0
// where there is no such fence.
FLUTTER_PLUGIN_EXPORT uint64_t gpu_engine_flutters_frames_drawn(void);

// Opens |handle| on a D3D11 device of Flutter's adapter -- as ANGLE will --
// and reports what ANGLE sees: DXGI format, bind flags, misc flags.
// Returns false when it cannot be opened.
FLUTTER_PLUGIN_EXPORT bool gpu_engine_inspect_shared(void* handle,
                                                     uint32_t* format,
                                                     uint32_t* bind_flags,
                                                     uint32_t* misc_flags);

#if defined(__cplusplus)
}  // extern "C"
#endif

#endif  // FLUTTER_PLUGIN_GPU_ENGINE_PLUGIN_C_API_H_
