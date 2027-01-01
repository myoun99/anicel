//! A wgpu texture that Flutter's ANGLE can open: a D3D12 committed
//! resource made on wgpu's own device, shared by NT handle.
//!
//! Each flag below is there because a source says so (gpu-engine-skeleton):
//! - HEAP_FLAG_SHARED + CreateSharedHandle: D3D11 opens a D3D12 resource
//!   with OpenSharedResource1 (MS docs, ID3D12Device::CreateSharedHandle),
//!   and Flutter's pinned ANGLE falls back to exactly that
//!   (Renderer11.cpp:1768-1771, SwapChain11.cpp:220-225).
//! - ALLOW_RENDER_TARGET: ANGLE refuses a client texture that is not
//!   renderable (SwapChain11.cpp:251-257).
//! - shader resource left allowed: without it ANGLE reads through a copy
//!   of its own (SwapChain11.cpp:343-360, mNeedsOffscreenTextureCopy).
//! - ALLOW_SIMULTANEOUS_ACCESS: such a texture decays to COMMON once its
//!   ExecuteCommandLists finishes (MS docs, "State decay to common"), so
//!   it is handed over without a barrier wgpu cannot express — how this
//!   platform keeps the law of a screen's buffer (platform/mod.rs).
//! - ALLOW_UNORDERED_ACCESS: the compute pass stores into it.

use std::ffi::c_void;
use std::path::PathBuf;

use windows::Win32::Foundation::{
    CloseHandle, E_OUTOFMEMORY, FreeLibrary, GENERIC_ALL, HANDLE, HMODULE,
};
use windows::Win32::Graphics::Direct3D12::{
    D3D12_HEAP_FLAG_NONE, D3D12_HEAP_FLAG_SHARED, D3D12_HEAP_PROPERTIES, D3D12_HEAP_TYPE_DEFAULT,
    D3D12_RESOURCE_DESC, D3D12_RESOURCE_DIMENSION_BUFFER, D3D12_RESOURCE_DIMENSION_TEXTURE2D,
    D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, D3D12_RESOURCE_FLAG_ALLOW_SIMULTANEOUS_ACCESS,
    D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COMMON,
    D3D12_TEXTURE_LAYOUT_ROW_MAJOR, D3D12_TEXTURE_LAYOUT_UNKNOWN, ID3D12Device, ID3D12Fence,
    ID3D12Resource,
};
use windows::Win32::Graphics::Dxgi::Common::{
    DXGI_FORMAT, DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_UNKNOWN,
    DXGI_SAMPLE_DESC,
};
use windows::Win32::Graphics::Dxgi::{
    DXGI_ERROR_DEVICE_HUNG, DXGI_ERROR_DEVICE_REMOVED, DXGI_ERROR_DEVICE_RESET,
    DXGI_ERROR_DRIVER_INTERNAL_ERROR, DXGI_ERROR_INVALID_CALL, DXGI_MEMORY_SEGMENT_GROUP_LOCAL,
    DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL,
};
use windows::Win32::System::LibraryLoader::LoadLibraryW;
use windows::core::{HRESULT, PCWSTR, w};
use wgpu::hal::api::Dx12;

/// Flutter's ANGLE sits on D3D11, which opens a D3D12 resource by NT
/// handle; no other wgpu backend makes one.
pub const BACKENDS: wgpu::Backends = wgpu::Backends::DX12;

/// The NT handle Flutter opens the texture by. Closing it does not free
/// the texture — wgpu and ANGLE each hold their own reference.
pub struct SharedHandle(HANDLE);

impl SharedHandle {
    pub fn raw(&self) -> *mut c_void {
        self.0.0
    }

    /// What Flutter shows, where it is not the texture the kernels write
    /// — never here.
    pub fn shown(&self) -> Option<&wgpu::Texture> {
        None
    }

    /// How the buffer was laid out, read back off it — where the platform
    /// lets the engine say ([`super::Laid`]): never here.
    pub fn laid_said(&self) -> String {
        String::new()
    }
}

impl Drop for SharedHandle {
    fn drop(&mut self) {
        // SAFETY: the handle came from CreateSharedHandle and is closed once.
        let _ = unsafe { CloseHandle(self.0) };
    }
}

fn dxgi_format(format: wgpu::TextureFormat) -> Result<DXGI_FORMAT, String> {
    match format {
        wgpu::TextureFormat::Bgra8Unorm => Ok(DXGI_FORMAT_B8G8R8A8_UNORM),
        wgpu::TextureFormat::Rgba8Unorm => Ok(DXGI_FORMAT_R8G8B8A8_UNORM),
        other => Err(format!("{other:?} is not a format Flutter's ANGLE shows")),
    }
}

pub fn create(
    device: &wgpu::Device,
    width: u32,
    height: u32,
    format: wgpu::TextureFormat,
    _laid: super::Laid,
) -> Result<(wgpu::Texture, SharedHandle), String> {
    // SAFETY: the raw device is only used to make a resource, never to
    // change wgpu's own state.
    let hal_device = unsafe { device.as_hal::<Dx12>() }.ok_or("not a DX12 device")?;
    let raw = hal_device.raw_device();
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Alignment: 0,
        Width: u64::from(width),
        Height: height,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: dxgi_format(format)?,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS
            | D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET
            | D3D12_RESOURCE_FLAG_ALLOW_SIMULTANEOUS_ACCESS,
    };
    let heap = D3D12_HEAP_PROPERTIES {
        Type: D3D12_HEAP_TYPE_DEFAULT,
        ..Default::default()
    };
    let mut resource: Option<ID3D12Resource> = None;
    // SAFETY: every pointer is to a local that outlives the call.
    unsafe {
        raw.CreateCommittedResource(
            &heap,
            D3D12_HEAP_FLAG_SHARED,
            &desc,
            D3D12_RESOURCE_STATE_COMMON,
            None,
            &mut resource,
        )
    }
    .map_err(|error| format!("CreateCommittedResource: {error}"))?;
    let resource = resource.ok_or("CreateCommittedResource gave no resource")?;
    // SAFETY: the resource is live; GENERIC_ALL is the only access the
    // call accepts.
    let handle = unsafe { raw.CreateSharedHandle(&resource, None, GENERIC_ALL.0, PCWSTR::null()) }
        .map_err(|error| format!("CreateSharedHandle: {error}"))?;
    let shared = SharedHandle(handle);
    let size = wgpu::Extent3d {
        width,
        height,
        depth_or_array_layers: 1,
    };
    // SAFETY: the resource is a single-mip, single-sample 2D texture of
    // exactly this size and format.
    let hal_texture = unsafe {
        wgpu::hal::dx12::Device::texture_from_raw(
            resource,
            format,
            wgpu::TextureDimension::D2,
            size,
            1,
            1,
        )
    };
    // SAFETY: the texture matches the descriptor, and it starts in COMMON,
    // which is what UNINITIALIZED maps to in wgpu-hal's DX12 backend.
    let texture = unsafe {
        device.create_texture_from_hal::<Dx12>(
            hal_texture,
            &wgpu::TextureDescriptor {
                label: Some("shared surface"),
                size,
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format,
                usage: super::SURFACE_USES,
                view_formats: &[],
            },
            wgpu::TextureUses::UNINITIALIZED,
        )
    };
    Ok((texture, shared))
}

/// Where the GPU says it is through with a submission: wgpu's own fence, at
/// the value that submission signals.
#[derive(Clone)]
pub(crate) struct Signal {
    fence: ID3D12Fence,
    value: u64,
}

