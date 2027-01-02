//! Windows' reader of the points the OS saw (points.rs): the Flutter view's
//! window, subclassed, so its messages come here first — on the thread
//! that owns the window, before the embedder's own handler reads them.
//!
//! A pen's or a finger's `WM_POINTER…` carries one point, and the ones
//! Windows merged into it are its history (`GetPointerInfoHistory`, the
//! newest first, each with its own `PerformanceCount`), which the embedder
//! never asks (flutter_window.cc: `GetPointerInfo` alone). A mouse's
//! `WM_MOUSEMOVE` the same: the moves before it are `GetMouseMovePointsEx`'s,
//! at most 64, each with its own time in milliseconds — and every one while
//! the mouse is over the view, kept off the UI's thread (mouse_kept.rs).
//!
//! Each batch is handed where the embedder hands Flutter the message's
//! point: the message's screen pixels put in the view (`ScreenToClient`)
//! for a pointer, the message's own client pixels for the mouse. Each point
//! is where the device has it, finer than the pixel ([`Point::finer`]): a
//! pointer's by the digitizer's own units ([`Digitizer`]), a mouse's that is
//! a pen by the packet that put it there. A pen's
//! points and a mouse's take the tablet driver's reading of the packet at
//! each one's own place — its pressure, lean and twist — where a Wintab
//! context is open, by one law ([`wintab::readings_at`]).

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, PoisonError};

use windows::Win32::Foundation::{HANDLE, HWND, LPARAM, LRESULT, POINT, RECT, WPARAM};
use windows::Win32::Graphics::Gdi::{ClientToScreen, ScreenToClient};
use windows::Win32::System::Performance::{QueryPerformanceCounter, QueryPerformanceFrequency};
use windows::Win32::System::SystemInformation::GetTickCount;
use windows::Win32::UI::Input::KeyboardAndMouse::{
    GMMP_USE_DISPLAY_POINTS, GetMouseMovePointsEx, MOUSEMOVEPOINT,
};
use windows::Win32::UI::Input::Pointer::{
    GetPointerDeviceRects, GetPointerInfo, GetPointerInfoHistory, GetPointerPenInfoHistory,
    GetPointerType, POINTER_FLAG_INCONTACT, POINTER_INFO, POINTER_PEN_INFO,
};
use windows::Win32::UI::Shell::{DefSubclassProc, RemoveWindowSubclass, SetWindowSubclass};
use windows::Win32::UI::WindowsAndMessaging::{
    FindWindowExW, GetMessageExtraInfo, GetMessageTime, POINTER_INPUT_TYPE, PT_MOUSE, PT_PEN, PT_TOUCHPAD,
    WM_LBUTTONDBLCLK, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MBUTTONDBLCLK, WM_MBUTTONDOWN, WM_MBUTTONUP,
    WM_MOUSEMOVE, WM_NCDESTROY, WM_POINTERDOWN, WM_POINTERENTER, WM_POINTERLEAVE, WM_POINTERUP,
    WM_POINTERUPDATE, WM_RBUTTONDBLCLK, WM_RBUTTONDOWN, WM_RBUTTONUP, WM_TIMER, WM_XBUTTONDBLCLK,
    WM_XBUTTONDOWN, WM_XBUTTONUP,
};
use windows::core::w;

use crate::cursor_along;
use crate::mouse_kept::{self, Told, Turn};
use crate::points::{Batch, Kind, Lost, Point, a_pixel_apart, book};
use crate::{mouse_seen, own_reports, own_win, panning, wintab};

/// The mouse's name among the contacts: past every pointer id, which is
/// a word.
const MOUSE: u64 = u64::MAX;

/// This reader's name among the view's subclasses.
const SUBCLASS: usize = 0x5155_5054; // "QUPT"

/// A pen's pressure, as `POINTER_PEN_INFO` gives it, at its most.
const MOST_PRESSURE: f64 = 1024.0;

/// `POINTER_PEN_INFO.penMask`'s word that the pressure is given.
const PEN_MASK_PRESSURE: u32 = 0x1;

/// What `GetMessageExtraInfo` says of a mouse message Windows made of a
/// pen's or a finger's — which the embedder leaves to the pointer's own
/// (flutter_window.cc's `GetFlutterPointerDeviceKind`), and so does this.
const PEN_OR_TOUCH: isize = 0xFF51_5700;
const SIGNATURE: isize = 0xFFFF_FF00;

static STARTED: AtomicBool = AtomicBool::new(false);

/// The messages that press: a pen's or a finger's, and each of the mouse's
/// buttons — a double click's second press with them.
const PRESSES: [u32; 9] = [
    WM_POINTERDOWN,
    WM_LBUTTONDOWN,
    WM_LBUTTONDBLCLK,
    WM_RBUTTONDOWN,
    WM_RBUTTONDBLCLK,
    WM_MBUTTONDOWN,
    WM_MBUTTONDBLCLK,
    WM_XBUTTONDOWN,
    WM_XBUTTONDBLCLK,
];

