//! A movie writer that waits for its encoder inside its calls — Media
//! Foundation's — on a thread of its own, so none of its callers waits.
//!
//! 🔬Why (Surface Pro 11, 2026-12-29, other work on the machine; card
//! a-movie-is-written-on-the-screens-thread): called from the thread that
//! draws, one frame of a film held it for 0.2–0.35 s at 1920×1080 and
//! 2340×1654, for 7 s once at 3840×2160, and the end for 0.1–0.5 s; on the
//! machine at rest, 43 ms at the end. The writers that take a step at a
//! time never did (`Step`), and the caller already asked for one.
//!
//! No OS in it: what it hands over is the writer's to say, and its tests run
//! on every host.

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::{self, Sender};
use std::thread::{Builder, JoinHandle};

use super::Step;

/// What the thread writes with: each thing handed, in order, and the end.
/// One that answers false has said why (`set_error`), and is let go of
/// there and then with whatever still waits for it.
pub trait Sink<T>: Send + 'static {
    fn take(&mut self, handed: T) -> bool;
    fn end(self) -> bool;
}

/// How many things may wait for the thread before a caller is told to wait
/// ([`Aside::takes`]): two pictures and their sound, so the next frame is
/// drawn while the one before it is written, and a film's frames do not pile
/// up behind an encoder slower than the drawing.
const AHEAD: usize = 4;

#[derive(Default)]
struct Told {
    waiting: AtomicUsize,
    let_go: AtomicBool,
}

/// A [`Sink`] on its thread, as its callers see it. No call but
/// [`Aside::let_go`] waits for it.
pub struct Aside<T> {
    /// None once the end is asked for: the thread has all it is to write.
    handed: Option<Sender<T>>,
    told: Arc<Told>,
    /// None once it is over and has answered.
    thread: Option<JoinHandle<bool>>,
}

impl<T: Send + 'static> Aside<T> {
    /// `sink` on a thread of its own; none where the OS gives no thread.
    pub fn new(mut sink: impl Sink<T>) -> Option<Self> {
        let (handed, taken) = mpsc::channel();
        let told = Arc::new(Told::default());
        let tells = Arc::clone(&told);
        let thread = Builder::new()
            .name("movie-writer".into())
            .spawn(move || {
                for one in taken {
                    if tells.let_go.load(Ordering::Acquire) || !sink.take(one) {
                        return false;
                    }
                    tells.waiting.fetch_sub(1, Ordering::Release);
                }
                !tells.let_go.load(Ordering::Acquire) && sink.end()
            })
            .ok()?;
        Some(Self { handed: Some(handed), told, thread: Some(thread) })
    }

    /// `one`, to be written after all that was handed before it. False once
    /// something before it was refused, or the end was asked for.
    pub fn hand(&self, one: T) -> bool {
        let Some(handed) = &self.handed else {
            return false;
        };
        self.told.waiting.fetch_add(1, Ordering::Release);
        handed.send(one).is_ok()
    }

    /// Whether the next thing is welcome.
    pub fn takes(&self) -> Step {
        if self.is_over() {
            // Asked before the end: it went on something it was handed.
            Step::Refused
        } else if self.told.waiting.load(Ordering::Acquire) > AHEAD {
            // ⛔Never `Still`, which a caller gives up on after a while of:
            // what an encoder does inside a write is not told, and one that
            // took 7 s over a frame wrote the film.
            Step::Moving
        } else {
            Step::Done
        }
    }

    /// Ends it, all that was handed written first: asked till it is over.
    pub fn end(&mut self) -> Step {
        self.handed = None;
        if !self.is_over() {
            return Step::Moving;
        }
        Step::over(self.thread.take().is_some_and(|thread| thread.join().unwrap_or(false)))
    }

    /// Lets go of what still waits, and answers once the sink is gone — its
    /// file closed, for whoever deletes it next. What it waits for is the
    /// one thing being written.
    pub fn let_go(mut self) {
        self.told.let_go.store(true, Ordering::Release);
        self.handed = None;
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }

    fn is_over(&self) -> bool {
        self.thread.as_ref().is_none_or(JoinHandle::is_finished)
    }
}

#[cfg(test)]
mod tests {
    use std::sync::mpsc::{Receiver, Sender, channel};
    use std::sync::{Arc, Mutex};
    use std::time::{Duration, Instant};

    use super::{AHEAD, Aside, Sink, Step};

