//! HOW LONG EACH PLACE OF THE ENGINE TOOK, WHILE IT IS TIMED (H66 · H67,
//! 2026-11-22): the bodies handed to the engine's thread, each by where it
//! was handed over, and the submits, each by where it was made — a
//! submit's by the GPU's own clock, stamped before its work and after it
//! ([`crate::clock`]), so what the GPU took of it is its own and no other's.
//!
//! 🗣️유저 2026-11-22, a Galaxy Tab out of reach, build 1098 (card
//! the-galaxy-tab-canvas-went-slow-on-build-1095): 「팬줌똑같이느리고 …
//! 스트로크 첫부분 항상멈칫하고 긋는도중에도 한번씩 멈춤해 … 근본적으로
//! 해결하고있는거맞아?」 — a frame's 28 ms there were read off a photograph
//! as one number, `finish`, which said nothing of whose they were: the
//! kernels', the copy onto the window's image, or the wait for that image.
//! What was mended before it was what the sources suggested, and whether it
//! was the large part was known a build later.
//!
//! 🚨TIMED, THE ENGINE IS THE ENGINE UNTIMED: nothing of it waits for the
//! GPU to be timed — a submit's stamps are read once the GPU has written
//! them, as the device is next polled. A device with no clock of its own
//! is told of no GPU time at all, and says so (`gpu_engine_clocked`).
//!
//! ↩️⛔Each submit was waited out on the engine's thread till 2026-11-23,
//! its GPU time what the wait took — and not the GPU's own clock: whether a
//! tablet's driver answers timestamp queries was not known before the build
//! was on it, and a build that read nothing there was a round lost (유저
//! away 11-21~30). Waited out, the engine was not the engine that is not:
//! build 1101's photographs of a stroke read a step at 1.4 times its cost.
//! 🗣️유저 11-23 (관제 23:24): 「모든가능성 철저하게 검사해서 디버그화면
//! 만들면되지」, and 관제 23:51 of a device with no clock: 「기다림이 걸음 줄 ·
//! 펜→화면 지연 · GPU 줄까지 같이 부풀린다 … 단계 GPU 시간 칸만 「이 기기는
//! 시각 쿼리 없음」으로 비우고, 나머지 숫자는 기다림 없이」.

use std::collections::BTreeMap;
use std::fmt::Write as _;
use std::panic::Location;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

/// Whose time a place's is.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) enum Whose {
    /// The engine's thread's, in a body: all of it.
    Cpu,
    /// A caller's, asking a call of the engine's thread and waiting for
    /// its answer: from handing it over to the answer, the call's turn
    /// behind the bodies before it and its body both
    /// (`EngineThread::run_lent`).
    ///
    /// 🗣️관제 2026-11-25 13:17 (card
    /// the-ui-isolate-still-waits-for-the-gpu-in-places-Q2): what a call
    /// waits for its answer, at the most, where it is asked — whether a
    /// limit on that wait would cut one that was to come, which is what
    /// each answer to Q2 costs.
    Ask,
    /// The GPU's, of one submit, by its own clock: from its first command
    /// to its last ([`crate::clock`]).
    Gpu,
    /// A piece of a body, done where it is told by: its time inside the
    /// body's own, told apart from it and summed with nothing
    /// ([`Took::part`]) — what a body did in part, which its place, where
    /// it was handed over, does not say.
    ///
    /// 🔬관제 2026-12-16 (card the-first-stroke-after-launch-holds-one-
    /// screen-61-ms-on-the-surface): whether the first pile of a stroke
    /// still wrote the brush's paper, placed ahead as the hand rested — the
    /// pile's place could not tell; and who made the page a first stroke
    /// takes a block of memory more for (`pool::page_made`).
    Part,
}

impl Whose {
    fn name(self) -> &'static str {
        match self {
            Self::Cpu => "cpu",
            Self::Ask => "ask",
            Self::Gpu => "gpu",
            Self::Part => "part",
        }
    }
}

