//! WHAT IS MADE AHEAD GOES TO THE GPU IN PIECES, AND WHAT A HAND ASKS FOR
//! GOES BETWEEN THEM ([`Engine::posted_behind`]).
//!
//! 🚨WHY (card on-the-tablet-a-stroke-soon-after-another-waits-behind-a-
//! blurred-cuts-frames, 브러시/렌더링 2026-12-29): the GPU runs what it was
//! handed to its end, whoever comes. A stroke begun under a cut with a
//! blurred row waited out the blur of a frame no one looked at yet — 179 ms
//! of the Galaxy Tab's GPU in one submit (검증/메인PC) —, and its body on
//! the engine's thread the whole chain's encoding before that.
//!
//! 🔬A HIGHER QUEUE DOES NOT PASS IT (the Galaxy Tab, 2026-12-29, a
//! computation of 490 and of 980 ms and a short one handed 30 ms after): on
//! one queue, on two, on two of priorities 0 and 1, on two devices of low and
//! medium and of medium and high, the short one came with the long one's end,
//! each time. So the long one is cut.
//!
//! 🔬AND ONE PIECE IS ALWAYS HANDED AHEAD (the same day): forty pieces of
//! 10 ms took 743–867 ms, each waited for before the next was handed — the
//! GPU stands still between them, and that device leaves its clock at 220–475
//! MHz for work that comes so — and 413 with one more handed than it is
//! through with, as all at once took. A blur in pieces of [`PIECE`] so:
//! 36–145 ms a frame where whole it took 39–139.

use std::cell::RefCell;
use std::collections::VecDeque;

use super::*;

/// The longest a piece of what goes behind keeps the device
/// (`kernels::effects::blur`'s submits): what a hand waits for is the piece
/// under way and the one behind it.
///
/// 🔢브러시/렌더링's to pick (no rule of the user's): the shortest that cost
/// the Galaxy Tab next to nothing. 🔬Two blurred rows a frame, 2026-12-29,
/// the middle frame of forty in ms, twice each:
///
/// | tiles, reach | 40 | 28 | 20 | 16 |
/// |---|---|---|---|---|
/// | 15×9, 30 | 36 | 36 | 51–68 | 50 |
/// | 15×9, 500 | 80 | 84 | 100–109 | 93–99 |
/// | 19×13, 30 | 66 | 67–70 | 68 | 72 |
/// | 19×13, 500 | 142–145 | 144 | 148 | 151–158 |
///
/// ↩️40: a stroke begun after a rest waited 54–71 ms for its first step's end
/// where an unrested one waits 14 (검증/메인PC, the same tablet and day).
pub(crate) const PIECE: Duration = Duration::from_millis(28);

/// How much of a [`PIECE`] is one: what is less is handed with what comes
/// after it.
const A_PIECE: f64 = 0.5;

type Work = Box<dyn FnOnce() + Send>;

#[cfg(test)]
#[path = "behind_tests.rs"]
mod tests;

/// The bodies that go behind on one thread, one at a time in the order they
/// were handed ([`Engine::posted_behind`]) — and what is let go of meanwhile.
#[derive(Default)]
pub(super) struct Behind(Mutex<Line>);

#[derive(Default)]
struct Line {
    waiting: VecDeque<Work>,
    under_way: bool,
    /// How many were handed, and how many are through.
    handed: u64,
    through: u64,
    /// What was let go of while a body handed before was not through, and
    /// how many had been handed by then ([`EngineThread::drops`]).
    let_go: VecDeque<(u64, Work)>,
}

impl Behind {
    fn line(&self) -> std::sync::MutexGuard<'_, Line> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// `work`, where it may begin now — else it waits in the line.
    fn next(&self, work: Work) -> Option<Work> {
        let mut line = self.line();
        line.handed += 1;
        if line.under_way {
            line.waiting.push_back(work);
            return None;
        }
        line.under_way = true;
        Some(work)
    }

    /// One is through: the one behind it, and what no body reads any more.
    fn ended(&self) -> (Option<Work>, Vec<Work>) {
        let mut line = self.line();
        line.through += 1;
        let next = line.waiting.pop_front();
        line.under_way = next.is_some();
        let through = line.through;
        let gone = line.let_go.iter().take_while(|(handed, _)| *handed <= through).count();
        (next, line.let_go.drain(..gone).map(|(_, work)| work).collect())
    }

    /// `drops`, kept till the bodies handed before it are through — handed
    /// back where they are.
    fn keeps(&self, drops: Work) -> Option<Work> {
        let mut line = self.line();
        if line.handed == line.through {
            return Some(drops);
        }
        let handed = line.handed;
        line.let_go.push_back((handed, drops));
        None
    }
}

