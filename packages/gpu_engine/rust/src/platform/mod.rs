//! The way to Flutter's screen without a copy, one file per platform with
//! the same face: Windows hands Flutter a texture the engine made
//! (windows.rs), and so do iOS and macOS, through an IOSurface (apple.rs),
//! Linux, through a dma-buf (linux.rs), and Android, through an
//! AHardwareBuffer (android.rs); the rest have no bridge yet.
//!
//! 🚨THE LAW OF A SCREEN'S BUFFER: what is handed to Flutter is laid out so
//! that the engine's device and Flutter's read it alike with nothing
//! handed between them — no compression for one to resolve, no layout for
//! one to change. Each platform keeps it by how it makes the buffer:
//! - Windows: ALLOW_SIMULTANEOUS_ACCESS — the texture decays to COMMON
//!   once the engine's work on it finishes (windows.rs).
//! - Linux: the LINEAR modifier (linux.rs).
//! - Android: CPU_READ_RARELY, which drivers lay out uncompressed
//!   (android.rs, `allocated`). A request to the driver, not a guarantee
//!   as LINEAR is — so the debug screen's check measures a buffer laid
//!   each way (the app's `ScreenCheck`, [`Laid`]).
//! - iOS and macOS: an IOSurface (apple.rs) — how Metal keeps it there has
//!   not been read (공통 2026-11-24).
//!
//! 🗣️유저 2026-11-24 (card the-galaxy-tab-canvas-went-slow-on-build-1095,
//! through 관제): 「2번은 안드만 해당이야? 통일해도 이거는 통일안된단거야?
//! 통일기준으로 정하면안되나」 — one law, which Android alone broke till
//! then (an OPTIMAL image laid as its driver chose).
//!
//! 🚨AND A BUFFER IS DRAWN ON AGAIN ONLY ONCE FLUTTER HAS FINISHED READING
//! IT (risk 1 of that card, 2026-11-24): one law for every platform, kept
//! by the app's `ScreenTurns` — three buffers, the next drawn on one let go
//! of two of the app's frames ago, and read, where Flutter says what it
//! has read ([`crate::screen_reads`]). Where it says so is each platform's:
//! - Android: Anicel's Flutter, patches 0007 (Vulkan, by an empty submit)
//!   and 0008 (GL, by a fence behind the frame) — the texture tells its paints
//!   submitted and read.
//! - Windows: patch 0015, where the Flutter that runs is Anicel's — a fence
//!   passes each of its frames, and the app asks it of the last that may read
//!   the buffer ([`flutters_frames`]).
//! - Linux, iOS and macOS: nothing says it yet, and the frames alone
//!   answer (the card's table of what each could tell it by, and why not
//!   where it cannot).

#[cfg(target_os = "android")]
mod android;
#[cfg(target_vendor = "apple")]
mod apple;
pub(crate) mod flutters_frames;
#[cfg(target_os = "linux")]
mod linux;
pub(crate) mod under;
#[cfg(any(target_os = "android", target_os = "linux"))]
mod vulkan;
#[cfg(all(test, any(target_os = "android", target_os = "linux")))]
mod vulkan_tests;
#[cfg(all(test, any(windows, target_os = "linux")))]
mod kept_tests;
#[cfg(not(any(
    windows,
    target_os = "android",
    target_vendor = "apple",
    target_os = "linux"
)))]
mod unsupported;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "android")]
use self::android as native;
#[cfg(target_vendor = "apple")]
use self::apple as native;
#[cfg(target_vendor = "apple")]
pub(crate) use self::apple::in_its_turn;
#[cfg(target_os = "linux")]
use self::linux as native;
#[cfg(not(any(
    windows,
    target_os = "android",
    target_vendor = "apple",
    target_os = "linux"
)))]
use self::unsupported as native;
#[cfg(windows)]
use self::windows as native;

#[cfg(not(windows))]
pub(crate) use self::unsignalled::{Signal, signalled};
#[cfg(windows)]
pub(crate) use self::windows::{AskedAnywhere, Signal, signalled};
pub(crate) use native::{
    adapter_luid, asking_the_driver_of, buffer_apart, video_memory, views_held,
};

use std::ffi::c_void;
use std::path::PathBuf;
use std::sync::{Mutex, PoisonError};

use crate::device::{Engine, Sent, answered_within, let_go_unwaited, open_limit};
use crate::fail;
use crate::kernels::composite::Lent;

