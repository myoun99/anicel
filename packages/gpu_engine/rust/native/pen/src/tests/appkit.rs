//! AppKit itself, asked what the pen's way in rests on — on a Mac alone,
//! which no machine of ours is: gpu-engine.yml's macOS job runs these (card
//! a-mac-pens-lines-come-out-jagged, the first Mac's word on the app,
//! 2026-12-19: 「描線がガタガタする」).
//!
//! An event made from a CGEvent, the way the window server's arrive: no
//! window, so its place is the screen's, its origin at the bottom. ⛔Not
//! what AppKit does with the events of an app: there is none here
//! (tests/points_through_a_busy_app.rs asks it).

use std::ffi::c_void;
use std::ops::Deref;
use std::sync::{Mutex, MutexGuard, PoisonError};

use objc2::encode::{Encoding, RefEncode};
use objc2::rc::Retained;
use objc2::runtime::{AnyClass, AnyObject};
use objc2::msg_send;

use crate::apple::events::{self, Point, SUBTYPE_TABLET_POINT};
use crate::{qa_pen_ledger_tilt, qa_pen_ledger_value};

/// A CGEventRef's target.
#[repr(C)]
struct CgEvent([u8; 0]);

// SAFETY: CGEventRef's own encoding.
unsafe impl RefEncode for CgEvent {
    const ENCODING_REF: Encoding = Encoding::Pointer(&Encoding::Struct("__CGEvent", &[]));
}

#[link(name = "AppKit", kind = "framework")]
unsafe extern "C" {}

#[link(name = "CoreGraphics", kind = "framework")]
unsafe extern "C" {
    fn CGEventCreateMouseEvent(source: *const c_void, kind: u32, at: Point, button: u32) -> *mut CgEvent;
    fn CGEventSetIntegerValueField(event: *mut CgEvent, field: u32, value: i64);
    fn CGEventSetDoubleValueField(event: *mut CgEvent, field: u32, value: f64);
    fn CGEventSetTimestamp(event: *mut CgEvent, nanoseconds: u64);
}

#[link(name = "CoreFoundation", kind = "framework")]
unsafe extern "C" {
    fn CFRelease(object: *const c_void);
}

/// kCGEventLeftMouseDragged; kCGMouseEventPressure, kCGMouseEventSubtype,
/// kCGTabletEventPointPressure, -TiltX and -TiltY.
const DRAGGED: u32 = 6;
const MOUSE_PRESSURE: u32 = 2;
const MOUSE_SUBTYPE: u32 = 7;
const POINT_PRESSURE: u32 = 19;
const TILT_X: u32 = 20;
const TILT_Y: u32 = 21;

fn ns_event() -> &'static AnyClass {
    AnyClass::get(c"NSEvent").expect("AppKit's NSEvent")
}

/// AppKit's own event, and AppKit held by whoever has it.
///
/// ⚠️ONE THREAD ASKS APPKIT AT A TIME. The first event a process makes has
/// HIToolbox get itself ready, with nothing in it for two threads that come
/// at once — and the harness gives each test one. 검증/맥 2026-12-29 (card
/// two-appkit-tests-touch-hitoolbox-at-once): about one run in 250 died
/// there, in `+[NSEvent eventWithCGEvent:]`, on a block nobody had
/// allocated. The hold is the event's, so no test has one without it.
struct Asked {
    // Before the hold: let go of while it is held.
    event: Retained<AnyObject>,
    _alone: MutexGuard<'static, ()>,
}

impl Deref for Asked {
    type Target = AnyObject;

    fn deref(&self) -> &AnyObject {
        &self.event
    }
}

/// The drag a tablet's driver sends with its pen at `at`, `nanoseconds` in.
fn pen_dragged(at: Point, nanoseconds: u64) -> Asked {
    static APPKIT: Mutex<()> = Mutex::new(());
    // A test that failed held it too, and left AppKit as it was.
    let alone = APPKIT.lock().unwrap_or_else(PoisonError::into_inner);
    // SAFETY: CoreGraphics' own calls, the event let go of once AppKit's is
    // made of it, which keeps it.
    unsafe {
        let event = CGEventCreateMouseEvent(std::ptr::null(), DRAGGED, at, 0);
        assert!(!event.is_null(), "no CGEvent");
        CGEventSetIntegerValueField(event, MOUSE_SUBTYPE, i64::from(SUBTYPE_TABLET_POINT));
        CGEventSetDoubleValueField(event, MOUSE_PRESSURE, 0.5);
        CGEventSetDoubleValueField(event, POINT_PRESSURE, 0.5);
        CGEventSetDoubleValueField(event, TILT_X, 0.25);
        CGEventSetDoubleValueField(event, TILT_Y, -0.125);
        CGEventSetTimestamp(event, nanoseconds);
        let made: Option<Retained<AnyObject>> = msg_send![ns_event(), eventWithCGEvent: event];
        CFRelease(event.cast());
        Asked { event: made.expect("an NSEvent of it"), _alone: alone }
    }
}

#[test]
fn a_pens_place_keeps_what_lies_between_two_points() {
    let place = |at: Point| -> Point {
        // SAFETY: -[NSEvent locationInWindow].
        unsafe { msg_send![&*pen_dragged(at, 1), locationInWindow] }
    };
    let origin = place(Point { x: 100.0, y: 200.0 });
    for (x, y) in [(0.25, 0.5), (0.37, 0.61), (0.9, 0.1)] {
        let at = place(Point { x: 100.0 + x, y: 200.0 + y });
        let moved = (at.x - origin.x, origin.y - at.y);
        assert!(
            (moved.0 - x).abs() < 0.02 && (moved.1 - y).abs() < 0.02,
            "a pen moved by ({x}, {y}) reads as moved by {moved:?}"
        );
    }
}

#[test]
fn a_pens_pressure_and_lean_are_read_off_appkits_own_event() {
    let event = pen_dragged(Point { x: 10.0, y: 10.0 }, 3_001_250_000_000);
    events::note(&event);
    assert!((qa_pen_ledger_value(3_001_250_000) - 0.5).abs() < 0.01, "{}", qa_pen_ledger_value(3_001_250_000));
    let mut lean = [f64::NAN; 2];
    // SAFETY: two writable f64s.
    assert_eq!(unsafe { qa_pen_ledger_tilt(3_001_250_000, lean.as_mut_ptr()) }, 1);
    assert!((lean[0] - 0.25).abs() < 0.01 && (lean[1].abs() - 0.125).abs() < 0.01, "{lean:?}");
}
