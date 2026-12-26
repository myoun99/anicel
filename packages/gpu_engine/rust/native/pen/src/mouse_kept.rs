//! 🚨THE MOUSE'S HISTORY, KEPT OFF THE UI'S THREAD WHILE THE MOUSE IS OVER
//! THE VIEW (pen-points-are-taken-off-the-ui-thread, 2026-11-18). Windows
//! keeps the mouse's last 64 moves (`GetMouseMovePointsEx`), and the reader
//! read them as the UI's thread handled a move (points_win.rs `mouse`): a UI
//! that stood longer than 64 moves — 64 ms of a 1 kHz mouse — lost the moves
//! before them, and a stroke joined what was left with a long straight line
//! (H59, the input inspector's `lost=full`).
//!
//! The history is the system's, not a thread's or a window's: 🔬Surface Pro
//! 11, a process with no window at all read the cursor's 64 (11-18). So the
//! receiver ([`crate::receiver`]) looks every 4 ms while the mouse is over
//! the view (mouse_seen.rs), and sends each read that found it moved
//! ([`SENT`]); the UI's thread keeps every move they hold past the one it
//! kept last, in the order they were made ([`Kept::hear`]), takes a
//! message's moves from what was kept ([`Kept::take_through`]), and reads
//! the OS's 64 as it did where the message's own move was not kept.
//!
//! 🚨FROM BEFORE THE PRESS (2026-12-25, card
//! a-press-inside-a-stall-loses-its-first-moves; 🗣️유저: 「점은 최대한 모든걸
//! 다 받도록 하고있는거 맞나?」): kept while a button was down alone, the
//! reads began as the UI's thread HANDLED the press — and a press made while
//! that thread stood, as the next stroke of a quick hatching is, had the
//! OS's last 64 moves for all of its line till then: 64 ms of a 1 kHz mouse.
//! The cursor is over the view before it is pressed there, so it is read
//! from as it comes (mouse_seen.rs), and a press lets go of what was made up
//! to it ([`Kept::press`]) and no more.
//!
//! ⛔NO HOOK (H59-Q1, 유저 2026-11-15 「훅을 쓰지 않는다」 — an antivirus may
//! take a global mouse hook for a spy's): nothing is caught or registered;
//! the history is only read. ⛔Not Raw Input's mouse: its moves are the
//! device's counts before the cursor's acceleration, not where the cursor
//! went (H59 법 A).

use std::collections::VecDeque;
use std::sync::atomic::{AtomicU32, Ordering};
use std::sync::mpsc::{self, Receiver, Sender};
use std::sync::{LazyLock, Mutex, MutexGuard, PoisonError};