/// Where the GPU is waited for by wgpu alone (`windows::Signal`): no screen
/// here is put up by a present of wgpu's, the one call of ours that a wait
/// of its own holds up.
#[cfg(not(windows))]
mod unsignalled {
    #[derive(Clone)]
    pub(crate) enum Signal {}

    impl Signal {
        pub(crate) fn waited_out(&self) {
            match *self {}
        }
    }

    pub(crate) fn signalled(_: &wgpu::Queue) -> Option<Signal> {
        None
    }
}

/// A buffer of `desc` made by wgpu's own allocator, or none where the
/// device refuses it for want of memory: [`buffer_apart`] where wgpu's own
/// is already apart.
#[cfg(not(any(windows, target_os = "android", target_os = "linux")))]
fn buffer_by_wgpu(device: &wgpu::Device, desc: &wgpu::BufferDescriptor) -> Option<wgpu::Buffer> {
    let made = device.push_error_scope(wgpu::ErrorFilter::OutOfMemory);
    let buffer = device.create_buffer(desc);
    match pollster::block_on(made.pop()) {
        Some(_) => None,
        None => Some(buffer),
    }
}

/// What the instance checks beside the work: the backend's own validation
/// wherever the build carries its assertions — on DX12 the debug layer, whose
/// error ends the process — and ⛔never wgpu's `DEBUG`, which its own default
/// (`InstanceFlags::from_build_config`) puts on with it: on DX12 that has
/// every shader compiled with its optimizations skipped, so a debug build
/// tested shaders the app never runs, and what only the optimizer refuses
/// (the grid kernel's X3507, 2026-11-05) was red in release alone. One build
/// sees both now (`[profile.gate]`, Cargo.toml).
pub(crate) fn instance_flags() -> wgpu::InstanceFlags {
    let mut flags = wgpu::InstanceFlags::VALIDATION_INDIRECT_CALL;
    flags.set(wgpu::InstanceFlags::VALIDATION, cfg!(debug_assertions));
    flags
}

/// The instance the engine's adapters come from.
pub(crate) fn instance() -> wgpu::Instance {
    let mut desc = wgpu::InstanceDescriptor::new_without_display_handle();
    desc.backends = native::BACKENDS;
    desc.flags = instance_flags();
    #[cfg(windows)]
    {
        desc.backend_options.dx12.shader_compiler = windows::shader_compiler();
        // The engine's thread stands behind no screen's compositor: a step
        // is shown over the one on its way (under.rs), not after it.
        desc.backend_options.dx12.latency_waitable_object =
            wgpu::Dx12UseFrameLatencyWaitableObject::DontWait;
        if let Some(model) = dxc_model(*SHADERS_COMPILED_AS.lock().unwrap_or_else(PoisonError::into_inner)) {
            // SAFETY: a model the pinned DXC compiles for (rust/build.rs —
            // v1.9, 6.0 to 6.9), and none of the engine's kernels asks for a
            // feature of one (`gpu_engine_compile_shaders_as`).
            desc.backend_options.dx12.force_shader_model =
                unsafe { wgpu::ForceShaderModelToken::with_shader_model(model) };
        }
    }
    wgpu::Instance::new(desc)
}

/// The shader model each engine opened from now on compiles its shaders
/// for ([`gpu_engine_compile_shaders_as`]) — none, the device's own.
static SHADERS_COMPILED_AS: Mutex<Option<u32>> = Mutex::new(None);

/// Whether an engine opened now is a bake's: one that compiles for a model
/// said to it ([`gpu_engine_compile_shaders_as`]), not for its device's.
pub(crate) fn bakes() -> bool {
    SHADERS_COMPILED_AS.lock().unwrap_or_else(PoisonError::into_inner).is_some()
}

/// DXC's shader model `said` names — `60` for 6.0 to `69` for 6.9 —, none
/// where it names none.
#[cfg(windows)]
fn dxc_model(said: Option<u32>) -> Option<wgpu::DxcShaderModel> {
    use wgpu::DxcShaderModel as Model;
    Some(match said? {
        60 => Model::V6_0,
        61 => Model::V6_1,
        62 => Model::V6_2,
        63 => Model::V6_3,
        64 => Model::V6_4,
        65 => Model::V6_5,
        66 => Model::V6_6,
        67 => Model::V6_7,
        68 => Model::V6_8,
        69 => Model::V6_9,
        _ => return None,
    })
}

