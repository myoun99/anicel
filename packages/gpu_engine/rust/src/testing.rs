//! What the GPU tests share.

use std::cell::Cell;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Once, OnceLock, PoisonError, RwLock, RwLockReadGuard, RwLockWriteGuard, TryLockError};

use crate::device::Engine;
use crate::kernels::composite::TileAt;
use crate::kernels::pool::Pool;

pub use ledger::assert_pinned;

/// `engine`, or a panic that says why the driver opened none — the
/// engine's last error. 🔬브러시/렌더링 2026-12-02: two tests that open two
/// engines of their own went red in a land gate run twice as long as the
/// one before, saying only that they needed an adapter.
fn an_engine(engine: Option<Engine>) -> Engine {
    static SAYS_WHY: Once = Once::new();
    SAYS_WHY.call_once(a_panic_says_why);
    engine.unwrap_or_else(|| panic!("these tests need a GPU adapter: {}", crate::last_error()))
}

/// Has a panic in this process say its thread's last error of the engine
/// after its own words ([`crate::fail`]): most tests ask a call by
/// `expect`, which says what was asked and not why it was refused. 🔬관제
/// 12-19 22:16: a landing's crate run was red by `expect("run")` alone,
/// and nothing of it said why.
fn a_panic_says_why() {
    let before = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |panic| {
        before(panic);
        eprintln!("the engine's last error on this thread: {:?}", crate::last_error());
    }));
}

/// The engine on the platform's first adapter, opened once for the whole
/// test process, as the app opens one device: blend's tests opened one
/// per test, put eighteen D3D12 devices up at once, and the process died
/// on a cold compile (exit 2173, RTX 4080, 2026-11-05). Every kernel
/// folder's tests come here, so none has to make the same fix of its own
/// (관제, gpu-engine-skeleton 2026-11-05 14:49).
///
/// 🚨ITS ERRORS PANIC, AS wgpu's DID (관제 2026-11-11, on the lost-device
/// lane): the app's engine notes an error no scope catches and fails its
/// next wait by it (`Refusals`, in `device.rs`), so a test that never
/// waits would pass over one — here it ends the test that raised it, where
/// it is raised, the alarm these tests had while it ended the process.
pub fn first_engine() -> &'static Engine {
    FIRST.get_or_init(|| {
        let engine = an_engine(Engine::open_first());
        let alarm = |error: wgpu::Error| panic!("wgpu error: {error}");
        engine.device().on_uncaptured_error(std::sync::Arc::new(alarm));
        on_the_shared_device(&engine);
        engine
    })
}

/// [`first_engine`]'s, once it is opened.
static FIRST: OnceLock<Engine> = OnceLock::new();

/// An engine of the calling test's own on [`first_engine`]'s device
/// (`Engine::beside`): its threads, kernels, compiles, spares and pictures
/// its own, and what it counts of them — for a test of what an engine
/// counts or holds, not of what its device does. Its submits wait for a
/// test's own device as the shared engine's do ([`THE_GPU`]); its device's
/// loss and its errors are the shared engine's, which panic where raised.
///
/// 🚨WHERE A TEST NEEDS ONLY ITS OWN COUNTS, NOT A DEVICE OF ITS OWN
/// (🔬브러시/렌더링 2026-12-09 17:32, card
/// the-engine-crate-debug-tests-take-24-minutes-at-land): a device of a
/// test's own is up alone ([`THE_GPU`]), and compiles every pass it runs
/// afresh, so the crate's debug run was the sum of those turns — 483 s of
/// its 523, 184 turns, 20 s the longest. One device worked from many threads
/// is the case [`THE_GPU`]'s 🔬 found sound (384 compiles and binds from
/// sixteen threads; some 78,000 rounds from two).
pub(crate) fn an_engine_of_its_own() -> Engine {
    let engine = an_engine(first_engine().beside());
    on_the_shared_device(&engine);
    engine
}