use windows::Win32::Foundation::{HWND, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::{
    WM_LBUTTONDBLCLK, WM_LBUTTONDOWN, WM_MBUTTONDBLCLK, WM_MBUTTONDOWN, WM_MOUSEMOVE,
    WM_NCDESTROY, WM_POINTERDOWN, WM_POINTERUP, WM_POINTERUPDATE, WM_RBUTTONDBLCLK, WM_RBUTTONDOWN,
    WM_XBUTTONDBLCLK, WM_XBUTTONDOWN,
};

use crate::mouse_seen;
use crate::points::{Lost, a_pixel_apart, book};
use crate::points_win::{Move, around, made_at, mouse_history, mouse_lost, newer_than, told_alike};

/// The view the mouse was over has it no more: the word of
/// `Win32::UI::Controls`, a module of its own for one number.
pub(crate) const WM_MOUSELEAVE: u32 = 0x02A3;

/// Two of the message clock's steps, in its milliseconds (15.6 each): as
/// far as a message's millisecond and its move's in the history are apart.
const TWO_STEPS: i32 = 32;

/// What was kept since the mouse came over the view: the moves no message
/// has taken yet, the oldest first, each with when it was heard
/// ([`Kept::hear`]); the newest move read — where the next read goes on
/// from —; and when the history was last read, on the clock the points are
/// stamped by.
#[derive(Debug, PartialEq)]
pub(crate) struct Kept {
    pub(crate) moves: VecDeque<(Move, i64)>,
    pub(crate) newest: Move,
    pub(crate) read_at: i64,
}

impl Kept {
    /// What is kept from the mouse at `at`, there at `made_at`: nothing yet.
    pub(crate) fn from(at: Move, made_at: i64) -> Self {
        Self { moves: VecDeque::new(), newest: at, read_at: made_at }
    }

    /// The history held nothing newer when the receiver looked last, `at`:
    /// a look that found the mouse where it was sends nothing (mouse_seen.rs
    /// `Seen`), and what the next read finds was made since it.
    pub(crate) fn stood_till(&mut self, at: i64) {
        self.read_at = self.read_at.max(at);
    }

    /// The mouse came over the view again, `from` where it stood `at`:
    /// what it did elsewhere since the newest kept was not read, and is no
    /// loss.
    pub(crate) fn came_again(&mut self, from: Move, at: i64) {
        if later_by(from, self.newest) > 0 {
            self.newest = from;
            self.stood_till(at);
        }
    }

    /// The mouse left the view at `left` on the message clock, and is back
    /// over it: what was made by then let go of.
    pub(crate) fn left_at(&mut self, left: u32) {
        let by_then = self.moves.iter().take_while(|&&(at, _)| later_by(at, (0, 0, left)) <= 0).count();
        self.moves.drain(..by_then);
    }

    /// A button pressed at `own`: the moves made up to it let go of — they
    /// are none of its line's —, and every one made after it kept: through
    /// the press's own move ([`Kept::place_of`]), or, where the mouse stood
    /// there since before what is kept, those of an earlier millisecond.
    pub(crate) fn press(&mut self, own: Move) {
        let earlier = |&(at, _): &(Move, i64)| later_by(at, own) < 0;
        let through = match self.place_of(own) {
            Some(at) => at + 1,
            None => self.moves.iter().take_while(|kept| earlier(kept)).count(),
        };
        self.moves.drain(..through);
    }

    /// Where the move a message at `own` tells is among those kept: the one
    /// at its place, or else a pixel round it ([`around`]), the nearest to
    /// it in time — one of its own two ticks before any other, and none made
    /// after them: a message is of no move made after it, and in a stand the
    /// line goes on over the place (card
    /// a-press-inside-a-stall-loses-its-first-moves).
    fn place_of(&self, own: Move) -> Option<usize> {
        let (x, y, _) = own;
        let places: Vec<(i32, i32)> = around((x, y, 0)).map(|(x, y, _)| (x, y)).collect();
        let near = |(nth, &(at, _)): (usize, &(Move, i64))| {
            let later = later_by(at, own);
            let place = places.iter().position(|&place| place == (at.0, at.1))?;
            (later <= TWO_STEPS).then_some((later < -TWO_STEPS, place, later.abs(), nth))
        };
        self.moves.iter().enumerate().filter_map(near).min().map(|(_, _, _, nth)| nth)
    }

    /// Keeps the moves `history` — the newest first, its read having
    /// `found` at `read_at` — holds past the newest kept, each timed where
    /// it falls among them, evenly, since the read before. What was lost:
    /// where the history was full and every move of it newer, the moves
    /// before it went. ⛔Not a read refused: the next is a moment away, and
    /// the message's own read is still there — and it says nothing of when
    /// what it did not hear was made.
    ///
    /// 🚨EACH MOVE AT A TIME OF ITS OWN (pen-points-are-taken-off-the-ui-thread,
    /// 2026-11-19 — 🤖AI 검증 실패 of ②): the history times a move by the
    /// system's clock, which steps 15.6 ms (🔬Surface Pro 11: 58 of 63 steps
    /// between the 64 moves 0 ms), and the moves a stood UI's message
    /// handed on were each timed back from it by that clock — sixteen at a
    /// time on one time at 1 kHz. The steadied line closes on the pen only
    /// as the pen's time goes on (stroke_stabilizer.dart `_closeTo`), so it
    /// went to the first of each sixteen and straight on: 134 of 301 points
    /// of a stood circle more than 4 px off it — at times of their own, none
    /// (브러시 11-19: 「의도한 법이 아니라 모델의 귀결」 — a point's time is
    /// given where the point is heard, and it must go up through
    /// a stroke, spread evenly, and not past its read). A move read now and
    /// not before was made since the read before and by now: they are put
    /// there in order, the newest at now.
    ///
    /// ⛔A READ MADE BEFORE THE ONE HEARD LAST ADDS NOTHING
    /// (pen-receive-threads-are-one, 2026-11-19): the receiver's read and a
    /// message's own are sent as each is made ([`SENT`]), and one made
    /// first may be sent second; heard after the newer, the older's newest
    /// is not the newest kept, and every move of its 64 would be taken for
    /// new — kept twice, and counted lost.
    pub(crate) fn hear(&mut self, history: &[Move], found: i32, read_at: i64) -> Option<Lost> {
        if found < 0 || read_at < self.read_at {
            return None;
        }
        let newer = newer_than(history, Some(self.newest));
        let lost = mouse_lost(history, found, Some(self.newest)).filter(|why| *why == Lost::Full);
        let (since, count) = (read_at - self.read_at, newer.len() as i64);
        let heard = newer.iter().rev().zip(1..).map(|(&at, nth)| (at, self.read_at + since * nth / count));
        self.moves.extend(heard);
        if let Some(&newest) = newer.first() {
            self.newest = newest;
        }
        self.read_at = read_at;
        lost
    }

    /// The moves a message at `own` hands on — the newest first, `own` the
    /// first of them, each with when it was heard — taken out of what was
    /// kept, where `own` was kept: told alike ([`told_alike`]), or, where
    /// none is, the one at its place at another millisecond
    /// ([`Kept::place_of`]). The moves after it wait for the messages that
    /// are theirs.
    ///
    /// 🚨AT ITS PLACE WHERE ITS MILLISECOND IS NOT KEPT (🐞검증/서피스
    /// 2026-12-03, points_win.rs `hand_on`): a message that told its move at
    /// another millisecond than the history keeps it took nothing kept — it
    /// read the OS's at its millisecond and handed on its own move alone —,
    /// and the moves kept up to its own went with the next message's: after
    /// it, the stroke gone back over them. ↩️Its millisecond alone was
    /// asked; and till 12-25 the newest at its place, however long after it.
    ///
    /// 🚨AND THE FIRST MADE AFTER IT WHERE THERE IS NO OTHER (🐞검증/서피스
    /// 2026-12-26, card a-press-inside-a-stall-loses-its-first-moves): the
    /// moves made while the UI's thread stands wait for it as ONE message, at
    /// the last one's place — ⚠️and, by what was drawn, at times with the
    /// time of one before it. Five of 54 pairs of strokes in one stand of a
    /// second: the first went to its 28th move, 40 ms into the stand, and
    /// straight on to its last; and of the second there was what the OS's 64
    /// keep of its first moves, or of its last. The first of them, for the
    /// line may go over the place again: what is after it is another
    /// message's.
    pub(crate) fn take_through(&mut self, own: Move) -> Option<Vec<(Move, i64)>> {
        let alike = || self.moves.iter().position(|&(kept, _)| told_alike(kept, own));
        let after = || self.moves.iter().position(|&(kept, _)| a_pixel_apart((kept.0, kept.1), (own.0, own.1)));
        let at = alike().or_else(|| self.place_of(own)).or_else(after)?;
        Some(self.moves.drain(..=at).rev().collect())
    }
}

/// How long after `own` the move `at` was made, in milliseconds of the
/// message clock, which wraps: below 0 where it was made before it.
fn later_by(at: Move, own: Move) -> i32 {
    at.2.wrapping_sub(own.2) as i32
}

/// The moves a mouse message hands on, the newest first, as they were told
/// it: taken from what was kept, each with when it was heard, or read off
/// the OS's 64 at the message, with how many that read found.
#[derive(Debug, PartialEq)]
pub(crate) enum Told {
    Kept(Vec<(Move, i64)>),
    Read(Vec<Move>, i32),
}

/// What a message to the view says of the mouse whose moves are kept
/// ([`told_by`]).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Turn {
    /// A button went down with no other: a line starts ([`press`]).
    Pressed,
    /// The cursor went with a pen or a finger, whose own messages carry its
    /// points: none of its moves is the mouse's ([`let_go`]).
    Followed,
    /// The mouse left the view ([`leave`]).
    Left,
    /// The view is gone, and what is kept with it ([`release`]).
    Gone,
}