impl Signal {
    /// Stands till the GPU is through — or the device is gone, which ends
    /// every wait for a fence of its.
    pub(crate) fn waited_out(&self) {
        // SAFETY: a fence held here; no event named, the call itself stands
        // till the fence is there (MS docs, SetEventOnCompletion).
        let _ = unsafe { self.fence.SetEventOnCompletion(self.value, HANDLE::default()) };
    }
}

/// What the GPU signals once it is through with what `queue` submitted
/// last.
pub(crate) fn signalled(queue: &wgpu::Queue) -> Option<Signal> {
    // SAFETY: the raw queue is only read.
    let (fence, value) = unsafe { queue.as_hal::<Dx12>() }?.signalled()?;
    Some(Signal { fence, value })
}

/// A buffer of `desc` that the GPU alone reads and writes — no map —, made
/// as a D3D12 committed resource of its own, apart from wgpu's allocator;
/// none where the driver refuses it, or `desc` asks a map.
///
/// 🔬WHY APART (card a-picture-lay-holds-the-raster-thread, the Surface,
/// 2026-11-16, a probe of the crate's — six pool pages of 128 MiB a run,
/// three runs each, beside an engine thread's bodies every 2 ms): wgpu
/// makes a buffer within the one lock of its allocator (gpu-allocator —
/// wgpu-hal 30.0.1 dx12/suballocation.rs, `create_placed_buffer`), held
/// while it makes a new block of the device's memory. A page made so took
/// 36 to 52 ms, and made on a thread of its own it held each body of the
/// engine thread's that made a buffer meanwhile as long — 37.5 to 39.1 ms,
/// where a body that only submitted waited 1.0 to 3.1. Made apart, a page
/// took 18.6 to 21.9 ms and held no body: 0.9 to 1.7 ms the longest.
///
/// What wgpu would have done for it is none of a page's: its bytes are
/// zero as D3D12 makes a committed resource, and it starts COMMON, the
/// state wgpu takes a buffer it is handed to be in.
pub fn buffer_apart(device: &wgpu::Device, desc: &wgpu::BufferDescriptor) -> Option<wgpu::Buffer> {
    if desc.usage.intersects(wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::MAP_WRITE) {
        return None;
    }
    // SAFETY: the raw device is only used to make a resource, never to
    // change wgpu's own state.
    let raw = unsafe { device.as_hal::<Dx12>() }?.raw_device().clone();
    let flags = match desc.usage.contains(wgpu::BufferUsages::STORAGE) {
        true => D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        false => Default::default(),
    };
    let resource_desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Alignment: 0,
        Width: desc.size,
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: DXGI_FORMAT_UNKNOWN,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        Flags: flags,
    };
    let heap = D3D12_HEAP_PROPERTIES {
        Type: D3D12_HEAP_TYPE_DEFAULT,
        ..Default::default()
    };
    let mut resource: Option<ID3D12Resource> = None;
    // SAFETY: every pointer is to a local that outlives the call.
    unsafe {
        raw.CreateCommittedResource(
            &heap,
            D3D12_HEAP_FLAG_NONE,
            &resource_desc,
            D3D12_RESOURCE_STATE_COMMON,
            None,
            &mut resource,
        )
    }
    .ok()?;
    // SAFETY: the resource is a buffer of exactly `desc.size` bytes.
    let hal_buffer = unsafe { wgpu::hal::dx12::Device::buffer_from_raw(resource?, desc.size) };
    // SAFETY: the buffer matches the descriptor, it starts in COMMON — the
    // state wgpu takes it to be in —, and the descriptor asks no map.
    Some(unsafe { device.create_buffer_from_hal::<Dx12>(hal_buffer, desc) })
}

/// The way a surface reaches Flutter's screen here, for the debug screen.
pub fn screen_said(_device: &wgpu::Device) -> String {
    "d3d12 shared handle".to_owned()
}

/// The adapter's LUID, high part in the upper 32 bits.
pub fn adapter_luid(adapter: &wgpu::Adapter) -> Option<u64> {
    // SAFETY: only reads the adapter's description.
    let hal = unsafe { adapter.as_hal::<Dx12>() }?;
    // SAFETY: as above.
    let desc = unsafe { hal.raw_adapter().GetDesc2() }.ok()?;
    Some(wgpu::hal::dx12::luid_word(desc.AdapterLuid))
}

/// The adapter whose LUID is `luid`, with a device made on it alone — of
/// the others none: the first device on an adapter loads its driver, and
/// listing them all made one on each (vendor/wgpu-hal, dx12/instance.rs,
/// `expose_by_luid`).
pub fn adapter_of(instance: &wgpu::Instance, luid: u64) -> Option<wgpu::Adapter> {
    // SAFETY: the instance is this backend's; the hal one is only read.
    let exposed = unsafe { instance.as_hal::<Dx12>() }?.expose_by_luid(luid)?;
    // SAFETY: exposed by this instance's own hal instance.
    Some(unsafe { instance.create_adapter_from_hal(exposed) })
}

/// The adapters D3D12 made no device on as they were last listed, each
/// `name LUID refused a device: what D3D12 said` — its HRESULT.
///
/// 🔬Card the-screen-stands-again-but-the-apps-own-pictures-do-not
/// (2026-12-01, the Surface, a driver reset): the engine the app asked for
/// in place of the one whose device went would not open, and nothing said
/// why. wgpu's D3D12 makes a device on each adapter as it lists them and
/// leaves out, without a word, one D3D12 refuses (vendor/wgpu-hal,
/// dx12/adapter.rs, `expose`), so such an adapter reads as one that is not
/// there — 「no adapter has LUID …」. The HRESULT tells a device refused
/// for one removed (`DXGI_ERROR_DEVICE_REMOVED` · `_RESET`: D3D12's device
/// is one a process for an adapter, and the engine let go holds the
/// removed one still) from a driver that is not back yet.
pub fn refused_adapters() -> Vec<String> {
    wgpu::hal::dx12::refused_adapters()
        .into_iter()
        .map(|(luid, name, said)| format!("{name} {luid:#x} refused a device: {said:?}"))
        .collect()
}

/// This process's use of the adapter's local video memory and the budget
/// the OS gives it there — past it, WDDM moves the process's video memory
/// out to system memory (F-569, RTX 4080: dedicated 4.9 → 2.4 GB).
///
/// What of its video memory the OS keeps in the system's RAM is its use of
/// the non-local segments.
///
/// All the adapter's own memory is its dedicated video memory — the memory
/// tab's 「기기 VRAM」, the whole of the VRAM column's budget bar (유저
/// 2026-11-16, vram-in-use-shown-in-the-memory-tab-Q5).
pub fn video_memory(adapter: &wgpu::Adapter) -> Option<super::VideoMemory> {
    // SAFETY: only reads the adapter's memory report.
    let hal = unsafe { adapter.as_hal::<Dx12>() }?;
    let raw = hal.raw_adapter();
    let local = raw.query_video_memory_info(DXGI_MEMORY_SEGMENT_GROUP_LOCAL).ok()?;
    let in_system = raw
        .query_video_memory_info(DXGI_MEMORY_SEGMENT_GROUP_NON_LOCAL)
        .ok()
        .map(|info| info.CurrentUsage);
    // SAFETY: only reads the adapter's description.
    let total = unsafe { raw.GetDesc2() }.ok().map(|desc| desc.DedicatedVideoMemory as u64);
    Some(super::VideoMemory {
        used: local.CurrentUsage,
        budget: Some(local.Budget),
        in_system,
        total,
    })
}