/// Has each engine opened from now on compile its shaders for the shader
/// model `model` names — `60` for 6.0 to `69` for 6.9 —, where its device
/// goes as high: a device that goes less compiles for its own, as does
/// every engine where `model` names none (0). D3D12's alone: elsewhere the
/// driver compiles what the engine hands it, and this changes nothing.
///
/// ⛔THE BAKE'S ALONE (tool/release_build.sh): it compiles all the app
/// asks ahead for each model a device may ask for its own, so that a
/// launch finds what its device compiles in the folder baked beside the
/// engine (`windows::baked_beside_engine`). 🗣️유저 2026-12-03
/// (the-wait-window-stands-seven-seconds-on-the-surface-Q3, 「윈도 빌드에
/// DXIL 을 구워 넣는다」). The app's own engines compile for their device's
/// model, as they always did: a lower one ran the composite 9–14% slower
/// (`windows::baked_beside_engine` has the measure).
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_compile_shaders_as(model: u32) {
    *SHADERS_COMPILED_AS.lock().unwrap_or_else(PoisonError::into_inner) =
        (model != 0).then_some(model);
}

/// The adapters the engine may open on, through the platform's backend —
/// asked of the driver within [`open_limit`], or none and why
/// ([`answered_within`]: the driver lists them inside
/// `enumerate_adapters`, whose future is ready already, as it opens a
/// device). 🗣️관제 2026-11-25 13:17 (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places E3): 「E1 의 같은
/// 도우미로 — 같은 법 · 같은 한도 · 같은 보고」. ↩️Asked with no end till
/// 2026-11-25.
pub(crate) fn adapters(instance: &wgpu::Instance) -> Option<Vec<wgpu::Adapter>> {
    let asked = instance.clone();
    match answered_within(open_limit(), move || {
        pollster::block_on(asked.enumerate_adapters(native::BACKENDS))
    }) {
        Ok(adapters) => Some(adapters),
        Err(why) => fail(format!("the driver did not list its adapters: {why}")),
    }
}

/// The adapter whose LUID is `luid`, asked as [`adapters`] are — or
/// `Some(None)`, with no adapter of that LUID or one the driver made no
/// device on ([`adapters_said`] tells which). A device is made on it alone
/// (`native::adapter_of`): listing them all made one on each, and the
/// first device on an adapter loads its driver — on a machine with two
/// GPUs, the driver of the one the app never draws on too.
pub(crate) fn adapter_of(instance: &wgpu::Instance, luid: u64) -> Option<Option<wgpu::Adapter>> {
    let asked = instance.clone();
    match answered_within(open_limit(), move || native::adapter_of(&asked, luid)) {
        Ok(adapter) => Some(adapter),
        Err(why) => fail(format!("the driver did not open adapter {luid:#x}: {why}")),
    }
}

/// What the driver said of its adapters as `listed` was asked for, for the
/// words of an open that finds none of them its own: each listed by its
/// name and LUID, and — on Windows — each D3D12 would make no device on,
/// with what it said (`windows::refused_adapters` has why).
pub(crate) fn adapters_said(listed: &[wgpu::Adapter]) -> String {
    #[cfg_attr(not(windows), allow(unused_mut))]
    let mut said: Vec<String> = listed
        .iter()
        .map(|adapter| match adapter_luid(adapter) {
            Some(luid) => format!("{} {luid:#x}", adapter.get_info().name),
            None => adapter.get_info().name,
        })
        .collect();
    if said.is_empty() {
        said.push("none".to_owned());
    }
    #[cfg(windows)]
    said.extend(windows::refused_adapters());
    format!("the driver listed {}", said.join(", "))
}

/// The folder the app named for the shaders the engines it opens compile
/// ([`gpu_engine_keep_shaders_in`]) — none till it names one —, and whether
/// they keep there which passes the app's plans ask for, too
/// ([`passes_remembered_in`]).
static SHADERS_KEPT_IN: Mutex<Option<(PathBuf, bool)>> = Mutex::new(None);

/// The folder where the engines opened now keep which passes plans ask for
/// (kernels/composite/asked_before.rs) — none where the app named none for
/// it: a test's runs share one folder on a machine, and each would make at
/// its first rest what all of them asked for.
pub(crate) fn passes_remembered_in() -> Option<PathBuf> {
    let named = SHADERS_KEPT_IN.lock().unwrap_or_else(PoisonError::into_inner);
    named.as_ref().filter(|&&(_, remembers)| remembers).map(|(folder, _)| folder.clone())
}

