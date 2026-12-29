//! WHAT THE APP WAS DOING WHERE A THREAD OF IT STOOD — evidence only:
//! nothing is asked of the thread, and nothing ends it.
//!
//! Card the-app-halts-for-two-seconds-just-after-the-pen-is-down
//! (2026-12-24): the user's app stood for some two seconds, a tenth of a
//! second after the pen came down, the brush's cursor with it. An evening of
//! strokes on a copy made it once, on the engine's thread, the machine full
//! and short of memory. So the next one is to leave its own evidence: how
//! long it stood, where every thread of the process was meanwhile, what
//! memory was left, and what else there is to say ([`also`]).
//!
//! Two kinds of thread are watched, and only while a hand is on the app:
//! - the app's, which says it had a turn ([`beat`]) every so often;
//! - the engine's, by each job it takes ([`job`]).
//!
//! One long in its job, or behind its beat, is a stand (`watch.rs`), looked at
//! then and a few times more — and the thread itself was seen half as far in,
//! which is told only where it came to be one. Once it is over, the app's next beat takes
//! the whole, to write it (`standLog`).
//!
//! 🚨A THREAD IS READ, NEVER UNWOUND. The probe this came from walked each
//! stack with the system's unwinder, and ended the app at its first halt
//! (ntdll, 0xc0000005, 2026-12-24 15:50): the unwinder follows what it
//! finds, and a stack read while its thread is stopped may be half made.
//! Here a thread is stopped for two things of the system's — its registers,
//! and a copy of its stack by a call that fails where there is none — and
//! goes on before anything is made of the copy. Meanwhile nothing is
//! allocated, locked or looked up: the thread stopped may hold the heap's
//! lock, or the loader's.
//! So a place left on the stack by a call long over is told with the rest.
//!
//! Only Windows is looked at. Elsewhere a beat is heard by nobody.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

#[cfg(all(test, windows))]
mod tests;
#[cfg(windows)]
mod watch;
#[cfg(windows)]
mod windows;

#[cfg(windows)]
pub use watch::{Job, also, beat, holds, job};
#[cfg(windows)]
use windows::cursor;

/// The app's thread has a turn: heard by nobody here.
#[cfg(not(windows))]
pub fn beat(_more: bool) -> Option<String> {
    None
}

/// What else a look is to say: asked by nobody here.
#[cfg(not(windows))]
pub fn also(_says: impl Fn() -> Option<String> + Send + 'static) {}

/// The system's cursor: asked by nobody here.
#[cfg(not(windows))]
fn cursor() -> Option<[i32; 3]> {
    None
}

/// What a look says first: nothing here.
#[cfg(not(windows))]
pub fn holds() -> String {
    String::new()
}

/// The calling thread's job, from [`job`] till it goes.
#[cfg(not(windows))]
pub struct Job;

/// The calling thread takes a job: heard by nobody here.
#[cfg(not(windows))]
pub fn job() -> Job {
    Job
}

/// [`beat`] for the app: what the stands over by now told, as UTF-8 into
/// `out`, cut to `room` at a character's end — how many bytes; 0 where there
/// was none. `more` != 0: another beat follows.
///
/// # Safety
/// `out` is null or `room` writable bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_stands_beat(more: i32, out: *mut u8, room: i32) -> i32 {
    let Some(told) = beat(more != 0) else {
        return 0;
    };
    if out.is_null() || room <= 0 {
        return 0;
    }
    let length = told.floor_char_boundary(room as usize);
    // SAFETY: see the function's contract; `length` is at most `room` and
    // at most what was told.
    unsafe { std::ptr::copy_nonoverlapping(told.as_ptr(), out, length) };
    length as i32
}

/// Where the system's cursor is, for the app: its place in the screen's
/// pixels, then what the system says of its picture (0 hidden, 1 shown, 2
/// kept off the screen for a finger or a pen). 1, or 0 where the system does
/// not say.
///
/// # Safety
/// `out` is null or room for three.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_stands_cursor(out: *mut i32) -> i32 {
    let (false, Some(says)) = (out.is_null(), cursor()) else {
        return 0;
    };
    // SAFETY: see the function's contract.
    unsafe { out.cast::<[i32; 3]>().write_unaligned(says) };
    1
}