/// The most views the shaders' heap has had given out at once, and how
/// many it holds (device.rs `VIEWS`; wgpu-hal `Device::views_held`, ours).
pub fn views_held(device: &wgpu::Device) -> Option<(u64, u64)> {
    // SAFETY: only reads the heap's two counts.
    let hal = unsafe { device.as_hal::<Dx12>() }?;
    Some(hal.views_held())
}

/// What asks `device`'s driver whether it took the device, and why:
/// whether D3D12 names a reason it was removed (`GetDeviceRemovedReason`,
/// [`removed_by`]) — none while it names none: the device is there still,
/// or went by no word of its driver's.
///
/// wgpu's own word of a lost device says none of this: its hal folds
/// `DXGI_ERROR_DEVICE_RESET` and `DXGI_ERROR_DEVICE_REMOVED` into one
/// `DeviceError::Lost` and every code else into `Unexpected`
/// (wgpu-hal-30.0.1/src/auxil/dxgi/result.rs), and the device is lost by
/// `DeviceLostReason::Unknown` whichever it was
/// (wgpu-core-30.0.1/src/device/resource.rs, `Device::lose`).
///
/// ⚠️Of D3D12's own device, by a hold of its own — not through wgpu's:
/// whoever asks whether the engine's device is gone asks it, the thread
/// the app's frames are built on among them, and wgpu's device is in no
/// hand but a thread's of the engine (`Engine::device`). A call into the
/// runtime that waits on no GPU.
pub fn asking_the_driver_of(device: &wgpu::Device) -> Option<super::DriverAsked> {
    let asked = AskedAnywhere::of(device)?;
    Some(Box::new(move || asked.removed()))
}

/// D3D12's device, as what any thread may ask whether it was removed, or
/// for a fence by its handle — and D3D12 itself, held loaded for as long.
///
/// 🚨THE HOLD KEEPS D3D12 LOADED ([`Loaded`]). wgpu frees `d3d12.dll` as
/// the last of its instance, adapter and device goes (wgpu-hal,
/// dx12/mod.rs, `D3D12Lib`), whatever of D3D12's is held still — and a
/// hold let go of after that calls into a library no longer there.
/// 🔬2026-11-23, this lane's first affected run: a test process that
/// closed its one engine ended by an access violation (flutter_tester,
/// 0xC0000005), in four files of test/native. An engine lets go of its
/// `Refusals` after all it holds of wgpu (`Engine`'s fields, in their
/// order), and a wait handed over holds one past the engine
/// (device.rs, `Told`). ⛔Not mended by the order an engine lets go in:
/// every holder of a `Refusals` would have to keep that order.
pub(crate) struct AskedAnywhere {
    // ⚠️In this order: the device is let go of first, into a library
    // still loaded.
    device: ID3D12Device,
    _loaded: Loaded,
}

// SAFETY: a D3D12 device is free-threaded — any of its methods may be
// called from any thread at once (Microsoft Learn, "Multithreading and
// Direct3D 12" — unlike D3D11's context), and this asks it two questions;
// a library's count is the loader's, given back from whatever thread.
unsafe impl Send for AskedAnywhere {}

impl AskedAnywhere {
    pub(crate) fn of(device: &wgpu::Device) -> Option<Self> {
        // SAFETY: only takes a hold of the device D3D12 made.
        let device = unsafe { device.as_hal::<Dx12>() }?.raw_device().clone();
        Some(Self { device, _loaded: Loaded::d3d12()? })
    }

    /// The fence `handle` names, for whoever asks how far it is — to be let
    /// go of before this ([`Self::_loaded`]). None where it names none.
    pub(crate) fn fence_by(&self, handle: HANDLE) -> Option<ID3D12Fence> {
        let mut fence = None;
        // SAFETY: only opens a fence by a handle, refused where it is none.
        let _refused = unsafe { self.device.OpenSharedHandle(handle, &mut fence) };
        fence
    }

    /// Why it was removed, where it was ([`removed_by`]).
    fn removed(&self) -> Option<u32> {
        // SAFETY: only asks the device why it was removed.
        unsafe { self.device.GetDeviceRemovedReason() }.err().map(|reason| removed_by(reason.code()))
    }
}

/// `d3d12.dll` held loaded: one count more of the loader's own, given
/// back as this goes ([`AskedAnywhere`] has why).
struct Loaded(HMODULE);

impl Loaded {
    /// By the name wgpu loads it by (wgpu-hal, `D3D12Lib::new`): the
    /// library a device was made by is loaded already, so this loads
    /// nothing and counts one more.
    fn d3d12() -> Option<Self> {
        // SAFETY: loads a library of the system's by its name.
        unsafe { LoadLibraryW(w!("d3d12.dll")) }.ok().map(Self)
    }
}

impl Drop for Loaded {
    fn drop(&mut self) {
        // SAFETY: gives back the one count [`Self::d3d12`] took.
        let _ = unsafe { FreeLibrary(self.0) };
    }
}

/// D3D12's reason for a device removed, as the app names it. Each as
/// Microsoft says it (Learn, "Handle device removed scenarios in Direct3D
/// 11", read 2026-11-13): hung — the driver stopped responding over
/// commands this app sent; an invalid call — this app's own; removed —
/// the device taken out or turned off, or its driver upgraded; reset — a
/// command badly formed, with no word of whose; the driver's internal
/// error — the driver failed and reset the device.
fn removed_by(reason: HRESULT) -> u32 {
    match reason {
        DXGI_ERROR_DEVICE_HUNG | DXGI_ERROR_INVALID_CALL => super::WENT_BY_THIS_APP,
        DXGI_ERROR_DEVICE_REMOVED => super::WENT_BY_REMOVAL,
        DXGI_ERROR_DEVICE_RESET => super::WENT_BY_RESET,
        DXGI_ERROR_DRIVER_INTERNAL_ERROR => super::WENT_BY_DRIVER,
        E_OUTOFMEMORY => super::WENT_BY_MEMORY,
        _ => super::WENT_UNSAID,
    }
}

/// The pinned DXC (rust/build.rs), named by its full path — never wgpu's
/// `Auto`, which takes whatever dxcompiler.dll the DLL search reaches and
/// FXC when there is none (wgpu-hal-30.0.1/src/dx12/instance.rs:64-90).
/// A file that is not there opens no DX12 adapter at all rather than FXC
/// (instance.rs:50-57). gpu-engine-feasibility-Q4 (유저 2026-11-05:
/// 「DXC 로 바꾼다」).
pub fn shader_compiler() -> wgpu::Dx12Compiler {
    wgpu::Dx12Compiler::DynamicDxc {
        dxc_path: dxcompiler().to_string_lossy().into_owned(),
    }
}

/// What DXC and the driver make for `device` kept in `folder`, or nowhere
/// where it is `None` (vendor/wgpu-hal, auxil/compile_cache.rs — Vulkan's
/// by the same code) — and what DXC made before the app was installed read
/// from the folder baked beside the engine ([`baked_beside_engine`]).
pub fn keep_shaders(device: &wgpu::Device, folder: Option<PathBuf>) {
    // SAFETY: names only where the hal device keeps and reads what was made.
    if let Some(hal_device) = unsafe { device.as_hal::<Dx12>() } {
        hal_device.keep_shaders_in(folder);
        hal_device.read_baked_shaders_from(baked_beside_engine());
    }
}

/// Lets go of each of `device`'s modules' naga IR once a pipeline is made
/// of it (vendor/wgpu-hal, auxil/let_go.rs — Vulkan's and Metal's by the same code).
pub fn let_go_of_shader_ir(device: &wgpu::Device) {
    // SAFETY: only says what the hal device does after a pipeline.
    if let Some(hal_device) = unsafe { device.as_hal::<Dx12>() } {
        hal_device.let_go_of_shader_ir(true);
    }
}

