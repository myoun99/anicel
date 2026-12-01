#include "include/gpu_engine/gpu_engine_plugin_c_api.h"

#include <d3d11_1.h>
#include <dxgi.h>
#include <flutter_texture_registrar.h>
#include <flutter_windows.h>
#include <wrl/client.h>

#include <atomic>
#include <cstddef>
#include <map>
#include <memory>
#include <mutex>

namespace {

using Microsoft::WRL::ComPtr;

FlutterDesktopTextureRegistrarRef g_textures = nullptr;
ComPtr<IDXGIAdapter> g_adapter;

using ReadSignal = void (*)(int64_t, int32_t, uint64_t);

// Who a texture's paints are told to (gpu_engine_texture_reads_told_to).
std::atomic<ReadSignal> g_reads_told_to{nullptr};

// A GPU surface descriptor as Anicel's Flutter reads it (patch 0008,
// flutter_texture_registrar.h): Flutter's own, and past its end who is told
// what the GPU has read of the surface. |struct_size| reaches the two, which
// a stock engine never reads -- it reads no field past the ones it knows
// (SAFE_ACCESS) -- so one descriptor serves either engine.
struct TellingDescriptor {
  FlutterDesktopGpuSurfaceDescriptor flutter;
  void (*read_signal)(void* read_context, int32_t kind, uint64_t count);
  void* read_context;
};
static_assert(offsetof(TellingDescriptor, read_signal) ==
                  sizeof(FlutterDesktopGpuSurfaceDescriptor),
              "patch 0008 lays read_signal straight after release_context");

// One registered texture. A slot's descriptor never changes after
// registration, so the raster thread reading slots[shown] races with
// nothing; only |shown| moves, atomically. Switching slots is what makes
// Flutter reopen the handle (external_texture_d3d.cc, handle !=
// last_surface_handle_) -- a cost the measurement weighs.
struct SharedTexture {
  TellingDescriptor slots[2] = {};
  std::atomic<int32_t> shown{0};
  // Flutter's id for it, known once registering answers: nothing is painted
  // of a texture before a frame of it is marked available, after that.
  std::atomic<int64_t> id{-1};
};

// A texture on its way out of Flutter's hands
// (gpu_engine_texture_unregister_told): freed, and |done| told its |id|,
// once Flutter says it is.
struct Going {
  SharedTexture* texture;
  int64_t id;
  void (*done)(int64_t);
};

std::mutex g_lock;
std::map<int64_t, std::unique_ptr<SharedTexture>> g_registered;

const FlutterDesktopGpuSurfaceDescriptor* Descriptor(size_t /*width*/,
                                                     size_t /*height*/,
                                                     void* user_data) {
  auto* texture = static_cast<SharedTexture*>(user_data);
  return &texture->slots[texture->shown.load()].flutter;
}

// A paint of |read_context|'s texture told by Flutter's raster, handed on
// under the texture's id.
void Told(void* read_context, int32_t kind, uint64_t count) {
  auto* texture = static_cast<SharedTexture*>(read_context);
  const ReadSignal signal = g_reads_told_to.load();
  const int64_t id = texture->id.load();
  if (signal != nullptr && id >= 0) {
    signal(id, kind, count);
  }
}

TellingDescriptor MakeDescriptor(SharedTexture* texture,
                                 void* handle,
                                 uint32_t width,
                                 uint32_t height,
                                 bool bgra) {
  TellingDescriptor descriptor = {};
  descriptor.flutter.struct_size = sizeof(descriptor);
  descriptor.flutter.handle = handle;
  descriptor.flutter.width = width;
  descriptor.flutter.height = height;
  descriptor.flutter.visible_width = width;
  descriptor.flutter.visible_height = height;
  descriptor.flutter.format = bgra ? kFlutterDesktopPixelFormatBGRA8888
                                   : kFlutterDesktopPixelFormatRGBA8888;
  descriptor.read_signal = Told;
  descriptor.read_context = texture;
  return descriptor;
}

SharedTexture* Find(int64_t texture_id) {
  std::lock_guard<std::mutex> lock(g_lock);
  auto it = g_registered.find(texture_id);
  return it == g_registered.end() ? nullptr : it->second.get();
}

}  // namespace

void GpuEnginePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  g_textures = FlutterDesktopRegistrarGetTextureRegistrar(registrar);
  IDXGIAdapter* adapter = nullptr;
  if (FlutterDesktopPluginRegistrarGetGraphicsAdapter(registrar, &adapter)) {
    g_adapter.Attach(adapter);
  }
}