/// Keeps what `device`'s shader compiler makes in the app's folder for
/// them ([`SHADERS_KEPT_IN`]), for the next launch to hand the driver
/// instead of compiling it again — 🚨ON EVERY PLATFORM, each backend by its
/// own means (`native::keep_shaders`): D3D12 keeps what DXC makes and what
/// the driver makes of each pipeline, Vulkan (Android, Linux) what the
/// driver makes of each pipeline — both by one code (vendor/wgpu-hal,
/// auxil/compile_cache.rs) — and on Apple the OS keeps Metal's itself
/// (apple.rs). 🗣️유저 2026-11-13,
/// the-wait-window-stands-seven-seconds-on-the-surface-Q1 「디스크 캐시」.
///
/// ↩️TILL 2026-11-24 WINDOWS ALONE KEPT ANY (`#[cfg(windows)]` here, by no
/// one's word — the cards say only that the Surface was where it was
/// measured): the Galaxy Tab (Adreno 740, Vulkan) compiled every kernel
/// and pass at every launch (card the-galaxy-tab-canvas-went-slow-on-build-
/// 1095, 2026-11-24 — 「앱 키고 초기에 스트로크 초기렉 아직있고, 시간지나면
/// 점점 괜찮아져」). 🗣️관제 the same day: the law split by platform made one
/// (절대명령 1).
pub(crate) fn keep_shaders(device: &wgpu::Device) {
    let named = SHADERS_KEPT_IN.lock().unwrap_or_else(PoisonError::into_inner).clone();
    native::keep_shaders(device, named.map(|(folder, _)| folder));
}

/// Lets go of each of `device`'s shader modules' naga IR once a pipeline
/// is made of it — 🚨ON EVERY PLATFORM, by one code (vendor/wgpu-hal,
/// auxil/let_go.rs): wgpu keeps a module, and the IR in it, as long as the
/// pipeline made of it, and reads it again only to make another pipeline
/// of it — which the engine never does: each of its pipelines is made of a
/// module of its own (`kernels/shared`: `compiled`, `render_pipeline`),
/// and wgpu's own are made as the device opens, before this. 🔬22.5 MB of
/// the Rust heap with every kernel compiled ahead (auxil/let_go.rs).
/// 🗣️관제 2026-12-12 (card an-empty-project-already-holds-1-8-gb ⓐ, 「대가
/// 없는 순수 덜기」).
pub(crate) fn let_go_of_shader_ir(device: &wgpu::Device) {
    native::let_go_of_shader_ir(device);
}

/// How many of `device`'s modules' IR was let go of
/// ([`let_go_of_shader_ir`]) — none where there is no backend.
#[cfg(test)]
pub(crate) fn shader_ir_let_go(device: &wgpu::Device) -> Option<u64> {
    native::shader_ir_let_go(device)
}

/// How many of `device`'s pipelines the folder it keeps them in has
/// answered since it opened ([`keep_shaders`]) — none where the OS keeps
/// them and says nothing (Apple).
pub(crate) fn pipelines_found(device: &wgpu::Device) -> Option<u64> {
    native::pipelines_found(device)
}

/// Names the folder — `folder`'s `length` bytes of UTF-8 — where each
/// engine opened from now on keeps the shaders it compiles
/// ([`keep_shaders`]), and — `remembers` not 0 — which passes the app's
/// plans ask for ([`passes_remembered_in`]); none where `length` is 0.
///
/// # Safety
/// `folder` holds `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_keep_shaders_in(folder: *const u8, length: usize, remembers: i32) {
    let named = (length > 0).then(|| {
        // SAFETY: see the function's contract.
        let bytes = unsafe { std::slice::from_raw_parts(folder, length) };
        (PathBuf::from(String::from_utf8_lossy(bytes).into_owned()), remembers != 0)
    });
    *SHADERS_KEPT_IN.lock().unwrap_or_else(PoisonError::into_inner) = named;
}