/// What `message` to the view says of the mouse ([`Turn`]) — `w` its word,
/// `pen` whether it is a pen's or a finger's, or made of one. A button pressed
/// while another is down starts no line: the moves waiting are still the
/// one's under way.
///
/// ↩️Till 12-25 the last button let go, or the view losing the capture the
/// embedder takes at a press (flutter_window.cc `SetCapture`), ended the
/// keeping: the mouse is over the view after either, and its next press may
/// be made before the UI's thread hears of anything
/// (a-press-inside-a-stall-loses-its-first-moves). A mouse that is not is
/// told by WM_MOUSELEAVE, which the embedder asks for at every move.
pub(crate) fn told_by(message: u32, w: WPARAM, pen: bool) -> Option<Turn> {
    const BUTTONS: usize = 0x0001 | 0x0002 | 0x0010 | 0x0020 | 0x0040; // MK_L/R/M/X1/X2BUTTON
    match message {
        // The mouse's own message as a pointer is read as the mouse's before
        // it comes here (points_win.rs `hear_of`).
        WM_POINTERDOWN | WM_POINTERUPDATE | WM_POINTERUP | WM_LBUTTONDOWN | WM_LBUTTONDBLCLK
        | WM_RBUTTONDOWN | WM_RBUTTONDBLCLK | WM_MBUTTONDOWN | WM_MBUTTONDBLCLK | WM_XBUTTONDOWN
        | WM_XBUTTONDBLCLK | WM_MOUSEMOVE
            if pen =>
        {
            Some(Turn::Followed)
        }
        WM_LBUTTONDOWN | WM_LBUTTONDBLCLK | WM_RBUTTONDOWN | WM_RBUTTONDBLCLK | WM_MBUTTONDOWN
        | WM_MBUTTONDBLCLK | WM_XBUTTONDOWN | WM_XBUTTONDBLCLK => {
            ((w.0 & BUTTONS).count_ones() <= 1).then_some(Turn::Pressed)
        }
        WM_MOUSELEAVE => Some(Turn::Left),
        WM_NCDESTROY => Some(Turn::Gone),
        _ => None,
    }
}

