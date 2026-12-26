//! Windows' panning for a touchpad, off where there is none (panning.rs).
//! What a window that is on does to a stroke is the Surface's to count (card
//! two-pen-strokes-in-one-stall-leave-a-thread): here, when it is turned.

use std::cell::RefCell;
use std::rc::Rc;
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
use windows::Win32::Graphics::DirectManipulation::{DirectManipulationManager, IDirectManipulationManager};
use windows::Win32::System::Com::{
    CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, CoUninitialize,
};
use windows::Win32::UI::Controls::{POINTER_DEVICE_INFO, POINTER_DEVICE_TYPE_TOUCH_PAD};
use windows::Win32::UI::Input::Pointer::GetPointerDevices;
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DestroyWindow, HWND_MESSAGE, MSG, PM_REMOVE, PeekMessageW, WM_INPUT_DEVICE_CHANGE, WM_POINTERDOWN,
    WM_POINTERENTER, WM_POINTERLEAVE, WM_POINTERUP, WM_POINTERUPDATE, WM_TIMER,
};
use windows::core::w;

use crate::panning::{self, Pans, QUIET_TIMER};
use crate::receiver;

const NOTHING: [bool; 0] = [];

/// What a view's panning was turned to, in order.
#[derive(Default)]
pub(super) struct Turned(RefCell<Vec<bool>>);

impl Pans for Turned {
    fn pan(&self, _: HWND, on: bool) {
        self.0.borrow_mut().push(on);
    }
}

impl Turned {
    pub(super) fn taken(&self) -> Vec<bool> {
        self.0.take()
    }
}

/// Whether there is a pad, and the view that is told, are the process's.
pub(super) fn one_at_a_time() -> MutexGuard<'static, ()> {
    static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());
    ONE_AT_A_TIME.lock().unwrap_or_else(PoisonError::into_inner)
}

/// A window of this thread's, seen by nobody.
struct Unseen(HWND);

impl Unseen {
    fn new() -> Self {
        let parent = Some(HWND_MESSAGE);
        // SAFETY: a system class, under no window of the screen's.
        let window = unsafe {
            CreateWindowExW(Default::default(), w!("STATIC"), None, Default::default(), 0, 0, 0, 0, parent, None, None, None)
        };
        Self(window.expect("a window"))
    }

    /// The `message` to it, waited for till `long` is over.
    fn next(&self, message: u32, long: Duration) -> Option<WPARAM> {
        let by = Instant::now() + long;
        let mut heard = MSG::default();
        while Instant::now() < by {
            // SAFETY: this thread's window, and a local.
            if unsafe { PeekMessageW(&mut heard, Some(self.0), message, message, PM_REMOVE) }.as_bool() {
                return Some(heard.wParam);
            }
            std::thread::sleep(Duration::from_millis(5));
        }
        None
    }

    /// Its timer's next message, heard as the view hears it.
    fn timer(&self) {
        let told = self.next(WM_TIMER, Duration::from_secs(20)).expect("LIVENESS: the timer's message");
        panning::timer(self.0, told);
    }

    /// How many times it is told a pad came or went.
    fn told(&self) -> usize {
        std::iter::from_fn(|| self.next(panning::told(), Duration::from_millis(30))).count()
    }
}

impl Drop for Unseen {
    fn drop(&mut self) {
        // SAFETY: made in `new`, by this thread.
        let _ = unsafe { DestroyWindow(self.0) };
    }
}

/// A pointer message's word: in range, and on the glass or over it.
fn word(down: bool) -> WPARAM {
    WPARAM((if down { 0x0006 } else { 0x0002 }) << 16 | 7)
}

/// A view watched on a machine with a touchpad, or without: what it is
/// turned to, and nobody on the glass.
fn watched(pad: bool) -> (Unseen, Rc<Turned>) {
    let (view, turned) = (Unseen::new(), Rc::new(Turned::default()));
    panning::forget();
    panning::pads(pad);
    panning::watch_with(view.0, turned.clone());
    (view, turned)
}

