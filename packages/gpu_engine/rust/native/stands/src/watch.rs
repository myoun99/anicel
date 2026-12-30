//! The threads watched, and what their stands told ([the crate](crate)).

use crate::windows;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::{LazyLock, Mutex, PoisonError};
use std::time::{Duration, Instant};

/// How long without a turn is a stand: past any frame's work, and short of
/// what a hand takes for a halt.
pub(crate) const LONG: Duration = Duration::from_millis(200);

/// How long into a stand the threads are looked at: as it is one, and again
/// — a stand that waits for one thing says the same each time, and one that
/// does many says them.
pub(crate) const LOOKS: [Duration; 4] =
    [LONG, Duration::from_millis(700), Duration::from_millis(1500), Duration::from_millis(3000)];

/// How long without a turn the thread itself is seen, and nothing told yet:
/// a stand is looked at at [`LONG`], when a frame's build of 0.16–0.2 s is
/// over by then, and what is seen there is what came after it. Seen here
/// already, and told with the first look where it comes to be a stand.
///
/// 🔬Card a-frames-build-takes-a-fifth-of-a-second-under-the-hand: of the 23
/// builds that stood the user's app one evening (2026-12-26), three were
/// seen while they went on.
///
/// What it costs (main PC 2026-12-27, release): 3 ns a thread each [`EVERY`],
/// and a turn past this stops its thread once, for 0.06 ms (the middle of
/// 2000; one in a hundred 0.2, the longest 1.5).
const EARLY: Duration = Duration::from_millis(100);

/// How often the threads are asked about.
const EVERY: Duration = Duration::from_millis(20);

/// Room for what is told and not taken yet, in bytes: past it the rest is
/// let go.
pub(crate) const ROOM: usize = 64 * 1024;

/// What of [`ROOM`] no look takes: how long the stands were is said last, and
/// of the user's 60 one evening (2026-12-26) three had no room left for it.
const FOR_HOW_LONG: usize = 256;

/// One thread watched: since when it has had no turn, in microseconds of
/// [`now`] — 0 where none is due — and how long its last stand was.
pub(crate) struct Post {
    who: &'static str,
    thread: AtomicU32,
    pub(crate) since: AtomicU64,
    stood: AtomicU64,
}

impl Post {
    const fn new(who: &'static str) -> Self {
        Self { who, thread: AtomicU32::new(0), since: AtomicU64::new(0), stood: AtomicU64::new(0) }
    }

    /// The thread has a turn; from now on it is waited for, or — `due`
    /// false — not.
    fn turn(&self, due: bool) {
        let now = now();
        self.thread.store(windows::this_thread(), Ordering::Relaxed);
        let since = self.since.load(Ordering::Relaxed);
        if since != 0 && now - since >= LONG.as_micros() as u64 {
            self.stood.store(now - since, Ordering::Relaxed);
        }
        self.since.store(if due { now } else { 0 }, Ordering::Release);
    }
}

/// The app's thread, then the engine's: how many of those are in a job at
/// once — one that waits beside its turn and those that took it.
pub(crate) static POSTS: [Post; 5] = [
    Post::new("app"),
    Post::new("engine"),
    Post::new("engine"),
    Post::new("engine"),
    Post::new("engine"),
];

/// Whether a hand is on the app: what stands meanwhile is what it feels.
static HAND: AtomicBool = AtomicBool::new(false);

/// What the stands so far told and the app has not taken, and whether the
/// last of them is over.
static TOLD: Mutex<(String, bool)> = Mutex::new((String::new(), false));

/// What else a look says of the process ([`also`]).
type Says = Box<dyn Fn() -> Option<String> + Send>;
static ALSO: Mutex<Vec<Says>> = Mutex::new(Vec::new());

/// From here on each look says what `says` answers of the moment, a few
/// words on one line — till it answers none, its own things gone.
pub fn also(says: impl Fn() -> Option<String> + Send + 'static) {
    ALSO.lock().unwrap_or_else(PoisonError::into_inner).push(Box::new(says));
}

/// Nothing else is said from here on.
#[cfg(test)]
pub(crate) fn forget_what_else() {
    ALSO.lock().unwrap_or_else(PoisonError::into_inner).clear();
}

/// What a look says first, on one line: what the process and the machine
/// hold in memory, and what else there is to say ([`also`]).
pub fn holds() -> String {
    let mut line = windows::memory();
    ALSO.lock().unwrap_or_else(PoisonError::into_inner).retain(|says| {
        let Some(more) = says() else { return false };
        line.push(' ');
        line.push_str(&more);
        true
    });
    line.push('\n');
    line
}

fn now() -> u64 {
    static FROM: LazyLock<Instant> = LazyLock::new(Instant::now);
    // Never 0, which says none is due.
    FROM.elapsed().as_micros() as u64 + 1
}

