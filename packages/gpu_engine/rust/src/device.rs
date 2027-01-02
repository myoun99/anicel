//! The wgpu device every kernel runs on, opened on the adapter Flutter
//! draws with so a shared texture lives on the GPU that reads it.

pub(crate) mod behind;

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::mem::ManuallyDrop;
use std::panic::{catch_unwind, resume_unwind, AssertUnwindSafe, Location};
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, AtomicUsize, Ordering};
use std::sync::{mpsc, Arc, Condvar, Mutex, OnceLock, PoisonError, Weak};
use std::thread::ThreadId;
use std::time::{Duration, Instant};

use crate::clock::Clock;
use crate::kernels::shared::{Counted, built_here, put_built_here};
use crate::submits::Submits;
use crate::told::Listener;
use crate::took::Took;
use crate::uploads::{AsksOfIt, Recording, Uploads};
use crate::{copy_out, fail, last_error, platform, put_last_error, take_last_error};

/// How long a wait for the GPU is waited out before it is answered that the
/// GPU did not finish ([`Poll::within`]): a failure with a name rather than
/// a screen that stands still (관제 2026-11-08, after a pin stood 13 minutes
/// in this wait: 「멈춘 화면보다 이름 있는 실패」).
// ⏳My number, not measured: far past a screen frame's milliseconds, and
// long enough that a heavy export frame does not fail falsely. To be settled
// from the Surface's slowest waits, as the reading watch's three seconds were.
pub(crate) const WAIT_LIMIT: Duration = Duration::from_secs(30);

/// How long the engines opened from now on wait for the driver to list its
/// adapters and to open a device, in seconds: [`WAIT_LIMIT`], but where a
/// test run says another ([`gpu_engine_debug_opens_within`]).
static OPENS_WITHIN: AtomicU64 = AtomicU64::new(WAIT_LIMIT.as_secs());

/// [`OPENS_WITHIN`], as each ask of a driver at the open waits.
pub(crate) fn open_limit() -> Duration {
    Duration::from_secs(OPENS_WITHIN.load(Ordering::Relaxed))
}

/// Test seam: has each engine opened from now on wait `seconds` for each
/// answer of its driver's; 0, the app's own [`WAIT_LIMIT`].
///
/// A test run stands at Idle beside others, and the driver's answer is work
/// of the process that asks: with the machine full it has come past the
/// app's thirty seconds, and the same test asked again was green (card
/// an-engine-test-waits-30-s-for-the-adapters-under-load). ⛔The app's own
/// limit stays: a user before a screen is told by name.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_debug_opens_within(seconds: u32) {
    let seconds = if seconds == 0 { WAIT_LIMIT.as_secs() } else { u64::from(seconds) };
    OPENS_WITHIN.store(seconds, Ordering::Relaxed);
}

/// [`open_limit`], in seconds, for the test of who says it.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_debug_open_limit() -> u32 {
    open_limit().as_secs() as u32
}

/// [`WAIT_LIMIT`] of the work of a GPU the CPU stands in for
/// ([`limit_on`]): Linux with no driver of its card's draws so, and our own
/// Linux tests.
///
/// 🔬SUCH A GPU MAKES A SHADER AS IT FIRST RUNS (card the-composite-takes-
/// longer-than-thirty-seconds-on-linuxs-software-gpu, 2026-12-27, lavapipe
/// on the main PC): the pass that takes any plan drew for 20 s its first
/// time, all of it LLVM's and none the drawing's, and past 30 s beside
/// others on a machine of fewer cores — a device that worked, told to be
/// gone. ⏳Ten times over is my number, not measured (브러시/렌더링).
const CPU_WAIT_LIMIT: Duration = WAIT_LIMIT.saturating_mul(10);

/// How long the GPU of an adapter of `kind` is waited for.
fn limit_on(kind: wgpu::DeviceType) -> Duration {
    match kind {
        wgpu::DeviceType::Cpu => CPU_WAIT_LIMIT,
        _ => WAIT_LIMIT,
    }
}

/// The bytes of what stands in for a page given back ([`Engine::no_page`]):
/// a word, the least a buffer is.
pub(crate) const NO_PAGE_BYTES: u64 = 4;

/// One wgpu device and its queue.
#[derive(Clone)]
pub struct Engine {
    /// What the adapter was found by: a screen of the engine's own is made
    /// on it (`platform::Under`).
    pub(crate) instance: wgpu::Instance,
    pub(crate) adapter: wgpu::Adapter,
    /// How long its GPU is waited for before it is taken for gone
    /// ([`limit_on`]).
    gpu_limit: Duration,
    /// ⛔Private to this type, as the `wgpu::Queue` is to [`Queue`]: a
    /// kernel takes it by [`Engine::device`], which counts the hands that
    /// are no thread's of the engine.
    device: wgpu::Device,
    pub(crate) queue: Queue,
    /// Where a verb's body runs ([`Engine::on_thread`]).
    thread: EngineThread,
    /// Where the engine stays in the driver till the GPU has finished what
    /// was submitted ([`Engine::poll`]) — a thread of its own, so that no
    /// body stands behind the GPU ([`EngineThread`]).
    ///
    /// ⚠️Letting the engine go waits for none of it (`gpu_engine_close`;
    /// 🗣️관제 2026-11-14 08:14 asked which, of a poll that gave up and is
    /// in the driver still). No thread of an engine's is joined: each ends
    /// once it is through with its job and nothing is left to hand it one,
    /// and a poll under way keeps the device by a hold of its own, which
    /// goes where that poll ends — on this thread, not the bodies'. What a
    /// let-go does wait for is the GPU, by wgpu's own doing: the queue,
    /// let go of with the engine's hold the last on it, waits till the GPU
    /// is idle (wgpu-core 30.0.1, `Queue::drop`: `wait_for_idle`, which
    /// D3D12 gives no limit) — on the bodies' thread, as it did while a
    /// poll was a job there. ⚠️Not measured: a GPU that never finishes.
    polls: EngineThread,
    /// Where a wait no caller stays for is waited out, outside the driver,
    /// and its caller told ([`Engine::done_then`]).
    tells: EngineThread,
    /// Where a kernel's compile enters the driver: threads of its own, so
    /// that seconds of one made ahead of its first use hold up no frame's
    /// submit behind them on `thread` (🔬the blur brush's ten pipelines,
    /// 10.2 s on the main PC's RTX 4080 with eighteen test files running,
    /// 2026-11-10; 1.2 to 2.5 s each by strips) — as many as the device
    /// has cores ([`CompilerTurn`]).
    compiling: EngineThread,
    /// Where a pool's page is made and let go ([`Engine::pages_posted`],
    /// [`Engine::on_pages_thread`]): a thread of its own, so that no body
    /// stands behind a page being made on `thread` — as `compiling` is for
    /// a compile.
    ///
    /// 🔬WHY (card a-picture-lay-holds-the-raster-thread, the Surface,
    /// FNK_02 cut 59 with the onion on, 2026-11-16 02:4x): a page took the
    /// engine's thread 48 to 55 ms, 156 to 195 ms as memory filled, and the
    /// UI's waits handed over behind it — a screen let go, a composite's
    /// done — stood as long (64.5 ms, 93.2 ms).
    ///
    /// ⚖️LET GO AS THE ENGINE IS, NOT JOINED (브러시/렌더링 2026-11-16 08:32
    /// ⑤ asked a page's last free here before the device): a page holds the
    /// device it was made on by wgpu's own hold, so it is freed before the
    /// device wherever its last hold goes. A making holds the engine by a
    /// clone of its own: the engine let go meanwhile, the device goes here
    /// once that making ends — as a poll's goes on `polls`.
    pages: EngineThread,
    /// What stands in the place of a page a pool gave back
    /// ([`Engine::no_page`]).
    no_page: wgpu::Buffer,
    /// Flutter's frames, as its GPU is through with each
    /// ([`platform::flutters_frames`]).
    #[cfg(windows)]
    pub(crate) flutters_frames: Arc<platform::flutters_frames::FramesFence>,
    /// Every kernel the engine has compiled ([`Kernels`]).
    pub(crate) kernels: Kernels,
    /// What its compiler made, counted ([`Compiles`]).
    pub(crate) compiles: Arc<Compiles>,
    /// When what is compiled apart may take the compiler ([`Apart`]).
    pub(crate) apart: Apart,
    /// How fast the device spends a plugin's share, once a plugin first
    /// ran (kernels/plugin's `Pace`) — every clone's, as the rest is.
    /// ↩️A clone's own till 2026-11-25: a run told unwaited is handed a
    /// clone (`told_body`), so each measured it again — 🔬44 waits for
    /// the GPU a run, every run (the app's plug-in tests, main PC).
    pub(crate) plugin_pace: Arc<OnceLock<crate::kernels::plugin::Pace>>,
    /// Whether the device works a float out as every other does, once a
    /// plugin that holds one was first opened (kernels/plugin/floats.rs).
    pub(crate) plugin_floats: Arc<OnceLock<bool>>,
    /// Whether it was opened to bake (`platform::bakes`): what the app
    /// compiles ahead is made on it, and nothing is timed
    /// (`Composite::paced`).
    pub(crate) bakes: bool,
    /// The pool every picture the engine keeps has its tiles in
    /// (kernels/pool's `Pictures`).
    pub(crate) pictures: crate::kernels::pool::Pictures,
    /// The composite's work buffer, kept from one run to the next
    /// (kernels/composite's `Work`).
    pub(crate) work: crate::kernels::composite::Work,
    /// The words a walk's passes and a show's draws read, kept so too
    /// (`Work::of_words`).
    pub(crate) plans: crate::kernels::composite::Work,
    /// The buffers a walk made for itself, kept for the next
    /// (kernels/composite's `Spares`).
    pub(crate) spares: crate::kernels::composite::Spares,
    /// The buffers a show was drawn through, kept for the next show
    /// (kernels/composite's `Spares`, `Drawn::draw_on`).
    pub(crate) drawn_spares: crate::kernels::composite::Spares<wgpu::Texture>,
    /// The textures shots were shown on, kept for the next
    /// (`platform::Surface::of_a_shot`).
    pub(crate) shots: crate::kernels::composite::Spares<wgpu::Texture>,
    /// The buffers an export made its frames in, and what it made of them,
    /// kept for the next frame (kernels/composite's `Spares`).
    pub(crate) exported: crate::kernels::composite::Spares,
    /// The buffers those were read back through, kept for the next
    /// (`Spares::to_read`).
    pub(crate) read_back: crate::kernels::composite::Spares,
    /// What the device refused that no wait has told yet, and whether it
    /// is gone ([`Refusals`]).
    refusals: Refusals,
    /// Why each wait no caller stayed for failed, till the caller asks
    /// ([`gpu_engine_done_failure`]).
    ended: Ended,
    /// How each wait no caller stayed for went where it finished, till the
    /// caller takes it ([`gpu_engine_done_waited`]).
    waits_went: WaitsWent,
    /// What the bodies handed over unwaited refused, till a done tells it
    /// ([`Engine::posted`]).
    posted_refused: PostedRefused,
    /// What the device's allocator said of its blocks when it was last
    /// read ([`gpu_engine_blocks`]).
    blocks: Blocks,
}

/// The blocks the device's allocator takes the GPU's memory in: from 8 MiB
/// of the device's own (4 of the host's), each next block of a kind twice
/// the last, up to the 256 MiB the default hint takes (wgpu-hal
/// `AllocationSizes::from_memory_hints`; gpu-allocator 0.28
/// `get_memblock_size`).
///
/// 🔬an-empty-project-already-holds-1-8-gb (관제 2026-12-12 13:40 ②): under
/// the default hint (`Performance`) a block is 128 MiB of the device's and
/// 64 of the host's from the first, and the allocator never gives back the
/// last block of a kind (gpu-allocator 0.28 d3d12 `free`) — a buffer of a
/// few KiB kept one for good. The engine alone, the kernels an empty
/// project compiles ahead made (flutter test, RTX 4080, 12-12): 3 blocks,
/// 256 MiB held for 1.8 MiB handed out, VRAM 172 MB and the host's 155;
/// with these, 16 MiB of blocks, VRAM 52 and the host's 35. The Surface's
/// same 3 blocks, 256 MiB for 9 used (검증/서피스 13:4x). Heavy work grows
/// them back to 256 MiB a block in five blocks of a kind. ⚠️A block made
/// is a wait on the allocator's one lock (`platform::buffer_apart`): more
/// of them while a heavy file opens — measured as the floor is, on the
/// Surface and the Galaxy Tab.
const BLOCKS: wgpu::MemoryHints = wgpu::MemoryHints::Manual {
    suballocated_device_memory_block_size: (8 << 20)..(256 << 20),
};

/// The views (CBV · SRV · UAV) the shaders' heap holds — the one heap
/// D3D12's device makes whole at its open, [`wgpu::Limits`]'s
/// `max_non_sampler_bindings` of them; no other backend makes one of it.
/// A bind group takes a view a binding of it from there till the GPU is
/// done with it, and every one of the engine's lives one encode
/// (`kernels/shared/dispatch.rs` `encode_on` · the grid's `lay.rs`).
///
/// 🔬an-empty-project-already-holds-1-8-gb (관제 2026-12-12 13:40 ①, the
/// rest the census names no row of): wgpu's default is 1,000,000, a view
/// 32 bytes on the RTX 4080 — the engine alone, the kernels an empty
/// project compiles ahead made (flutter test, 12-12), VRAM 52.0 MB at it
/// and 23.5 at 65,536, twice each. Most held at once through
/// `test/native` and `test/ui/playback` (1,978 tests, 12-12): 100. A
/// heap run out refuses the next bind group (wgpu-hal `allocate_slice`):
/// the debug window's `GPU views` row says the most against this, the
/// one reading of it on a heavy file's work (S5_BA 컷352).
const VIEWS: u32 = 1 << 16;

/// What the device's allocator said of its blocks when it was last read
/// ([`gpu_engine_blocks`]) — every clone's, under a lock of its own that
/// nothing waits under.
#[derive(Clone, Default)]
struct Blocks(Arc<Mutex<BlocksReport>>);

impl Blocks {
    fn said(&self) -> std::sync::MutexGuard<'_, BlocksReport> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// What the bodies handed to the engine's thread unwaited refused
/// ([`Engine::posted`]) that no done has told yet: the first of each
/// calling thread's since one was told, by that thread — so a worker's
/// fails no done of the UI's.
#[derive(Clone, Default)]
struct PostedRefused(Arc<Mutex<HashMap<ThreadId, String>>>);

impl PostedRefused {
    fn kept(&self) -> std::sync::MutexGuard<'_, HashMap<ThreadId, String>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// `error`, a body of `by`'s, kept where it is the first since one of
    /// `by`'s was told.
    fn note(&self, by: ThreadId, error: String) {
        self.kept().entry(by).or_insert(error);
    }

    /// What a body of `by`'s refused, taken: no done tells it after.
    fn taken(&self, by: ThreadId) -> Option<String> {
        self.kept().remove(&by)
    }
}

/// What the engine's device refused that no wait has told yet, and whether
/// the device is gone.
///
/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
/// 유지한다」 — a device the driver took away (a reset, an update, a wake
/// from sleep) is not the app's end. 🔬wgpu 30.0.1, DX12, RTX 4080,
/// 2026-11-11, a device destroyed in a test of this crate: the word that it
/// was lost came at the next poll; a wait answered that the GPU was done;
/// a buffer made, a write, a submit and a compile each returned as if they
/// had worked; and two things panicked — wgpu's `create_buffer_init`
/// ([`Engine::filled`] is why nothing calls it) and wgpu's own handler of
/// an error no scope catches, at the first copy that named a buffer of the
/// lost device. A panic on the caller's thread crosses `extern "C"`, and
/// that ends the process (↩️as every such error did till 2026-11-11, with
/// the last save all that was left).
///
/// So an error no scope catches is NOTED here, and the next wait fails by
/// it ([`Engine::wait_within`]) — the law a submit on a thread that is gone
/// already keeps ([`Queue::submit`]). A device that is gone fails every
/// wait from then on. ⚠️What ends without a wait is told nothing: the
/// tests' engine panics as wgpu did (`testing::first_engine`), and the
/// app's tests ask at each test's end ([`gpu_engine_noted`]).
#[derive(Clone, Default)]
pub(crate) struct Refusals(Arc<Mutex<Refused>>);

/// wgpu's word of a device it loses for want of memory
/// (`hal::DeviceError::OutOfMemory`, as wgpu-core's `Device::lose` hands it
/// to the lost callback) — on every backend: a tablet's too.
const OUT_OF_MEMORY: &str = "Out of memory";

#[derive(Default)]
struct Refused {
    /// Why the device is gone, once it is.
    gone: Option<String>,
    /// The first error no scope caught since a wait last told one.
    noted: Option<String>,
    /// What asks the device's driver whether it took the device
    /// ([`Refusals::asks`]) — none where the platform's driver says no
    /// such thing, and of a test's that stands for no device.
    driver: Option<platform::DriverAsked>,
    /// How many waits passed their limit with the device standing
    /// ([`Refusals::past`]).
    late: u32,
}

impl Refused {
    /// Gone by its driver's word, where the driver has one and nothing
    /// said it before ([`Refusals::asks`]). Why it took it is
    /// [`Refusals::went_by`]'s to say.
    fn ask_the_driver(&mut self) {
        if self.gone.is_some() {
            return;
        }
        if self.driver.as_ref().is_some_and(|took| took().is_some()) {
            self.gone = Some("its driver took it".to_string());
        }
    }
}

impl Refusals {
    fn kept(&self) -> std::sync::MutexGuard<'_, Refused> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The device is gone, by `why` — the first word of it stays.
    fn lose(&self, why: String) {
        self.kept().gone.get_or_insert(why);
    }

    /// An error no scope caught: kept where it is the first since one was
    /// told.
    fn note(&self, error: String) {
        self.kept().noted.get_or_insert(error);
    }

    /// 🚨THE DEVICE ANSWERS FOR ITSELF WHETHER ITS DRIVER TOOK IT — to
    /// whoever asks whether it is gone ([`Self::gone`]) and as every wait
    /// ends ([`Self::told`]). `driver` asks it, waiting on nothing.
    ///
    /// WHY (board a-real-gpu-reset-went-unheard-on-the-main-pc,
    /// 2026-11-22): wgpu says a device is lost only where a call of
    /// D3D12's fails by it (wgpu-hal 30.0.1, auxil/dxgi/result.rs), and a
    /// wait is no such call — a removed device's fence reads as through
    /// (dx12/device.rs, `wait`). So the job under way as a driver took the
    /// device came back done, the loss was learnt at the next submit, and
    /// of a canvas that stood still, never. Found reading how a loss
    /// reaches the app, after a fault of the main PC's GPU went unheard
    /// (nvlddmkm 153, 11-22 16:47: the window on its last picture, and no
    /// loss written) — whether this engine's device went then, nothing
    /// said, which is the hole.
    fn asks(&self, driver: platform::DriverAsked) {
        self.kept().driver = Some(driver);
    }

    /// Whether the device is gone — by what was said of it, or by its
    /// driver's word now ([`Self::asks`]).
    fn gone(&self) -> bool {
        let mut kept = self.kept();
        kept.ask_the_driver();
        kept.gone.is_some()
    }

    /// A wait passed `limit`: fails by it — or, where its driver took the
    /// device, as every wait on a gone device does: that one is gone, not
    /// late, and the poll stays in the driver for what will not come.
    ///
    /// 🚨COUNTED WHERE THE DEVICE STANDS ([`Self::late`]): the app writes
    /// what the engine had sent the GPU at the first refusal it hears once
    /// one is (board a-real-gpu-reset-went-unheard-on-the-main-pc,
    /// 2026-11-22 — a wait past its limit left no word of what the GPU
    /// was at). ⛔Not read from this failure's words: a body handed over
    /// unwaited tells its caller only whether it worked
    /// (lib/gpu_engine.dart, `_toldRefused` — a landing's finish, a lift),
    /// and these words stay on the thread that waited.
    fn past(&self, limit: Duration) -> Option<()> {
        if self.gone() {
            return self.told();
        }
        self.kept().late += 1;
        fail(format!("the GPU did not finish within {limit:?}"))
    }

    /// How many waits passed their limit with the device standing
    /// ([`Self::past`]).
    fn late(&self) -> u32 {
        self.kept().late
    }

    /// Whether the device is gone for want of memory: wgpu gave it up at
    /// an allocation its backend refused, and said so ([`OUT_OF_MEMORY`]).
    fn gone_for_memory(&self) -> bool {
        self.kept().gone.as_deref().is_some_and(|why| why.ends_with(OUT_OF_MEMORY))
    }

    /// Why the device went, as far as anything says (`platform::WENT_*`):
    /// wgpu, of one it gave up for want of memory; else its driver, of one
    /// it took ([`Self::asks`]).
    ///
    /// 🚨ASKED OF NO THREAD OF THE ENGINE'S: the app asks as it writes
    /// down a refusal, when the engine is at its latest. ↩️Till 2026-12-30
    /// it was a body on the engine's thread, for wgpu's device: 🔬an
    /// Android with no GPU of its own (the emulator, its Vulkan on a CPU
    /// all in use), a job refused past the 30 s with a compile 30 s under
    /// way, and this, asked to write that down, waited 30 s more behind a
    /// body, was taken back, and the engine was taken for gone by it
    /// ([`EngineThread::run_lent_within`]) — it went on, and the compile
    /// came (card the-android-app-died-as-it-made-its-fill-kernels).
    fn went_by(&self) -> u32 {
        if self.gone_for_memory() {
            return platform::WENT_BY_MEMORY;
        }
        self.kept().driver.as_ref().and_then(|took| took()).unwrap_or(platform::WENT_UNSAID)
    }

    /// The error noted and not yet told, if any.
    #[cfg(test)]
    fn noted(&self) -> Option<String> {
        self.kept().noted.clone()
    }

    /// The error noted, taken by what asks in a wait's place: no wait fails
    /// by it after.
    fn taken(&self) -> Option<String> {
        self.kept().noted.take()
    }

    /// Fails by what the device refused: that it is gone, or else the error
    /// noted — told here, and noted no more.
    ///
    /// ⚠️THE PACKAGE READS `the graphics device is gone` (lib/gpu_engine.dart,
    /// `GpuRefused.ofAGoneDevice` — board
    /// a-late-refusal-of-a-let-go-engine-shows-the-restart-window): the app
    /// tells a refusal of an engine it has let go from one of the engine
    /// it stands on by them, and a refusal reaches it as its words alone.
    fn told(&self) -> Option<()> {
        let mut kept = self.kept();
        kept.ask_the_driver();
        if let Some(why) = &kept.gone {
            return fail(format!("the graphics device is gone: {why}"));
        }
        match kept.noted.take() {
            Some(error) => fail(format!("the device refused: {error}")),
            None => Some(()),
        }
    }
}

/// What one of the engine's kernels is compiled of: its sources joined, its
/// entry point, the `override` constants set — each value's bits — and
/// whether its workgroup memory is zeroed.
#[derive(Clone, PartialEq, Eq, Hash)]
pub(crate) struct KernelSource {
    pub(crate) source: String,
    pub(crate) entry: String,
    pub(crate) constants: Vec<(String, u64)>,
    pub(crate) zeroed: bool,
}

/// The engine's own kernels, each compiled once whoever asks, and as many
/// as ask at once: a kernel is what it is compiled of ([`KernelSource`]),
/// and a pipeline is any caller's to run — each binds a group of its own.
///
/// 🗣️관제 2026-11-11 04:09 (gpu-canonical-store ④): 「첫 획 · 첫
/// 들어올리기에서도 UI 스레드가 직접 하는 커널 컴파일 0」. 🔬Surface Pro 11,
/// 2026-11-11: a first stroke 1.6–2.0 s after the canvas came found the
/// list the app compiles ahead not through, and the UI thread compiled the
/// stroke's three again, in turn with the list's — 1.8–2.0 s of a stopped
/// UI; `write_changed` was compiled for a stroke and again for a stamp's
/// landing. ↩️Each owner compiled its own till then, so what was compiling
/// off the isolate was no one else's to wait for.
///
/// Kept as long as the engine: there are as many as the crate has kernels
/// and the composite has passes, which it kept already.
#[derive(Clone, Default)]
pub(crate) struct Kernels(Arc<Mutex<HashMap<KernelSource, Arc<OnceLock<wgpu::ComputePipeline>>>>>);

impl Kernels {
    /// Where the kernel of `source` is, or will be: made by the first to
    /// fill it, and waited for there by whoever comes while it is made.
    pub(crate) fn slot(&self, source: &KernelSource) -> Arc<OnceLock<wgpu::ComputePipeline>> {
        let mut kept = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(slot) = kept.get(source) {
            return Arc::clone(slot);
        }
        Arc::clone(kept.entry(source.clone()).or_default())
    }

    /// Test seam: none kept, as a launch finds the engine — what holds a
    /// kernel keeps it, and the next asked for is compiled.
    pub(crate) fn forget(&self) {
        self.0.lock().unwrap_or_else(PoisonError::into_inner).clear();
    }
}

/// When what the engine compiles apart may take the compiler: a
/// composite's own passes, which no one waits for — a plan runs on the pass
/// that takes any till its own is there (`Composite::pass`). Not while a
/// hold is on ([`gpu_engine_apart_hold`]): the app holds while it compiles
/// ahead what a hand on the canvas waits for.
///
/// 🗣️관제 2026-11-11 06:00 (gpu-canonical-store ④): 「선은 첫 획 · 첫
/// 들어올리기의 멈춤 자체다 … 컴파일 차례 안의 순서를 요청자 불문으로
/// 매겨라 — 손이 쓰는 커널 → composite 전용 패스」. 🔬Surface Pro 11,
/// 2026-11-11 05:59: each of a stroke's kernels compiled in 9–200 ms and
/// waited 0.6–1.3 s for its turn, an own pass of 1.0–1.15 s between each
/// two — a stroke ready 2.2–2.6 s after the canvas came and a lift 3.5 s,
/// where the four sets a hand needs compile in 0.96–1.22 s together.
///
/// ⛔Not an order in the compiling thread's queue: who compiles ahead asks
/// for one kernel at a time, and a pass asked for meanwhile would take the
/// turn between two of them — a second that cannot be cut short.
///
/// ⛔Waited for here by the engine's own threads alone — no verb of the C
/// ABI waits for a hold. The app lets go on its isolate, and a worker
/// isolate waiting here outlived it: the app closed while it compiled ahead
/// stayed till it was killed (the-windows-app-stays-after-its-window-closes,
/// 2026-11-16 — `GpuEngine.compilesApartLetGo` has the measure).
///
/// 🚨WHAT IS COMPILED APART FOR NO PLAN NOW TAKES IT WHILE THE HAND RESTS
/// ALONE ([`Apart::rests`] till [`Apart::works`]) — a composite's passes
/// asked behind (`Composite::pass`), woken at the next rest where a hand
/// came first ([`GoesOnAtRest`]). 🔬Card the-first-stroke-after-launch-
/// holds-one-screen-61-ms-on-the-surface (브러시/렌더링 · 검증/서피스
/// 12-15): a compile under way as a stroke began held its first frame
/// 57–70 ms on the Surface Pro 11 — the engine's thread 11–29 ms in a move
/// and 11–20 in a show that take 2–4 ms with none running. A compile is not
/// cut short: one begun at rest is through before the next is taken.
#[derive(Clone, Default)]
pub(crate) struct Apart(Arc<(Mutex<ApartHolds>, Condvar)>);

/// How many hold what is compiled apart, whether the hand rests and what
/// goes on then, and — for the tests — how many wait for the holds.
#[derive(Default)]
struct ApartHolds {
    holds: usize,
    /// Whether the hand rests: from a rest ([`Apart::rests`]) till a hand
    /// is at work again ([`Apart::works`]).
    resting: bool,
    /// What goes on while the hand rests, woken at each rest, each till it
    /// is dropped ([`GoesOnAtRest`]).
    waking: Vec<Weak<dyn GoesOnAtRest>>,
    #[cfg(test)]
    waiting: usize,
}

impl Apart {
    fn holds(&self) -> std::sync::MutexGuard<'_, ApartHolds> {
        self.0.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// One more hold: what is compiled apart waits till each is let go.
    pub(crate) fn hold(&self) {
        self.holds().holds += 1;
    }

    /// One hold let go; with the last, what waited goes on.
    pub(crate) fn let_go(&self) {
        let mut held = self.holds();
        held.holds = held.holds.saturating_sub(1);
        self.0.1.notify_all();
    }

    /// Returns once no hold is on.
    pub(crate) fn wait(&self) {
        let mut held = self.holds();
        #[cfg(test)]
        {
            held.waiting += 1;
        }
        while held.holds > 0 {
            held = self.0.1.wait(held).unwrap_or_else(PoisonError::into_inner);
        }
        #[cfg(test)]
        {
            held.waiting -= 1;
        }
    }

    /// How many holds are on.
    pub(crate) fn held(&self) -> usize {
        self.holds().holds
    }

    /// A hand is at work — a compose, a move: what goes on at rest waits
    /// for the next ([`Apart::rests`]).
    pub(crate) fn works(&self) {
        self.holds().resting = false;
    }

    /// The hand rests: what goes on at rest is woken ([`GoesOnAtRest`]),
    /// here, past the lock.
    pub(crate) fn rests(&self, engine: &Engine) {
        let waking: Vec<Arc<dyn GoesOnAtRest>> = {
            let mut held = self.holds();
            held.resting = true;
            held.waking.iter().filter_map(Weak::upgrade).collect()
        };
        for each in waking {
            each.rests(engine);
        }
    }

    /// Whether the hand rests ([`Apart::rests`] till [`Apart::works`]).
    pub(crate) fn resting(&self) -> bool {
        self.holds().resting
    }

    /// `goes_on` woken at each rest from here on, till it is dropped.
    pub(crate) fn wakes_at_rest(&self, goes_on: Weak<dyn GoesOnAtRest>) {
        let mut held = self.holds();
        held.waking.retain(|each| each.strong_count() > 0);
        held.waking.push(goes_on);
    }

    /// How many wait for the holds to be let go.
    #[cfg(test)]
    pub(crate) fn waiting(&self) -> usize {
        self.holds().waiting
    }
}

/// What goes on while the hand rests ([`Apart::rests`]): woken at each
/// rest, and asking [`Apart::resting`] before each step of it, it stops
/// once a hand is at work — for the next rest to wake it again.
pub(crate) trait GoesOnAtRest: Send + Sync {
    /// The hand rests: goes on with what it has, its caller waiting for
    /// none of it.
    fn rests(self: Arc<Self>, engine: &Engine);
}

/// A turn at the device's shader compiler: what [`Engine::compiling`] runs
/// is handed one, and a compile asks for it (`kernels::shared`, `compiled`)
/// — so a compile runs on one of the engine's threads for compiling,
/// whatever thread asks, as many at once as the device has cores
/// ([`compiling_threads`]).
///
/// ↩️⛔One at a time till 2026-11-13: what DXC makes is not thread-safe —
/// 「objects created by DxcCreateInstance aren't thread-safe」 (DXC wiki,
/// "Using dxc.exe and dxcompiler.dll") — and wgpu-hal 30 compiled on the
/// device's one `IDxcCompiler3` from whatever thread asked, with no lock
/// (dx12/shader_compilation.rs, `CompilerDynamicDxc`). ↩️A plugin's compile
/// ran on its own thread beside the engine's till 2026-11-11, the one
/// compiler under both whenever a plugin was compiled while a kernel of
/// the engine's was; no fault has been traced to it. 🗣️유저 2026-11-13
/// (the-wait-window-stands-seven-seconds-on-the-surface-Q1, 「고친 사본을
/// 묶는다 — 디스크 캐시 + 나란히 컴파일」): wgpu-hal is ours to patch
/// (Cargo.toml, `[patch.crates-io]`), and each compile under way takes a
/// DXC compiler no other holds (vendor/wgpu-hal, `DxcCompilers`).
///
/// It counts what is compiled in it ([`Compiles`], [`Self::counted`]).
pub(crate) struct CompilerTurn(Arc<Compiles>);

impl CompilerTurn {
    /// What `compile` makes — `device` asked for a pipeline — counted as
    /// one compile, with how long it took and what the folder that keeps
    /// them has answered since ([`Compiles`]).
    pub(crate) fn counted<T>(&self, device: &wgpu::Device, compile: impl FnOnce() -> T) -> T {
        let compiles = &self.0;
        compiles.under_way.fetch_add(1, Ordering::Relaxed);
        let began = Instant::now();
        let made = compile();
        let took = began.elapsed().as_micros() as u64;
        compiles.found_on(device);
        compiles.under_way.fetch_sub(1, Ordering::Relaxed);
        compiles.made.fetch_add(1, Ordering::Relaxed);
        compiles.micros.fetch_add(took, Ordering::Relaxed);
        compiles.longest.fetch_max(took, Ordering::Relaxed);
        made
    }
}

/// What the engine's compiler made since the engine opened, and what ran
/// meanwhile without it — the frame statistics' COMPILE line
/// ([`gpu_engine_compiles`]).
///
/// 🗣️유저 2026-11-24 (card the-galaxy-tab-canvas-went-slow-on-build-1095):
/// 「앱 키고 초기에 스트로크 초기렉 아직있고, 시간지나면 점점 괜찮아져」 — what a
/// launch warms is its compiles (every kernel, the composite's own passes,
/// what a launch compiles after the wait window), and the readout said
/// none of them: 🗣️관제 the same day 「몇번을 임시빌드로 테스트하게
/// 만드는거냐고 … 모든가능성 철저하게 검사해서 디버그화면 만들면되지」.
pub(crate) struct Compiles {
    /// Pipelines the device made ([`CompilerTurn::counted`]).
    made: AtomicU64,
    /// What they took in all, and the longest of them, in microseconds.
    micros: AtomicU64,
    longest: AtomicU64,
    /// Compiles under way now.
    under_way: AtomicU64,
    /// Passes of the composite run on the pass that takes any plan while
    /// their own was still to be compiled (`Composite::pass`).
    stood_in: AtomicU64,
    /// The pipelines the folder that keeps them answered
    /// (`platform::pipelines_found`) as the engine opened and as each
    /// compile left it — the only times it changes —, `u64::MAX` where the
    /// OS keeps them and says nothing. ⛔Read where the device is in hand,
    /// never as the statistics ask: they ask on the thread frames are
    /// built on, which takes no GPU device in hand (`Engine::device`,
    /// test/flutter_test_config.dart).
    found: AtomicU64,
}

impl Compiles {
    /// Counting from `device` as it opened, for as long as somebody holds
    /// it — and where a thread of the app stands meanwhile, what is told of
    /// it says this too (`stands`): a driver held for seconds by a compile
    /// is one of the two things the halt of 12-24 is put down to.
    fn told_of(device: &wgpu::Device) -> Arc<Self> {
        let compiles = Arc::new(Self::of(device));
        let held = Arc::downgrade(&compiles);
        stands::also(move || Some(held.upgrade()?.said()));
        compiles
    }

    /// What was made and is being made now, in a few words.
    fn said(&self) -> String {
        let now = |of: &AtomicU64| of.load(Ordering::Relaxed);
        format!(
            "shaders-under-way {} made {} took-ms {} longest-ms {}",
            now(&self.under_way),
            now(&self.made),
            now(&self.micros) / 1000,
            now(&self.longest) / 1000
        )
    }

    /// Counting from `device` as it opened.
    fn of(device: &wgpu::Device) -> Self {
        let compiles = Self {
            made: AtomicU64::new(0),
            micros: AtomicU64::new(0),
            longest: AtomicU64::new(0),
            under_way: AtomicU64::new(0),
            stood_in: AtomicU64::new(0),
            found: AtomicU64::new(0),
        };
        compiles.found_on(device);
        compiles
    }

    /// One pass run on the pass that takes any plan meanwhile.
    pub(crate) fn stood_in(&self) {
        self.stood_in.fetch_add(1, Ordering::Relaxed);
    }

    /// What the folder `device` keeps its pipelines in has answered, now.
    fn found_on(&self, device: &wgpu::Device) {
        let found = platform::pipelines_found(device).unwrap_or(u64::MAX);
        self.found.store(found, Ordering::Relaxed);
    }
}

/// Works under way at once, each on a thread made for it, while who began
/// them waits ([`Engine::at_once`]).
pub(crate) struct AtOnce<'scope, 'env>(&'scope std::thread::Scope<'scope, 'env>);

impl<'scope> AtOnce<'scope, '_> {
    /// `work`, begun.
    pub(crate) fn begins<T: Send + 'scope>(
        &self,
        work: impl FnOnce() -> T + Send + 'scope,
    ) -> Beginning<'scope, T> {
        Beginning(self.0.spawn(|| (work(), built_here())))
    }
}

/// A work begun ([`AtOnce::begins`]).
pub(crate) struct Beginning<'scope, T>(std::thread::ScopedJoinHandle<'scope, (T, u64)>);

impl<T> Beginning<'_, T> {
    /// What it answers, once it is through — the kernels it waited for
    /// counted as its caller's, who waited for them by it
    /// (`gpu_engine_kernels_built_here`), and its panic its caller's.
    pub(crate) fn made(self) -> T {
        let (made, built) = self.0.join().unwrap_or_else(|panic| resume_unwind(panic));
        put_built_here(built_here() + built);
        made
    }
}

/// How many cores the device has, a tablet's few among them.
fn cores() -> usize {
    std::thread::available_parallelism().map_or(1, std::num::NonZeroUsize::get)
}

/// How many threads the engine compiles on ([`CompilerTurn`]): one to each
/// of them.
fn compiling_threads() -> usize {
    cores()
}

/// What `part` answers of each of so many `parts`, in their order: a body's
/// own sums, worked by every core at once, the caller's among them. A core
/// that is done with one asks for the next, so a slow one holds none up.
///
/// ⛔For sums alone: the body keeps the engine's thread meanwhile, as it would
/// work them itself, and what waits for a compile or for another body stands
/// aside first ([`Engine::side_by_side`]).
pub(crate) fn by_every_core<T: Send>(parts: usize, part: impl Fn(usize) -> T + Sync) -> Vec<T> {
    let next = AtomicUsize::new(0);
    let some = || {
        let mine = std::iter::from_fn(|| Some(next.fetch_add(1, Ordering::Relaxed)).filter(|&at| at < parts));
        mine.map(|at| (at, part(at))).collect::<Vec<_>>()
    };
    let mut made = std::thread::scope(|scope| {
        let others: Vec<_> = (1..cores().min(parts)).map(|_| scope.spawn(some)).collect();
        let mut made = some();
        for other in others {
            made.extend(other.join().unwrap_or_else(|panic| resume_unwind(panic)));
        }
        made
    });
    made.sort_unstable_by_key(|&(at, _)| at);
    made.into_iter().map(|(_, made)| made).collect()
}

/// The queue the kernels submit to, whose submits enter the driver on the
/// engine's thread ([`EngineThread`]) — ⛔the `wgpu::Queue` stays private
/// to this type so that no kernel can submit on its caller's.
#[derive(Clone)]
pub(crate) struct Queue {
    queue: wgpu::Queue,
    thread: EngineThread,
    /// Every submit through here, and whether the GPU said it finished it
    /// ([`Submits`]).
    pub(crate) submits: Arc<Submits>,
    /// What a submit is stamped by while the engine is timed ([`Took`]),
    /// where the device has a clock of its own ([`Clock`]) — and the
    /// device the stamps are made on.
    pub(crate) clock: Option<Arc<Clock>>,
    device: wgpu::Device,
    /// The submission the last submit through here was given — what a
    /// done asked in turn behind it waits for ([`Engine::done_then`]);
    /// none before the first.
    last: Arc<Mutex<Option<Submission>>>,
    /// What the bodies handed over unwaited encoded and none has submitted
    /// yet ([`Encoding`]) — submitted ahead of whatever is asked of the GPU
    /// next ([`Queue::flush_open`]).
    open: Arc<Mutex<Option<Open>>>,
    /// The chunks what an encoder puts goes up through ([`Encoding::puts`]).
    pub(crate) uploads: Uploads,
}

/// An encoder the bodies handed over unwaited encode on one after another
/// ([`Encoding`]), as made at the line whose body opened it.
struct Open {
    recording: Recording,
    by: &'static Location<'static>,
}

impl Queue {
    /// Submits `buffers` and returns once the driver has them, so what the
    /// caller writes next goes after them, as on one thread. A thread that
    /// is gone is the next wait's error. Noted, where its caller made it,
    /// until the GPU says it finished it ([`Submits`]).
    ///
    /// While the engine is timed, what the GPU took of this submit is told
    /// of the place it was made and of no other — stamped on the GPU
    /// before and after it and read once written, where the device has a
    /// clock ([`Clock`]); waited for by no one either way ([`Took`]). So
    /// is it told to a body's GPU clock running on the calling thread
    /// ([`GpuClock`]).
    #[track_caller]
    pub(crate) fn submit(&self, buffers: impl IntoIterator<Item = wgpu::CommandBuffer>) {
        self.submit_by(Location::caller(), buffers);
    }

    /// [`Queue::submit`], made at `by` for all that is noted and told of
    /// it: the one submit of a walk more doors than one come to
    /// (`Composite::walk`), with a body lent to the engine's thread
    /// between the door and it — past which `#[track_caller]` carries no
    /// caller.
    pub(crate) fn submit_by(
        &self,
        by: &'static Location<'static>,
        buffers: impl IntoIterator<Item = wgpu::CommandBuffer>,
    ) {
        self.submitted(by, buffers, GPU_CLOCKED.with(|clocked| clocked.borrow().clone()));
    }

    /// [`Self::submit_by`], what the GPU took of it told to `clocked` — a
    /// body's GPU clock's where one runs on the calling thread
    /// ([`GpuClock`]); none where what is submitted is what the bodies
    /// before left encoded ([`Self::flush_open`]), not the caller's.
    fn submitted(
        &self,
        by: &'static Location<'static>,
        buffers: impl IntoIterator<Item = wgpu::CommandBuffer>,
        clocked: Option<Arc<GpuTime>>,
    ) {
        ahead_of_none();
        let (queue, buffers): (_, Vec<_>) = (self.queue.clone(), buffers.into_iter().collect());
        let (submits, made) = (self.submits.clone(), self.submits.note(by));
        let took = &self.thread.took;
        let timed = took.timed();
        let stamping = match (timed || clocked.is_some(), &self.clock) {
            (true, Some(clock)) => Some((clock.clone(), took.clone(), self.device.clone())),
            _ => None,
        };
        #[cfg(test)]
        let thread = self.thread.number;
        let (last, open, uploads) = (self.last.clone(), self.open.clone(), self.uploads.clone());
        self.waits_for_its_thread();
        let _ = self.thread.run(move || {
            // The tests' shared device waits here while a test's own is up
            // (`testing::a_device_of_its_own`) — on the engine's thread,
            // where no caller waits for it with that turn in hand.
            #[cfg(test)]
            let _turn = crate::testing::submitting(thread);
            // What the bodies before it in turn left encoded goes first,
            // in the same submit ([`Encoding`]) — ahead of its stamps: not
            // this submit's work.
            let open = open.lock().unwrap_or_else(PoisonError::into_inner).take();
            let (ahead, went) = open.map(|open| open.recording.finish()).unzip();
            let (buffers, stamps) = match &stamping {
                Some((clock, _, device)) => clock.around(device, buffers, clocked.is_none()),
                None => (buffers, None),
            };
            let index = queue.submit(ahead.into_iter().chain(buffers));
            let submission = Submission { index, signal: platform::signalled(&queue) };
            *last.lock().unwrap_or_else(PoisonError::into_inner) = Some(submission.clone());
            uploads.gone(went.unwrap_or_default(), Some(&submission));
            if let (Some(stamps), Some((clock, took, _))) = (stamps, stamping) {
                if let Some(clocked) = &clocked {
                    clocked.stamped();
                }
                let groups = made.groups;
                clock.read_after(stamps, move |gpu| {
                    if let (true, Some(gpu)) = (timed, gpu) {
                        took.stamped(by, gpu, groups);
                    }
                    if let Some(clocked) = clocked {
                        clocked.told(gpu);
                    }
                });
            }
            queue.on_submitted_work_done(move || submits.done(made.number));
        });
    }

    /// A caller about to wait for the engine's thread with a submit or a
    /// write of the queue's: one of the engine's locks held through it
    /// fails where a test runs ([`NoWaitHeld`]), as through any wait for
    /// that thread ([`Engine::on_thread`]). 🔬These two waits went
    /// unread by the law: a test's write over the spares kept, holding
    /// their books, stood off the engine's thread bringing a spare home
    /// (a lane's landing gate, 2026-12-18 — spares.rs `HeldIdle`).
    fn waits_for_its_thread(&self) {
        if !self.thread.is_here() {
            no_lock_held();
        }
    }

    /// `taken` — a screen's next picture, drawn on by what was submitted —
    /// put up on its screen.
    pub(crate) fn puts_up(&self, taken: wgpu::SurfaceTexture) {
        self.flush_open();
        self.queue.present(taken);
    }

    /// The submission the last submit through here was given
    /// ([`Queue::submit_by`]) — none before the first.
    fn submitted_last(&self) -> Option<Submission> {
        self.last.lock().unwrap_or_else(PoisonError::into_inner).clone()
    }

    /// Submits what the bodies handed over unwaited left encoded
    /// ([`Encoding`]), if anything: what is asked of the GPU after this —
    /// a write of the queue's, a map, a wait — comes after it.
    /// ⛔Taken in turn on the engine's thread, never on its caller's: the
    /// bodies there go on meanwhile, and one that left its parts open after
    /// this was asked would have them submitted ahead of these.
    pub(crate) fn flush_open(&self) {
        if !self.thread.is_here() {
            self.waits_for_its_thread();
            let queue = self.clone();
            let _ = self.thread.run(move || queue.flush_open());
            return;
        }
        let open = self.open.lock().unwrap_or_else(PoisonError::into_inner).take();
        if let Some(Open { recording, by }) = open {
            self.submits_recorded(by, recording, None);
        }
    }

    /// [`Self::submitted`] of `recording`, and what it leaves to do behind
    /// it ([`Uploads::gone`]).
    fn submits_recorded(
        &self,
        by: &'static Location<'static>,
        recording: Recording,
        clocked: Option<Arc<GpuTime>>,
    ) {
        let (commands, went) = recording.finish();
        self.submitted(by, [commands], clocked);
        self.uploads.gone(went, self.submitted_last().as_ref());
    }

    /// Has `ask` told of the submission what the bodies before left encoded
    /// goes in, where they left any — or hands it back, nothing being open.
    fn asked_of_the_open(&self, ask: AsksOfIt) -> Option<AsksOfIt> {
        match &mut *self.open.lock().unwrap_or_else(PoisonError::into_inner) {
            Some(open) => {
                open.recording.asked(ask);
                None
            }
            None => Some(ask),
        }
    }

    /// How long what the bodies handed over unwaited left encoded has been
    /// open, in microseconds since the first of it — none where nothing is.
    pub(crate) fn left_open(&self) -> Option<i64> {
        let open = self.open.lock().unwrap_or_else(PoisonError::into_inner);
        open.as_ref().map(|open| open.recording.stands().0)
    }

    /// [`Self::left_open`] in a line, where anything is, with what keeps it
    /// or would send it: who said that more of it comes ([`Engine::together`]),
    /// the bodies behind, and how many wait to be told of it.
    fn left_open_told(&self) -> String {
        let open = self.open.lock().unwrap_or_else(PoisonError::into_inner);
        let Some(Open { recording, by }) = &*open else {
            return String::new();
        };
        let ((micros, asks), said) = (recording.stands(), self.thread.said_as_one.load(Ordering::Acquire));
        let (behind, file, line) = (self.thread.bodies_behind.load(Ordering::Acquire), by.file(), by.line());
        format!("left open +{micros} {file}:{line} as-one={said} behind={behind} asked={asks}\n")
    }

    /// ⚠️A write of the queue's runs at the head of the next submit, ahead
    /// of all it holds: what the bodies before it left encoded goes first
    /// ([`Self::flush_open`]) — and no body holds an encoder of theirs as
    /// it writes ([`SHARED_HELD`]), which would take its parts past it.
    pub(crate) fn write_buffer(&self, buffer: &wgpu::Buffer, offset: wgpu::BufferAddress, data: &[u8]) {
        entered();
        self.ahead_of_the_open();
        self.queue.write_buffer(buffer, offset, data);
    }

    /// What a write of the queue's asks first ([`Self::write_buffer`]).
    fn ahead_of_the_open(&self) {
        debug_assert_eq!(
            SHARED_HELD.with(Cell::get),
            0,
            "a write of the queue's while a body holds the bodies' encoder: it would run ahead of what they encoded",
        );
        self.flush_open();
    }

    pub(crate) fn write_texture(
        &self,
        texture: wgpu::TexelCopyTextureInfo<'_>,
        data: &[u8],
        layout: wgpu::TexelCopyBufferLayout,
        size: wgpu::Extent3d,
    ) {
        entered();
        self.ahead_of_the_open();
        self.queue.write_texture(texture, data, layout, size);
    }

    #[cfg(any(test, target_os = "android", target_vendor = "apple"))]
    pub(crate) fn on_submitted_work_done(&self, callback: impl FnOnce() + Send + 'static) {
        self.queue.on_submitted_work_done(callback);
    }
}

/// The one encoder a verb's body encodes its parts on, one after another,
/// submitted where the body says ([`Encoding::submit`]) — as made at the
/// line that opened it, for all that is noted and told of it
/// ([`Queue::submit_by`]). What it holds when it is let go of is
/// submitted then, as each part was submitted when it was done before.
///
/// 🚨WHY ONE (card a-transform-drag-over-folder-rows-draws-a-frame-in-a-
/// third-of-a-second ③, 2026-12-02): an encoder's fixed cost — its finish,
/// and the submit's books of it — is paid by each command buffer, however
/// little it holds and however many go in one submit. 🔬메인 PC, release,
/// the engine's thread: a copy a command buffer 0.08 to 0.19 ms, 300
/// copies on one 0.002 ms each; 300 command buffers in one submit 0.10
/// to 0.13 ms each past the first round. A stamp landing's finish was four — the stamp, the
/// walk that lays it, the compare and the copy read back — 1.73 ms of the
/// engine's thread a step of a box dragged over three rows (S5_BA cut 352,
/// 메인 PC 테스트 VM, the GPU's clock off).
///
/// ⚠️ITS PARTS RUN WHEN IT IS SUBMITTED, NOT WHEN THEY ARE ENCODED: what a
/// part asks of the GPU some other way — a submit of its own, a map, a
/// write of the queue's — is asked after [`Encoding::submit`], or it runs
/// ahead of what was encoded before it. And it is a body's: one that
/// outlived the body would hold the spares it let go of
/// (`composite/spares.rs`) for a body after it to take and write first.
///
/// 🚨…AND THE BODIES HANDED OVER UNWAITED SHARE ONE (card push-every-hot-
/// path-to-the-gpus-limit, 2026-12-03): a stroke's step hands four such
/// bodies over — its pile, its landing, the screen's compose and its show
/// — and 🔬their finishes and submits were some 45% of what the four took
/// of the engine's thread (S5_BA cut 352, 메인 PC 테스트 VM, the GPU's clock
/// off: a submit 0.28 ms, a finish 0.16). Such a body never stands aside
/// for a compile ([`EngineThread::stands_aside`]), so they run one after
/// another on one thread in the order they were handed — and a lent body
/// that stood aside goes on only with its turn back, so none records
/// beside them (↩️it did till 2026-12-09, and took this encoder out of
/// turn) —, and each encodes on what the one before left open
/// ([`Queue::open`]) — submitted once no such body is handed behind it
/// ([`Engine::posted`]), or ahead of whatever asks the GPU some other way
/// first ([`Queue::flush_open`]: a submit takes it at its head, a write,
/// a map and a wait submit it before). The order the GPU sees is the
/// order they were handed, as it was. The spares are no less safe for it:
/// a body after takes one let go and writes it on the same encoder,
/// after the parts that read it —
/// ⛔except by a write of the queue's, which runs at a submit's head: no
/// body writes so while it holds the shared encoder ([`SHARED_HELD`]).
/// Not while the engine is timed: its submits are stamped each by where
/// it was made ([`Took`]), and what it times would not be what runs
/// untimed. 🔬Shared, a step took 0.35 ms less of the thread, 3.68 →
/// 3.33 ms (the same scene, strokes 2 and 3 of three, two runs each way
/// of one build sharing under the clock by a switch — 12-03): less than
/// the 0.9 the per-call figures promised, as the pile still submits at
/// its own write of the queue's and a submit's cost grows with what it
/// carries — what goes is its fixed part.
pub(crate) struct Encoding<'a> {
    engine: &'a Engine,
    by: &'static Location<'static>,
    recording: Option<Recording>,
    /// Whether it encodes on the bodies' shared encoder ([`Queue::open`]).
    shared: bool,
    /// Whether the encoder it holds came holding what bodies before it
    /// encoded.
    joined: bool,
}

impl<'a> Encoding<'a> {
    /// An encoding of `engine`'s, as made where this is called.
    #[track_caller]
    pub(crate) fn new(engine: &'a Engine) -> Self {
        Self::by(engine, Location::caller())
    }

    /// An encoding of `engine`'s, as made at `by`: a door that lends its
    /// body to the engine's thread, past which `#[track_caller]` carries
    /// no caller (`Composite::walk`).
    /// Not shared where a body's GPU clock runs on this thread
    /// ([`GpuClock`]): what is left on the shared encoder is submitted by
    /// whoever asks the GPU next, told to no clock.
    pub(crate) fn by(engine: &'a Engine, by: &'static Location<'static>) -> Self {
        let clocked = GPU_CLOCKED.with(|clocked| clocked.borrow().is_some());
        let shared = POSTED.get() && !engine.thread.took.timed() && !clocked;
        Self { engine, by, recording: None, shared, joined: false }
    }

    /// The engine it is of.
    pub(crate) fn engine(&self) -> &'a Engine {
        self.engine
    }

    /// The encoder the next part encodes on.
    pub(crate) fn encoder(&mut self) -> &mut wgpu::CommandEncoder {
        &mut self.recording().encoder
    }

    /// `bytes` on `onto` from its byte `at`, in this encoding's turn: what is
    /// encoded after this reads them there, and what was before reads what
    /// was there ([`Recording::puts`]).
    pub(crate) fn puts(&mut self, onto: &wgpu::Buffer, at: u64, bytes: &[u8]) {
        let engine = self.engine;
        self.recording().puts((&engine.device(), &engine.queue.uploads), (onto, at), bytes);
    }

    fn recording(&mut self) -> &mut Recording {
        let (engine, shared, joined) = (self.engine, self.shared, &mut self.joined);
        self.recording.get_or_insert_with(|| {
            HOLDING.with(|holding| holding.set(holding.get() + 1));
            *joined = false;
            if shared {
                SHARED_HELD.with(|held| held.set(held.get() + 1));
                if let Some(open) = engine.queue.open.lock().unwrap_or_else(PoisonError::into_inner).take() {
                    *joined = true;
                    return open.recording;
                }
            }
            Recording::new(&engine.device())
        })
    }

    /// Submits what is encoded so far, if anything: what is asked of the
    /// GPU after this runs after it — on the bodies' shared encoder, left
    /// to the next of them, or to what asks the GPU first
    /// ([`Queue::flush_open`]).
    pub(crate) fn submit(&mut self) {
        let Some(recording) = self.let_go() else {
            return;
        };
        let mut open = self.engine.queue.open.lock().unwrap_or_else(PoisonError::into_inner);
        match (self.shared, open.is_none()) {
            (true, true) => *open = Some(Open { recording, by: self.by }),
            // Left by another as this one held its own — no body does:
            // what it left goes ahead of this one, in one submit.
            (true, false) | (false, _) => {
                drop(open);
                self.goes(recording);
            }
        }
    }

    /// Submits what is encoded so far, if anything, now — on the bodies'
    /// shared encoder too, with what the bodies before it encoded there,
    /// which [`Encoding::submit`] leaves open: a cut that keeps the device
    /// no longer than one budget ([`crate::kernels::plugin::CHUNK_BUDGET`])
    /// is a submit of its own however it is encoded (`Composite::walk_laid`).
    /// None where another encoding on this thread holds parts: a submit
    /// now would run ahead of them ([`ahead_of_none`]).
    pub(crate) fn submit_now(&mut self) {
        if self.recording.is_none() || HOLDING.with(Cell::get) > 1 {
            return;
        }
        if let Some(recording) = self.let_go() {
            self.goes(recording);
        }
    }

    /// Submits `recording`, as [`Queue::submit_by`] does.
    fn goes(&self, recording: Recording) {
        let clocked = GPU_CLOCKED.with(|clocked| clocked.borrow().clone());
        self.engine.queue.submits_recorded(self.by, recording, clocked);
    }

    /// What is encoded so far, this encoding's no more.
    fn let_go(&mut self) -> Option<Recording> {
        let recording = self.recording.take()?;
        HOLDING.with(|holding| holding.set(holding.get() - 1));
        if self.shared {
            SHARED_HELD.with(|held| held.set(held.get() - 1));
        }
        Some(recording)
    }
}

impl Drop for Encoding<'_> {
    fn drop(&mut self) {
        // A panic's unwinding submits nothing more: what was encoded is
        // let go of, as a part that panicked before submitting was.
        // ⏳(브러시/렌더링 2026-12-03) …but what the bodies before it
        // encoded on the shared encoder it came holding is theirs, each
        // through: left open for the next submit, this body's parts with
        // it — a pass is ended as it is dropped — and nothing entered in
        // the driver while unwinding.
        match (std::thread::panicking(), self.joined) {
            (true, false) => drop(self.let_go()),
            (true, true) => {
                if let Some(recording) = self.let_go() {
                    let mut open = self.engine.queue.open.lock().unwrap_or_else(PoisonError::into_inner);
                    if open.is_none() {
                        *open = Some(Open { recording, by: self.by });
                    }
                }
            }
            (false, _) => self.submit(),
        }
    }
}

thread_local! {
    /// The encodings on this thread holding parts not yet submitted
    /// ([`Encoding`]): a submit made past one would run ahead of them.
    static HOLDING: Cell<u32> = const { Cell::new(0) };
    /// The encodings on this thread holding the bodies' shared encoder
    /// ([`Encoding`]): a write of the queue's made now would run ahead of
    /// what the bodies before encoded on it ([`Queue::write_buffer`]).
    static SHARED_HELD: Cell<u32> = const { Cell::new(0) };
}

/// That no encoding on this thread holds parts a submit made now would run
/// ahead of — what [`Encoding`] asks of its body, told where it is broken
/// as a test runs.
fn ahead_of_none() {
    debug_assert_eq!(
        HOLDING.with(Cell::get),
        0,
        "a submit while an encoding holds parts unsubmitted: it would run ahead of them",
    );
}

impl Engine {
    /// When a part of a body begins on the engine's thread — none while
    /// the engine is not timed ([`Took::begun`]).
    pub(crate) fn part_begun(&self) -> Option<Instant> {
        self.thread.took.begun()
    }

    /// The part [`Self::part_begun`] there, done `at`, ended: told apart
    /// from the body that holds it ([`Took::part`]).
    pub(crate) fn part_ended(&self, begun: Option<Instant>, at: &'static Location<'static>) {
        self.thread.took.part(begun, at);
    }

    /// Opens on the adapter whose LUID is `luid`, of the others none
    /// ([`platform::adapter_of`]) — or says, with none of that LUID, what
    /// the driver said of its adapters ([`platform::adapters_said`]).
    fn open(luid: u64) -> Option<Self> {
        let instance = platform::instance();
        match platform::adapter_of(&instance, luid)? {
            Some(adapter) => Self::on(instance, adapter),
            None => fail(format!(
                "no adapter has LUID {luid:#x}: {}",
                platform::adapters_said(&platform::adapters(&instance)?)
            )),
        }
    }

    /// Opens on the platform's only adapter; with none or several, which
    /// one Flutter draws with is not known.
    fn open_sole() -> Option<Self> {
        let instance = platform::instance();
        let mut adapters = platform::adapters(&instance)?;
        if adapters.len() != 1 {
            return fail(format!("{} adapters, not one", adapters.len()));
        }
        Self::on(instance, adapters.remove(0))
    }

    /// Opens on the platform's first adapter: cargo's tests', where no
    /// Flutter names one — and asking of the limits the kernels' sources fix
    /// only what they use ([`used`]). A kernel that comes to use more than
    /// the engine says they do is so refused by its own test's device, on
    /// whatever adapter that runs, as an adapter that gave only that much
    /// would refuse the app's.
    #[cfg(test)]
    pub(crate) fn open_first() -> Option<Self> {
        Self::first_within(|most| asked(most).map(used))
    }

    /// [`Self::open_first`], asking all the app does ([`asked`]): what a
    /// plugin may ask of a device past what the kernels use.
    #[cfg(test)]
    pub(crate) fn open_first_as_the_app() -> Option<Self> {
        Self::first_within(asked)
    }

    /// Opens on the platform's first adapter — `flutter test`'s, where no
    /// Flutter names one — asking of the limits the kernels' sources fix
    /// only what they use ([`used`]), as cargo's tests do
    /// ([`Self::open_first`]).
    ///
    /// 🚨관제 2026-11-24 12:1x (card bundled-files-find-the-engine-already-open,
    /// from the experiment 관제 set 2026-11-23 20:1x): [`used`]'s limits were
    /// why build 1100's Linux `flutter test` segfaulted on lavapipe. The
    /// flutter tester crashed in the_engine_keys_a_row_as_each_pixel_is_keyed_test,
    /// alone too, after its device came to ask them (99f2b3e25, PR 1502
    /// shard 4); 1099 had asked these on the same mesa and stood. With this
    /// back (ff1afe336), that test ran and passed in PR 1503 (shard 1, job
    /// 137699858883) and PR 1504 (shard 4, job 137990725233); the stalls
    /// those runs had besides are no limit's. ⛔Do not have `flutter test`'s
    /// device ask [`used`] again till why they crash the tester is known —
    /// a card of its own (the-used-limits-crash-lavapipe-s-flutter-tester).
    /// cargo's tests keep [`Self::open_first`], so a kernel that uses more
    /// is still refused in its own test.
    ///
    /// 🚧관제 2026-12-13 12:09 (the card above): the crash did not come back
    /// where it could be caught. With [`used`] asked again, the keys test
    /// ran green alone on WSL's lavapipe — mesa 25.2.8 and 26.0.8, the CI
    /// runners' — so the kernels since 11-23 may be why it stands now. CI
    /// is the experiment that is left: the next bundle carries this, and its
    /// Linux shards are read (관제 12-16 03:0x — the first bundle after build
    /// 1110 went by without it). Green, and this stays; red, and [`asked`]
    /// comes back with the stack the run left.
    #[cfg(not(test))]
    fn open_for_flutter_test() -> Option<Self> {
        Self::first_within(|most| asked(most).map(used))
    }

    /// [`Self::open_first`], one binding holding no more than `room` bytes:
    /// a test's device that binds as little as lavapipe's 128 MiB does, of
    /// planes a test makes (board
    /// the-engine-binds-a-plane-past-the-device-limit, 2026-11-17 — the CI
    /// found a plane bound past it, and every device here binds more).
    #[cfg(test)]
    pub(crate) fn open_first_binding(room: u64) -> Option<Self> {
        Self::first_within(|most| {
            Some(wgpu::Limits {
                max_storage_buffer_binding_size: room,
                ..used(asked(most)?)
            })
        })
    }

    /// On the platform's first adapter, within what `limits` makes of the
    /// most that adapter gives.
    fn first_within(
        limits: impl FnOnce(&wgpu::Limits) -> Option<wgpu::Limits>,
    ) -> Option<Self> {
        let instance = platform::instance();
        match platform::adapters(&instance)?.into_iter().next() {
            Some(adapter) => {
                let limits = limits(&adapter.limits())?;
                Self::within(instance, adapter, limits)
            }
            None => fail("no adapter"),
        }
    }

    pub(crate) fn on(instance: wgpu::Instance, adapter: wgpu::Adapter) -> Option<Self> {
        let limits = asked(&adapter.limits())?;
        Self::within(instance, adapter, limits)
    }

    fn within(
        instance: wgpu::Instance,
        adapter: wgpu::Adapter,
        required_limits: wgpu::Limits,
    ) -> Option<Self> {
        // The GPU's own clock where it has one, both halves of it or
        // neither ([`Clock`]): what a timed engine is told the GPU's time by.
        let stamps = Some(crate::clock::stamped()).filter(|stamps| adapter.features().contains(*stamps));
        let required_features =
            (adapter.features() & wgpu::Features::BGRA8UNORM_STORAGE) | stamps.unwrap_or_default();
        let asked = adapter.clone();
        let opened = answered_within(open_limit(), move || {
            pollster::block_on(asked.request_device(&wgpu::DeviceDescriptor {
                label: Some("gpu_engine"),
                required_features,
                required_limits,
                memory_hints: BLOCKS,
                ..Default::default()
            }))
        });
        let opened = match opened {
            Ok(opened) => opened,
            Err(why) => return fail(format!("the driver did not open a device: {why}")),
        };
        match opened {
            Ok((device, queue)) => {
                platform::keep_shaders(&device);
                platform::let_go_of_shader_ir(&device);
                let mut engine = Self::on_device(instance, adapter, device, queue)?;
                engine.bakes = platform::bakes();
                let (lost, noting) = (engine.refusals.clone(), engine.refusals.clone());
                engine.device.set_device_lost_callback(move |reason, message| {
                    lost.lose(format!("{reason:?} {message}").trim_end().to_owned());
                });
                engine.device.on_uncaptured_error(Arc::new(move |error: wgpu::Error| {
                    noting.note(error.to_string());
                }));
                Some(engine)
            }
            Err(error) => fail(format!("request_device: {error}")),
        }
    }

    /// An engine on `device` — its threads, its kernels and compiles, its
    /// spares, its pictures, its refusals: all an engine counts is its own.
    /// What the device says of itself — its loss, an error no scope caught
    /// — is told to the engine that opened it ([`Self::within`]): a device
    /// has one of each to say it to.
    fn on_device(
        instance: wgpu::Instance,
        adapter: wgpu::Adapter,
        device: wgpu::Device,
        queue: wgpu::Queue,
    ) -> Option<Self> {
        let refusals = Refusals::default();
        let thread = EngineThread::start("a body")?;
        let polls = EngineThread::start("a poll")?;
        let tells = EngineThread::start("a tell")?;
        let compiling = EngineThread::start_many(compiling_threads(), "a compile")?;
        let pages = EngineThread::start("a page's work")?;
        let thread = thread.losing(&refusals, &[&pages, &polls, &compiling]);
        let pages = pages.losing(&refusals, &[&thread, &polls, &compiling]);
        let no_page = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("no page"),
            size: NO_PAGE_BYTES,
            usage: wgpu::BufferUsages::STORAGE,
            mapped_at_creation: false,
        });
        if let Some(driver) = platform::asking_the_driver_of(&device) {
            refusals.asks(driver);
        }
        // What the spares let go of with no one waiting for it is dropped on
        // the thread for pages (kernels/composite/spares.rs has why).
        fn kept_on<K: crate::kernels::composite::Spared>(
            pages: &EngineThread,
        ) -> crate::kernels::composite::Spares<K> {
            let pages = pages.clone();
            crate::kernels::composite::Spares::dropping_on(move |work| pages.post(work))
        }
        let (spares, drawn_spares, shots) = (kept_on(&pages), kept_on(&pages), kept_on(&pages));
        let (exported, read_back) = (kept_on(&pages), kept_on(&pages));
        Some(Self {
            queue: Queue {
                clock: Clock::of(&device, &queue).map(Arc::new),
                queue,
                thread: thread.clone(),
                submits: Arc::default(),
                device: device.clone(),
                last: Arc::default(),
                open: Arc::default(),
                uploads: Uploads::default(),
            },
            thread,
            polls,
            tells,
            compiling,
            pages,
            no_page,
            #[cfg(windows)]
            flutters_frames: Arc::new(platform::flutters_frames::FramesFence::of(&device)),
            kernels: Kernels::default(),
            compiles: Compiles::told_of(&device),
            apart: Apart::default(),
            plugin_pace: Arc::default(),
            plugin_floats: Arc::default(),
            bakes: false,
            pictures: Default::default(),
            work: Default::default(),
            plans: Default::default(),
            spares,
            drawn_spares,
            shots,
            exported,
            read_back,
            refusals,
            ended: Ended::default(),
            waits_went: WaitsWent::default(),
            posted_refused: PostedRefused::default(),
            blocks: Blocks::default(),
            gpu_limit: limit_on(adapter.get_info().device_type),
            instance,
            adapter,
            device,
        })
    }

    /// An engine of its own on this one's device ([`Self::on_device`]) — a
    /// test's, for what an engine counts, beside the engine the tests share
    /// (`testing::an_engine_of_its_own`). Its device's loss and its errors
    /// are told to this one, which opened it.
    #[cfg(test)]
    pub(crate) fn beside(&self) -> Option<Self> {
        Self::on_device(
            self.instance.clone(),
            self.adapter.clone(),
            self.device.clone(),
            self.queue.queue.clone(),
        )
    }

    /// Blocks until the GPU has finished everything submitted, or fails by
    /// name at [`Self::gpu_limit`] — polled on the engine's thread for polls
    /// ([`Self::poll`]), the caller waiting outside the driver — and
    /// fails by what the device refused meanwhile ([`Refusals`]): the word
    /// that a device is lost comes inside a poll, so it is asked after one.
    pub(crate) fn wait(&self) -> Option<()> {
        self.wait_within(self.gpu_limit)
    }

    /// 🚨Every wait of a body's for the GPU passes here — a map's, a read's
    /// ([`Self::map`], [`Self::read_buffer`], [`Self::read_texture`]) —
    /// so it is here that a body leaves the engine's thread to the bodies
    /// behind it ([`EngineThread::stands_aside`]), as where it waits for a
    /// compile ([`Self::compiling`]).
    fn wait_within(&self, limit: Duration) -> Option<()> {
        WAITED_HERE.with(|waited| waited.set(waited.get() + 1));
        self.thread.stands_aside(|| self.poll().within(limit, &self.refusals))
    }

    /// Asks the engine's thread for polls to stay in the driver till the
    /// GPU has finished everything submitted — as long as that takes — and
    /// returns at once with what waits it out ([`Poll`]).
    fn poll(&self) -> Poll {
        Poll::asked_of(&self.polls, &self.device, &self.queue)
    }

    /// Whether the device is gone ([`Refusals`]): nothing made on this
    /// engine is of use again.
    pub(crate) fn gone(&self) -> bool {
        self.refusals.gone()
    }

    /// The device — a thread of the engine's has it in hand, and no other:
    /// each time a thread takes it is counted on that thread
    /// ([`gpu_engine_device_entered_here`]), which the app's pin holds at
    /// none on the thread its frames are built on ([`EngineThread`] has
    /// why).
    pub(crate) fn device(&self) -> &wgpu::Device {
        entered();
        &self.device
    }

    /// The number this engine's submits go by (`testing::submitting`).
    #[cfg(test)]
    pub(crate) fn submits_as(&self) -> u64 {
        self.thread.number
    }

    /// Returns once the GPU is through with all this engine was handed —
    /// the engine's one poll ([`Self::poll`]), its answer waited for and
    /// nothing else of a wait's: no wait counted on the caller's thread, a
    /// test's that may count its own, and no refusal told, which another
    /// test's wait is to fail by. The shared device's work, done as a
    /// test's own comes up (`testing::a_device_of_its_own`).
    #[cfg(test)]
    pub(crate) fn through_with_all_submitted(&self) {
        self.poll().through();
    }

    /// Test seam: this engine's polls stand behind one that ends as what
    /// this returns is let go — no wait of the engine's is answered till
    /// then, nor the GPU's answer to a body handed over unwaited told
    /// ([`Self::map_then`]): what a test meets a body by before the GPU
    /// can answer it, however soon the GPU would have. ⚠️For an engine of
    /// a test's own (`testing::a_device_of_its_own`), and nothing on its
    /// thread waiting for a poll meanwhile: a body that did would hold
    /// the thread till the hold is let go, and whatever waits for that
    /// thread with it.
    #[cfg(test)]
    pub(crate) fn polls_held(&self) -> mpsc::Sender<()> {
        let (go, held) = mpsc::channel::<()>();
        self.polls.post(move || {
            let _ = held.recv();
        });
        go
    }

    /// Test seam: every thread the engine compiles on held till what this
    /// returns is let go of — what is handed the compiler meanwhile stays
    /// handed ([`Self::compiles_handed_not_taken`]). ⚠️For an engine of a
    /// test's own, as [`Self::polls_held`].
    #[cfg(test)]
    pub(crate) fn compiles_held(&self) -> Vec<mpsc::Sender<()>> {
        let holds = (0..compiling_threads()).map(|_| {
            let (go, held) = mpsc::channel::<()>();
            self.compiling.post(move || {
                let _ = held.recv();
            });
            go
        });
        holds.collect()
    }

    /// Test seam: how many compiles are handed to the engine's threads for
    /// them and not yet taken.
    #[cfg(test)]
    pub(crate) fn compiles_handed_not_taken(&self) -> usize {
        self.compiling.turns.0.lock().unwrap_or_else(PoisonError::into_inner).queued
    }

    /// Test seam: how many jobs are handed to the engine's thread and not
    /// yet taken ([`Turns`]) — what a body about to wait has behind it, to
    /// leave its turn to ([`EngineThread::stands_aside`]).
    #[cfg(test)]
    pub(crate) fn jobs_handed_not_taken(&self) -> usize {
        self.thread.turns.0.lock().unwrap_or_else(PoisonError::into_inner).queued
    }

    /// What `work` answers, run on the engine's thread while the caller
    /// waits ([`EngineThread::run_lent`]): where a verb's body runs,
    /// whatever thread called the verb — one body at a time, in the order
    /// they were called, but past one that waits for a compile
    /// ([`EngineThread::stands_aside`]). On that thread already, it runs
    /// where it is.
    ///
    /// ⏳That a verb's body goes through here is the verb's own word,
    /// which `every_verb.rs` reads the sources for. A device no code can
    /// reach but through a token only this door hands out was weighed and
    /// put off to stage 2 of the-ui-thread-never-enters-the-driver, not
    /// thrown out (관제 2026-11-14 01:21): the stage where a verb hands its
    /// body here and waits for none of it, each family's bodies written
    /// again as it goes — through [`Self::posted`].
    #[track_caller]
    pub(crate) fn on_thread<T: Unanswered>(&self, work: impl FnOnce() -> T) -> T {
        if !self.thread.is_here() {
            no_lock_held();
        }
        self.thread.run_lent(work)
    }

    /// Whether the calling thread is the engine's — the one a verb's body
    /// runs on ([`Self::on_thread`]).
    pub(crate) fn is_its_thread(&self) -> bool {
        self.thread.is_here()
    }

    /// Whether it is timed ([`gpu_engine_timed`]).
    #[cfg(test)]
    pub(crate) fn is_timed(&self) -> bool {
        self.thread.took.timed()
    }

    /// What stands in the place of a page a pool gave back
    /// (`kernels/pool`): one buffer of [`NO_PAGE_BYTES`], made with the
    /// engine, in the place of each — a `TileAt` names a page by its place
    /// among the pool's. So a page is given back on whatever thread keeps
    /// the pool's books, and no buffer is made for it. ↩️A tile's bytes
    /// made for each page given back, on the engine's thread, till the
    /// pages no tile lies on were given back where a fold is settled —
    /// the UI's thread (F-610, 2026-11-19).
    ///
    /// Too small for a tile, as it is or folded: a place said on it is
    /// refused (`TileAt::stored_on`), where a tile's bytes read whatever
    /// the first slot's were.
    pub(crate) fn no_page(&self) -> wgpu::Buffer {
        self.no_page.clone()
    }

    /// `work`, run on the thread a pool's pages are made on ([`Engine`]'s
    /// `pages`) in its turn, its caller waiting for none of it — dropped
    /// unrun where that thread is gone ([`EngineThread::post`]).
    #[track_caller]
    pub(crate) fn pages_posted(&self, work: impl FnOnce() + Send + 'static) {
        self.pages.post(work);
    }

    /// What `work` answers, run on the thread a pool's pages are made on
    /// while the caller waits ([`EngineThread::run_lent`]): behind what was
    /// posted there before it ([`Self::pages_posted`]).
    pub(crate) fn on_pages_thread<T: Unanswered>(&self, work: impl FnOnce() -> T) -> T {
        self.pages.run_lent(work)
    }

    /// `body`, run on the engine's thread in its turn, its caller waiting
    /// for none of it ([`EngineThread::posts`]) — stage 2's door
    /// (the-ui-thread-never-enters-the-driver B1-a): for a verb whose
    /// caller takes nothing back from its body but whether it worked. That
    /// a done tells: where the body fails, its failure is kept for the
    /// thread that handed it over — the first since one was told
    /// ([`PostedRefused`]) — and that thread's next done fails by it
    /// ([`Self::done_then`]). So a caller that asks for a done in the turn
    /// it hands a body over is told of that body: none of its others comes
    /// between. What the body counts on its thread — its waits, the
    /// compiles it waited for — is counted on its caller's once it has
    /// run ([`POSTED_HERE`]), as a lent body's is ([`Callers`]).
    ///
    /// 🗣️관제 2026-11-15 05:09: 「메모리가 없을 때는 드물지 않다 — 구형 · 약한
    /// 기기 방침상 그 기기가 바로 메모리가 모자란 기기다」 — a body that fails
    /// is a frame's picture baked wrong and kept, where nothing tells it.
    /// ⏳(브러시/렌더링 2026-11-15, the user asleep — theirs to overturn)
    /// ⛔Not noted as an error no scope caught ([`Refusals`]): that one is
    /// told by the first wait to end, and a done asked before the body can
    /// end after it, and take it. ⛔Nor a done of its own for each body: a
    /// screen's frame is put up by the done its screen asks
    /// (`ScreenTexture.present`), in the turn it is shown — 🗣️관제
    /// 2026-11-15 05:20 asked that turn pinned.
    #[track_caller]
    pub(crate) fn posted(&self, body: impl FnOnce() -> Option<()> + Send + 'static) {
        let (caller, refused) = (std::thread::current().id(), self.posted_refused.clone());
        let counted = POSTED_HERE.with(Arc::clone);
        let (queue, behind, handed) = (self.queue.clone(), self.thread.bodies_behind.clone(), !self.thread.is_here());
        let said = self.thread.said_as_one.clone();
        if handed {
            behind.fetch_add(1, Ordering::AcqRel);
        }
        self.thread.posts(move || {
            if handed {
                behind.fetch_sub(1, Ordering::AcqRel);
            }
            let (waited, built) = (WAITED_HERE.get(), built_here());
            let worked = catch_unwind(AssertUnwindSafe(body));
            counted.add(WAITED_HERE.get() - waited, built_here() - built);
            match worked {
                Ok(Some(())) => {}
                Ok(None) => refused.note(caller, take_last_error()),
                Err(panic) => {
                    refused.note(caller, "it panicked".to_owned());
                    resume_unwind(panic);
                }
            }
            // No such body handed behind it, nor said to come
            // ([`Self::together`]), and none holding an encoder here — a
            // body this one is a part of: what they left encoded goes now
            // ([`Encoding`]).
            if behind.load(Ordering::Acquire) == 0 && said.load(Ordering::Acquire) == 0 && HOLDING.with(Cell::get) == 0 {
                queue.flush_open();
            }
        });
    }

    /// Says, in turn, that the bodies the caller hands over from here on go
    /// to the GPU in one submit — or, `begins` false, that the last of them
    /// is handed over: what they left encoded goes now, whoever is behind.
    /// Said again before that, it is ended as many times. A done asked
    /// meanwhile is told of that submit ([`Self::done_waited`]).
    ///
    /// 🚨★★★A STEP OF A STROKE IS HANDED OVER WHILE THE ENGINE WORKS ON IT
    /// (브러시/렌더링 2026-12-25, card the-line-stands-within-ten-ms-of-the-
    /// pen; 🗣️유저: 「펜 따라오는거 1자리수도 가능한가? 진짜 극한으로하면」):
    /// its pile, its landing, its compose and its show come 0.1 to 0.5 ms
    /// apart, and none being behind yet is not that none comes. ↩️What was
    /// encoded went whenever a body ended with none behind it, and once
    /// more for the done the compose asks: three submits a step, where a
    /// test handing it whole counted one. 🔬The main PC busy, a cut of 63
    /// rows, 4,854 steps: each submit's finish and submit took 0.6 to
    /// 0.7 ms of the 5.0 a step has the engine's thread.
    pub(crate) fn together(&self, begins: bool) {
        let (queue, said) = (self.queue.clone(), self.thread.said_as_one.clone());
        self.posted(move || {
            let before = said.load(Ordering::Acquire);
            let left = if begins { before + 1 } else { before.saturating_sub(1) };
            said.store(left, Ordering::Release);
            if left == 0 {
                queue.flush_open();
            }
            Some(())
        });
    }

    /// `made`, handed to the caller over the ABI: a pointer to it, good
    /// till it is let go of ([`let_go`], [`let_go_unwaited`]), on this
    /// engine's thread ([`Handed`]).
    pub(crate) fn hands<T>(&self, made: T) -> *mut T {
        self.handed(made, None)
    }

    /// `made`, handed out as [`Self::hands`] hands a thing, with the bytes
    /// it counts ([`Counted`]) beside it: counted off as its free lets go
    /// of it, before the thing goes to its engine's thread
    /// ([`let_go_unwaited`]) — so what reads the count right after the free
    /// reads them gone, as when the free counted them off by hand.
    pub(crate) fn hands_counted<T>(&self, made: T, counted: Counted) -> *mut T {
        self.handed(made, Some(counted))
    }

    fn handed<T>(&self, made: T, counted: Option<Counted>) -> *mut T {
        let thread = self.thread.clone();
        Box::into_raw(Box::new(Handed { kept: made, thread, counted })).cast()
    }

    /// This engine kept by a thread that is none of its own
    /// ([`HeldApart`]).
    pub(crate) fn held_apart(&self) -> HeldApart {
        HeldApart(ManuallyDrop::new(self.clone()))
    }

    /// This engine as the ABI hands one out, [`gpu_engine_close`]'s to let
    /// go of: the one thing of the ABI's that is no [`Handed`] — it is what
    /// keeps the thread.
    pub(crate) fn boxed(self) -> *mut Self {
        Box::into_raw(Box::new(self))
    }

    /// What each of `works` answers, in their order, all under way at once
    /// — each on a thread made for it while the caller waits: for works
    /// that each wait for a compile ([`Self::compiling`]; 🗣️유저 2026-11-13,
    /// the-wait-window-stands-seven-seconds-on-the-surface-Q1, 「나란히
    /// 컴파일」). ⚠️A body waits here for those threads, not for a compile
    /// of its own asking, so it is here that it leaves the engine's thread
    /// to the bodies behind it ([`EngineThread::stands_aside`]) —
    /// `one_side_by_side.rs` keeps this the one place a kernel's code waits
    /// for threads of its own making.
    pub(crate) fn side_by_side<T: Send>(
        &self,
        works: impl IntoIterator<Item = impl FnOnce() -> T + Send>,
    ) -> Vec<T> {
        self.at_once(|at_once| {
            let working: Vec<_> = works.into_iter().map(|work| at_once.begins(work)).collect();
            working.into_iter().map(Beginning::made).collect()
        })
    }

    /// What `work` answers of what it has under way at once
    /// ([`AtOnce::begins`]): [`Self::side_by_side`] for works that answer
    /// each a thing of its own kind — the passes a struct is made of.
    pub(crate) fn at_once<'env, T>(
        &self,
        work: impl for<'scope> FnOnce(&AtOnce<'scope, 'env>) -> T,
    ) -> T {
        self.thread.stands_aside(|| std::thread::scope(|scope| work(&AtOnce(scope))))
    }

    /// A buffer holding `contents`, as long as they are padded to the
    /// copy alignment, for `usage`.
    ///
    /// ⛔NOT wgpu's `create_buffer_init`, whose bytes and sizes these are:
    /// it `expect`s the new buffer's mapping, and a buffer of a device
    /// that is gone has none ([`Refusals`]) — a panic on the caller's
    /// thread. Here such a buffer is left unwritten: nothing reads it, the
    /// wait that follows failing by name.
    pub(crate) fn filled(
        &self,
        label: &str,
        contents: &[u8],
        usage: wgpu::BufferUsages,
    ) -> wgpu::Buffer {
        let align = wgpu::COPY_BUFFER_ALIGNMENT;
        let buffer = self.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some(label),
            size: (contents.len() as u64).div_ceil(align) * align,
            usage,
            mapped_at_creation: !contents.is_empty(),
        });
        if contents.is_empty() {
            return buffer;
        }
        if let Ok(mut mapped) = buffer.get_mapped_range_mut(..) {
            mapped.slice(..contents.len()).copy_from_slice(contents);
        }
        buffer.unmap();
        buffer
    }

    /// What `work` answers, run on the engine's thread for compiling
    /// ([`EngineThread`]) while the caller waits — the compiler its own for
    /// that long ([`CompilerTurn`]). 🚨Every wait for a kernel passes here,
    /// its own compile's and another caller's of the same one alike
    /// (`kernels::shared`, `Kernel::pipeline`), so it is here that a body
    /// leaves the engine's thread to the bodies behind it
    /// ([`EngineThread::stands_aside`]).
    #[track_caller]
    pub(crate) fn compiling<T: Send + 'static>(
        &self,
        work: impl FnOnce(&CompilerTurn) -> T + Send + 'static,
    ) -> T {
        let (compiles, by) = (Arc::clone(&self.compiles), Location::caller());
        self.thread.stands_aside(|| {
            self.compiling.run_by(by, move || work(&CompilerTurn(compiles))).expect("the engine's thread")
        })
    }

    /// The texture's bytes, rows top to bottom with no padding — for
    /// fingerprints and tests; the screen path never reads back.
    pub(crate) fn read_texture(&self, texture: &wgpu::Texture) -> Option<Vec<u8>> {
        let texel = texture.format().block_copy_size(None).unwrap_or(0);
        let mut bytes = vec![0; (texture.width() * texel) as usize * texture.height() as usize];
        self.read_texture_into(texture, &mut bytes)?;
        Some(bytes)
    }

    /// [`Self::read_texture`] into `into`, as long as the texture's bytes:
    /// its rows copied there from the mapped buffer each once.
    ///
    /// 🔬A test's screen is read back as each frame of it is laid (the
    /// stand-in for a texture `flutter test` does not show), and the bytes
    /// went through a zeroed buffer, a byte-by-byte gather and a third copy
    /// on their way: 2026-11-17, main PC, the float landing test's file,
    /// 121 s of its 487 in this read (board
    /// ci-heaviest-files-draw-on-the-cpu).
    pub(crate) fn read_texture_into(&self, texture: &wgpu::Texture, into: &mut [u8]) -> Option<()> {
        let Some(texel) = texture.format().block_copy_size(None) else {
            return fail(format!("{:?} has no one size per texel", texture.format()));
        };
        let row = texture.width() * texel;
        let length = row as usize * texture.height() as usize;
        if into.len() != length {
            return fail(format!(
                "a texture of {length} bytes read into {}",
                into.len()
            ));
        }
        let align = wgpu::COPY_BYTES_PER_ROW_ALIGNMENT;
        let padded = row.div_ceil(align) * align;
        let buffer = self.readback(u64::from(padded) * u64::from(texture.height()));
        let mut encoder = self
            .device()
            .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_texture_to_buffer(
            texture.as_image_copy(),
            wgpu::TexelCopyBufferInfo {
                buffer: &buffer,
                layout: wgpu::TexelCopyBufferLayout {
                    offset: 0,
                    bytes_per_row: Some(padded),
                    rows_per_image: Some(texture.height()),
                },
            },
            texture.size(),
        );
        self.queue.submit([encoder.finish()]);
        self.map(&buffer)?;
        let view = match buffer.get_mapped_range(..) {
            Ok(view) => view,
            Err(error) => return fail(format!("get_mapped_range: {error}")),
        };
        for (line, out) in view.chunks(padded as usize).zip(into.chunks_exact_mut(row as usize)) {
            out.copy_from_slice(&line[..row as usize]);
        }
        Some(())
    }

    /// The bytes of `buffer` — `COPY_SRC` — once the GPU is done with all
    /// that was submitted: what a verb hands back to the app (the cel pixel
    /// pass's counts and runs) and what the tests read.
    pub(crate) fn read_buffer(&self, buffer: &wgpu::Buffer) -> Option<Vec<u8>> {
        self.read_buffer_on(&mut Encoding::new(self), buffer)
    }

    /// [`Self::read_buffer`] after what `encoding` holds: its copy encoded
    /// there, and all of it submitted before the wait.
    pub(crate) fn read_buffer_on(&self, encoding: &mut Encoding, buffer: &wgpu::Buffer) -> Option<Vec<u8>> {
        let readback = self.staged_on(encoding, buffer, buffer.size());
        encoding.submit();
        self.mapped(&readback)
    }

    /// [`Self::read_buffer`] with no wait for the caller, who goes on:
    /// `then` is told `buffer`'s bytes on a thread of the engine's once
    /// the GPU has written them ([`Self::map_then`]) — or nothing where
    /// the map failed.
    ///
    /// 🚨ONE DOOR (rule of three, 공통 2026-11-24, card
    /// the-ui-isolate-still-waits-for-the-gpu-in-places W3 — 관제: 「합칠 때
    /// 두 기존 문도 그 한 문으로 옮겨 사본을 남기지 말 것」): a lift's flag,
    /// a write's changes and a fold's sizes each staged, mapped and read
    /// the mapped range alike — the third came, and every kernel whose
    /// answer the UI waited for comes here.
    pub(crate) fn read_buffer_then(
        &self,
        buffer: &wgpu::Buffer,
        then: impl FnOnce(Option<&[u8]>) + Send + 'static,
    ) {
        self.read_buffer_then_on(&mut Encoding::new(self), buffer, then);
    }

    /// [`Self::read_buffer_then`] after what `encoding` holds: its copy
    /// encoded there, and all of it submitted before the map is asked.
    pub(crate) fn read_buffer_then_on(
        &self,
        encoding: &mut Encoding,
        buffer: &wgpu::Buffer,
        then: impl FnOnce(Option<&[u8]>) + Send + 'static,
    ) {
        let staged = self.staged_on(encoding, buffer, buffer.size());
        encoding.submit();
        self.map_then(staged, move |mapped| {
            match mapped.as_ref().ok().and_then(|buffer| buffer.get_mapped_range(..).ok()) {
                Some(view) => then(Some(&view)),
                None => then(None),
            }
        });
    }

    /// `buffer`'s bytes once the GPU has written them, told to `then` back
    /// on the engine's thread, which waits for none of it
    /// ([`Self::read_buffer_then`]) — in turn behind the bodies handed it
    /// meanwhile: none where the read failed, its failure the last error
    /// there. The body it is told in ends well whatever `then` does: a
    /// verb told this way says how it went by its own word.
    ///
    /// 🚨BACK ON THE ENGINE'S THREAD: a read is told on a thread of the
    /// engine's that waits for the GPU, and what a verb does next with it
    /// submits — which is the bodies' thread's (the-ui-thread-never-enters-
    /// the-driver). For a verb that asks the GPU again once a read is told.
    ///
    /// 🚨ONE DOOR (rule of three — 공통 2026-11-25, card
    /// the-ui-isolate-still-waits-for-the-gpu-in-places: 「두 번째 동사가
    /// 오면 꺼낸다」): a flood's (`kernels::flood`, 공통's — the first), a cel
    /// pass's counts and runs (`kernels::cel_pixel`, 공통's — the second, which
    /// read it from the flood's) and a plug-in's run, batch after batch
    /// (`kernels::plugin`, 브러시/렌더링 — the third, which took it out).
    /// ↩️Till 2026-11-26 it was the flood's (`kernels::flood::read_back`),
    /// the cel pass reading it there.
    pub(crate) fn read_back(
        &self,
        buffer: &wgpu::Buffer,
        then: impl FnOnce(&Engine, Option<Vec<u8>>) + Send + 'static,
    ) {
        let back = Sent(self.clone());
        self.read_buffer_then(buffer, move |read| {
            let read = read.map(<[u8]>::to_vec);
            back.taken().told_back(read, |engine, read| {
                if read.is_none() {
                    fail::<()>("the GPU gave none of a read back");
                }
                then(engine, read);
            });
        });
    }

    /// [`Self::read_back`] of nothing: once the GPU is through with all it
    /// was handed, `then` told so back on the engine's thread, which waits
    /// for none of it — false where it failed, its failure the last error
    /// there. For a verb that asks the GPU again once its work is through
    /// and reads none of it (`kernels::plugin::pace::batched_then`).
    pub(crate) fn done_back(&self, then: impl FnOnce(&Engine, bool) + Send + 'static) {
        let back = Sent(self.clone());
        self.done_then(move |done| {
            back.taken().told_back(done, |engine, done| {
                if let Err(why) = &done {
                    fail::<()>(why.clone());
                }
                then(engine, done.is_ok());
            });
        });
    }

    /// `then` told `told` back on the engine's thread, in turn behind the
    /// bodies handed it meanwhile, in a body that ends well whatever `then`
    /// does ([`Self::read_back`], [`Self::done_back`]).
    fn told_back<T: Send + 'static>(self, told: T, then: impl FnOnce(&Engine, T) + Send + 'static) {
        let posted = Sent(self.clone());
        self.posted(move || {
            then(&posted.taken(), told);
            Some(())
        });
    }

    /// A buffer the CPU maps, its copy of `buffer`'s first `size` bytes —
    /// a multiple of 4 — submitted: what [`Self::map`] then maps.
    pub(crate) fn staged(&self, buffer: &wgpu::Buffer, size: u64) -> wgpu::Buffer {
        let readback = self.readback(size);
        self.staged_in(buffer, &readback, size);
        readback
    }

    /// [`Self::staged`] in `readback`, a buffer of [`Self::readback`]'s that
    /// is not mapped — one a read before it was made for.
    pub(crate) fn staged_in(&self, buffer: &wgpu::Buffer, readback: &wgpu::Buffer, size: u64) {
        let mut encoding = Encoding::new(self);
        encoding.encoder().copy_buffer_to_buffer(buffer, 0, readback, 0, size);
        encoding.submit();
    }

    /// [`Self::staged`], its copy encoded on `encoding` — submitted with
    /// it, not here.
    pub(crate) fn staged_on(&self, encoding: &mut Encoding, buffer: &wgpu::Buffer, size: u64) -> wgpu::Buffer {
        let readback = self.readback(size);
        encoding.encoder().copy_buffer_to_buffer(buffer, 0, &readback, 0, size);
        readback
    }

    /// A buffer of `size` bytes a copy puts and the CPU maps.
    pub(crate) fn readback(&self, size: u64) -> wgpu::Buffer {
        self.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("readback"),
            size,
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        })
    }

    /// Maps `buffer` — one the CPU maps — for reading, once the GPU is done
    /// with all that was submitted.
    pub(crate) fn map(&self, buffer: &wgpu::Buffer) -> Option<()> {
        self.queue.flush_open();
        let mapping = asked_to_map(buffer);
        self.wait()?;
        answered(&mapping)
    }

    /// [`Self::map`] with no wait for the caller, who goes on, as
    /// [`Self::done_then`] waits — polled where it is asked, a body's own
    /// work: `then` is told `buffer`, mapped, or why it is not.
    pub(crate) fn map_then(
        &self,
        buffer: wgpu::Buffer,
        then: impl FnOnce(Result<wgpu::Buffer, String>) + Send + 'static,
    ) {
        self.queue.flush_open();
        let mapping = asked_to_map(&buffer);
        let mapped = move |done: Result<(), String>| {
            then(done.and_then(|()| {
                answered(&mapping).map(|()| buffer).ok_or_else(last_error)
            }));
        };
        // Polled from here, the body that asks: what a body handed over
        // unwaited refused is no word on this one's map ([`Self::posted`]).
        Told { then: Some(mapped), refusals: self.refusals.clone() }.once_polled(
            &self.tells,
            self.poll(),
            self.gpu_limit,
            None,
        );
    }

    /// [`Self::wait`] with none for the caller, who goes on: a thread of the
    /// engine's waits in its stead (`tells`), and tells `then` there once
    /// the GPU is done with all that was submitted before it, or why it is
    /// not, as a wait fails by it — at [`Self::gpu_limit`] among them. Told once,
    /// whatever becomes of the wait ([`Told`]).
    ///
    /// 🗣️관제 2026-11-12 (a-lost-gpu-device-keeps-the-unsaved-tiles), of the
    /// copies the app keeps of the engine's tiles: 「UI(또는 래스터) 스레드를
    /// 붙잡는가? 붙잡으면 (B) 안에서 엔진 스레드 비동기로 옮긴 뒤 착지한다
    /// (구형 기기 방침 — 서피스는 더 느리다)」 — and a screen's frame, put up
    /// once the GPU has finished it (🗣️유저 2026-11-12,
    /// a-float-in-hand-draws-the-frame-as-it-stands-Q2).
    ///
    /// ↩️Till 2026-11-14 the poll was a job of the thread the submits
    /// entered the driver on, and what the caller submitted meanwhile went
    /// behind it, as long as the GPU still took over what was submitted
    /// before ([`EngineThread`] has what stood there once the bodies did).
    ///
    /// 🚨THE POLL IS ASKED FROM THE BODIES' THREAD, IN TURN BEHIND EVERY
    /// BODY HANDED THERE BEFORE IT (the-ui-thread-never-enters-the-driver
    /// B1-a, 2026-11-15): a body handed over unwaited ([`Self::posted`])
    /// may not have submitted yet as its caller asks, and a poll asked
    /// before that submit answers without it — a screen's frame put up
    /// before the GPU had drawn it. There, too, it takes what such a body
    /// of the caller's refused ([`PostedRefused`]), and fails by it once
    /// the poll does not: a device gone is told so by name first.
    ///
    /// 🚨WHAT WAS SUBMITTED BY THEN, IN TURN, AND NOTHING AFTER IT
    /// (브러시/렌더링 2026-12-02, read on the card the-first-stroke-on-a-
    /// cel-just-moved-to-stalls-a-fifth-of-a-second): its poll waits for the
    /// submission the last submit before it was given
    /// ([`Queue::submitted_last`]). ↩️It waited for whatever was submitted
    /// by the time the thread for polls came to it — behind the polls
    /// before it, the work any body submitted meanwhile went into it: a
    /// screen's frame went up once the GPU was through with every picture
    /// made ahead, every fold and every copy at rest submitted after the
    /// frame, and a stroke's next step, held for that frame
    /// (`_BrushEditOverlay._stepNow`), waited out all of it.
    pub(crate) fn done_then(&self, then: impl FnOnce(Result<(), String>) + Send + 'static) {
        self.done_within(self.gpu_limit, then);
    }

    /// Calls `then` once the GPU is through with all that was submitted —
    /// asked by a body on this engine's thread, of what it submitted itself:
    /// in its place, and before whoever asks for a done behind it is told
    /// ([`Self::done_then`]). Of a device that is lost, too: nothing says how
    /// it went, and what refused is that done's to tell.
    #[cfg(any(test, target_os = "android", target_vendor = "apple"))]
    pub(crate) fn once_through(&self, then: impl FnOnce() + Send + 'static) {
        self.queue.flush_open();
        #[cfg(target_vendor = "apple")]
        if platform::in_its_turn(&self.queue.queue) {
            return then();
        }
        self.queue.on_submitted_work_done(then);
        // Its word comes with a poll, and none may be asked for behind this.
        drop(Poll::asked_till(&self.polls, &self.device, self.queue.submitted_last()));
    }

    fn done_within(&self, limit: Duration, then: impl FnOnce(Result<(), String>) + Send + 'static) {
        self.done_waited(limit, move |done| then(done.map(|_| ())));
    }

    /// [`Self::done_then`], told how the wait went where the GPU finished
    /// ([`Waited`]): how long it stood in turn on the engine's thread
    /// before its poll was asked, and how long the poll stood in the driver
    /// till the GPU had finished all that was submitted before it.
    ///
    /// Asked among bodies that go in one submit ([`Self::together`]), it is
    /// told of that one: what the bodies before it left encoded stays open
    /// for those to come.
    fn done_waited(&self, limit: Duration, then: impl FnOnce(Result<Waited, String>) + Send + 'static) {
        self.done_asked(limit, true, then);
    }

    /// [`Self::done_waited`] — but not `together`, sent to the GPU at once
    /// whatever is to come: its caller stands till it is told, and hands
    /// over nothing meanwhile.
    fn done_asked(
        &self,
        limit: Duration,
        together: bool,
        then: impl FnOnce(Result<Waited, String>) + Send + 'static,
    ) {
        let asked = Instant::now();
        // Set as the poll is asked, read as it is told — ⛔not a Told made
        // in the body: a body never run drops what it holds untold, and a
        // Told dropped tells its caller the device is gone ([`Told`]).
        let polled: Arc<OnceLock<(Duration, Instant)>> = Arc::default();
        let read = Arc::clone(&polled);
        let told = Told {
            then: Some(move |done: Result<(), String>| {
                then(done.map(|()| match read.get() {
                    Some(&(queued, from)) => Waited { queued, polled: from.elapsed() },
                    None => Waited { queued: asked.elapsed(), polled: Duration::ZERO },
                }))
            }),
            refusals: self.refusals.clone(),
        };
        let (asker, refused) = (std::thread::current().id(), self.posted_refused.clone());
        let (polls, device, tells) = (self.polls.clone(), self.device.clone(), self.tells.clone());
        let (queue, said) = (self.queue.clone(), self.thread.said_as_one.clone());
        self.thread.posts(move || {
            // 🚨WHAT A BODY REFUSED IS TOLD BEHIND THE POLL, AS A WAIT TELLS
            // A REFUSAL (board flaky-tests, 브러시/렌더링 2026-12-09): on a
            // device destroyed before anything heard it, a body fails on
            // what the device no longer makes — a frame shot's staging
            // buffer, invalid —, and only a poll hears the loss
            // ([`Refusals`]). ↩️Told at once, the failure reached the app as
            // a refusal of an engine that stands, and a shot to be shot
            // again on the next engine (lib/src/ui/frame_shots.dart) was
            // thrown instead, by turns.
            let refused = refused.taken(asker);
            let ask: AsksOfIt = Box::new(move |till| {
                let _ = polled.set((asked.elapsed(), Instant::now()));
                told.once_polled(&tells, Poll::asked_till(&polls, &device, till), limit, refused);
            });
            let ask = match together && said.load(Ordering::Acquire) > 0 {
                true => queue.asked_of_the_open(ask),
                false => Some(ask),
            };
            // What was submitted by now, in turn — and nothing after: what
            // the bodies before it left encoded among it.
            if let Some(ask) = ask {
                queue.flush_open();
                ask(queue.submitted_last());
            }
        });
    }

    /// `buffer`'s bytes, mapped once the GPU is done with all that was
    /// submitted.
    fn mapped(&self, buffer: &wgpu::Buffer) -> Option<Vec<u8>> {
        let mut bytes = vec![0; buffer.size() as usize];
        self.mapped_into(buffer, &mut bytes)?;
        Some(bytes)
    }

    /// `buffer`'s bytes — one the CPU maps, as long as `into` — copied into
    /// `into`, mapped once the GPU is done with all that was submitted.
    pub(crate) fn mapped_into(&self, buffer: &wgpu::Buffer, into: &mut [u8]) -> Option<()> {
        self.map(buffer)?;
        match buffer.get_mapped_range(..) {
            Ok(view) => {
                into.copy_from_slice(&view);
                Some(())
            }
            Err(error) => fail(format!("get_mapped_range: {error}")),
        }
    }
}

thread_local! {
    /// How many waits for the GPU this thread has made
    /// ([`gpu_engine_waits_here`]).
    static WAITED_HERE: Cell<u64> = const { Cell::new(0) };
    /// Which of an engine's threads this one is, by the number of the
    /// [`EngineThread`] it works for — [`NO_ENGINE`] on a caller's.
    static WORKS_FOR: Cell<u64> = const { Cell::new(NO_ENGINE) };
    /// How many times this thread has taken a device in hand
    /// ([`gpu_engine_device_entered_here`]) — on a thread of an engine's,
    /// a count no one asks for.
    static ENTERED_HERE: Cell<u64> = const { Cell::new(0) };
    /// Where this thread, an engine's, is with its turn at that engine's
    /// jobs ([`Turn`]) — on a caller's thread, a word no one asks for.
    static TURN: Cell<Turn> = const { Cell::new(Turn::Held) };
    /// Whether the job this thread, an engine's, is in was handed it
    /// unwaited ([`EngineThread::posts`]): it keeps its turn through a
    /// compile ([`EngineThread::stands_aside`]).
    static POSTED: Cell<bool> = const { Cell::new(false) };
    /// How long this thread, an engine's, has waited for its turn back
    /// once what it stood aside for was done
    /// ([`EngineThread::stands_aside`]) — the jobs on the turn meanwhile
    /// ([`OwnClock`]).
    static TURN_AWAITED: Cell<Duration> = const { Cell::new(Duration::ZERO) };
    /// What the GPU took of the submits made on this thread, where a
    /// body's GPU clock runs here ([`GpuClock`]).
    static GPU_CLOCKED: RefCell<Option<Arc<GpuTime>>> = const { RefCell::new(None) };
    /// What the bodies this thread handed over unwaited counted as they
    /// ran ([`Engine::posted`]), added as each ends — its own counts' share
    /// of theirs, which [`gpu_engine_waits_here`] and
    /// `gpu_engine_kernels_built_here` answer with.
    static POSTED_HERE: Arc<PostedCounts> = Arc::default();
    /// How many of the engine's locks this thread holds, which no wait is
    /// held through ([`NoWaitHeld`]).
    #[cfg(test)]
    static LOCKS_HELD: Cell<u32> = const { Cell::new(0) };
}

/// One of the engine's locks held on this thread ([`EngineThread`]'s 「No
/// lock of the engine's is held through a wait」): counted while it lives,
/// where a test runs, and a wait that finds one held there fails at once
/// ([`no_lock_held`]) — two bodies that would stand each other off only
/// now and then, each holding what the other waits for, fail every time.
/// 🔬Card the-engine-lib-tests-crashed-once-with-an-access-violation
/// (브러시/렌더링 12-15 21:10, cdb): the crate's composite tests stood 26
/// minutes on the main PC, holding the landing line — a test's read of a
/// kept picture held the pictures' books through its map's wait, stood
/// aside there, and the body that took the turn asked for the books; the
/// first could go on only with the turn back (12-09). The read was the
/// tests' alone, which the law's reading at every wait (12-09) passed by.
pub(crate) struct NoWaitHeld(());

impl NoWaitHeld {
    pub(crate) fn now() -> Self {
        #[cfg(test)]
        LOCKS_HELD.with(|held| held.set(held.get() + 1));
        Self(())
    }
}

impl Drop for NoWaitHeld {
    fn drop(&mut self) {
        #[cfg(test)]
        LOCKS_HELD.with(|held| held.set(held.get() - 1));
    }
}

/// Fails where this thread holds one of the engine's locks ([`NoWaitHeld`])
/// as it waits for the engine's thread or the GPU — where a test runs. Not
/// for the pages' thread ([`Engine::on_pages_thread`]): what runs there
/// takes none of them, and a pool's books are held through it by design.
fn no_lock_held() {
    #[cfg(test)]
    assert_eq!(LOCKS_HELD.get(), 0, "a lock of the engine's is held through a wait");
}

/// A body's own clock: the time since it was started, less what its
/// thread waited meanwhile for its turn back once what it stood aside for
/// was done ([`EngineThread::stands_aside`]) — the jobs on the turn then
/// are not the body's. Started outside a job of the engine's, or in one
/// that keeps its turn, it is the wall's. Read on the thread it was started
/// on, where that wait is counted ([`TURN_AWAITED`]): it is not `Send`.
///
/// 🚨THE DEVICE'S PACE IS MEASURED BY IT WHERE THE DEVICE HAS NO CLOCK
/// (🗣️브러시/렌더링 2026-12-09 08:00, ⓒ on the card
/// gpu-engine-done-and-screen-tests-flicker-under-load): a body goes on
/// only with its turn back from that day, and the pace's probe
/// (kernels/plugin/pace.rs) waits for the GPU thirty-odd times a measure,
/// in a body that stands aside where the effect chains are made ready —
/// under load the wall around its runs held the jobs on the turn at each
/// wait. The pace is measured once an engine and kept, so a probe taken
/// slow left the session's plug-in and lens-blur chunks small to its end.
/// ↩️By it alone till 2026-12-18: its waits wait out all the GPU was
/// handed, others' work ahead of the probe's and behind it — the pace is
/// read by the GPU's own clock where the device has one ([`GpuClock`]).
pub(crate) struct OwnClock {
    started: Instant,
    awaited: Duration,
    here: std::marker::PhantomData<*const ()>,
}

impl OwnClock {
    /// Started now, on the calling thread.
    pub(crate) fn start() -> Self {
        let (started, awaited) = (Instant::now(), TURN_AWAITED.get());
        Self { started, awaited, here: std::marker::PhantomData }
    }

    /// The time since it was started, less what this thread waited for its
    /// turn back meanwhile.
    pub(crate) fn elapsed(&self) -> Duration {
        let awaited = TURN_AWAITED.get() - self.awaited;
        self.started.elapsed().saturating_sub(awaited)
    }
}

/// A body's GPU clock: what the GPU took of the submits its thread made
/// since it was started, each stamped on the GPU before its own work and
/// after it ([`Clock`]) — what the bodies before left encoded runs ahead
/// of the first stamp ([`Queue::submit_by`]), what they left is submitted
/// told to no clock ([`Queue::flush_open`]), and the body encodes on no
/// encoder of theirs ([`Encoding::by`]). So the work its waits wait out,
/// handed to the GPU ahead of its own or behind it, is not its own. None
/// where the device has no clock. Read on the thread it was started on,
/// where its submits are made: it is not `Send`.
///
/// 🔬THE DEVICE'S PACE IS MEASURED BY IT (kernels/plugin/pace.rs, card
/// a-plugin-render-makes-its-buffers-anew-each-time 2026-12-18): Surface
/// Pro 11, release, the probe's pixel beside bursts of another caller's
/// work handed unwaited (768 MB cleared every 30–120 ms), eight measures:
/// 1.4–22.7 ps by the body's own clock ([`OwnClock`]), 0.715–0.735 by
/// this one — 0.714–0.771 alone. Six runs of the app with the measuring
/// scene had read 0.55–0.99 ps by the body's, a seventh some three times
/// that: its band's plug-in renders cut 92 chunks each, the others 22–31.
/// ⚠️Beside work handed steadily (64 MB cleared every 6 ms) both read the
/// probe a third slower, 0.94–1.19 ps: the GPU's own work went slower so.
pub(crate) struct GpuClock {
    time: Arc<GpuTime>,
    /// What each of its submits' stamps read, as it is told
    /// ([`GpuTime::told`]).
    told: mpsc::Receiver<Option<Duration>>,
    /// The clock it was started inside of, on again once it is read.
    outer: Option<Arc<GpuTime>>,
    here: std::marker::PhantomData<*const ()>,
}

impl GpuClock {
    /// Started now, on the calling thread — none where `engine`'s device
    /// has no clock.
    pub(crate) fn start(engine: &Engine) -> Option<Self> {
        engine.queue.clock.as_ref()?;
        let (tell, told) = mpsc::channel();
        let time = Arc::new(GpuTime { stamped: AtomicUsize::new(0), tell });
        let outer = GPU_CLOCKED.with(|clocked| clocked.replace(Some(time.clone())));
        Some(Self { time, told, outer, here: std::marker::PhantomData })
    }

    /// What the GPU took of the submits made here since it was started,
    /// once their stamps are read — waited for where some are not yet;
    /// none where one could not be read (the last error says why).
    ///
    /// ⚠️Past the wait each is waited for till it is told, as a read's map
    /// is ([`answered`]): whichever thread polls the device next takes up
    /// what the GPU is through with and tells it after, so a poll of another
    /// caller's may have them in hand still as this body's comes back.
    /// ↩️One look after the wait, till 2026-12-19, took them for unread.
    pub(crate) fn elapsed(self, engine: &Engine) -> Option<Duration> {
        let mut took = Duration::ZERO;
        let mut waited = false;
        for _ in 0..self.time.stamped.load(Ordering::Acquire) {
            let told = match self.told.try_recv() {
                Ok(told) => told,
                Err(_) => {
                    if !waited {
                        engine.wait()?;
                        waited = true;
                    }
                    self.told.recv_timeout(engine.gpu_limit).ok().flatten()
                }
            };
            let Some(told) = told else {
                return fail("the GPU's clock went unread for a submit of the body's");
            };
            took += told;
        }
        Some(took)
    }
}

impl Drop for GpuClock {
    fn drop(&mut self) {
        let outer = self.outer.take();
        GPU_CLOCKED.with(|clocked| clocked.replace(outer));
    }
}

/// What the GPU took of a body's submits, told as their stamps are read
/// ([`GpuClock`]).
struct GpuTime {
    /// Its submits stamped: each is told of once.
    stamped: AtomicUsize,
    tell: mpsc::Sender<Option<Duration>>,
}

impl GpuTime {
    /// A submit of its body's stamped, to be told of ([`Self::told`]).
    fn stamped(&self) {
        self.stamped.fetch_add(1, Ordering::AcqRel);
    }

    /// What the GPU took of a submit stamped — none where its stamps
    /// could not be read. Nothing where the body asks no more.
    fn told(&self, took: Option<Duration>) {
        let _ = self.tell.send(took);
    }
}

/// What a caller's bodies handed over unwaited counted on the engine's
/// thread ([`POSTED_HERE`]): the waits for the GPU they made
/// ([`WAITED_HERE`]) and the kernels whose compile they waited for
/// (`BUILT_HERE`).
#[derive(Default)]
struct PostedCounts {
    waited: AtomicU64,
    built: AtomicU64,
}

impl PostedCounts {
    fn add(&self, waited: u64, built: u64) {
        self.waited.fetch_add(waited, Ordering::Relaxed);
        self.built.fetch_add(built, Ordering::Relaxed);
    }
}

/// How many kernels the bodies the calling thread handed over unwaited
/// waited on a compile of, as far as they have run ([`POSTED_HERE`]).
pub(crate) fn built_by_posted_here() -> u64 {
    POSTED_HERE.with(|counted| counted.built.load(Ordering::Relaxed))
}

/// What [`WORKS_FOR`] holds on a thread that is none of an engine's.
const NO_ENGINE: u64 = 0;

/// The number the next [`EngineThread`] is known by.
static THREAD_NUMBERS: AtomicU64 = AtomicU64::new(NO_ENGINE + 1);

/// One more hand on a device, the calling thread's ([`Engine::device`]).
fn entered() {
    ENTERED_HERE.set(ENTERED_HERE.get() + 1);
}

/// What a caller's thread keeps for itself that a verb's body reads and
/// writes — its last error ([`fail`]), the waits it has made
/// ([`WAITED_HERE`]), the compiles it has waited for (`kernels::shared`,
/// `BUILT_HERE`) — taken off one thread and put on another: over to the
/// engine's with a body handed there, and back with what the body made of
/// them. So a body run there fails by its caller's last error and counts on
/// its caller's thread, as it did when it ran on it.
struct Callers {
    error: String,
    waited: u64,
    built: u64,
    /// The bytes the tests count a thread to hold of the heap
    /// (`testing::held`): what a body takes and gives back is its caller's,
    /// and what handing it over took is no one's — put last, over it.
    #[cfg(test)]
    held: isize,
}

impl Callers {
    /// The calling thread's, its last error taken from it.
    fn taken() -> Self {
        Self {
            error: take_last_error(),
            waited: WAITED_HERE.get(),
            built: built_here(),
            #[cfg(test)]
            held: crate::testing::held(),
        }
    }

    /// These, the calling thread's from here on.
    fn put(self) {
        put_last_error(self.error);
        WAITED_HERE.set(self.waited);
        put_built_here(self.built);
        #[cfg(test)]
        crate::testing::put_held(self.held);
    }
}

/// What one submit put on the GPU, as whoever waits for it names it.
#[derive(Clone)]
pub(crate) struct Submission {
    index: wgpu::SubmissionIndex,
    /// Where the GPU says it is through with it ([`platform::signalled`]).
    signal: Option<platform::Signal>,
}

/// Polls `device` till the GPU has finished submission `till` and all
/// before it — everything submitted, where none is named — as long as that
/// takes, or says wgpu's own word why not. ⚠️In the driver that long, so on
/// the engine's thread for polls and no other ([`EngineThread`]).
///
/// 🚨⛔NO LIMIT OF wgpu's OWN — the limit is who waits it out's
/// ([`Poll::within`]). A poll that gives up reads how far the GPU has got
/// and then asks the queue what is left of it; a submit on the bodies'
/// thread that sees the rest done between the two leaves the queue empty
/// behind a number that says it is not, and wgpu panics there (wgpu-core
/// 30.0.1, `Device::maintain`: 「If the queue is empty, the current
/// submission index (0) should be at least the wait submission index
/// (1)」). 🔬2026-11-14, the limit inside the poll and the crate's tests
/// at once: the tests' engine lost its thread for polls under the waits
/// of no time of `a_wait_past_its_limit_…`, and 620 of 919 failed behind
/// it. A poll that comes back once the GPU is done reads a number at
/// least the one it waited for. ⚠️No test of behaviour goes red by a
/// limit put back here but by that race — a submit between two reads
/// inside wgpu — so `kernels/shared/one_poll.rs` reads the sources for
/// this line: the one poll of a device, and with no limit.
///
/// 🚨A SUBMIT REFUSED IS NUMBERED ALL THE SAME (wgpu 30.0.1: `Queue::submit`
/// answers an index for a submission the device refused — gone, a buffer
/// it names invalid — and a wait that names it fails by
/// `WrongSubmissionIndex`): what went through before it is all a done
/// asked behind it stands for, so it waits for all that went through, and
/// the device's own word is told. 🔬브러시/렌더링 2026-12-02: told
/// 「Tried to wait using a submission index (14) …」 instead, three of the
/// app's tests of a device gone failed (a_vector_layer_whose_device_goes_…,
/// a_frame_shot_is_shot_again_on_the_next_engine).
///
/// 🚨★★★WAITED OUT BY THE GPU'S OWN WORD FIRST (`signal`,
/// [`platform::signalled`]), AND WGPU ASKED ONCE IT IS THROUGH: a poll of
/// wgpu's that waits holds the device's `snatchable_lock` read all the
/// while (wgpu-core 30.0.1, `Device::poll_and_return_closures`), a present
/// takes it to write (`Queue::present`), and whoever comes to read it
/// behind that write — whatever makes a buffer, a texture, a submit —
/// stands behind the two (브러시/렌더링 2026-12-25, card the-line-stands-
/// within-ten-ms-of-the-pen: a step in one submit was asked for before it
/// was put up, and its present took what the submits saved).
fn polled(
    device: &wgpu::Device,
    signal: Option<&platform::Signal>,
    till: Option<wgpu::SubmissionIndex>,
) -> Result<(), String> {
    if let Some(signal) = signal {
        signal.waited_out();
    }
    let wait = |submission_index: Option<wgpu::SubmissionIndex>| {
        device.poll(wgpu::PollType::Wait { submission_index, timeout: None })
    };
    let polled = match wait(till) {
        Err(wgpu::PollError::WrongSubmissionIndex(..)) => wait(None),
        polled => polled,
    };
    polled.map(|_| ()).map_err(|error| format!("poll: {error}"))
}

/// What `asked` answers, asked on a thread of its own and waited for till
/// `limit` — past that, why not, the thread left to end as `asked` does.
///
/// 🚨THE DRIVER OPENS A DEVICE WITHIN [`open_limit`] OR THE OPEN FAILS BY
/// NAME (card the-ui-isolate-still-waits-for-the-gpu-in-places, 관제
/// 2026-11-25 11:2x: 「같은 한도 · 같은 보고로」) — the wait for the GPU's
/// law ([`Poll::within`]: 「멈춘 화면보다 이름 있는 실패」, 관제 2026-11-08).
/// ⚠️The wait is the driver's own call, not the future's: wgpu 30.0.1 opens
/// the device inside `Adapter::request_device` and hands back a future that
/// is ready already (backend/wgpu_core.rs, `request_device` — `ready(..)`),
/// so a `block_on` of it never waits, and a driver that never answers
/// holds the call itself. ↩️Till 2026-11-25 that call was the opener's,
/// with no end.
pub(crate) fn answered_within<T: Send + 'static>(
    limit: Duration,
    asked: impl FnOnce() -> T + Send + 'static,
) -> Result<T, String> {
    let (answer, answered) = mpsc::sync_channel(1);
    std::thread::Builder::new()
        .name("gpu_engine asking".into())
        .spawn(move || {
            let _ = answer.send(asked());
        })
        .map_err(|error| format!("no thread to ask it on: {error}"))?;
    answered.recv_timeout(limit).map_err(|error| match error {
        mpsc::RecvTimeoutError::Timeout => format!("no answer within {limit:?}"),
        mpsc::RecvTimeoutError::Disconnected => "the call panicked".to_owned(),
    })
}

/// A poll under way on the engine's thread for polls ([`Engine::poll`]):
/// what a wait waits out, outside the driver.
struct Poll {
    asked: Instant,
    /// What answers how it ended — or why nothing will, that thread gone
    /// before it was asked.
    answer: Result<mpsc::Receiver<Result<(), String>>, String>,
}

impl Poll {
    /// Asks `polls` — an engine's thread for polls — to stay in the driver
    /// till the GPU has finished everything submitted on `device`
    /// ([`Engine::poll`]).
    fn asked_of(polls: &EngineThread, device: &wgpu::Device, queue: &Queue) -> Self {
        let (device, queue) = (device.clone(), queue.clone());
        Self::asked(polls, move || {
            let last = queue.submitted_last();
            polled(&device, last.as_ref().and_then(|last| last.signal.as_ref()), None)
        })
    }

    /// [`Poll::asked_of`], till the GPU has finished submission `till`
    /// and all before it — everything submitted, where none is named.
    fn asked_till(polls: &EngineThread, device: &wgpu::Device, till: Option<Submission>) -> Self {
        let device = device.clone();
        Self::asked(polls, move || {
            let (index, signal) = till.map(|till| (till.index, till.signal)).unzip();
            polled(&device, signal.flatten().as_ref(), index)
        })
    }

    /// Asks `polls` for `poll` ([`polled`]).
    fn asked(polls: &EngineThread, poll: impl FnOnce() -> Result<(), String> + Send + 'static) -> Self {
        let answer = polls.asked(Location::caller(), poll).ok_or_else(last_error);
        Self { asked: Instant::now(), answer }
    }

    /// Waits for it — till [`WAIT_LIMIT`], and no longer — and for nothing
    /// else of a wait's: no failure named, and no refusal told, which the
    /// next wait is to fail by. A test's
    /// ([`Engine::through_with_all_submitted`]).
    #[cfg(test)]
    fn through(self) {
        if let Ok(answer) = self.answer {
            let _ = answer.recv_timeout(WAIT_LIMIT);
        }
    }

    /// Waits for it till `limit` from when it was asked, and fails by name
    /// past that — the poll in the driver still, and whoever asks next
    /// behind it —, by wgpu's word where it ended on one, and by what the
    /// device refused meanwhile (`refusals`).
    fn within(self, limit: Duration, refusals: &Refusals) -> Option<()> {
        let left = limit.saturating_sub(self.asked.elapsed());
        let ended = match self.answer.map(|answer| answer.recv_timeout(left)) {
            Ok(Ok(polled)) => {
                polled.map_or_else(fail, Some)?;
                return refusals.told();
            }
            Ok(Err(mpsc::RecvTimeoutError::Timeout)) => return refusals.past(limit),
            Ok(Err(mpsc::RecvTimeoutError::Disconnected)) => {
                format!("the engine's thread never answered: {}", mpsc::RecvError)
            }
            Err(gone) => gone,
        };
        // The thread ended under a panic of wgpu's own — a poll's error is
        // fatal to it (wgpu's `Device::poll`), a device lost under the
        // poll among them — or was gone before the poll was asked for. No
        // wait comes back from this engine again.
        refusals.lose(ended.clone());
        fail(ended)
    }
}

/// What answers whether a buffer asked to be mapped was ([`asked_to_map`]).
type Mapping = mpsc::Receiver<Result<(), wgpu::BufferAsyncError>>;

/// Asks that `buffer` — one the CPU maps — be mapped for reading: it is
/// inside a poll that comes once the GPU is done with it ([`answered`]).
fn asked_to_map(buffer: &wgpu::Buffer) -> Mapping {
    let (sender, receiver) = mpsc::channel();
    buffer.map_async(wgpu::MapMode::Read, .., move |result| {
        let _ = sender.send(result);
    });
    receiver
}

/// Whether the buffer `mapping` was asked of is mapped, after the poll
/// that waited for the GPU.
fn answered(mapping: &Mapping) -> Option<()> {
    match mapping.recv() {
        Ok(Ok(())) => Some(()),
        Ok(Err(error)) => fail(format!("map_async: {error}")),
        Err(error) => fail(format!("map_async never answered: {error}")),
    }
}

/// Why each wait no caller stayed for failed ([`gpu_engine_done_then`]),
/// by the number its caller knows it by — kept till that caller asks.
#[derive(Clone, Default)]
struct Ended(Arc<Mutex<HashMap<u64, String>>>);

impl Ended {
    fn kept(&self) -> std::sync::MutexGuard<'_, HashMap<u64, String>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// How a wait for the GPU went where it finished ([`Engine::done_waited`]):
/// how long it stood in turn on the engine's thread behind the bodies
/// handed there before it, and how long its poll stood in the driver till
/// the GPU had finished all that was submitted before it — of any
/// caller's.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Waited {
    pub(crate) queued: Duration,
    pub(crate) polled: Duration,
}

/// How each wait that finished went ([`Waited`], [`gpu_engine_done_then`]),
/// by the number its caller knows it by — kept till that caller takes it
/// ([`gpu_engine_done_waited`]).
#[derive(Clone, Default)]
struct WaitsWent(Arc<Mutex<HashMap<u64, Waited>>>);

impl WaitsWent {
    fn kept(&self) -> std::sync::MutexGuard<'_, HashMap<u64, Waited>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Who is told how a wait ended that its caller did not stay for
/// ([`Engine::done_then`]) — once, whatever becomes of the wait. Dropped
/// untold, the thread that was to wait in its caller's stead ended under
/// the wait or was gone before it: the device is gone, as for a wait whose
/// poll never came back ([`Poll::within`]), and that is what is told.
struct Told<Then: FnOnce(Result<(), String>)> {
    then: Option<Then>,
    refusals: Refusals,
}

impl<Then: FnOnce(Result<(), String>)> Told<Then> {
    fn tell(mut self, ended: Result<(), String>) {
        if let Some(then) = self.then.take() {
            then(ended);
        }
    }

    /// Told on `tells` — an engine's thread for waits no caller stays for
    /// — once `poll` ends, as a wait fails by it, at `limit` among them
    /// ([`Poll::within`]); where the wait does not, by `refused`, what a
    /// body handed over unwaited refused ([`Engine::done_waited`]).
    fn once_polled(self, tells: &EngineThread, poll: Poll, limit: Duration, refused: Option<String>)
    where
        Then: Send + 'static,
    {
        tells.post(move || {
            let done = poll.within(limit, &self.refusals).ok_or_else(last_error);
            self.tell(done.and_then(|()| match refused {
                Some(why) => Err(format!("a body handed over unwaited failed: {why}")),
                None => Ok(()),
            }));
        });
    }
}

impl<Then: FnOnce(Result<(), String>)> Drop for Told<Then> {
    fn drop(&mut self) {
        if let Some(then) = self.then.take() {
            self.refusals.lose("the engine's thread ended under a wait".into());
            let _gone: Option<()> = self.refusals.told();
            then(Err(last_error()));
        }
    }
}

/// What the engine asks of an adapter that gives `most` — or nothing,
/// where that is too little for the kernels ([`short`]).
///
/// The defaults, no more of any than the adapter gives, but with the most
/// it gives of the three limits a pool's pages are bounded by: storage
/// buffers a stage, the size of one binding, the size of one buffer. That
/// is 1a's ④ (브러시/렌더링, gpu-canonical-store 2026-11-05 13:19), which
/// names these three. The composite reads `device.limits()`, and a bigger
/// limit only means fewer passes, never other bytes (its tests pin every
/// page count). And the most it gives of what one group of a plugin's may
/// be — how many invocations, how many of them across and down, how many
/// bytes they share: 🗣️an-endless-plugin-stalls-the-app-Q16 (유저
/// 2026-11-10), 「기기 최대까지 열고 얼마나 쓸지는 만드는 사람이 고른다」. A plugin
/// that asks for more than its device gives is refused as it opens
/// (`Plugin::open`).
///
/// ↩️Till 2026-11-22 the rest were the defaults whatever the adapter gave,
/// and wgpu refused the open on one that gave less of any — of one no
/// kernel comes near, too: 🔬the Android emulator's software Vulkan
/// (SwiftShader, 2026-11-22) gives a uniform binding 16384 bytes against
/// the default's 65536, the biggest the engine binds is 88, and the canvas
/// never opened there. What the kernels cannot do with less of is
/// [`used`]'s to say, not the defaults' (관제 2026-11-22 17:56,
/// the-user-travels-ten-days-from-11-21: 「엔진이 실제로 쓰는 만큼만 묻게」).
fn asked(most: &wgpu::Limits) -> Option<wgpu::Limits> {
    let too_little = short(most);
    if !too_little.is_empty() {
        let named = too_little.join(", ");
        return fail(format!("the adapter gives the kernels too little: {named}"));
    }
    Some(wgpu::Limits {
        max_storage_buffers_per_shader_stage: most.max_storage_buffers_per_shader_stage,
        max_storage_buffer_binding_size: most.max_storage_buffer_binding_size,
        max_buffer_size: most.max_buffer_size,
        max_compute_invocations_per_workgroup: most.max_compute_invocations_per_workgroup,
        max_compute_workgroup_size_x: most.max_compute_workgroup_size_x,
        max_compute_workgroup_size_y: most.max_compute_workgroup_size_y,
        max_compute_workgroup_storage_size: most.max_compute_workgroup_storage_size,
        max_non_sampler_bindings: VIEWS.min(most.max_non_sampler_bindings),
        ..wgpu::Limits::default().or_worse_values_from(most)
    })
}

/// Every limit an adapter that gives `most` gives the kernels too little
/// of ([`used`]), each by its name with what it gives of what they use —
/// all of them at once: wgpu's own refusal of an open names one of however
/// many, the last it checked (wgpu-core 30, `request_device`).
fn short(most: &wgpu::Limits) -> Vec<String> {
    let mut short = Vec::new();
    used(most.clone()).check_limits_with_fail_fn(most, false, |name, uses, gives| {
        short.push(format!("{name} {gives} of {uses}"));
    });
    short
}

/// `rest`, but of the limits the kernels' own sources fix only what the
/// kernel that uses most of each does, whatever the device (🔬every shader
/// read, 2026-11-22: 68 files' 72 entry points and the plugins' prelude):
/// - one bind group, and in it a stage binds two uniform buffers (a blur
///   effect's held words and its pass's: held.wgsl with its own) — 104 bytes
///   the biggest, the lens gather's (gather.wgsl, since a chunk of its band
///   is a submit of its own and names its first column — 2026-11-22), the
///   composite's pass and the cel pixel verbs' 84 —, one storage texture
///   and one sampled one (the timeline's grid and wave), and one sampler
///   (the screen's draws from a sheet, composite/drawn.wgsl — WebGPU's
///   least is 16, so no device the app opened is refused for it);
/// - a workgroup 256 across (the fold, the write, the Gaussian), 256 down
///   and one deep, of 256 invocations — the engine's own go 16 down —
///   sharing 16384 bytes (the Gaussian's window, gaussian.wgsl): what a
///   plugin may count on wherever it is opened (`fx_wgsl::EVERY_DEVICE`),
///   and may ask past ([`asked`]).
///
/// The storage buffers a stage binds are not among them: a kernel takes its
/// pages from what the device gives past its own (pages.rs), and the tests'
/// device gives all its adapter does, as the app's ([`asked`]). Four a
/// stage is the least any kernel runs on — the flood's round and the
/// colour mix bind four of their own, a paged kernel three and a page.
///
/// [`asked`] refuses an adapter that gives less of one of these, and the
/// tests' device asks no more of them ([`Engine::open_first`]) — which is
/// what holds each number to the kernels. ⚠️A kernel that comes to use
/// more is refused in its own test, by wgpu and by the limit's name, and
/// the number goes up here with it: one more device the app does not open
/// on, so it is the kernel's to weigh first. ⛔But the shared bytes: wgpu
/// 30 holds no shader to that limit, and the number stands by
/// gaussian.wgsl's own ⛔ (a window of the least a device gives).
fn used(rest: wgpu::Limits) -> wgpu::Limits {
    wgpu::Limits {
        max_bind_groups: 1,
        max_uniform_buffers_per_shader_stage: 2,
        // compound.wgsl's levels: every API gives 16384 and more.
        max_uniform_buffer_binding_size: 192,
        max_storage_textures_per_shader_stage: 1,
        max_sampled_textures_per_shader_stage: 1,
        max_samplers_per_shader_stage: 1,
        max_compute_workgroup_size_x: 256,
        max_compute_workgroup_size_y: 256,
        max_compute_workgroup_size_z: 1,
        max_compute_invocations_per_workgroup: 256,
        max_compute_workgroup_storage_size: 16384,
        ..rest
    }
}

/// A texture of the engine's own that a compute pass stores to, the grid
/// screen's pass draws on ([`crate::platform::SURFACE_USES`]), and a copy or
/// a pass reads (`kernels/export/shot.rs`) — shared with nothing.
pub(crate) fn storage_texture(
    device: &wgpu::Device,
    width: u32,
    height: u32,
    format: wgpu::TextureFormat,
) -> wgpu::Texture {
    device.create_texture(&wgpu::TextureDescriptor {
        label: Some("storage"),
        size: wgpu::Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: crate::platform::SURFACE_USES.union(wgpu::TextureUsages::TEXTURE_BINDING),
        view_formats: &[],
    })
}

/// The engine `open` makes, made on a thread of the engine's while the
/// caller waits ([`EngineThread`]) — its failure, if it fails, the caller's
/// last error.
fn opened(open: impl FnOnce() -> Option<Engine> + Send + 'static) -> *mut Engine {
    let made = EngineThread::start("an opening")
        .and_then(|thread| thread.run(move || open().ok_or_else(last_error)))
        .and_then(|opened| opened.map_or_else(fail, Some));
    made.map_or(std::ptr::null_mut(), Engine::boxed)
}

/// Work for an [`EngineThread`], and where it was handed over.
struct Job {
    by: &'static Location<'static>,
    work: Box<dyn FnOnce() + Send>,
}

/// A job a thread took and is not through with ([`Turns::received`]).
struct UnderWay {
    number: u64,
    by: &'static Location<'static>,
    since: Instant,
}

impl std::fmt::Display for UnderWay {
    fn fmt(&self, into: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(into, "from {} for {:.1?}", self.by, self.since.elapsed())
    }
}

/// Where a job a caller waits for stands ([`EngineThread::run_lent_within`]):
/// handed, not yet begun.
const LENT: u8 = 0;
/// Begun by the thread it was handed to: its caller stays for it.
const BEGUN: u8 = 1;
/// Taken back by its caller before it began: run nowhere.
const TAKEN_BACK: u8 = 2;

/// What a verb's body answers where its engine took no step while it
/// waited the limit ([`EngineThread::run_lent_within`]): the verb's
/// failure — null, -1, false, none, nothing —, its last error naming why.
pub(crate) trait Unanswered {
    fn unanswered() -> Self;
}

impl Unanswered for () {
    fn unanswered() {}
}

impl Unanswered for bool {
    fn unanswered() -> Self {
        false
    }
}

impl<T> Unanswered for Option<T> {
    fn unanswered() -> Self {
        None
    }
}

impl<T> Unanswered for *mut T {
    fn unanswered() -> Self {
        std::ptr::null_mut()
    }
}

impl<T> Unanswered for *const T {
    fn unanswered() -> Self {
        std::ptr::null()
    }
}

macro_rules! unanswered_as_minus_one {
    ($($each:ty),*) => {$(
        impl Unanswered for $each {
            fn unanswered() -> Self {
                -1
            }
        }
    )*};
}
unanswered_as_minus_one!(i32, i64, isize);

/// What the tests' bodies answer that no verb does: a body not taken in
/// time fails its test where it was asked.
#[cfg(test)]
macro_rules! unanswered_in_a_test {
    ($($each:ty),*) => {$(
        impl Unanswered for $each {
            fn unanswered() -> Self {
                panic!("{}", crate::testing::last_error())
            }
        }
    )*};
}
#[cfg(test)]
unanswered_in_a_test!(u64, std::thread::ThreadId);

/// A thread of the engine's, where what is handed to [`EngineThread::run`]
/// enters the driver while its caller waits outside it, till no engine is
/// left to hand it anything.
///
/// 🚨★★THE CALLER'S THREAD NEVER OPENS A DEVICE, WAITS ON ONE OR SUBMITS TO
/// ONE (an-engine-setup-hangs-in-a-batch, 2026-11-08): the caller is a Dart
/// isolate's, and the Dart VM's sampling profiler — on in every
/// `flutter test` (flutter_tools `flutter_tester_device.dart`,
/// `--enable-dart-profiling`) and every debug run — walks that thread's
/// stack from a thread of its own. While that thread was inside the NVIDIA
/// driver, wgpu trying a device on each adapter, the walk read its stack
/// below what was committed and the process died — 0xC0000005 or
/// 0x80000001, no WER report: 17 of 1368 `flutter test` files eighteen at
/// once on the main PC's RTX 4080, every one in the adapters' enumeration
/// (the Surface's setUpAll `did not complete` is the same death). The
/// profiler walks the isolate's thread, so the driver runs on this one.
///
/// A wait stays in the driver as long as the GPU takes. 🔬Flip lane ⓓ
/// (2026-11-09) put a read back in every save, park and cooling: eight
/// `flutter test` files at once lost one at its first read, three runs of
/// three, each passing alone. A submit is the same death, 🔬four of the
/// four caught at the fault over two runs of 356 files eighteen at once
/// (2026-11-09), each in `gpu_engine_pool_store`'s submit, inside
/// `nvwgf2umx.dll`, `rbp` holding no frame 7–25 KB below the commit floor
/// and the walk reading exactly it — and none in two runs more with the
/// submit moved here. A thread made for each wait took 50–60 µs on the main
/// PC against 1 µs handed to this one, and the screen waits every frame.
/// Each job brings what it works on, so none is kept between them.
///
/// 🔬A kernel's compile runs here too, though none has been seen to die in
/// one: it goes deeper than a submit (관제, 2026-11-09). The frames the walk
/// faulted on lay 41 and 65 KB below `rsp`, so a call that never writes
/// that far has no such frame. Measured with the stack painted around every
/// call, a release build, the 28 `flutter test` files that call the engine,
/// on the main PC's RTX 4080 — bytes below the caller at the deepest, and
/// how many calls passed 40 KiB:
///
/// | call | calls | deepest | past 40 KiB |
/// |---|---|---|---|
/// | `create_compute_pipeline` | 95 | 91,935 | 64 |
/// | submit | 1,630 | 78,606 | 1,294 |
/// | `create_shader_module` | 102 | 34,590 | 0 |
/// | `finish` | 1,630 | 26,406 | 0 |
/// | `create_buffer` | 2,493 | 24,711 | 0 |
/// | `create_texture` | 5 | 19,359 | 0 |
/// | `write_buffer` | 5 | 15,903 | 0 |
/// | `create_command_encoder` | 1,630 | 15,223 | 0 |
/// | `create_bind_group` | 1,028 | 8,271 | 0 |
/// | `create_view` | 172 | 6,287 | 0 |
///
/// ↩️⛔The rest stayed on their caller's till 2026-11-14: alone on a thread
/// of 1 MiB, `write_buffer` of 4 MiB went 22,319 and `write_texture` of a
/// tile 17,371, and no call but these two has a frame the walk can fault
/// on.
///
/// 🚨★★AND IT TAKES NO DEVICE IN HAND AT ALL
/// (the-ui-thread-never-enters-the-driver, 2026-11-14). 🗣️유저 2026-11-13
/// (H57-Q1): 「C · 합성 전체를 엔진 스레드로 — 이게 가장 근본/구조적인
/// 해결같은데 맞나?」 · 「근본/구조적 해결을 원해. 작업이 크더라도」. The
/// stack was not the only cost of a caller's thread in the device:
/// 🔬Surface Pro 11, S5_BA cut 352 (캔버스 베이스, H57, 2026-11-13), every
/// pause of 33 ms and more as a frame was first filled — sixteen, the
/// longest 77 ms — was one buffer made on the UI thread, the allocator
/// making a 256 MiB block for it under its lock, 32–55 ms; and a block made
/// ahead on another thread held that lock against the UI's small buffers
/// all the same, as every dispatch makes some. So a verb's whole body runs
/// here ([`Engine::on_thread`]), and a hand on the device from a thread
/// that is none of the engine's is counted there ([`Engine::device`]).
///
/// ⏳One thread for every body, as every submit and wait was one thread's
/// already (브러시/렌더링, 2026-11-14, the user asleep — theirs to overturn):
/// what one isolate hands over and another reads after stays in order with
/// no word between the two. ⛔Not a thread to each isolate, and not the UI's
/// bodies alone — a worker isolate's thread is walked as the UI's is.
///
/// 🚨★★BUT NO BODY STANDS BEHIND A COMPILE ([`Self::stands_aside`]). A
/// compile is seconds on a slow device, and behind a body that waited for
/// one here every other isolate's verbs would stand — a stroke's behind a
/// save's — where its caller's thread alone stood till the bodies ran here
/// (🗣️관제 2026-11-14 01:21, the-ui-thread-never-enters-the-driver: 「길
/// 위의 일이 아직 안 된 커널을 만나 길이 컴파일 동안 서면, 전에는 부른
/// 스레드만 서던 것이 다른 아이솔레이트의 동사(획 · 재생)까지 선다 … 새
/// 멈춤을 만들고 다음 단계로 가지 않는다」); and the app compiles ahead
/// what a hand needs side by side (🗣️유저 2026-11-13,
/// the-wait-window-stands-seven-seconds-on-the-surface-Q1, 「나란히
/// 컴파일」 — `compileAppKernelsAhead`, seven verbs at once). So the thread
/// a body waits for a compile on leaves its turn at the jobs for one
/// handed behind it — taken by another of the engine's threads, made
/// where none is there ([`Turns`]; ↩️it ended with its body, and one was
/// made each time, till 2026-11-15) — and has it back once that wait is
/// done: two bodies are under way at once only while one of them waits —
/// for a compile, or, lent, for the GPU (🚨NOR BEHIND A BODY'S OWN WAIT,
/// below) — and the one that waits records nothing meanwhile
/// ([`Self::stands_aside`] has the red of 12-09: ↩️till then it went on
/// beside, as two callers' did on their own threads).
///
/// ⏳⛔Not the verbs that compile named one by one, each run on a thread
/// made for it (↩️weighed 2026-11-14, 브러시/렌더링 — the user's to
/// overturn): a kernel first asked for under any other verb — an effect
/// chain's, a surface format's pass, an export's read — was a compile here
/// all the same, held off by nothing but a count every test had to read.
///
/// ⚠️What this does not reach: a body that waits for a lock another holds
/// across its compile waits here, and the bodies behind it with it, till
/// that compile is through. So a cell a compile fills is made outside
/// its lock (`kernels::shared`, `kept_or_made`), and the composite's
/// passes lie behind locks nothing that compiles can reach
/// (`kernels/composite/passes.rs`).
///
/// ⚠️ALL OF THEM AT ONCE: a body left on its caller's thread, holding a
/// lock of the engine's as it hands its submit here, waits for a body here
/// that waits for that lock.
///
/// 🚨★★NOR BEHIND THE GPU (the-ui-thread-never-enters-the-driver, 1c,
/// 2026-11-14): a wait's poll is on a thread kept for polls
/// (`Engine::polls`), not on the one the bodies run on. A screen asks to
/// be told of every frame it draws (`ScreenTexture.present`,
/// [`Engine::done_then`]), and that poll stays in the driver as long as
/// the GPU takes over the frame: on the bodies' thread every verb asked
/// meanwhile — the next sample of a stroke, a free — stood behind it that
/// long, where its submit alone did till the bodies ran here. What lets a
/// body go on beside a poll (wgpu-core 30.0.1, read 2026-11-14): the poll
/// holds the device's snatch lock through its wait to read
/// (`Device::poll_and_return_closures`), as a submit and the making of a
/// thing take it; a `destroy` and a surface's `present` take it to write
/// — ⚠️so Android's present (`platform/android.rs`), the one such call a
/// body makes, stands behind a poll under way still: as it did while the
/// poll was a job of this thread, and not measured (🗣️관제 2026-11-14
/// 07:37: 「지금과 같다 · 재지 못했다」로 선언 옆에 적는다).
/// 🔬A body asked while such a wait was on its way, an engine of its own,
/// main PC (RTX 4080), a debug build beside the machine's test line,
/// 2026-11-14: back in 3.9–4.0 ms where the GPU took 3.8–3.9 ms over
/// sixteen copies of 64 MiB, and in 43–63 µs with the poll on the thread
/// for polls, the GPU taking 4.1–4.4 ms. ⚠️Not measured in the app: no
/// screen of a test without a window asks to be told (`_SurfaceTexture`
/// is given no `done`), and six strokes there put no such poll on this
/// thread at all.
///
/// ⏳Every poll on that one thread, a body's own wait among them
/// (브러시/렌더링, 2026-11-14, the user asleep — theirs to overturn): the
/// body waits either way, behind nothing it would not have waited for —
/// the GPU finishes what was submitted in its order — and the engine
/// waits in the driver in one place. ⛔Not a body's wait polled where the
/// body is: two polls at once, for a hand-over of some 50 µs saved.
/// And no poll gives up by a limit of wgpu's own (`polled` has what one
/// did beside a submit): a wait is waited out outside the driver — by
/// the body that asked, or, where no caller stays, by a thread kept to
/// tell of it (`Engine::tells`) — and fails by name at its limit there
/// (🗣️관제 2026-11-08: 「멈춘 화면보다 이름 있는 실패」).
///
/// 🚨★★NOR BEHIND A BODY'S OWN WAIT
/// (the-ui-thread-never-enters-the-driver, 2026-11-15). ↩️「The body waits
/// either way」, above, counted the body that waits and not the bodies
/// behind it: lent, it kept this thread through its wait, and every verb
/// asked meanwhile stood behind the GPU with it, where its caller's
/// thread alone stood till the bodies ran here — what 🗣️관제 said of a
/// compile on the 14th (01:21, above), and of this on the 15th (13:52):
/// 「1c 가 폴을 폴 스레드로 옮긴 것의 남은 반쪽이다」. 🔬Main PC, S5_BA cut
/// 352, a stroke of 120 moves drawn as the band fills (k850–k853,
/// 2026-11-15): each `gpu_engine_stroke_land` of the UI's that waited
/// 300 µs and more for its turn — 9 to 18 of 121, 5.8–36.5 ms a stroke —
/// stood behind a `gpu_engine_stamp_picture_read` another thread had
/// lent, in its wait of 1.3–5.8 ms; none behind a body handed over
/// unwaited. So a body lent leaves the jobs at its wait as at a compile
/// ([`Engine::wait_within`], [`Self::stands_aside`]); one handed over
/// unwaited keeps its turn through it, as through a compile. 🔬With it,
/// the same stroke, before · after · before · after in one sitting (k901
/// – k904): what the UI's `gpu_engine_stroke_land` waited for its turn,
/// 33.1 · 47.7 ms a stroke → 4.4 · 4.2 ms, and of 300 µs and more 8 · 20
/// calls → none (0.3 ms the longest).
///
/// ⏳⛔Not the verbs that read named one by one, each cut into a body
/// that stages, a wait on its caller's thread and a body that copies
/// (↩️weighed 2026-11-15, 브러시/렌더링 — the user's to overturn): a copy
/// of that cut in each of some eighteen, and none for a body that waits
/// midway — `CelPixels::passed` between its count and its write, a
/// flood between its rounds, a plug-in between its chunks.
///
/// What lets the bodies behind it pass (read 2026-11-15; 🗣️관제 13:52
/// asked each written where the law is):
/// - The bodies under way at once are of callers each in a call of its
///   own. The caller of a body lent stays in its call till the body is
///   back, and what it handed over unwaited before was handed before,
///   and has run: nothing of its own passes it. What passes is other
///   callers', as theirs ran beside it on their threads till 2026-11-14.
/// - No lock of the engine's is held through a wait, so none is taken in
///   two orders across one: each is taken and let go inside a call that
///   asks the GPU nothing (`ChainRead`, `HeldChains`, `Work`,
///   `Pictures::with`, the masks' `Kept`, the glyphs' styles,
///   [`Kernels`], [`Refusals`], [`PostedRefused`]).
/// - What a body writes before a wait and reads after it is its own:
///   made in that call, or taken out of what its kernel keeps till it
///   gives it back (the masks' `Kept`). ⚠️One body goes back, after a
///   wait, to what others write — `CelPixels::passed`, to the pool's
///   pages it counted. It is asked by the isolate whose pool that is, in
///   the call still (`cel_pixel_overwrite.dart`): a pool's books are its
///   caller's alone (`gpu_engine_pool_new` has the law), so no slot it
///   counted is let go and given again under it.
/// - A poll waits for what was submitted as it began (`polled`,
///   `submission_index: None`): bodies that go on submitting behind a
///   wait do not hold it.
#[derive(Clone)]
pub(crate) struct EngineThread {
    jobs: mpsc::Sender<Job>,
    /// What its threads know themselves by ([`WORKS_FOR`]).
    number: u64,
    /// Whether work of the driver's own panicked here ([`Self::run`],
    /// [`Self::post`]) — wgpu's poll does, where a device is lost under it.
    /// Ended, it is handed no such work again: a run fails by name and a
    /// post is dropped unrun, as when the thread itself ended with the
    /// panic (↩️till 2026-11-14). It goes on for the bodies handed to it
    /// ([`Self::run_lent`]), which run nowhere else, and fail there by the
    /// device that is gone.
    ended: Arc<AtomicBool>,
    /// What its threads take their jobs from, each the next once it is
    /// through with its own — kept here for the thread made where one
    /// stands aside ([`Self::stands_aside`]).
    asked: Arc<Mutex<mpsc::Receiver<Job>>>,
    /// Which of its threads take them ([`Turns`]).
    turns: Arc<(Mutex<Turns>, Condvar)>,
    /// How long the bodies handed here took, each by where it was handed
    /// over ([`Self::run_lent`], [`Self::posts`]), and the submits they
    /// made — while it is timed, and it is the thread the bodies run on
    /// that is ([`Took`], `gpu_engine_timed`).
    took: Arc<Took>,
    /// What its engine's device is taken for gone by where a body its
    /// caller waits for is not begun and its engine takes no step within
    /// the limit
    /// ([`Self::run_lent_within`]) — the engine's own ([`Self::losing`]);
    /// a thread of no engine's, one of its own.
    refusals: Refusals,
    /// The turns of the threads beside it whose jobs are its engine's
    /// steps too ([`Self::steps`]): a body here waits on the GPU through
    /// the thread for polls, on a compile through the compiling threads.
    beside: Vec<Arc<(Mutex<Turns>, Condvar)>>,
    /// The bodies handed here unwaited and not yet begun ([`Engine::posted`]):
    /// where none is, the one ending submits what they left encoded
    /// ([`Queue::flush_open`]).
    bodies_behind: Arc<AtomicUsize>,
    /// How many callers are handing over, body after body, what goes to the
    /// GPU in one submit ([`Engine::together`]) — said in turn, by bodies.
    ///
    /// 🚨THE ENGINE'S, WHICHEVER OF ITS THREADS HAS THE TURN: what outlives
    /// a body is kept by none of them. ↩️Till 2026-12-26 each thread kept
    /// its own (card the-playhead-stands-still-in-a-fast-scrub-and-takes-
    /// the-ruler-no-more, 브러시/렌더링): a body between the two words that
    /// left its turn ([`Self::stands_aside`]), or had it back there, and the
    /// end was counted on another thread than the beginning. That one's
    /// count stood above none for good — nothing left encoded went from it
    /// again, and who asked to be told was asked of what never went.
    said_as_one: Arc<AtomicUsize>,
    /// The bodies handed here that go behind ([`Engine::posted_behind`]).
    behind: Arc<behind::Behind>,
}

/// The turns at an [`EngineThread`]'s jobs — as many as the threads it was
/// started with, which hold them from the first — and the jobs handed and
/// not yet taken. A thread takes jobs by the turn it holds. Where its job
/// is to wait it leaves the turn ([`EngineThread::stands_aside`]) for a
/// job handed behind it: a thread that holds none takes the turn once
/// there is such a job ([`Self::taken`]), and the thread that left it
/// has it again once its wait is done — at once where none came, else
/// from the thread that took it, as that one's job ends
/// ([`Self::gives_way`]; ↩️as its own job ended, till 2026-12-09). So bodies
/// that wait with none behind them run on one thread, woken by nothing
/// more than they were; a thread is made where a turn is left and none is
/// there to take it, and for no wait after — an engine has as many
/// threads as it had bodies under way at once.
///
/// ↩️Till 2026-11-15 a thread that stood aside ended with its job and one
/// was made in its place each time — a compile's price, by what was
/// measured for it (🔬50–60 µs, 2026-11-09, [`EngineThread`]). At each wait
/// of a body's for the GPU it was not that. 🔬S5_BA cut 352, main PC,
/// 2026-11-15, the measuring test's 437 waits a run (k901 · k903 with no
/// thread made, k902 · k904 with one made at each wait): a thread was made
/// in 98–101 µs on average, 432–681 µs the longest, and the body that ran
/// first on a thread just made took 0.21–0.27 ms the longer —
/// `gpu_engine_stroke_pile`'s 120 bodies of a stroke on a full band
/// 85.9–90.4 ms → 109.2–121.9 ms, the body after each
/// (`gpu_engine_stroke_land`) as before, 100.7–106.4 → 102.7–109.3 ms.
///
/// ↩️Nor is the turn handed on at each wait, a job behind it or none
/// (weighed the same day, never landed): two threads then took the jobs
/// turn about, one woken at every wait. 🔬The same test so (k912): those
/// 120 bodies 91.2–93.4 ms. And a save of twenty whole-canvas cels, its
/// 6,440 reads one after another with none behind
/// (`a_heavy_save_holds_the_screen_benchmark`, before · after twice each,
/// k913–k920): written whole, 1,727 · 1,750 ms → 1,822 · 1,902 ms, its
/// first report at 1,154 · 1,187 → 1,318 · 1,338 ms; appended, the same
/// (1,501 · 1,596 → 1,518 · 1,523 ms). ⚠️That test's totals stand 100 ms
/// apart on one build, and the engine's own lines say no more of it:
/// the bodies' sum 2,040–2,192 ms either way.
///
/// 🔬With the turn had again where no job came (k922–k926): each of that
/// save's 6,443 waits had its turn again, on one thread, the lock taken
/// for it 0.4 µs a wait, the bodies' sum 2,052 · 2,199 ms; and of the
/// measuring test's 437 waits 419 had it again and 18 found it taken by a
/// job handed behind them — one thread made — the UI's
/// `gpu_engine_stroke_land` waiting 2.7 ms a stroke as the band filled
/// (33.1 · 47.7 ms with no turn left, [`EngineThread`]).
#[derive(Default)]
struct Turns {
    /// The turns no thread holds.
    free: usize,
    /// The threads that hold none and are through with the job they left
    /// theirs in ([`Self::back`]): waiting for a turn left, or on their
    /// way to.
    spare: usize,
    /// The jobs handed and not yet taken ([`EngineThread::hands`]).
    queued: usize,
    /// The threads whose job stood aside and, its wait done, waits for a
    /// turn to go on with ([`EngineThread::stands_aside`]): a turn left
    /// is theirs before a job's handed behind ([`Self::taken`]), and the
    /// thread that holds one gives it them as its job ends
    /// ([`Self::gives_way`]).
    coming_back: usize,
    /// The jobs taken in all: whether its threads go on
    /// ([`EngineThread::run_lent_within`]).
    taken: u64,
    /// Those of them no thread is through with: what an engine that takes
    /// no step stands in ([`EngineThread::stands_in`]). ↩️Till 2026-12-23
    /// only who waited was told: 🔬main PC, a landing gate's crate run, 844
    /// red behind one job past the 30 s, and nothing said whose.
    under_way: Vec<UnderWay>,
    /// What a job of these is, in a word ([`EngineThread::start_many`]).
    job: &'static str,
    /// Whether no job is handed here again: a thread that waits for a turn
    /// ends.
    over: bool,
}

impl Turns {
    /// One more job is handed: where a turn is left free, a thread that
    /// waits for one takes it.
    fn handed(shared: &(Mutex<Self>, Condvar)) {
        let (turns, left) = shared;
        let mut turns = turns.lock().unwrap_or_else(PoisonError::into_inner);
        turns.queued += 1;
        if turns.free > 0 {
            left.notify_one();
        }
    }

    /// A thread that holds a turn has taken a job, handed over `by` there:
    /// its number, to say it is through by ([`Self::through`]).
    ///
    /// ⚠️A count that ran short stays at none and is not a panic: here a
    /// panic ends a thread that takes the engine's jobs, and every caller
    /// after it waits for good. Short, the count leaves a turn left to its
    /// leaver alone, which the pins of a body behind a wait say by name.
    fn received(shared: &(Mutex<Self>, Condvar), by: &'static Location<'static>) -> u64 {
        let mut turns = shared.0.lock().unwrap_or_else(PoisonError::into_inner);
        turns.queued = turns.queued.saturating_sub(1);
        turns.taken = turns.taken.wrapping_add(1);
        let number = turns.taken;
        turns.under_way.push(UnderWay { number, by, since: Instant::now() });
        number
    }

    /// Its thread is through with the job `number` ([`Self::received`]).
    fn through(shared: &(Mutex<Self>, Condvar), number: u64) {
        shared.0.lock().unwrap_or_else(PoisonError::into_inner).under_way.retain(|job| job.number != number);
    }

    /// The jobs its threads have taken in all ([`Self::received`]).
    fn taken_so_far(shared: &(Mutex<Self>, Condvar)) -> u64 {
        shared.0.lock().unwrap_or_else(PoisonError::into_inner).taken
    }

    /// Waits for a turn left free with a job handed behind it, and takes
    /// the turn — or for none to be taken again, and says so.
    fn taken(shared: &(Mutex<Self>, Condvar)) -> bool {
        let (turns, left) = shared;
        let mut turns = turns.lock().unwrap_or_else(PoisonError::into_inner);
        while (turns.free <= turns.coming_back || turns.queued == 0) && !turns.over {
            turns = left.wait(turns).unwrap_or_else(PoisonError::into_inner);
        }
        if turns.over {
            return false;
        }
        turns.free -= 1;
        turns.spare -= 1;
        TURN.set(Turn::Held);
        true
    }

    /// The calling thread is through with the job it left its turn in: it
    /// has the turn again where no other took it, and is else one more
    /// that waits for a turn — once for a job, whoever says it again.
    ///
    /// 🚨A job whose caller waits for it says so BEFORE its answer goes
    /// ([`EngineThread::run_lent`]), not as its thread comes back for the
    /// next: the caller's next body then finds the turn held, by the
    /// thread its last ran on, and wakes no other for it — one caller, one
    /// thread, by the order and not by which thread was ahead (🗣️관제
    /// 2026-11-15 14:35, of the thread that took the turn at every wait:
    /// 「빌린 본문의 답을 넘기기 전에 자리 장부를 돌려놓거나 … 그러면
    /// 「한 부르는 쪽 = 스레드 둘」이 확률이 아니라 사실이 된다」). Said
    /// after the answer, a caller that got ahead of this thread found the
    /// turn free still and handed its body to another. A job run for the
    /// driver's own work ([`EngineThread::run`]) says so after its answer,
    /// as its thread comes back — none such waits: the bodies' thread is
    /// handed a submit that way and no more ([`Queue::submit`]; the
    /// compiles, the polls and the tells run on threads of their own,
    /// read 2026-11-15, 🗣️관제 15:30).
    /// ⚠️No test turns red where the order is turned back: what it loses
    /// is a race of the tens of microseconds a caller takes to wake, and
    /// nothing here holds a thread in them.
    fn back(shared: &(Mutex<Self>, Condvar)) {
        if TURN.get() != Turn::Left {
            return;
        }
        let mut turns = shared.0.lock().unwrap_or_else(PoisonError::into_inner);
        if turns.free > turns.coming_back {
            turns.free -= 1;
            TURN.set(Turn::Held);
        } else {
            turns.spare += 1;
            TURN.set(Turn::Waits);
        }
    }

    /// The calling thread, through with its job and holding a turn, gives
    /// it to a job that stood aside and comes back for one, where such a
    /// job has none left free for it ([`EngineThread::stands_aside`]): it
    /// is one more that waits for a turn from here on, as a thread that
    /// came back to none is ([`Self::back`]).
    fn gives_way(shared: &(Mutex<Self>, Condvar)) {
        if TURN.get() != Turn::Held {
            return;
        }
        let (turns, left) = shared;
        let mut turns = turns.lock().unwrap_or_else(PoisonError::into_inner);
        if turns.coming_back <= turns.free {
            return;
        }
        turns.free += 1;
        turns.spare += 1;
        TURN.set(Turn::Waits);
        left.notify_all();
    }

    /// No job is handed again: the threads that wait for a turn end.
    fn over(shared: &(Mutex<Self>, Condvar)) {
        shared.0.lock().unwrap_or_else(PoisonError::into_inner).over = true;
        shared.1.notify_all();
    }
}

/// 🚨A TEST'S OWN DEVICE IS NO LOST ONE: while a test has one up, the tests'
/// shared device's submits wait for that test (`testing::submitting`), the
/// thread that submits standing in its job as long as the test runs — no
/// step of the engine's, and no GPU stopped. So a body behind it is not
/// taken back while one is up, nor while a submit that waited for one is
/// not through: let go, the turn leaves that submit still to make, and the
/// driver may take longer over it than the limit (`testing::WAITED_SUBMITS`
/// has the 🔬 of 2026-11-30) ([`EngineThread::run_lent_within`]). ↩️Till
/// 2026-11-30 a window where one was up, at its end or its start, was held
/// — one let go just before the window's end left its submit that window
/// to step in, and a heavy machine's driver took longer. 🔬2026-11-26, a probe of what each
/// thread was in at a take-back, the limit at 3 s: the shared engine's
/// thread in a submit 9–21 s; a crate run whole that a heavy machine made
/// twice as long, 652 red of 1,303 behind the 30 s limit, and the same
/// alone 0 (브러시/렌더링's landing gate). ⛔Not in the app: it opens one
/// device (`openAppGpuEngine`) and no such turn. And a test of a body
/// begun holds its own engine's so till its body says it began
/// (`testing::holding_its_bodies`).
#[cfg(test)]
fn held_for_a_test(by: u64) -> bool {
    crate::testing::held_for_its_own_device(by) || crate::testing::holds_its_bodies(by)
}
#[cfg(not(test))]
fn held_for_a_test(_by: u64) -> bool {
    false
}

/// Where a thread of an [`EngineThread`]'s is with its turn at the jobs
/// ([`Turns`]).
#[derive(Clone, Copy, PartialEq, Eq)]
enum Turn {
    /// It holds one, and takes the jobs.
    Held,
    /// It left its own in the job it is in, for a job handed behind it
    /// ([`EngineThread::stands_aside`]).
    Left,
    /// It holds none, another having taken the one it left, and is
    /// through with that job ([`Turns::back`]) — or was made to take one
    /// left ([`EngineThread::works`]): counted among the threads that wait
    /// for a turn.
    Waits,
}

impl EngineThread {
    fn start(job: &'static str) -> Option<Self> {
        Self::start_many(1, job)
    }

    /// `count` threads that take what is handed to them in turn, each the
    /// next once it is through with its own — `job` each of it, in a word.
    fn start_many(count: usize, job: &'static str) -> Option<Self> {
        let (jobs, asked) = mpsc::channel::<Job>();
        let started = Self {
            jobs,
            number: THREAD_NUMBERS.fetch_add(1, Ordering::Relaxed),
            ended: Arc::default(),
            asked: Arc::new(Mutex::new(asked)),
            turns: Arc::new((Mutex::new(Turns { job, ..Turns::default() }), Condvar::new())),
            took: Arc::default(),
            refusals: Refusals::default(),
            beside: Vec::new(),
            bodies_behind: Arc::default(),
            said_as_one: Arc::default(),
            behind: Arc::default(),
        };
        for _ in 0..count {
            if let Err(error) = started.works(Turn::Held) {
                return fail(format!("no thread for the engine: {error}"));
            }
        }
        Some(started)
    }

    /// This thread, its engine's device taken for gone by `refusals`
    /// where its engine takes no step in time — no job taken here nor on
    /// the threads `beside` it ([`Self::run_lent_within`]).
    fn losing(mut self, refusals: &Refusals, beside: &[&EngineThread]) -> Self {
        self.refusals = refusals.clone();
        self.beside = beside.iter().map(|thread| Arc::clone(&thread.turns)).collect();
        self
    }

    /// The jobs taken in all here and beside it ([`Turns::taken_so_far`]):
    /// its engine's steps.
    fn steps(&self) -> u64 {
        self.beside
            .iter()
            .fold(Turns::taken_so_far(&self.turns), |steps, turns| steps.wrapping_add(Turns::taken_so_far(turns)))
    }

    /// What its engine stands in: each job taken here or beside it that no
    /// thread is through with, the longest under way first.
    fn stands_in(&self) -> String {
        let mut under_way: Vec<(Instant, String)> = Vec::new();
        for turns in std::iter::once(&self.turns).chain(&self.beside) {
            let turns = turns.0.lock().unwrap_or_else(PoisonError::into_inner);
            under_way.extend(turns.under_way.iter().map(|under| (under.since, format!("{} {under}", turns.job))));
        }
        under_way.sort_by_key(|(since, _)| *since);
        if under_way.is_empty() {
            return "nothing".to_owned();
        }
        under_way.into_iter().map(|(_, job)| job).collect::<Vec<_>>().join(", ")
    }

    /// One more thread for this one's jobs, `turn` its own from the first
    /// — held, or to be waited for ([`Turns`]): it takes the jobs by the
    /// turn it holds, each the next once it is through with its own, till
    /// none is left to hand it any — and where it gave its turn to a job
    /// that stood aside and came back for it ([`Turns::gives_way`]), or
    /// another took the turn it left in a job that ended with it left
    /// ([`Turns::back`]), it waits for the next left.
    fn works(&self, turn: Turn) -> std::io::Result<()> {
        let (asked, turns) = (Arc::clone(&self.asked), Arc::clone(&self.turns));
        let number = self.number;
        let working = move || {
            WORKS_FOR.set(number);
            TURN.set(turn);
            while TURN.get() == Turn::Held || Turns::taken(&turns) {
                let next = asked.lock().unwrap_or_else(PoisonError::into_inner).recv();
                let Ok(Job { by, work }) = next else {
                    return Turns::over(&turns);
                };
                let number = Turns::received(&turns, by);
                let watched = stands::job();
                work();
                drop(watched);
                Turns::through(&turns, number);
                // Where the job did not say so itself: no caller waited
                // for it.
                Turns::back(&turns);
                Turns::gives_way(&turns);
            }
        };
        std::thread::Builder::new().name("gpu_engine".into()).spawn(working).map(drop)
    }

    /// What `wait` answers — what the job it is in waits for: a compile, the
    /// GPU, works side by side —, run with this thread's turn at the jobs
    /// left for one handed behind that job, where the calling thread is this
    /// one — to be taken by a thread that left its own before and waits, or
    /// by one made here where none does ([`Turns`]): what its job waits for,
    /// no job behind it waits for ([`EngineThread`] has why). `wait` done,
    /// the job has its turn again before it goes on: at once where no job
    /// took it, else once the job that holds it is through — one handed it
    /// where it holds it for its next ([`Turns::gives_way`]). Once in a job:
    /// it has no turn left to leave while it waits for one. A `wait` that
    /// panics leaves it left; the job's end says so ([`Turns::back`]).
    ///
    /// With no thread to be had the job waits where it is and those behind
    /// it wait, as they did: nothing fails that worked.
    ///
    /// 🚨IT GOES ON ONLY WITH ITS TURN BACK (🗣️브러시/렌더링, the engine
    /// thread's owner, 2026-12-09 07:07 on the card
    /// gpu-engine-done-and-screen-tests-flicker-under-load: 「비킨 몸통은
    /// 대기가 끝나면 자리를 되찾은 뒤에만 잇는다」). ↩️From 2026-11-14 to
    /// 12-09 the job went on beside the jobs after it till it was done — two
    /// of the engine's threads recording and submitting at once, where the
    /// bodies' shared encoder ([`Queue::open`]), the spares
    /// (`composite/spares.rs`) and a write of the queue's ([`SHARED_HELD`])
    /// each count on one thread recording in turn. ⏳Read, not measured
    /// (브러시/렌더링): this thread `is_here` still, so its submit ran out of
    /// turn and took the shared encoder at its head — a compose handed over
    /// unwaited went to the GPU ahead of what it encoded, the show handed
    /// after it behind that, and a spare it let go was written between them.
    /// 🔬A screen composed and shown unwaited beside four lent bodies that
    /// stood aside (a compile slept) and then composed and showed a screen of
    /// their own (local branch work/gpu-stand-aside-repro, 12-09): 2–14 of
    /// 400–600 shows read a tile in the colours of a picture the slot held
    /// before, the canvas right when shown again; with the stand-aside off 0
    /// of 300, with nothing recorded beside 0 of 400 — and going on only with
    /// its turn back 0 of 600, in 12.6 s where it took 23–46. The crate's
    /// tests had shown it at the land gates as test 2 of the card, the screen
    /// read back empty. ⚠️Coming back waits for the turn, so a lock this job
    /// held through `wait` that the job holding the turn asks for would stand
    /// both: none is ([`EngineThread`]'s 「No lock of the engine's is held
    /// through a wait」; read again 12-09 at every wait a kernel makes, and
    /// `kept_or_made` fills a cell outside its lock).
    ///
    /// ⚠️Left beside the jobs after it, not before them — so ⛔NOT IN
    /// A JOB HANDED HERE UNWAITED ([`Self::posts`]): no caller waits there
    /// for the job's end, and the jobs behind it are what its caller handed
    /// after — a done of the job's own work among them
    /// ([`Engine::done_then`]), and the free of what it reads. Such a job
    /// keeps its turn through a compile, the jobs behind it waiting, as its
    /// caller's order is (the-ui-thread-never-enters-the-driver B1-a,
    /// 2026-11-15); what it compiles is counted on its caller's thread
    /// ([`Engine::posted`]), where the app's pin holds it at none — the
    /// app compiles ahead what such a body runs.
    fn stands_aside<T>(&self, wait: impl FnOnce() -> T) -> T {
        no_lock_held();
        if !self.is_here() || TURN.get() != Turn::Held || POSTED.get() {
            return wait();
        }
        let (book, left) = &*self.turns;
        {
            let mut turns = book.lock().unwrap_or_else(PoisonError::into_inner);
            if turns.spare == 0 {
                if self.works(Turn::Waits).is_err() {
                    drop(turns);
                    return wait();
                }
                turns.spare += 1;
            }
            turns.free += 1;
            left.notify_all();
            TURN.set(Turn::Left);
        }
        let waited = wait();
        let back = Instant::now();
        let mut turns = book.lock().unwrap_or_else(PoisonError::into_inner);
        turns.coming_back += 1;
        if turns.free == 0 && !turns.over {
            // ⚠️The thread that holds the turn may keep it for its next job
            // and wait for one holding it: it gives way as a job ends, and
            // this one, of nothing, is that next. 🔬Without it (12-09) the
            // card's stress stood past 60 s where it took 23–46 s, and
            // `a_body_back_from_its_wait_has_the_turn_a_thread_kept_for_its_next_job`
            // turns red at its 20 s.
            drop(turns);
            self.hands(Location::caller(), Box::new(|| {}));
            turns = book.lock().unwrap_or_else(PoisonError::into_inner);
        }
        while turns.free == 0 && !turns.over {
            turns = left.wait(turns).unwrap_or_else(PoisonError::into_inner);
        }
        turns.coming_back -= 1;
        if turns.free > 0 {
            turns.free -= 1;
            TURN.set(Turn::Held);
        }
        drop(turns);
        TURN_AWAITED.set(TURN_AWAITED.get() + back.elapsed());
        waited
    }

    /// Hands `work`, asked `by` there, to this one's threads, behind every
    /// one handed before it — and to the turn a job that waits left free,
    /// where one did ([`Turns`]).
    fn hands(&self, by: &'static Location<'static>, work: Box<dyn FnOnce() + Send>) {
        Turns::handed(&self.turns);
        let _ = self.jobs.send(Job { by, work });
    }

    /// Whether the calling thread is this one — one of these, where they
    /// are many, one that stood aside among them.
    fn is_here(&self) -> bool {
        WORKS_FOR.get() == self.number
    }

    /// `work`, as this thread runs it: not at all once the thread has
    /// ended, and the thread's end where it panics ([`Self::ended`]).
    ///
    /// 🚨`answers` — what tells who waits that `work` is through — is let
    /// go of once the end is said, so who finds no answer finds the thread
    /// ended. Held by `work` itself it went as the panic unwound, before
    /// the word: a wait asked in between was handed to a thread that then
    /// dropped it unrun, and was told it never answered (🔬2026-11-14,
    /// `an_engine_whose_thread_ended_is_gone` red once, beside 18 suites).
    fn till_it_ends<Answers: Send + 'static, Work: FnOnce(&Answers) + Send + 'static>(
        &self,
        answers: Answers,
        work: Work,
    ) -> impl FnOnce() + Send + 'static + use<Answers, Work> {
        let ended = Arc::clone(&self.ended);
        move || {
            if ended.load(Ordering::Acquire) {
                return;
            }
            if catch_unwind(AssertUnwindSafe(|| work(&answers))).is_err() {
                ended.store(true, Ordering::Release);
            }
        }
    }

    /// What `work` answers, run on this thread while the caller waits —
    /// where it is, on this thread already: a body's submit
    /// ([`Self::run_lent`]), which handed over would wait for itself.
    #[track_caller]
    fn run<T: Send + 'static>(&self, work: impl FnOnce() -> T + Send + 'static) -> Option<T> {
        self.run_by(Location::caller(), work)
    }

    /// [`Self::run`], asked `by` there.
    fn run_by<T: Send + 'static>(
        &self,
        by: &'static Location<'static>,
        work: impl FnOnce() -> T + Send + 'static,
    ) -> Option<T> {
        match self.asked(by, work)?.recv() {
            Ok(worked) => Some(worked),
            Err(error) => fail(format!("the engine's thread never answered: {error}")),
        }
    }

    /// What answers what `work`, asked `by` there, answers once this thread
    /// has run it — where it is asked, on this thread already — for the
    /// caller to wait for as long as it will: none where the thread is gone
    /// (the last error), and no answer where it ended under `work`.
    fn asked<T: Send + 'static>(
        &self,
        by: &'static Location<'static>,
        work: impl FnOnce() -> T + Send + 'static,
    ) -> Option<mpsc::Receiver<T>> {
        if self.ended.load(Ordering::Acquire) {
            return fail("the engine's thread is gone");
        }
        let (answer, answered) = mpsc::channel();
        let job = self.till_it_ends(answer, move |answer| {
            let _ = answer.send(work());
        });
        if self.is_here() {
            job();
        } else {
            self.hands(by, Box::new(job));
        }
        Some(answered)
    }

    /// Hands `work` to this thread and returns, the caller waiting for
    /// none of it, as a job in the bodies' turn: run behind every one
    /// handed before it, and keeping its turn through a compile
    /// ([`Self::stands_aside`]) — on this thread already, run where it is.
    /// Run even where the driver's own work has ended the thread
    /// ([`Self::ended`]), as a body is: it is run nowhere else. A panic of
    /// it ends the thread as the driver's own work does — no caller is
    /// left to take the panic ([`Self::lets_go`]). Timed as a body is,
    /// by where it was handed over ([`Took`]).
    #[track_caller]
    fn posts(&self, work: impl FnOnce() + Send + 'static) {
        if self.is_here() {
            return work();
        }
        let (ended, took, by) = (Arc::clone(&self.ended), Arc::clone(&self.took), Location::caller());
        let job = move || {
            POSTED.set(true);
            let begun = took.begun();
            let panicked = catch_unwind(AssertUnwindSafe(work)).is_err();
            took.ended(begun, by);
            POSTED.set(false);
            if panicked {
                ended.store(true, Ordering::Release);
            }
        };
        self.hands(by, Box::new(job));
    }

    /// Hands `work` to this thread and returns, the caller waiting for
    /// none of it. Dropped unrun where the thread is gone.
    #[track_caller]
    fn post(&self, work: impl FnOnce() + Send + 'static) {
        if !self.ended.load(Ordering::Acquire) {
            self.hands(Location::caller(), Box::new(self.till_it_ends((), move |()| work())));
        }
    }

    /// What `work` answers, run on this thread while the caller waits, as
    /// a call: with all the caller lends it — what `work` borrows, and what
    /// the caller's thread keeps for itself, which goes over with it and
    /// comes back ([`Callers`]) — and a panic of `work`'s the caller's, as
    /// it was on the caller's thread. On this thread already, it runs where
    /// it is — a part of the body it is in, and timed as that ([`Took`]):
    /// a body is timed by where it was handed over from another thread.
    #[track_caller]
    fn run_lent<T: Unanswered>(&self, work: impl FnOnce() -> T) -> T {
        self.run_lent_within(WAIT_LIMIT, work)
    }

    /// [`Self::run_lent`], the job taken back where it is not begun and
    /// its engine has taken no step within `limit` ([`Self::steps`]):
    /// its caller fails by
    /// name, the engine's device taken for gone ([`Refusals::lose`]), and
    /// answers as the verb does a failure ([`Unanswered`]).
    ///
    /// 🚨AN ENGINE THAT GOES ON IS NOT LOST: the limit is how long its
    /// engine took no step — no job taken here, nor a poll, a compile or a
    /// page's job beside it —, not how long this one waited. Behind bodies
    /// that run and end, and behind one whose waits for the GPU answer, a
    /// body waits as long as they take. ↩️Counted from its hand-over
    /// (2026-11-25, never landed), a body behind the work of the bodies
    /// handed before it was taken back from an engine at work, and the
    /// engine taken for gone: 🔬the crate's tests on the one engine they
    /// share, 634 red of 1,278. ↩️Counted by this thread's jobs alone (the
    /// same day, never landed), 585 red: one composite of a test's held
    /// the thread past 30 s, its waits for the GPU answering all the while
    /// (🔬a probe of what held it at each take-back: a body begun at the
    /// same composite run, 30.0–36.7 s in). Nor in the tests while one has a
    /// device of its own up, the shared engine's submits waiting for it
    /// ([`held_for_a_test`]).
    ///
    /// 🗣️유저 2026-11-25 (the-ui-isolate-still-waits-for-the-gpu-in-places-Q2
    /// 「한도에서 실패로 돌아오게 고치고, 그 엔진을 잃은 것으로 친다」):
    /// ↩️the caller waited for as long as the thread took — a thread that
    /// stood under a job never through held every caller behind it, the
    /// app's thread among them, and nothing said so.
    ///
    /// 🚨WHAT THE JOB BORROWS STAYS IN THIS FRAME TILL IT BEGINS (`lent`):
    /// the job holds none of it, only where it lies. Begun, it takes it,
    /// and its caller stays for it however long it takes — what it borrows
    /// is the caller's still. Taken back, it touches nothing of the frame
    /// it was handed from when it comes to its turn, and the work it was
    /// to run is let go of with the frame, unrun — ⛔forgotten, not
    /// dropped: dropped on the caller's thread, what it holds of the device
    /// would be let go of off the engine's (`EngineThread` has the law).
    /// ⏳A job begun and never through still holds its caller (Q2's
    /// second step): a body that owns what it is handed can be left behind
    /// on its thread, family by family.
    #[track_caller]
    fn run_lent_within<T: Unanswered>(&self, limit: Duration, work: impl FnOnce() -> T) -> T {
        if self.is_here() {
            return work();
        }
        let by = Location::caller();
        // What the caller waits, timed as an ask ([`Took::answered`]).
        let asked = self.took.begun();
        let mut lent = Some((work, Callers::taken()));
        let mut worked = None;
        let (through, waited) = mpsc::channel::<()>();
        let begins = Arc::new(AtomicU8::new(LENT));
        {
            let (lent, worked, begun) = (&mut lent, &mut worked, Arc::clone(&begins));
            let job: Box<dyn FnOnce() + '_> = Box::new(move || {
                // Dropped as the job ends, run or not: the caller's word to
                // go on.
                let _through = through;
                if begun.compare_exchange(LENT, BEGUN, Ordering::AcqRel, Ordering::Acquire).is_err() {
                    return;
                }
                let Some((work, callers)) = lent.take() else {
                    return;
                };
                callers.put();
                let begun = self.took.begun();
                let answer = catch_unwind(AssertUnwindSafe(work));
                self.took.ended(begun, by);
                *worked = Some((answer, Callers::taken()));
                // Before `_through` goes ([`Turns::back`] has why).
                Turns::back(&self.turns);
            });
            // SAFETY: the job borrows from this call's frame and is `Send`
            // in name alone. The caller stays in this frame till the job
            // has run or been dropped — `waited` answers at neither before
            // —, or till it took the job back before it began, after which
            // the job reads nothing it borrows (`begins`, its own): what the
            // job reads outlives it, in one thread's hands at a time, as
            // what a call is handed.
            let job = unsafe { std::mem::transmute::<Box<dyn FnOnce() + '_>, Box<dyn FnOnce() + Send>>(job) };
            self.hands(by, job);
        }
        let mut steps = self.steps();
        while waited.recv_timeout(limit) == Err(mpsc::RecvTimeoutError::Timeout) {
            let since = std::mem::replace(&mut steps, self.steps());
            if since != steps || held_for_a_test(self.number) {
                continue;
            }
            let taken_back = begins.compare_exchange(LENT, TAKEN_BACK, Ordering::AcqRel, Ordering::Acquire);
            if taken_back.is_ok() {
                return self.unanswered(limit, by, lent);
            }
            let _ = waited.recv();
            break;
        }
        self.took.answered(asked, by);
        // Let go before the caller's own are put back, the heap the tests
        // count among them ([`Callers`]).
        drop(waited);
        let Some((answer, callers)) = worked else {
            panic!("the engine's thread is gone");
        };
        callers.put();
        answer.unwrap_or_else(|panic| resume_unwind(panic))
    }

    /// What a job taken back before it began answers its caller
    /// ([`Self::run_lent_within`]): its caller's own put back, the
    /// work forgotten, the device taken for gone — failed by that.
    #[cold]
    fn unanswered<T: Unanswered, W>(
        &self,
        limit: Duration,
        by: &'static Location<'static>,
        lent: Option<(W, Callers)>,
    ) -> T {
        if let Some((work, callers)) = lent {
            std::mem::forget(work);
            callers.put();
        }
        let stands_in = self.stands_in();
        self.refusals.lose(format!("it took no step within {limit:?}, a body asked at {by} waiting; under way: {stands_in}"));
        let _: Option<()> = self.refusals.told();
        T::unanswered()
    }

    /// Hands `kept` to this thread to be let go of there and returns, the
    /// caller waiting for none of it — on this thread already, let go of
    /// where it is. Let go of even where the driver's own work has ended
    /// the thread ([`Self::ended`]), as a body is run: it is let go of
    /// nowhere else. A drop that panics there ends the thread as the
    /// driver's own work does — no caller is left to take the panic. Kept
    /// till the bodies that go behind are through ([`Self::drops`]).
    #[track_caller]
    fn lets_go<T: 'static>(&self, kept: T) {
        if self.is_here() {
            return self.drops(kept);
        }
        let (kept, ended, thread) = (Sent(kept), Arc::clone(&self.ended), self.clone());
        let job = move || {
            if catch_unwind(AssertUnwindSafe(move || thread.drops(kept.taken()))).is_err() {
                ended.store(true, Ordering::Release);
            }
        };
        self.hands(Location::caller(), Box::new(job));
    }
}

/// A hold on an engine by a thread that is none of its own, let go of on
/// the engine's, where all it held of the device was taken
/// ([`EngineThread`]) — waited for by nobody: for work that goes on over
/// the engine's close (`gpu_engine_close`).
///
/// 🚨★★★A THREAD THAT GOES ON HOLDS ITS ENGINE, ⛔NEVER WHERE IT LIES. The
/// bundles the app compiles ahead were made on the engine by its address
/// (`crate::off`), which their caller was to keep alive till each was told.
/// 🔬검증/서피스 2026-12-30 (card the-android-app-died-as-it-made-its-fill-
/// kernels), build 1119 on an emulator: the GPU did not answer in 30 s, the
/// app closed that engine for another with three bundles still being made
/// on it, and the one that came back from its compile read memory a driver
/// had written a name into since.
pub(crate) struct HeldApart(ManuallyDrop<Engine>);

impl std::ops::Deref for HeldApart {
    type Target = Engine;

    fn deref(&self) -> &Engine {
        &self.0
    }
}

impl Drop for HeldApart {
    fn drop(&mut self) {
        // SAFETY: taken once, as the hold goes.
        let engine = unsafe { ManuallyDrop::take(&mut self.0) };
        let thread = engine.thread.clone();
        thread.lets_go(engine);
    }
}

/// What is handed to the engine's thread to be let go of there
/// ([`EngineThread::lets_go`]), or read there by a body handed over
/// unwaited ([`Engine::posted`]): the things a verb was handed.
pub(crate) struct Sent<T>(pub(crate) T);

impl<T> Sent<T> {
    /// What was sent, where it was sent to.
    pub(crate) fn taken(self) -> T {
        self.0
    }
}

// SAFETY: what is let go of is in one thread's hands at a time — its
// caller's till it is sent, which reads it no more, and the engine's from
// there, as what a body is lent is ([`EngineThread::run_lent`]). What a
// body handed over unwaited reads is the engine's thread's as long as it
// runs: its caller hands it on to no other body but through the engine's
// thread, in turn behind it, and what any thread reads of it meanwhile is
// kept for that apart (`kernels/composite/abi.rs`, `ScreenAndBytes`).
unsafe impl<T> Send for Sent<T> {}

/// What a maker of the C ABI hands its caller ([`Engine::hands`]): the
/// thing made, and beside it the thread of the engine that made it, where
/// it is let go of ([`let_go`], [`let_go_unwaited`]).
///
/// 🚨★★WHAT THE ABI HANDED OUT IS LET GO OF ON THE ENGINE'S THREAD
/// (the-ui-thread-never-enters-the-driver 1b, 2026-11-14): letting go of a
/// thing is a hand on the device as making it was — a buffer goes back to
/// the allocator under the lock one is made under ([`EngineThread`] has
/// what that lock cost the UI's thread). A free is handed a pointer and no
/// engine, and the GC's finalizer has no more to hand it (🗣️관제 2026-11-14
/// 02:19: 「파이널라이저는 포인터 하나만 넘기므로 1b 의 물건은 자기가 놓일
/// 스레드를 스스로 쥐고 있어야 한다 … 엔진을 인자로 받는 free 는 길이
/// 아니다」), so the thread is kept with the thing: here, once, and in no
/// type of a kernel's.
///
/// So a maker whose thing holds, or comes to hold, anything of the device
/// is handed the engine: of the eleven made with none till then, a plan
/// came to hold a mask, a screen its pages, a grid lay its pipelines, the
/// chains held and a chain's read their buffers and an export its passes,
/// under verbs that are handed the engine — and a readout held a buffer
/// from the first.
///
/// 🚨WHAT HOLDS NOTHING OF A DEVICE IS NO ENGINE'S ([`hands_bytes`]) — a
/// dab's texels, what a plug-in made, the faces, a picture of letters:
/// bytes in memory, which outlive a device that is lost and are named by
/// whichever engine's job uploads them
/// (`test/architecture/a_job_names_what_its_own_engine_made_test.dart`).
/// ↩️⏳브러시/렌더링 2026-11-14 had every maker handed the engine, those
/// too, so that nothing had to tell the two apart; 🗣️관제 2026-11-14 05:16,
/// the-ui-thread-never-enters-the-driver, overturned it: 「생성자의 `engine`
/// 이 어떤 타입에서는 「누구의 디바이스가 만들었나」이고 어떤 타입에서는
/// 「어느 스레드에서 놓이나」가 된다 … 이 카드의 법은 「드라이버에 안
/// 들어간다」이지 「메모리의 바이트도 엔진 스레드에서 놓는다」가 아니다」.
/// What tells the two apart is read, not remembered
/// (`kernels/shared/one_handing_out.rs`).
///
/// The thread stands for as long as a thing of its engine's does, past the
/// engine's own close: what the GC lets go of comes when the GC comes.
///
/// `repr(C)`, the thing first: a pointer to the whole is a pointer to the
/// thing, which every verb reads through.
#[repr(C)]
struct Handed<T> {
    kept: T,
    thread: EngineThread,
    /// The bytes it counts among the engine's live ones, where it counts
    /// any ([`Engine::hands_counted`]).
    counted: Option<Counted>,
}

/// `handed`'s whole, and the thread it is let go of on; none of a null.
///
/// # Safety
/// `handed` came from [`Engine::hands`], and is taken once.
unsafe fn taken<T>(handed: *mut T) -> Option<(EngineThread, Box<Handed<T>>)> {
    if handed.is_null() {
        return None;
    }
    // SAFETY: by the contract, the pointer `Engine::hands` made of a
    // `Handed<T>`'s box, whose first field it points to.
    let whole = unsafe { Box::from_raw(handed.cast::<Handed<T>>()) };
    Some((whole.thread.clone(), whole))
}

/// Lets go of what [`Engine::hands`] handed out — nothing of a null — on
/// the thread of the engine that made it, the caller waiting till it is
/// gone: what the thing counted is counted off as its free returns (the
/// `*_BYTES` the app's tests read right after one), as when the caller's
/// own thread let go of it — but for what is let go of while a body that
/// goes behind may read it, gone as that ends ([`EngineThread::drops`]).
///
/// # Safety
/// `handed` came from [`Engine::hands`], and is let go of once.
#[track_caller]
pub(crate) unsafe fn let_go<T: 'static>(handed: *mut T) {
    // SAFETY: see the function's contract.
    if let Some((thread, whole)) = unsafe { taken(handed) } {
        thread.run_lent(|| thread.drops(whole));
    }
}

/// What `work` answers, run while the caller waits on the thread of the
/// engine that made `handed`, as [`Engine::on_thread`] runs a verb's body:
/// for a verb that is handed a thing and no engine, and takes a hand on the
/// device by it all the same — lets go of what the thing keeps of the
/// device.
///
/// 🔬Three of the 71 verbs handed neither an engine nor a thing to free did
/// (2026-11-14, each body read): `gpu_engine_held_let_go` and
/// `gpu_engine_blurs_let_go` let buffers go on their caller's thread, and
/// Android's `gpu_engine_window_target` took the swapchain's image there
/// (↩️gone with Android's window on 2026-11-23: Android shows surfaces as
/// every platform does, `platform/android.rs`) —
/// past `every_verb.rs`, which read the verbs handed the engine alone till
/// then.
///
/// # Safety
/// `handed` came from [`Engine::hands`], and is live.
#[track_caller]
pub(crate) unsafe fn on_thread_of<T, Made: Unanswered>(handed: *const T, work: impl FnOnce() -> Made) -> Made {
    // SAFETY: by the contract, the first field of a live `Handed<T>`.
    let thread = unsafe { &(*handed.cast::<Handed<T>>()).thread };
    thread.run_lent(work)
}

/// Hands `work` to the thread of the engine that made `handed` and
/// returns, the caller waiting for none of it, as [`Engine::posted`] hands
/// a verb's body over ([`EngineThread::posts`]): run there in turn, behind
/// every body handed before it. For a verb handed a thing and no engine
/// that lets go, in the turn of a gesture, of what the thing keeps of the
/// device — and takes nothing back.
///
/// 🔬`gpu_engine_held_let_go` stood 48–63 ms on the UI's thread at each
/// value of a blur dragged, all of it the drop of one put of 18–23 MiB
/// — its lock 0, its remove 0 — and before that, every compose ahead of
/// it on this thread (서피스11 캔버스 베이스, the Surface, S5_BA cut 352,
/// 2026-11-20, card a-blur-drag-stops-once-on-its-first-frame). ↩️Till
/// then it waited there ([`on_thread_of`]), as the two that let go at
/// rest still do — the blurs' strokes' and the selection masks', asked
/// where the OS says memory is tight, whose bytes the census reads gone
/// as they return.
///
/// ⛔Not let go of on the caller's thread, ahead of its turn: a compose
/// handed over before it that names the number would miss, run its
/// chain again and keep what it put under a number the app has let go
/// of, for good — the app gives no number twice (`EngineChainHolds.idOf`).
///
/// ⚠️What `work` counts off is counted off as it runs, not as its verb
/// returns: who reads the count asks for a done first
/// ([`Engine::done_then`], in turn behind it).
///
/// # Safety
/// `handed` came from [`Engine::hands`], and is live.
#[track_caller]
pub(crate) unsafe fn posted_of<T>(handed: *const T, work: impl FnOnce() + Send + 'static) {
    // SAFETY: by the contract, the first field of a live `Handed<T>`.
    let thread = unsafe { &(*handed.cast::<Handed<T>>()).thread };
    thread.posts(work);
}

/// `made`, handed to the caller over the ABI where it holds nothing of a
/// device — bytes in memory ([`Handed`] has which, and why they are no
/// engine's): a bare box, [`let_go_bytes`]'s to let go of on whatever
/// thread frees it, or [`taken_bytes`]'s to take back where a verb uses
/// it up. ⚠️A type that comes to hold anything of the device
/// leaves this door for [`Engine::hands`]: `one_handing_out.rs` reads
/// each type's fields for it — till the device's things are told by a
/// type of their own (stage 2 of the-ui-thread-never-enters-the-driver),
/// where that scan goes.
pub(crate) fn hands_bytes<T>(made: T) -> *mut T {
    Box::into_raw(Box::new(made))
}

/// Lets go of what [`hands_bytes`] handed out — nothing of a null — where
/// its caller is: no device is taken in hand for it.
///
/// # Safety
/// `handed` came from [`hands_bytes`], and is let go of once.
pub(crate) unsafe fn let_go_bytes<T>(handed: *mut T) {
    if !handed.is_null() {
        // SAFETY: see the function's contract.
        drop(unsafe { taken_bytes(handed) });
    }
}

/// What [`hands_bytes`] handed out, taken back whole where its caller is
/// — by a verb handed its thing to use up, which no free lets go of
/// after it (`gpu_engine_faces_of` sets up the faces it was handed a
/// file at a time).
///
/// # Safety
/// `handed` came from [`hands_bytes`], is not null, and is taken back
/// once.
pub(crate) unsafe fn taken_bytes<T>(handed: *mut T) -> T {
    // SAFETY: see the function's contract.
    *unsafe { Box::from_raw(handed) }
}

/// Lets go of what [`Engine::hands`] handed out as [`let_go`] does, but
/// the caller waiting for none of it: the frees the GC calls of an
/// engine's things — the ones the app binds a native finalizer to — and,
/// past them, only frees each named with why: of things that count
/// nothing, and a screen's, which counts its part off first
/// (`test/architecture/a_free_the_gc_calls_waits_for_nothing_test.dart`
/// reads both sides; a thing of bytes the GC lets go of is let go of where
/// the GC is, [`let_go_bytes`]).
///
/// 🔬A native finalizer's callback holds every isolate of its group for as
/// long as it takes (Dart 3.13.3, `dart run`, the main PC, 2026-11-14: a
/// callback of 300 ms — kernel32's `Sleep` — and the main isolate and a
/// worker each stood 315 ms, six times of six; 2.5 ms with none). Waiting
/// here, the GC would hold the UI for every body ahead on the engine's
/// thread, a save's read back among them, where it let go at once on its
/// own thread till now.
///
/// ⏳So what the GC lets go of is not waited for, and the rest is
/// (브러시/렌더링 2026-11-14, the user asleep — theirs to overturn). ⛔Not
/// every free unwaited before stage 2 of
/// the-ui-thread-never-enters-the-driver: two of the counts are counted
/// off where the thing is dropped (`HELD_BYTES`, `FLOOD_BYTES`;
/// `KEPT_BYTES` was a third till a screen's free came here, 2026-11-16 —
/// kernels/composite/abi.rs, and `READOUT_BYTES` till a readout's did,
/// 2026-12-18 — kernels/export/abi.rs) and would read late, to the app's
/// tests and the leak pins alike. What its thing counts
/// ([`Engine::hands_counted`]) is counted off here, on its caller's
/// thread, before the rest goes — no free has the counting off to forget.
/// ↩️Each free counted off its own by hand till 2026-11-17 (`MASK_BYTES`,
/// `STAMP_PICTURE_BYTES` — live-bytes-are-counted-by-hand-in-four-places);
/// a screen counts off its part itself, by what its last body told
/// (kernels/composite/abi.rs).
///
/// # Safety
/// `handed` came from [`Engine::hands`], and is let go of once.
pub(crate) unsafe fn let_go_unwaited<T: 'static>(handed: *mut T) {
    // SAFETY: see the function's contract.
    if let Some((thread, mut whole)) = unsafe { taken(handed) } {
        drop(whole.counted.take());
        thread.lets_go(whole);
    }
}

/// Opens the engine on the adapter whose LUID is `luid` (high part in the
/// upper 32 bits) — Flutter's own. Null on failure; see the last error.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_open(luid: u64) -> *mut Engine {
    opened(move || Engine::open(luid))
}

/// Opens the engine on the platform's only adapter — Android's, where
/// Flutter draws with the one GPU there is. Null on failure; see the last
/// error.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_open_sole() -> *mut Engine {
    opened(Engine::open_sole)
}

/// Opens the engine on the platform's first adapter — `flutter test`'s,
/// where no Flutter names one ([`Engine::open_for_flutter_test`]); cargo's
/// tests that open through it ask what [`Engine::open_first`] does. Null
/// on failure; see the last error.
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_open_first() -> *mut Engine {
    #[cfg(test)]
    let open = Engine::open_first;
    #[cfg(not(test))]
    let open = Engine::open_for_flutter_test;
    opened(open)
}

/// # Safety
/// `engine` came from `gpu_engine_open`, and every surface and kernel made
/// on it has been freed — but what the GC lets go of, which comes when the
/// GC does ([`Handed`]).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_close(engine: *mut Engine) {
    if !engine.is_null() {
        // SAFETY: see the function's contract.
        let engine = unsafe { Box::from_raw(engine) };
        // Let go on its own thread, as all it held of the device was taken
        // there — this hold on the thread keeping it till then. ⛔And
        // waited for no further: a poll under way is not (`Engine::polls`).
        let thread = engine.thread.clone();
        thread.run_lent(move || drop(engine));
    }
}

/// Copies the adapter's name (UTF-8) into `buffer`; returns its full
/// length, which may exceed `capacity`.
///
/// # Safety
/// `engine` is live and `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_adapter_name(
    engine: *const Engine,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    copy_out(&engine.adapter.get_info().name, buffer, capacity)
}

/// What [`gpu_engine_video_memory`] says, field by field: each number where
/// its bit of `flags` says the OS said it ([`platform::VideoMemory`]).
#[repr(C)]
#[derive(Clone, Copy, Debug, Default)]
pub struct VideoMemoryReport {
    pub used: u64,
    pub budget: u64,
    pub in_system: u64,
    pub total: u64,
    pub flags: u32,
}

// `VideoMemoryReport::flags`.
pub const USED_SAID: u32 = 1;
pub const BUDGET_SAID: u32 = 2;
pub const IN_SYSTEM_SAID: u32 = 4;
/// The adapter shares the system's RAM (wgpu's `DeviceType::IntegratedGpu`).
pub const INTEGRATED: u32 = 8;
pub const TOTAL_SAID: u32 = 16;

/// Writes into `report` this process's use of the adapter's local video
/// memory, the budget the OS gives it there, what of its video memory
/// lies in the system's RAM and all the adapter's own memory, where the
/// OS says those — and whether the adapter is one that shares the
/// system's RAM.
///
/// 🗣️관제 11-12 (vram-in-use-shown-in-the-memory-tab): ONE EXPORT for all a
/// memory census reads of the GPU — the memory tab's VRAM line and whether
/// what the GPU holds is counted in the process's RAM read from it alike.
///
/// # Safety
/// `engine` is live and `report` is writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_video_memory(
    engine: *const Engine,
    report: *mut VideoMemoryReport,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let integrated = engine.adapter.get_info().device_type == wgpu::DeviceType::IntegratedGpu;
    let mut said = VideoMemoryReport {
        flags: if integrated { INTEGRATED } else { 0 },
        ..VideoMemoryReport::default()
    };
    if let Some(memory) = platform::video_memory(&engine.adapter) {
        said.used = memory.used;
        said.flags |= USED_SAID;
        if let Some(budget) = memory.budget {
            said.budget = budget;
            said.flags |= BUDGET_SAID;
        }
        if let Some(in_system) = memory.in_system {
            said.in_system = in_system;
            said.flags |= IN_SYSTEM_SAID;
        }
        if let Some(total) = memory.total {
            said.total = total;
            said.flags |= TOTAL_SAID;
        }
    }
    // SAFETY: see the function's contract.
    unsafe { report.write(said) };
}

/// What [`gpu_engine_blocks`] says: the bytes the device's allocator holds
/// of the GPU's memory in blocks, the bytes of them it has handed out, and
/// how many blocks those are — where `said` is not 0. All 0 where the
/// allocator has not been read yet, or keeps no such account.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct BlocksReport {
    pub reserved: u64,
    pub allocated: u64,
    pub blocks: u32,
    pub said: u32,
    /// The most views the shaders' heap has had given out at once, and
    /// how many it holds ([`VIEWS`]) — 0 where the device keeps no such
    /// heap.
    pub views_most: u64,
    pub views: u64,
}

/// Writes into `report` what the device's allocator said of its blocks the
/// last time it was read — and has it read again on the engine's thread,
/// which the caller waits for none of: an ask says what the ask before it
/// had read.
///
/// 🗣️F-627 (브러시/렌더링 2026-12-01 04:53 · 관제 04:55 「그대로 가라」): the
/// allocator takes the GPU's memory a block at a time and hands out of it
/// (8 to 256 MiB a block of the device's memory — [`BLOCKS`]; 128 to 256
/// till 2026-12-12), so what the driver bills the process is each block
/// whole. 🔬A Galaxy Tab S9's driver billed 0.8 to
/// 1.2 GB past what the app's census counted of its own (GL mtrack
/// 1208–1490 MB against 277–413 MB, 2026-12-01 03:3x): this names the
/// engine's share of that, which nothing said.
/// ⚠️Not all the engine holds: a pool's page is made apart from the
/// allocator wherever it is one of wgpu's blocks (`platform::buffer_apart`).
///
/// # Safety
/// `engine` is live and `report` is writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_blocks(engine: *const Engine, report: *mut BlocksReport) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    // What the ask before read, taken BEFORE this ask's read is handed on:
    // read after, it raced the engine's thread, which — idle — had it
    // done first, and a first ask said the blocks (12-03, the debug
    // window's pin red then green in one run).
    let said = *engine.blocks.said();
    let (kept, its) = (engine.blocks.clone(), Sent(engine.clone()));
    engine.posted(move || {
        let engine = its.taken();
        if let Some(read) = engine.device().generate_allocator_report() {
            let (views_most, views) = platform::views_held(engine.device()).unwrap_or((0, 0));
            *kept.said() = BlocksReport {
                reserved: read.total_reserved_bytes,
                allocated: read.total_allocated_bytes,
                blocks: read.blocks.len().try_into().unwrap_or(u32::MAX),
                said: 1,
                views_most,
                views,
            };
        }
        Some(())
    });
    // SAFETY: see the function's contract.
    unsafe { report.write(said) };
}

/// Whether `engine`'s device is gone ([`Refusals`]) — lost to the driver,
/// or its thread ended under it: every wait on it fails from then on, and
/// what the app holds of it is of no use again.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_gone(engine: *const Engine) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.gone()
}

/// Why `engine`'s device went, as far as anything says — one of
/// `platform::WENT_*`, unsaid where nothing does and while the device is
/// there ([`Refusals::went_by`]): what the app tells the person of a device
/// it has opened another in place of.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_went_by(engine: *const Engine) -> u32 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.refusals.went_by()
}

/// How many waits on `engine` passed their limit with its device standing
/// ([`Refusals::past`]) — the GPU at one job longer than the engine waits
/// for any ([`WAIT_LIMIT`]): what the app writes down of the GPU (H63) is
/// written at the first refusal it hears once this is not none.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_late(engine: *const Engine) -> u32 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.refusals.late()
}

/// Takes the error `engine` noted that no wait has told yet ([`Refusals`]):
/// copies it (UTF-8) into `buffer` and returns its full length, 0 where
/// there is none — and no wait fails by it after. For the app's tests,
/// which ask as each one ends: an error on a way that never waits would
/// pass them by, and one left noted would fail the next test's wait.
///
/// # Safety
/// `engine` is live and `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_noted(
    engine: *const Engine,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.refusals.taken().map_or(0, |error| copy_out(&error, buffer, capacity))
}

/// Copies what `engine` has encoded and not submitted
/// ([`Queue::left_open_told`]), then what it submitted that the GPU has not
/// said it finished, and the newest it has ([`Submits::told`]), into
/// `buffer` (UTF-8) and returns its full length. Asks nothing of the
/// engine's thread or the device: what the app writes down as a device goes
/// (H63).
///
/// # Safety
/// `engine` is live and `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_unfinished(
    engine: *const Engine,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    copy_out(&(engine.queue.left_open_told() + &engine.queue.submits.told()), buffer, capacity)
}

/// How long what `engine` has encoded has stood unsubmitted, in
/// microseconds ([`Queue::left_open`]) — 0 where nothing is. Asks nothing of
/// the engine's thread or the device: a step's bodies are through within
/// milliseconds, and what stands longer is seen by none
/// (`lib/src/ui/stand_watch.dart` writes it down; card the-playhead-stands-
/// still-in-a-fast-scrub-and-takes-the-ruler-no-more, 🗣️관제 2026-12-26).
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_left_open(engine: *const Engine) -> i64 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.queue.left_open().unwrap_or(0)
}

/// How many submits `engine` made that the GPU has not said it finished
/// ([`Submits::behind`]) — as of the device's last poll. Asks nothing of
/// the engine's thread or the device.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_submits_behind(engine: *const Engine) -> u64 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.queue.submits.behind()
}

/// Whether `engine`'s device has a clock of its own ([`Clock`]): what a
/// timed engine tells the GPU's time by — none told where it has not.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_clocked(engine: *const Engine) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.queue.clock.is_some()
}

/// Times `engine` from here on, or no longer ([`Took::times`]): while it
/// is, each body handed to its thread and each submit is timed by where
/// it was made — a submit by the GPU's own clock, where the device has
/// one ([`Clock`]), and waited for by no one either way. Asks nothing of
/// the engine's thread or the device.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_timed(engine: *const Engine, timed: bool) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.thread.took.times(timed);
}

/// Copies what each place of `engine` took since this was last asked
/// ([`Took::told`]) into `buffer` (UTF-8) and returns its full length —
/// nothing while it is not timed (`gpu_engine_timed`). Asks nothing of
/// the engine's thread or the device.
///
/// # Safety
/// `engine` is live and `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_took(
    engine: *const Engine,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    copy_out(&engine.thread.took.told(), buffer, capacity)
}

impl Engine {
    /// What tells a caller across the boundary how the wait it knows by
    /// `wait` went ([`gpu_engine_done_then`]).
    pub(crate) fn tells_its_caller(
        &self,
        then: Listener,
        wait: u64,
    ) -> impl FnOnce(Result<Waited, String>) + Send + 'static {
        let then = then.now();
        let (ended, went) = (self.ended.clone(), self.waits_went.clone());
        move |done| {
            match &done {
                Ok(waited) => {
                    went.kept().insert(wait, *waited);
                }
                Err(why) => {
                    ended.kept().insert(wait, why.clone());
                }
            }
            then.tell(wait, done.is_ok());
        }
    }
}

/// [`Engine::done_then`] across the boundary: a thread of the engine's
/// calls `then` with `wait` — the number its caller knows this wait by: one
/// `then` serves every wait of a caller — and whether the GPU finished all
/// that was submitted; where it did not, why is kept under that number for
/// [`gpu_engine_done_failure`]. From that thread; from this one where that
/// thread is gone.
///
/// # Safety
/// `engine` is live. `then` is one any thread may call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_done_then(
    engine: *const Engine,
    then: Listener,
    wait: u64,
) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.done_waited(engine.gpu_limit, engine.tells_its_caller(then, wait));
}

/// [`Engine::together`] across the boundary: the bodies handed to `engine`
/// from here on go to the GPU in one submit, till as many calls with
/// `begins` false. Waited for by none.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_together(engine: *const Engine, begins: bool) {
    // SAFETY: see the function's contract.
    unsafe { &*engine }.together(begins);
}

/// Takes how the wait `wait` went where it finished
/// ([`gpu_engine_done_then`], [`Waited`]): into `into` — two words, the
/// microseconds it stood in turn on the engine's thread, then those its
/// poll stood in the driver — and true; false where none is kept under
/// that number. It is kept no more.
///
/// # Safety
/// `engine` is live and `into` holds two words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_done_waited(engine: *const Engine, wait: u64, into: *mut u64) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let Some(waited) = engine.waits_went.kept().remove(&wait) else {
        return false;
    };
    // SAFETY: `into` holds two words.
    let into = unsafe { std::slice::from_raw_parts_mut(into, 2) };
    into[0] = waited.queued.as_micros() as u64;
    into[1] = waited.polled.as_micros() as u64;
    true
}

/// Whether the GPU finished, within `micros` microseconds, all that was
/// submitted before this ask, as [`Engine::done_then`] tells it — the caller
/// waiting that long and no longer, outside the driver: a thread of the
/// engine's polls ([`Engine::done_waited`]). Past it, false; the wait goes
/// on for no one. Counted as a wait of this thread's
/// ([`gpu_engine_waits_here`]).
///
/// 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3 (유저
/// 2026-12-04, 「(가) 상한까지만 기다린다」): the timeline grid's screen
/// waits for its frame this long in the frame that asked for it, and puts
/// it up there where the GPU finished.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_done_within(engine: *const Engine, micros: u64) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    WAITED_HERE.with(|waited| waited.set(waited.get() + 1));
    let (tell, told) = mpsc::sync_channel(1);
    engine.done_asked(engine.gpu_limit, false, move |done| {
        let _ = tell.send(done.is_ok());
    });
    told.recv_timeout(Duration::from_micros(micros)).unwrap_or(false)
}

/// What `engine`'s compiler made since it opened ([`Compiles`]) into
/// `into` — six words: pipelines made, the microseconds they took in all,
/// the longest of them, compiles under way now, composite passes run on the
/// pass that takes any plan while their own was to come, and pipelines the
/// folder it keeps them in answered (`platform::pipelines_found`) or
/// `u64::MAX` where the OS keeps them and says nothing. Asks nothing of
/// the engine's thread, and takes no device in hand (`Compiles::found`).
///
/// # Safety
/// `engine` is live and `into` holds six words.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_compiles(engine: *const Engine, into: *mut u64) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let compiles = &engine.compiles;
    // SAFETY: `into` holds six words.
    let into = unsafe { std::slice::from_raw_parts_mut(into, 6) };
    into[0] = compiles.made.load(Ordering::Relaxed);
    into[1] = compiles.micros.load(Ordering::Relaxed);
    into[2] = compiles.longest.load(Ordering::Relaxed);
    into[3] = compiles.under_way.load(Ordering::Relaxed);
    into[4] = compiles.stood_in.load(Ordering::Relaxed);
    into[5] = compiles.found.load(Ordering::Relaxed);
}

/// Takes why the wait `wait` failed ([`gpu_engine_done_then`]): copies it
/// (UTF-8) into `buffer` and returns its full length, 0 where none failed
/// under that number — and it is kept no more.
///
/// # Safety
/// `engine` is live and `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_done_failure(
    engine: *const Engine,
    wait: u64,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.ended.kept().remove(&wait).map_or(0, |why| copy_out(&why, buffer, capacity))
}

/// How many waits for the GPU the thread that asks has made
/// ([`Engine::wait_within`]) — its bodies handed over unwaited among them, as far
/// as they have run ([`POSTED_HERE`]): what a test holds at none on the
/// thread an app's frames are built on, over work that is to wait there for
/// nothing ([`Engine::map_then`]).
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_waits_here() -> u64 {
    let posted = POSTED_HERE.with(|counted| counted.waited.load(Ordering::Relaxed));
    WAITED_HERE.with(Cell::get) + posted
}

/// How many times the thread that asks has taken a device in hand
/// ([`Engine::device`]) — made on it, encoded for it or written to it:
/// what a test holds at none on the thread an app's frames are built on, a
/// verb's body being the engine's thread's ([`EngineThread`] has what a
/// caller's thread paid in the device).
#[unsafe(no_mangle)]
pub extern "C" fn gpu_engine_device_entered_here() -> u64 {
    ENTERED_HERE.with(Cell::get)
}

/// Test seam: `engine`'s device destroyed — the nearest a test comes to a
/// driver taking it away, which no test does. The word that it is lost
/// comes at the next wait ([`Refusals`]) — but where `for_memory`: that
/// one is said here, as wgpu says it of a device it gave up for want of
/// memory ([`OUT_OF_MEMORY`]), the one cause of a loss a test can name.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_lose(engine: *const Engine, for_memory: bool) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    // 🚨Never the device the crate's tests share, nor one beside it shares
    // (`testing::an_engine_of_its_own`): destroyed, every test after it is
    // red. Refused by name and nothing destroyed — no panic crosses the C
    // ABI. A test that loses its device has one of its own.
    #[cfg(test)]
    if crate::testing::is_on_the_shared_device(engine.submits_as()) {
        let _: Option<()> = fail("the tests' shared device is lost for none — lose a device of the test's own");
        return;
    }
    engine.on_thread(|| {
        if for_memory {
            // As the lost callback keeps it ([`Engine::on`]).
            engine.refusals.lose(format!("{:?} {OUT_OF_MEMORY}", wgpu::DeviceLostReason::Unknown));
        }
        engine.device().destroy();
    })
}

/// Test seam: a wait on `engine` ended past its limit, as a poll the GPU
/// does not answer ends one ([`Refusals::past`]) — which no test waits
/// out ([`WAIT_LIMIT`]). On the engine's thread, where a verb's wait
/// ends ([`Engine::wait_within`]). Answers whether it finished: it did
/// not, and the caller's last error says so.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_wait_late(engine: *const Engine) -> bool {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| engine.refusals.past(Duration::ZERO).is_some())
}

/// What [`gpu_engine_stand_hold`] hands back: the word its stand waits for.
pub struct Stand(mpsc::Sender<()>);

impl Stand {
    /// A stand, and the body that stands it — no longer than `limit` —
    /// for an engine's thread to be handed ([`Engine::posted`]).
    fn within(limit: Duration) -> (Self, impl FnOnce() -> Option<()> + Send + 'static) {
        let (word, waits) = mpsc::channel::<()>();
        let stands = move || {
            let _ = waits.recv_timeout(limit);
            Some(())
        };
        (Self(word), stands)
    }
}

/// How long a stand nobody lets go stands ([`gpu_engine_stand_hold`]):
/// far past what an ask that waits for no turn takes on a full machine,
/// and inside a test's own timeout — so a test whose ask did wait for the
/// thread fails by its stand's word instead of hanging.
const STAND_LIMIT: Duration = Duration::from_secs(10);

/// Test seam: `engine`'s thread stands still in its turn till the
/// [`Stand`] handed back is let go ([`gpu_engine_stand_let`]) — or for
/// [`STAND_LIMIT`] —, its caller waiting for none of it
/// ([`Engine::posted`]): what a test does meanwhile meets a body handed
/// over behind it before it has run (`gpu_engine_pool_store`'s tiles,
/// held till their copy reads them).
///
/// ↩️It stood still for so many ms till 2026-12-04, and a test judged by
/// the wall's clock what it met meanwhile: on a machine five lands filled
/// at once, a test held up past them met the body already run (card
/// two-engine-timing-tests-fail-when-the-machine-is-busy — told_tests'
/// 「not told while the thread stands」 told, 12-04 12:14). Held by the
/// test's word, what it asks meets the body unrun however late it asks.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stand_hold(engine: *const Engine) -> *mut Stand {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    let (stand, stands) = Stand::within(STAND_LIMIT);
    engine.posted(stands);
    hands_bytes(stand)
}

/// Lets `stand` go, and answers whether it still stood: false once it
/// stood its limit out, or was never stood — what its test asked meanwhile
/// waited for the thread. A stand let go before its turn came stands for
/// nothing.
///
/// # Safety
/// `stand` came from [`gpu_engine_stand_hold`], and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_stand_let(stand: *mut Stand) -> bool {
    // SAFETY: see the function's contract.
    let stand = unsafe { taken_bytes(stand) };
    stand.0.send(()).is_ok()
}

/// Test seam: `engine` keeps none of its kernels ([`Kernels`]), as a launch
/// finds it. For the app's pins of what is compiled where and when, which
/// a kernel an earlier test compiled would answer for.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_kernels_forget(engine: *const Engine) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| engine.kernels.forget())
}

/// What `engine` compiles apart waits from here ([`Apart`]) till
/// [`gpu_engine_apart_let`] has been called as many times.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_apart_hold(engine: *const Engine) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.apart.hold();
}

/// One [`gpu_engine_apart_hold`] let go.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_apart_let(engine: *const Engine) {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.apart.let_go();
}

/// How many [`gpu_engine_apart_hold`]s are on: none once whoever held has
/// let go, whatever came of what it compiled meanwhile.
///
/// # Safety
/// `engine` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_apart_held(engine: *const Engine) -> u64 {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.apart.held() as u64
}

#[cfg(test)]
mod tests {
    use super::{Apart, Engine, NoWaitHeld, asked, gpu_engine_close, opened, used};
    use crate::testing::{a_device_of_its_own, done_here, first_engine};
    use crate::told::Listener;
    use crate::{fail, last_error};

    #[test]
    fn a_device_is_opened_on_a_thread_of_its_own_not_the_callers() {
        let _turn = a_device_of_its_own();
        let (sender, on) = std::sync::mpsc::channel();
        let made = opened(move || {
            let _ = sender.send(std::thread::current().id());
            Engine::open_first()
        });
        assert!(!made.is_null(), "{}", last_error());
        assert_ne!(on.try_recv().expect("the open ran"), std::thread::current().id());
        // SAFETY: `made` came from `opened`, nothing made on it.
        unsafe { gpu_engine_close(made) };
    }

    // A body's GPU clock reads what the GPU took of its own submits, not
    // the work handed it ahead of them, which the body's waits wait out:
    // submitted before, or left encoded by the bodies before — taken at
    // the head of its submit, or flushed ahead of it. In a body handed over
    // unwaited it encodes on no encoder of theirs: what it left there would
    // be submitted told to no clock. Each read is held to the work ahead
    // read alone right beside it — the least of a few runs
    // (`testing::least_took`), what it is held to read once —, in one pair
    // of many at the least (`testing::one_pair_holds`): the GPU is the
    // machine's, and another's work read with a pair is no fault of the
    // clock's.
    #[test]
    fn a_body_s_gpu_clock_reads_its_own_submits_alone() {
        use super::{Encoding, GpuClock, Open, Sent};
        use crate::testing::{least_took, one_pair_holds, took_once};
        use std::panic::Location;
        use std::time::Duration;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        if engine.queue.clock.is_none() {
            return;
        }
        let small = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("cleared"),
            size: 256,
            usage: wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let read = |ahead: &dyn Fn(), own: &dyn Fn()| took_once(&engine, ahead, own).expect("the clock read");
        let own = || {
            let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
            encoder.clear_buffer(&small, 0, None);
            engine.queue.submit([encoder.finish()]);
        };
        // The work ahead holds the GPU many times the body's own, as long
        // as this machine's GPU takes (`clears_past`).
        let least = |own: &dyn Fn()| least_took(&engine, &|| {}, own).expect("the clock read");
        let past = (least(&own) * 16).max(Duration::from_millis(4));
        let ahead = crate::testing::clears_past(&engine, past).unwrap_or_else(|| panic!("⛔premise: {}", last_error()));
        let heavy = || ahead.submit(&engine);
        let alone = || least(&heavy);
        // What `body` tells, run in a body handed over unwaited.
        let in_a_body = |body: Box<dyn FnOnce(&Engine) -> Option<Duration> + Send>| {
            let (tell, told) = std::sync::mpsc::channel();
            let handed = Sent(std::ptr::from_ref(&engine));
            engine.posted(move || {
                // SAFETY: the engine outlives the test's wait for what this tells.
                let engine = unsafe { &*handed.taken() };
                let _ = tell.send(body(engine));
                Some(())
            });
            told.recv().expect("the body told").expect("the clock read")
        };
        let short_of_alone = |handed_ahead: &str, own: &dyn Fn() -> Duration| {
            let held = one_pair_holds(|| (alone(), own()), |(alone, took)| took * 4 < alone);
            assert!(held.is_ok(), "{handed_ahead}: the work ahead alone and its own, read in pairs: {held:?}");
        };
        let left_open = || {
            let recording = ahead.encoded(&engine).into();
            *engine.queue.open.lock().expect("open") = Some(Open { recording, by: Location::caller() });
        };
        short_of_alone("submitted ahead", &|| read(&heavy, &own));
        short_of_alone("left open, taken at its head", &|| read(&left_open, &own));
        short_of_alone("left open, flushed ahead", &|| {
            read(&left_open, &|| {
                engine.queue.flush_open();
                own();
            })
        });
        // Flushed on the engine's thread, where the body's clock runs: what
        // the bodies before left open goes to the GPU told to no clock. A
        // flush asked from another thread is taken there and told to none
        // whatever it is told (the read before).
        short_of_alone("left open, flushed in a body", &|| {
            let (left, own_there) = (ahead.clone(), small.clone());
            in_a_body(Box::new(move |engine| {
                let flushed_then_own = || {
                    let recording = left.encoded(engine).into();
                    *engine.queue.open.lock().expect("open") = Some(Open { recording, by: Location::caller() });
                    engine.queue.flush_open();
                    let mut encoding = Encoding::new(engine);
                    encoding.encoder().clear_buffer(&own_there, 0, None);
                    encoding.submit();
                };
                took_once(engine, &|| {}, &flushed_then_own)
            }))
        });
        let held = one_pair_holds(
            || {
                let cleared = ahead.clone();
                let posted = in_a_body(Box::new(move |engine| {
                    let clock = GpuClock::start(engine)?;
                    let mut encoding = Encoding::new(engine);
                    cleared.on(encoding.encoder());
                    encoding.submit();
                    clock.elapsed(engine)
                }));
                (alone(), posted)
            },
            |(alone, posted)| posted * 2 > alone,
        );
        assert!(held.is_ok(), "handed over unwaited: its work alone and its own, read in pairs: {held:?}");
    }

    // A body's GPU clock that could not read the stamps of one of its
    // submits reads nothing: the time without that submit's would be
    // short, and a pace taken short sizes chunks past their budget.
    #[test]
    fn a_body_s_gpu_clock_with_a_submit_unread_reads_nothing() {
        use super::GpuClock;
        use std::time::Duration;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let Some(clock) = GpuClock::start(&engine) else {
            return;
        };
        for took in [Some(Duration::from_millis(1)), None] {
            clock.time.stamped();
            clock.time.told(took);
        }
        assert_eq!(clock.elapsed(&engine), None);
        assert!(last_error().contains("went unread"), "{}", last_error());
    }

    // The thread whose poll took a submit's stamps up tells them after it:
    // another caller's may be at that yet as the body's own wait is back.
    // Told here by a thread that takes a while, of a submit never made.
    #[test]
    fn a_body_s_gpu_clock_waits_for_stamps_told_after_its_wait_is_back() {
        use super::GpuClock;
        use std::time::Duration;
        let engine = crate::testing::an_engine_of_its_own();
        let Some(clock) = GpuClock::start(&engine) else {
            return;
        };
        let (soon, late) = (Duration::from_millis(1), Duration::from_millis(2));
        clock.time.stamped();
        clock.time.told(Some(soon));
        clock.time.stamped();
        let time = clock.time.clone();
        let teller = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(200));
            time.told(Some(late));
        });
        assert_eq!(clock.elapsed(&engine), Some(soon + late), "{}", last_error());
        teller.join().expect("told");
    }

    // What an encoding holds is submitted where its body says, all of it
    // in the order it was encoded — and what is let go of unsubmitted is
    // submitted then. A submit made past an encoding holding parts would
    // run ahead of them: a test is told so where it happens.
    #[test]
    fn an_encoding_submits_its_parts_once_in_their_order_and_a_submit_ahead_of_them_is_told() {
        use super::Encoding;
        // A device of its own: no other test submits between its counts.
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let made = |label| {
            engine.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size: 8,
                usage: wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        };
        let (first, second, third) = (made("first"), made("second"), made("third"));
        engine.queue.write_buffer(&first, 0, &[1, 2, 3, 4, 5, 6, 7, 8]);
        done_here(engine).expect("the GPU done");
        let before = engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
        let mut encoding = Encoding::new(engine);
        encoding.encoder().copy_buffer_to_buffer(&first, 0, &second, 0, 4);
        encoding.encoder().copy_buffer_to_buffer(&second, 0, &third, 4, 4);
        let read = engine.read_buffer_on(&mut encoding, &third).expect("a read");
        assert_eq!(read, [0, 0, 0, 0, 1, 2, 3, 4], "the second copy reads the first's");
        let made_now: Vec<_> =
            engine.queue.submits.kept_now().into_iter().filter(|submit| submit.number > before).collect();
        assert_eq!(made_now.len(), 1, "the copies and the read's, one submit: {made_now:?}");
        // Let go of holding a part: submitted then.
        let mut encoding = Encoding::new(engine);
        encoding.encoder().copy_buffer_to_buffer(&first, 4, &second, 0, 4);
        drop(encoding);
        assert_eq!(engine.read_buffer(&second).expect("a read"), [5, 6, 7, 8, 0, 0, 0, 0]);
        if cfg!(debug_assertions) {
            let mut holding = Encoding::new(engine);
            holding.encoder().copy_buffer_to_buffer(&first, 0, &second, 0, 4);
            let ahead = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| engine.queue.submit([])));
            let told = ahead.expect_err("a submit ahead of the parts held is told");
            let said = told.downcast_ref::<String>().map(String::as_str).unwrap_or_default();
            assert!(said.contains("ahead of them"), "{said}");
            holding.submit();
            engine.queue.submit([]);
        }
    }

    // The bodies handed over unwaited one after another encode on one
    // encoder and go in one submit ([`Encoding`]) — and a write of the
    // queue's in one of them goes after what those before it left
    // encoded, as it did when each submitted its own.
    #[test]
    fn bodies_handed_over_unwaited_share_one_submit_and_a_write_in_one_goes_after_what_was_left() {
        use super::{Encoding, Sent};
        // A device of its own: no other test submits between its counts.
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let made = |label| {
            engine.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some(label),
                size: 8,
                usage: wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST,
                mapped_at_creation: false,
            })
        };
        let (source, first, second, third) = (made("source"), made("first"), made("second"), made("third"));
        engine.queue.write_buffer(&source, 0, &[1, 2, 3, 4, 5, 6, 7, 8]);
        done_here(engine).expect("the GPU done");
        let submitted = || engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
        // Behind a body that holds the thread till all are handed over:
        // each is handed with the next behind it, as a step's are.
        let held = |engine: &Engine| {
            let (go, wait) = std::sync::mpsc::channel::<()>();
            engine.posted(move || wait.recv().ok());
            go
        };
        let copy = |engine: &Engine, from: &wgpu::Buffer, to: &wgpu::Buffer| {
            let (its, from, to) = (Sent(engine.clone()), from.clone(), to.clone());
            engine.posted(move || {
                let engine = its.taken();
                Encoding::new(&engine).encoder().copy_buffer_to_buffer(&from, 0, &to, 0, 8);
                Some(())
            });
        };
        let before = submitted();
        let go = held(engine);
        copy(engine, &source, &first);
        copy(engine, &first, &second);
        copy(engine, &second, &third);
        go.send(()).expect("the hold waits");
        // Submitted by the last of them, with nobody asking: a step's show
        // waits on no ask after it.
        let asked_by = std::time::Instant::now() + std::time::Duration::from_secs(5);
        while submitted() == before && std::time::Instant::now() < asked_by {
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        assert_ne!(submitted(), before, "what the last body left went with nobody asking");
        done_here(engine).expect("the GPU done");
        assert_eq!(submitted() - before, 1, "three bodies, one submit");
        assert_eq!(engine.read_buffer(&third).expect("a read"), [1, 2, 3, 4, 5, 6, 7, 8], "each read the one before");

        // A body that writes what the body before it copies from.
        let go = held(engine);
        copy(engine, &source, &first);
        let (its, source_now, into) = (Sent(engine.clone()), source.clone(), second.clone());
        engine.posted(move || {
            let engine = its.taken();
            engine.queue.write_buffer(&source_now, 0, &[9; 8]);
            Encoding::new(&engine).encoder().copy_buffer_to_buffer(&source_now, 0, &into, 0, 8);
            Some(())
        });
        go.send(()).expect("the hold waits");
        assert_eq!(engine.read_buffer(&first).expect("a read"), [1, 2, 3, 4, 5, 6, 7, 8], "copied before the write");
        assert_eq!(engine.read_buffer(&second).expect("a read"), [9; 8], "copied after it");
    }

    // What the bodies left on their encoder goes ahead of every other ask
    // of the GPU ([`Encoding`]): a submit, a write of the queue's, a map and
    // a wait for the GPU, each asked with something left, find it done
    // before what they asked for.
    #[test]
    fn every_other_ask_of_the_gpu_goes_after_what_the_bodies_left() {
        use super::{Location, Open, PoisonError};
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let made = |label, usage| {
            engine.device.create_buffer(&wgpu::BufferDescriptor { label: Some(label), size: 8, usage, mapped_at_creation: false })
        };
        let copies = wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST;
        let source = made("source", copies);
        engine.queue.write_buffer(&source, 0, &[1, 2, 3, 4, 5, 6, 7, 8]);
        done_here(engine).expect("the GPU done");
        let left = |into: &wgpu::Buffer| {
            let mut encoder = engine.device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
            encoder.copy_buffer_to_buffer(&source, 0, into, 0, 8);
            let open = Some(Open { recording: encoder.into(), by: Location::caller() });
            *engine.queue.open.lock().unwrap_or_else(PoisonError::into_inner) = open;
        };

        let first = made("first", copies);
        left(&first);
        assert_eq!(engine.read_buffer(&first).expect("a read"), [1, 2, 3, 4, 5, 6, 7, 8], "a submit after it");

        let second = made("second", copies);
        left(&second);
        engine.queue.write_buffer(&source, 0, &[9; 8]);
        done_here(engine).expect("the GPU done");
        assert_eq!(engine.read_buffer(&second).expect("a read"), [1, 2, 3, 4, 5, 6, 7, 8], "a write after it");

        let mapped = made("mapped", wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST);
        left(&mapped);
        engine.map(&mapped).expect("mapped");
        let read = mapped.get_mapped_range(..).expect("its bytes").to_vec();
        mapped.unmap();
        assert_eq!(read, [9; 8], "a map after it");

        let submitted = || engine.queue.submits.kept_now().last().map_or(0, |submit| submit.number);
        let (third, before) = (made("third", copies), submitted());
        left(&third);
        done_here(engine).expect("the GPU done");
        assert_eq!(submitted() - before, 1, "a wait for the GPU submits it");
    }

    #[test]
    fn a_submit_enters_the_driver_on_a_thread_of_the_engines_not_the_callers() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (sender, answered) = std::sync::mpsc::channel();
        // What a submit refuses reaches this handler on the thread that
        // submitted.
        engine.device.on_uncaptured_error(std::sync::Arc::new(move |_| {
            let _ = sender.send(std::thread::current().id());
        }));
        let source = engine.device.create_buffer(&wgpu::BufferDescriptor {
            label: None,
            size: 4,
            usage: wgpu::BufferUsages::COPY_SRC,
            mapped_at_creation: false,
        });
        let mut encoder = engine.device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_buffer_to_buffer(&source, 0, &engine.readback(4), 0, 4);
        let commands = encoder.finish();
        source.destroy();
        engine.queue.submit([commands]);
        let submitted_on = answered.try_recv().expect("the submit was refused inside it");
        assert_ne!(submitted_on, std::thread::current().id());
    }

    #[test]
    fn a_compile_under_way_holds_up_no_submit() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (release, released) = std::sync::mpsc::channel::<()>();
        let (submitted, answered) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(|| {
                engine.compiling(move |_| {
                    let _ = released.recv();
                })
            });
            scope.spawn(|| {
                engine.queue.submit([]);
                let _ = submitted.send(());
            });
            let got_through = answered.recv_timeout(std::time::Duration::from_secs(20));
            let _ = release.send(());
            assert!(got_through.is_ok(), "the submit waited behind the compile");
        });
    }

    // Card the-app-halts-for-two-seconds-just-after-the-pen-is-down: what is
    // told of a stand of the app's says whether a shader was being made.
    #[cfg(windows)]
    #[test]
    fn a_compile_under_way_is_told_where_the_app_stands() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let its = std::sync::Arc::downgrade(&engine.compiles);
        let device = engine.device().clone();
        let (said, held) = engine.compiling(move |turn| {
            turn.counted(&device, || (its.upgrade().unwrap().said(), stands::holds()))
        });
        assert!(said.starts_with("shaders-under-way 1 made 0 "), "{said}");
        assert!(held.contains(&said), "{held}");
        let after = engine.compiles.said();
        assert!(after.starts_with("shaders-under-way 0 made 1 "), "{after}");
        assert!(stands::holds().contains(&after));
    }

    // A pipeline made lets its module's IR go (`platform::let_go_of_shader_ir`
    // — 🗣️관제 2026-12-12, card an-empty-project-already-holds-1-8-gb ⓐ),
    // on every backend the engine runs on: a kernel's, and a render
    // pipeline's whose two stages read one module — let go once. On a device
    // of its own, where nothing else compiles meanwhile.
    #[test]
    fn a_pipeline_made_lets_its_modules_ir_go() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let let_go = || crate::platform::shader_ir_let_go(engine.device());
        let Some(before) = let_go() else {
            return assert!(cfg!(not(any(windows, unix))), "a backend that says none");
        };
        let source = "@compute @workgroup_size(1)\nfn main() {}\n// its IR let go";
        let _ = crate::kernels::shared::pipeline(&engine, &[source], "main");
        assert_eq!(let_go(), Some(before + 1), "the kernel's");
        let drawn = "@vertex fn cover() -> @builtin(position) vec4f { return vec4f(0.0); }
@fragment fn paint() -> @location(0) vec4f { return vec4f(1.0); }";
        let format = wgpu::TextureFormat::Rgba8Unorm;
        let render_pipeline = crate::kernels::shared::render_pipeline;
        let _ = render_pipeline(&engine, &[drawn], ("cover", "paint"), Default::default(), format, None);
        assert_eq!(let_go(), Some(before + 2), "the render pipeline's one module, once");
    }

    // 🗣️유저 2026-11-13 (the-wait-window-stands-seven-seconds-on-the-surface-Q1,
    // 「나란히 컴파일」): a compile under way holds up no other — each on a
    // thread of the engine's for compiling of its own (`CompilerTurn`).
    #[test]
    fn a_compile_under_way_holds_up_no_other() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (release, released) = std::sync::mpsc::channel::<()>();
        let (compiled, answered) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(|| {
                engine.compiling(move |_| {
                    let _ = released.recv_timeout(std::time::Duration::from_secs(60));
                })
            });
            scope.spawn(|| {
                let source = "@compute @workgroup_size(1)\nfn main() {}\n// held up by none";
                let _ = crate::kernels::shared::pipeline(&engine, &[source], "main");
                let _ = compiled.send(());
            });
            let got_through = answered.recv_timeout(std::time::Duration::from_secs(20));
            let _ = release.send(());
            assert!(got_through.is_ok(), "the compile waited behind the other");
        });
    }

    // 🚨What is compiled apart waits while a hold is on, and goes on once
    // each is let go (gpu-canonical-store ④, 2026-11-11; `Apart` has why).
    #[test]
    fn what_is_compiled_apart_waits_till_each_hold_is_let_go() {
        let apart = Apart::default();
        apart.hold();
        apart.hold();
        let (through, went) = std::sync::mpsc::channel();
        let waiting = apart.clone();
        std::thread::spawn(move || {
            waiting.wait();
            let _ = through.send(());
        });
        let soon = std::time::Duration::from_millis(50);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(20);
        while apart.waiting() == 0 {
            assert!(went.try_recv().is_err(), "it went through two holds");
            assert!(std::time::Instant::now() < deadline, "it never came to its wait");
            std::thread::yield_now();
        }
        apart.let_go();
        assert_eq!(apart.held(), 1);
        assert!(went.recv_timeout(soon).is_err(), "it went through the hold left");
        apart.let_go();
        assert!(went.recv_timeout(std::time::Duration::from_secs(20)).is_ok());
        // One let go that was never held holds nothing back, and owes none.
        apart.let_go();
        assert_eq!(apart.held(), 0);
        apart.hold();
        assert_eq!(apart.held(), 1);
    }

    #[test]
    fn a_compile_enters_the_driver_on_a_thread_of_the_engines_not_the_callers() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (sender, answered) = std::sync::mpsc::channel();
        // What a compile refuses reaches this handler on the thread that
        // compiled.
        engine.device.on_uncaptured_error(std::sync::Arc::new(move |_| {
            let _ = sender.send(std::thread::current().id());
        }));
        let _ = crate::kernels::shared::pipeline(&engine, &["not a shader"], "main");
        let compiled_on = answered.try_recv().expect("the compile was refused inside it");
        assert_ne!(compiled_on, std::thread::current().id());
    }

    // A body's wait, as every verb's is: in the driver neither on its
    // caller's thread nor on the one the body runs on.
    #[test]
    fn a_wait_blocks_in_the_driver_on_the_engines_thread_for_polls() {
        // An engine of its own: a map answers inside the call that sees
        // it done, a submit as a poll, and on the tests' engine another
        // test's submit can be that call (🔬red so, 2026-11-14). Here
        // nothing is submitted, so it is the wait's poll: on the thread
        // that polled.
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let buffer = engine.readback(4);
        let (sender, answered) = std::sync::mpsc::channel();
        buffer.map_async(wgpu::MapMode::Read, .., move |_| {
            let _ = sender.send(std::thread::current().id());
        });
        let body_on = engine.on_thread(|| {
            assert_eq!(engine.wait(), Some(()), "{}", last_error());
            std::thread::current().id()
        });
        let polled_on = answered.try_recv().expect("the map answered inside the wait");
        assert_ne!(polled_on, std::thread::current().id());
        assert_ne!(polled_on, body_on, "polled where the body runs");
    }

    // 🚨A wait for the GPU holds nothing a present takes ([`super::polled`]).
    // A present needs a window: a buffer destroyed takes the same lock, to
    // write as it does. The GPU stands at a fence of the test's meanwhile.
    #[cfg(windows)]
    #[test]
    fn a_wait_for_the_gpu_holds_nothing_a_present_takes() {
        use std::sync::mpsc;
        use wgpu::hal::api::Dx12;
        use windows::Win32::Graphics::Direct3D12::{D3D12_FENCE_FLAG_NONE, ID3D12Fence};
        /// Signalled whatever becomes of the test.
        struct Held(ID3D12Fence);
        impl Drop for Held {
            fn drop(&mut self) {
                // SAFETY: a fence of the test's own.
                let _ = unsafe { self.0.Signal(1) };
            }
        }
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        // Asked in turn ([`Engine::done_then`]), and of all that was
        // submitted ([`Engine::poll`]).
        for in_turn in [true, false] {
            // SAFETY: the raw device makes a fence, and the raw queue waits
            // for it ahead of the next submit.
            let fence: ID3D12Fence = unsafe {
                let device = engine.device().as_hal::<Dx12>().expect("a D3D12 device");
                device.raw_device().CreateFence(0, D3D12_FENCE_FLAG_NONE).expect("a fence")
            };
            let held = Held(fence.clone());
            engine.on_thread(|| {
                // SAFETY: as above.
                let queue = unsafe { engine.queue.queue.as_hal::<Dx12>() }.expect("a D3D12 queue");
                queue.add_wait_fence(fence, 1);
                drop(queue);
                engine.queue.submit([encoder(engine).finish()]);
            });
            let (tell, told) = mpsc::channel();
            let poll = match in_turn {
                true => {
                    engine.done_then(move |done| drop(tell.send(done)));
                    None
                }
                false => Some(engine.poll()),
            };
            let (through, went) = mpsc::channel();
            std::thread::scope(|scope| {
                // Over and over, for the wait to be under way in one.
                scope.spawn(move || {
                    for _ in 0..50 {
                        engine.readback(4).destroy();
                        std::thread::sleep(std::time::Duration::from_millis(2));
                    }
                    let _ = through.send(());
                });
                let held_up = went.recv_timeout(IN_TIME).is_err();
                assert!(!in_turn || told.try_recv().is_err(), "PREMISE: the GPU stands");
                drop(held);
                assert!(!held_up, "in turn: {in_turn}");
            });
            match poll {
                Some(poll) => poll.through(),
                None => told.recv_timeout(IN_TIME).expect("told once the GPU is through").expect("no loss"),
            }
        }
    }

    // 🚨A wait no caller stays for holds up no body: a screen asks one of
    // every frame it draws, and the GPU takes as long over it as it takes
    // (`EngineThread` has what stood behind it). A map answers inside the
    // poll that sees it done, and this one stays there — the poll in the
    // driver's call still — till the test has seen a body through, its
    // submit and all.
    #[test]
    fn a_wait_no_caller_stays_for_holds_up_no_body() {
        use std::sync::mpsc;
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (began, begun) = mpsc::channel();
        let (tell, told) = mpsc::channel();
        let buffer = engine.readback(4);
        let got_through = std::thread::scope(|scope| {
            let (let_go, released) = mpsc::channel::<()>();
            buffer.map_async(wgpu::MapMode::Read, .., move |_| {
                let _ = began.send(());
                let _ = released.recv_timeout(std::time::Duration::from_secs(60));
            });
            engine.done_then(move |done| {
                let _ = tell.send(done);
            });
            begun.recv_timeout(IN_TIME).expect("the poll saw the map done");
            let (through, went) = mpsc::channel();
            scope.spawn(move || {
                engine.on_thread(|| engine.queue.submit([encoder(engine).finish()]));
                let _ = through.send(());
            });
            let got_through = went.recv_timeout(IN_TIME).is_ok();
            assert!(told.try_recv().is_err(), "told before its poll came back");
            let _ = let_go.send(());
            got_through
        });
        assert!(got_through, "a body stood behind a wait no caller stayed for");
        assert_eq!(told.recv_timeout(IN_TIME), Ok(Ok(())));
    }

    // How a wait no caller stays for went where it finished is kept under
    // its number for its caller to take, once (`gpu_engine_done_waited`):
    // the time it stood in turn on the engine's thread behind a body, and
    // apart from it the time its poll stood in the driver — here inside a
    // map's answer — which a screen's finish says apart (🗣️관제 2026-11-24,
    // card the-galaxy-tab-canvas-went-slow-on-build-1095: 「FINISH 넷으로」).
    #[test]
    fn how_a_wait_went_is_kept_for_its_caller_to_take_once() {
        use super::{gpu_engine_done_then, gpu_engine_done_waited, gpu_engine_stand_hold, gpu_engine_stand_let};
        use std::sync::{Mutex, PoisonError};
        use std::time::{Duration, Instant};
        static TOLD: Mutex<Vec<(u64, bool)>> = Mutex::new(Vec::new());
        extern "C" fn then(wait: u64, finished: bool) {
            TOLD.lock().unwrap_or_else(PoisonError::into_inner).push((wait, finished));
        }
        let told = |wait| TOLD.lock().unwrap_or_else(PoisonError::into_inner).iter().find(|it| it.0 == wait).copied();
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (stood, in_the_driver) = (Duration::from_millis(300), Duration::from_millis(600));
        let buffer = engine.readback(4);
        // SAFETY: `engine` is live.
        let stand = unsafe { gpu_engine_stand_hold(engine) };
        buffer.map_async(wgpu::MapMode::Read, .., move |_| std::thread::sleep(in_the_driver));
        let wait = 0x5eed_0001;
        // SAFETY: `engine` is live; `then` any thread may call.
        unsafe { gpu_engine_done_then(engine, Listener::of(then), wait) };
        std::thread::sleep(stood);
        // SAFETY: `stand` is let go of once.
        assert!(unsafe { gpu_engine_stand_let(stand) }, "⛔premise: the wait stood behind the stand");
        let deadline = Instant::now() + IN_TIME;
        while told(wait).is_none() {
            assert!(Instant::now() < deadline, "the wait was never told");
            std::thread::sleep(Duration::from_millis(1));
        }
        assert_eq!(told(wait), Some((wait, true)));
        let mut into = [0u64; 2];
        // SAFETY: `engine` is live and `into` holds two words.
        assert!(unsafe { gpu_engine_done_waited(engine, wait, into.as_mut_ptr()) }, "kept for its caller");
        let [queued, polled] = into.map(Duration::from_micros);
        assert!(queued >= stood - Duration::from_millis(50), "it stood in turn behind the body: {queued:?}");
        assert!(polled >= in_the_driver - Duration::from_millis(50), "its poll stood in the driver: {polled:?}");
        // SAFETY: as above.
        assert!(!unsafe { gpu_engine_done_waited(engine, wait, into.as_mut_ptr()) }, "taken, kept no more");
    }

    // 🚨A wait within a bound (H121-Q3, 유저 2026-12-04): its caller stays
    // that long and no longer — false past it, behind a body that stands in
    // turn longer, and true once the GPU is through, well inside it.
    #[test]
    fn a_wait_within_a_bound_stays_that_long_and_no_longer() {
        use super::{gpu_engine_done_within, gpu_engine_stand_hold, gpu_engine_stand_let};
        use std::time::{Duration, Instant};
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let bound = Duration::from_millis(40);
        // SAFETY: `engine` is live.
        let stand = unsafe { gpu_engine_stand_hold(engine) };
        let asked = Instant::now();
        // SAFETY: as above.
        let finished = unsafe { gpu_engine_done_within(engine, bound.as_micros() as u64) };
        let stayed = asked.elapsed();
        assert!(!finished, "the body before it stood longer than the bound");
        assert!(stayed >= bound, "it stayed the bound out: {stayed:?}");
        // SAFETY: `stand` is let go of once.
        assert!(unsafe { gpu_engine_stand_let(stand) }, "and no longer: it came back while the body stood");
        let deadline = Instant::now() + IN_TIME;
        // SAFETY: as above.
        while !unsafe { gpu_engine_done_within(engine, bound.as_micros() as u64) } {
            assert!(Instant::now() < deadline, "the GPU was never through");
        }
    }

    // 🚨A wait no caller stays for is told at its limit that the GPU did
    // not finish (🗣️관제 2026-11-08: 「멈춘 화면보다 이름 있는 실패」) —
    // whatever its poll does, which has no limit of its own (`polled` has
    // why): this one stays in the driver's call, inside a map's answer,
    // till the test has been told. Each by its own limit, from when it
    // was asked: two asked together are told together, not one limit
    // after another. And the engine stands.
    #[test]
    fn a_wait_no_caller_stays_for_is_told_at_its_limit_whatever_its_poll_does() {
        use std::sync::mpsc;
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (let_go, released) = mpsc::channel::<()>();
        let (tell, told) = mpsc::channel();
        let buffer = engine.readback(4);
        buffer.map_async(wgpu::MapMode::Read, .., move |_| {
            let _ = released.recv_timeout(std::time::Duration::from_secs(60));
        });
        let limit = std::time::Duration::from_secs(1);
        for _ in 0..2 {
            let tell = tell.clone();
            engine.done_within(limit, move |done| {
                let _ = tell.send((done, std::time::Instant::now()));
            });
        }
        let late = Err("the GPU did not finish within 1s".to_string());
        let (first, at) = told.recv_timeout(IN_TIME).expect("the first was told");
        let (second, after) = told.recv_timeout(IN_TIME).expect("the second was told");
        assert_eq!((first, second), (late.clone(), late));
        assert!(after - at < limit / 2, "the second was told {:?} after the first", after - at);
        let _ = let_go.send(());
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
    }

    // 🚨Letting an engine go waits for no poll under way (`Engine::polls`
    // has what it does wait for): this one stays in the driver's call,
    // inside a map's answer, till the test has seen the engine closed. The
    // wait is told once its poll is back all the same, and the poll's own
    // hold on the device is gone by then.
    //
    // ⚠️The buffer is the test's till the poll is back: dropped with its
    // map unanswered it answers where it is dropped — on the test's
    // thread, no poll in the driver at all, and the test green by nothing
    // (🔬2026-11-14, so written first: a minute, the answer's own wait).
    #[test]
    fn an_engine_is_let_go_of_with_a_poll_still_in_the_driver() {
        use std::sync::mpsc;
        let _turn = a_device_of_its_own();
        let engine = opened(Engine::open_first);
        assert!(!engine.is_null(), "{}", last_error());
        let (began, begun) = mpsc::channel();
        let (let_go, released) = mpsc::channel::<()>();
        let (tell, told) = mpsc::channel();
        // SAFETY: opened above, live.
        let buffer = unsafe { (*engine).readback(4) };
        buffer.map_async(wgpu::MapMode::Read, .., move |_| {
            let _ = began.send(std::thread::current().id());
            let _ = released.recv_timeout(std::time::Duration::from_secs(60));
        });
        let tells = move |done| {
            let _ = tell.send(done);
        };
        // SAFETY: opened above, live.
        unsafe { (*engine).done_then(tells) };
        let polled_on = begun.recv_timeout(IN_TIME).expect("the poll saw the map done");
        assert_ne!(polled_on, std::thread::current().id(), "the map answered here, in no poll");
        let (closed, went) = mpsc::channel();
        let made = engine as usize;
        std::thread::spawn(move || {
            // SAFETY: opened above, closed once.
            unsafe { gpu_engine_close(made as *mut Engine) };
            let _ = closed.send(());
        });
        let let_go_of = went.recv_timeout(IN_TIME).is_ok();
        let polling_still = told.try_recv().is_err();
        let _ = let_go.send(());
        assert!(let_go_of, "the engine's let-go stood behind a poll under way");
        assert!(polling_still, "the poll was back before the engine was let go of");
        assert_eq!(told.recv_timeout(IN_TIME), Ok(Ok(())));
    }

    #[test]
    fn a_call_past_its_limit_is_answered_why_and_one_within_it_by_its_answer() {
        use std::time::{Duration, Instant};
        // A call that holds till this test lets it go: a driver's open that
        // never answers (`answered_within` has why that is the call's own).
        let (hold, held) = std::sync::mpsc::channel::<()>();
        let asked = Instant::now();
        let past = super::answered_within(Duration::from_millis(50), move || held.recv().is_ok());
        assert_eq!(past, Err("no answer within 50ms".to_owned()));
        assert!(asked.elapsed() < Duration::from_secs(5), "it waited past its limit");
        // The thread it was asked on ends as the call does.
        drop(hold);
        assert_eq!(super::answered_within(Duration::from_secs(5), || 7), Ok(7));
        let panicked = super::answered_within(Duration::from_secs(5), || -> u8 { panic!("asked") });
        assert_eq!(panicked, Err("the call panicked".to_owned()));
    }

    #[test]
    fn an_open_waits_the_apps_thirty_seconds_or_what_a_test_run_said() {
        use std::time::Duration;
        assert_eq!(super::open_limit(), Duration::from_secs(30));
        // More than the app's: the other tests open their engines meanwhile.
        super::gpu_engine_debug_opens_within(75);
        assert_eq!(super::open_limit(), Duration::from_secs(75));
        super::gpu_engine_debug_opens_within(0);
        assert_eq!(super::open_limit(), super::WAIT_LIMIT);
    }

    #[test]
    fn a_wait_past_its_limit_says_the_gpu_did_not_finish_and_the_engine_stands() {
        const SIDE: u64 = 64 << 20;
        let engine = first_engine();
        let buffer = |usage| {
            engine.device.create_buffer(&wgpu::BufferDescriptor {
                label: None,
                size: SIDE,
                usage,
                mapped_at_creation: false,
            })
        };
        let from = buffer(wgpu::BufferUsages::COPY_SRC);
        let to = buffer(wgpu::BufferUsages::COPY_DST);
        // Another test's wait on the shared engine can have waited this copy
        // out, and a GPU can finish one before the poll: some round is late.
        let late = (0..64).any(|_| {
            let mut encoder = engine
                .device
                .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
            for _ in 0..16 {
                encoder.copy_buffer_to_buffer(&from, 0, &to, 0, SIDE);
            }
            engine.queue.submit([encoder.finish()]);
            engine.wait_within(std::time::Duration::ZERO).is_none()
        });
        assert!(late, "every wait of no time found the GPU done");
        assert_eq!(last_error(), "the GPU did not finish within 0ns");
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
    }

    // Card the-composite-takes-longer-than-thirty-seconds-on-linuxs-
    // software-gpu: whoever waits for this engine's GPU waits as long as its
    // kind is given — and a GPU of a card's no longer than it was.
    #[test]
    fn a_gpu_the_cpu_stands_in_for_is_waited_for_longer() {
        use super::{CPU_WAIT_LIMIT, WAIT_LIMIT, limit_on};
        let kinds = [
            wgpu::DeviceType::DiscreteGpu,
            wgpu::DeviceType::IntegratedGpu,
            wgpu::DeviceType::VirtualGpu,
            wgpu::DeviceType::Other,
        ];
        assert_eq!(kinds.map(limit_on), [WAIT_LIMIT; 4]);
        assert_eq!(limit_on(wgpu::DeviceType::Cpu), CPU_WAIT_LIMIT);
        assert!(CPU_WAIT_LIMIT > WAIT_LIMIT);
        let engine = first_engine();
        assert_eq!(engine.gpu_limit, limit_on(engine.adapter.get_info().device_type));
    }

    fn encoder(engine: &Engine) -> wgpu::CommandEncoder {
        engine.device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default())
    }

    // 🚨A device that is gone ends no process: every wait on it fails by
    // name, and what panicked on one — a buffer filled, a copy naming a
    // buffer of it (`Refusals` has the measurement) — returns.
    #[test]
    fn a_device_that_is_gone_fails_every_wait_by_name_and_panics_nowhere() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let before = engine.filled("before", &[1, 2, 3, 4], wgpu::BufferUsages::COPY_SRC);
        assert_eq!(engine.read_buffer(&before), Some(vec![1, 2, 3, 4]), "{}", last_error());
        assert!(!engine.gone());
        engine.device.destroy();
        assert_eq!(engine.wait(), None, "a wait on a device destroyed came back done");
        assert_eq!(last_error(), "the graphics device is gone: Destroyed");
        assert!(engine.gone());
        // The first word of it stays, whatever is said after.
        engine.refusals.lose("a word said after".to_owned());
        // The two that panicked.
        let after = engine.filled("after", &[5, 6, 7, 8], wgpu::BufferUsages::COPY_SRC);
        assert_eq!(engine.read_buffer(&before), None);
        assert_eq!(engine.read_buffer(&after), None);
        assert_eq!(last_error(), "the graphics device is gone: Destroyed");
        // What returned as if it had worked still does, and the wait tells.
        engine.queue.write_buffer(&before, 0, &[0; 4]);
        engine.queue.submit([encoder(&engine).finish()]);
        assert_eq!(engine.wait(), None);
        assert_eq!(last_error(), "the graphics device is gone: Destroyed");
    }

    // 🚨A done behind a submit the device refused is told it is gone, by
    // name (`polled`'s 🚨): wgpu numbers the refused one all the same, and
    // a wait that names that number fails by another word.
    #[test]
    fn a_done_behind_a_submit_a_gone_device_refused_is_told_it_is_gone() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        engine.queue.submit([encoder(&engine).finish()]);
        assert_eq!(done_here(&engine), Ok(()), "{}", last_error());
        engine.device.destroy();
        engine.queue.submit([encoder(&engine).finish()]);
        assert_eq!(done_here(&engine), Err("the graphics device is gone: Destroyed".to_owned()));
    }

    // 🚨A done behind a body handed over unwaited that failed on a device
    // destroyed before anything heard it is told the device is gone, by
    // name — not that the body failed (`done_waited`'s 🚨): the app shoots
    // a shot again on the next engine by those words.
    #[test]
    fn a_done_behind_a_body_a_gone_device_failed_is_told_it_is_gone() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        engine.device.destroy();
        engine.posted(|| fail("its buffer is invalid"));
        assert_eq!(done_here(&engine), Err("the graphics device is gone: Destroyed".to_owned()));
    }

    // 🚨An error no scope catches is the next wait's failure, by name, told
    // once — the engine stands, and its thread with it.
    #[test]
    fn an_error_no_scope_catches_fails_the_next_wait_and_is_told_once() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
        let small = engine.readback(4);
        let source = engine.filled("source", &[1, 2, 3, 4], wgpu::BufferUsages::COPY_SRC);
        let mut encoder = encoder(&engine);
        // Eight bytes of a buffer of four: refused where the copy is named.
        encoder.copy_buffer_to_buffer(&source, 0, &small, 0, 8);
        engine.queue.submit([encoder.finish()]);
        let first = engine.refusals.noted().expect("the device took the copy");
        // One more, of another copy: the first is the one told.
        let mut onto_itself = self::encoder(&engine);
        onto_itself.copy_buffer_to_buffer(&small, 0, &small, 0, 4);
        let _ = onto_itself.finish();
        assert_eq!(engine.wait(), None, "the wait passed the refusal by");
        assert_eq!(last_error(), format!("the device refused: {first}"));
        assert_eq!(engine.refusals.noted(), None);
        assert!(!engine.gone());
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
        assert_eq!(engine.read_buffer(&source), Some(vec![1, 2, 3, 4]), "{}", last_error());
    }

    // 🚨A body its caller waits for behind an engine that takes no step
    // within the limit is taken back: its caller fails by name, the engine
    // is gone, and the body never runs — it comes to its turn, and does
    // nothing (the-ui-isolate-still-waits-for-the-gpu-in-places-Q2, 유저
    // 2026-11-25 「한도에서 실패로 돌아오게 고치고, 그 엔진을 잃은 것으로
    // 친다」). ↩️Its caller waited for as long as the thread took.
    #[test]
    fn a_body_not_begun_within_the_limit_is_taken_back_and_the_engine_is_gone() {
        use std::sync::Arc;
        use std::sync::atomic::{AtomicBool, Ordering};
        use std::time::Duration;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        // SAFETY: the engine is live.
        let stand = unsafe { super::gpu_engine_stand_hold(&engine) };
        let (ran, runs) = (Arc::new(AtomicBool::new(false)), Arc::new(AtomicBool::new(false)));

        let answered = engine.thread.run_lent_within(Duration::from_millis(200), || {
            runs.store(true, Ordering::SeqCst);
            7i32
        });

        // SAFETY: `stand` is let go of once.
        assert!(unsafe { super::gpu_engine_stand_let(stand) }, "it waited for the thread");
        assert_eq!(answered, -1, "the verb's failure");
        assert!(last_error().starts_with("the graphics device is gone: it took no step within"), "{}", last_error());
        assert!(engine.gone(), "taken for gone");
        // Its turn come and gone: a body behind it runs, this one never did.
        let after = Arc::clone(&ran);
        assert_eq!(engine.on_thread(move || after.store(true, Ordering::SeqCst)), ());
        assert!(ran.load(Ordering::SeqCst), "⛔premise: the thread went on");
        assert!(!runs.load(Ordering::SeqCst), "the body taken back ran");
    }

    // 🚨An engine taken for gone says what it stood in: each job under way,
    // where it was handed over and for how long — a compile beside it by
    // name. ↩️Only who waited was told (till 2026-12-23): 🔬main PC, a
    // landing gate's crate run, 844 red behind one job past the 30 s, and
    // whose it was could not be read.
    #[test]
    fn an_engine_taken_for_gone_says_what_it_stood_in_and_for_how_long() {
        use std::sync::mpsc;
        use std::time::Duration;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        // One that is through is under way no more.
        let through = line!() + 1;
        assert_eq!(engine.thread.run(|| 3), Some(3));
        let (hold, held) = mpsc::channel::<()>();
        let (compiles, compiled) = mpsc::channel::<()>();
        let compile = line!() + 1;
        engine.compiling.post(move || drop(compiled.recv()));
        let body = line!() + 1;
        engine.thread.post(move || drop(held.recv()));

        let answered = engine.thread.run_lent_within(Duration::from_millis(200), || 7i32);

        drop((hold, compiles));
        assert_eq!(answered, -1, "⛔premise: taken back");
        let why = last_error();
        let under_way = why.split_once("; under way: ").expect("it says").1;
        let told: Vec<_> = under_way.split(", ").collect();
        assert_eq!(told.len(), 2, "{why}");
        for (what, line) in [("a compile", compile), ("a body", body)] {
            let job = told.iter().find_map(|job| job.strip_prefix(what)).expect(&why);
            let (from, long) = job.split_once(" for ").expect(job);
            assert!(from.contains(&format!("device.rs:{line}:")), "{job}");
            let (long, millis) = long.strip_suffix("ms").map_or((long.trim_end_matches('s'), 1000.0), |long| (long, 1.0));
            assert!(long.parse::<f64>().expect(job) * millis >= 200.0, "{job}");
        }
        assert!(!under_way.contains(&format!("device.rs:{through}:")), "{why}");
    }

    // A kernel's compile is told by who asked for the kernel, not by the one
    // place every compile is handed over from.
    #[test]
    fn a_compile_under_way_is_told_by_who_asked_for_it() {
        use std::sync::mpsc;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (begins, begun) = mpsc::channel();
        let (hold, held) = mpsc::channel::<()>();
        let asked = line!() + 3;
        std::thread::scope(|scope| {
            scope.spawn(|| {
                engine.compiling(move |_| {
                    begins.send(()).expect("told");
                    drop(held.recv());
                });
            });
            begun.recv().expect("begun");
            let under_way = engine.thread.stands_in();
            drop(hold);
            assert!(under_way.starts_with("a compile from "), "{under_way}");
            assert!(under_way.contains(&format!("device.rs:{asked}:")), "{under_way}");
        });
    }

    // 🚨A body behind bodies that run and end is waited for, however long
    // they take in all: a thread at work is not one lost. ↩️Counted from
    // its hand-over (2026-11-25, never landed), it was taken back here, and
    // the engine with it.
    //
    // ⚠️Twice the limit in all, a step well inside it — and where a loaded
    // machine starved the thread of its steps, the body is taken back as
    // the limit says: that run proves nothing and is asked again on a
    // device of its own. The bodies' own starts tell which it was. ↩️Red
    // for such a run till 2026-12-20, only its room made wider: 🔬twice on
    // the main PC's landing gate, 90 ms of room beside a wide check (12-17,
    // lane plugin-proved-apart) and 300 ms beside a bundle's tests (12-20),
    // six lanes' gates to run again for it.
    #[test]
    fn a_body_behind_bodies_that_end_is_waited_for_past_the_limit() {
        use std::sync::{Arc, Mutex};
        use std::time::{Duration, Instant};
        let turn = a_device_of_its_own();
        let (body, limit) = (Duration::from_millis(100), Duration::from_millis(400));
        for _ in 0..10 {
            let engine = turn.engine();
            let steps = Arc::new(Mutex::new(vec![Instant::now()]));
            for _ in 0..8 {
                let steps = Arc::clone(&steps);
                engine.thread.post(move || {
                    steps.lock().unwrap().push(Instant::now());
                    std::thread::sleep(body);
                });
            }
            let answered = engine.thread.run_lent_within(limit, || 7i32);
            if answered == 7 {
                assert!(!engine.gone());
                return;
            }
            let mut steps = steps.lock().unwrap().clone();
            steps.push(Instant::now());
            let rest = steps.windows(2).map(|pair| pair[1] - pair[0]).max();
            assert!(rest >= Some(limit / 2), "taken back from a thread at work: {rest:?} its longest rest");
        }
        panic!("⛔premise: a thread that steps within the limit, once in ten runs");
    }

    // 🚨A body on the tests' shared engine behind a submit that waits for a
    // test's own device is waited for past the limit: its thread stands for
    // that test, not for the GPU (`held_for_a_test`). ↩️It was taken back
    // there, the shared engine taken for gone and every test after it red
    // (🔬2026-11-26, 652 of 1,303 on a heavy machine).
    #[test]
    fn a_body_behind_a_submit_that_waits_for_a_tests_own_device_is_waited_for() {
        use std::time::Duration;
        let shared = first_engine();
        let turn = a_device_of_its_own();
        let submitting = std::thread::spawn(move || shared.queue.submit(std::iter::empty()));
        // Asked once a submit waits on the engine's thread for this test's
        // device: asked before, the body goes ahead of it and is answered.
        // ↩️Asked 50 ms after the submit's thread began — 🔬1 of 4 release
        // runs red on the main PC (12-16, card
        // the-engine-lib-tests-crashed-once-with-an-access-violation).
        let since = std::time::Instant::now();
        while crate::testing::submits_waiting() == 0 {
            assert!(since.elapsed() < Duration::from_secs(10), "⛔premise: the submit waits");
            std::thread::sleep(Duration::from_millis(1));
        }
        let asking =
            std::thread::spawn(move || shared.thread.run_lent_within(Duration::from_millis(100), || 7i32));
        std::thread::sleep(Duration::from_millis(500));
        assert!(!asking.is_finished(), "answered while the test held its device: taken back");

        drop(turn);
        submitting.join().expect("the submit");
        assert_eq!(asking.join().expect("the body"), 7);
        assert!(!shared.gone(), "taken for gone");
    }

    // 🚨A lock of the engine's held through a wait fails where a test runs
    // (`NoWaitHeld`) — a caller's wait for the engine's thread, and a
    // body's for the GPU, where it stands aside: what would stand two
    // bodies off now and then fails every time.
    #[test]
    #[should_panic(expected = "a lock of the engine's is held through a wait")]
    fn a_lock_held_through_a_wait_for_the_engine_s_thread_fails() {
        let _held = NoWaitHeld::now();
        first_engine().on_thread(|| ());
    }

    // The same of a caller's write of the queue's, and its submit: each
    // waits for the engine's thread (`Queue::waits_for_its_thread`).
    #[test]
    #[should_panic(expected = "a lock of the engine's is held through a wait")]
    fn a_lock_held_through_a_write_of_the_queue_s_fails() {
        let engine = first_engine();
        let written = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("written"),
            size: 4,
            usage: wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let _held = NoWaitHeld::now();
        engine.queue.write_buffer(&written, 0, &[0; 4]);
    }

    #[test]
    #[should_panic(expected = "a lock of the engine's is held through a wait")]
    fn a_lock_held_through_a_submit_of_the_queue_s_fails() {
        let engine = first_engine();
        let encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        let _held = NoWaitHeld::now();
        engine.queue.submit([encoder.finish()]);
    }

    #[test]
    fn a_lock_held_through_a_body_s_wait_for_the_gpu_fails() {
        let engine = first_engine();
        let failed = engine.on_thread(|| {
            let _held = NoWaitHeld::now();
            let waited = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| engine.wait()));
            waited.is_err().then_some(())
        });
        assert_eq!(failed, Some(()), "the wait failed, the lock held");
        assert_eq!(engine.on_thread(|| engine.wait()), Some(()), "and one with none held waits");
    }

    // 🚨A poll is a step of its engine's: a body whose waits for the GPU
    // answer holds no caller to the limit, however long it holds the
    // thread (`EngineThread::steps`).
    #[test]
    fn a_poll_and_a_pages_job_are_steps_of_the_engine() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let before = engine.thread.steps();
        assert_eq!(engine.wait(), Some(()));
        let polled = engine.thread.steps();
        assert!(polled > before, "a poll: {before} → {polled}");
        assert_eq!(engine.on_pages_thread(|| Some(())), Some(()));
        assert!(engine.thread.steps() > polled, "a pages job");
    }

    // 🚨A stand says whether it still stood when it was let go: a wait for
    // the thread asked meanwhile finds it run out — what every test of a
    // body that waits for no turn reads by (`gpu_engine_stand_hold`).
    #[test]
    fn a_stand_let_go_says_whether_it_still_stood() {
        use super::{Stand, gpu_engine_stand_let, hands_bytes};
        use std::time::Duration;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let (stood, stands) = Stand::within(Duration::from_secs(10));
        engine.posted(stands);
        // SAFETY: handed out here, and let go of once.
        assert!(unsafe { gpu_engine_stand_let(hands_bytes(stood)) }, "let go while it stood");
        let (ran_out, stands) = Stand::within(Duration::from_millis(100));
        engine.posted(stands);
        // A wait for the thread: behind the stand till it ran out.
        engine.on_thread(|| ());
        // SAFETY: as above.
        assert!(!unsafe { gpu_engine_stand_let(hands_bytes(ran_out)) }, "it ran out under a wait for the thread");
    }

    // 🚨A body begun is waited for however long it takes, past the limit:
    // what it borrows is its caller's. ⏳Q2's second step leaves such a body
    // behind on its thread, once it owns what it is handed.
    #[test]
    fn a_body_begun_is_waited_for_past_the_limit() {
        use std::sync::mpsc;
        use std::time::Duration;
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let limit = Duration::from_millis(100);
        // Held till the body says it began — it is the begun one's wait
        // that is asked here — and let go before it goes on. The thread
        // stands past the limit first, taking no step: unheld, the body
        // would be taken back before it began.
        let held = crate::testing::holding_its_bodies(engine.thread.number);
        let (stand, stands) = super::Stand::within(Duration::from_secs(10));
        engine.posted(stands);
        let ((began, begun), (let_go, lets_go)) = (mpsc::channel::<()>(), mpsc::channel::<()>());
        let letting = std::thread::spawn(move || {
            std::thread::sleep(limit * 3);
            let _ = stand.0.send(());
            let _ = begun.recv();
            drop(held);
            let _ = let_go.send(());
        });
        let answered = engine.thread.run_lent_within(limit, || {
            let _ = began.send(());
            let _ = lets_go.recv();
            // Past the limit, no step taken and nothing held.
            std::thread::sleep(limit * 4);
            7i32
        });
        // Before the join: a body taken back is forgotten, its word to the
        // helper with it, and the helper would wait for it for good.
        assert_eq!(answered, 7);
        letting.join().unwrap();
        assert!(!engine.gone());
    }

    // 🚨An engine whose thread for polls ended — as it does under a poll
    // wgpu cannot go on from — is gone: no wait comes back from it, and the
    // app is told so as of a device lost.
    #[test]
    fn an_engine_whose_thread_ended_is_gone() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let ended = engine.polls.run(|| -> () { panic!("as wgpu's poll does") });
        assert_eq!(ended, None);
        // Ended by its own word, said before the run above is answered.
        // ↩️Till 2026-11-14 the thread itself ended with the panic, and a
        // wait asked at once was at times handed to it still unwinding, and
        // told it never answered — 1 run in 20 in release (2026-11-12).
        assert!(!engine.gone(), "gone before a wait found the thread ended");
        assert_eq!(engine.wait(), None);
        assert_eq!(last_error(), "the engine's thread is gone");
        assert!(engine.gone());
        // 🚨And a body handed to it still runs: a verb's body runs nowhere
        // else, and fails there by the device that is gone.
        assert_eq!(engine.on_thread(|| engine.wait()), None);
        assert_eq!(last_error(), "the engine's thread is gone");
    }

    // 🚨A run whose work panicked is answered once the thread has said it
    // ended, and not before (`EngineThread::till_it_ends` has what a wait
    // asked in between was told). What the panic carried is let go of
    // between the two, and this one's stops there till the test has seen
    // that no answer came.
    #[test]
    fn a_run_whose_work_panicked_is_answered_once_the_thread_said_it_ended() {
        use std::sync::mpsc;
        struct Stops(mpsc::Sender<()>, mpsc::Receiver<()>);
        impl Drop for Stops {
            fn drop(&mut self) {
                let _ = self.0.send(());
                let _ = self.1.recv_timeout(IN_TIME);
            }
        }
        let thread = super::EngineThread::start("a job").expect("a thread");
        let ((stopped, stops), (goes, go), (answered, answer)) = (mpsc::channel(), mpsc::channel(), mpsc::channel());
        std::thread::scope(|scope| {
            let thread = &thread;
            scope.spawn(move || {
                let ran = thread.run(move || -> () { std::panic::panic_any(Stops(stopped, go)) });
                let _ = answered.send((ran, thread.ended.load(std::sync::atomic::Ordering::Acquire)));
            });
            stops.recv_timeout(IN_TIME).expect("the panic unwound");
            let early = answer.recv_timeout(std::time::Duration::from_millis(300));
            let _ = goes.send(());
            assert!(early.is_err(), "answered before the thread said it ended: {early:?}");
        });
        assert_eq!(answer.recv_timeout(IN_TIME), Ok((None, true)));
    }

    // 🚨A verb's body runs on the engine's thread, whatever thread calls the
    // verb (the-ui-thread-never-enters-the-driver; `EngineThread` has why)
    // — as a call: it borrows what its caller holds, fails by its caller's
    // last error, and its waits, and the compiles it waits for, are counted
    // on its caller's thread (the app's pin of the kernels the thread its
    // frames are built on waits for reads that count there).
    #[test]
    fn a_body_runs_on_the_engines_thread_as_a_call_of_its_callers() {
        use crate::kernels::shared::{gpu_engine_kernels_built_here, pipeline};
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let mut lent = vec![1, 2, 3];
        let _: Option<()> = fail("the caller's own");
        let (waited, built) = (super::gpu_engine_waits_here(), gpu_engine_kernels_built_here());
        let on = engine.on_thread(|| {
            lent.push(4);
            assert_eq!(last_error(), "the caller's own");
            let _: Option<()> = fail("the body's");
            // Its wait, and a body it hands the thread, run where it is:
            // handed over, each would wait for itself.
            assert_eq!(engine.wait(), Some(()));
            let here = std::thread::current().id();
            assert_eq!(engine.on_thread(|| std::thread::current().id()), here);
            let source = "@compute @workgroup_size(1)\nfn main() {}\n// device.rs, a body's own";
            let _ = pipeline(&engine, &[source], "main");
            here
        });
        assert_ne!(on, std::thread::current().id());
        assert_eq!(lent, [1, 2, 3, 4]);
        assert_eq!(last_error(), "the body's");
        assert_eq!(super::gpu_engine_waits_here(), waited + 1);
        assert_eq!(gpu_engine_kernels_built_here(), built + 1);
    }

    // A panic of a body's is its caller's, as it was on the caller's thread
    // — the engine's thread goes on to the next, and has not ended.
    #[test]
    fn a_bodys_panic_is_its_callers_and_the_thread_goes_on() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let body = || engine.on_thread(|| -> () { panic!("the body's own") });
        let why = std::panic::catch_unwind(std::panic::AssertUnwindSafe(body))
            .expect_err("the panic stayed on the engine's thread");
        assert_eq!(why.downcast_ref::<&str>(), Some(&"the body's own"));
        assert_eq!(engine.on_thread(|| 7), 7);
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
    }

    // 🚨A hand on the device is counted on the thread that takes it — a
    // body's on the engine's thread, and none of it on its caller's: what
    // the app's pin holds at none on the thread its frames are built on.
    #[test]
    fn a_hand_on_the_device_is_counted_on_the_thread_that_takes_it() {
        let turn = a_device_of_its_own();
        let engine = turn.engine();
        let entered = super::gpu_engine_device_entered_here;
        let before = entered();
        let small = engine.readback(4);
        assert_eq!(entered(), before + 1, "a buffer made");
        engine.queue.write_buffer(&small, 0, &[0; 4]);
        assert_eq!(entered(), before + 2, "a buffer written");
        engine.on_thread(|| {
            let small = engine.readback(4);
            engine.queue.write_buffer(&small, 0, &[0; 4]);
        });
        assert_eq!(entered(), before + 2, "a body's hand is the engine's thread's");
    }

    /// Whether a body gets through `engine`'s thread within `within` while
    /// one handed there before it is in `waits`, which returns once it is
    /// let go.
    fn a_body_gets_through_behind(
        engine: &Engine,
        within: std::time::Duration,
        waits: impl FnOnce(std::sync::mpsc::Receiver<()>) + Send,
    ) -> bool {
        let (let_go, released) = std::sync::mpsc::channel::<()>();
        let (began, begun) = std::sync::mpsc::channel();
        let (through, went) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(move || {
                engine.on_thread(|| {
                    let _ = began.send(());
                    waits(released);
                })
            });
            begun.recv().expect("the body that waits began");
            scope.spawn(move || {
                engine.on_thread(|| ());
                let _ = through.send(());
            });
            let got_through = went.recv_timeout(within).is_ok();
            let _ = let_go.send(());
            got_through
        })
    }

    /// Long enough for a body that is held up by nothing.
    const IN_TIME: std::time::Duration = std::time::Duration::from_secs(20);

    // 🚨A body that waits for a compile leaves the engine's thread to the
    // bodies behind it (🗣️관제 2026-11-14 01:21,
    // the-ui-thread-never-enters-the-driver: 「새 멈춤을 만들고 다음 단계로
    // 가지 않는다」; `EngineThread` has why) — and goes on where it was, the
    // engine's thread to itself still.
    #[test]
    fn a_body_that_waits_for_a_compile_holds_up_no_body_behind_it() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let got_through = a_body_gets_through_behind(engine, IN_TIME, |released| {
            let here = std::thread::current().id();
            engine.compiling(move |_| {
                let _ = released.recv_timeout(std::time::Duration::from_secs(60));
            });
            // Its wait, and a body it hands the thread, run where it is.
            assert_eq!(engine.on_thread(|| std::thread::current().id()), here);
            assert_eq!(engine.wait(), Some(()), "{}", last_error());
        });
        assert!(got_through, "a body waited behind one that waits for a compile");
        // The thread that took the turn is the engine's from there on.
        assert_eq!(engine.on_thread(|| 7), 7);
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
        // And the one that stood aside takes no job till a turn is left it
        // (↩️it ended with its body, till 2026-11-15): one body at a time
        // again, the next behind one that waits for no compile.
        let a_moment = std::time::Duration::from_millis(300);
        let got_through = a_body_gets_through_behind(engine, a_moment, |released| {
            let _ = released.recv_timeout(std::time::Duration::from_secs(60));
        });
        assert!(!got_through, "two threads took the engine's jobs at once");
    }

    // 🚨A body that waits for the GPU leaves the engine's thread to the
    // bodies behind it, as one that waits for a compile (🗣️관제 2026-11-15
    // 13:52, the-ui-thread-never-enters-the-driver: 「1c 가 폴을 폴 스레드로
    // 옮긴 것의 남은 반쪽이다」; `EngineThread` has what stood behind one).
    // Its poll stays in the driver's call, inside a map's answer — as
    // `a_wait_no_caller_stays_for_holds_up_no_body`'s does — till the test
    // has seen a body through.
    #[test]
    fn a_body_that_waits_for_the_gpu_holds_up_no_body_behind_it() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let got_through = a_body_gets_through_behind(engine, IN_TIME, |released| {
            let here = std::thread::current().id();
            let buffer = engine.readback(4);
            buffer.map_async(wgpu::MapMode::Read, .., move |_| {
                let _ = released.recv_timeout(std::time::Duration::from_secs(60));
            });
            assert_eq!(engine.wait(), Some(()), "{}", last_error());
            // What it hands the thread after its wait runs where it is.
            assert_eq!(engine.on_thread(|| std::thread::current().id()), here);
        });
        assert!(got_through, "a body waited behind one that waits for the GPU");
        // The thread that took the turn is the engine's from there on.
        assert_eq!(engine.on_thread(|| 7), 7);
        assert_eq!(engine.wait(), Some(()), "{}", last_error());
    }

    // 🚨A body that waits with none handed behind it wakes no other
    // thread: the turn it left is its own again as it ends (`Turns` has
    // what a thread woken at every wait cost a save) — before its caller
    // has the answer to hand the next body by (`Turns::back`). Bodies that
    // each wait, one after another, run on one thread — the first of them
    // through a wait long enough for the thread made at it to be up: that
    // one takes no turn with no job behind the wait (`Turns::taken`).
    #[test]
    fn a_body_that_waits_with_none_behind_it_keeps_the_engine_s_thread() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let long = std::time::Duration::from_millis(300);
        let ran_on: std::collections::HashSet<_> = (0..6)
            .map(|nth| {
                engine.on_thread(|| {
                    if nth == 0 {
                        engine.compiling(move |_| std::thread::sleep(long));
                    }
                    assert_eq!(engine.wait(), Some(()), "{}", last_error());
                    std::thread::current().id()
                })
            })
            .collect();
        assert_eq!(ran_on.len(), 1, "threads that ran six bodies that each waited, none behind");
    }

    // 🚨Nor is a thread made for each body that gets through behind a
    // wait: the one that left its turn and found it taken waits for a turn
    // left, and takes the next (`Turns` has what a thread made at every
    // wait cost a stroke). Three bodies through, each behind a wait: one
    // thread more than the engine began with.
    #[test]
    fn a_thread_that_found_its_turn_taken_takes_the_next_one_left() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        for round in 0..3 {
            let got_through = a_body_gets_through_behind(engine, IN_TIME, |released| {
                let buffer = engine.readback(4);
                buffer.map_async(wgpu::MapMode::Read, .., move |_| {
                    let _ = released.recv_timeout(std::time::Duration::from_secs(60));
                });
                assert_eq!(engine.wait(), Some(()), "{}", last_error());
            });
            assert!(got_through, "a body waited behind one that waits for the GPU, round {round}");
        }
        // Every body is back: a thread holds the turn, and the rest wait.
        assert_eq!(engine.on_thread(|| 7), 7);
        let spare = engine.thread.turns.0.lock().unwrap().spare;
        assert_eq!(spare, 1, "threads that wait for a turn, three bodies through behind a wait");
    }

    // 🚨Nor behind two that wait at once: where the thread a turn would be
    // left to is in a wait of its own still, one is made — an engine has
    // as many threads as bodies under way at once. Each body here is
    // handed once the one ahead is in its wait: the turn left before it
    // came is taken as it is handed (`Turns::handed`).
    #[test]
    fn a_body_gets_through_behind_two_that_wait_at_once() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        // A wait gone through first: a thread is there that waits for a
        // turn.
        engine.on_thread(|| assert_eq!(engine.wait(), Some(()), "{}", last_error()));
        let (let_go, released) = std::sync::mpsc::channel::<()>();
        let (began, begun) = std::sync::mpsc::channel();
        let (through, went) = std::sync::mpsc::channel();
        let got_through = std::thread::scope(|scope| {
            let first = began.clone();
            scope.spawn(move || {
                engine.on_thread(|| {
                    // Its poll stays in the driver's call — where it says
                    // it began: in its wait, its turn left — till the test
                    // has seen a body through, and the next body's wait
                    // behind it.
                    let buffer = engine.readback(4);
                    buffer.map_async(wgpu::MapMode::Read, .., move |_| {
                        let _ = first.send(());
                        let _ = released.recv_timeout(std::time::Duration::from_secs(60));
                    });
                    assert_eq!(engine.wait(), Some(()), "{}", last_error());
                })
            });
            begun.recv_timeout(IN_TIME).expect("the first body that waits began");
            scope.spawn(move || {
                engine.on_thread(|| {
                    let _ = began.send(());
                    assert_eq!(engine.wait(), Some(()), "{}", last_error());
                })
            });
            begun.recv_timeout(IN_TIME).expect("the second body that waits began");
            scope.spawn(move || {
                engine.on_thread(|| ());
                let _ = through.send(());
            });
            let got_through = went.recv_timeout(IN_TIME).is_ok();
            let _ = let_go.send(());
            got_through
        });
        assert!(got_through, "a body waited behind two that wait for the GPU");
    }

    // 🚨And a body handed while the one ahead of it was not yet in its
    // wait is taken as that one leaves its turn
    // (`EngineThread::stands_aside`): no job handed after is there to wake
    // a thread for it.
    #[test]
    fn a_body_handed_before_the_wait_ahead_of_it_gets_through_at_that_wait() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        // A wait gone through first: a thread is there that waits for a
        // turn.
        engine.on_thread(|| assert_eq!(engine.wait(), Some(()), "{}", last_error()));
        let (let_go, released) = std::sync::mpsc::channel::<()>();
        let (began, begun) = std::sync::mpsc::channel();
        let (through, went) = std::sync::mpsc::channel();
        let got_through = std::thread::scope(|scope| {
            scope.spawn(move || {
                engine.on_thread(|| {
                    let _ = began.send(());
                    // In no wait till the next body is handed behind it —
                    // a failure by name where none is counted handed.
                    let asked = std::time::Instant::now();
                    while engine.thread.turns.0.lock().unwrap().queued == 0 {
                        let in_time = asked.elapsed() < IN_TIME;
                        assert!(in_time, "no body was counted handed behind this one");
                        std::thread::yield_now();
                    }
                    let buffer = engine.readback(4);
                    buffer.map_async(wgpu::MapMode::Read, .., move |_| {
                        let _ = released.recv_timeout(std::time::Duration::from_secs(60));
                    });
                    assert_eq!(engine.wait(), Some(()), "{}", last_error());
                })
            });
            begun.recv_timeout(IN_TIME).expect("the body that waits began");
            scope.spawn(move || {
                engine.on_thread(|| ());
                let _ = through.send(());
            });
            let got_through = went.recv_timeout(IN_TIME).is_ok();
            let _ = let_go.send(());
            got_through
        });
        assert!(got_through, "a body handed before a wait stood behind it");
    }

    // 🚨And a body that stood aside goes on only with its turn back: its
    // wait done while the body that took the turn is under way, it waits
    // for that one's end (🗣️브러시/렌더링 2026-12-09 07:07,
    // gpu-engine-done-and-screen-tests-flicker-under-load; ↩️it went on
    // beside till then — `EngineThread::stands_aside` has what that cost).
    #[test]
    fn a_body_that_stood_aside_goes_on_only_once_the_body_on_its_turn_is_through() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let long = std::time::Duration::from_secs(60);
        let (compiled, compile_ends) = std::sync::mpsc::channel::<()>();
        let (aside, stood) = std::sync::mpsc::channel();
        let (let_go, released) = std::sync::mpsc::channel::<()>();
        let (began, begun) = std::sync::mpsc::channel();
        let (went_on, gone_on) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(move || {
                engine.on_thread(|| {
                    engine.compiling(move |_| {
                        let _ = aside.send(());
                        let _ = compile_ends.recv_timeout(long);
                    });
                    let _ = went_on.send(());
                })
            });
            stood.recv_timeout(IN_TIME).expect("the body stood aside for its compile");
            scope.spawn(move || {
                engine.on_thread(|| {
                    let _ = began.send(());
                    let _ = released.recv_timeout(long);
                })
            });
            begun.recv_timeout(IN_TIME).expect("a body took the turn left");
            let _ = compiled.send(());
            let beside = gone_on.recv_timeout(std::time::Duration::from_millis(300)).is_ok();
            let _ = let_go.send(());
            let back = beside || gone_on.recv_timeout(IN_TIME).is_ok();
            assert!(!beside, "a body went on beside the body on its turn");
            assert!(back, "a body that stood aside never had its turn back");
        });
    }

    // 🚨And it has its turn back from a thread that kept the turn with no
    // job behind: that thread waits for its next job holding it, and the
    // body back from its wait hands it one (`EngineThread::stands_aside`).
    #[test]
    fn a_body_back_from_its_wait_has_the_turn_a_thread_kept_for_its_next_job() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (compiled, compile_ends) = std::sync::mpsc::channel::<()>();
        let (aside, stood) = std::sync::mpsc::channel();
        let (went_on, gone_on) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(move || {
                engine.on_thread(|| {
                    engine.compiling(move |_| {
                        let _ = aside.send(());
                        let _ = compile_ends.recv_timeout(std::time::Duration::from_secs(60));
                    });
                    let _ = went_on.send(());
                })
            });
            stood.recv_timeout(IN_TIME).expect("the body stood aside for its compile");
            // A body through on the turn left, and its thread past its end:
            // it keeps the turn for its next job.
            engine.on_thread(|| ());
            std::thread::sleep(std::time::Duration::from_millis(100));
            let _ = compiled.send(());
            let back = gone_on.recv_timeout(IN_TIME).is_ok();
            if !back {
                // The job that thread waits for, so the test ends.
                engine.on_thread(|| ());
            }
            assert!(back, "a body back from its wait waited for a job behind it");
        });
    }

    // 🗣️유저 2026-11-13 (the-wait-window-stands-seven-seconds-on-the-surface-Q1,
    // 「나란히 컴파일」): works side by side are under way at once and answer
    // in their order — and the body that waits for them leaves the engine's
    // thread to the bodies behind it, as one that waits for a compile.
    #[test]
    fn a_body_whose_works_run_side_by_side_holds_up_no_body_behind_it() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let got_through = a_body_gets_through_behind(engine, IN_TIME, |released| {
            let (meets, met) = std::sync::mpsc::channel::<()>();
            let works: [Box<dyn FnOnce() -> &'static str + Send>; 2] = [
                Box::new(move || {
                    let met = met.recv_timeout(std::time::Duration::from_secs(20)).is_ok();
                    let _ = released.recv_timeout(std::time::Duration::from_secs(60));
                    if met { "met the other" } else { "ran alone" }
                }),
                Box::new(move || {
                    let _ = meets.send(());
                    "the other"
                }),
            ];
            assert_eq!(engine.side_by_side(works), ["met the other", "the other"]);
        });
        assert!(got_through, "a body waited behind one whose works ran side by side");
    }

    // Each part once and in its order, however long one takes, and by more
    // than one thread where there is more than one core.
    #[test]
    fn every_core_works_a_bodys_parts_and_they_are_in_their_order() {
        let made = super::by_every_core(200, |at| {
            std::thread::sleep(std::time::Duration::from_micros(if at % 7 == 0 { 900 } else { 100 }));
            (at, std::thread::current().id())
        });
        assert!(made.iter().map(|&(at, _)| at).eq(0..200));
        let threads: std::collections::HashSet<_> = made.iter().map(|&(_, thread)| thread).collect();
        assert_eq!(threads.len() > 1, super::cores() > 1);
        assert!(super::by_every_core(0, |at| at).is_empty());
    }

    // The app's pin holds the kernels a body waits for at none by their
    // count on its caller's thread, whichever thread asked for them.
    #[test]
    fn a_kernel_a_work_side_by_side_waits_for_is_its_callers() {
        use crate::kernels::shared::{gpu_engine_kernels_built_here, pipeline};
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let built = gpu_engine_kernels_built_here();
        let kernels = ["one", "another"].map(|of| {
            move || {
                let source = format!("@compute @workgroup_size(1)\nfn main() {{}}\n// side by side, {of}");
                drop(pipeline(engine, &[&source], "main"));
            }
        });
        engine.on_thread(|| drop(engine.side_by_side(kernels)));
        assert_eq!(gpu_engine_kernels_built_here(), built + 2);
    }

    // 🚨What a body makes of its caller's own after it left the engine's
    // thread goes back to that caller — its last error, its panic — and
    // none of it to the caller of a body run meanwhile on the thread made
    // in its place (🗣️관제 2026-11-14 02:29,
    // the-ui-thread-never-enters-the-driver).
    #[test]
    fn a_body_that_left_the_thread_fails_and_panics_on_its_own_caller() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        for panics in [false, true] {
            let (let_go, released) = std::sync::mpsc::channel::<()>();
            let (began, begun) = std::sync::mpsc::channel();
            std::thread::scope(|scope| {
                let left = scope.spawn(move || {
                    let _: Option<()> = fail("its caller's own");
                    let body = || {
                        engine.on_thread(|| {
                            let _ = began.send(());
                            engine.compiling(move |_| {
                                let _ = released.recv_timeout(std::time::Duration::from_secs(60));
                            });
                            assert_eq!(last_error(), "its caller's own");
                            let _: Option<()> = fail("its own, after it left the thread");
                            assert!(!panics, "its own panic");
                        })
                    };
                    let ended = std::panic::catch_unwind(std::panic::AssertUnwindSafe(body));
                    (ended.is_err(), last_error())
                });
                begun.recv().expect("the body began");
                let _: Option<()> = fail("another caller's own");
                engine.on_thread(|| {
                    assert_eq!(last_error(), "another caller's own");
                    let _: Option<()> = fail("another body's");
                });
                let _ = let_go.send(());
                let (panicked, error) = left.join().expect("its caller caught the panic");
                assert_eq!(panicked, panics);
                assert_eq!(error, "its own, after it left the thread");
                assert_eq!(last_error(), "another body's", "the other caller's is its own body's");
            });
        }
    }

    /// What a test hands out and watches let go of: it tells the engine
    /// whose thread let go of it, by that thread's number — `NO_ENGINE` on
    /// a thread that is none's.
    struct Watched(std::sync::mpsc::Sender<u64>);

    impl Drop for Watched {
        fn drop(&mut self) {
            let _ = self.0.send(super::WORKS_FOR.get());
        }
    }

    // 🚨A body handed over unwaited (the-ui-thread-never-enters-the-driver
    // B1-a; `Engine::posted` has why): its caller is back before it has
    // run, and it keeps its turn through a compile — no body handed after
    // it overtakes it, as one that waits for a compile lent is overtaken.
    #[test]
    fn a_body_handed_over_unwaited_keeps_its_turn_through_a_compile() {
        use std::sync::mpsc;
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (let_go, released) = mpsc::channel::<()>();
        let (ran, order) = mpsc::channel();
        let (its, first) = (engine.clone(), ran.clone());
        engine.posted(move || {
            its.compiling(move |_| {
                let _ = released.recv_timeout(std::time::Duration::from_secs(60));
            });
            let _ = first.send("the body handed over");
            Some(())
        });
        let _ = ran.send("its caller, back");
        drop(ran);
        std::thread::scope(|scope| {
            let (through, went) = mpsc::channel();
            scope.spawn(move || {
                engine.on_thread(|| ());
                let _ = through.send(());
            });
            let a_moment = std::time::Duration::from_millis(300);
            assert!(went.recv_timeout(a_moment).is_err(), "a body overtook one handed over unwaited");
            let _ = let_go.send(());
            assert!(went.recv_timeout(IN_TIME).is_ok(), "the body behind it never got through");
        });
        assert_eq!(order.iter().collect::<Vec<_>>(), ["its caller, back", "the body handed over"]);
        assert_eq!(done_here(engine), Ok(()));
    }

    // 🚨What a body handed over unwaited refused is told by the next done
    // of the thread that handed it over — the first since one was told,
    // once — and by no done asked before it, as an error no scope caught
    // would be by the first wait to end (`Refusals`): a done answers for
    // the bodies its thread handed over before it, in their order. So a
    // caller that asks in the turn it hands one over is told of that one
    // (`ScreenTexture.present` asks in the turn it shows — 🗣️관제
    // 2026-11-15 05:20 asked that pinned, in the app's tests); one that
    // hands another over and asks between is told of the one before.
    #[test]
    fn a_done_is_told_what_the_bodies_its_thread_handed_over_before_it_refused() {
        let engine = first_engine();
        let refuses = |why: &'static str| move || fail::<()>(why);
        let failed = |why: &str| Err(format!("a body handed over unwaited failed: {why}"));
        let (tell, told) = std::sync::mpsc::channel();
        engine.done_then(move |done| {
            let _ = tell.send(done);
        });
        engine.posted(refuses("the first refused"));
        engine.posted(refuses("the second refused"));
        assert_eq!(told.recv(), Ok(Ok(())), "a done asked before took what came after it");
        assert_eq!(done_here(engine), failed("the first refused"));
        assert_eq!(done_here(engine), Ok(()), "told twice");
        engine.posted(refuses("the one before"));
        engine.posted(|| Some(()));
        assert_eq!(done_here(engine), failed("the one before"));
    }

    // What a body handed over unwaited refused is no word to another
    // thread's done — a worker's body to the UI's frame.
    #[test]
    fn what_a_body_refused_is_told_to_the_thread_that_handed_it_over_alone() {
        use std::sync::mpsc;
        let engine = first_engine();
        std::thread::scope(|scope| {
            let (handed, over) = mpsc::channel();
            let (asked, ask) = mpsc::channel::<()>();
            let other = scope.spawn(move || {
                engine.posted(|| fail("the other thread's"));
                let _ = handed.send(());
                let _ = ask.recv();
                done_here(engine)
            });
            over.recv().expect("handed over");
            assert_eq!(done_here(engine), Ok(()), "told of another thread's body");
            let _ = asked.send(());
            let theirs = other.join().expect("its done");
            assert_eq!(theirs, Err("a body handed over unwaited failed: the other thread's".to_owned()));
        });
    }

    // What a body handed over unwaited counts on the engine's thread — a
    // wait, a compile waited for — is counted on the thread that handed it
    // over once it has run, as a lent body's is (`Callers`): the app's pins
    // read those on the thread its frames are built on.
    #[test]
    fn what_a_body_handed_over_unwaited_counts_is_its_callers() {
        use crate::kernels::shared::{Kernel, gpu_engine_kernels_built_here};
        let engine = first_engine();
        let (waits, built) = (super::gpu_engine_waits_here(), gpu_engine_kernels_built_here());
        engine.posted(move || {
            let source = "@compute @workgroup_size(1)\nfn main() {}\n// device.rs, a body handed over unwaited";
            Kernel::of(engine, &[source], "main").pipeline(engine);
            engine.wait()
        });
        assert_eq!(done_here(engine), Ok(()), "{}", last_error());
        assert_eq!(super::gpu_engine_waits_here() - waits, 1, "its wait");
        assert_eq!(gpu_engine_kernels_built_here() - built, 1, "its compile");
    }

    // 🚨A done is asked of the GPU behind every body handed over before it
    // (`Engine::done_then`'s 🚨): one asked while such a body is still to
    // submit is told once that body's work is done, not before.
    #[test]
    fn a_done_is_told_once_the_work_of_a_body_handed_over_before_it_is_done() {
        use std::sync::atomic::{AtomicBool, Ordering};
        use std::sync::{Arc, mpsc};
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (let_go, released) = mpsc::channel::<()>();
        let seen = Arc::new(AtomicBool::new(false));
        let (its, flag) = (engine.clone(), Arc::clone(&seen));
        engine.posted(move || {
            let _ = released.recv_timeout(std::time::Duration::from_secs(60));
            its.queue.submit([encoder(&its).finish()]);
            its.queue.on_submitted_work_done(move || flag.store(true, Ordering::SeqCst));
            Some(())
        });
        let (tell, told) = mpsc::channel();
        engine.done_then(move |done| {
            let _ = tell.send(done);
        });
        let a_moment = std::time::Duration::from_millis(300);
        assert!(told.recv_timeout(a_moment).is_err(), "told before the body handed over before it ran");
        let _ = let_go.send(());
        assert_eq!(told.recv_timeout(IN_TIME), Ok(Ok(())));
        assert!(seen.load(Ordering::SeqCst), "told before that body's work was done");
    }

    // 🚨A done waits for what was submitted before it, in turn, and for
    // nothing submitted after it (`Engine::done_then`'s 🚨): one whose poll
    // stood behind another while more work went to the GPU is told before
    // that work is done — the GPU still at it as the poll comes.
    //
    // ⚖️ONCE IN FIVE TRIES, NOT EVERY TIME (브러시/렌더링, the crate's owner,
    // 2026-12-08 — card gpu-engine-done-and-screen-tests-flicker-under-load):
    // a done that waits for no later work shows it only while that work
    // still runs, and the test cannot choose that. A poll's thread kept off
    // the CPU longer than the copies take finds the GPU through with both,
    // and the poll that waits for the first alone tells the second's
    // callback too, as wgpu's polls tell every callback finished — so a
    // right done went red in a busy machine's whole run (the main PC's land
    // gate, 2026-12-08 09:17, at 64 laps). More laps are no way out: a
    // submit the GPU takes past 2 s is the driver's reset (TDR). A done
    // that waits for all is red every try — its poll tells the later
    // work's callback before it tells the done —, so the tries keep the two
    // apart, and a red names each try's two times to tell a broken done
    // from a starved one.
    // ↩️64 laps — 8 GiB copied — where 8 were (lane page-apart-vulkan's land
    // gate, 2026-12-03 20:00): the first answer to the same starving.
    #[test]
    fn a_done_waits_for_no_work_submitted_after_it() {
        use std::sync::atomic::{AtomicU64, Ordering};
        use std::sync::{Arc, mpsc};
        const TRIES: usize = 5;
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let size = 128 << 20;
        let buffer = |usage| {
            engine.device().create_buffer(&wgpu::BufferDescriptor { label: None, size, usage, mapped_at_creation: false })
        };
        let (from, onto) = (buffer(wgpu::BufferUsages::COPY_SRC), buffer(wgpu::BufferUsages::COPY_DST));
        let start = std::time::Instant::now();
        // Microseconds since the start, 1 at least: 0 is "not yet".
        let now = move || u64::try_from(start.elapsed().as_micros()).unwrap_or(u64::MAX).max(1);
        let mut tries = Vec::new();
        for _ in 0..TRIES {
            engine.queue.submit([encoder(engine).finish()]);
            let held = engine.polls_held();
            let after = Arc::new(AtomicU64::new(0));
            let (tell, told) = mpsc::channel();
            let read = Arc::clone(&after);
            engine.done_then(move |done| {
                let _ = tell.send((done, now(), read.load(Ordering::SeqCst)));
            });
            // Its poll asked, in turn, before what comes next is submitted.
            engine.on_thread(|| ());
            let mut copies = encoder(engine);
            for _ in 0..64 {
                copies.copy_buffer_to_buffer(&from, 0, &onto, 0, size);
            }
            engine.queue.submit([copies.finish()]);
            let flag = Arc::clone(&after);
            engine.queue.on_submitted_work_done(move || flag.store(now(), Ordering::SeqCst));
            drop(held);
            let (done, told_at, after_at) = told.recv_timeout(IN_TIME).expect("told");
            assert_eq!(done, Ok(()));
            if after_at == 0 {
                return;
            }
            tries.push(format!("told at {told_at} µs, that work done at {after_at}"));
        }
        panic!("told once the work submitted after it was done, all {TRIES} tries: {}", tries.join("; "));
    }

    // What a picture handed to a tablet's compositor goes up by
    // (platform/under/handed.rs): none may be asked for a done behind it, and
    // whoever is lays a hole over the picture once told.
    #[test]
    fn what_a_body_submitted_is_told_through_with_no_done_asked_and_before_one_that_is() {
        use std::sync::mpsc;
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let (tell, told) = mpsc::channel();
        let posts = || {
            let (body, tell) = (engine.clone(), tell.clone());
            engine.posted(move || {
                body.queue.submit([encoder(&body).finish()]);
                body.once_through(move || {
                    let _ = tell.send("the body's");
                });
                Some(())
            });
        };
        posts();
        assert_eq!(told.recv_timeout(IN_TIME), Ok("the body's"), "with no done asked for behind it");
        for _ in 0..8 {
            posts();
            let done = tell.clone();
            engine.done_then(move |_| {
                let _ = done.send("a done");
            });
            assert_eq!([(); 2].map(|()| told.recv_timeout(IN_TIME)), [Ok("the body's"), Ok("a done")]);
        }
    }

    // A body handed over unwaited that panics has no caller to take the
    // panic: the next done of its thread fails by it, and the bodies go on.
    #[test]
    fn a_body_handed_over_unwaited_that_panics_fails_the_next_done() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        engine.posted(|| panic!("a body handed over unwaited, panicking"));
        assert_eq!(done_here(engine), Err("a body handed over unwaited failed: it panicked".to_owned()));
        assert_eq!(engine.on_thread(|| 7), 7, "the bodies went on");
    }

    // 🚨What the ABI handed out is let go of on the thread of the engine
    // that made it (the-ui-thread-never-enters-the-driver 1b; `Handed` has
    // why) — gone as its free returns, and read through meanwhile as the
    // thing itself. A verb handed the thing and no engine reaches that
    // thread by it too.
    #[test]
    fn what_is_handed_out_is_let_go_of_on_its_engines_thread_as_its_free_returns() {
        let engine = first_engine();
        let (told, let_go_on) = std::sync::mpsc::channel();
        let handed = engine.hands((7u8, Watched(told)));
        // SAFETY: handed out above, live.
        assert_eq!(unsafe { (*handed).0 }, 7, "the pointer is to the thing");
        // SAFETY: handed out above, live.
        let on = unsafe { super::on_thread_of(handed, || super::WORKS_FOR.get()) };
        assert_eq!(on, engine.thread.number, "a verb handed the thing runs on its engine's thread");
        assert_ne!(super::WORKS_FOR.get(), on, "a test's thread is no engine's");
        // SAFETY: handed out above, let go of once.
        unsafe { super::let_go(handed) };
        assert_eq!(let_go_on.try_recv(), Ok(on), "let go of off its engine's thread, or not yet");
        // Nothing of a null.
        // SAFETY: a null is let go of as nothing.
        unsafe { super::let_go(std::ptr::null_mut::<Watched>()) };
        // SAFETY: the same.
        unsafe { super::let_go_unwaited(std::ptr::null_mut::<Watched>()) };
    }

    // 🚨What the GC lets go of waits for nothing (`let_go_unwaited` has the
    // measure): its free is back while a body ahead still has the engine's
    // thread, and the thing is let go of there once that body is through.
    #[test]
    fn what_the_gc_lets_go_of_waits_for_no_body_and_goes_on_its_engines_thread() {
        let engine = first_engine();
        let (told, let_go_on) = std::sync::mpsc::channel();
        let handed = engine.hands(Watched(told));
        let (lets, released) = std::sync::mpsc::channel::<()>();
        let (began, begun) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(move || {
                engine.on_thread(|| {
                    let _ = began.send(());
                    let _ = released.recv_timeout(IN_TIME);
                })
            });
            begun.recv().expect("the body ahead began");
            // SAFETY: handed out above, let go of once.
            unsafe { super::let_go_unwaited(handed) };
            let so_far = let_go_on.try_recv();
            let _ = lets.send(());
            assert_eq!(so_far, Err(std::sync::mpsc::TryRecvError::Empty), "waited for, or let go of here");
        });
        assert_eq!(let_go_on.recv_timeout(IN_TIME), Ok(engine.thread.number));
    }

    // 🚨Work a verb hands over by its thing, its caller waiting for none
    // of it (`posted_of` has why, and what it is for): back while a body
    // ahead still has the engine's thread, and run there in turn — behind
    // what was handed before it, ahead of what is handed after.
    #[test]
    fn work_handed_over_by_a_thing_waits_for_no_body_and_runs_in_turn_on_its_engines_thread() {
        let engine = first_engine();
        let handed = engine.hands(7u8);
        let (told, ran) = std::sync::mpsc::channel();
        let (lets, released) = std::sync::mpsc::channel::<()>();
        let (began, begun) = std::sync::mpsc::channel();
        std::thread::scope(|scope| {
            scope.spawn(move || {
                engine.on_thread(|| {
                    let _ = began.send(());
                    let _ = released.recv_timeout(IN_TIME);
                })
            });
            begun.recv().expect("the body ahead began");
            let by_the_thing = told.clone();
            let work = move || {
                let _ = by_the_thing.send(("by the thing", super::WORKS_FOR.get()));
            };
            // SAFETY: handed out above, live.
            unsafe { super::posted_of(handed, work) };
            let so_far = ran.try_recv();
            engine.posted(move || told.send(("after", super::WORKS_FOR.get())).ok());
            let _ = lets.send(());
            assert_eq!(so_far, Err(std::sync::mpsc::TryRecvError::Empty), "waited for, or run here");
        });
        let on = engine.thread.number;
        assert_eq!(ran.recv_timeout(IN_TIME), Ok(("by the thing", on)));
        assert_eq!(ran.recv_timeout(IN_TIME), Ok(("after", on)), "in turn");
        // SAFETY: handed out above, let go of once.
        unsafe { super::let_go(handed) };
    }

    // 🚨The thread stands for as long as a thing of its engine's does: the
    // GC comes when it comes, and what it lets go of after the engine was
    // closed — a lost device's pictures, the app's at its end — is let go
    // of on that engine's thread all the same.
    #[test]
    fn what_outlives_its_engine_is_let_go_of_on_that_engines_thread_still() {
        let _turn = a_device_of_its_own();
        let engine = opened(Engine::open_first);
        assert!(!engine.is_null(), "{}", last_error());
        let (told, let_go_on) = std::sync::mpsc::channel();
        // SAFETY: opened above, live.
        let (handed, its_thread) = unsafe { ((*engine).hands(Watched(told)), (*engine).thread.number) };
        // SAFETY: opened above, closed once.
        unsafe { gpu_engine_close(engine) };
        // SAFETY: handed out above, let go of once.
        unsafe { super::let_go_unwaited(handed) };
        assert_eq!(let_go_on.recv_timeout(IN_TIME), Ok(its_thread));
    }

    // The tests' own engine keeps the alarm the process had: an error no
    // scope catches ends the test that raised it, where it is raised
    // (`testing::first_engine`).
    #[test]
    #[should_panic(expected = "wgpu error")]
    fn on_the_tests_engine_an_error_no_scope_catches_still_panics() {
        let engine = first_engine();
        let small = engine.readback(4);
        let source = engine.filled("source", &[1, 2, 3, 4], wgpu::BufferUsages::COPY_SRC);
        let mut encoder = encoder(engine);
        encoder.copy_buffer_to_buffer(&source, 0, &small, 0, 8);
        // On this thread: the encoder's errors are raised as it is finished.
        let _ = encoder.finish();
    }

    // What is filled holds its bytes and is as long as wgpu's own made it:
    // padded to the copy alignment, and of no length for none.
    #[test]
    fn a_buffer_filled_holds_its_bytes_padded_to_the_copy_alignment() {
        let engine = first_engine();
        let usage = wgpu::BufferUsages::COPY_SRC;
        let five = engine.filled("five", &[1, 2, 3, 4, 5], usage);
        assert_eq!(five.size(), 8);
        let held = engine.read_buffer(&five);
        assert_eq!(held, Some(vec![1, 2, 3, 4, 5, 0, 0, 0]), "{}", last_error());
        let like = wgpu::util::DeviceExt::create_buffer_init(
            &engine.device,
            &wgpu::util::BufferInitDescriptor { label: None, contents: &[1, 2, 3, 4, 5], usage },
        );
        assert_eq!(five.size(), like.size());
        assert_eq!(held, engine.read_buffer(&like));
        assert_eq!(engine.filled("none", &[], usage).size(), 0);
    }

    // The app asks through the ABI: gone or not, what was noted and is not
    // yet told — taken as it is asked, so no wait fails by it after — and,
    // a test's, a device destroyed.
    #[test]
    fn the_abi_says_whether_a_device_is_gone_and_what_it_noted() {
        use super::{gpu_engine_gone, gpu_engine_lose, gpu_engine_noted, gpu_engine_went_by};
        use crate::platform::WENT_UNSAID;
        let _turn = a_device_of_its_own();
        let made = opened(Engine::open_first);
        assert!(!made.is_null(), "{}", last_error());
        // SAFETY: `made` is live till the close below, and `noted` holds its
        // length.
        unsafe {
            let engine = &*made;
            let mut noted = [0u8; 2048];
            assert_eq!(gpu_engine_noted(made, noted.as_mut_ptr(), noted.len()), 0);
            let small = engine.readback(4);
            let mut encoder = encoder(engine);
            encoder.copy_buffer_to_buffer(&small, 0, &small, 0, 4);
            let _ = encoder.finish();
            let raised = engine.refusals.noted().expect("a buffer copied onto itself");
            let length = gpu_engine_noted(made, noted.as_mut_ptr(), noted.len());
            assert_eq!(std::str::from_utf8(&noted[..length]).expect("UTF-8"), raised);
            assert_eq!(gpu_engine_noted(made, noted.as_mut_ptr(), noted.len()), 0);
            assert_eq!(engine.wait(), Some(()), "a wait failed by what was taken");
            assert!(!gpu_engine_gone(made));
            assert_eq!(gpu_engine_went_by(made), WENT_UNSAID, "a device that is there");
            gpu_engine_lose(made, false);
            assert!(!gpu_engine_gone(made), "the word came before a wait");
            assert_eq!(engine.wait(), None);
            assert!(gpu_engine_gone(made));
            assert_eq!(gpu_engine_went_by(made), WENT_UNSAID, "destroyed: no driver took it");
            gpu_engine_close(made);
        }
    }

    // Why its device went is answered with the engine's thread standing in a
    // body: the app asks as it writes down a refusal, when a body may stand
    // there long (`Refusals::went_by` has what it came to).
    #[test]
    fn why_a_device_went_is_answered_behind_a_body_that_stands() {
        use super::{gpu_engine_stand_hold, gpu_engine_stand_let, gpu_engine_went_by};
        let engine = first_engine();
        // SAFETY: the engine is live, and the stand its own, let go of once.
        let (went, stood) = unsafe {
            let stand = gpu_engine_stand_hold(engine);
            (gpu_engine_went_by(engine), gpu_engine_stand_let(stand))
        };
        assert_eq!(went, crate::platform::WENT_UNSAID);
        assert!(stood, "it waited the stand out");
    }

    // A device wgpu gave up for want of memory went by that, whatever the
    // platform says of it — wgpu's word for it read as wgpu says it — and
    // one lost by any other word did not. The test seam's is that word.
    #[test]
    fn a_device_wgpu_lost_for_want_of_memory_went_by_that() {
        use super::{gpu_engine_gone, gpu_engine_lose, gpu_engine_went_by, Refusals};
        use crate::platform::{WENT_BY_MEMORY, WENT_UNSAID};
        let lost = |why: wgpu::hal::DeviceError| {
            let refusals = Refusals::default();
            // As the lost callback keeps it ([`Engine::on`]).
            refusals.lose(format!("{:?} {why}", wgpu::DeviceLostReason::Unknown));
            refusals
        };
        assert!(lost(wgpu::hal::DeviceError::OutOfMemory).gone_for_memory());
        assert!(!lost(wgpu::hal::DeviceError::Lost).gone_for_memory());
        assert!(!lost(wgpu::hal::DeviceError::Unexpected).gone_for_memory());
        assert!(!Refusals::default().gone_for_memory(), "one that is there");

        let _turn = a_device_of_its_own();
        let made = opened(Engine::open_first);
        assert!(!made.is_null(), "{}", last_error());
        // SAFETY: `made` is live till the close below.
        unsafe {
            assert_eq!(gpu_engine_went_by(made), WENT_UNSAID);
            gpu_engine_lose(made, true);
            assert!(gpu_engine_gone(made), "said where it was lost");
            assert_eq!(gpu_engine_went_by(made), WENT_BY_MEMORY);
            super::gpu_engine_close(made);
        }
    }

    // A buffer mapped with no wait for who asked: the engine's thread waits
    // and tells, there, and the thread that asked has waited for no GPU —
    // a wait of its own is one it has.
    #[test]
    fn a_buffer_is_mapped_then_with_no_wait_on_the_thread_that_asked() {
        use super::gpu_engine_waits_here;
        let engine = first_engine();
        let four = engine.filled("four", &[1, 2, 3, 4], wgpu::BufferUsages::COPY_SRC);
        let (tell, told) = std::sync::mpsc::channel();
        let waits = gpu_engine_waits_here();
        engine.map_then(engine.staged(&four, 4), move |mapped| {
            let _ = tell.send((mapped, std::thread::current().id()));
        });
        let (mapped, on) = told.recv().expect("told");
        assert_ne!(on, std::thread::current().id(), "told on the engine's thread");
        assert_eq!(gpu_engine_waits_here(), waits, "who asked waited for no GPU");
        let mapped = mapped.unwrap_or_else(|why| panic!("{why}"));
        assert_eq!(&mapped.get_mapped_range(..).expect("mapped")[..], [1, 2, 3, 4]);
        assert_eq!(engine.wait(), Some(()));
        assert_eq!(gpu_engine_waits_here(), waits + 1, "a wait here is counted here");
    }

    // Who is told of a wait is told whatever becomes of it: dropped untold
    // — the engine's thread ended under the wait, or was gone before it —
    // it tells that the device is gone, which it then is.
    #[test]
    fn a_wait_that_never_came_back_tells_that_the_device_is_gone() {
        use super::{Refusals, Told};
        let refusals = Refusals::default();
        let (tell, told) = std::sync::mpsc::channel();
        let then = move |ended: Result<(), String>| {
            let _ = tell.send(ended);
        };
        drop(Told { then: Some(then), refusals: refusals.clone() });
        let gone = "the graphics device is gone: the engine's thread ended under a wait";
        assert_eq!(told.recv(), Ok(Err(gone.to_string())));
        assert!(refusals.gone());
    }

    // A device its driver took is gone to whoever asks — with no wait
    // and no word of wgpu's — and every wait fails by it; one that stands
    // is not. What was said of a device first stays.
    #[test]
    fn a_device_its_driver_took_is_gone_to_whoever_asks() {
        use super::Refusals;
        use crate::platform::{WENT_BY_MEMORY, WENT_BY_RESET, WENT_UNSAID};
        use std::sync::Arc;
        use std::sync::atomic::{AtomicBool, Ordering};
        // What the driver says: that the device stands, then that it took it.
        let took = Arc::new(AtomicBool::new(false));
        let refusals = Refusals::default();
        let says = took.clone();
        refusals.asks(Box::new(move || says.load(Ordering::SeqCst).then_some(WENT_BY_RESET)));
        assert!(!refusals.gone(), "a device that stands");
        assert_eq!(refusals.went_by(), WENT_UNSAID, "a device that stands");
        assert_eq!(refusals.told(), Some(()));

        took.store(true, Ordering::SeqCst);
        assert!(refusals.gone(), "asked: no wait, no word of wgpu's");
        assert_eq!(refusals.went_by(), WENT_BY_RESET, "its driver's word");
        assert_eq!(refusals.told(), None);
        let gone = "the graphics device is gone: its driver took it";
        assert_eq!(last_error(), gone);

        // As a wait ends, no one having asked before it: the job under
        // way as the driver took the device does not come back done.
        let waited = Refusals::default();
        waited.asks(Box::new(|| Some(WENT_BY_RESET)));
        assert_eq!(waited.told(), None);
        assert_eq!(last_error(), gone);

        let lost = Refusals::default();
        lost.asks(Box::new(|| Some(WENT_BY_RESET)));
        lost.lose("Unknown lost".into());
        assert_eq!(lost.went_by(), WENT_BY_RESET);
        assert_eq!(lost.told(), None);
        assert_eq!(last_error(), "the graphics device is gone: Unknown lost", "wgpu's, said first");

        assert!(!Refusals::default().gone(), "one that asks no driver");
        assert_eq!(Refusals::default().went_by(), WENT_UNSAID, "one that asks no driver");

        // Its driver took it too, and wgpu had given it up for memory.
        let spent = Refusals::default();
        spent.asks(Box::new(|| Some(WENT_BY_RESET)));
        spent.lose(format!("Unknown {}", wgpu::hal::DeviceError::OutOfMemory));
        assert_eq!(spent.went_by(), WENT_BY_MEMORY);
    }

    // A wait past its limit on a device its driver took fails as every
    // wait on a gone device does, and the device is gone; on one that
    // stands it fails by its limit, and the device is not — counted, each
    // one, where it stands and nowhere else.
    #[test]
    fn a_wait_past_its_limit_is_of_a_gone_device_where_its_driver_took_it() {
        use super::{Poll, Refusals};
        use std::time::{Duration, Instant};
        // A poll in the driver still: nothing answers, and nothing will.
        let in_the_driver = || {
            let (keep, answer) = std::sync::mpsc::channel::<Result<(), String>>();
            (keep, Poll { asked: Instant::now(), answer: Ok(answer) })
        };
        let stands = Refusals::default();
        let (_keep, poll) = in_the_driver();
        assert_eq!(stands.late(), 0);
        assert_eq!(poll.within(Duration::ZERO, &stands), None);
        assert_eq!(last_error(), "the GPU did not finish within 0ns");
        assert!(!stands.gone());
        assert_eq!(stands.late(), 1);
        let (_keep, poll) = in_the_driver();
        assert_eq!(poll.within(Duration::ZERO, &stands), None);
        assert_eq!(stands.late(), 2);

        let taken = Refusals::default();
        taken.asks(Box::new(|| Some(crate::platform::WENT_BY_RESET)));
        let (_keep, poll) = in_the_driver();
        assert_eq!(poll.within(Duration::ZERO, &taken), None);
        assert_eq!(last_error(), "the graphics device is gone: its driver took it");
        assert!(taken.gone());
        assert_eq!(taken.late(), 0, "gone, not late");
    }

    // The engine's own device is asked of its driver from when it opens,
    // where the platform's driver says (D3D12). What a removal itself
    // comes to is run alone, below.
    #[cfg(windows)]
    #[test]
    fn an_engine_asks_its_devices_driver_from_when_it_opens() {
        use super::gpu_engine_gone;
        let _turn = a_device_of_its_own();
        let made = opened(Engine::open_first);
        assert!(!made.is_null(), "{}", last_error());
        // SAFETY: `made` is live till the close below.
        unsafe {
            assert!((*made).refusals.kept().driver.is_some());
            assert!(!gpu_engine_gone(made), "asked, and it stands");
            gpu_engine_close(made);
        }
    }

    // 🔬D3D12 ITSELF STANDING IN FOR A DRIVER THAT TAKES A DEVICE
    // (`ID3D12Device5::RemoveDevice`): what the engine learns of it, and
    // what becomes of opening another.
    //
    // ⚠️RUN ALONE (`--ignored --exact`): D3D12's device is one a process
    // for an adapter (Microsoft Learn, "D3D12CreateDevice": 「Direct3D 12
    // devices are singletons per adapter」), so this removes the device
    // every test of this process stands on. It resets no driver and no
    // adapter — the process's own device object is marked removed — and
    // 관제 2026-11-22 17:18 allowed it on those terms, one at a time and
    // outside a measuring window (board
    // a-real-gpu-reset-went-unheard-on-the-main-pc).
    #[cfg(windows)]
    #[test]
    #[ignore = "removes this process's one D3D12 device: run alone"]
    fn a_device_d3d12_marks_removed_is_gone_to_whoever_asks() {
        use super::{gpu_engine_gone, gpu_engine_went_by};
        use crate::platform::{WENT_BY_REMOVAL, WENT_UNSAID};
        use wgpu::hal::api::Dx12;
        use windows::Win32::Graphics::Direct3D12::ID3D12Device5;
        use windows::core::Interface;

        let _turn = a_device_of_its_own();
        let made = opened(Engine::open_first);
        assert!(!made.is_null(), "{}", last_error());
        // SAFETY: `made` is live till the close below.
        unsafe {
            let engine = &*made;
            assert_eq!(engine.wait(), Some(()));
            assert!(!gpu_engine_gone(made));
            assert_eq!(gpu_engine_went_by(made), WENT_UNSAID);

            // On the engine's thread, as every hand on its device is.
            engine.on_thread(|| {
                let hal = engine.device().as_hal::<Dx12>().expect("a D3D12 device");
                let removes: ID3D12Device5 = hal.raw_device().cast().expect("ID3D12Device5");
                removes.RemoveDevice();
            });

            assert!(gpu_engine_gone(made), "asked: no wait, no submit");
            assert_eq!(gpu_engine_went_by(made), WENT_BY_REMOVAL);
            assert_eq!(engine.wait(), None);
            println!("a wait on it: {}", last_error());
            assert!(last_error().starts_with("the graphics device is gone: its driver took it"));

            // 🔬Not this lane's law — what the app's 「open another」 meets:
            // another engine asked for while the removed one is held, and
            // once it is let go.
            let beside = opened(Engine::open_first);
            println!(
                "another engine, the removed one held: {}",
                if beside.is_null() { format!("none — {}", last_error()) } else { "opened".into() },
            );
            if !beside.is_null() {
                println!("  gone={} wait={:?}", gpu_engine_gone(beside), (*beside).wait());
                gpu_engine_close(beside);
            }
            gpu_engine_close(made);
            let after = opened(Engine::open_first);
            println!(
                "another engine, the removed one let go: {}",
                if after.is_null() { format!("none — {}", last_error()) } else { "opened".into() },
            );
            if !after.is_null() {
                println!("  gone={} wait={:?}", gpu_engine_gone(after), (*after).wait());
                gpu_engine_close(after);
            }
        }
    }

    #[test]
    fn what_fails_on_that_thread_is_the_callers_last_error() {
        let made = opened(|| fail("no adapter here"));
        assert!(made.is_null());
        assert_eq!(last_error(), "no adapter here");
    }

    /// No adapter's: a LUID counts what the OS has handed out since it
    /// started, and it hands out none this far.
    const NO_ADAPTERS: u64 = 0x7fff_ffff_ffff_fff1;

    // 🔬Card the-screen-stands-again-but-the-apps-own-pictures-do-not
    // (2026-12-01): the engine asked for after a driver's reset would not
    // open, and its one word — 「no adapter has LUID …」 — said nothing of
    // what the driver had answered.
    #[test]
    fn an_open_that_finds_no_adapter_of_its_luid_says_what_the_driver_listed() {
        // It opens none, but D3D12 makes a device on each adapter it lists.
        let _turn = a_device_of_its_own();
        let made = opened(|| Engine::open(NO_ADAPTERS));
        assert!(made.is_null());
        let said = last_error();
        assert!(
            said.starts_with("no adapter has LUID 0x7ffffffffffffff1: the driver listed "),
            "{said}"
        );
        let instance = crate::platform::instance();
        let listed = crate::platform::adapters(&instance).expect("the adapters");
        assert!(!listed.is_empty(), "⛔premise: this machine has an adapter");
        for adapter in &listed {
            assert!(said.contains(&adapter.get_info().name), "{said}");
        }
        assert!(!said.contains("listed none"), "{said}");
    }

    // 🔬Card a-warm-launch-takes-a-second-longer-than-build-1105
    // (2026-12-02): the engine opened on the adapter Flutter names made a
    // device on every adapter listed — and the first device on one loads
    // its driver. It is handed that adapter alone, whichever of the listed.
    #[test]
    fn an_adapter_named_by_its_luid_is_that_one() {
        let _turn = a_device_of_its_own();
        let instance = crate::platform::instance();
        let listed = crate::platform::adapters(&instance).expect("the adapters");
        for luid in listed.iter().filter_map(crate::platform::adapter_luid) {
            let named = crate::platform::adapter_of(&instance, luid).expect("asked");
            let named = named.expect("the adapter of that LUID");
            assert_eq!(crate::platform::adapter_luid(&named), Some(luid));
        }
        assert!(crate::platform::adapter_of(&instance, NO_ADAPTERS).expect("asked").is_none());
    }

    #[test]
    fn with_no_adapter_listed_an_open_says_none_was() {
        assert!(crate::platform::adapters_said(&[]).starts_with("the driver listed none"));
    }

    /// An adapter that gives more of one limit than the defaults, less of
    /// another, and its own of the three a pool's pages are bounded by and
    /// of what a plugin's group may be: the engine asks the default of the
    /// first, no more than is given of the second, and all of the rest.
    #[test]
    fn asks_the_defaults_no_more_than_given_and_all_the_storage() {
        let most = wgpu::Limits {
            max_texture_dimension_2d: 16384,
            max_uniform_buffer_binding_size: 16384,
            max_storage_buffers_per_shader_stage: 30,
            max_storage_buffer_binding_size: 1 << 30,
            max_buffer_size: 1 << 31,
            max_compute_invocations_per_workgroup: 1024,
            max_compute_workgroup_size_x: 1023,
            max_compute_workgroup_size_y: 1022,
            max_compute_workgroup_storage_size: 32768,
            ..wgpu::Limits::default()
        };
        let asks = wgpu::Limits {
            max_texture_dimension_2d: wgpu::Limits::default().max_texture_dimension_2d,
            max_non_sampler_bindings: super::VIEWS,
            ..most.clone()
        };
        assert_eq!(asked(&most), Some(asks));
    }

    #[test]
    fn an_adapter_short_of_what_the_kernels_use_is_refused_by_every_such_limit() {
        let most = wgpu::Limits {
            max_uniform_buffer_binding_size: 80,
            max_compute_invocations_per_workgroup: 128,
            max_compute_workgroup_size_x: 128,
            ..wgpu::Limits::default()
        };
        assert_eq!(asked(&most), None);
        assert_eq!(
            last_error(),
            "the adapter gives the kernels too little: \
             max_uniform_buffer_binding_size 80 of 192, \
             max_compute_invocations_per_workgroup 128 of 256, \
             max_compute_workgroup_size_x 128 of 256",
        );
    }

    /// Each number of [`used`], by the adapter that gives one less of it —
    /// refused by that limit alone — and the one that gives just it.
    #[test]
    fn each_limit_the_kernels_use_is_the_least_an_adapter_may_give() {
        type Put = fn(&mut wgpu::Limits, u32);
        let uses: [(&str, u32, Put); 11] = [
            ("max_bind_groups", 1, |most, n| most.max_bind_groups = n),
            ("max_uniform_buffers_per_shader_stage", 2, |most, n| {
                most.max_uniform_buffers_per_shader_stage = n;
            }),
            ("max_uniform_buffer_binding_size", 192, |most, n| {
                most.max_uniform_buffer_binding_size = n.into();
            }),
            ("max_storage_textures_per_shader_stage", 1, |most, n| {
                most.max_storage_textures_per_shader_stage = n;
            }),
            ("max_sampled_textures_per_shader_stage", 1, |most, n| {
                most.max_sampled_textures_per_shader_stage = n;
            }),
            ("max_samplers_per_shader_stage", 1, |most, n| most.max_samplers_per_shader_stage = n),
            ("max_compute_workgroup_size_x", 256, |most, n| most.max_compute_workgroup_size_x = n),
            ("max_compute_workgroup_size_y", 256, |most, n| most.max_compute_workgroup_size_y = n),
            ("max_compute_workgroup_size_z", 1, |most, n| most.max_compute_workgroup_size_z = n),
            ("max_compute_invocations_per_workgroup", 256, |most, n| {
                most.max_compute_invocations_per_workgroup = n;
            }),
            ("max_compute_workgroup_storage_size", 16384, |most, n| {
                most.max_compute_workgroup_storage_size = n;
            }),
        ];
        for (name, least, put) in uses {
            let mut most = wgpu::Limits::default();
            put(&mut most, least);
            assert!(asked(&most).is_some(), "{name} {least}");
            put(&mut most, least - 1);
            assert_eq!(asked(&most), None, "{name} {}", least - 1);
            let why = format!("the adapter gives the kernels too little: {name} {} of {least}", least - 1);
            assert_eq!(last_error(), why);
        }
    }

    /// The tests' device: all its adapter's storage, as the app's, and of
    /// the limits the kernels' sources fix only what they use — so every
    /// kernel's own test holds [`used`] to it.
    #[test]
    fn the_tests_device_asks_all_the_storage_and_only_what_the_kernels_use() {
        let engine = first_engine();
        let (most, got) = (engine.adapter.limits(), engine.device.limits());
        println!(
            "{}: {} storage buffers a stage, {} B a binding, {} B a buffer",
            engine.adapter.get_info().name,
            got.max_storage_buffers_per_shader_stage,
            got.max_storage_buffer_binding_size,
            got.max_buffer_size,
        );
        assert_eq!(Some(got), asked(&most).map(used));
    }

    /// 🗣️F-627: what the allocator holds in blocks is what the driver
    /// bills, and nothing said it ([`super::gpu_engine_blocks`]).
    #[test]
    fn the_allocators_blocks_are_said_an_ask_behind_and_count_what_was_made() {
        let turn = a_device_of_its_own();
        let engine = &turn.engine();
        let ask = || {
            let mut said = super::BlocksReport::default();
            // SAFETY: the engine is live and `said` is writable.
            unsafe { super::gpu_engine_blocks(engine, &mut said) };
            said
        };
        assert_eq!(ask(), super::BlocksReport::default(), "nothing was read before the first ask");
        // An ask says what the one before it had read: one more, then, for
        // what was made since — the engine's thread through with the read
        // between them.
        let read = || {
            ask();
            engine.on_thread(|| ());
            ask()
        };
        let before = read();
        let accounts = matches!(engine.adapter.get_info().backend, wgpu::Backend::Dx12 | wgpu::Backend::Vulkan);
        assert_eq!(before.said == 1, accounts, "an allocator that keeps blocks says them: {before:?}");
        if !accounts {
            return;
        }
        const MADE: u64 = 16 << 20;
        let made = engine.on_thread(|| {
            Some(engine.device().create_buffer(&wgpu::BufferDescriptor {
                label: Some("blocks"),
                size: MADE,
                usage: wgpu::BufferUsages::STORAGE,
                mapped_at_creation: false,
            }))
        });
        let after = read();
        assert!(made.is_some(), "LIVENESS — the buffer was made");
        assert!(after.allocated >= before.allocated + MADE, "{before:?} -> {after:?}");
        assert!(after.reserved >= after.allocated, "{after:?}");
        assert!(after.blocks >= 1, "{after:?}");
    }
}
