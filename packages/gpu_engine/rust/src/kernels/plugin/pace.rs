//! How fast the engine's device spends a plugin's share — what a run's
//! chunks are sized by (an-endless-plugin-stalls-the-app 11-10 16:44 ① ·
//! 11-11 11:25 ⑤): a chunk holds as many workgroups as finish within
//! [`CHUNK_BUDGET`] were every invocation of them to run all it may —
//! its straight code and its whole share (fx_wgsl's `Kernel::most`) —, so
//! no submit keeps the device past it however a plugin spends.
//! A camera lens blur's gather is chunked by the same pace and budget
//! (blur/lens.rs, lens-blur-sends-every-band-in-one-submit 2026-11-22),
//! and a composite's walk (by what composite/step_cost.rs measures, the-galaxy-loses-its-gpu-under-every-
//! onion-row-and-the-engine-stays-dead 2026-12-18 · 19).
//!
//! 🗣️관제 2026-11-11 11:25: measured on the device the app opened at the
//! first plugin run of that run of the app — ⛔never as the app starts
//! (Q15: what the app compiles ahead holds back every user's first
//! picture) — its kernel compiled at the engine's compiler turn as any
//! plugin's is (`Plugin::open`), then kept on the engine.
//!
//! The probe spends its share on the slowest charge measured (🔬Surface
//! Pro 11, 2026-11-11 11:22: an unsigned division, of six forms — a
//! multiply-add took a tenth of it), so a share spent on anything
//! else takes less.

use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

use fx_wgsl::{Frame, Value, open};

use super::Plugin;
use crate::device::{Engine, GpuClock, OwnClock};
use crate::fail;

/// The longest one chunk keeps the device: a value no picture shows, so
/// the host's (16:44 ①) — what else the device draws waits no longer, and
/// it is far under Windows' ~2 s reset.
pub(crate) const CHUNK_BUDGET: Duration = Duration::from_millis(100);

/// The longest one chunk of a run nobody waits for yet keeps it
/// ([`GivenUp::is_ahead`]): a picture of a 60 Hz screen.
///
/// 🗣️관제 2027-01-01 (card a-stroke-on-a-lens-frame-just-stepped-to-waits-
/// for-its-picture): 「아무도 청하지 않은 일이 다음 프레임의 그림이나 첫 획을
/// 100ms 기다리게 하면 안 됩니다. 미리 도는 것의 덩이는 한 화면의 시간(16ms
/// 안팎) 안으로. 덩이가 작아 전체가 느려지는 것은 괜찮습니다」.
pub(crate) const AHEAD_BUDGET: Duration = Duration::from_millis(16);

/// The most chunks one batch takes, however quick they come back: a run
/// whose spend leaps from next to nothing to its whole share keeps the
/// engine's own work waiting behind a batch for no more than this many
/// [`CHUNK_BUDGET`]s — each chunk is still a submit of its own, so no
/// submit keeps the device past one.
pub(super) const MOST_IN_A_BATCH: usize = 16;

/// How many of a run's chunks go to the device before its cut is read
/// (`Plugin::chunked`): one at first, twice as many after a batch that
/// came back within half a [`CHUNK_BUDGET`], half as many after one that
/// took longer than one. So a batch keeps the engine's own work waiting
/// behind it no longer than one chunk at its whole share may: a plug-in
/// that spends next to nothing waits for the device a few times a
/// picture, a dear one's chunks go one at a time.
///
/// ⚠️What a batch took is timed from its first submit to its cut read —
/// a wait's own round trip in it, whatever the chunks cost: 🔬a chunk of
/// a few pixels came back in 3–7 ms in the crate's tests (11-17), where
/// the app's waited 0.36 ms. A budget of a few ms never let a batch grow
/// there.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Batches {
    size: usize,
    /// What a batch is held to ([`Batches::within`]).
    budget: Duration,
}

impl Default for Batches {
    fn default() -> Self {
        Self::within(CHUNK_BUDGET)
    }
}

