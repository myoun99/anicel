#include "include/gpu_engine/gpu_engine_plugin_c_api.h"

#include <d3d11_1.h>
#include <d3d12.h>
#include <dxgi1_6.h>
#include <flutter_texture_registrar.h>
#include <flutter_windows.h>
#include <wrl/client.h>

#include <atomic>
#include <condition_variable>
#include <map>
#include <memory>
#include <mutex>
#include <thread>

namespace {

using Microsoft::WRL::ComPtr;

FlutterDesktopTextureRegistrarRef g_textures = nullptr;

// 🚨★★★F-653 — THE ADAPTER FLUTTER DRAWS WITH IS ASKED AGAIN ONCE ITS SCREEN
// STANDS AGAIN. A driver reset gives the GPU a new LUID: the adapter object
// Flutter named as it registered this plugin keeps the old one, whose devices
// the driver refuses (DXGI_ERROR_DEVICE_RESET), while Flutter's display, made
// anew (patch 0005), stands on the new. The engine reopened on the old LUID
// nine times and never on the new (검증/서피스 12-10 10:4x, the Surface's
// first real reset: 「no adapter has LUID 0x10869 … refused a device」, the
// list naming the same Arc at 0xccb29) — the canvas alone stayed dark, the
// user's 「드라이버 리셋되면 조용히 캔버스쪽만 안 살아남」. So the runner,
// hearing the screen stand again on the platform thread, has the plugin ask
// Flutter again (GpuEnginePluginCApiTheScreenStoodAgain) before Dart hears
// it and opens the engine anew. ⛔Not asked from the getter: that runs on an
// isolate's thread, and Flutter's display is remade on the platform thread.
FlutterDesktopPluginRegistrarRef g_registrar = nullptr;
std::mutex g_adapter_lock;
ComPtr<IDXGIAdapter> g_adapter;

// The adapter Flutter draws with, as last asked.
ComPtr<IDXGIAdapter> FluttersAdapter() {
  std::lock_guard<std::mutex> lock(g_adapter_lock);
  return g_adapter;
}

// Asks Flutter which adapter it draws with, and keeps it.
void AskFluttersAdapter() {
  IDXGIAdapter* adapter = nullptr;
  if (g_registrar == nullptr ||
      !FlutterDesktopPluginRegistrarGetGraphicsAdapter(g_registrar,
                                                       &adapter)) {
    return;
  }
  ComPtr<IDXGIAdapter> asked;
  asked.Attach(adapter);
  std::lock_guard<std::mutex> lock(g_adapter_lock);
  g_adapter = asked;
}

// What Anicel's Flutter exports as |name| (patch 0015), or none: a stock
// flutter_windows.dll has no such door, and its header names none to link to.
template <typename Door>
Door FluttersDoor(const char* name) {
  const HMODULE flutter = GetModuleHandleW(L"flutter_windows.dll");
  return flutter == nullptr
             ? nullptr
             : reinterpret_cast<Door>(GetProcAddress(flutter, name));
}

// One registered texture. A slot's descriptor never changes after
// registration, so the raster thread reading slots[shown] races with
// nothing; only |shown| moves, atomically. Switching slots is what makes
// Flutter reopen the handle (external_texture_d3d.cc, handle !=
// last_surface_handle_) -- a cost the measurement weighs.
struct SharedTexture {
  FlutterDesktopGpuSurfaceDescriptor slots[2] = {};
  std::atomic<int32_t> shown{0};
  // The number of the first of Flutter's frames to read it since it was
  // shown last (gpu_engine_texture_first_read_in): 0 till one has.
  std::atomic<uint64_t> first_read_in{0};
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
  // The frame being drawn, on the raster thread: the one after the last
  // that was.
  uint64_t none = 0;
  texture->first_read_in.compare_exchange_strong(
      none, gpu_engine_flutters_frames_drawn() + 1);
  return &texture->slots[texture->shown.load()];
}

FlutterDesktopGpuSurfaceDescriptor MakeDescriptor(void* handle,
                                                  uint32_t width,
                                                  uint32_t height,
                                                  bool bgra) {
  FlutterDesktopGpuSurfaceDescriptor descriptor = {};
  descriptor.struct_size = sizeof(descriptor);
  descriptor.handle = handle;
  descriptor.width = width;
  descriptor.height = height;
  descriptor.visible_width = width;
  descriptor.visible_height = height;
  descriptor.format = bgra ? kFlutterDesktopPixelFormatBGRA8888
                           : kFlutterDesktopPixelFormatRGBA8888;
  return descriptor;
}

SharedTexture* Find(int64_t texture_id) {
  std::lock_guard<std::mutex> lock(g_lock);
  auto it = g_registered.find(texture_id);
  return it == g_registered.end() ? nullptr : it->second.get();
}

// |adapter|'s LUID, high part in the upper 32 bits; 0 for none.
uint64_t LuidOf(IDXGIAdapter* adapter) {
  DXGI_ADAPTER_DESC desc = {};
  if (adapter == nullptr || FAILED(adapter->GetDesc(&desc))) {
    return 0;
  }
  return (static_cast<uint64_t>(
              static_cast<uint32_t>(desc.AdapterLuid.HighPart))
          << 32) |
         desc.AdapterLuid.LowPart;
}

// 🗣️관제 2026-12-02 23:42 (card a-warm-launch-takes-a-second-longer-than-
// build-1105): 「엔진의 장치는 첫 프레임 뒤 · 드라이버만 시작 직후 미리」.
// The GPU engine's device still opens after the first frame (관제
// 2026-11-08 20:54, lib/src/native/app_gpu_engine.dart); what starts with
// the process is the driver alone, brought up by a device of no use but
// that, held till the engine's own stands beside it.
// 🔬The Surface Pro 11 (Intel Arc 140V), 2026-12-02, second launches of
// one build alternated, 11 of each, medians: the Intel D3D12 driver's
// first device of a process takes 1.0-1.2 s, the next one ~20 ms while the
// first is held -- and one Release of the last unloads the driver again.
// Made and held from wWinMain, the app stood ready at 2.33 s, not 3.22 s
// (-0.88 s), its window 60 ms and its main 47 ms later; made as this plugin
// registers (Flutter's adapter known exactly, but 1.05-1.22 s into the
// process) it stood at 2.87-3.04 s: the engine's device waited 0.6 s for
// it. So the runner starts it, before Flutter's engine is made.
struct LaunchesDevice {
  std::mutex lock;
  // Told as Flutter names its adapter, and as Dart lets the device go.
  std::condition_variable said;
  ComPtr<ID3D12Device> device;
  // The adapter |device| was made on.
  uint64_t luid = 0;
  // Flutter's adapter, once registering names it; 0 till then.
  uint64_t flutters_luid = 0;
  // Dart let it go: nothing made from then on is held.
  bool let_go = false;
};
// Never destroyed: the thread making the device may outlive the statics as
// the process ends, and a device released as this DLL unloads would unload
// its driver under the loader lock.
LaunchesDevice& g_launches_device = *new LaunchesDevice;

// Whether a device made on |luid| is still of use: Dart has not let it go,
// and Flutter has named no other adapter. Asked under the lock.
bool StillOfUse(uint64_t luid) {
  return !g_launches_device.let_go &&
         (g_launches_device.flutters_luid == 0 ||
          g_launches_device.flutters_luid == luid);
}

// The device held, taken out of |g_launches_device| where it is no longer
// of use -- for the caller to release outside the lock: a Release may
// unload the driver.
ComPtr<ID3D12Device> TakeTheDeviceOfNoUse() {
  ComPtr<ID3D12Device> going;
  if (g_launches_device.device &&
      !StillOfUse(g_launches_device.luid)) {
    going = std::move(g_launches_device.device);
  }
  return going;
}

// The adapter Flutter's engine takes for |preference| -- as its
// egl/manager.cc picks it (Flutter 3.47.4, read 2026-12-02): the low-power
// or the high-performance one by DXGI's order where one is asked for, else
// the one ANGLE opens unasked, the first. A guess it is: registering names
// the one Flutter took, and a device made on another is let go then.
ComPtr<IDXGIAdapter1> AdapterFlutterTakes(
    FlutterDesktopGpuPreference preference) {
  ComPtr<IDXGIFactory1> factory;
  if (FAILED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) {
    return nullptr;
  }
  ComPtr<IDXGIAdapter1> adapter;
  ComPtr<IDXGIFactory6> factory6;
  if (preference != NoPreference && SUCCEEDED(factory.As(&factory6))) {
    factory6->EnumAdapterByGpuPreference(
        0,
        preference == LowPowerPreference ? DXGI_GPU_PREFERENCE_MINIMUM_POWER
                                         : DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE,
        IID_PPV_ARGS(&adapter));
  }
  if (!adapter) {
    factory->EnumAdapters1(0, &adapter);
  }
  return adapter;
}

// Whether |adapter|'s driver may be brought up beside Flutter's own device.
// 🚨NVIDIA's may not (card the-app-can-die-as-it-starts-on-an-nvidia-card):
// making a device, on D3D11 as on D3D12, loads a part of the driver at its
// first use with no lock -- it says the part is there, then fills the table
// of its functions -- and a second thread between the two calls through
// null. 🔬A measuring build died so a second after its launch, in the
// D3D12CreateDevice below (2026-12-25, 32.0.16.1088). The gap stands open
// 4-21 us in each process, and is shut once a device is made; with the
// thread of one held in it, a device made beside that one died at the
// address the dump gives.
// Made once Flutter's stands, an RTX 4080 starts as soon: the engine open
// at 1725 ms, not 1716, on empty app data, and 1819, not 1832, after it
// (medians of 20 each, 2026-12-27).
// Every other vendor's does: Intel's is what this device is for, and none
// but NVIDIA's was seen to do this.
bool ComesUpBesideFlutters(IDXGIAdapter1* adapter) {
  constexpr UINT kNvidia = 0x10DE;
  DXGI_ADAPTER_DESC1 desc = {};
  return SUCCEEDED(adapter->GetDesc1(&desc)) && desc.VendorId != kNvidia;
}

// Waits till Flutter has a device of its own on |adapter| -- it names the
// adapter as the plugin registers, off the one it made. False where none is
// of use there any more.
bool FluttersStands(IDXGIAdapter1* adapter) {
  std::unique_lock<std::mutex> lock(g_launches_device.lock);
  g_launches_device.said.wait(lock, [] {
    return g_launches_device.flutters_luid != 0 || g_launches_device.let_go;
  });
  return StillOfUse(LuidOf(adapter));
}

// Makes the device on the thread the runner's call starts, and holds it
// where it is still of use.
void MakeTheLaunchesDevice(FlutterDesktopGpuPreference preference) {
  const ComPtr<IDXGIAdapter1> adapter = AdapterFlutterTakes(preference);
  if (!adapter || (!ComesUpBesideFlutters(adapter.Get()) &&
                   !FluttersStands(adapter.Get()))) {
    return;
  }
  ComPtr<ID3D12Device> device;
  if (FAILED(D3D12CreateDevice(adapter.Get(), D3D_FEATURE_LEVEL_11_0,
                               IID_PPV_ARGS(&device)))) {
    return;
  }
  ComPtr<ID3D12Device> going;
  {
    std::lock_guard<std::mutex> lock(g_launches_device.lock);
    g_launches_device.device = std::move(device);
    g_launches_device.luid = LuidOf(adapter.Get());
    going = TakeTheDeviceOfNoUse();
  }
}

// 🚨THE APP GOES BEFORE ITS ISOLATE: Flutter calls this as it lets go of the
// plugin, before it shuts the engine down — the root isolate, then the VM
// (FlutterWindowsEngine::Stop). The engine is told so
// (rust/src/told.rs, gpu_engine_the_app_goes) and tells the isolate nothing
// after it: a listener called once its isolate has gone ends the process.
// ⛔Nothing else here — what the engine still compiles goes on, and tells no
// one (card a-closing-app-waits-out-the-kernels-it-compiles-ahead).
// The engine's library is looked up, never loaded: an app that closes
// before it opened its engine has nothing to be told.
void TheAppGoes(FlutterDesktopPluginRegistrarRef) {
  const HMODULE engine = GetModuleHandleW(L"gpu_engine_core.dll");
  if (engine == nullptr) {
    return;
  }
  using Goes = void (*)(void);
  const auto goes = reinterpret_cast<Goes>(
      GetProcAddress(engine, "gpu_engine_the_app_goes"));
  if (goes != nullptr) {
    goes();
  }
}

}  // namespace