/// This process's use of the adapter's memory, in bytes, and the budget
/// the OS gives it there where the OS says one — and what of its video
/// memory lies in the system's RAM where the OS says that: moved out past
/// the budget, or made there for the CPU to reach — and all the adapter's
/// own memory, where the OS says that.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct VideoMemory {
    pub used: u64,
    pub budget: Option<u64>,
    pub in_system: Option<u64>,
    pub total: Option<u64>,
}

/// Whether `used` bytes grown by `grows` keep within `budget` — where there
/// is one.
pub(crate) fn within_budget(used: u64, budget: Option<u64>, grows: u64) -> bool {
    budget.is_none_or(|budget| used.checked_add(grows).is_some_and(|sum| sum <= budget))
}

/// WHY A DEVICE WENT, as far as the engine can tell — what the app says of
/// it to the person once it stands on another (`gpu_engine_went_by`).
///
/// 🗣️유저 2026-11-11 (a-lost-gpu-device-keeps-the-unsaved-tiles): 「그래픽
/// 장치가 왜 다시시작되었는지는 알수있게. 사용자는 앱 원인인지 다른건지
/// 모르니까 어느정도는 투명하게. 물론 확실하게 모를 가능성 높으니 그 경우
/// 가능성높은 원인을 알려주도록」 — so a cause is named only where something
/// says it: the platform, of a device its driver took ([`DriverAsked`]),
/// or wgpu, of one it gave up itself (`Refusals::went_by`). This one is
/// where nothing does.
///
/// ⚠️The numbers are the ABI's: Dart names them in this order
/// (`GpuDeviceWent`).
pub const WENT_UNSAID: u32 = 0;
/// For want of video memory.
pub const WENT_BY_MEMORY: u32 = 1;
/// Over what this app sent it.
pub const WENT_BY_THIS_APP: u32 = 2;
/// Removed or turned off, or its driver upgraded.
pub const WENT_BY_REMOVAL: u32 = 3;
/// Reset over a command badly formed — whose, nothing says.
pub const WENT_BY_RESET: u32 = 4;
/// Reset by its driver, which failed.
pub const WENT_BY_DRIVER: u32 = 5;

/// What asks a device's driver whether it took the device
/// ([`asking_the_driver_of`]), and why where it did (`WENT_*`) — waiting
/// on nothing, from whatever thread asks.
pub(crate) type DriverAsked = Box<dyn Fn() -> Option<u32> + Send>;

/// A texture kernels write — and, where the platform shares textures,
/// Flutter shows.
pub struct Surface {
    pub(crate) texture: wgpu::Texture,
    /// What Flutter opens it by — none for a shot's, which nothing shows
    /// ([`Surface::of_a_shot`]).
    shared: Option<native::SharedHandle>,
    /// By whom it is read beneath the app's window (under.rs).
    beneath: under::ReadBeneath,
    /// The spare a shot's texture is, back with the engine's as the surface
    /// is let go of.
    _spare: Option<Lent<wgpu::Texture>>,
}

/// The format of a surface of BGRA or RGBA 8-bit unorm texels.
pub(crate) fn surface_format(bgra: bool) -> wgpu::TextureFormat {
    if bgra {
        wgpu::TextureFormat::Bgra8Unorm
    } else {
        wgpu::TextureFormat::Rgba8Unorm
    }
}

/// What a surface the kernels write is made to be, wherever it is made —
/// each platform's shared texture and the engine's own
/// (`device::storage_texture`): stored to by the kernels, drawn on by the
/// grid screen's pass (`kernels/timeline/grid/lay.rs`), copied from — and
/// copied onto: the frame before's texels, from the surface it was drawn
/// on (`kernels/composite/moved.rs`'s 🚨FROM ANOTHER SURFACE).
///
/// ⚠️Each platform makes its memory for these in its own words besides —
/// D3D12's resource flags, Metal's texture usage, Vulkan's image usage and
/// an AHardwareBuffer's — beside where it names this.
pub(crate) const SURFACE_USES: wgpu::TextureUsages = wgpu::TextureUsages::STORAGE_BINDING
    .union(wgpu::TextureUsages::COPY_SRC)
    .union(wgpu::TextureUsages::COPY_DST)
    .union(wgpu::TextureUsages::RENDER_ATTACHMENT);

