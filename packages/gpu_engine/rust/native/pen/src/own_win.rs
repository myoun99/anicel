//! Windows' end of the tablet's own reports (own_reports.rs): the reports
//! heard as Raw Input, on the receiver's thread (raw.rs `hear_own`), and a
//! pen message's points laid by them as the message is read (points_win.rs
//! `pointer`), on the UI's.
//!
//! OFF TILL IT IS TURNED ON ([`turn`]), by the app's settings (유저
//! 2026-12-28: 「기본off로하고」): nothing is heard, sent or looked for till
//! then.

use std::cell::{Cell, RefCell};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Receiver, SyncSender};
use std::sync::{LazyLock, Mutex, PoisonError};

use windows::Win32::Foundation::{LPARAM, WPARAM};
use windows::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_LOWEST};

use crate::own_kept::{self, Kept, Make};
use crate::own_reports::{Counts, Form, Line, Missing, Place, Report, Said, Told, Ways, learn};
use crate::points::{Driven, Placed, Point};
use crate::receiver;

static ON: AtomicBool = AtomicBool::new(false);

/// What another thread has for the ways.
enum Sent {
    Report(isize, Report),
    Looked(Line, Result<Form, Missing>),
    Known(Line, Form),
}

/// How many reports wait for a message of the pen's at the most: past them the
/// newest are let go of, as if they had not come — the pen is over another
/// window, and nobody takes any.
const WAITING: usize = 2048;

/// Sent, and never waited on, as every other thing the receiver hears for the
/// UI's thread is (receiver.rs).
static SENT: LazyLock<(SyncSender<Sent>, Mutex<Receiver<Sent>>)> = LazyLock::new(|| {
    let (send, heard) = mpsc::sync_channel(WAITING);
    (send, Mutex::new(heard))
});

thread_local! {
    /// The UI's thread's alone.
    static WAYS: RefCell<Ways> = RefCell::default();
    /// The device the last message was of: another, and the tablets are
    /// looked for again — one may have come since.
    static LAST: Cell<isize> = const { Cell::new(0) };
    /// What was asked for last ([`turn`]).
    static ASKED: Cell<bool> = const { Cell::new(false) };
    /// Whether the last message left the pen on the glass.
    static DRAWS: Cell<bool> = const { Cell::new(false) };
}

/// Has a pen's points laid by its tablet's own reports from here on, or no
/// more. Asked on the UI's thread, and again for nothing.
///
/// 🚨A STROKE IN HAND GOES ON AS IT BEGAN: the driver's words are where the
/// pen was some reports ago, and a line that went over to them would step
/// back. So it is no more once the pen is lifted.
pub(crate) fn turn(on: bool) {
    ASKED.set(on);
    if !DRAWS.get() {
        goes(on);
    }
}

/// Goes by the reports from here on, or no more.
///
/// Either way nothing heard till then is of any use: what still waited as it
/// was turned off would be the first heard as it is turned on again.
fn goes(on: bool) {
    DRAWS.set(false);
    if ON.swap(on, Ordering::AcqRel) != on {
        LAST.set(0);
        WAYS.take();
        SENT.1.lock().unwrap_or_else(PoisonError::into_inner).try_iter().for_each(drop);
        receiver::tell(receiver::WM_HEAR_OWN, WPARAM(usize::from(on)), LPARAM(0));
    }
}

/// Every tablet heard since the start, and what each is: whose a form found
/// is.
static TABLETS: Mutex<Vec<(isize, Make)>> = Mutex::new(Vec::new());

/// On the receiver's thread: the `tablets` heard from here on — and what a run
/// before found of their reports, sent.
pub(crate) fn hears(tablets: Vec<(isize, Make)>) {
    for Kept { make, id, long, form } in own_kept::kept() {
        for (device, _) in tablets.iter().filter(|tablet| tablet.1 == make) {
            let _ = SENT.0.try_send(Sent::Known(Line { device: *device, id, long }, form.clone()));
        }
    }
    let mut every = TABLETS.lock().unwrap_or_else(PoisonError::into_inner);
    every.retain(|(device, _)| tablets.iter().all(|tablet| tablet.0 != *device));
    every.extend(tablets);
}