/// What a mouse message at `own` hands on ([`Told`]): the moves `kept`
/// took through `own`, else the OS's own read of it (`read`).
pub(crate) fn history_for(
    own: Move,
    kept: Option<&mut Kept>,
    read: impl FnOnce(Move) -> (Vec<Move>, i32),
) -> Told {
    match kept.and_then(|kept| kept.take_through(own)) {
        Some(taken) => Told::Kept(taken),
        None => {
            let (history, found) = read(own);
            Told::Read(history, found)
        }
    }
}

static KEPT: Mutex<Option<Kept>> = Mutex::new(None);

fn kept() -> MutexGuard<'static, Option<Kept>> {
    KEPT.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Which keeping it is, a number up at each that starts and each that ends
/// ([`turned`]), odd while something is kept ([`held`]): what the receiver
/// goes by, never waiting on what is kept (mouse_seen.rs).
static KEEPING: AtomicU32 = AtomicU32::new(0);

/// The keeping it is now.
pub(crate) fn keeping() -> u32 {
    KEEPING.load(Ordering::SeqCst)
}

/// Whether the UI's thread holds something kept in `keeping`.
pub(crate) fn held(keeping: u32) -> bool {
    keeping % 2 == 1
}

/// The keeping after `keeping`, something `kept` in it or nothing: never
/// the one it was, for the receiver to see that what it sent went.
pub(crate) fn turned(keeping: u32, kept: bool) -> u32 {
    let next = keeping.wrapping_add(1);
    if held(next) == kept { next } else { next.wrapping_add(1) }
}

/// Something is `kept` from now on, or nothing. The UI's thread alone
/// turns it.
fn turn(kept: bool) {
    KEEPING.store(turned(keeping(), kept), Ordering::SeqCst);
}

/// A read of the history where the cursor was: the newest first, how many
/// the read found, when the receiver had looked last before it in the same
/// keeping, and when it was made.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Read {
    pub(crate) history: Vec<Move>,
    pub(crate) found: i32,
    pub(crate) since: Option<i64>,
    pub(crate) at: i64,
}

