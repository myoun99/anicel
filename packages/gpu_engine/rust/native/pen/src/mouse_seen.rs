//! WHAT THE RECEIVER SEES OF THE MOUSE (card
//! a-press-inside-a-stall-loses-its-first-moves, 2026-12-25): whether it is
//! over the view, and what it did there — asked of the system, and of the
//! UI's thread nothing. What it saw it sends, and the UI's thread keeps it
//! (mouse_kept.rs).
//!
//! 🚨THE VIEW IS WATCHED FOR AS LONG AS IT LIVES ([`watch`]), and the mouse
//! that comes over it is seen to come ([`Sent::Came`]) whether the UI's
//! thread stands or not: a pen brought in from another window and put down
//! while the app stood had no message of it handled before its press, and
//! the 64 moves the OS keeps for all of its line till then (관제 12-25;
//! 🗣️유저 「점은 최대한 모든걸 다 받도록 하고있는거 맞나?」).
//!
//! ⛔WHAT THE MOUSE DOES ELSEWHERE IS NOT READ: away from the view its place
//! alone is asked, never its history.

use std::cell::RefCell;
use std::sync::atomic::{AtomicI64, AtomicIsize, AtomicU32, Ordering};
use std::time::Duration;

use windows::Win32::Foundation::{HWND, POINT, RECT};
use windows::Win32::UI::Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO};
use windows::Win32::UI::WindowsAndMessaging::{GetCursorPos, GetWindowRect, WindowFromPoint};

use crate::mouse_kept::{Read, Sent, held, keeping, send};
use crate::points_win::{Move, mouse_history, now_micros};
use crate::receiver::{self, Work};

/// How often the receiver looks while the mouse is over the view: well
/// inside the 64 moves Windows keeps — 64 ms of a 1 kHz mouse, 8 ms of an
/// 8 kHz one —, on the receiver's own high-resolution timer
/// ([`crate::receiver`]).
pub(crate) const KEEP_EVERY: Duration = Duration::from_millis(4);

/// How often it looks where the mouse goes on less than that: still over
/// the view for [`RESTS_AFTER`] looks, or going about elsewhere. Inside the
/// 64 moves yet, 64 ms of a 1 kHz mouse — an 8 kHz one's first 16 ms out of
/// a rest are 128, and those past the 64 are counted lost where nobody else
/// read them (mouse_kept.rs `Kept::hear`).
///
/// 🔬Main PC, 2026-12-25, a thread that wakes and asks where the mouse
/// stands: 1.2% of a core every 4 ms, 0.4% every 16, 0.2% every 32 — the
/// cursor lies on the canvas for as long as the app is open.
pub(crate) const REST_EVERY: Duration = Duration::from_millis(16);

/// How often it looks where the mouse is still, and elsewhere: it has the
/// way into the view to go yet before it can press there.
pub(crate) const AWAY_EVERY: Duration = Duration::from_millis(64);

/// A quarter of a second of looks at the shortest.
pub(crate) const RESTS_AFTER: u32 = 64;

/// The view watched, as a number a static can hold; 0 for none.
static VIEW: AtomicIsize = AtomicIsize::new(0);

/// When the receiver last looked, whether the mouse had moved or not — on
/// the clock the points are stamped by —, and in which keeping
/// ([`looked`]).
static LOOKED: AtomicI64 = AtomicI64::new(0);
static LOOKED_IN: AtomicU32 = AtomicU32::new(0);

/// When the receiver last looked in `keeping`: what a read finds past what
/// was sent was made since (mouse_kept.rs `Kept::stood_till`). None where it
/// has not in this one: what is kept from a message of the UI's own is kept
/// from before the looks made till then, and none of what they saw was sent.
pub(crate) fn looked(keeping: u32) -> Option<i64> {
    let looked_in = LOOKED_IN.load(Ordering::SeqCst);
    (looked_in == keeping).then(|| LOOKED.load(Ordering::SeqCst))
}

/// Watches the mouse over `view` from now on ([`Work::Keep`]).
pub(crate) fn watch(view: HWND) {
    VIEW.store(view.0 as isize, Ordering::SeqCst);
    look_now();
}