/// Whether a compute pass on `engine` stores to a surface of `format`:
/// BGRA only where the adapter has the feature (`Engine::on` asks for it
/// wherever it is). Asked before a surface is made, and before a pass that
/// stores to one is compiled ahead of it: the device would raise either.
pub(crate) fn stores(engine: &Engine, format: wgpu::TextureFormat) -> bool {
    format != wgpu::TextureFormat::Bgra8Unorm
        || engine
            .device()
            .features()
            .contains(wgpu::Features::BGRA8UNORM_STORAGE)
}

/// How a surface's memory is to be laid out, where the platform lets the
/// engine say: Android alone does (platform/android.rs, `allocated`) —
/// there a screen asks for the layout the CPU may read too, which drivers
/// keep uncompressed, and the debug screen's check makes one of each to
/// tell whether that was needed. The others take what they make.
#[derive(Clone, Copy)]
pub enum Laid {
    ForTheCpuToo,
    AsTheDriverChooses,
}

/// AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE (hardware_buffer.h).
const AHB_USAGE_GPU_SAMPLED_IMAGE: u64 = 1 << 8;
/// AHARDWAREBUFFER_USAGE_CPU_READ_RARELY (hardware_buffer.h).
const AHB_USAGE_CPU_READ_RARELY: u64 = 2;
/// AHARDWAREBUFFER_USAGE_GPU_FRAMEBUFFER (hardware_buffer.h): what an image
/// drawn on — COLOR_ATTACHMENT, the grid screen's pass's — is imported from
/// (the Vulkan spec's table of AHardwareBuffer usage equivalence).
const AHB_USAGE_GPU_FRAMEBUFFER: u64 = 1 << 9;

/// AHARDWAREBUFFER_USAGE_COMPOSER_OVERLAY (hardware_buffer.h): what the
/// system's compositor may show as it is, drawing nothing itself.
const AHB_USAGE_COMPOSER_OVERLAY: u64 = 1 << 11;

/// The AHardwareBuffer usage a surface laid `laid` is allocated with on
/// Android (android.rs, `allocated`): Flutter samples it, the grid's screen
/// draws on it (`kernels/timeline/grid/lay.rs`), the system's compositor
/// shows it itself (under/handed.rs), and the CPU may
/// read it now and then where [`Laid::ForTheCpuToo`]. Written here rather
/// than there because a host test reads it — no test machine compiles the
/// Android file (관제 2026-11-24 02:36: the check's two layouts must be
/// two in fact, card the-galaxy-tab-canvas-went-slow-on-build-1095).
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub(crate) const fn ahb_usage(laid: Laid) -> u64 {
    let gpu = AHB_USAGE_GPU_SAMPLED_IMAGE | AHB_USAGE_GPU_FRAMEBUFFER | AHB_USAGE_COMPOSER_OVERLAY;
    match laid {
        Laid::ForTheCpuToo => gpu | AHB_USAGE_CPU_READ_RARELY,
        Laid::AsTheDriverChooses => gpu,
    }
}

#[cfg(test)]
mod laid_tests {
    use super::*;

    /// The CPU's usage bits of an AHardwareBuffer (hardware_buffer.h:
    /// CPU_READ_MASK 0xF, CPU_WRITE_MASK 0xF0).
    const CPU: u64 = 0xFF;

    #[test]
    fn a_screen_asks_for_the_cpu_too_and_the_drivers_own_for_none_of_it() {
        assert_eq!(ahb_usage(Laid::ForTheCpuToo) & CPU, AHB_USAGE_CPU_READ_RARELY);
        assert_eq!(ahb_usage(Laid::AsTheDriverChooses) & CPU, 0);
        for laid in [Laid::ForTheCpuToo, Laid::AsTheDriverChooses] {
            assert_ne!(ahb_usage(laid) & AHB_USAGE_GPU_SAMPLED_IMAGE, 0, "Flutter samples both");
            assert_ne!(ahb_usage(laid) & AHB_USAGE_GPU_FRAMEBUFFER, 0, "the grid's screen draws on both");
            assert_ne!(ahb_usage(laid) & AHB_USAGE_COMPOSER_OVERLAY, 0, "the compositor shows both");
        }
    }
}

impl Surface {
    fn new(engine: &Engine, width: u32, height: u32, format: wgpu::TextureFormat, laid: Laid) -> Option<Self> {
        Self::made_of(engine, width, height, format)?;
        match native::create(engine.device(), width, height, format, laid) {
            Ok((texture, shared)) => {
                Some(Self { texture, shared: Some(shared), beneath: Default::default(), _spare: None })
            }
            Err(error) => fail(error),
        }
    }