impl Batches {
    /// Batches held to `budget`: a chunk's at its whole share in every run
    /// ([`Default`]); another only where a test counts the waits apart
    /// from the clock — 🔬the crate's debug run, a thousand tests at once,
    /// came back past a chunk's budget: 73 waits for 512 chunks where
    /// alone there were some forty (11-17).
    pub(super) fn within(budget: Duration) -> Self {
        Self { size: 1, budget }
    }

    /// Batches the first of which takes `chunks`, reckoned to be back within
    /// half a [`CHUNK_BUDGET`]: known before it goes, what a batch back that
    /// soon tells the one after it ([`Batches::took`]).
    pub(crate) fn beginning_with(chunks: usize) -> Self {
        Self { size: chunks.clamp(1, MOST_IN_A_BATCH), ..Self::default() }
    }

    /// How many chunks the next batch takes.
    pub(crate) fn size(&self) -> usize {
        self.size
    }

    /// The batch just read back `took`, from its first submit to its cut.
    pub(super) fn took(&mut self, took: Duration) {
        if took * 2 <= self.budget {
            self.size = (self.size * 2).min(MOST_IN_A_BATCH);
        } else if took > self.budget {
            self.size = (self.size / 2).max(1);
        }
    }
}

/// A run's chunks, each a submit of its own, as they go to the device a
/// batch at a time — as many as [`Batches`] says — and what each batch
/// reads back once it is through ([`batched`], [`batched_then`]).
pub(crate) trait Chunked: Send + 'static {
    /// How a run of them ends.
    type Ended: Send + 'static;

    /// Whether a chunk is still to go.
    fn goes_on(&self) -> bool;

    /// Submits the next chunk, a submit of its own.
    fn submit_next(&mut self, engine: &Engine);

    /// What a batch reads back once its chunks are through — none where it
    /// reads nothing but that they are.
    fn told(&self) -> Option<wgpu::Buffer>;

    /// How the run ended, by what the batch just through read back of
    /// [`Self::told`] — nothing where it reads none: none where another
    /// batch is to go.
    fn heard(&mut self, told: &[u8]) -> Option<Self::Ended>;
}

/// `chunked`'s run, a batch at a time as `batches` says, what each batch
/// tells waited for on the calling thread: how it ended — none where the
/// device failed (the last error says). The run from words — the pace's
/// probe, as the device is opened, and the tests (`Plugin::chunked`).
pub(crate) fn batched<C: Chunked>(engine: &Engine, mut chunked: C, mut batches: Batches) -> Option<C::Ended> {
    loop {
        let began = Instant::now();
        batch(engine, &mut chunked, &batches);
        let told = match chunked.told() {
            Some(told) => engine.read_buffer(&told)?,
            None => engine.wait().map(|()| Vec::new())?,
        };
        batches.took(began.elapsed());
        if let Some(ended) = chunked.heard(&told) {
            return Some(ended);
        }
    }
}

/// The word who asked for a run sets once nobody waits for it any more, on
/// any thread — or none, of a run waited for to its end: no batch of a run
/// given up is submitted past the one on its way ([`batched_then`]). Or that
/// nobody waits for it yet ([`Self::is_ahead`]).
///
/// 🚨THE NEXT PICTURE STANDS BEHIND THE ONE BEFORE IT (card
/// a-tamabokes-radius-dragged-shows-its-last-picture-seconds-late,
/// 관제 2026-12-31): 🔬iPhone 17 Pro Max, a radius of 50 typed to 132 was seen
/// 3.7 s after, to 436 11 s after — behind a run of the value before, which
/// was begun and ran to its end for no one.
#[derive(Clone)]
pub(crate) struct GivenUp(*const AtomicU32);

// SAFETY: the word is read and written whole, by whichever thread, and lives
// as long as the run ([`GivenUp::told_by`]).
unsafe impl Send for GivenUp {}