/// [`an_engine_of_its_own`], handed as the C ABI hands one
/// (`gpu_engine_open_first`) and let go of as any (`gpu_engine_close`).
pub(crate) fn an_abi_engine_of_its_own() -> *mut Engine {
    an_engine_of_its_own().boxed()
}

/// The numbers the submits of the engines on [`first_engine`]'s device go
/// by (`Engine::submits_as`) — its own, and those beside it
/// ([`an_engine_of_its_own`]): an engine's threads are numbered from one.
static ON_THE_SHARED_DEVICE: RwLock<Vec<u64>> = RwLock::new(Vec::new());

/// `engine`'s submits go by a number of [`ON_THE_SHARED_DEVICE`]'s.
fn on_the_shared_device(engine: &Engine) {
    let mut numbers = ON_THE_SHARED_DEVICE.write().unwrap_or_else(PoisonError::into_inner);
    numbers.push(engine.submits_as());
}

/// Whether the engine whose submits go by `by` is on [`first_engine`]'s
/// device ([`ON_THE_SHARED_DEVICE`]).
pub(crate) fn is_on_the_shared_device(by: u64) -> bool {
    by != 0 && ON_THE_SHARED_DEVICE.read().unwrap_or_else(PoisonError::into_inner).contains(&by)
}

/// The turn a test holds for as long as a device of its own is up
/// ([`a_device_of_its_own`]): one test's at a time, beside
/// [`first_engine`]'s.
///
/// 🚨★★SEVERAL DEVICES UP AT ONCE, EACH COMPILING AND BINDING, END THE
/// PROCESS — exit 2173, which is 0x87D, the D3D12 debug layer's break on an
/// error: `Create…View: Specified CPU descriptor handle … does not refer to
/// a location in a descriptor heap`, of a heap its thread had only just
/// made. 2026-11-05 with eighteen up (blend's tests, above), and again
/// 2026-11-14 with sixteen: `device::tests` run first and all at once, ten
/// of them opened an engine each, and six more were to (🔬the dump of
/// 02:52, its stack named: wgpu's own bind group as it makes a device,
/// `create_bind_group` in `CreateUnorderedAccessView`, on the thread of a
/// test that opened one).
///
/// 🔬RTX 4080, 2026-11-14, on the code as it stood before those six:
/// sixteen threads each opening a device, compiling a kernel cold and
/// binding a buffer to it — dead within seconds, two runs of two, the same
/// stack; and of one wgpu instance all the same. The same compiles and
/// binds on ONE device from sixteen threads, 384 of them: none. Devices
/// opened and let go with nothing else, 640 on sixteen threads: none. One
/// device at work on twelve threads and others opened beside it one at a
/// time, nine minutes: none. ⚠️Why D3D12 reads such a heap so is not
/// known. Only a debug build has the layer: the crate's own tests, not the
/// app's library.
///
/// ↩️The fix of 2026-11-05 was a word — "as the app opens one device" —
/// and ten of `device::tests` and as many tests again elsewhere came to
/// open one of their own after it. So a test's
/// own device is opened under this turn and no other way
/// (`kernels/shared/one_device_turn.rs` reads the sources for it):
/// 🗣️관제 2026-11-14 04:20, the-ui-thread-never-enters-the-driver, 「이번엔
/// 쓸 수 없게 닫는다」.
///
/// 🚨★★AND NONE AT WORK BESIDE THE SHARED ONE: a device of a test's own and
/// [`first_engine`]'s at work at once wrote wrong pixels on the Surface
/// (Intel), each of them — empty composites, another test's colours —, and
/// the GPU wrote them so: read twice, alike (🔬캔버스 베이스, 2026-11-15
/// 04:06–05:23, engine-pictures-keep-to-pool-pages: devices of a probe's
/// own beside the shared one, two runs of six red within 1,012 and 3,248
/// rounds; the same work on the shared device from two threads, five runs
/// and some 78,000 rounds, none). The crate's composite tests went on
/// failing so in full runs, with this turn one device at a time beside the
/// shared one: four tests, two gates of two, and the crate run whole on
/// the Surface 2 of 8 red, those of a device of its own left out 0 of 8
/// (🔬캔버스 베이스, posed-row-composite-tests-flicker-in-full-runs,
/// 2026-11-16 13:57–14:25, the two run in turn). So the turn is the GPU's:
/// taken once the shared device is through with what it was handed, and
/// held, the shared device's submits wait for it (`Queue::submit`).
/// So taken, the crate run whole on the Surface 12 of 12 green — chance
/// gives that about one time in thirty at the rate before —, each run
/// about a quarter longer (median ~95 s against ~76 s): a test's own
/// device no longer runs beside the shared one (🔬캔버스 베이스, 2026-11-16
/// 14:31–15:0x).
/// ⚠️A test that holds it works no other device — the shared one's submit
/// would wait for the test that waits for it. ⏳Why the driver mixes two
/// devices' work is not known; the app opens one (`openAppGpuEngine`), and
/// Flutter's renderer is no D3D12 one.
static THE_GPU: RwLock<()> = RwLock::new(());