/// On the receiver's thread: `device`'s `reports`, each `long`, heard at
/// `micros` (points_win.rs `now_micros`).
pub(crate) fn hear(device: isize, reports: &[u8], long: usize, micros: i64) {
    for bytes in reports.chunks_exact(long) {
        let _ = SENT.0.try_send(Sent::Report(device, Report { micros, bytes: bytes.to_vec() }));
    }
}

/// A pen message's `points`, the oldest first, laid by the reports of its
/// tablet: `on_glass` says of each whether the pen was on it, `view` is where
/// the screen's nought is in the view, and `device` the one that says them.
pub(crate) fn laid(points: Vec<Point>, on_glass: &[bool], view: (f64, f64), told: Told, device: isize) -> Vec<Point> {
    if told == Told::Landed && !ASKED.get() {
        // A stroke whose end nothing told was in hand as it was turned off.
        goes(false);
    }
    if !ON.load(Ordering::Acquire) {
        return points;
    }
    if LAST.replace(device) != device {
        receiver::tell(receiver::WM_HEAR_OWN, WPARAM(1), LPARAM(0));
    }
    let word = |(point, &down): (&Point, &bool)| Said {
        micros: point.micros,
        at: (point.x - view.0, point.y - view.1),
        pressure: point.pressure,
        down,
    };
    let words: Vec<Said> = points.iter().zip(on_glass).map(word).collect();
    let by = WAYS.with_borrow_mut(|ways| {
        for sent in SENT.1.lock().unwrap_or_else(PoisonError::into_inner).try_iter() {
            match sent {
                Sent::Report(device, report) => ways.report(device, report),
                Sent::Looked(line, found) => ways.looked(line, found),
                Sent::Known(line, form) => ways.known(line, form),
            }
        }
        let by = ways.message(&words, told);
        ways.to_learn().into_iter().for_each(|(line, heard)| look(line, heard));
        by
    });
    DRAWS.set(told != Told::Lifted && on_glass.last() == Some(&true));
    if !DRAWS.get() && !ASKED.get() {
        goes(false);
    }
    match (by, points.last()) {
        (Some(by), Some(newest)) => by.into_iter().map(|place| of(place, view, newest)).collect(),
        _ => points,
    }
}

/// Looks for the form of `line`'s reports, on a thread of its own that gives
/// way to every other: 🔬0.6 s of one, on the main PC.
fn look(line: Line, heard: std::collections::VecDeque<crate::own_reports::Heard>) {
    let looking = move || {
        // SAFETY: this thread's own rank.
        let _ = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_LOWEST) };
        let found = learn(&heard);
        let form = found.as_ref().ok().cloned();
        let _ = SENT.0.send(Sent::Looked(line, found));
        if let Some(form) = form {
            keep(line, form);
        }
    };
    let _ = std::thread::Builder::new().name("pen reports".to_owned()).spawn(looking);
}

/// Keeps the `form` found of `line`'s reports for the runs after.
fn keep(line: Line, form: Form) {
    let tablets = TABLETS.lock().unwrap_or_else(PoisonError::into_inner);
    let make = tablets.iter().find(|tablet| tablet.0 == line.device).map(|tablet| tablet.1);
    drop(tablets);
    if let Some(make) = make {
        own_kept::keep(Kept { make, id: line.id, long: line.long, form });
    }
}

/// The point `place` is, of a message whose `newest` point says the rest of
/// the pen: how it leans and turns.
pub(crate) fn of(place: Place, view: (f64, f64), newest: &Point) -> Point {
    Point {
        x: place.at.0 + view.0,
        y: place.at.1 + view.1,
        micros: place.micros,
        pressure: place.pressure,
        driven: newest.driven.map(|driven| Driven { pressure: place.pressure, place: None, ..driven }),
        asked: None,
        placed: Placed::ByReports,
        ..*newest
    }
}

/// The strokes heard of since it was turned on, and what became of the
/// reports ([`Counts`]) — on the UI's thread.
pub(crate) fn counts() -> (u64, Counts) {
    WAYS.with_borrow(Ways::counts)
}
