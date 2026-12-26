//! WINDOWS' PANNING FOR A TOUCHPAD IS OFF WHERE THERE IS NO TOUCHPAD (card
//! two-pen-strokes-in-one-stall-leave-a-thread, 2026-12-25).
//!
//! The embedder has Windows read a touchpad's two fingers for it: Direct
//! Manipulation, which it turns on for the view and leaves on
//! (direct_manipulation.cc). 🚨A window that is on loses the strokes drawn
//! as its thread stands: 🔬Surface Pro 11 (검증/서피스), a window of its own
//! that asked for `IDirectManipulationManager::Activate` and nothing else,
//! one stall of a second and five strokes in it — two came whole, one
//! without its moves, and two not at all, their press neither, a pen's and a
//! finger's alike; without that one call, or after its `Deactivate`, every
//! point of the five came. In the app it was a stroke missing, or a thread
//! from its press to its lift, wherever two were drawn before the UI's
//! thread was back.
//!
//! 🗣️유저 2026-12-25 (by 관제): not on at all on a machine without a
//! touchpad, and as the embedder has it on one with — till there is a pad
//! to see two fingers on. ⚠️So a laptop with one still loses them. On only
//! while the pad is touched was built, and its strokes are safe there too;
//! whether it is on in time for the pan's first pixels, nobody here has a
//! pad to say (branch keep/the-pad-turns-panning-on-1e7f58609d).
//!
//! 🚨NOT TURNED WHILE A PEN OR A FINGER IS ON THE GLASS, nor as one lifts.
//! 🔬The same window: turned off at a press, that stroke and every other in
//! the stall were gone; turned off as the pen came, over the glass yet, all
//! came. What a finger did waits behind its own first word, which is its
//! press: it is turned once the queue is empty ([`timer`]).
//!
//! ⛔The embedder's own manager is not reached for: being on is the window's,
//! and another manager's `Deactivate` turns it off (🔬the same window).

use std::cell::{Cell, RefCell};
use std::mem::ManuallyDrop;
use std::rc::Rc;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicIsize, Ordering};
use std::time::Duration;

use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::Graphics::DirectManipulation::{DirectManipulationManager, IDirectManipulationManager};
use windows::Win32::System::Com::{CLSCTX_INPROC_SERVER, CoCreateInstance};
use windows::Win32::UI::WindowsAndMessaging::{
    KillTimer, PostMessageW, RegisterWindowMessageW, SetTimer, WM_POINTERENTER, WM_POINTERUPDATE,
};
use windows::core::w;

use crate::receiver;

/// How long nothing is heard before it is turned, where a pen over the
/// glass did not turn it first: between two strokes of a finger's.
/// ⚠️Mine, not measured.
const QUIET_FOR: Duration = Duration::from_millis(100);

/// This timer's name among the view's (the embedder's own is 1).
pub(crate) const QUIET_TIMER: usize = 0x5155_5041; // "QUPA"

/// `POINTER_MESSAGE_FLAG_INCONTACT`, in a pointer message's high word.
pub(crate) const IN_CONTACT: usize = 0x0004;

/// Whether the machine has a touchpad, as the receiver last found.
static PADS: AtomicBool = AtomicBool::new(true);

/// The view, as a number a static can hold; 0 for none.
static VIEW: AtomicIsize = AtomicIsize::new(0);

/// What turns a window's panning on and off — Windows', or a test's own.
pub(crate) trait Pans {
    fn pan(&self, view: HWND, on: bool);
}

impl Pans for IDirectManipulationManager {
    fn pan(&self, view: HWND, on: bool) {
        // SAFETY: the view, on the thread that owns it. One refused leaves
        // the window as it was.
        let _ = unsafe { if on { self.Activate(view) } else { self.Deactivate(view) } };
    }
}

thread_local! {
    /// What turns it, on the view's thread. ⛔Never dropped as the thread
    /// ends: that is after the thread's COM (`CoUninitialize`, main.cpp),
    /// and it goes with the view ([`forget`]).
    static PANS: RefCell<Option<ManuallyDrop<Rc<dyn Pans>>>> = const { RefCell::new(None) };
    /// Whether the view's panning is on, as the embedder makes it.
    static ON: Cell<bool> = const { Cell::new(true) };
    /// Whether the last a pen or a finger said was from the glass.
    static DOWN: Cell<bool> = const { Cell::new(false) };
}