/// A test's hold on [`THE_GPU`], let go where it is dropped: after every
/// device opened under it, so it is taken first.
pub(crate) struct DeviceTurn(#[allow(dead_code)] RwLockWriteGuard<'static, ()>);

thread_local! {
    /// How many turns this thread's test holds ([`DeviceTurn`]).
    static TURNS_HELD: Cell<u32> = const { Cell::new(0) };
}

impl Drop for DeviceTurn {
    fn drop(&mut self) {
        TURNS_HELD.set(TURNS_HELD.get() - 1);
    }
}

impl DeviceTurn {
    /// An engine on the platform's first adapter, this test's own: for one
    /// whose thread or device a test ends, loses or stands alone on.
    pub(crate) fn engine(&self) -> Engine {
        an_engine(Engine::open_first())
    }

    /// [`Self::engine`], one binding holding no more than `room` bytes
    /// ([`Engine::open_first_binding`]).
    pub(crate) fn engine_binding(&self, room: u64) -> Engine {
        an_engine(Engine::open_first_binding(room))
    }
}

/// The turn for a device of the calling test's own — waited for while
/// another test has one up, and given once the shared device is through
/// with what it was handed ([`THE_GPU`]). A test that failed with it in
/// hand left it behind in good order: the lock guards nothing but the turn.
pub(crate) fn a_device_of_its_own() -> DeviceTurn {
    let turn = turn_of(&THE_GPU);
    if let Some(shared) = FIRST.get() {
        shared.through_with_all_submitted();
    }
    turn
}

/// Whether the engine whose submits go by `by` is on [`first_engine`]'s
/// device and a test has a device of its own up ([`THE_GPU`] held) — or a
/// submit of the shared device's that waited for one is not through yet
/// ([`WAITED_SUBMITS`]): that engine's submits wait for the test
/// ([`submitting`]), not for the GPU (`EngineThread::run_lent_within`).
/// Never for a device of a test's own.
pub(crate) fn held_for_its_own_device(by: u64) -> bool {
    is_on_the_shared_device(by) && held_for_a_device()
}

/// Whether another test than the calling thread's has a device of its own up,
/// as [`held_for_its_own_device`]: what the shared one is asked meanwhile
/// waits for that test, however long — and a wait for it counts none of it
/// (`folded_tests::told_within`).
pub(crate) fn held_for_another_test() -> bool {
    TURNS_HELD.get() == 0 && held_for_a_device()
}

fn held_for_a_device() -> bool {
    matches!(THE_GPU.try_read(), Err(TryLockError::WouldBlock)) || WAITED_SUBMITS.load(Ordering::Acquire) > 0
}

/// The engine whose bodies a test holds, by the number its submits go by
/// — none at 0 ([`holding_its_bodies`]).
static BODIES_HELD: AtomicU64 = AtomicU64::new(0);

/// A test's hold on the bodies lent to the engine whose submits go by
/// `by`: while it stands, no wait takes one back, begun or not
/// (`EngineThread::run_lent_within`). For a test of what a wait does with
/// a body begun — let go once the body says it began. ↩️Without it a busy
/// machine's late turn took the body back before it began, and the test
/// read the take-back's failure (card
/// two-engine-timing-tests-fail-when-the-machine-is-busy, 12-04 12:14:
/// device.rs left -1 · right 7, five lands at once).
pub(crate) struct BodiesHeld(());

impl Drop for BodiesHeld {
    fn drop(&mut self) {
        BODIES_HELD.store(0, Ordering::Release);
    }
}

/// [`BodiesHeld`] for the engine whose submits go by `by`.
pub(crate) fn holding_its_bodies(by: u64) -> BodiesHeld {
    BODIES_HELD.store(by, Ordering::Release);
    BodiesHeld(())
}

/// Whether a test holds the bodies of the engine whose submits go by `by`
/// ([`holding_its_bodies`]).
pub(crate) fn holds_its_bodies(by: u64) -> bool {
    by != 0 && BODIES_HELD.load(Ordering::Acquire) == by
}

/// The shared device's submits that found a test's own device up and
/// waited for it ([`submitting`]), till each is through: what the test held
/// of an engine's thread there outlasts its turn by the submit it held.
///
/// 🚨A SUBMIT THAT WAITED FOR A TEST STANDS FOR IT TILL IT IS THROUGH: let
/// go, the turn leaves that submit still to make — and on a heavy machine
/// the driver took it longer than the limit a test lends a body by, which
/// took the shared engine for gone and every test after it red. 🔬Main PC,
/// 2026-11-30 00:47, a landing gate's crate run in debug: 782 red, the
/// first told 「it took no step within 100ms, a body asked at
/// src/device.rs:3897:27 waiting」 (the test of a body behind such a
/// submit); the same input in release, and in debug again ten minutes
/// later, green; no driver event. ↩️Till then the turn's own end and one
/// window past it were all that was held: a submit let go near a window's
/// end had that window to step in.
static WAITED_SUBMITS: AtomicU64 = AtomicU64::new(0);

/// How many of the shared device's submits wait for a test's own device
/// now ([`WAITED_SUBMITS`]) — a test's word that one it made is waiting.
pub(crate) fn submits_waiting() -> u64 {
    WAITED_SUBMITS.load(Ordering::Acquire)
}

/// A submit's hold on [`THE_GPU`] ([`submitting`]), counted among
/// [`WAITED_SUBMITS`] till it goes where it waited for a test to take it.
pub(crate) struct SubmitTurn {
    _turn: RwLockReadGuard<'static, ()>,
    waited: bool,
}

impl SubmitTurn {
    /// Whether this submit waited for a test's own device.
    fn waited(&self) -> bool {
        self.waited
    }
}

impl Drop for SubmitTurn {
    fn drop(&mut self) {
        if self.waited {
            WAITED_SUBMITS.fetch_sub(1, Ordering::AcqRel);
        }
    }
}

/// A hold on `turn` — the tests' ([`a_device_of_its_own`]), or one a
/// test of the turn keeps for itself, where no other test waits.
pub(crate) fn turn_of(turn: &'static RwLock<()>) -> DeviceTurn {
    let turn = turn.write().unwrap_or_else(PoisonError::into_inner);
    TURNS_HELD.set(TURNS_HELD.get() + 1);
    DeviceTurn(turn)
}

/// A submit's hold on [`THE_GPU`] where the engine whose submits go by
/// `by` is on [`first_engine`]'s device — none for a device of a test's
/// own. One that finds a test's device up waits for it, counted as it
/// waits ([`WAITED_SUBMITS`]).
pub(crate) fn submitting(by: u64) -> Option<SubmitTurn> {
    if !is_on_the_shared_device(by) {
        return None;
    }
    let turn = match THE_GPU.try_read() {
        Ok(turn) => return Some(SubmitTurn { _turn: turn, waited: false }),
        Err(TryLockError::Poisoned(turn)) => return Some(SubmitTurn { _turn: turn.into_inner(), waited: false }),
        Err(TryLockError::WouldBlock) => {
            WAITED_SUBMITS.fetch_add(1, Ordering::AcqRel);
            THE_GPU.read().unwrap_or_else(PoisonError::into_inner)
        }
    };
    Some(SubmitTurn { _turn: turn, waited: true })
}

/// `buffer`'s bytes once the GPU is done with all that was submitted — the
/// engine's own read-back (`Engine::read_buffer`), which the cel pixel pass
/// hands the app its runs by. The buffer is `COPY_SRC`.
/// The parts `engine` told since it was last asked (took.rs,
/// `Whose::Part`), each by where it was asked, of the files whose path
/// holds `file` — `engine` timed (`gpu_engine_timed`).
pub(crate) fn parts_told(engine: &Engine, file: &str) -> Vec<String> {
    let mut buffer = vec![0u8; 1 << 16];
    // SAFETY: the engine is live through the call, and the buffer holds
    // what it is said to.
    let length = unsafe { crate::device::gpu_engine_took(engine, buffer.as_mut_ptr(), buffer.len()) };
    let told = String::from_utf8_lossy(&buffer[..length.min(buffer.len())]).replace('\\', "/");
    told.lines()
        .filter_map(|line| line.strip_prefix("part "))
        .map(|line| line.split(' ').next().unwrap_or_default().to_owned())
        .filter(|place| place.contains(file))
        .collect()
}

/// The first of `sizes` whose work `took` reads past `past`, and what it
/// read: work sized to the machine the test runs on, however quick its GPU,
/// where a test needs work that holds it a while. None where a run fails,
/// or the last size reads short of `past` — the last error says.
///
/// 🚨A TEST'S WORK IS NO FIXED SIZE (관제 12-18 · 12-19, four times on the
/// main PC: a gigabyte cleared in 3.9 ms where 4 were asked, a lens blur
/// of 12 × 12 tiles at a radius of 150 in 24.9 ms where 100 were): what
/// took one machine long enough takes another a fraction of it, and the
/// premise falls there.
pub(crate) fn grown_past(
    past: std::time::Duration,
    sizes: std::ops::RangeInclusive<u32>,
    mut took: impl FnMut(u32) -> Option<std::time::Duration>,
) -> Option<(u32, std::time::Duration)> {
    let mut read = None;
    for size in sizes {
        let took = took(size)?;
        if took >= past {
            return Some((size, took));
        }
        read = Some(took);
    }
    crate::fail(format!("the most work took {read:?}, short of {past:?}"))
}

pub fn read_buffer(engine: &Engine, buffer: &wgpu::Buffer) -> Vec<u8> {
    engine.read_buffer(buffer).expect("read back")
}

/// A pool on [`first_engine`] holding `tiles` — a stored tile's bytes each
/// — on a cel of its own, and their places: what a test of the C ABI
/// names its tiles by. ⛔ONE: the executor's ABI tests and the cel pixel
/// kernels' each wrote it, and the fill's came as a third (11-12).
pub(crate) fn stored(tiles: &[Vec<u8>]) -> (Pool, Vec<TileAt>) {
    let engine = first_engine();
    let mut pool = Pool::new(engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let bytes: Vec<&[u8]> = tiles.iter().map(Vec::as_slice).collect();
    let places = pool.store(engine, cel, &bytes).expect("store");
    (pool, places)
}

/// What the calling thread's next done on `engine` is told
/// (`Engine::done_then`): the bodies it handed over unwaited through, or
/// the first that failed and why, and the GPU done with what they
/// submitted — and, on an engine that is timed, once what its stamps read
/// is told too ([`crate::clock::Clock::all_home`]).
pub(crate) fn done_here(engine: &Engine) -> Result<(), String> {
    let (tell, told) = std::sync::mpsc::channel();
    engine.done_then(move |done| {
        let _ = tell.send(done);
    });
    let done = told.recv().expect("a done is told, once");
    if let (true, Some(clock)) = (engine.is_timed(), &engine.queue.clock) {
        clock.all_home();
    }
    done
}

/// Work for a test to hand the GPU ahead of, or beside, what it times:
/// clears of one buffer of 64 MB, `count` of them, as many as take the GPU
/// what a test asks alone, by its own clock ([`clears_past`]).
#[derive(Clone)]
pub(crate) struct Clears {
    buffer: wgpu::Buffer,
    count: u32,
}

impl Clears {
    /// The clears, encoded on `encoder`.
    pub(crate) fn on(&self, encoder: &mut wgpu::CommandEncoder) {
        for _ in 0..self.count {
            encoder.clear_buffer(&self.buffer, 0, None);
        }
    }

    /// The clears, on an encoder of their own, not submitted.
    pub(crate) fn encoded(&self, engine: &Engine) -> wgpu::CommandEncoder {
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        self.on(&mut encoder);
        encoder
    }

    /// The clears, submitted as one.
    pub(crate) fn submit(&self, engine: &Engine) {
        engine.queue.submit([self.encoded(engine).finish()]);
    }
}

/// [`Clears`] that take `engine`'s GPU — by its own clock
/// (`GpuClock`), the least of [`LEAST_OF`] runs ([`least_took`]) — `past`
/// alone at the least: from 16, doubled till they do, up to 4096
/// ([`grown_past`]). None where the device has no clock, or where 4096 do
/// not — the last error says, for the test to say its premise fell.
///
/// 🚨GROWN TILL THEY HOLD THE GPU, NEVER FIXED (관제 12-18 20:2x, 21:1x):
/// a gigabyte cleared stood for work that holds the GPU till then, and
/// fell twice on the main PC's GPU in a release run — cleared in 1.8 ms
/// under a probe's premise of eight of its runs, in 3.9 under a body's
/// clock's premise of 4 ms. ↩️Grown by a loop of its own, till a lens blur
/// was grown so too (관제 12-19: one helper for both).
pub(crate) fn clears_past(engine: &Engine, past: std::time::Duration) -> Option<Clears> {
    engine.queue.clock.as_ref()?;
    let buffer = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("cleared"),
        size: 64 << 20,
        usage: wgpu::BufferUsages::COPY_DST,
        mapped_at_creation: false,
    });
    let clears = |doublings: u32| {
        let count = 16 << doublings;
        Clears { buffer: buffer.clone(), count }
    };
    // 🔬Their first run on the buffer took the Surface's GPU twice what
    // the same clears took later: 55–67 ms against 26 (12-18) — run once
    // untimed, as the work a test hands later finds it.
    clears(0).submit(engine);
    let (doublings, _) = grown_past(past, 0..=8, |doublings| {
        let clears = clears(doublings);
        least_took(engine, &|| {}, &|| clears.submit(engine))
    })?;
    Some(clears(doublings))
}