impl GivenUp {
    /// What the word says of a run: that nobody waits for it any more, and
    /// that nobody does yet. Any other, that it is waited for.
    pub(crate) const SO: u32 = 1;
    pub(crate) const AHEAD: u32 = 2;

    /// Of a run waited for to its end.
    pub(crate) const NEVER: Self = GivenUp(std::ptr::null());

    /// Told by `word` ([`Self::SO`], [`Self::AHEAD`]).
    ///
    /// # Safety
    /// `word` is null — never — or an aligned word live till the run it is
    /// given to is through, written from there on by whole words alone.
    pub(crate) const unsafe fn told_by(word: *const u32) -> Self {
        GivenUp(word.cast())
    }

    /// Whether it is, by now.
    pub(crate) fn is_so(&self) -> bool {
        self.says(Self::SO)
    }

    /// Whether nobody waits for the run yet: run before it is asked for, its
    /// chunks are cut to [`AHEAD_BUDGET`] ([`Self::paced`]), and its batches
    /// held to it ([`Self::held`]).
    pub(crate) fn is_ahead(&self) -> bool {
        self.says(Self::AHEAD)
    }

    /// What `make` makes, unless the run [`Self::is_so`] (the last error
    /// says): asked before each thing a run makes that takes long to make.
    ///
    /// 🚨NOT BETWEEN ITS BATCHES ALONE (card a-stroke-on-a-lens-frame-just-
    /// stepped-to-waits-for-its-picture, 2027-01-03): a lens begun for a
    /// frame was 38 ms making its memory on the Surface before its first
    /// batch, and the frame stepped to meanwhile stood behind all of it.
    pub(crate) fn unless_so<T>(&self, make: impl FnOnce() -> T) -> Option<T> {
        if self.is_so() {
            return fail("a run was given up: nobody waits for it");
        }
        Some(make())
    }

    fn says(&self, what: u32) -> bool {
        // SAFETY: null, or live ([`Self::told_by`]).
        unsafe { self.0.as_ref() }.is_some_and(|word| word.load(Ordering::Relaxed) == what)
    }

    /// `pace`, by which a run's chunks are cut — of one nobody waits for yet,
    /// as were the device as many times slower as [`AHEAD_BUDGET`] is less
    /// than [`CHUNK_BUDGET`].
    pub(crate) fn paced(&self, pace: Pace) -> Pace {
        if !self.is_ahead() {
            return pace;
        }
        let slower = CHUNK_BUDGET.as_secs_f64() / AHEAD_BUDGET.as_secs_f64();
        Pace { lane: pace.lane * slower, pixel: pace.pixel * slower }
    }

    /// `batches`, a run's — of one nobody waits for yet, held to
    /// [`AHEAD_BUDGET`].
    ///
    /// 🔬THEY GROW ALL THE SAME (검증/맥, 2027-01-02, a MacBook Neo): a chunk
    /// is cut by the dearest its work may be and comes back far sooner, so one
    /// at a time waited more than it ran — a tamaboke of 60 took 0.49–0.75 s
    /// ahead and 0.3–0.35 waited for.
    pub(crate) fn held(&self, batches: Batches) -> Batches {
        if self.is_ahead() { Batches { budget: AHEAD_BUDGET, ..batches } } else { batches }
    }
}

