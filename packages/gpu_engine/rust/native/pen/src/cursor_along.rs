//! THE CURSOR GOES ALONG WITH THE PEN FROM THE POINT IT CAME DOWN AT (card
//! the-brush-cursor-stands-at-a-strokes-first-point, 2026-12-26).
//!
//! Windows moves the cursor with a pen, and HOLDS it where the pen came down
//! till the pen is some way off — for the tap or the press-and-hold it may
//! yet be: a stroke went, and the cursor the user sees stood at its first
//! point for up to a second (🗣️유저 2026-12-24, by 관제). 🔬A window of its
//! own that leaves the pen's messages to `DefWindowProc`, as the embedder
//! does: held for 15.6 px on a Surface Pro 11 at any speed (검증/서피스, an
//! injected pen), and 31–37 px on the main PC's Cintiq, four screens (검증/
//! 메인PC, 유저's hand). Press-and-hold off, every tablet gesture off and
//! every feedback off change nothing; a window that answers the messages
//! itself has a cursor that never moves at all.
//!
//! So the view puts the cursor at each point it hears for as long as Windows
//! holds it, and at none from then on: 🔬the cursor left with the first point
//! or two (1.6–4.8 px), no contact was lost, and no more mouse messages came
//! than did.
//!
//! 🚨WHAT PUTTING IT SAYS IS NOBODY'S. Windows tells the window under a
//! cursor of any move of it, as the mouse's — and one put here carries no
//! mark of the pen's, by which the embedder drops what Windows makes of a pen
//! ([`crate::points_win`]): Flutter would hear a mouse over the canvas in the
//! middle of a pen's stroke. That message goes no further ([`put_here`]).

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use windows::Win32::Foundation::{POINT, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::{
    GetCursorPos, SetCursorPos, WM_POINTERDOWN, WM_POINTERUP, WM_POINTERUPDATE,
};

use crate::panning::IN_CONTACT;
use crate::points::a_pixel_apart;

/// A pixel of the screen.
type Pixel = (i32, i32);

/// The cursor — Windows', or a test's own.
pub(crate) trait Cursor {
    /// Where it stands; None where Windows does not say.
    fn stands(&self) -> Option<Pixel>;
    fn put(&self, at: Pixel);
}

struct Windows;

impl Cursor for Windows {
    fn stands(&self) -> Option<Pixel> {
        let mut at = POINT::default();
        // SAFETY: a local to write.
        unsafe { GetCursorPos(&mut at) }.ok()?;
        Some((at.x, at.y))
    }

    fn put(&self, at: Pixel) {
        // SAFETY: takes two numbers. One refused leaves it where it stands.
        let _ = unsafe { SetCursorPos(at.0, at.1) };
    }
}

thread_local! {
    /// The cursor that is put, on the view's thread: none, and nothing is.
    static CURSOR: RefCell<Option<Rc<dyn Cursor>>> = const { RefCell::new(None) };
    /// Where Windows may be holding it. None while no pen is down, and once
    /// Windows moves it.
    static HELD: Cell<Option<Held>> = const { Cell::new(None) };
    /// Where it was put last, till the message of that has come.
    static PUT: Cell<Option<Pixel>> = const { Cell::new(None) };
}

/// Where Windows may be holding the cursor: where the pen came `down`, and
/// where it was put `last` — none yet, where it `stood` as the pen came or
/// on its way from there.
#[derive(Clone, Copy)]
struct Held {
    down: Pixel,
    stood: Pixel,
    last: Option<Pixel>,
}

impl Held {
    /// Whether it is held `at`, to a pixel: a pen's place and the cursor's
    /// are rounded each its own way.
    ///
    /// ⚠️The cursor follows a pen over the glass some way behind, and is held
    /// where it had come to: a pen that came down fast has it at neither end
    /// of its way there. ↩️Held was either end alone, and one in between was
    /// taken for let go — it stood still for the whole hold then (관제's
    /// reading of a stroke of 유저's, 2027-01-02: 308 ms, the pen 31 px on).
    fn at(self, at: Pixel) -> bool {
        a_pixel_apart(at, self.down)
            || match self.last {
                Some(last) => a_pixel_apart(at, last),
                None => between(at, self.stood, self.down),
            }
    }
}

/// Whether `at` is no farther from either of the two than they are apart, and
/// a pixel.
fn between(at: Pixel, one: Pixel, other: Pixel) -> bool {
    let apart = |a: Pixel, b: Pixel| {
        let (x, y) = (f64::from(a.0 - b.0), f64::from(a.1 - b.1));
        (x * x + y * y).sqrt()
    };
    let most = apart(one, other) + 1.5;
    apart(at, one) <= most && apart(at, other) <= most
}

/// Has the cursor go along from now on, on the view's thread — or no more, as
/// it is till told: then there is none here to put.
///
/// 🗣️관제 2026-12-26: 「끔이면 SetCursorPos 를 한 번도 부르지 않는 것까지 못 박아
/// 주세요」 — off as it comes, and thrown in the builds made on 유저's own
/// machine alone, till 유저 has seen it on four screens of their own scales.
pub(crate) fn turn(on: bool) {
    watch_with(on.then(|| Rc::new(Windows) as Rc<dyn Cursor>));
}

/// [`turn`], the cursor told — none and it is let be.
pub(crate) fn watch_with(cursor: Option<Rc<dyn Cursor>>) {
    CURSOR.with(|of| *of.borrow_mut() = cursor);
    HELD.set(None);
    PUT.set(None);
}

/// Whether a cursor is put along on this thread.
#[cfg(test)]
pub(crate) fn watches() -> bool {
    CURSOR.with(|of| of.borrow().is_some())
}

/// A pen's `message` at `pen` on the screen, before Windows has it: the
/// cursor put there where Windows holds it.
pub(crate) fn heard(message: u32, w: WPARAM, pen: Pixel) {
    let Some(cursor) = CURSOR.with(|of| of.borrow().clone()) else {
        return;
    };
    match message {
        WM_POINTERDOWN => {
            let stood = cursor.stands().unwrap_or(pen);
            HELD.set(Some(Held { down: pen, stood, last: None }));
        }
        WM_POINTERUPDATE if (w.0 >> 16) & IN_CONTACT != 0 => goes_along(&*cursor, pen),
        WM_POINTERUPDATE | WM_POINTERUP => HELD.set(None),
        _ => {}
    }
}

/// The pen, down, is at `pen` now.
///
/// A pen that has gone no further than a pixel since is as near the cursor,
/// whoever moved it.
fn goes_along(cursor: &dyn Cursor, pen: Pixel) {
    let Some(held) = HELD.get() else {
        return;
    };
    let stands = cursor.stands();
    if !stands.is_some_and(|at| held.at(at)) {
        return HELD.set(None);
    }
    HELD.set(Some(Held { last: Some(pen), ..held }));
    if stands != Some(pen) {
        cursor.put(pen);
        PUT.set(Some(pen));
    }
}

/// Whether a mouse's move told at `at`, with no mark of a pen's, is the
/// cursor put there — said once of each putting.
pub(crate) fn put_here(at: Pixel) -> bool {
    let here = PUT.get() == Some(at);
    if here {
        PUT.set(None);
    }
    here
}