/// The app's thread has a turn. `more`: a hand is on the app and another
/// beat follows within a few tens of milliseconds, so one that does not is a
/// stand; else none is due, and nothing is watched. Answers what the stands
/// over by now told, once.
pub fn beat(more: bool) -> Option<String> {
    POSTS[0].turn(more);
    HAND.store(more, Ordering::Relaxed);
    if more {
        static WATCHES: std::sync::Once = std::sync::Once::new();
        WATCHES.call_once(|| {
            let _ = std::thread::Builder::new().name("stands".to_owned()).spawn(watch);
        });
    }
    let mut told = TOLD.lock().unwrap_or_else(PoisonError::into_inner);
    std::mem::take(&mut told.1).then(|| std::mem::take(&mut told.0))
}

/// The calling thread's job, from [`job`] till it goes.
pub struct Job(pub(crate) Option<&'static Post>);

/// The calling thread takes a job. One past the [`POSTS`] there are goes
/// unwatched.
pub fn job() -> Job {
    let free = |post: &&Post| {
        post.since.compare_exchange(0, now(), Ordering::AcqRel, Ordering::Relaxed).is_ok()
    };
    let post = POSTS[1..].iter().find(free);
    if let Some(post) = post {
        post.thread.store(windows::this_thread(), Ordering::Relaxed);
    }
    Job(post)
}

impl Drop for Job {
    fn drop(&mut self) {
        if let Some(post) = self.0 {
            post.turn(false);
        }
    }
}

/// How many times the watcher has asked about every thread: what a test
/// waits for, where the machine decides when the watcher has its turn.
#[cfg(test)]
pub(crate) static ROUNDS: AtomicU64 = AtomicU64::new(0);

/// Asks about each thread, on one of its own, for as long as the app runs.
fn watch() {
    windows::comes_first();
    let mut stands = POSTS.each_ref().map(|_| (Stand::default(), windows::Seen::default()));
    loop {
        std::thread::sleep(EVERY);
        for (post, (stand, seen)) in POSTS.iter().zip(&mut stands) {
            // ⚠️The moment first. The watcher may lose its own turn between
            // the two, and a moment taken after `since` makes a stand of a
            // thread that had turns meanwhile.
            let asked = now();
            let since = post.since.load(Ordering::Acquire);
            if stand.is_over(since) {
                let stood = post.stood.load(Ordering::Relaxed) / 1000;
                tell(&format!("{} stood {stood} ms\n", post.who), true);
            }
            let behind = asked.saturating_sub(since);
            if since == 0 || !HAND.load(Ordering::Relaxed) {
                continue;
            }
            if stand.is_early(behind) {
                seen.see(post.thread.load(Ordering::Relaxed), behind / 1000);
            }
            if !stand.is_due(behind) {
                continue;
            }
            // Of this stand alone: its first look takes it.
            if let Some(early) = stand.takes_early().then(|| seen.told()).flatten() {
                tell(&format!("{} {early}", post.who), false);
            }
            tell(&format!("{} at {} ms\n", post.who, behind / 1000), false);
            tell(&holds(), false);
            // A line at a time, the thread that stands first: a stand that
            // ends under a look is told with what had been seen of it.
            windows::look(post.thread.load(Ordering::Relaxed), &mut |line| tell(line, false));
        }
        #[cfg(test)]
        ROUNDS.fetch_add(1, Ordering::Release);
    }
}

/// Keeps `line` for the app to take, now that the stand it is of is `over`.
pub(crate) fn tell(line: &str, over: bool) {
    let mut told = TOLD.lock().unwrap_or_else(PoisonError::into_inner);
    let room = if over { ROOM } else { ROOM - FOR_HOW_LONG };
    if told.0.len() + line.len() <= room {
        told.0.push_str(line);
    }
    told.1 |= over;
}

/// One thread's time without a turn, as it was last asked about: since when,
/// whether it was seen early ([`EARLY`]) and not told of yet, and how many of
/// [`LOOKS`] it has had.
#[derive(Default)]
pub(crate) struct Stand {
    since: u64,
    early: bool,
    looked: usize,
}

impl Stand {
    /// Whether what it was is over — it had a turn since, and is waited for
    /// `since` another moment now — and had been looked at.
    pub(crate) fn is_over(&mut self, since: u64) -> bool {
        if self.since == since {
            return false;
        }
        std::mem::replace(self, Self { since, ..Self::default() }).looked > 0
    }

    /// Whether the thread is to be seen early, `behind` microseconds in —
    /// once, and not where a look is due already.
    pub(crate) fn is_early(&mut self, behind: u64) -> bool {
        let is = !self.early
            && self.looked == 0
            && (EARLY.as_micros() as u64..LONG.as_micros() as u64).contains(&behind);
        self.early |= is;
        is
    }

    /// Whether this stand was seen early and that is not told yet — once.
    pub(crate) fn takes_early(&mut self) -> bool {
        std::mem::take(&mut self.early)
    }

    /// Whether a look is due, `behind` microseconds in — once for each of
    /// [`LOOKS`].
    pub(crate) fn is_due(&mut self, behind: u64) -> bool {
        let passed = LOOKS.iter().take_while(|look| behind >= look.as_micros() as u64).count();
        let due = self.looked < passed;
        self.looked = self.looked.max(passed);
        due
    }
}