#[test]
fn with_no_touchpad_it_is_turned_off_as_a_pen_comes_over_the_glass() {
    let _turn = one_at_a_time();
    for (message, off) in [
        (WM_POINTERENTER, true),
        (WM_POINTERUPDATE, true),
        // The next stroke may wait behind these two: the timer's to do.
        (WM_POINTERUP, false),
        (WM_POINTERLEAVE, false),
    ] {
        let (view, turned) = watched(false);
        panning::heard(view.0, message, word(false));
        assert_eq!(turned.taken(), vec![false; usize::from(off)], "{message:#x}");
        if !off {
            view.timer();
            assert_eq!(turned.taken(), [false], "{message:#x}, and the timer");
        }
        // Once, whatever is heard from then on.
        panning::heard(view.0, WM_POINTERUPDATE, word(false));
        panning::heard(view.0, WM_POINTERDOWN, word(true));
        panning::heard(view.0, WM_POINTERUP, word(false));
        let ticks = std::iter::from_fn(|| view.next(WM_TIMER, Duration::from_millis(300)));
        let ticks = ticks.take(5).inspect(|&tick| panning::timer(view.0, tick)).count();
        assert!(ticks < 5, "no timer goes on");
        assert_eq!(turned.taken(), NOTHING);
        panning::forget();
    }
}

/// A finger's first word is its press: it is off before one comes.
#[test]
fn with_no_touchpad_it_is_off_before_anything_is_heard() {
    let _turn = one_at_a_time();
    let (view, turned) = watched(false);
    assert_eq!(turned.taken(), NOTHING, "not in the middle of a message");
    view.timer();
    assert_eq!(turned.taken(), [false]);
    panning::forget();
}

#[test]
fn with_a_touchpad_it_is_left_as_the_embedder_has_it() {
    let _turn = one_at_a_time();
    let (view, turned) = watched(true);
    for message in [WM_POINTERENTER, WM_POINTERUPDATE, WM_POINTERUP] {
        panning::heard(view.0, message, word(false));
    }
    panning::once_quiet(view.0);
    assert_eq!(view.next(WM_TIMER, Duration::from_millis(300)), None);
    panning::timer(view.0, WPARAM(QUIET_TIMER));
    assert_eq!(turned.taken(), NOTHING);
    panning::forget();
}

#[test]
fn nothing_is_turned_while_a_pen_or_a_finger_is_on_the_glass() {
    let _turn = one_at_a_time();
    let (view, turned) = watched(false);
    panning::heard(view.0, WM_POINTERDOWN, word(true));
    panning::heard(view.0, WM_POINTERUPDATE, word(true));
    for _ in 0..3 {
        view.timer();
        assert_eq!(turned.taken(), NOTHING, "however long it rests");
    }
    panning::heard(view.0, WM_POINTERUP, word(false));
    assert_eq!(turned.taken(), NOTHING, "another may wait behind the lift");
    view.timer();
    assert_eq!(turned.taken(), [false]);
    panning::forget();
}

#[test]
fn a_touchpad_that_comes_or_goes_turns_it_once_nothing_is_heard() {
    let _turn = one_at_a_time();
    let (view, turned) = watched(false);
    panning::heard(view.0, WM_POINTERENTER, word(false));
    assert_eq!(turned.taken(), [false]);
    for there in [true, false] {
        panning::pads(there);
        panning::pads(there);
        assert_eq!(view.told(), 1, "told where it is new");
        panning::once_quiet(view.0);
        assert_eq!(turned.taken(), NOTHING);
        view.timer();
        assert_eq!(turned.taken(), [there]);
        assert_eq!(view.next(WM_TIMER, Duration::from_millis(300)), None);
    }
    // One that came and went before it was turned turns nothing, and its
    // timer ends.
    panning::pads(true);
    panning::once_quiet(view.0);
    panning::pads(false);
    view.timer();
    assert_eq!(turned.taken(), NOTHING);
    assert_eq!(view.next(WM_TIMER, Duration::from_millis(300)), None);
    panning::forget();
}

#[test]
fn a_timer_of_another_s_turns_nothing() {
    let _turn = one_at_a_time();
    let (view, turned) = watched(false);
    panning::heard(view.0, WM_POINTERUP, word(false));
    panning::timer(view.0, WPARAM(1));
    assert_eq!(turned.taken(), NOTHING);
    panning::forget();
}