/// How many runs a test's GPU clock reads take the least of
/// ([`least_took`]).
pub(crate) const LEAST_OF: usize = 3;

/// What `own` took `engine`'s GPU by its own clock (`GpuClock`), `ahead`
/// run before the clock starts: the least of [`LEAST_OF`] runs. None where
/// the device has no clock, or one run's stamps went unread.
///
/// 🚨THE LEAST, AS THE WORK ALONE TAKES IT (관제 12-18 23:1x, the third
/// red): the device is the machine's, and another process's work run
/// between a run's stamps is read as its own — never less. The same clears
/// read 89.2 ms sized, and 1.9 ms in a body handed over unwaited a moment
/// later, on the main PC's GPU in a landing's crate run beside other
/// sessions' GPU tests; a test held a body's clock to the first. It sizes
/// work now: ↩️a test held its reads to the least, till the least too fell
/// under the suite's other tests and it read them in pairs
/// ([`one_pair_holds`]).
pub(crate) fn least_took(engine: &Engine, ahead: &dyn Fn(), own: &dyn Fn()) -> Option<std::time::Duration> {
    let mut least = None;
    for _ in 0..LEAST_OF {
        let took = took_once(engine, ahead, own)?;
        least = Some(least.map_or(took, |least: std::time::Duration| least.min(took)));
    }
    least
}