/// Watches no view: `view` is gone.
pub(crate) fn unwatch() {
    VIEW.store(0, Ordering::SeqCst);
}

/// Has the receiver look now.
pub(crate) fn look_now() {
    receiver::now(Work::Keep, KEEP_EVERY);
}

/// Whether the mouse is over `view` now.
///
/// 🚨ASKED OF ANY THREAD: 🔬main PC, 2026-12-25, a window whose thread
/// stood for four seconds, asked of 745 times from another: answered every
/// time with its child under the point, none waited on it, and it heard no
/// WM_NCHITTEST. 0.1 ms at the median on a busy machine — so its rectangle
/// is asked first.
pub(crate) fn over(view: HWND) -> bool {
    stands().is_some_and(|(place, _)| is_over(view, place, false))
}

/// Whether a mouse at `place` is over `view`: what shows there is asked
/// where it `was` not over it before.
pub(crate) fn is_over(view: HWND, place: (i32, i32), was: bool) -> bool {
    within(view, place) && (was || under(place) == view)
}

/// Whether `place` on the screen is in `view`'s rectangle, whatever lies
/// over it.
fn within(view: HWND, (x, y): (i32, i32)) -> bool {
    let mut at = RECT::default();
    // SAFETY: a window's handle — one gone is refused — and a local.
    let told = unsafe { GetWindowRect(view, &mut at) }.is_ok();
    told && (at.left..at.right).contains(&x) && (at.top..at.bottom).contains(&y)
}

/// The window at `place` on the screen.
pub(crate) fn under((x, y): (i32, i32)) -> HWND {
    // SAFETY: takes a place alone.
    unsafe { WindowFromPoint(POINT { x, y }) }
}

/// Where the cursor is on the screen, and the message clock at the last
/// input of all — a key's, a pen's, a mouse's: the two the same, no mouse
/// has moved.
pub(crate) type Stands = ((i32, i32), u32);

/// Where the mouse stands now; None where the cursor's place is not told (a
/// desktop locked).
pub(crate) fn stands() -> Option<Stands> {
    let (mut cursor, mut last) = (POINT::default(), LASTINPUTINFO::default());
    last.cbSize = size_of::<LASTINPUTINFO>() as u32;
    // SAFETY: two locals to write, the second told its size.
    unsafe { GetCursorPos(&mut cursor) }.ok()?;
    // SAFETY: as above. Refused, the cursor's place alone tells.
    let _ = unsafe { GetLastInputInfo(&mut last) };
    Some(((cursor.x, cursor.y), last.dwTime))
}

/// What the receiver has seen of the mouse.
#[derive(Debug, Default)]
pub(crate) struct Seen {
    /// Which keeping it was seen in (mouse_kept.rs `keeping`).
    keeping: u32,
    /// Where it stood at the last look, and when that was; and how many
    /// looks found it there.
    stood: Option<(Stands, i64)>,
    still: u32,
    /// Whether it is over the view, and whether what it did there is to be
    /// read though it has not moved since.
    over: bool,
    unread: bool,
    /// The newest move read.
    newest: Option<Move>,
}

/// What a look at the mouse is to do ([`Seen::look`]).
#[derive(Debug, PartialEq)]
pub(crate) enum Look {
    /// It is where it was: nothing.
    Still,
    /// It went on, and not over the view: nothing.
    Away,
    /// Its history is to be read ([`Seen::news`]) — and it came over the
    /// view since the last look, which found it there then.
    Read { came_from: Option<(Stands, i64)> },
}

