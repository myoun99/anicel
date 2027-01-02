//! The cursor put along with a pen while Windows holds it (cursor_along.rs),
//! on a cursor of the test's own. How far Windows holds the real one is the
//! Surface's and the Cintiq's to say (card
//! the-brush-cursor-stands-at-a-strokes-first-point).

use std::cell::{Cell, RefCell};
use std::rc::Rc;

use windows::Win32::Foundation::WPARAM;
use windows::Win32::UI::WindowsAndMessaging::{WM_POINTERDOWN, WM_POINTERLEAVE, WM_POINTERUP, WM_POINTERUPDATE};

use crate::cursor_along::{Cursor, heard, put_here, watch_with, watches};
use crate::panning::IN_CONTACT;

/// A cursor that stands where it was put, or moved by its test as Windows
/// moves the real one.
#[derive(Default)]
pub(super) struct Stood {
    at: Cell<Option<(i32, i32)>>,
    put: RefCell<Vec<(i32, i32)>>,
}

impl Cursor for Stood {
    fn stands(&self) -> Option<(i32, i32)> {
        self.at.get()
    }

    fn put(&self, at: (i32, i32)) {
        self.at.set(Some(at));
        self.put.borrow_mut().push(at);
    }
}

impl Stood {
    /// One at `at`, which this thread's view puts from now on.
    pub(super) fn at(at: (i32, i32)) -> Rc<Self> {
        let cursor = Rc::new(Self { at: Cell::new(Some(at)), ..Self::default() });
        watch_with(Some(cursor.clone()));
        cursor
    }

    /// Where it was put since the last ask, in order.
    pub(super) fn taken(&self) -> Vec<(i32, i32)> {
        self.put.take()
    }
}

/// A pointer message's word where its pen is on the glass.
pub(super) const ON_THE_GLASS: WPARAM = WPARAM(IN_CONTACT << 16);
const OVER_IT: WPARAM = WPARAM(0);
const NOWHERE: [(i32, i32); 0] = [];

#[test]
fn a_cursor_held_where_the_pen_came_down_is_put_at_each_point_after() {
    let cursor = Stood::at((100, 100));
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    assert_eq!(cursor.taken(), NOWHERE, "it stands there");
    // Slower than a pixel a point, and faster.
    let along = [(101, 100), (102, 101), (110, 104), (140, 120)];
    for at in along {
        heard(WM_POINTERUPDATE, ON_THE_GLASS, at);
    }
    assert_eq!(cursor.taken(), along);
}

// 🚨Till told to, and told no more, none is put whatever the pen does: the
// switch is off as it comes, and in every build but 유저's own.
#[test]
fn a_cursor_is_put_nowhere_till_told_to_and_told_no_more() {
    assert!(!std::thread::spawn(watches).join().expect("asked"), "a view's thread, as it comes");
    let cursor = Stood::at((100, 100));
    let goes = || {
        heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
        heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
        cursor.taken()
    };
    assert_eq!(goes(), [(110, 100)], "premise: this one is put");
    crate::qa_pen_cursor_along(0);
    assert!(!watches());
    assert_eq!(goes(), NOWHERE);
    assert!(!put_here((110, 100)), "nor a mouse's word there taken for its own");
}

#[test]
fn a_cursor_windows_moves_is_let_be_for_the_rest_of_the_stroke() {
    let cursor = Stood::at((100, 100));
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    assert_eq!(cursor.taken(), [(110, 100)]);
    // Let go: Windows has it where the pen is by now, a point further on
    // than the one this message tells.
    cursor.at.set(Some((150, 100)));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (140, 100));
    // And back where it came down, as a circle's end: none of it is held.
    cursor.at.set(Some((100, 100)));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (103, 100));
    assert_eq!(cursor.taken(), NOWHERE);
}

#[test]
fn a_cursor_a_pixel_off_the_landing_or_off_where_it_was_put_is_held_yet() {
    let cursor = Stood::at((101, 99));
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (105, 100));
    assert_eq!(cursor.taken(), [(105, 100)]);
    cursor.at.set(Some((104, 101)));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (109, 100));
    assert_eq!(cursor.taken(), [(109, 100)]);
    // Held back where the pen came down, whatever was put.
    cursor.at.set(Some((100, 100)));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (112, 100));
    assert_eq!(cursor.taken(), [(112, 100)]);
}

// The pen came down faster than it was followed over the glass: the cursor
// comes to its landing after the message that says it, or no further than some
// of the way there.
#[test]
fn a_cursor_not_yet_at_the_landing_is_held_where_it_stood_or_there_or_on_its_way() {
    for stands in [(60, 60), (100, 100), (85, 90), (70, 82)] {
        let cursor = Stood::at((60, 60));
        heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
        cursor.at.set(Some(stands));
        heard(WM_POINTERUPDATE, ON_THE_GLASS, (105, 100));
        assert_eq!(cursor.taken(), [(105, 100)], "{stands:?}");
    }
}

// And past the landing it is Windows that moved it, or back on that way once
// it was put.
#[test]
fn a_cursor_off_the_way_to_the_landing_is_let_be() {
    let first = |stands: (i32, i32)| {
        let cursor = Stood::at((60, 60));
        heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
        cursor.at.set(Some(stands));
        heard(WM_POINTERUPDATE, ON_THE_GLASS, (105, 100));
        cursor
    };
    assert_eq!(first((140, 120)).taken(), NOWHERE);
    let cursor = first((85, 90));
    assert_eq!(cursor.taken(), [(105, 100)]);
    cursor.at.set(Some((85, 90)));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    assert_eq!(cursor.taken(), NOWHERE);
}

#[test]
fn a_pen_over_the_glass_or_lifted_or_never_come_down_puts_none() {
    let cursor = Stood::at((100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    for ends in [(WM_POINTERUP, OVER_IT), (WM_POINTERUPDATE, OVER_IT)] {
        heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
        heard(ends.0, ends.1, (100, 100));
        heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    }
    assert_eq!(cursor.taken(), NOWHERE);
    // What says neither is no end of it.
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    heard(WM_POINTERLEAVE, OVER_IT, (100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    assert_eq!(cursor.taken(), [(110, 100)]);
}

#[test]
fn a_pen_that_stands_puts_none_and_is_held_yet() {
    let cursor = Stood::at((100, 100));
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (100, 100));
    assert_eq!(cursor.taken(), NOWHERE);
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (104, 100));
    assert_eq!(cursor.taken(), [(104, 100)]);
}

#[test]
fn a_cursor_windows_says_nothing_of_is_let_be() {
    let cursor = Stood::at((100, 100));
    cursor.at.set(None);
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    assert_eq!(cursor.taken(), NOWHERE);
}

#[test]
fn what_a_putting_says_is_told_from_a_mouse_s_by_its_place_and_once() {
    let _cursor = Stood::at((100, 100));
    assert!(!put_here((100, 100)), "nothing was put");
    heard(WM_POINTERDOWN, ON_THE_GLASS, (100, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (105, 100));
    heard(WM_POINTERUPDATE, ON_THE_GLASS, (110, 100));
    // Windows tells of where it is as the window asks: the last alone.
    assert!(!put_here((105, 100)));
    assert!(!put_here((111, 100)), "a mouse's, beside it");
    // A message may come after the lift.
    heard(WM_POINTERUP, OVER_IT, (110, 100));
    assert!(put_here((110, 100)));
    assert!(!put_here((110, 100)), "a mouse there says it itself");
}