/// [`batched`] with no wait for the GPU: a batch submitted, what it tells
/// read and told back on the engine's thread ([`Engine::read_back`],
/// [`Engine::done_back`]) — in turn behind what else it was handed
/// meanwhile — and the next batch submitted there; `then` told how the run
/// ended, back on that thread: nothing where a read failed — or where it was
/// [`GivenUp`], heard before each batch.
///
/// 🚨WHY UNWAITED (card the-first-stroke-on-a-frame-come-to-runs-its-
/// plugins-once, 관제 2026-11-25 순서 「told 막고 읽기 → 안 막게」): a
/// plug-in's cut was read with a wait on the engine's thread, a batch at a
/// time — 🔬4.3–5.6 ms a write of the measuring scene's after the double
/// composite went (k2439, 6.1–10.7 before), every body handed the engine
/// meanwhile standing behind it. ↩️Waited for till 2026-11-25
/// ([`batched`], which the run from words keeps).
pub(crate) fn batched_then<C: Chunked>(
    engine: &Engine,
    mut chunked: C,
    batches: Batches,
    given_up: GivenUp,
    then: impl FnOnce(&Engine, Option<C::Ended>) + Send + 'static,
) {
    let mut batches = given_up.held(batches);
    let began = Instant::now();
    if given_up.unless_so(|| batch(engine, &mut chunked, &batches)).is_none() {
        return then(engine, None);
    }
    let asked = chunked.told();
    let heard = move |engine: &Engine, told: Option<Vec<u8>>| {
        let Some(told) = told else {
            return then(engine, None);
        };
        batches.took(began.elapsed());
        match chunked.heard(&told) {
            Some(ended) => then(engine, Some(ended)),
            None => batched_then(engine, chunked, batches, given_up, then),
        }
    };
    match asked {
        Some(asked) => engine.read_back(&asked, heard),
        None => engine.done_back(move |engine, done| heard(engine, done.then(Vec::new))),
    }
}

/// Submits the next of `chunked`'s chunks, as many as `batches` takes.
fn batch(engine: &Engine, chunked: &mut impl Chunked, batches: &Batches) {
    for _ in 0..batches.size() {
        if !chunked.goes_on() {
            return;
        }
        chunked.submit_next(engine);
    }
}

/// What the turns a probe's run is given add to it before they stop
/// growing: long enough that the run's own cost, and how much that jumps,
/// are lost in it ([`turn_time_of`]).
pub(super) const STEP: Duration = Duration::from_millis(10);

/// How many times the turns a probe's run is given grow from one run to
/// the next: a run's own cost is most of it till its turns are many
/// (🔬main PC, 11-18: the 512² probe took 3–6 ms at 256 turns, 11 at 8,192
/// and 28 at 65,536), so a step that taught nothing is passed by quickly —
/// and the run that ends the walk still keeps the device well inside a
/// chunk's [`CHUNK_BUDGET`]: under 4/3 · 4 · [`STEP`].
const GROWTH: u32 = 4;

/// The most turns a probe run is given — a device too slow to reach
/// [`STEP`] under it is measured at it.
pub(super) const MOST_TURNS: u32 = 1 << 24;

/// Each invocation divides its word as many turns as value 0 says.
pub(super) const PROBE: &str = "@compute @workgroup_size(16, 16)\n\
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n\
  let here = anicel_here();\n\
  var n = anicel_in(here.x, here.y);\n\
  let turns = u32(anicel_value(0, 0));\n\
  for (var i = 0u; i < turns; i++) { n = (n / ((n & 7u) + 1u)) ^ (i * 2654435761u); }\n\
  anicel_out(n);\n\
}\n\
fn anicel_reach() -> u32 { return 0u; }\n";

/// The probe's workgroup, across and down.
const GROUP: usize = 16;

/// The side of the probe's picture that fills the device: 1,024 groups.
const FULL: usize = 512;

/// One charge's time on the engine's device, in seconds.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Pace {
    /// On a lane of a workgroup alone on the device — its latency.
    lane: f64,
    /// Over a pixel of a picture that fills the device — its throughput.
    pixel: f64,
}

impl Pace {
    /// What a device is taken to spend till its own is measured
    /// ([`Pace::known`]): the slowest met. 🔬The Galaxy Tab S9 Ultra lays
    /// 512 steps over a tile at their dearest, 4,000 charges a pixel of
    /// each, in some 150 ms (composite/mod.rs's `UNTOLD_STEPS`, 2026-12-19).
    pub(crate) const UNTOLD: Self = Self { lane: 0.0, pixel: 4.5e-12 };