/// How many of `device`'s modules' IR was let go of
/// ([`let_go_of_shader_ir`]).
#[cfg(test)]
pub fn shader_ir_let_go(device: &wgpu::Device) -> Option<u64> {
    // SAFETY: only reads a count.
    unsafe { device.as_hal::<Dx12>() }.map(|hal_device| hal_device.shader_ir_let_go())
}

/// How many of `device`'s shaders the folder baked beside the engine has
/// answered, DXC asked for none of them ([`keep_shaders`]).
pub fn shaders_found_baked(device: &wgpu::Device) -> Option<u64> {
    // SAFETY: only reads a count.
    unsafe { device.as_hal::<Dx12>() }.map(|hal_device| hal_device.dxil_found_baked())
}

/// How many of `device`'s pipelines the folder it keeps them in has
/// answered ([`keep_shaders`]).
pub fn pipelines_found(device: &wgpu::Device) -> Option<u64> {
    // SAFETY: only reads a count.
    unsafe { device.as_hal::<Dx12>() }.map(|hal_device| hal_device.pipelines_found())
}

/// cargo test's engine is the test binary, beside which nothing installs
/// the DLL: it takes build.rs's checked copy.
#[cfg(test)]
fn dxcompiler() -> PathBuf {
    PathBuf::from(env!("GPU_ENGINE_DXC"))
}

#[cfg(not(test))]
fn dxcompiler() -> PathBuf {
    beside_engine()
}

/// dxcompiler.dll beside the module this code is in: Flutter installs
/// every bundled code asset in one folder (windows/CMakeLists.txt,
/// NATIVE_ASSETS_DIR), and the build hook ships dxcompiler.dll as one.
/// Empty if the module cannot be named — a path that loads nothing.
fn beside_engine() -> PathBuf {
    media::beside::named("dxcompiler.dll").unwrap_or_default()
}

/// The folder of what DXC made of the app's shaders as its Windows build
/// was made, beside the module this code is in — for each shader model a
/// device may ask for its own (tool/release_build.sh, the bake).
///
/// 🗣️유저 2026-12-03 (the-wait-window-stands-seven-seconds-on-the-surface-Q3,
/// 「윈도 빌드에 DXIL 을 구워 넣는다」). ⚖️EVERY MODEL BAKED, NO CEILING ON
/// THE MODEL A DEVICE COMPILES FOR (브러시/렌더링 12-03, the card's 16:48 —
/// a technical pick the card left to it): the same HLSL compiled for 6.0 or
/// 6.5 ran the composite 9–14% slower on the GPU than for 6.7 or 6.8 —
/// 🔬RTX 4080, `what_a_picture_made_at_the_canvas_costs`, two runs each —,
/// and where that edge lies is each vendor's. Baked for each model, a
/// device reads what it compiles today.
///
/// 🗣️유저 2026-12-25 (the-first-launch-of-a-build-waits-longer-and-longer):
/// a build made by hand is laid here what its machine kept before it was
/// made (tool/bake_dxil.sh, `here`; windows/CMakeLists.txt) — for that
/// device's model alone, and with what its driver made of each pipeline.
pub(crate) fn baked_beside_engine() -> Option<PathBuf> {
    media::beside::named("dxil")
}

#[cfg(test)]
mod tests {
    use crate::kernels::shared::{pipeline, pipeline_or_why};
    use crate::testing::{DeviceTurn, a_device_of_its_own, first_engine};