/// The mouse's messages a datum is made of: its moves, and its buttons.
const MOUSE_MESSAGES: [u32; 13] = [
    WM_MOUSEMOVE,
    WM_LBUTTONDOWN,
    WM_LBUTTONDBLCLK,
    WM_LBUTTONUP,
    WM_RBUTTONDOWN,
    WM_RBUTTONDBLCLK,
    WM_RBUTTONUP,
    WM_MBUTTONDOWN,
    WM_MBUTTONDBLCLK,
    WM_MBUTTONUP,
    WM_XBUTTONDOWN,
    WM_XBUTTONDBLCLK,
    WM_XBUTTONUP,
];

/// How many moves `GetMouseMovePointsEx` keeps, the most it hands.
const MOUSE_HISTORY: i32 = 64;

/// A mouse move as `GetMouseMovePointsEx` keeps it: where, in screen
/// pixels, and when, on the message clock (milliseconds, which wraps).
pub(crate) type Move = (i32, i32, u32);

/// The mouse's newest move written — where the next move's history stops.
static MOUSE_WRITTEN: Mutex<Option<Move>> = Mutex::new(None);

/// Nothing written yet, as before the first mouse message of all — for a
/// test, whatever the tests before it in the process wrote.
#[cfg(test)]
pub(crate) fn forget_written() {
    *MOUSE_WRITTEN.lock().unwrap_or_else(PoisonError::into_inner) = None;
    *TOLD_AS_A_POINTER.lock().unwrap_or_else(PoisonError::into_inner) = None;
}

/// Subclasses the Flutter view of the app's window: true from then on.
/// False where there is no window shown yet, or this is not the thread
/// that owns it (the embedder runs Dart there — its platform and UI
/// threads are one by default since Flutter 3.32, and the Runner keeps the
/// default).
pub(crate) fn start() -> bool {
    if STARTED.load(Ordering::Acquire) {
        return true;
    }
    let Some(window) = display::app_window() else {
        return false;
    };
    // SAFETY: the app's window, asked for its child of Flutter's class.
    let Ok(view) = (unsafe { FindWindowExW(Some(window), None, w!("FLUTTERVIEW"), None) }) else {
        return false;
    };
    // SAFETY: the view lives till WM_NCDESTROY, where the subclass goes.
    let installed = unsafe { SetWindowSubclass(view, Some(heard), SUBCLASS, 0) }.as_bool();
    if installed {
        mouse_seen::watch(view);
        panning::watch(view);
        cursor_along::watch();
    }
    STARTED.store(installed, Ordering::Release);
    installed
}

unsafe extern "system" fn heard(
    view: HWND,
    message: u32,
    w: WPARAM,
    l: LPARAM,
    _: usize,
    _: usize,
) -> LRESULT {
    if !hear(view, message, w, l) {
        return LRESULT(0);
    }
    // SAFETY: the message as it came, on to the embedder's handler.
    unsafe { DefSubclassProc(view, message, w, l) }
}

/// What the view's `message` writes in the book — the tablet driver's
/// queue drained first where it presses ([`wintab::drain`]) —, what it
/// says to the touchpad's panning (panning.rs), and the cursor put where a
/// pen is (cursor_along.rs). Whether it is anybody else's: not where it is
/// what putting the cursor says.
pub(crate) fn hear(view: HWND, message: u32, w: WPARAM, l: LPARAM) -> bool {
    hear_of(view, message, w, l, pointer_type(message, w))
}

/// Whether the mouse's `message` is the cursor's, put along with a pen: its
/// move, at that place, with no mark of a pen's — as the mouse's own, or as a
/// pointer's where a tablet driver made the mouse one ([`hear_of`]).
fn a_cursor_put(view: HWND, message: u32, l: LPARAM, kind: Option<POINTER_INPUT_TYPE>) -> bool {
    let at = match message {
        // SAFETY: asked while the message is handled, as the doc requires.
        WM_MOUSEMOVE if unsafe { GetMessageExtraInfo() }.0 & SIGNATURE != PEN_OR_TOUCH => {
            let (x, y, _) = message_move(view, l);
            (x, y)
        }
        WM_POINTERUPDATE if kind == Some(PT_MOUSE) => (of(l).x, of(l).y),
        _ => return false,
    };
    cursor_along::put_here(at)
}