    /// A surface a frame is shown on to be copied from — a picture for a
    /// file, a panel's —, which nothing else shows: a texture of the
    /// engine's own, one of its spares (`Engine::shots`), holding what the
    /// last shot left there: a shot is shown over all of it.
    ///
    /// ↩️A screen's own till 2026-12-29, made and let go of a frame: memory
    /// the platform shares is a heap of its own each, and on Android a
    /// buffer of the system's. 🔬144 frames of 2340 × 1654, the Surface,
    /// profile: 3.25 s as PNGs and 2.27 as a movie, 3.10 and 2.10 with one
    /// kept (card an-exports-frames-take-the-gpus-memory-anew-each).
    fn of_a_shot(engine: &Engine, width: u32, height: u32, format: wgpu::TextureFormat) -> Option<Self> {
        Self::made_of(engine, width, height, format)?;
        let most = engine.device().limits().max_texture_dimension_2d;
        if width.max(height) > most {
            return fail(format!("a {width} × {height} surface, past the device's {most} texels a side"));
        }
        let spare = engine.shots.of_a_shot(engine, (width, height), format);
        Some(Self {
            texture: spare.texture().clone(),
            shared: None,
            beneath: Default::default(),
            _spare: Some(spare),
        })
    }

    /// Whether a `width` × `height` surface of `format` can be on `engine`:
    /// none, with why, where it cannot.
    fn made_of(engine: &Engine, width: u32, height: u32, format: wgpu::TextureFormat) -> Option<()> {
        // Android's window refused one before it was a surface (2026-11-23):
        // an image of no texel is no image to Vulkan or D3D12.
        if width == 0 || height == 0 {
            return fail(format!("a {width} × {height} surface"));
        }
        if !stores(engine, format) {
            return fail("this adapter cannot store to bgra8unorm from a compute pass");
        }
        Some(())
    }

    /// What Flutter shows of it, where that is not the texture the kernels
    /// write ([`native::SharedHandle::shown`]).
    fn shown(&self) -> Option<&wgpu::Texture> {
        self.shared.as_ref()?.shown()
    }

    /// What Flutter opens it by ([`gpu_engine_surface_handle`]).
    fn raw(&self) -> *mut c_void {
        self.shared.as_ref().map_or(std::ptr::null_mut(), native::SharedHandle::raw)
    }
}

/// Makes a `width` × `height` texture of BGRA or RGBA 8-bit unorm texels,
/// shared with Flutter where the platform shares textures — laid out for
/// the CPU to read too where `for_the_cpu_too` and the platform lets it be
/// said ([`Laid`]). Null on failure; see the last error.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_new(
    engine: *const Engine,
    width: u32,
    height: u32,
    bgra: bool,
    for_the_cpu_too: bool,
) -> *mut Surface {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let laid = if for_the_cpu_too { Laid::ForTheCpuToo } else { Laid::AsTheDriverChooses };
    engine.on_thread(|| {
        Surface::new(engine, width, height, surface_format(bgra), laid)
            .map_or(std::ptr::null_mut(), |surface| engine.hands(surface))
    })
}

/// Makes a `width` × `height` surface of BGRA or RGBA 8-bit unorm texels
/// for a frame to be shown on and copied from, which nothing else shows
/// ([`Surface::of_a_shot`]): what lies on it is not said, and a shot is
/// shown over all of it. Null on failure; see the last error.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_of_a_shot(
    engine: *const Engine,
    width: u32,
    height: u32,
    bgra: bool,
) -> *mut Surface {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        Surface::of_a_shot(engine, width, height, surface_format(bgra))
            .map_or(std::ptr::null_mut(), |surface| engine.hands(surface))
    })
}

/// Lets `surface` go on the engine's thread, in its turn, its caller
/// waiting for none of it: it counts nothing.
///
/// 🔬It waited for its turn till 2026-12-26 (card a-layered-psds-layers-are-
/// cut-one-after-another): the app frees a screen's at the end of the frame
/// it goes in, behind all that frame handed over. A project opened of 24
/// layers of 4000×2500, the Surface, release: the app's thread stood here
/// for 213 to 789 ms, six times of seven (검증/서피스).
///
/// # Safety
/// `surface` came from `gpu_engine_surface_new` or
/// `gpu_engine_surface_of_a_shot`, and Flutter no longer shows it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_free(surface: *mut Surface) {
    // SAFETY: see the function's contract.
    unsafe { let_go_unwaited(surface) };
}