/// What `own` took `engine`'s GPU by its own clock (`GpuClock`), `ahead`
/// run before the clock starts: one run. None where the device has no
/// clock, or the run's stamps went unread.
pub(crate) fn took_once(engine: &Engine, ahead: &dyn Fn(), own: &dyn Fn()) -> Option<std::time::Duration> {
    ahead();
    let clock = crate::device::GpuClock::start(engine)?;
    own();
    clock.elapsed(engine)
}

/// How many pairs of the GPU's times a test reads at the most for one to
/// hold ([`one_pair_holds`]), and how long it waits after one that does not.
pub(crate) const PAIRS: usize = 32;
const PAUSE: std::time::Duration = std::time::Duration::from_millis(50);

/// The first pair `read` reads that `holds` — what a test's GPU clock
/// compares, read back to back — of up to [`PAIRS`], [`PAUSE`] apart;
/// else every pair read, for the test to say.
///
/// 🚨ONE PAIR OF MANY HOLDS, NEVER ONE READ (관제 12-19 00:5x, the fourth
/// red): the work alone read 31.9 ms as the least of three runs, and 2.5
/// ms in a body a moment later, on the main PC's GPU in a crate release
/// run — the other tests on the GPU held it longer than three runs took,
/// and the test alone held 6 times of 6. A clock a bug makes read short
/// or long reads so in every pair: none holds.
pub(crate) fn one_pair_holds<T: Copy>(mut read: impl FnMut() -> T, holds: impl Fn(T) -> bool) -> Result<T, Vec<T>> {
    let mut pairs = Vec::with_capacity(PAIRS);
    for _ in 0..PAIRS {
        let pair = read();
        if holds(pair) {
            return Ok(pair);
        }
        pairs.push(pair);
        std::thread::sleep(PAUSE);
    }
    Err(pairs)
}