void GpuEnginePluginCApiWarmTheDriver(
    FlutterDesktopGpuPreference preference) {
  std::thread(MakeTheLaunchesDevice, preference).detach();
}

void GpuEnginePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  g_textures = FlutterDesktopRegistrarGetTextureRegistrar(registrar);
  g_registrar = registrar;
  FlutterDesktopPluginRegistrarSetDestructionHandler(registrar, TheAppGoes);
  AskFluttersAdapter();
  ComPtr<ID3D12Device> going;
  {
    std::lock_guard<std::mutex> lock(g_launches_device.lock);
    g_launches_device.flutters_luid = LuidOf(FluttersAdapter().Get());
    going = TakeTheDeviceOfNoUse();
  }
  g_launches_device.said.notify_all();
}

void GpuEnginePluginCApiTheScreenStoodAgain(void) {
  AskFluttersAdapter();
}

uint64_t gpu_engine_flutter_adapter_luid(void) {
  return LuidOf(FluttersAdapter().Get());
}

void gpu_engine_let_the_launches_device_go(void) {
  ComPtr<ID3D12Device> going;
  {
    std::lock_guard<std::mutex> lock(g_launches_device.lock);
    g_launches_device.let_go = true;
    going = TakeTheDeviceOfNoUse();
  }
  g_launches_device.said.notify_all();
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
  texture->slots[0] = MakeDescriptor(front, width, height, bgra);
  texture->slots[1] =
      MakeDescriptor(back != nullptr ? back : front, width, height, bgra);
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
  std::lock_guard<std::mutex> lock(g_lock);
  g_registered[texture_id] = std::move(texture);
  return texture_id;
}