/// The texture a kernel writes to fill `surface`.
///
/// # Safety
/// `surface` is live; the texture lives as long as it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_texture(surface: *const Surface) -> *const wgpu::Texture {
    // SAFETY: see the function's contract.
    &unsafe { &*surface }.texture
}

/// Copies the pixels `rect` of what the kernels wrote to `surface` —
/// [left, top, right, bottom) — onto what Flutter shows of it, where the
/// two are apart (Android's screens on a device whose AHardwareBuffer
/// images take no stores, `platform/android.rs`, `Way::Copied`): on the
/// engine's thread in its turn, its caller waiting for none of it
/// ([`Engine::posted`]) — where it fails, the caller's next done fails by
/// it. Nothing where the two are one texture, every other surface.
///
/// The app asks it once a frame is drawn, of what the frame's draws wrote
/// (`GpuSurface.settle`), before it asks for the GPU's done: the frame is
/// shown once the copy is done too.
///
/// # Safety
/// `engine` and `surface` are live, `surface` made on `engine`; `rect`
/// holds four words. `surface` is let go of on the engine's thread
/// ([`let_go_unwaited`]), behind this in turn.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_settle(
    engine: *const Engine,
    surface: *const Surface,
    rect: *const u32,
) {
    // SAFETY: see the function's contract.
    let (engine, made) = unsafe { (&*engine, &*surface) };
    if made.shown().is_none() {
        return;
    }
    // SAFETY: see the function's contract.
    let [left, top, right, bottom] = unsafe { *rect.cast::<[u32; 4]>() };
    let size = made.texture.size();
    let (right, bottom) = (right.min(size.width), bottom.min(size.height));
    if left >= right || top >= bottom {
        return;
    }
    let handed = Sent((engine.clone(), surface));
    engine.posted(move || {
        let (engine, surface) = handed.taken();
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let made = unsafe { &*surface };
        let shown = made.shown()?;
        let at = wgpu::Origin3d { x: left, y: top, z: 0 };
        let mut encoder =
            engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_texture_to_texture(
            wgpu::TexelCopyTextureInfo {
                origin: at,
                ..made.texture.as_image_copy()
            },
            wgpu::TexelCopyTextureInfo {
                origin: at,
                ..shown.as_image_copy()
            },
            wgpu::Extent3d {
                width: right - left,
                height: bottom - top,
                depth_or_array_layers: 1,
            },
        );
        engine.queue.submit([encoder.finish()]);
        Some(())
    });
}

/// Copies the way a surface reaches Flutter's screen on `engine` — where
/// Android's cannot, what stands in the way ([`native::screen_said`]) —
/// into `buffer` (UTF-8) and returns its full length, for the debug
/// screen.
///
/// # Safety
/// `engine` is live and `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_screen_said(
    engine: *const Engine,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    // Unanswered, it says nothing.
    let said = engine.on_thread(|| Some(native::screen_said(engine.device()))).unwrap_or_default();
    crate::copy_out(&said, buffer, capacity)
}

/// Copies how `surface`'s buffer was laid out, read back off it — on
/// Android its AHardwareBuffer's usage, empty elsewhere
/// (`SharedHandle::laid_said`) — into `buffer` (UTF-8) and returns its full
/// length, for the debug screen's check.
///
/// # Safety
/// `surface` came from `gpu_engine_surface_new` and is live, and `buffer`
/// holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_laid_said(
    surface: *const Surface,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let surface = unsafe { &*surface };
    let said = surface.shared.as_ref().map(native::SharedHandle::laid_said).unwrap_or_default();
    crate::copy_out(&said, buffer, capacity)
}

/// What Flutter opens the surface by — on Windows, an NT handle; on iOS
/// and macOS, a CVPixelBuffer the caller does not own (retain it before
/// handing it to Flutter); on Linux, the `DmaBuf` that describes the
/// plane; on Android, the AHardwareBuffer the caller does not own
/// (`GpuEnginePlugin.register` hands Flutter a reference of its own);
/// null where the platform shares no texture, and for a shot's.
///
/// # Safety
/// `surface` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_surface_handle(surface: *const Surface) -> *mut c_void {
    // SAFETY: see the function's contract.
    unsafe { &*surface }.raw()
}