/// The last error a call of the C ABI left, as the app reads it.
pub fn last_error() -> String {
    let mut buffer = [0u8; 256];
    // SAFETY: `buffer` holds its length.
    let length = unsafe { crate::gpu_engine_last_error(buffer.as_mut_ptr(), buffer.len()) };
    String::from_utf8_lossy(&buffer[..length.min(buffer.len())]).into_owned()
}

/// Bytes this thread holds from the heap, so a test sees a free give back
/// what its new took — a leak answers like a free
/// (`kernels/shared/every_free.rs`).
///
/// ⛔ONE A CRATE: Rust takes one `#[global_allocator]` in a crate, so every
/// test of this one counts here, the ink entry's among them (캔버스 베이스,
/// connection-round-checklist 2026-11-08 00:10). A third crate that
/// counts is where they move into a test crate of the workspace's, as the
/// ledger's reader did (브러시/렌더링 00:08). ↩️fx_plugin's tests counted
/// the same way in a crate of their own, the second, till the spec 1 fx
/// host went (fx-plugin-sdk-publish, 2026-12-02).
struct Counting;

thread_local! {
    static HELD: std::cell::Cell<isize> = const { std::cell::Cell::new(0) };
}

pub fn held() -> isize {
    HELD.with(std::cell::Cell::get)
}