    // The shape R1's vote table was first written in (gpu-canonical-store,
    // 브러시/렌더링 2026-11-05): indexed writes into arrays inside a struct
    // passed by pointer. FXC fails it with X3500 · X3511 (reproduced on this
    // PC, 보드/인프라 2026-11-05); DXC compiles it. R1 itself keeps the table
    // at module scope (shared/resample.wgsl) — the struct measured slower
    // under DXC too (브러시/렌더링 2026-11-05) — so this asks the compiler,
    // not R1.
    const FXC_CANNOT: &str = r#"
struct Wide { lo: u32, hi: u32 }
struct Table { keys: array<u32, 16>, weights: array<Wide, 16>, slots: u32, evicted: bool }
@group(0) @binding(0) var<storage, read_write> out: array<u32>;

fn vote(t: ptr<function, Table>, token: u32, w: Wide) {
  var slot = 16u;
  for (var s = 0u; s < (*t).slots; s = s + 1u) {
    if (slot == 16u && (*t).keys[s] == token) { slot = s; }
  }
  if (slot == 16u) {
    if ((*t).slots < 16u) {
      slot = (*t).slots;
      (*t).slots = (*t).slots + 1u;
      (*t).keys[slot] = token;
      (*t).weights[slot] = Wide(0u, 0u);
    } else {
      (*t).evicted = true;
      return;
    }
  }
  (*t).weights[slot].lo = (*t).weights[slot].lo + w.lo;
  (*t).weights[slot].hi = (*t).weights[slot].hi + w.hi;
}

@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) id: vec3<u32>) {
  var t: Table;
  for (var y = 0u; y < 8u; y = y + 1u) {
    for (var x = 0u; x < 8u; x = x + 1u) {
      vote(&t, (id.x * 31u + x * 7u + y) % 23u, Wide(x + y, 0u));
    }
  }
  var best = 0u;
  for (var s = 0u; s < t.slots; s = s + 1u) {
    if (t.weights[s].lo > t.weights[best].lo) { best = s; }
  }
  out[id.x] = t.keys[best];
}
"#;

    #[test]
    fn the_engine_compiles_what_fxc_cannot() {
        let engine = first_engine();
        let compiled = pipeline_or_why(engine, &[FXC_CANNOT], "main");
        assert!(compiled.is_ok(), "{:?}", compiled.err());
    }

    // The landing asks the engine's tests of one build (`[profile.gate]`):
    // the shaders the app ships, and the layer that hears a wrong command.
    // That the layer is up is asked of the device itself: D3D12 hands out
    // its message queue only where the debug layer made it.
    #[test]
    fn a_build_with_assertions_stands_under_the_debug_layer_and_compiles_as_the_app_does() {
        use wgpu::hal::api::Dx12;
        use windows::Win32::Graphics::Direct3D12::ID3D12InfoQueue;
        use windows::core::Interface;

        let flags = crate::platform::instance_flags();
        assert!(!flags.contains(wgpu::InstanceFlags::DEBUG), "it skips the shaders' optimizations");
        let engine = first_engine();
        // SAFETY: the raw device is asked for an interface of its own, and
        // let go of at once.
        let heard = unsafe {
            let hal = engine.device().as_hal::<Dx12>().expect("a D3D12 device");
            hal.raw_device().cast::<ID3D12InfoQueue>().is_ok()
        };
        assert_eq!(heard, cfg!(debug_assertions));
    }

    #[test]
    fn a_missing_dxcompiler_opens_no_adapter() {
        let mut desc = wgpu::InstanceDescriptor::new_without_display_handle();
        desc.backends = super::BACKENDS;
        desc.backend_options.dx12.shader_compiler = wgpu::Dx12Compiler::DynamicDxc {
            dxc_path: r"C:\nowhere\dxcompiler.dll".into(),
        };
        let instance = wgpu::Instance::new(desc);
        assert_eq!(super::super::adapters(&instance).map(|adapters| adapters.len()), Some(0));
    }

    // The test binary is the module here, so the engine's own lookup
    // answers with the test binary's folder.
    #[test]
    fn dxcompiler_is_looked_for_beside_the_engine() {
        let exe = std::env::current_exe().expect("the test binary's path");
        assert_eq!(super::beside_engine(), exe.with_file_name("dxcompiler.dll"));
    }

    // Windows says the budget it gives this process — what a pool makes no
    // page past (kernels/pool) — and the app reads what the engine's own
    // device holds of it.
    #[test]
    fn windows_says_the_budget_it_gives_this_process() {
        let engine = first_engine();
        let memory = super::video_memory(&engine.adapter).expect("a memory report");
        assert!(memory.budget.is_some_and(|budget| budget > 0), "{memory:?}");
        // The non-local segments' use, not the local's again.
        assert!(memory.in_system.is_some_and(|bytes| bytes != memory.used), "{memory:?}");
        // And the adapter's own memory, all of it — none, it may be, where
        // the adapter shares the RAM.
        assert!(memory.total.is_some(), "{memory:?}");
        let mut report = crate::device::VideoMemoryReport::default();
        // SAFETY: the test process's engine lives as long as the process,
        // and the report is a local.
        unsafe { crate::device::gpu_engine_video_memory(engine, &mut report) };
        let said = crate::device::USED_SAID
            | crate::device::BUDGET_SAID
            | crate::device::IN_SYSTEM_SAID
            | crate::device::TOTAL_SAID;
        assert_eq!(report.flags & said, said, "{report:?}");
        assert!(report.used > 0 && report.budget > 0, "{report:?}");
        let integrated = engine.adapter.get_info().device_type == wgpu::DeviceType::IntegratedGpu;
        assert_eq!(report.flags & crate::device::INTEGRATED != 0, integrated, "{report:?}");
        assert!(integrated || report.total > 0, "{report:?}");
    }

    // Each reason D3D12 gives for a device removed is the cause the app
    // says, and one it gives none for is unsaid — a device that is there
    // among them.
    #[test]
    fn a_device_removed_is_named_by_what_d3d12_says_took_it() {
        use windows::Win32::Foundation::{E_FAIL, E_OUTOFMEMORY, S_OK};
        use windows::Win32::Graphics::Dxgi::{
            DXGI_ERROR_DEVICE_HUNG, DXGI_ERROR_DEVICE_REMOVED, DXGI_ERROR_DEVICE_RESET,
            DXGI_ERROR_DRIVER_INTERNAL_ERROR, DXGI_ERROR_INVALID_CALL,
        };

        use crate::platform::{
            WENT_BY_DRIVER, WENT_BY_MEMORY, WENT_BY_REMOVAL, WENT_BY_RESET, WENT_BY_THIS_APP,
            WENT_UNSAID,
        };

        for (reason, named) in [
            (DXGI_ERROR_DEVICE_HUNG, WENT_BY_THIS_APP),
            (DXGI_ERROR_INVALID_CALL, WENT_BY_THIS_APP),
            (DXGI_ERROR_DEVICE_REMOVED, WENT_BY_REMOVAL),
            (DXGI_ERROR_DEVICE_RESET, WENT_BY_RESET),
            (DXGI_ERROR_DRIVER_INTERNAL_ERROR, WENT_BY_DRIVER),
            (E_OUTOFMEMORY, WENT_BY_MEMORY),
            (E_FAIL, WENT_UNSAID),
            (S_OK, WENT_UNSAID),
        ] {
            assert_eq!(super::removed_by(reason), named, "{reason:?}");
        }
        let asked = super::asking_the_driver_of(first_engine().device()).expect("D3D12's device");
        assert_eq!(asked(), None, "a device that is there");
    }

    // ---- What DXC and the driver made, kept (vendor/wgpu-hal, auxil/compile_cache.rs) ----

    // What every keeping platform's pins share — and the pins of what the
    // driver made of a pipeline — are kept_tests.rs's; DXC's are here.
    use crate::platform::kept_tests::{WRITES_SEVEN, first_word, keeping, kept_files, kept_in, pipelines_found};


    fn found(engine: &crate::device::Engine) -> u64 {
        // SAFETY: only reads a count.
        unsafe { engine.device().as_hal::<super::Dx12>() }.expect("DX12").dxil_found()
    }

    fn waited(engine: &crate::device::Engine) -> u64 {
        // SAFETY: only reads a count.
        unsafe { engine.device().as_hal::<super::Dx12>() }.expect("DX12").dxil_waited()
    }



    // 🗣️유저 2026-11-13 (the-wait-window-stands-seven-seconds-on-the-surface-Q1,
    // 「디스크 캐시」): what one engine's DXC made, the next is handed — and
    // it is that kernel.
    #[test]
    fn what_dxc_made_is_handed_to_the_next_engine() {
        let turn = a_device_of_its_own();
        let kept = kept_in("handed");
        let folder = kept.path();
        let first = keeping(&turn, &folder);
        let _ = pipeline(&first, &[WRITES_SEVEN], "main");
        assert_eq!(found(&first), 0, "nothing was kept before");
        let Ok([(path, _)]) = <[_; 1]>::try_from(kept_files(&folder, "dxil")) else {
            panic!("what DXC made is kept, in one file");
        };
        // Used an hour ago — and used again now, so the last to go when the
        // folder lets its oldest go.
        let an_hour_ago = std::time::SystemTime::now() - std::time::Duration::from_secs(3600);
        let file = std::fs::File::options().write(true).open(&path).expect("the file");
        file.set_modified(an_hour_ago).expect("its age");
        drop(file);
        let next = keeping(&turn, &folder);
        let handed = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!(found(&next), 1, "the next engine is handed it");
        assert_eq!(first_word(&next, &handed), 7);
        let used = std::fs::metadata(&path).and_then(|meta| meta.modified()).expect("its age");
        assert!(used > an_hour_ago + std::time::Duration::from_secs(1800), "used now");
    }

    // A file cut short — a crash as it was written, a disk — is compiled
    // again, and kept whole.
    #[test]
    fn a_kept_file_cut_short_is_compiled_again() {
        let turn = a_device_of_its_own();
        let kept = kept_in("cut");
        let folder = kept.path();
        let _ = pipeline(&keeping(&turn, &folder), &[WRITES_SEVEN], "main");
        let Ok([(path, whole)]) = <[_; 1]>::try_from(kept_files(&folder, "dxil")) else {
            panic!("one file is kept");
        };
        std::fs::File::options()
            .write(true)
            .open(&path)
            .and_then(|file| file.set_len(whole - 1))
            .expect("the file cut short");
        let next = keeping(&turn, &folder);
        let compiled = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!(found(&next), 0, "what was cut short is handed to no one");
        assert_eq!(first_word(&next, &compiled), 7);
        assert_eq!(kept_files(&folder, "dxil"), [(path, whole)], "kept whole again");
    }

    // A file whose DXIL changed on the disk, its length kept, is compiled
    // again: the hash it holds says so.
    #[test]
    fn a_kept_file_changed_on_the_disk_is_compiled_again() {
        let turn = a_device_of_its_own();
        let kept = kept_in("changed");
        let folder = kept.path();
        let _ = pipeline(&keeping(&turn, &folder), &[WRITES_SEVEN], "main");
        let Ok([(path, _)]) = <[_; 1]>::try_from(kept_files(&folder, "dxil")) else {
            panic!("one file is kept");
        };
        let mut bytes = std::fs::read(&path).expect("the file");
        *bytes.last_mut().expect("a byte of DXIL") ^= 1;
        std::fs::write(&path, &bytes).expect("the file changed");
        let next = keeping(&turn, &folder);
        let compiled = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!(found(&next), 0, "what changed is handed to no one");
        assert_eq!(first_word(&next, &compiled), 7);
    }

    // What one asking kept, under the name of another's — as two whose
    // hashes are one would be — is not handed for that other: the whole of
    // what was asked is in the file.
    #[test]
    fn a_file_under_another_s_name_is_not_handed() {
        let turn = a_device_of_its_own();
        let kept = kept_in("renamed");
        let folder = kept.path();
        let first = keeping(&turn, &folder);
        let _ = pipeline(&first, &[WRITES_SEVEN], "main");
        let Ok([(seven, _)]) = <[_; 1]>::try_from(kept_files(&folder, "dxil")) else {
            panic!("one file is kept");
        };
        let _ = pipeline(&first, &[&WRITES_SEVEN.replace("7u", "8u")], "main");
        let eight = kept_files(&folder, "dxil").into_iter().map(|(path, _)| path).find(|path| *path != seven);
        std::fs::rename(eight.expect("the second file"), &seven).expect("put under the first's name");
        let next = keeping(&turn, &folder);
        let compiled = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!(found(&next), 0, "what another asked is handed to no one");
        assert_eq!(first_word(&next, &compiled), 7);
    }

    // ---- What DXC made as the app's Windows build was made, baked beside the engine ----

    fn found_baked(engine: &crate::device::Engine) -> u64 {
        super::shaders_found_baked(engine.device()).expect("DX12")
    }

    /// The profile `folder`'s one DXIL file was compiled for — `cs_6_8` —,
    /// as what was asked of DXC says it.
    fn profile_kept(folder: &std::path::Path) -> String {
        let Ok([(path, _)]) = <[_; 1]>::try_from(kept_files(folder, "dxil")) else {
            panic!("one file is kept");
        };
        let file = std::fs::read(path).expect("the file");
        let asked = String::from_utf8_lossy(&file);
        let at = asked.find("cs_6_").expect("a compute profile asked");
        asked[at..at + 6].to_string()
    }

    // 🗣️유저 2026-12-03 (the-wait-window-stands-seven-seconds-on-the-surface-Q3,
    // 「윈도 빌드에 DXIL 을 구워 넣는다」): what was baked is handed where
    // the folder kept has nothing — and is that kernel —, by the same file
    // law: the whole of what was asked in the file.
    #[test]
    fn what_was_baked_is_handed_where_nothing_is_kept() {
        let turn = a_device_of_its_own();
        let (made, baked, empty) = (kept_in("bake_made"), kept_in("bake_baked"), kept_in("bake_empty"));
        let _ = pipeline(&keeping(&turn, &made.path()), &[WRITES_SEVEN], "main");
        std::fs::create_dir_all(baked.path()).expect("the baked folder");
        for (path, _) in kept_files(&made.path(), "dxil") {
            std::fs::copy(&path, baked.path().join(path.file_name().expect("a name"))).expect("baked");
        }
        let next = keeping(&turn, &empty.path());
        // SAFETY: names only where the hal device reads what was baked.
        unsafe { next.device().as_hal::<super::Dx12>() }
            .expect("DX12")
            .read_baked_shaders_from(Some(baked.path().to_path_buf()));
        let handed = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!(found_baked(&next), 1, "the baked folder answered it");
        assert_eq!(first_word(&next, &handed), 7, "and it is seven's");
        assert!(kept_files(&empty.path(), "dxil").is_empty(), "nothing was compiled to keep");
        let eight = pipeline(&next, &[&WRITES_SEVEN.replace("7u", "8u")], "main");
        assert_eq!(found_baked(&next), 1, "what was not baked is compiled");
        assert_eq!(first_word(&next, &eight), 8);
    }

    // A build made by hand is laid what its machine kept, what the driver
    // made with it (`baked_beside_engine`): the first launch of one makes
    // neither again.
    #[test]
    fn what_the_driver_made_is_handed_from_the_baked_folder_too() {
        let turn = a_device_of_its_own();
        let (made, empty) = (kept_in("bake_driver_made"), kept_in("bake_driver_empty"));
        let _ = pipeline(&keeping(&turn, &made.path()), &[WRITES_SEVEN], "main");
        let next = keeping(&turn, &empty.path());
        // SAFETY: names only where the hal device reads what was baked.
        unsafe { next.device().as_hal::<super::Dx12>() }
            .expect("DX12")
            .read_baked_shaders_from(Some(made.path().to_path_buf()));
        let handed = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!((found_baked(&next), pipelines_found(&next)), (1, 1), "DXC's and the driver's");
        assert_eq!(first_word(&next, &handed), 7);
        assert!(kept_files(&empty.path(), "pso").is_empty(), "and nothing was made to keep");
    }

    /// The folder baked beside the test binary — the module here —, gone
    /// with the test, at its end or as it panics.
    struct BakedBeside(std::path::PathBuf);

    impl Drop for BakedBeside {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    // Every engine reads the folder baked beside it, as it finds DXC there
    // (`keep_shaders`): the test binary is the module here. ⚠️A kernel no
    // other test compiles, so that what is laid there for the while answers
    // no other test's engine.
    #[test]
    fn an_engine_reads_what_was_baked_beside_it() {
        let exe = std::env::current_exe().expect("the test binary's path");
        assert_eq!(super::baked_beside_engine(), Some(exe.with_file_name("dxil")));
        let thirteen = WRITES_SEVEN.replace("7u", "13u");
        let turn = a_device_of_its_own();
        let (made, empty) = (kept_in("beside_made"), kept_in("beside_empty"));
        let _ = pipeline(&keeping(&turn, &made.path()), &[&thirteen], "main");
        let beside = BakedBeside(exe.with_file_name("dxil"));
        std::fs::create_dir_all(&beside.0).expect("the baked folder");
        for (path, _) in kept_files(&made.path(), "dxil") {
            std::fs::copy(&path, beside.0.join(path.file_name().expect("a name"))).expect("baked");
        }
        let next = keeping(&turn, &empty.path());
        let handed = pipeline(&next, &[&thirteen], "main");
        assert_eq!(found_baked(&next), 1, "the folder beside the engine answered it");
        assert_eq!(first_word(&next, &handed), 13);
    }

    // The bake has each engine it opens compile for one shader model
    // (`gpu_engine_compile_shaders_as`), and an engine opened after it is
    // let go compiles for its device's own.
    #[test]
    fn an_engine_opened_as_a_model_is_said_compiles_for_it() {
        let turn = a_device_of_its_own();
        let (as_six, own) = (kept_in("model_six"), kept_in("model_own"));
        crate::platform::gpu_engine_compile_shaders_as(60);
        let six = keeping(&turn, &as_six.path());
        crate::platform::gpu_engine_compile_shaders_as(0);
        let device_own = keeping(&turn, &own.path());
        assert!(six.bakes && !device_own.bakes, "an engine told a model is the bake's");
        let _ = pipeline(&six, &[WRITES_SEVEN], "main");
        let _ = pipeline(&device_own, &[WRITES_SEVEN], "main");
        assert_eq!(profile_kept(&as_six.path()), "cs_6_0");
        let device_s = profile_kept(&own.path());
        assert!(device_s >= "cs_6_0".to_string(), "{device_s}");
        crate::platform::gpu_engine_compile_shaders_as(68);
        let as_eight = kept_in("model_eight");
        let eight = keeping(&turn, &as_eight.path());
        crate::platform::gpu_engine_compile_shaders_as(0);
        let _ = pipeline(&eight, &[WRITES_SEVEN], "main");
        assert_eq!(
            profile_kept(&as_eight.path()),
            device_s.clone().min("cs_6_8".to_string()),
            "a device that goes less compiles for its own",
        );
    }

    // The app names its folder before it opens its engine
    // (`gpu_engine_keep_shaders_in`): each engine opened from then on keeps
    // what DXC made there, and hands it to the next.
    #[test]
    fn engines_opened_once_the_app_names_a_folder_keep_their_shaders_there() {
        let turn = a_device_of_its_own();
        let kept = kept_in("named");
        let folder = kept.path();
        let named = folder.to_string_lossy().into_owned();
        // SAFETY: `named` holds its length.
        unsafe { crate::platform::gpu_engine_keep_shaders_in(named.as_ptr(), named.len(), 1) };
        let remembered = crate::platform::passes_remembered_in();
        // SAFETY: `named` holds its length.
        unsafe { crate::platform::gpu_engine_keep_shaders_in(named.as_ptr(), named.len(), 0) };
        assert_eq!(remembered.as_deref(), Some(&*folder), "and the passes asked for, where it says so");
        assert_eq!(crate::platform::passes_remembered_in(), None, "and only there");
        let (first, next) = (turn.engine(), turn.engine());
        // SAFETY: a length of 0 reads nothing.
        unsafe { crate::platform::gpu_engine_keep_shaders_in(std::ptr::null(), 0, 0) };
        let _ = pipeline(&first, &[WRITES_SEVEN], "main");
        let handed = pipeline(&next, &[WRITES_SEVEN], "main");
        assert_eq!(found(&next), 1, "the next engine is handed it");
        assert_eq!(pipelines_found(&next), 1, "and what the driver made of it");
        assert_eq!(first_word(&next, &handed), 7);
    }

    // What another source asked is not handed for this one: each is kept
    // by all that was asked, and each handed its own. (⚠️By the HLSL naga
    // makes of it: two sources that differ in a comment are one.)
    #[test]
    fn what_was_asked_otherwise_is_kept_apart() {
        let turn = a_device_of_its_own();
        let kept = kept_in("apart");
        let folder = kept.path();
        let writes_eight = WRITES_SEVEN.replace("7u", "8u");
        let first = keeping(&turn, &folder);
        let _ = pipeline(&first, &[WRITES_SEVEN], "main");
        let _ = pipeline(&first, &[&writes_eight], "main");
        assert_eq!(found(&first), 0);
        assert_eq!(kept_files(&folder, "dxil").len(), 2);
        let next = keeping(&turn, &folder);
        let (seven, eight) = (
            pipeline(&next, &[WRITES_SEVEN], "main"),
            pipeline(&next, &[&writes_eight], "main"),
        );
        assert_eq!(found(&next), 2, "each is handed");
        assert_eq!(kept_files(&folder, "pso").len(), 2);
        assert_eq!(pipelines_found(&next), 2, "and each pipeline");
        assert_eq!((first_word(&next, &seven), first_word(&next, &eight)), (7, 8));
    }

    /// What `WRITES_SEVEN` is kept as, made by an engine of its own in a
    /// folder of its own: (its file's name, its bytes).
    fn seven_as_kept(turn: &DeviceTurn, name: &str) -> (std::ffi::OsString, Vec<u8>) {
        let kept = kept_in(name);
        let folder = kept.path();
        let _ = pipeline(&keeping(turn, &folder), &[WRITES_SEVEN], "main");
        let Ok([(path, _)]) = <[_; 1]>::try_from(kept_files(&folder, "dxil")) else {
            panic!("one file is kept");
        };
        let kept = (path.file_name().expect("a name").to_owned(), std::fs::read(&path).expect("the file"));
        kept
    }

    /// A turn on `WRITES_SEVEN` in `folder` — as another process takes it
    /// as it compiles — held by the file this gives, till it is deleted.
    fn a_turn_on_seven(folder: &std::path::Path, kept_as: &std::ffi::OsStr) -> std::path::PathBuf {
        std::fs::create_dir_all(folder).expect("the folder");
        let turn = folder.join(kept_as).with_extension("turn");
        std::fs::File::create_new(&turn).expect("the turn");
        turn
    }

    /// What an engine keeping its shaders in `folder` makes of
    /// `WRITES_SEVEN` on a thread of its own, the main thread running
    /// `then` once that compile waits on another's turn — and `till` holds
    /// of it — before it hears: (the engine, what the kernel wrote).
    ///
    /// 🧪IN TURN, NOT IN TIME (board a-kernel-wait-test-goes-red-under-load,
    /// 11-18): ↩️the main thread slept 500 ms and ran `then`, and on a
    /// machine under load the compile might not have looked by then — a
    /// pin of a wait that need not have waited.
    fn seven_beside(
        turn: &DeviceTurn,
        folder: &std::path::Path,
        till: impl Fn(&crate::device::Engine) -> bool,
        then: impl FnOnce(),
    ) -> (crate::device::Engine, u32) {
        let engine = keeping(turn, folder);
        let word = std::thread::scope(|scope| {
            let compiling = scope.spawn(|| pipeline(&engine, &[WRITES_SEVEN], "main"));
            while waited(&engine) == 0 || !till(&engine) {
                assert!(!compiling.is_finished(), "the compile ended without waiting on the turn");
                std::thread::yield_now();
            }
            then();
            let compiled = compiling.join().expect("the compile");
            first_word(&engine, &compiled)
        });
        (engine, word)
    }

    /// No more than the wait: [`seven_beside`] runs `then` as soon as the
    /// compile waits.
    fn at_once(_: &crate::device::Engine) -> bool {
        true
    }

    fn said(engine: &crate::device::Engine) -> u64 {
        // SAFETY: only reads a count.
        unsafe { engine.device().as_hal::<super::Dx12>() }.expect("DX12").dxil_said()
    }

    // 🧭an-engine-setup-hangs-in-a-batch (2026-11-23): a turn waited for
    // past `TURN_SAID` is said on stderr — once as the wait goes on, once
    // as it ends — and a wait shorter is said nowhere
    // (`a_kernel_another_compiles_now_is_waited_for`). A test's engine
    // compiles on the test's isolate, so a wait for a turn stands where no
    // Dart timeout speaks, and stderr is what such a run leaves.
    #[test]
    fn a_turn_waited_for_long_is_said_as_it_goes_on_and_as_it_ends() {
        let turn = a_device_of_its_own();
        let (kept_as, _) = seven_as_kept(&turn, "said_made");
        let kept = kept_in("said");
        let folder = kept.path();
        let held = a_turn_on_seven(&folder, &kept_as);
        let (engine, word) = seven_beside(&turn, &folder, |engine| said(engine) > 0, || {
            std::fs::remove_file(&held).expect("the other lets go");
        });
        assert_eq!(said(&engine), 2, "said as it went on, and as it took the turn");
        assert_eq!((found(&engine), word), (0, 7), "compiled here");
    }

    // 🧭an-engine-setup-hangs-in-a-batch: a turn says whose it is — the
    // process that holds it — for whoever waits on it to say.
    //
    // 🧪COMPILE AFTER COMPILE, TILL A TURN IS SEEN (board
    // a-turn-says-whose-it-is-misses-the-turn-under-load, 2026-12-24): ↩️one
    // was looked at, and on a machine under load the look can come once its
    // turn is gone — a batch of lanes stopped on that. Each compiles a
    // kernel of its own ([`seven_slowly`]).
    #[test]
    fn a_turn_says_whose_it_is() {
        let turn = a_device_of_its_own();
        let kept = kept_in("whose");
        let folder = kept.path();
        let engine = keeping(&turn, &folder);
        let seen_in_one = |_| {
            let slowly = seven_slowly();
            std::thread::scope(|scope| {
                let compiling = scope.spawn(|| pipeline(&engine, &[slowly.as_str()], "main"));
                loop {
                    let whose = kept_files(&folder, "turn")
                        .into_iter()
                        .find_map(|(path, _)| std::fs::read_to_string(path).ok().filter(|it| !it.is_empty()));
                    if whose.is_some() || compiling.is_finished() {
                        break whose;
                    }
                    std::thread::yield_now();
                }
            })
        };
        let whose = (0..64).find_map(seen_in_one);
        assert_eq!(whose, Some(std::process::id().to_string()));
    }

    // 🚨A kernel another process compiles now is waited for — what it
    // keeps handed — not compiled beside it: a new kernel is compiled once
    // on a machine (board two-tests-spend-the-wait-windows-minute-under-load).
    #[test]
    fn a_kernel_another_compiles_now_is_waited_for() {
        let turn = a_device_of_its_own();
        let (kept_as, bytes) = seven_as_kept(&turn, "waited_made");
        let kept = kept_in("waited");
        let folder = kept.path();
        let held = a_turn_on_seven(&folder, &kept_as);
        let (engine, word) = seven_beside(&turn, &folder, at_once, || {
            let beside = folder.join("beside.tmp");
            std::fs::write(&beside, &bytes).expect("kept by the other");
            std::fs::rename(&beside, folder.join(&kept_as)).expect("under its name");
            std::fs::remove_file(&held).expect("the other lets go");
        });
        assert_eq!(found(&engine), 1, "handed what the other kept, not compiled again");
        assert_eq!(word, 7);
        assert_eq!(said(&engine), 0, "a wait shorter than `TURN_SAID` is said nowhere");
    }

    /// `WRITES_SEVEN` after a long run of sums: a kernel DXC takes a while
    /// over, as a real one does — long past a waiter's look (`TURN_LOOK`).
    /// The sums start from the buffer and are written where the buffer
    /// held a 1 — it holds a 0 — so DXC can drop none of them.
    ///
    /// 🧪Seeded anew each time it is asked for, so that the driver has
    /// never made its pipeline either: NVIDIA keeps what it made of the
    /// same kernel from run to run, and made it again in a millisecond —
    /// a pipeline's turn let go at once passed so (11-18), the second
    /// engine looking after the first had kept it.
    fn seven_slowly() -> String {
        let seed = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |since| since.as_nanos() as u32)
            ^ std::process::id();
        let sums = "    x = x * 1664525u + 1013904223u;\n".repeat(SLOW_SUMS);
        format!(
            "@group(0) @binding(0) var<storage, read_write> out: array<u32>;
@compute @workgroup_size(1)
fn main() {{
    var x = out[0] ^ {seed}u;
{sums}    out[0] = select(7u, x, out[0] == 1u);
}}"
        )
    }

    /// 🔬2026-11-17 (this machine, debug): an engine of its own made it in
    /// 180 ms, the next one handed it in 62 — the turn held some 120 ms,
    /// twelve looks.
    const SLOW_SUMS: usize = 400;

    // Two engines that ask for a new kernel at once — two processes' suites
    // as a run starts — compile it once, and make its pipeline once: each
    // turn is held through what it makes, whichever comes second waiting
    // for it or reading it after.
    // 🧪On a kernel DXC takes long over: on a quick one, a turn let go as
    // the compile starts passed too — the second engine's look came after
    // the first had kept it.
    #[test]
    fn two_engines_asking_for_a_new_kernel_at_once_compile_it_once() {
        let turn = a_device_of_its_own();
        let kept = kept_in("at_once");
        let folder = kept.path();
        let (one, other) = (keeping(&turn, &folder), keeping(&turn, &folder));
        let both = std::sync::Barrier::new(2);
        let slowly = seven_slowly();
        let words = std::thread::scope(|scope| {
            let [one, other] = [&one, &other].map(|engine| {
                let (both, slowly) = (&both, slowly.as_str());
                scope.spawn(move || {
                    both.wait();
                    first_word(engine, &pipeline(engine, &[slowly], "main"))
                })
            });
            (one.join().expect("one"), other.join().expect("the other"))
        });
        assert_eq!(words, (7, 7));
        assert_eq!(found(&one) + found(&other), 1, "compiled by one, handed to the other");
        assert_eq!(
            pipelines_found(&one) + pipelines_found(&other),
            1,
            "and its pipeline made by one, handed to the other"
        );
    }

    // A turn let go with nothing kept — its compile failed, its process
    // ended — is taken: the kernel compiled here, kept, and the turn gone.
    #[test]
    fn a_turn_let_go_with_nothing_kept_is_taken() {
        let turn = a_device_of_its_own();
        let (kept_as, _) = seven_as_kept(&turn, "let_go_made");
        let kept = kept_in("let_go");
        let folder = kept.path();
        let held = a_turn_on_seven(&folder, &kept_as);
        let (engine, word) = seven_beside(&turn, &folder, at_once, || {
            std::fs::remove_file(&held).expect("let go");
        });
        assert_eq!((found(&engine), word), (0, 7), "compiled here");
        let kept = kept_files(&folder, "dxil").into_iter().map(|(path, _)| path).collect::<Vec<_>>();
        assert_eq!(kept, [folder.join(&kept_as)], "kept");
        assert_eq!(kept_files(&folder, "turn"), [], "and the turns gone with their holder");
    }

    // A turn taken longer ago than a compile stands — its holder gone
    // without letting it go, the power cut — is not waited for: compiled
    // past, as with no turn.
    #[test]
    fn a_turn_past_its_standing_is_not_waited_for() {
        let turn = a_device_of_its_own();
        let (kept_as, _) = seven_as_kept(&turn, "stale_made");
        let kept = kept_in("stale");
        let folder = kept.path();
        let held = a_turn_on_seven(&folder, &kept_as);
        let an_hour_ago = std::time::SystemTime::now() - std::time::Duration::from_secs(3600);
        let file = std::fs::File::options().write(true).open(&held).expect("the turn");
        file.set_modified(an_hour_ago).expect("its age");
        drop(file);
        // On a thread let go of where it waits on: a wait for a turn that is
        // never let go of ends this test, not the run.
        let engine = keeping(&turn, &folder);
        let (heard, hear) = std::sync::mpsc::channel();
        std::thread::spawn(move || {
            let compiled = pipeline(&engine, &[WRITES_SEVEN], "main");
            let _ = heard.send((found(&engine), first_word(&engine, &compiled)));
        });
        let compiled = hear.recv_timeout(std::time::Duration::from_secs(10)).expect("not waited for");
        assert_eq!(compiled, (0, 7), "compiled here");
    }

    // A folder past what it may hold lets go of what was used longest ago,
    // as a device starts to keep its shaders there.
    #[test]
    fn a_folder_past_its_most_lets_its_oldest_go() {
        let turn = a_device_of_its_own();
        let kept = kept_in("most");
        let folder = kept.path();
        std::fs::create_dir_all(&folder).expect("the folder");
        let old = folder.join("old.dxil");
        let new = folder.join("new.dxil");
        for (path, mib, age) in [(&old, 40, 3600), (&new, 30, 0)] {
            let file = std::fs::File::create(path).expect("a file");
            file.set_len(mib << 20).expect("its length");
            let then = std::time::SystemTime::now() - std::time::Duration::from_secs(age);
            file.set_modified(then).expect("its age");
        }
        drop(keeping(&turn, &folder));
        assert!(!old.exists(), "the one used longest ago went");
        assert!(new.exists(), "what fits stayed");
    }
}