/// [`hear`], a pointer's `message` being of `kind` ([`pointer_type`]).
///
/// 🚨THE MOUSE HAS ONE TELLING, WHICHEVER MESSAGE IT COMES BY (card
/// a-stroke-tangles-in-a-stall-once-the-tablet-driver-made-the-mouse-a-
/// pointer, 2026-12-25). A Wintab driver's DLL may turn the process's mouse
/// into a pointer (EnableMouseInPointer), and it stays so. Each move comes
/// twice from then on: as the pointer's message, and as the mouse's own,
/// which DefWindowProc makes of it — and the embedder hands Flutter both as
/// one mouse's. ↩️Each wrote the moves since the last of its own kind, the
/// pointer's off its history and the mouse's off what was kept: a stroke
/// went the way, back to where it began, and the way again (🔬검증/서피스
/// 12-25, SuperDisplay's: 207–921 px of a stood stroke off its way, 117–3310
/// of a figure of eight at 1 kHz with no stand). The pointer's is read as
/// the mouse's own now, and the message after it at its place says the same
/// point over.
pub(crate) fn hear_of(view: HWND, message: u32, w: WPARAM, l: LPARAM, kind: Option<POINTER_INPUT_TYPE>) -> bool {
    if a_cursor_put(view, message, l, kind) {
        return false;
    }
    let by_hand = kind.is_some_and(|kind| kind != PT_MOUSE && kind != PT_TOUCHPAD);
    if by_hand {
        panning::heard(view, message, w);
    }
    let own = if kind == Some(PT_MOUSE) { the_mouse_s_own(view, message, l) } else { None };
    let as_a_pointer = own.is_some();
    let (message, w, l) = own.unwrap_or((message, w, l));
    if PRESSES.contains(&message) {
        wintab::drain();
    }
    // SAFETY: asked while the message is handled, as the doc requires.
    let pen = unsafe { GetMessageExtraInfo() }.0 & SIGNATURE == PEN_OR_TOUCH;
    if !as_a_pointer && !pen && MOUSE_MESSAGES.contains(&message) && again(l) {
        return true;
    }
    match mouse_kept::told_by(message, w, pen || by_hand) {
        Some(Turn::Pressed) => mouse_kept::press(message_move(view, l)),
        Some(Turn::Followed) => mouse_kept::let_go(),
        // SAFETY: asked while the message is handled.
        Some(Turn::Left) => mouse_kept::leave(view, unsafe { GetMessageTime() } as u32),
        Some(Turn::Gone) => {
            mouse_seen::unwatch();
            mouse_kept::release();
        }
        None => {}
    }
    match message {
        WM_POINTERDOWN | WM_POINTERUPDATE | WM_POINTERUP => pointer(view, message, w, l),
        WM_MOUSEMOVE if !pen => mouse(view, l),
        _ if MOUSE_MESSAGES.contains(&message) && !pen => button(l),
        WM_TIMER => panning::timer(view, w),
        WM_NCDESTROY => {
            panning::forget();
            cursor_along::watch_with(None);
            // SAFETY: this subclass, on the window it was set on.
            let _ = unsafe { RemoveWindowSubclass(view, Some(heard), SUBCLASS) };
            STARTED.store(false, Ordering::Release);
        }
        _ if message == panning::told() => panning::once_quiet(view),
        _ => {}
    }
    if as_a_pointer {
        *TOLD_AS_A_POINTER.lock().unwrap_or_else(PoisonError::into_inner) = book().newest(Kind::Mouse);
    }
    if kind == Some(PT_PEN) {
        let at = of(l);
        cursor_along::heard(message, w, (at.x, at.y));
    }
    true
}

/// What the mouse's message as a pointer wrote last — till the next of
/// them: what its own message after it tells again ([`again`]).
static TOLD_AS_A_POINTER: Mutex<Option<Batch>> = Mutex::new(None);

/// The message the mouse's own would be, of its `message` as a pointer,
/// which carries its place on the screen: a move, or its first button going
/// down or its last up. Which button is none's to ask here.
fn the_mouse_s_own(view: HWND, message: u32, l: LPARAM) -> Option<(u32, WPARAM, LPARAM)> {
    let (own, held) = match message {
        WM_POINTERDOWN => (WM_LBUTTONDOWN, 1),
        WM_POINTERUP => (WM_LBUTTONUP, 0),
        WM_POINTERUPDATE => (WM_MOUSEMOVE, 0),
        _ => return None,
    };
    let at = in_view(view, of(l));
    let at = LPARAM(((at.y as u16 as isize) << 16) | at.x as u16 as isize);
    Some((own, WPARAM(held), at))
}

/// Whether the mouse's message at `l` is one told as a pointer's already,
/// at the same place: then it writes the same point over, its own datum's —
/// at the time it had, for the moves after it may be made before now — and
/// says nothing of the mouse.
fn again(l: LPARAM) -> bool {
    let told = TOLD_AS_A_POINTER.lock().unwrap_or_else(PoisonError::into_inner);
    let at = of(l);
    let Some(told) = told.as_ref().filter(|told| told.handed == (f64::from(at.x), f64::from(at.y))) else {
        return false;
    };
    let points = told.points.last().copied().into_iter().collect();
    book().write(Batch { told: now_micros(), points, ..told.clone() });
    true
}