/// `bytes`, what this thread is counted to hold from here on: a verb's
/// body runs on a thread of the engine's as a call of its caller's, with
/// its caller's count and back with it (`Callers`, in `device.rs`).
pub fn put_held(bytes: isize) {
    HELD.with(|held| held.set(bytes));
}

fn count(bytes: isize) {
    let _ = HELD.try_with(|held| held.set(held.get() + bytes));
}

// SAFETY: the system's allocator, counted.
unsafe impl std::alloc::GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: std::alloc::Layout) -> *mut u8 {
        count(layout.size() as isize);
        // SAFETY: the caller's contract.
        unsafe { std::alloc::System.alloc(layout) }
    }

    unsafe fn dealloc(&self, at: *mut u8, layout: std::alloc::Layout) {
        count(-(layout.size() as isize));
        // SAFETY: the caller's contract.
        unsafe { std::alloc::System.dealloc(at, layout) }
    }
}

#[global_allocator]
static COUNTING: Counting = Counting;

#[test]
fn the_tests_share_one_device() {
    assert!(std::ptr::eq(first_engine(), first_engine()));
}

// 🚨A submit of the shared engine's that waited for a test's own device
// holds its thread for that test till it is through, the turn let go or
// not ([`WAITED_SUBMITS`]) — and no longer: what other tests' submits
// waited for goes as they go through.
#[test]
fn a_submit_that_waited_for_a_tests_own_device_is_the_tests_till_it_is_through() {
    use std::sync::mpsc;
    use std::time::{Duration, Instant};
    let by = first_engine().submits_as();
    // A submit that found the turn free waited for nothing: the turn is
    // held again till one comes to it while it is up.
    let (hold, finish) = loop {
        let turn = a_device_of_its_own();
        assert!(held_for_its_own_device(by), "the turn up");
        let (entered, entering) = mpsc::channel();
        let (finish, finishing) = mpsc::channel::<()>();
        let submit = std::thread::spawn(move || {
            let hold = submitting(by).expect("the shared engine's");
            entered.send(hold.waited()).expect("the test");
            let _ = finishing.recv();
        });
        std::thread::sleep(Duration::from_millis(200));
        drop(turn);
        if entering.recv().expect("the submit") {
            break (submit, finish);
        }
        drop(finish);
        submit.join().expect("the submit");
    };
    assert!(held_for_its_own_device(by), "the turn let go, the submit that waited for it not through");
    drop(finish);
    hold.join().expect("the submit");
    // Other tests' turns and the submits that waited for them hold it as
    // well, each for a while: it goes in the first gap between them.
    let since = Instant::now();
    while held_for_its_own_device(by) {
        assert!(since.elapsed() < Duration::from_secs(120), "held past every submit through");
        std::thread::sleep(Duration::from_millis(10));
    }
}