    /// A sink that writes one thing each time the test lets it, refusing the
    /// one named, and says when it is at one and when it is gone.
    struct Held {
        turns: Receiver<()>,
        at: Sender<usize>,
        written: Arc<Mutex<Vec<usize>>>,
        refuses: Option<usize>,
        gone: Sender<()>,
    }

    impl Held {
        fn turn(&self) {
            let _ = self.turns.recv();
        }
    }

    impl Sink<usize> for Held {
        fn take(&mut self, handed: usize) -> bool {
            let _ = self.at.send(handed);
            self.turn();
            if self.refuses == Some(handed) {
                return false;
            }
            self.written.lock().unwrap().push(handed);
            true
        }

        fn end(self) -> bool {
            self.turn();
            self.written.lock().unwrap().push(usize::MAX);
            true
        }
    }

    impl Drop for Held {
        fn drop(&mut self) {
            let _ = self.gone.send(());
        }
    }

    struct Test {
        aside: Aside<usize>,
        turns: Sender<()>,
        at: Receiver<usize>,
        written: Arc<Mutex<Vec<usize>>>,
        gone: Receiver<()>,
    }

    fn held(refuses: Option<usize>) -> Test {
        let (turns, taken) = channel();
        let (at, reached) = channel();
        let (gone, went) = channel();
        let written = Arc::default();
        let sink = Held { turns: taken, at, written: Arc::clone(&written), refuses, gone };
        Test { aside: Aside::new(sink).expect("a thread"), turns, at: reached, written, gone: went }
    }

    /// `ask` asked till it answers `step`; panics after ten seconds.
    fn till(step: Step, mut ask: impl FnMut() -> Step) {
        let asked = Instant::now();
        while ask() != step {
            assert!(asked.elapsed() < Duration::from_secs(10), "never {step:?}");
            std::thread::yield_now();
        }
    }

    #[test]
    fn no_caller_waits_for_a_sink_at_its_work_and_all_of_it_is_written_in_order() {
        let mut test = held(None);
        for one in 0..AHEAD {
            assert!(test.aside.hand(one));
            assert_eq!(test.aside.takes(), Step::Done, "{one} waits, and the next is welcome");
        }
        assert!(test.aside.hand(AHEAD));
        assert_eq!(test.aside.takes(), Step::Moving, "one more than may wait");
        assert!(test.written.lock().unwrap().is_empty(), "LIVENESS: none was written yet");

        test.turns.send(()).unwrap();
        till(Step::Done, || test.aside.takes());
        assert_eq!(test.aside.end(), Step::Moving, "the end is not waited for either");
        assert!(!test.aside.hand(99), "nothing goes in after it");
        for _ in 0..=AHEAD {
            test.turns.send(()).unwrap();
        }
        till(Step::Done, || test.aside.end());

        let all: Vec<_> = (0..=AHEAD).chain([usize::MAX]).collect();
        assert_eq!(*test.written.lock().unwrap(), all);
    }

    #[test]
    fn one_refused_is_the_last_and_the_end_is_refused_with_it() {
        let mut test = held(Some(1));
        for one in 0..3 {
            assert!(test.aside.hand(one));
            test.turns.send(()).unwrap();
        }
        till(Step::Refused, || test.aside.takes());

        assert!(!test.aside.hand(3));
        assert_eq!(test.aside.end(), Step::Refused);
        assert_eq!(*test.written.lock().unwrap(), [0], "nothing after it, and no end");
    }

    #[test]
    fn let_go_of_it_writes_nothing_more_and_is_gone_when_it_answers() {
        let test = held(None);
        for one in 0..3 {
            assert!(test.aside.hand(one));
        }
        assert_eq!(test.at.recv(), Ok(0), "it is at the first");
        // A turn for that one, and none for another: a second write would
        // wait here for good.
        let turns = test.turns;
        let first = std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(20));
            turns.send(()).unwrap();
            turns
        });
        test.aside.let_go();

        assert_eq!(test.gone.try_recv(), Ok(()), "gone before it answers");
        assert_eq!(*test.written.lock().unwrap(), [0]);
        drop(first.join().unwrap());
    }

    #[test]
    fn a_job_let_go_of_with_nothing_waiting_has_no_end_written() {
        let test = held(None);
        // One turn, that an end would take.
        test.turns.send(()).unwrap();
        test.aside.let_go();
        assert!(test.written.lock().unwrap().is_empty());
    }
}