/// The message's own point, as `l` carries it: signed words.
fn of(l: LPARAM) -> POINT {
    POINT { x: i32::from(l.0 as u16 as i16), y: i32::from((l.0 >> 16) as u16 as i16) }
}

/// The move a mouse message at `l` stands for: its point on the screen, at
/// its millisecond.
fn message_move(view: HWND, l: LPARAM) -> Move {
    let mut screen = of(l);
    // SAFETY: a window this subclass is on, and a local.
    let _ = unsafe { ClientToScreen(view, &mut screen) };
    // SAFETY: asked while the message is handled.
    let time = unsafe { GetMessageTime() } as u32;
    (screen.x, screen.y, time)
}

/// The history Windows keeps of the mouse's move `at` — asked a pixel round
/// it where it is not found at its own ([`history_near`]) —, the newest
/// first, and how many it found, or its refusal. The system's, asked from
/// any thread (mouse_kept.rs).
pub(crate) fn mouse_history(at: Move) -> (Vec<Move>, i32) {
    let mut moves = [MOUSEMOVEPOINT::default(); MOUSE_HISTORY as usize];
    let size = size_of::<MOUSEMOVEPOINT>() as u32;
    let found = history_near(at, |(x, y, time)| {
        let asked = MOUSEMOVEPOINT { x: x & 0xFFFF, y: y & 0xFFFF, time, dwExtraInfo: 0 };
        // SAFETY: the move asked and a buffer of 64.
        unsafe { GetMouseMovePointsEx(size, &asked, &mut moves, GMMP_USE_DISPLAY_POINTS) }
    });
    let history = moves[..found.max(0) as usize].iter().map(|at| (signed(at.x), signed(at.y), at.time));
    (history.collect(), found)
}

/// `screen` put in `view`.
fn in_view(view: HWND, screen: POINT) -> POINT {
    let mut client = screen;
    // SAFETY: a window this subclass is on, and a local.
    let _ = unsafe { ScreenToClient(view, &mut client) };
    client
}

/// Now, in the microseconds of the clock the embedder stamps its pointer
/// data by: `std::chrono::high_resolution_clock`, which MSVC reads off the
/// performance counter (flutter_windows_view.cc).
pub(crate) fn now_micros() -> i64 {
    let mut count = 0;
    // SAFETY: a local to write.
    let _ = unsafe { QueryPerformanceCounter(&mut count) };
    micros_of(count as u64)
}

/// When a message made at `time` on the message clock was made, on the
/// clock the points are stamped by ([`now_micros`]): now, less how long ago
/// that was on the message clock — which steps 15.6 ms.
pub(crate) fn made_at(time: u32) -> i64 {
    // SAFETY: takes nothing.
    let ticks = unsafe { GetTickCount() };
    now_micros() - i64::from(ticks.wrapping_sub(time)) * 1000
}

/// A performance count in microseconds.
fn micros_of(count: u64) -> i64 {
    let mut frequency = 0;
    // SAFETY: a local to write.
    let _ = unsafe { QueryPerformanceFrequency(&mut frequency) };
    (count as i128 * 1_000_000 / i128::from(frequency.max(1))) as i64
}

/// What a pointer's `message` is of — none where it is no pointer's. One
/// the OS says nothing of is taken for a pen's, whose own points are read
/// of it.
fn pointer_type(message: u32, w: WPARAM) -> Option<POINTER_INPUT_TYPE> {
    if !matches!(
        message,
        WM_POINTERENTER | WM_POINTERDOWN | WM_POINTERUPDATE | WM_POINTERUP | WM_POINTERLEAVE
    ) {
        return None;
    }
    let mut kind = POINTER_INPUT_TYPE::default();
    // SAFETY: a local to write; asked while the message is handled.
    let told = unsafe { GetPointerType((w.0 & 0xFFFF) as u32, &mut kind) }.is_ok();
    Some(if told { kind } else { PT_PEN })
}