// Work grows till it takes past what a test asks, its first size that
// does; none where none does, or a run fails.
#[test]
fn work_grows_till_it_takes_past_what_is_asked() {
    use std::time::Duration;
    let took = |size: u32| Some(Duration::from_millis(u64::from(size) * 10));
    assert_eq!(grown_past(Duration::from_millis(25), 0..=5, took), Some((3, Duration::from_millis(30))));
    assert_eq!(grown_past(Duration::from_millis(30), 0..=5, took), Some((3, Duration::from_millis(30))));
    assert_eq!(grown_past(Duration::from_millis(60), 0..=5, took), None);
    assert_eq!(last_error(), "the most work took Some(50ms), short of 60ms");
    assert_eq!(grown_past(Duration::ZERO, 0..=5, |_| None), None);
}

// The reads end at the first pair that holds, and where none does every
// pair is told, PAIRS of them.
#[test]
fn the_reads_end_at_the_first_pair_that_holds() {
    let mut reads = 0;
    let held = one_pair_holds(
        || {
            reads += 1;
            (reads, 3)
        },
        |(read, past)| read >= past,
    );
    assert_eq!((held, reads), (Ok((3, 3)), 3));
    let mut reads = 0;
    let none = one_pair_holds(
        || {
            reads += 1;
            reads
        },
        |_| false,
    );
    assert_eq!(none, Err((1..=PAIRS).collect()));
}
