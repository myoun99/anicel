//! What the system's compositor reads still of a surface it was handed
//! itself (handed.rs): it lets one go once another has taken its place, and
//! says from when on that one is read no more — `F`, a fence that passes.
//!
//! The app draws on none of its surfaces that is still to be read
//! (`ScreenTurns`), whoever reads it: Flutter's GPU says so of what it shows
//! (screen_reads.rs), and this of what is seen beneath the window.
//!
//! No thread and no platform in it: every host's tests run its cases.

use std::sync::{Mutex, MutexGuard, PoisonError};

pub(crate) struct Reads<F>(Mutex<Vec<Read<F>>>);

/// One putting up of a surface.
struct Read<F> {
    put: u64,
    /// How many windows the app had had: with one that went goes whatever
    /// was up in it, and no word of it comes.
    windows: u64,
    till: Till<F>,
}

enum Till<F> {
    /// Another is up in its place.
    Replaced,
    Passed(F),
}

impl<F> Default for Reads<F> {
    fn default() -> Self {
        Self(Mutex::default())
    }
}

impl<F> Reads<F> {
    fn reads(&self) -> MutexGuard<'_, Vec<Read<F>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The surface goes up as `put`, in the app's window number `windows` —
    /// or stands again there as what it was put up as in the one before.
    pub(crate) fn is_up(&self, put: u64, windows: u64) {
        let mut reads = self.reads();
        reads.retain(|read| read.put != put);
        reads.push(Read { put, windows, till: Till::Replaced });
    }

    /// Another took the place of `put`: read no more once `fence` passes —
    /// none, now.
    pub(crate) fn lets_go(&self, put: u64, fence: Option<F>) {
        let mut reads = self.reads();
        let Some(at) = reads.iter().position(|read| read.put == put) else { return };
        match fence {
            Some(fence) => reads[at].till = Till::Passed(fence),
            None => drop(reads.swap_remove(at)),
        }
    }

    /// How many of its puttings up are read still, by what `passed` says of a
    /// fence, `windows` being how many the app has had.
    pub(crate) fn unread(&self, windows: u64, passed: impl Fn(&F) -> bool) -> u64 {
        let mut reads = self.reads();
        reads.retain(|read| read.windows == windows && !matches!(&read.till, Till::Passed(fence) if passed(fence)));
        reads.len() as u64
    }
}

#[cfg(test)]
mod tests {
    use super::Reads;

    /// A fence by its number: passed once [`now`](passed) is as far.
    fn passed(now: u32) -> impl Fn(&u32) -> bool {
        move |fence| *fence <= now
    }

    #[test]
    fn a_surface_is_read_till_another_is_in_its_place_and_its_fence_passed() {
        let surface = Reads::default();
        assert_eq!(surface.unread(1, passed(9)), 0, "never put up");
        surface.is_up(1, 1);
        assert_eq!(surface.unread(1, passed(9)), 1, "seen");
        surface.lets_go(1, Some(7));
        assert_eq!(surface.unread(1, passed(6)), 1, "read by the display till then");
        assert_eq!(surface.unread(1, passed(7)), 0);
        surface.is_up(2, 1);
        surface.lets_go(2, None);
        assert_eq!(surface.unread(1, passed(0)), 0, "nothing to wait for");
    }

    #[test]
    fn one_put_up_again_while_it_is_read_is_read_till_both_are_let_go_of() {
        let surface = Reads::default();
        surface.is_up(1, 1);
        surface.is_up(2, 1);
        surface.lets_go(1, Some(3));
        assert_eq!(surface.unread(1, passed(2)), 2);
        assert_eq!(surface.unread(1, passed(3)), 1, "it took its own place");
        surface.lets_go(2, None);
        assert_eq!(surface.unread(1, passed(3)), 0);
    }

    #[test]
    fn a_window_that_goes_reads_nothing_any_more_and_its_words_come_too_late() {
        let surface = Reads::default();
        surface.is_up(1, 1);
        assert_eq!(surface.unread(2, passed(0)), 0, "whatever was up in it");
        surface.lets_go(1, Some(9));
        assert_eq!(surface.unread(2, passed(0)), 0);
        // What was up last stands again in the next.
        surface.is_up(4, 1);
        surface.is_up(4, 2);
        assert_eq!(surface.unread(2, passed(0)), 1, "once, and not twice");
        surface.lets_go(4, None);
        assert_eq!(surface.unread(2, passed(0)), 0);
        // And where nobody asked between.
        surface.is_up(5, 2);
        surface.is_up(5, 3);
        surface.lets_go(5, None);
        assert_eq!(surface.unread(3, passed(0)), 0, "not the one gone with its window");
    }
}