/// A pointer message's points: its history, the oldest first
/// ([`points_of`]) — a pen's by its tablet's own reports, where those are
/// turned to (own_win.rs).
fn pointer(view: HWND, message: u32, w: WPARAM, l: LPARAM) {
    let (id, heard) = ((w.0 & 0xFFFF) as u32, now_micros());
    let mut info = POINTER_INFO::default();
    // SAFETY: the message's pointer, asked while the message is handled.
    if unsafe { GetPointerInfo(id, &mut info) }.is_err() {
        // ↩️Gone without a word till 12-25: a line the OS saw, and nothing
        // that told of it.
        return book().lose(Lost::Unread);
    }
    // All the OS keeps: the book cuts a batch, and counts it (`Book::write`).
    let mut count = info.historyCount.max(1);
    let mut history = vec![POINTER_INFO::default(); count as usize];
    let mut unread = false;
    // SAFETY: room for `count` entries.
    if unsafe { GetPointerInfoHistory(id, &mut count, Some(history.as_mut_ptr())) }.is_err() {
        unread = info.historyCount > 1;
        history = vec![info];
        count = 1;
    }
    history.truncate(count as usize);
    let mut pens = vec![POINTER_PEN_INFO::default(); history.len()];
    let mut pen_count = history.len() as u32;
    let pen = info.pointerType == PT_PEN
        // SAFETY: room for `pen_count` entries.
        && unsafe { GetPointerPenInfoHistory(id, &mut pen_count, Some(pens.as_mut_ptr())) }.is_ok()
        && pen_count as usize == history.len();
    // A message's points are one device's.
    let digitizer = Digitizer::of(info.sourceDevice);
    let mut points = points_of(view, &history, pen.then_some(pens.as_slice()), digitizer);
    if pen {
        let nought = in_view(view, POINT::default());
        let told = match message {
            WM_POINTERDOWN => own_reports::Told::Landed,
            WM_POINTERUP => own_reports::Told::Lifted,
            _ => own_reports::Told::Went,
        };
        let on_glass: Vec<bool> =
            history.iter().rev().map(|entry| entry.pointerFlags.contains(POINTER_FLAG_INCONTACT)).collect();
        let nought = (f64::from(nought.x), f64::from(nought.y));
        points = own_win::laid(points, &on_glass, nought, told, info.sourceDevice.0 as isize);
    }
    let handed = in_view(view, of(l));
    let handed = (f64::from(handed.x), f64::from(handed.y));
    let mut book = book();
    if unread {
        book.lose(Lost::Unread);
    }
    if let Some(late) = late_by(&info, heard) {
        book.heard(late);
    }
    let kind = Kind::of_windows_pointer(info.pointerType.0);
    book.write(Batch { contact: u64::from(id), kind, handed, told: now_micros(), points });
}

/// How long after its driver's stamp the message of `info` was `heard` —
/// where it is a pen's, on its tablet, and stamped ([`Book::heard`]).
///
/// [`Book::heard`]: crate::points::Book::heard
pub(crate) fn late_by(info: &POINTER_INFO, heard: i64) -> Option<i64> {
    let drawn = info.pointerType == PT_PEN && info.pointerFlags.contains(POINTER_FLAG_INCONTACT);
    (drawn && info.PerformanceCount != 0).then(|| heard - micros_of(info.PerformanceCount))
}

/// A pointer message's `history`, the newest first, as its points, the
/// oldest first: each where `digitizer` has it, with the pen's `readings` where it is a pen that gave
/// them, and each a pen's with the tablet driver's reading of the packet at
/// its own place where a Wintab context is open ([`wintab::readings_at`])
/// — as a mouse's are ([`mouse`]).
///
/// 🚨PAIRED AT ITS OWN POINT, AS A MOUSE'S IS (H61, 2026-11-18): a pen the OS
/// reads (Windows Ink on) took the pressure of the driver's NEWEST packet as
/// the app read each of its points, and so did every point of a message the
/// busy thread merged — the stroke's pressure went in steps.
/// ⛔Not a finger's: the driver's packets are the pen's.
pub(crate) fn points_of(
    view: HWND,
    history: &[POINTER_INFO],
    readings: Option<&[POINTER_PEN_INFO]>,
    digitizer: Option<Digitizer>,
) -> Vec<Point> {
    let now = now_micros();
    let moves: Vec<Move> = history
        .iter()
        .filter(|entry| entry.pointerType == PT_PEN)
        .map(|entry| (entry.ptPixelLocation.x, entry.ptPixelLocation.y, entry.dwTime))
        .collect();
    // SAFETY: asked while the message is handled.
    let driven = wintab::readings_at(unsafe { GetMessageTime() } as u32, &moves);
    // The pen's, the oldest first, as the points are made.
    let mut pens = driven.into_iter().zip(moves).rev();
    history
        .iter()
        .enumerate()
        .rev()
        .map(|(at, entry)| {
            let place = in_view(view, entry.ptPixelLocation);
            let micros = if entry.PerformanceCount == 0 {
                now - since_message(entry.dwTime)
            } else {
                micros_of(entry.PerformanceCount)
            };
            let point = Point::at(f64::from(place.x), f64::from(place.y), micros);
            let pixel = (entry.ptPixelLocation.x, entry.ptPixelLocation.y);
            let finer = digitizer.map(|on| on.place_of(entry.ptHimetricLocation));
            let point = point.finer(pixel, finer);
            let point = readings.map_or(point, |readings| read(point, &readings[at]));
            match (entry.pointerType == PT_PEN).then(|| pens.next()).flatten() {
                Some((driven, asked)) => Point { asked: Some(asked), ..point }.driven_by(driven),
                None => point,
            }
        })
        .collect()
}