impl Seen {
    /// The mouse standing `now`, looked at `at`, in `keeping`; `over`, told
    /// whether it was over the view, whether it is.
    ///
    /// Its history is read where it went on over the view, and wherever it
    /// goes while the UI's thread holds what is kept: a line drawn out past
    /// the view's edge goes on. A keeping's first look reads, whatever was
    /// seen before it: what was sent went with the one before — and it is no
    /// rest, a message having come.
    ///
    /// 🔬Main PC, 2026-12-25: the 64 moves read at every look took 4% of a
    /// core, 0.19 ms a read; where the mouse stands, asked first, under a
    /// microsecond.
    pub(crate) fn look(&mut self, keeping: u32, (now, at): (Stands, i64), over: impl FnOnce(bool) -> bool) -> Look {
        let holds = held(keeping);
        if self.keeping != keeping {
            // Let go of, the mouse is where the UI's thread was told it is
            // not: whether it is is asked again.
            let over = self.over && holds;
            *self = Self { keeping, over, unread: true, stood: self.stood, ..Self::default() };
        }
        let reads = self.over || holds;
        let stood = self.stood.replace((now, at));
        // Elsewhere, a key's input is none of the mouse's: its place alone.
        let went = stood.is_none_or(|(stood, _)| if reads { stood != now } else { stood.0 != now.0 });
        self.still = if went { 0 } else { self.still.saturating_add(1) };
        if !went && !self.unread {
            return Look::Still;
        }
        let was = self.over;
        self.over = over(was);
        self.unread = self.over || holds;
        if !self.unread {
            return Look::Away;
        }
        Look::Read { came_from: (self.over && !was).then(|| stood.unwrap_or((now, at))) }
    }

    /// How long till the next look.
    pub(crate) fn next(&self) -> Duration {
        match (self.over || held(self.keeping), self.still < RESTS_AFTER) {
            (true, true) => KEEP_EVERY,
            (true, false) | (false, true) => REST_EVERY,
            (false, false) => AWAY_EVERY,
        }
    }

    /// `read`, where it found a move newer than the newest read before it —
    /// or nothing to send. A read refused saw nothing: the next look reads
    /// again.
    ///
    /// 🚨NOTHING NEW IS NOT SENT: no message comes to hear it (mouse_kept.rs
    /// `hear_sent`) while the mouse is still.
    pub(crate) fn news(&mut self, read: Read) -> Option<Read> {
        let first = read.history.first().copied();
        first?;
        self.unread = false;
        let before = std::mem::replace(&mut self.newest, first);
        (first != before).then_some(read)
    }
}

/// The receiver's looks so far, for a test to time its turns by.
#[cfg(test)]
pub(crate) static LOOKS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// The receiver's turn ([`Work::Keep`]): a look at the mouse, and what it
/// did sent where it is over the view ([`Seen`]) — waiting on nothing. How
/// long till the next; None with no view watched and nothing held.
pub(crate) fn look_on_its_own() -> Option<Duration> {
    thread_local! {
        static SEEN: RefCell<Seen> = RefCell::default();
    }
    let (view, keeping) = (VIEW.load(Ordering::SeqCst), keeping());
    if view == 0 && !held(keeping) {
        return None;
    }
    SEEN.with_borrow_mut(|seen| {
        if let Some(at) = stands().and_then(|now| look(seen, HWND(view as *mut _), keeping, now)) {
            // Once what it found is sent: who reads this hears that.
            LOOKED.store(at, Ordering::SeqCst);
            LOOKED_IN.store(keeping, Ordering::SeqCst);
        }
        #[cfg(test)]
        LOOKS.fetch_add(1, Ordering::Relaxed);
        Some(seen.next())
    })
}

/// A look at the mouse, standing `now`, over `view` or not, in `keeping`:
/// when it was made — None where it saw nothing, its read refused.
pub(crate) fn look(seen: &mut Seen, view: HWND, keeping: u32, now: Stands) -> Option<i64> {
    let at = now_micros();
    let Look::Read { came_from } = seen.look(keeping, (now, at), |was| is_over(view, now.0, was)) else {
        return Some(at);
    };
    if let Some((((x, y), time), at)) = came_from {
        send(Sent::Came { from: (x, y, time), at });
    }
    let read = read(keeping).filter(|read| read.found > 0)?;
    let at = read.at;
    if let Some(read) = seen.news(read) {
        send(Sent::Read(read));
    }
    Some(at)
}

/// The history where the cursor is now, read in `keeping`; None where the
/// cursor's place is not told.
pub(crate) fn read(keeping: u32) -> Option<Read> {
    let since = looked(keeping);
    let mut cursor = POINT::default();
    // SAFETY: a local to write.
    unsafe { GetCursorPos(&mut cursor) }.ok()?;
    // Of no millisecond: the newest move at the cursor's place.
    let (history, found) = mouse_history((cursor.x, cursor.y, 0));
    Some(Read { history, found, since, at: now_micros() })
}