/// The message that tells the view a touchpad came or went, its number the
/// system's: the view is the embedder's, whose own `WM_APP` this may not
/// take.
pub(crate) fn told() -> u32 {
    static TOLD: OnceLock<u32> = OnceLock::new();
    // SAFETY: a name, for the session.
    *TOLD.get_or_init(|| unsafe { RegisterWindowMessageW(w!("AnicelTouchpads")) })
}

/// Has `view`'s panning on only where there is a touchpad from now on, on
/// the thread that owns it. The view is left as the embedder has it where
/// Windows hands no manager, or tells nothing of its touchpads.
pub(crate) fn watch(view: HWND) {
    // SAFETY: the view's thread, an apartment since the runner's `wWinMain`.
    let manager: windows::core::Result<IDirectManipulationManager> =
        unsafe { CoCreateInstance(&DirectManipulationManager, None, CLSCTX_INPROC_SERVER) };
    let Ok(manager) = manager else {
        return;
    };
    if receiver::ask(receiver::WM_SEE_PADS, WPARAM(0), LPARAM(0)) == 1 {
        watch_with(view, Rc::new(manager));
    }
}

/// Turned once the queue is empty, not here: the view may be watched from
/// the first message it ever had of a finger, and that is its press.
/// 🔬Surface (12-25): left till something was heard, the first two strokes
/// of a finger after the launch were lost to a stall yet — main.dart has it
/// watched as the window is shown.
pub(crate) fn watch_with(view: HWND, pans: Rc<dyn Pans>) {
    PANS.set(Some(ManuallyDrop::new(pans)));
    ON.set(true);
    DOWN.set(false);
    VIEW.store(view.0 as isize, Ordering::SeqCst);
    once_quiet(view);
}

/// Whether there is something to turn a view by.
#[cfg(test)]
pub(crate) fn watches() -> bool {
    PANS.with_borrow(Option::is_some)
}

#[cfg(test)]
pub(crate) fn has_a_pad() -> bool {
    PADS.load(Ordering::SeqCst)
}

/// The view is gone, and its timer with it.
pub(crate) fn forget() {
    if let Some(pans) = PANS.take() {
        VIEW.store(0, Ordering::SeqCst);
        drop(ManuallyDrop::into_inner(pans));
    }
}

/// The machine has a touchpad, or none: the receiver's, as it looks
/// ([`crate::raw::see_pads`]) — and the view is told where that is new.
pub(crate) fn pads(there: bool) {
    let new = PADS.swap(there, Ordering::SeqCst) != there;
    let view = VIEW.load(Ordering::SeqCst);
    if new && view != 0 {
        // SAFETY: a window of this process.
        let _ = unsafe { PostMessageW(Some(HWND(view as *mut _)), told(), WPARAM(0), LPARAM(0)) };
    }
}

/// A pen's or a finger's `message` to `view`, `w` its word. One over the
/// glass turns what is to be turned at once: its press is next.
pub(crate) fn heard(view: HWND, message: u32, w: WPARAM) {
    DOWN.set((w.0 >> 16) & IN_CONTACT != 0);
    if matches!(message, WM_POINTERENTER | WM_POINTERUPDATE) {
        settle(view);
    }
    once_quiet(view);
}

/// Turns what is to be turned once nothing has been heard for
/// [`QUIET_FOR`]; the timer starts over at each call.
pub(crate) fn once_quiet(view: HWND) {
    if PANS.with_borrow(Option::is_some) && ON.get() != PADS.load(Ordering::SeqCst) {
        // SAFETY: the view, on its thread; no callback.
        unsafe { SetTimer(Some(view), QUIET_TIMER, QUIET_FOR.as_millis() as u32, None) };
    }
}

/// A timer's message to `view`, `w` its word.
///
/// It comes only when nothing else waits: what a pen or a finger did as the
/// thread stood has been heard.
pub(crate) fn timer(view: HWND, w: WPARAM) {
    if w.0 != QUIET_TIMER {
        return;
    }
    settle(view);
    if !DOWN.get() {
        // SAFETY: the timer `once_quiet` set.
        let _ = unsafe { KillTimer(Some(view), QUIET_TIMER) };
    }
}

/// Turns the panning on where there is a touchpad and off where there is
/// none, unless it is so already or something is on the glass.
fn settle(view: HWND) {
    let on = PADS.load(Ordering::SeqCst);
    let pans = PANS.with_borrow(|pans| pans.as_deref().map(Rc::clone));
    let Some(pans) = pans else {
        return;
    };
    if DOWN.get() || ON.replace(on) == on {
        return;
    }
    // ⛔Nothing here is held as it is called: Windows may send the view a
    // message before it returns, and that is heard here too.
    pans.pan(view, on);
}