/// A digitizer as Windows lays it on the screen: its range, in hundredths
/// of a millimetre, and the screen's pixels that range is.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Digitizer {
    pub(crate) range: RECT,
    pub(crate) screen: RECT,
}

impl Digitizer {
    /// The one a pointer's points are from — none where Windows tells no
    /// range of it.
    fn of(device: HANDLE) -> Option<Self> {
        let (mut range, mut screen) = (RECT::default(), RECT::default());
        // SAFETY: a device a message named, and two locals.
        unsafe { GetPointerDeviceRects(device, &mut range, &mut screen) }.ok()?;
        Some(Self { range, screen })
    }

    /// Where `at`, in its hundredths of a millimetre, is on the screen — no
    /// place, where Windows says no range ([`Point::finer`] takes none).
    pub(crate) fn place_of(&self, at: POINT) -> (f64, f64) {
        let along = |at: i32, from: (i32, i32), to: (i32, i32)| {
            let part = f64::from(at - from.0) / f64::from(from.1 - from.0);
            f64::from(to.0) + part * f64::from(to.1 - to.0)
        };
        let (range, screen) = (self.range, self.screen);
        (
            along(at.x, (range.left, range.right), (screen.left, screen.right)),
            along(at.y, (range.top, range.bottom), (screen.top, screen.bottom)),
        )
    }
}

/// `point` with the pressure the pen's `reading` gives — the one reading
/// the embedder hands Flutter of a pen (its tilt it drops, and the app
/// reads the lean off the pen's HID report: raw.rs).
fn read(mut point: Point, reading: &POINTER_PEN_INFO) -> Point {
    if reading.penMask & PEN_MASK_PRESSURE != 0 {
        point.pressure = f64::from(reading.pressure) / MOST_PRESSURE;
    }
    point
}

/// How long before the message being handled a message's `time` was, in
/// microseconds — both on the message clock, which wraps.
fn since_message(time: u32) -> i64 {
    // SAFETY: asked while the message is handled.
    let handled = unsafe { GetMessageTime() } as u32;
    i64::from(handled.wrapping_sub(time)) * 1000
}

/// A mouse move's points: the moves since the newest written — taken from
/// what was kept off the UI's thread while the mouse is over the view, else
/// from the OS's 64 (mouse_kept.rs `history_of`) —, the oldest first, each
/// at the time it was heard where it was kept, else timed back from now by
/// its milliseconds — and each with the tablet driver's reading of the
/// packet at its place where a Wintab context is open
/// ([`wintab::readings_at`]).
///
/// 🚨PAIRED HERE, AT THE MOVE'S OWN POINT: a pen the OS hands over as a
/// mouse (Windows Ink off) carries no pressure, and the driver's packet the
/// app read at the event was the NEWEST — after a stall, one taken long
/// after the move (pen-points-are-taken-off-the-ui-thread).
/// ↩️Paired by the move's own milliseconds till H61 (11-18): the message
/// clock steps 15.6 ms, and a step's moves took one packet
/// ([`wintab::Heard::along`]).
pub(crate) fn mouse(view: HWND, l: LPARAM) {
    let client = of(l);
    let own = message_move(view, l);
    let time = own.2;
    let (history, heard, found) = match mouse_kept::history_of(own) {
        Told::Kept(taken) => {
            let (history, heard): (Vec<Move>, Vec<i64>) = taken.into_iter().unzip();
            (history, heard, None)
        }
        Told::Read(history, found) => (history, Vec::new(), Some(found)),
    };
    let mut written = MOUSE_WRITTEN.lock().unwrap_or_else(PoisonError::into_inner);
    let now = now_micros();
    let (lost, moves) = hand_on(own, &history, found, &mut written);
    // A move kept is at the time it was heard (mouse_kept.rs `Kept::hear`);
    // one read here is timed back from now by its milliseconds.
    let micros = |nth: usize, at_time: u32| match heard.get(nth) {
        Some(&heard) => heard,
        None => now - i64::from(time.wrapping_sub(at_time)) * 1000,
    };
    let readings = wintab::readings_at(time, &moves);
    let points = moves
        .iter()
        .zip(readings)
        .enumerate()
        .rev()
        .map(|(nth, (&(x, y, at_time), driven))| {
            let at = in_view(view, POINT { x, y });
            Point {
                asked: Some((x, y, at_time)),
                ..Point::at(f64::from(at.x), f64::from(at.y), micros(nth, at_time))
            }
            .driven_by(driven)
        })
        .collect();
    let handed = (f64::from(client.x), f64::from(client.y));
    let mut book = book();
    if let Some(why) = lost {
        book.lose(why);
    }
    book.write(Batch { contact: MOUSE, kind: Kind::Mouse, handed, told: now_micros(), points });
}