/// What the receiver sends of the mouse (mouse_seen.rs).
#[derive(Clone, Debug, PartialEq)]
pub(crate) enum Sent {
    /// It came over the view, `from` where it stood `at` the look before.
    Came { from: Move, at: i64 },
    /// Its history, read.
    Read(Read),
}

/// Sends `what` the receiver saw to the UI's thread, waiting on nobody.
pub(crate) fn send(what: Sent) {
    let _ = SENT.0.send(what);
}

/// What the receiver sent since it was last heard, in the order sent —
/// heard by whoever holds what is kept ([`hear_sent`]).
///
/// 🚨THE RECEIVER ONLY SENDS (pen-receive-threads-are-one, 2026-11-19):
/// it heard into what was kept itself, under the lock the UI's thread
/// takes a message's moves with — 🔬and stood 218 ms with a UI that stood
/// holding it (1 of 20 stalls). A send waits on nobody; the UI's thread,
/// which takes the moves, hears the reads before it does.
static SENT: LazyLock<(Sender<Sent>, Mutex<Receiver<Sent>>)> = LazyLock::new(|| {
    let (send, heard) = mpsc::channel();
    (send, Mutex::new(heard))
});

/// Hears into `kept` everything sent and not heard yet, in the order sent —
/// what is lost of it counted in the book. With nothing kept, a read is let
/// go of, and keeping starts from where the mouse came from.
fn hear_sent(kept: &mut Option<Kept>) {
    let heard = SENT.1.lock().unwrap_or_else(PoisonError::into_inner);
    for sent in heard.try_iter() {
        match (sent, kept.as_mut()) {
            (Sent::Came { from, at }, Some(kept)) => kept.came_again(from, at),
            (Sent::Came { from, at }, None) => {
                *kept = Some(Kept::from(from, at));
                turn(true);
            }
            (Sent::Read(read), Some(kept)) => hear(kept, &read),
            (Sent::Read(_), None) => {}
        }
    }
}

/// Everything sent, and what `read` answers — this thread's own read, made
/// now —, heard into `kept` each in its turn.
///
/// 🚨WHAT WAS SENT IS HEARD AGAIN ONCE THE READ IS MADE: this thread may stand
/// between the two, for as long as a busy machine gives its turn to others,
/// and the receiver reads on. The read made after that stand holds the
/// newest 64 alone; heard first, it had every read sent in the stand
/// before it taken for an older one's ([`Kept::hear`]), and the moves that
/// those alone held were gone.
pub(crate) fn hear_all(kept: &mut Option<Kept>, read: impl FnOnce() -> Option<Read>) {
    hear_sent(kept);
    let Some(read) = kept.is_some().then(read).flatten() else {
        return;
    };
    hear_sent(kept);
    if let Some(kept) = kept.as_mut() {
        hear(kept, &read);
    }
}

/// Hears `read` into `kept`, what is lost of it counted in the book.
fn hear(kept: &mut Kept, read: &Read) {
    if let Some(looked) = read.since {
        kept.stood_till(looked);
    }
    if let Some(why) = kept.hear(&read.history, read.found, read.at) {
        book().lose(why);
    }
}

/// A press at `at` starts a line: of what was kept, what was made up to it
/// is let go of ([`Kept::press`]). With nothing kept — no look saw the
/// mouse come over the view before it — keeping starts from it, made when
/// its message was ([`made_at`]).
///
/// 🚨KEPT FROM WHEN THE PRESS WAS MADE, NOT WHEN IT WAS HANDLED (🐞검증/서피스
/// 2026-12-03, card every-path-takes-every-point-the-os-saw): the moves made
/// between are heard at the first read, and are timed evenly since the press
/// ([`Kept::hear`]). Kept from the handling, a UI that stood took every move
/// of the stand as made in the 4 ms before that read, and the steadied line,
/// which closes on the pen as the pen's time goes on, ran on the way the
/// bunch went past a turn made in it and swung back after it.
/// 🔬Surface Pro 11, a synthetic cursor moved a step every 31 ms (the
/// median) under a UI kept busy: every stroke of four knotted at its first
/// bend, and none of three whose first step waited 1.5 s after the press. A
/// test of the line alone (6 px steps, the default brush): 0 px off the way
/// while the bunch ended before the bend, 3.6 px with three moves of it past
/// the bend, 26 px with fourteen. ↩️Kept from when the press was handled.
/// ⚠️It did not undo that knot (🤖AI 검증 12-03, the build of this change):
/// the old kit's four strokes knotted all the same — the press was not
/// handled late there. What the line is handed, the debug window tells
/// (PENIN, `PenIntoTheLine`).
pub(crate) fn press(at: Move) {
    let mut kept = kept();
    hear_sent(&mut kept);
    if let Some(kept) = kept.as_mut() {
        kept.press(at);
    } else {
        start(&mut kept, at);
    }
}