/// Windows may send the view a message before it is done turning.
#[test]
fn a_message_heard_as_it_is_turned_is_heard() {
    struct Hears(Turned);
    impl Pans for Hears {
        fn pan(&self, view: HWND, on: bool) {
            self.0.pan(view, on);
            panning::heard(view, WM_POINTERUPDATE, word(false));
            panning::forget();
        }
    }
    let _turn = one_at_a_time();
    let (view, turned) = (Unseen::new(), Rc::new(Hears(Turned::default())));
    panning::pads(false);
    panning::watch_with(view.0, turned.clone());
    panning::heard(view.0, WM_POINTERENTER, word(false));
    assert_eq!(turned.0.taken(), [false]);
    assert!(!panning::watches());
}

#[test]
fn a_view_that_is_gone_is_turned_no_more() {
    let _turn = one_at_a_time();
    let (view, turned) = watched(false);
    panning::forget();
    panning::heard(view.0, WM_POINTERENTER, word(false));
    panning::pads(true);
    assert_eq!(turned.taken(), NOTHING);
    assert_eq!(view.told(), 0);
    assert_eq!(Rc::strong_count(&turned), 1, "and what turned it is let go of");
}

/// The raw devices and the pointer devices are one machine's.
#[test]
fn the_touchpads_looked_for_are_the_pointer_devices_own() {
    let _turn = one_at_a_time();
    let mut count = 0u32;
    // SAFETY: a count query, writing nothing.
    unsafe { GetPointerDevices(&mut count, None) }.expect("how many");
    let mut devices = vec![POINTER_DEVICE_INFO::default(); count as usize];
    if count > 0 {
        // SAFETY: room for `count`.
        unsafe { GetPointerDevices(&mut count, Some(devices.as_mut_ptr())) }.expect("the devices");
    }
    let there = devices.iter().any(|device| device.pointerDeviceType == POINTER_DEVICE_TYPE_TOUCH_PAD);
    // As the receiver begins to see them, and at each that comes or goes.
    for message in [receiver::WM_SEE_PADS, WM_INPUT_DEVICE_CHANGE] {
        panning::pads(!there);
        receiver::ask(message, WPARAM(0), LPARAM(0));
        assert_eq!(panning::has_a_pad(), there, "{message:#x}");
    }
}

/// HID's usage tables: a touchpad among the digitizers, and what is told by
/// the same numbers on another page.
#[test]
fn a_touchpad_is_no_pen_no_touch_screen_and_no_mouse() {
    assert!(crate::raw::is_a_touchpad(0x0D, 0x05));
    for (page, usage) in [(0x0D, 0x01), (0x0D, 0x02), (0x0D, 0x04), (0x01, 0x02), (0x01, 0x05)] {
        assert!(!crate::raw::is_a_touchpad(page, usage), "{page:#x} {usage:#x}");
    }
}

/// Windows' own: a manager handed to an apartment turns a window another
/// one turned on, and the receiver sees the pads.
#[test]
fn windows_own_manager_turns_a_window_another_turned_on() {
    let _turn = one_at_a_time();
    // SAFETY: this test's thread, an apartment till the end of it.
    unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) }.ok().expect("an apartment");
    let manager = || -> IDirectManipulationManager {
        // SAFETY: as panning.rs `watch` makes its own.
        unsafe { CoCreateInstance(&DirectManipulationManager, None, CLSCTX_INPROC_SERVER) }.expect("a manager")
    };
    let view = Unseen::new();
    let (embedders, ours) = (manager(), manager());
    // SAFETY: a window of this thread's.
    unsafe { embedders.Activate(view.0) }.expect("on");
    // SAFETY: as above.
    unsafe { ours.Deactivate(view.0) }.expect("off, by the other");
    // SAFETY: as above.
    unsafe { ours.Activate(view.0) }.expect("on again");
    panning::watch(view.0);
    let watches = panning::watches();
    panning::forget();
    assert!(watches);
    drop((embedders, ours, view));
    // SAFETY: the apartment above, with nothing left in it.
    unsafe { CoUninitialize() };
}