/// What one place took since it was last told.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Sum {
    times: u64,
    micros: u64,
    /// The longest of its times.
    longest: u64,
    /// The workgroups of its submits in all — none, for a body.
    groups: u64,
}

/// What each place of one engine took ([`Whose`], its file, its line).
#[derive(Default)]
pub(crate) struct Took {
    timed: AtomicBool,
    places: Mutex<BTreeMap<(Whose, &'static str, u32), Sum>>,
}

fn micros(of: Duration) -> u64 {
    u64::try_from(of.as_micros()).unwrap_or(u64::MAX)
}

impl Took {
    fn places(&self) -> std::sync::MutexGuard<'_, BTreeMap<(Whose, &'static str, u32), Sum>> {
        self.places.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Whether the engine is timed.
    pub(crate) fn timed(&self) -> bool {
        self.timed.load(Ordering::Relaxed)
    }

    /// Times the engine from here on, or no longer. Thrown, the switch
    /// forgets what was taken before: the two are not one engine's
    /// numbers (the head of this file). Asked for what it is already, it
    /// keeps what it has — whoever asks at each frame takes nothing away.
    pub(crate) fn times(&self, timed: bool) {
        if self.timed.swap(timed, Ordering::Relaxed) != timed {
            self.places().clear();
        }
    }

    fn add(&self, whose: Whose, by: &'static Location<'static>, took: u64, groups: u64) {
        let mut places = self.places();
        let sum = places.entry((whose, by.file(), by.line())).or_default();
        sum.times += 1;
        sum.micros = sum.micros.saturating_add(took);
        sum.longest = sum.longest.max(took);
        sum.groups = sum.groups.saturating_add(groups);
    }

    /// A body begins on this thread: when — none while nothing is timed.
    pub(crate) fn begun(&self) -> Option<Instant> {
        self.timed().then(Instant::now)
    }

    /// The body [`Self::begun`] on this thread, handed over `by` there,
    /// ended: what it took is its own.
    pub(crate) fn ended(&self, begun: Option<Instant>, by: &'static Location<'static>) {
        if let Some(begun) = begun {
            self.add(Whose::Cpu, by, micros(begun.elapsed()), 0);
        }
    }

    /// The part of a body [`Self::begun`] on this thread, done `at` there,
    /// ended: told apart from the body's time, which holds it too
    /// ([`Whose::Part`]).
    pub(crate) fn part(&self, begun: Option<Instant>, at: &'static Location<'static>) {
        if let Some(begun) = begun {
            self.add(Whose::Part, at, micros(begun.elapsed()), 0);
        }
    }

    /// The call asked `by` there [`Self::begun`] its wait on this thread,
    /// answered: what its caller waited is its own ([`Whose::Ask`]).
    pub(crate) fn answered(&self, asked: Option<Instant>, by: &'static Location<'static>) {
        if let Some(asked) = asked {
            self.add(Whose::Ask, by, micros(asked.elapsed()), 0);
        }
    }

    /// The GPU's clock said it took `long` over the submit made `by` there,
    /// of `groups` workgroups in all ([`crate::clock`]) — read after it,
    /// and waited for by no thread. Told nothing while the engine is not
    /// timed: stamps of a submit made before the switch went off may be
    /// read after it.
    pub(crate) fn stamped(&self, by: &'static Location<'static>, long: Duration, groups: u64) {
        if self.timed() {
            self.add(Whose::Gpu, by, micros(long), groups);
        }
    }

    /// What each place took since this was last asked, a line each, the
    /// bodies' before the asks' and those before the submits', by file and
    /// line:
    /// `cpu|ask|gpu <file>:<line> times=<n> micros=<n> longest=<n> groups=<n>`
    /// — taken, so the next asked says what was taken after.
    pub(crate) fn told(&self) -> String {
        let places = std::mem::take(&mut *self.places());
        let mut told = String::new();
        for ((whose, file, line), Sum { times, micros, longest, groups }) in places {
            let _ = writeln!(
                told,
                "{} {file}:{line} times={times} micros={micros} longest={longest} groups={groups}",
                whose.name(),
            );
        }
        told
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn timed() -> Took {
        let took = Took::default();
        took.times(true);
        took
    }

    #[test]
    fn a_place_sums_its_times_and_keeps_its_longest() {
        let took = timed();
        let (here, line) = (Location::caller(), line!());
        took.stamped(here, Duration::from_micros(300), 4);
        took.stamped(here, Duration::from_micros(900), 6);
        took.stamped(here, Duration::from_micros(500), 0);
        let place = format!("{}:{line}", file!());
        assert_eq!(took.told(), format!("gpu {place} times=3 micros=1700 longest=900 groups=10\n"));
    }

    #[test]
    fn a_part_of_a_body_is_told_apart_after_the_submits() {
        let took = timed();
        let here = Location::caller();
        took.stamped(here, Duration::from_micros(1), 0);
        took.part(took.begun(), here);
        took.ended(took.begun(), here);
        let told = took.told();
        let kinds: Vec<_> = told.lines().map(|line| line.split(' ').next().unwrap_or_default()).collect();
        assert_eq!(kinds, ["cpu", "gpu", "part"], "{told}");
        let untimed = Took::default();
        untimed.part(untimed.begun(), here);
        assert_eq!(untimed.told(), "", "untimed, no part is told");
    }

    #[test]
    fn told_takes_what_it_tells() {
        let took = timed();
        took.stamped(Location::caller(), Duration::from_micros(1), 1);
        assert_ne!(took.told(), "");
        assert_eq!(took.told(), "", "told once, it is not told again");
    }

    #[test]
    fn nothing_is_kept_while_nothing_is_timed() {
        let took = Took::default();
        let here = Location::caller();
        let begun = took.begun();
        assert_eq!(begun, None);
        took.ended(begun, here);
        assert_eq!(took.told(), "");
    }

    #[test]
    fn a_switch_thrown_forgets_what_was_taken_and_one_asked_as_it_is_keeps_it() {
        let took = timed();
        took.stamped(Location::caller(), Duration::from_micros(1), 1);
        took.times(true);
        assert_ne!(took.told(), "", "timed and asked to be: nothing is taken away");
        took.stamped(Location::caller(), Duration::from_micros(1), 1);
        took.times(false);
        took.times(true);
        assert_eq!(took.told(), "", "what it took before the switch went is forgotten");
    }

    #[test]
    fn a_calls_wait_is_told_as_an_ask_between_the_bodies_and_the_submits() {
        let took = timed();
        let here = Location::caller();
        took.stamped(here, Duration::from_micros(1), 0);
        took.answered(took.begun(), here);
        took.ended(took.begun(), here);
        let told = took.told();
        let kinds: Vec<_> = told.lines().map(|line| &line[..3]).collect();
        assert_eq!(kinds, ["cpu", "ask", "gpu"], "{told}");
        assert_eq!(Took::default().begun(), None, "untimed, no ask is begun");
    }

    #[test]
    fn bodies_are_told_before_submits_each_by_file_and_line() {
        let took = timed();
        let first = Location::caller();
        let second = Location::caller();
        took.stamped(second, Duration::from_micros(2), 0);
        took.stamped(first, Duration::from_micros(1), 0);
        took.ended(took.begun(), second);
        let told = took.told();
        let kinds: Vec<_> = told.lines().map(|line| &line[..3]).collect();
        assert_eq!(kinds, ["cpu", "gpu", "gpu"], "{told}");
        let lines: Vec<u32> = told
            .lines()
            .skip(1)
            .map(|line| line.split(' ').nth(1).and_then(|place| place.rsplit(':').next()).unwrap())
            .map(|line| line.parse().unwrap())
            .collect();
        assert_eq!(lines, [first.line(), second.line()]);
    }

    /// What `engine` says its places took since last asked, across the
    /// boundary as the app reads it.
    fn told_by(engine: &crate::device::Engine) -> String {
        let mut buffer = [0u8; 4096];
        // SAFETY: a live engine, and the buffer's room.
        let length = unsafe {
            crate::device::gpu_engine_took(std::ptr::from_ref(engine), buffer.as_mut_ptr(), buffer.len())
        };
        std::str::from_utf8(&buffer[..length]).expect("UTF-8").to_owned()
    }

    fn timed_engine(turn: &crate::testing::DeviceTurn) -> crate::device::Engine {
        let engine = turn.engine();
        // SAFETY: a live engine.
        unsafe { crate::device::gpu_engine_timed(&raw const engine, true) };
        engine
    }

    /// The figure `name` of the line of `told` that begins `place`.
    fn figure(told: &str, place: &str, name: &str) -> u64 {
        let line = told.lines().find(|line| line.starts_with(place));
        line.and_then(|line| line.split(&format!(" {name}=")).nth(1))
            .and_then(|rest| rest.split(' ').next())
            .and_then(|figure| figure.parse().ok())
            .unwrap_or_else(|| panic!("no {name} at {place}: {told}"))
    }

    /// Whether the GPU has said it finished the engine's newest submit.
    fn newest_done(engine: &crate::device::Engine) -> Option<bool> {
        engine.queue.submits.kept_now().last().map(|last| last.done)
    }

    #[test]
    fn a_timed_submit_is_waited_for_by_no_one_and_its_stamps_are_read_at_the_next_poll() {
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let line = line!() + 1;
        engine.queue.submit([]);
        assert_eq!(newest_done(&engine), Some(false), "back from a timed submit, no one has polled the GPU");
        assert_eq!(told_by(&engine), "", "nothing told before the GPU wrote it");
        crate::testing::done_here(&engine).expect("the GPU done");
        let told = told_by(&engine);
        let place = format!("gpu {}:{line} ", file!());
        let said = by_the_clock(&engine, &told, &place, "times");
        assert!(matches!(said, Some(1) | None), "{said:?}: {told}");
        // SAFETY: a live engine.
        unsafe { crate::device::gpu_engine_timed(&raw const engine, false) };
        // The timed done's body says what it took as it ends, after it told
        // its waiter: a call lent behind it waits that out, and what it said
        // is read away before the untimed submit. ↩️Read with no wait till
        // 2026-12-03, it came late on a busy machine and was taken for the
        // untimed one's (lane page-apart-vulkan's land gate, release).
        engine.on_thread(|| ());
        let _ = told_by(&engine);
        engine.queue.submit([]);
        crate::testing::done_here(&engine).expect("the GPU done");
        assert_eq!(told_by(&engine), "", "an untimed submit is told of no one");
    }

    #[test]
    fn a_call_lent_to_a_timed_engines_thread_is_told_as_an_ask_where_it_was_called() {
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let waits = std::time::Duration::from_millis(20);
        let line = line!() + 1;
        engine.on_thread(|| std::thread::sleep(waits));
        let told = told_by(&engine);
        let place = format!("ask {}:{line} ", file!());
        assert_eq!(figure(&told, &place, "times"), 1, "{told}");
        assert!(figure(&told, &place, "longest") >= 20_000, "it waited its body out: {told}");
        // SAFETY: a live engine.
        unsafe { crate::device::gpu_engine_timed(&raw const engine, false) };
        engine.on_thread(|| ());
        assert!(!told_by(&engine).contains("ask "), "an untimed call is told of no one");
    }

    /// What `told` says the GPU took at `place`, by `name` — and where the
    /// device has no clock, that it says nothing of the GPU's at all, and
    /// none.
    fn by_the_clock(engine: &crate::device::Engine, told: &str, place: &str, name: &str) -> Option<u64> {
        if engine.queue.clock.is_none() {
            assert!(!told.contains("gpu "), "a device with no clock tells no GPU time: {told}");
            return None;
        }
        Some(figure(told, place, name))
    }

    #[test]
    fn a_timed_submit_says_the_workgroups_it_dispatched() {
        use crate::kernels::shared::{Encoded, encode, pipeline, whole};
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let put = pipeline(
            &engine,
            &[
                "@group(0) @binding(0) var<storage, read_write> out: array<u32>;",
                "@compute @workgroup_size(1)",
                "fn put(@builtin(global_invocation_id) at: vec3<u32>) { out[0] = at.x; }",
            ],
            "put",
        );
        let out = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("took's dispatches"),
            size: 4,
            usage: wgpu::BufferUsages::STORAGE,
            mapped_at_creation: false,
        });
        let dispatch = |groups| Encoded { pipeline: &put, bound: whole(&[(0, &out)]), groups };
        crate::testing::done_here(&engine).expect("the GPU done");
        let _ = told_by(&engine);
        let line = line!() + 1;
        encode(&engine, &[dispatch((2, 3, 1)), dispatch((4, 1, 1))]);
        crate::testing::done_here(&engine).expect("the GPU done");
        let told = told_by(&engine);
        let place = format!("gpu {}:{line} ", file!());
        let said = (by_the_clock(&engine, &told, &place, "times"), by_the_clock(&engine, &told, &place, "groups"));
        assert!(matches!(said, (Some(1), Some(10)) | (None, None)), "{said:?}: {told}");
    }