uint64_t gpu_engine_flutter_adapter_luid(void) {
  DXGI_ADAPTER_DESC desc = {};
  if (!g_adapter || FAILED(g_adapter->GetDesc(&desc))) {
    return 0;
  }
  return (static_cast<uint64_t>(
              static_cast<uint32_t>(desc.AdapterLuid.HighPart))
          << 32) |
         desc.AdapterLuid.LowPart;
}

int64_t gpu_engine_texture_register(void* front,
                                    void* back,
                                    uint32_t width,
                                    uint32_t height,
                                    bool bgra) {
  if (g_textures == nullptr || front == nullptr) {
    return -1;
  }
  auto texture = std::make_unique<SharedTexture>();
  texture->slots[0] =
      MakeDescriptor(texture.get(), front, width, height, bgra);
  texture->slots[1] = MakeDescriptor(
      texture.get(), back != nullptr ? back : front, width, height, bgra);
  FlutterDesktopTextureInfo info = {};
  info.type = kFlutterDesktopGpuSurfaceTexture;
  info.gpu_surface_config.struct_size =
      sizeof(FlutterDesktopGpuSurfaceTextureConfig);
  info.gpu_surface_config.type = kFlutterDesktopGpuSurfaceTypeDxgiSharedHandle;
  info.gpu_surface_config.callback = Descriptor;
  info.gpu_surface_config.user_data = texture.get();
  const int64_t texture_id =
      FlutterDesktopTextureRegistrarRegisterExternalTexture(g_textures, &info);
  if (texture_id < 0) {
    return -1;
  }
  texture->id.store(texture_id);
  std::lock_guard<std::mutex> lock(g_lock);
  g_registered[texture_id] = std::move(texture);
  return texture_id;
}

bool gpu_engine_flutter_tells_reads(void) {
  const HMODULE flutter = GetModuleHandleW(L"flutter_windows.dll");
  if (flutter == nullptr) {
    return false;
  }
  using TellsReads = bool (*)(void);
  const auto tells = reinterpret_cast<TellsReads>(
      GetProcAddress(flutter, "FlutterDesktopTextureRegistrarTellsReads"));
  return tells != nullptr && tells();
}

void gpu_engine_texture_reads_told_to(
    void (*signal)(int64_t, int32_t, uint64_t)) {
  g_reads_told_to.store(signal);
}

bool gpu_engine_texture_show(int64_t texture_id, int32_t slot) {
  SharedTexture* texture = Find(texture_id);
  if (texture == nullptr) {
    return false;
  }
  texture->shown.store(slot == 1 ? 1 : 0);
  return FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(
      g_textures, texture_id);
}

void gpu_engine_texture_unregister_told(int64_t texture_id,
                                        void (*done)(int64_t)) {
  std::unique_ptr<SharedTexture> texture;
  {
    std::lock_guard<std::mutex> lock(g_lock);
    auto it = g_registered.find(texture_id);
    if (it == g_registered.end()) {
      // None Flutter holds: nothing of it is read from here on.
      done(texture_id);
      return;
    }
    texture = std::move(it->second);
    g_registered.erase(it);
  }
  // The raster thread may still read the descriptor until Flutter says it
  // is done, so it is freed in the completion callback, not here -- and
  // |done| is told there: a handle Flutter has not opened yet is opened at
  // the texture's first paint (external_texture_d3d.cc, handle !=
  // last_surface_handle_), which may come any time before that.
  auto* going = new Going{texture.release(), texture_id, done};
  FlutterDesktopTextureRegistrarUnregisterExternalTexture(
      g_textures, texture_id,
      [](void* user_data) {
        std::unique_ptr<Going> going(static_cast<Going*>(user_data));
        delete going->texture;
        going->done(going->id);
      },
      going);
}

bool gpu_engine_inspect_shared(void* handle,
                               uint32_t* format,
                               uint32_t* bind_flags,
                               uint32_t* misc_flags) {
  if (!g_adapter || handle == nullptr) {
    return false;
  }
  ComPtr<ID3D11Device> device;
  if (FAILED(D3D11CreateDevice(g_adapter.Get(), D3D_DRIVER_TYPE_UNKNOWN,
                               nullptr, 0, nullptr, 0, D3D11_SDK_VERSION,
                               &device, nullptr, nullptr))) {
    return false;
  }
  ComPtr<ID3D11Device1> device1;
  ComPtr<ID3D11Texture2D> texture;
  if (FAILED(device.As(&device1)) ||
      FAILED(device1->OpenSharedResource1(static_cast<HANDLE>(handle),
                                          IID_PPV_ARGS(&texture)))) {
    return false;
  }
  D3D11_TEXTURE2D_DESC desc = {};
  texture->GetDesc(&desc);
  *format = static_cast<uint32_t>(desc.Format);
  *bind_flags = desc.BindFlags;
  *misc_flags = desc.MiscFlags;
  return true;
}