void* gpu_engine_flutters_frames_fence(void) {
  static const auto fence =
      FluttersDoor<HANDLE (*)(FlutterDesktopPluginRegistrarRef)>(
          "FlutterDesktopPluginRegistrarGetFramesFence");
  return fence != nullptr && g_registrar != nullptr ? fence(g_registrar)
                                                    : nullptr;
}

uint64_t gpu_engine_flutters_frames_drawn(void) {
  static const auto drawn =
      FluttersDoor<uint64_t (*)(FlutterDesktopPluginRegistrarRef)>(
          "FlutterDesktopPluginRegistrarGetFramesDrawn");
  return drawn != nullptr && g_registrar != nullptr ? drawn(g_registrar) : 0;
}

bool gpu_engine_texture_show(int64_t texture_id, int32_t slot) {
  SharedTexture* texture = Find(texture_id);
  if (texture == nullptr) {
    return false;
  }
  texture->shown.store(slot == 1 ? 1 : 0);
  texture->first_read_in.store(0);
  return FlutterDesktopTextureRegistrarMarkExternalTextureFrameAvailable(
      g_textures, texture_id);
}

uint64_t gpu_engine_texture_first_read_in(int64_t texture_id) {
  const SharedTexture* texture = Find(texture_id);
  return texture != nullptr ? texture->first_read_in.load() : 0;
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
  const ComPtr<IDXGIAdapter> adapter = FluttersAdapter();
  if (!adapter || handle == nullptr) {
    return false;
  }
  ComPtr<ID3D11Device> device;
  if (FAILED(D3D11CreateDevice(adapter.Get(), D3D_DRIVER_TYPE_UNKNOWN,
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