/// Starts keeping from the mouse at `at`, the receiver reading from now
/// on.
fn start(kept: &mut Option<Kept>, at: Move) {
    *kept = Some(Kept::from(at, made_at(at.2)));
    turn(true);
    mouse_seen::look_now();
}

/// Lets go of what was kept, and keeps on where it did: the cursor went
/// with a pen or a finger ([`Turn::Followed`]).
///
/// 🚨HEARD AT EVERY ONE OF ITS MESSAGES: the receiver sends every move of
/// the cursor whoever moves it, and where none of a pen's comes as a
/// mouse's nothing else would hear them — an evening's drawing of reads.
/// ⛔And nothing is kept from one: the embedder asks for WM_MOUSELEAVE at a
/// mouse's move alone, and what a pen's message started nothing would end.
pub(crate) fn let_go() {
    let mut kept = kept();
    if kept.is_none() {
        return forget_sent();
    }
    hear_sent(&mut kept);
    if let Some(kept) = kept.as_mut() {
        kept.moves.clear();
    }
}

/// The mouse left `view` at `left` on the message clock: what was kept let
/// go of — or, where it is back over the view by now, what was made by then
/// alone: a leave told late, and the line made since.
pub(crate) fn leave(view: HWND, left: u32) {
    if mouse_seen::over(view) {
        let mut kept = kept();
        hear_sent(&mut kept);
        if let Some(kept) = kept.as_mut() {
            kept.left_at(left);
        }
    } else {
        release();
    }
}

/// Whether something is kept.
#[cfg(test)]
pub(crate) fn is_kept() -> bool {
    kept().is_some()
}

/// When the history was last read since the mouse came over the view — its
/// first message, till a read is heard; None while it is not.
#[cfg(test)]
pub(crate) fn read_at() -> Option<i64> {
    kept().as_ref().map(|kept| kept.read_at)
}

/// Keeps `kept` as though read since a message, the receiver not reading.
#[cfg(test)]
pub(crate) fn keep_from(kept: Kept) {
    *self::kept() = Some(kept);
}

/// What is kept, held as the UI's thread holds it taking a message's moves
/// — for a test to stand on it.
#[cfg(test)]
pub(crate) fn hold() -> MutexGuard<'static, Option<Kept>> {
    kept()
}

/// What was sent and not heard yet, taken from the UI's thread — for a test
/// to see what a look sends.
#[cfg(test)]
pub(crate) fn unheard() -> Vec<Sent> {
    SENT.1.lock().unwrap_or_else(PoisonError::into_inner).try_iter().collect()
}

/// Sends a read of `history` made `at`, as the receiver sends one — for a
/// test to hand the UI's thread what was read.
#[cfg(test)]
pub(crate) fn sent(history: Vec<Move>, found: i32, at: i64) {
    send(Sent::Read(Read { history, found, since: None, at }));
}

/// Lets go of everything sent and not heard yet.
fn forget_sent() {
    let sent = SENT.1.lock().unwrap_or_else(PoisonError::into_inner);
    sent.try_iter().for_each(drop);
}

/// Ends keeping: what was kept, and read since, let go of.
pub(crate) fn release() {
    let mut kept = kept();
    turn(false);
    *kept = None;
    forget_sent();
}

/// The history a mouse message at `own` hands on ([`history_for`]): every
/// read sent heard before it, and read once more for the moves up to `own`.
/// With nothing kept, the OS's own read of it, and keeping starts from it.
pub(crate) fn history_of(own: Move) -> Told {
    let mut kept = kept();
    hear_all(&mut kept, || mouse_seen::read(keeping()));
    let told = history_for(own, kept.as_mut(), mouse_history);
    if kept.is_none() {
        start(&mut kept, own);
    }
    told
}