/// Writes a mouse button's message, which says nowhere the mouse has been:
/// its datum has a batch of its own as every other has, and takes none that
/// ends where it is ([`crate::points::Book::take`]).
fn button(l: LPARAM) {
    let at = of(l);
    let handed = (f64::from(at.x), f64::from(at.y));
    let batch = Batch { contact: MOUSE, kind: Kind::Mouse, handed, told: now_micros(), points: Vec::new() };
    book().write(batch);
}

/// What a mouse message at `own`, told `history` (`found` as
/// [`handed_on`] takes it), writes past `written`: what it lost — the
/// history's, counted before the moves it hands on are cut from it
/// ([`mouse_lost`]) —, the moves it hands on, the newest first, and the
/// move written from then on: the newest of them.
///
/// 🚨THE MOVE WRITTEN IS THE HISTORY'S, NOT THE MESSAGE'S (🐞검증/서피스
/// 2026-12-03, card every-path-takes-every-point-the-os-saw): a message
/// can tell its move at another millisecond than the history keeps it.
/// Written at the message's millisecond, the next cut went past the
/// history's own move of it, by time, into the moves before it the stroke
/// had already been through, and drew them again: a hook back. 🔬Surface
/// Pro 11, a synthetic cursor moved twice a step (SetCursorPos, then
/// mouse_event) under a UI kept busy: every stroke of four hooked back at
/// its first bend, and two strokes of 105 steps counted 47 messages whose
/// history was unread at their millisecond; moved once a step (SendInput),
/// none hooked and 1–2 were unread. With the UI idle, neither hooked.
/// ↩️The message's own move was written (I-110).
pub(crate) fn hand_on(
    own: Move,
    history: &[Move],
    found: Option<i32>,
    written: &mut Option<Move>,
) -> (Option<Lost>, Vec<Move>) {
    let lost = found.and_then(|found| mouse_lost(history, found, *written));
    let moves = handed_on(own, history, found, *written);
    *written = moves.first().copied();
    (lost, moves)
}

/// What a mouse message lost before the book ([`Lost`]): its `history` —
/// the `found` moves `GetMouseMovePointsEx` handed back from the one asked,
/// or its refusal — after `written`. The history ran past the move written
/// where every move found is newer than it: the moves between went, or
/// none was read. Nothing where nothing was written yet: the first move of
/// all has nothing before it to lose.
///
/// 🚨EVERY MOVE FOUND NEWER, HOWEVER MANY WERE FOUND (11-19, 관제 —
/// card pen-points-are-taken-off-the-ui-thread): the OS hands back the
/// moves from the one asked to the oldest it keeps, so fewer than its 64
/// are found where moves came after the one asked — not where it keeps
/// fewer. 🔬Surface Pro 11, 7 kHz: 67–73% of the reads at the cursor
/// found 62–63, and a read 218 ms after the one before found 63, every
/// one newer — some 1,800 moves gone, none counted.
/// ↩️Counted at 64 found alone till then (be2ef07bb, 11-17 — the history
/// taken to keep fewer only till it fills), off the moves a message hands
/// on. Counted off the history now: those are the message's own move alone
/// where none is newer, and one found would be one handed on.
pub(crate) fn mouse_lost(history: &[Move], found: i32, written: Option<Move>) -> Option<Lost> {
    written?;
    match found {
        ..0 => Some(Lost::Unread),
        _ if !history.is_empty() && newer_than(history, written).len() == history.len() => Some(Lost::Full),
        _ => None,
    }
}

/// 🚨THE MOVES A MOUSE MESSAGE HANDS ON (I-110 · F-600): `history` — the
/// newest first, the message's `own` move the first of it — down to the
/// move `written` last, and none older than it. `own` alone where nothing
/// was written yet, where the mouse stood, or where the history keeps none.
///
/// ↩️Cut at the move written alone (H56), a history that does not keep it
/// — a move Windows makes as the window under the cursor changes or a
/// key goes, and the first move of all — went by whole: 64 moves with no
/// bound in time. 🔬Surface Pro 11, a lasso drawn with a mouse and held
/// with Alt or Shift: its shape reached two points off the canvas where
/// the cursor had rested seconds before, and the lasso's fill painted
/// them (캔버스 베이스, 11-16). A stroke takes its points the same way.
///
/// A move of the millisecond `written` was in is newer where it comes
/// before it: a mouse that reports faster than that keeps several there.
/// The move written is met where it is [`told_alike`].
pub(crate) fn moves_since(own: Move, history: &[Move], written: Option<Move>) -> Vec<Move> {
    let moves = newer_than(history, written);
    if moves.is_empty() { vec![own] } else { moves.to_vec() }
}