    /// The engine's, measured at the first ask — the app's where it makes
    /// the effect chains ready (`gpu_engine_composite_chains` has why).
    pub(crate) fn of(engine: &Engine) -> Option<Self> {
        if let Some(&pace) = engine.plugin_pace.get() {
            return Some(pace);
        }
        let measured = Self::measured(engine)?;
        Some(*engine.plugin_pace.get_or_init(|| measured))
    }

    /// The engine's where it was measured, none where not — never measured
    /// here: asked where a wait for the probe would hold what asks, a
    /// walk of a composite's (`Composite::walk_laid`). The app measures it
    /// before the first picture is asked for (`gpu_engine_composite_chains`,
    /// in what it compiles ahead).
    pub(crate) fn known(engine: &Engine) -> Option<Self> {
        engine.plugin_pace.get().copied()
    }

    /// The probe's kernels made, and none run: all a bake asks of the pace
    /// (`Composite::paced`).
    pub(crate) fn compiled(engine: &Engine) -> Option<()> {
        Self::probe(engine).map(drop)
    }

    fn probe(engine: &Engine) -> Option<Plugin> {
        let kernel = open(PROBE).unwrap_or_else(|refusal| panic!("the host's probe: {refusal}"));
        match Plugin::open(engine, kernel) {
            Ok(plugin) => Some(plugin),
            Err(why) => fail(format!("the device refused the probe: {why}")),
        }
    }

    fn measured(engine: &Engine) -> Option<Self> {
        let plugin = Self::probe(engine)?;
        let turn = plugin.kernel.loops()[0].turn as f64;
        let lane = turn_time(engine, &plugin, GROUP, 1 << 12)? / turn;
        let pixel = turn_time(engine, &plugin, FULL, 1 << 8)? / turn / (FULL * FULL) as f64;
        Some(Self { lane, pixel })
    }

    /// The most workgroups of `group` pixels one chunk takes when each
    /// invocation may run `most` charges ([`Self::within`] a
    /// [`CHUNK_BUDGET`]).
    pub(crate) fn chunk(&self, most: u32, group: u32) -> u64 {
        self.within(CHUNK_BUDGET, most, group)
    }

    /// The most workgroups of `group` pixels, each invocation running `most`
    /// charges, that finish within `budget` — or within the time one lane
    /// takes to run them, where that is longer — and one at least.
    pub(crate) fn within(&self, budget: Duration, most: u32, group: u32) -> u64 {
        let most = f64::from(most.max(1));
        let within = budget.as_secs_f64().max(most * self.lane);
        let groups = within / (most * self.pixel * f64::from(group.max(1)));
        (groups as u64).max(1)
    }

    #[cfg(test)]
    pub(crate) fn new(lane: f64, pixel: f64) -> Self {
        Self { lane, pixel }
    }

    /// Its charge over a pixel of a full device — what a kernel's own cost
    /// is measured against (lens.rs's `ROW_CHARGES`, composite/step_cost.rs).
    pub(crate) fn pixel(&self) -> f64 {
        self.pixel
    }
}

/// The seconds one turn of the probe takes over a `side`-square picture,
/// its turns from `turns` ([`turn_time_of`]).
fn turn_time(engine: &Engine, plugin: &Plugin, side: usize, turns: u32) -> Option<f64> {
    let mut run = runs(engine, plugin, side);
    turn_time_of(|turns| Some(run(turns)?.min(run(turns)?)), turns, MOST_TURNS)
}

/// The seconds a run of the probe `plugin` over a `side`-square picture
/// takes, given so many turns — by the GPU's own clock where the device has
/// one ([`GpuClock`]): what it took of the run's submits, not of the work
/// others handed it, which the run's waits wait out. Else by the body's
/// own ([`OwnClock`]): the jobs that held the engine's turn while the run
/// waited to have it back, once the GPU was through, are not the device's.
pub(super) fn runs<'a>(engine: &'a Engine, plugin: &'a Plugin, side: usize) -> impl FnMut(u32) -> Option<f64> + 'a {
    let input: Vec<u32> = (0..(side * side) as u32).map(|at| at.wrapping_mul(2654435761) | 1).collect();
    let mut output = vec![0; side * side];
    move |turns: u32| -> Option<f64> {
        let values = [Value { words: [turns as i32, 0, 0, 0], ..Value::default() }];
        let frame = square(side, &input, &values);
        let (ran, took) =
            seconds_of(engine, || plugin.run(engine, &frame, &mut output, u64::MAX, Batches::default()))?;
        match ran {
            Ok(_) => Some(took),
            Err(_) => fail("the probe was cut"),
        }
    }
}