thread_local! {
    /// The pieces of the body under way on this thread, where it goes behind.
    static PIECES: RefCell<Option<Pieces>> = const { RefCell::new(None) };
}

#[derive(Default)]
struct Pieces {
    /// How much of a piece was handed since the last.
    share: f64,
    /// The last piece handed.
    last: Option<Submission>,
}

/// Whether the body on this thread goes behind ([`Engine::posted_behind`]).
pub(crate) fn goes_behind() -> bool {
    PIECES.with_borrow(Option::is_some)
}

impl Engine {
    /// `body`, run on the engine's thread, its caller waiting for none of it:
    /// what no hand waits for. Its work goes to the GPU a [`PIECE`] at a time,
    /// one more than the GPU is through with ([`Self::piece_went`]) — and
    /// while the GPU is at it, the turn is left to the bodies behind it, as
    /// where a lent body waits ([`EngineThread::stands_aside`]). `then` is
    /// told once the GPU is through with all of it, or why it failed.
    ///
    /// ⚠️THE BODIES HANDED AFTER IT RUN BEFORE IT ENDS — unlike a
    /// [`Self::posted`] body's: a done asked after it says nothing of it
    /// (`then` does), and what it reads is written by none till it is told.
    /// What is let go of meanwhile is kept till it is through
    /// ([`EngineThread::drops`]), and so is the engine. One such body at a
    /// time: another waits for its end.
    #[track_caller]
    pub(crate) fn posted_behind(
        &self,
        body: impl FnOnce(&Engine) -> Option<()> + Send + 'static,
        then: impl FnOnce(Result<Waited, String>) + Send + 'static,
    ) {
        let engine = Sent(self.clone());
        let work = move || {
            let engine = engine.taken();
            PIECES.set(Some(Pieces::default()));
            let worked = catch_unwind(AssertUnwindSafe(|| body(&engine)));
            PIECES.set(None);
            let failed = match &worked {
                Ok(Some(())) => None,
                Ok(None) => Some(take_last_error()),
                Err(_) => Some("it panicked".to_owned()),
            };
            if let Some(why) = failed {
                engine.posted_refused.note(std::thread::current().id(), why);
            }
            engine.done_waited(engine.gpu_limit, then);
            if let Err(panic) = worked {
                resume_unwind(panic);
            }
        };
        self.thread.hands_behind(Location::caller(), Box::new(work));
    }

    /// `share` of a [`PIECE`] was just submitted by the body on this thread:
    /// where it goes behind and that makes one, it waits till the GPU is
    /// through with the one before, its turn left meanwhile.
    pub(crate) fn piece_went(&self, share: f64) {
        let before = PIECES.with_borrow_mut(|pieces| {
            let pieces = pieces.as_mut()?;
            pieces.share += share;
            if pieces.share < A_PIECE {
                return None;
            }
            pieces.share = 0.0;
            std::mem::replace(&mut pieces.last, self.queue.submitted_last())
        });
        if let Some(before) = before {
            // How it went is its done's to tell ([`Self::posted_behind`]).
            let _ = self.thread.stands_aside(|| {
                Poll::asked_till(&self.polls, &self.device, Some(before)).within(self.gpu_limit, &self.refusals)
            });
        }
    }
}

impl EngineThread {
    fn hands_behind(&self, by: &'static Location<'static>, work: Work) {
        if let Some(work) = self.behind.next(work) {
            self.begins_behind(by, work);
        }
    }

    fn begins_behind(&self, by: &'static Location<'static>, work: Work) {
        let thread = self.clone();
        let job = move || {
            let runs = |work: Work| {
                if catch_unwind(AssertUnwindSafe(work)).is_err() {
                    thread.ended.store(true, Ordering::Release);
                }
            };
            let begun = thread.took.begun();
            runs(work);
            thread.took.ended(begun, by);
            let (next, gone) = thread.behind.ended();
            gone.into_iter().for_each(runs);
            if let Some(next) = next {
                thread.begins_behind(by, next);
            }
        };
        self.hands(by, Box::new(job));
    }

    /// Drops `kept` here, on this thread — once the bodies that go behind and
    /// were handed before are through: they read what their caller let go of
    /// after it handed them over, as a body in turn does.
    pub(super) fn drops<T: 'static>(&self, kept: T) {
        let kept = Sent(kept);
        if let Some(drops) = self.behind.keeps(Box::new(move || drop(kept))) {
            drops();
        }
    }
}