/// The moves a mouse message hands on: its `history` cut as
/// [`moves_since`] cuts it — `found` moves read of the OS's — or, `found`
/// None, the moves it took of what was kept since the press
/// (mouse_kept.rs `Kept::take_through`), the newest first and its `own`
/// move the first of them, cut the same, and every one where nothing was
/// written yet: kept from the press on, they go back no further than it,
/// where a history read goes back its 64 moves with no bound in time.
///
/// 🔬Surface Pro 11, 11-19: cut as a history, the first message of all
/// handed on its own move alone and the moves kept before it went — 3 test
/// runs in 60 at release, where the kept-moves test was the first to write
/// a mouse message. ⚠️Not seen in the app: the reader starts at the first
/// datum Flutter hears, and its first message is a drag's only where no
/// hover came between.
pub(crate) fn handed_on(own: Move, history: &[Move], found: Option<i32>, written: Option<Move>) -> Vec<Move> {
    match (found, written) {
        (None, None) => history.to_vec(),
        _ => moves_since(own, history, written),
    }
}

/// The moves of `history` — the newest first — newer than `last`: down to
/// it, and none older; none where nothing is `last`. What a message hands
/// on past the move written ([`moves_since`]), and what is kept past the
/// move kept last (mouse_kept.rs `Kept::hear`).
pub(crate) fn newer_than(history: &[Move], last: Option<Move>) -> &[Move] {
    let newer = |at: &&Move| {
        last.is_some_and(|last| !told_alike(**at, last) && at.2.wrapping_sub(last.2) as i32 >= 0)
    };
    &history[..history.iter().take_while(newer).count()]
}

/// 🚨ONE MOVE, TOLD TWICE, IS ONE MOVE (H61, 2026-11-18): a pen the OS hands
/// over as a mouse (Windows Ink off) moves the cursor to a place finer than
/// a pixel, and the message's point and the history's are each that place
/// rounded its own way — the same move, a pixel apart. Met as two moves, a
/// history was cut at no move written: every move of the written one's
/// millisecond went on again, and the stroke went back over its last 15 ms
/// and drew it twice (유저 「정기적으로 일정구간에서 스트로크가 2개
/// 겹쳐지는거같은데」). And the history asked at the message's own point was
/// not found at all where the two rounded apart.
///
/// 🔬Main PC, a pen as a mouse, one stroke of 602 messages (k-h61, 11-18):
/// the history found 185 times, the move written in it at 0 px 79 times and
/// at 1 px 106 — never farther; 417 not found. The stroke drawn: 95 of its
/// 406 points went back over a point drawn already.
///
/// Two moves are told alike where they are of one millisecond and
/// [`a_pixel_apart`].
pub(crate) fn told_alike(a: Move, b: Move) -> bool {
    a.2 == b.2 && a_pixel_apart((a.0, a.1), (b.0, b.1))
}

/// `at`'s place and the places a pixel from it ([`a_pixel_apart`]), at its
/// millisecond — its own first.
pub(crate) fn around((x, y, time): Move) -> impl Iterator<Item = Move> {
    const STEPS: [i32; 3] = [0, 1, -1];
    STEPS.into_iter().flat_map(move |dy| STEPS.into_iter().map(move |dx| (x + dx, y + dy, time)))
}

/// The history `ask` keeps of `own`, asked at each place [`around`] it till
/// one is found — at its millisecond, then at none: the newest move kept
/// there, as the receiver reads the cursor's (mouse_kept.rs `read`) —: how
/// many moves it handed, or its refusal of the last.
///
/// 🚨AT NO MILLISECOND WHERE ITS OWN FINDS NOTHING (🐞검증/서피스
/// 2026-12-03, [`hand_on`]): a move told at another millisecond than the
/// history keeps it was refused at its own, and its message handed on its
/// own move alone — the moves since the one written went by. Its place is
/// the cursor's all the same. ↩️Its millisecond alone was asked (H61).
pub(crate) fn history_near(own: Move, mut ask: impl FnMut(Move) -> i32) -> i32 {
    let (x, y, _) = own;
    let mut found = -1;
    for place in around(own).chain(around((x, y, 0))) {
        found = ask(place);
        if found > 0 {
            break;
        }
    }
    found
}

/// A display point `GetMouseMovePointsEx` gives, as the screen's signed
/// coordinate: a screen left of or above the main one wraps past 32767.
fn signed(word: i32) -> i32 {
    if word > 32767 { word - 65536 } else { word }
}