/// The frame of a picture `side` across and down, drawn from `input` as wide
/// at no moment of any: what the host asks a device something by.
pub(super) fn square<'a>(side: usize, input: &'a [u32], values: &'a [Value]) -> Frame<'a> {
    let edge = side as i32;
    Frame {
        out_origin: [0, 0],
        out_size: [edge, edge],
        in_origin: [0, 0],
        in_size: [edge, edge],
        frame: 0,
        time_q16: 0,
        rate_q16: 24 << 16,
        scale_q16: 1 << 16,
        size: [edge, edge],
        fuel: u32::MAX,
        input,
        rows: &[],
        values,
    }
}

/// What `ran` made, and the seconds it took of the device: by the GPU's own
/// clock where the device has one ([`GpuClock`]), else by the body's own
/// ([`OwnClock`]) — [`runs`] has why. On the engine's thread, whose submits
/// are its own; `ran` waits for what it submits.
pub(crate) fn seconds_of<T>(engine: &Engine, ran: impl FnOnce() -> Option<T>) -> Option<(T, f64)> {
    let (gpu, own) = (GpuClock::start(engine), OwnClock::start());
    let made = ran()?;
    let took = match gpu {
        Some(gpu) => gpu.elapsed(engine)?,
        None => own.elapsed(),
    };
    Some((made, took.as_secs_f64()))
}

/// The seconds one turn takes, `quicker` the quicker of two runs given so
/// many turns: what the last growth of its turns, from `turns`, added,
/// once it adds [`STEP`] — a growth that added less is a run's own cost
/// jumping, or a device still waking (🔬a fresh engine's first runs on
/// the Surface took 4.3 ms, then 3.8 and 3.0 as their turns doubled,
/// 2026-11-11), and the turns grow past it. At `most` turns, the whole
/// run's time over its turns, which is more: a pace taken too slow only
/// makes chunks smaller.
///
/// ↩️The turns stopped growing once a RUN passed [`STEP`], and doubled
/// (11-11 – 11-18): the 512² probe's run costs 8–14 ms of its own (its
/// picture laid and read back, two waits) and jumps by a few ms, so the
/// first doubling ended the walk with next to no turns in it, and the
/// pace was that jump over the turns. 🔬Main PC, the measuring scene with
/// the fixture's invert on a row, three runs of the app: a pixel's charge
/// measured 0.055, 0.633 and 1.590 ps — chunks of the band's plug-in
/// renders 3, 24 and 96 a render (192 in another), a render 3.4 to 47 ms
/// on the engine's thread, the band's plug-in renders 0.8 to 8.6 s
/// (a-plugin-step-is-keyed-by-a-moment-it-may-not-read). Stopped by what
/// the growth adds: 0.053, 0.059 and 0.078 ps, 2–3 chunks.
pub(crate) fn turn_time_of(
    mut quicker: impl FnMut(u32) -> Option<f64>,
    mut turns: u32,
    most: u32,
) -> Option<f64> {
    quicker(turns)?;
    let mut before = quicker(turns)?;
    loop {
        let next = turns.saturating_mul(GROWTH);
        let took = quicker(next)?;
        let added = took - before;
        if added > STEP.as_secs_f64() {
            return Some(added / f64::from(next - turns));
        }
        if next >= most {
            return Some(took / f64::from(next));
        }
        (turns, before) = (next, took);
    }
}