    #[test]
    fn submits_out_at_once_are_each_told() {
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let line = line!() + 3;
        engine.on_thread(|| {
            for _ in 0..64 {
                engine.queue.submit([]);
            }
        });
        crate::testing::done_here(&engine).expect("the GPU done");
        let told = told_by(&engine);
        let place = format!("gpu {}:{line} ", file!());
        if by_the_clock(&engine, &told, &place, "times").is_some_and(|times| times != 64) {
            panic!("sixty-four submits, each told: {told}");
        }
    }

    // Stamps read are taken again: more submits than their room, each read
    // before the next goes, are each told (clock.rs).
    #[test]
    fn stamps_read_are_taken_again_past_their_room() {
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let line = line!() + 3;
        let submits = crate::clock::ROOM + 8;
        for _ in 0..submits {
            engine.queue.submit([]);
            crate::testing::done_here(&engine).expect("the GPU done");
        }
        let told = told_by(&engine);
        let place = format!("gpu {}:{line} ", file!());
        let times = by_the_clock(&engine, &told, &place, "times");
        assert!(times.is_none_or(|times| times == submits as u64), "{submits} submits, each told: {told}");
    }

    #[test]
    fn a_body_is_timed_by_where_it_was_handed_over_waited_for_or_not() {
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let nap = Duration::from_millis(8);
        let lent = line!() + 1;
        engine.on_thread(|| std::thread::sleep(nap));
        let posted = line!() + 1;
        engine.posted(move || {
            std::thread::sleep(nap);
            Some(())
        });
        crate::testing::done_here(&engine).expect("the GPU done");
        let told = told_by(&engine);
        for line in [lent, posted] {
            let place = format!("cpu {}:{line} ", file!());
            assert_eq!(figure(&told, &place, "times"), 1, "{told}");
            assert!(figure(&told, &place, "micros") >= 8_000, "{told}");
        }
    }

    #[test]
    fn a_body_handed_over_by_a_thing_is_timed_by_where_too() {
        use crate::device::{let_go, on_thread_of, posted_of};
        let turn = crate::testing::a_device_of_its_own();
        let engine = timed_engine(&turn);
        let thing = engine.hands(0u8);
        let nap = || std::thread::sleep(Duration::from_millis(2));
        let (lent, posted, let_go_of) = (line!() + 2, line!() + 4, line!() + 7);
        // SAFETY: a thing the engine handed out, and live.
        unsafe { on_thread_of(thing, nap) };
        // SAFETY: as above.
        unsafe { posted_of(thing, nap) };
        crate::testing::done_here(&engine).expect("the GPU done");
        // SAFETY: handed out by the engine, and let go of this once.
        unsafe { let_go(thing) };
        let told = told_by(&engine);
        for line in [lent, posted, let_go_of] {
            assert_eq!(figure(&told, &format!("cpu {}:{line} ", file!()), "times"), 1, "{told}");
        }
    }
}
