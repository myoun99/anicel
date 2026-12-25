//! What a mouse message hands on of the moves `GetMouseMovePointsEx` keeps,
//! on answers worked out here (I-110 · F-600).

use windows::Win32::Foundation::{POINT, RECT};
use windows::Win32::UI::Input::Pointer::{
    POINTER_FLAG_INCONTACT, POINTER_FLAG_INRANGE, POINTER_FLAGS, POINTER_INFO,
};
use windows::Win32::UI::WindowsAndMessaging::{POINTER_INPUT_TYPE, PT_MOUSE, PT_PEN, PT_TOUCH};

use crate::points::{Lost, Point};
use crate::points_win::{
    Digitizer, Move, hand_on, handed_on, history_near, late_by, mouse_lost, moves_since, now_micros, told_alike,
};

#[test]
fn a_pen_on_its_tablet_is_late_by_what_passed_since_its_driver_s_stamp_and_no_other_is() {
    let of = |kind: POINTER_INPUT_TYPE, flags: POINTER_FLAGS, stamped: u64| POINTER_INFO {
        pointerType: kind,
        pointerFlags: flags,
        PerformanceCount: stamped,
        ..POINTER_INFO::default()
    };
    let mut count = 0;
    // SAFETY: a local to write.
    unsafe { windows::Win32::System::Performance::QueryPerformanceCounter(&mut count) }.expect("the counter");
    let (on, now) = (POINTER_FLAG_INCONTACT | POINTER_FLAG_INRANGE, now_micros());
    let late = |kind, flags, stamped| late_by(&of(kind, flags, stamped), now + 5000);
    let heard = late(PT_PEN, on, count as u64).expect("a pen's");
    assert!((5000..1_005_000).contains(&heard), "{heard}: the count was read just before now");
    assert_eq!(late(PT_PEN, POINTER_FLAG_INRANGE, count as u64), None, "over its tablet, and not on it");
    assert_eq!(late(PT_PEN, on, 0), None, "no driver stamped it");
    for other in [PT_TOUCH, PT_MOUSE] {
        assert_eq!(late(other, on, count as u64), None);
    }
}

#[test]
fn a_digitizer_s_hundredths_of_a_millimetre_are_the_screen_s_pixels_and_their_parts() {
    // 🔬Main PC, 12-24: the tablet's range over its three screens.
    let tablet = Digitizer {
        range: RECT { left: 0, top: 0, right: 53_086, bottom: 30_036 },
        screen: RECT { left: -2560, top: 0, right: 3640, bottom: 2880 },
    };
    let at = |x, y| tablet.place_of(POINT { x, y });
    assert_eq!(at(0, 0), (-2560.0, 0.0));
    assert_eq!(at(53_086, 30_036), (3640.0, 2880.0));
    assert_eq!(at(26_543, 7_509), (540.0, 720.0));
    let (x, y) = at(26_544, 7_510);
    assert!((x - 540.0 - 6200.0 / 53_086.0).abs() < 1e-9 && (y - 720.0 - 2880.0 / 30_036.0).abs() < 1e-9);
    // A range that does not begin at nothing.
    let part = Digitizer { range: RECT { left: 100, top: 200, right: 300, bottom: 600 }, ..tablet };
    assert_eq!(part.place_of(POINT { x: 200, y: 300 }), (540.0, 720.0));
    // A device Windows says no range of: no place a point is told at.
    let none = Digitizer { range: RECT::default(), screen: RECT::default() };
    let told = Point::at(10.0, 20.0, 7);
    for at in [POINT { x: 0, y: 0 }, POINT { x: 5, y: 5 }] {
        let point = told.finer((0, 0), Some(none.place_of(at)));
        assert_eq!((point.x, point.y), (10.0, 20.0));
    }
}

/// The message's own move: the newest of every history here.
const OWN: Move = (50, 0, 105);

#[test]
fn a_message_hands_the_moves_since_the_one_written_newest_first() {
    let history = [OWN, (40, 0, 104), (30, 0, 103), (20, 0, 102)];
    assert_eq!(moves_since(OWN, &history, Some((30, 0, 103))), [OWN, (40, 0, 104)]);
}

#[test]
fn a_history_that_does_not_keep_the_move_written_is_cut_at_its_time() {
    // I-110: the move written was one Windows made, kept by no history —
    // what lies past its time is the cursor's from seconds before.
    let history = [OWN, (40, 0, 104), (900, 700, 90), (910, 700, 80)];
    assert_eq!(moves_since(OWN, &history, Some((45, 3, 100))), [OWN, (40, 0, 104)]);
}

#[test]
fn the_first_move_of_all_hands_its_own_alone() {
    let history = [OWN, (40, 0, 104), (900, 700, 90)];
    assert_eq!(moves_since(OWN, &history, None), [OWN]);
}

// 🔬Release, 11-19: the kept-moves test run first of all handed its own
// move alone, 3 times in 60.
#[test]
fn the_first_message_of_all_hands_on_every_move_kept_since_the_press() {
    let kept = [OWN, (40, 0, 104), (30, 0, 103)];
    assert_eq!(handed_on(OWN, &kept, None, None), kept);
    assert_eq!(handed_on(OWN, &kept, Some(3), None), [OWN], "a history read, its own alone");
}

#[test]
fn what_was_kept_is_cut_at_the_move_written_as_a_history_is() {
    let kept = [OWN, (40, 0, 104), (30, 0, 103)];
    assert_eq!(handed_on(OWN, &kept, None, Some((40, 0, 104))), [OWN]);
    assert_eq!(handed_on(OWN, &kept, None, Some((20, 0, 102))), kept);
}

#[test]
fn a_move_where_the_mouse_stood_or_one_with_no_history_hands_its_own() {
    assert_eq!(moves_since(OWN, &[OWN, (40, 0, 104)], Some(OWN)), [OWN]);
    assert_eq!(moves_since(OWN, &[], Some((40, 0, 104))), [OWN]);
}

#[test]
fn a_move_of_the_written_ones_millisecond_before_it_is_newer() {
    // A mouse that reports faster than a millisecond keeps several there.
    let history = [(60, 0, 104), (50, 0, 103), (40, 0, 103), (30, 0, 103)];
    assert_eq!(
        moves_since((60, 0, 104), &history, Some((40, 0, 103))),
        [(60, 0, 104), (50, 0, 103)],
    );
}

/// The `found` moves along a row the OS hands back from the one asked, the
/// newest first at `newest` milliseconds and each a millisecond before.
fn found_back(newest: u32, found: u32) -> Vec<Move> {
    (0..found).map(|back| (newest as i32 - back as i32, 0, newest - back)).collect()
}

// 🔬Surface Pro 11, 11-19: asked at the cursor while moves come, the OS
// found 62–63 in most reads — the moves after the one asked are not handed
// back, and the move written is gone all the same.
#[test]
fn a_history_whose_every_move_found_is_newer_lost_the_moves_before_it() {
    let written = Some((0, 0, 1));
    assert_eq!(mouse_lost(&found_back(200, 64), 64, written), Some(Lost::Full));
    assert_eq!(mouse_lost(&found_back(200, 63), 63, written), Some(Lost::Full), "asked behind the newest");
    assert_eq!(mouse_lost(&found_back(200, 12), 12, written), Some(Lost::Full), "asked far behind it");
}

#[test]
fn a_history_that_reaches_the_move_written_lost_nothing() {
    let history = found_back(200, 64);
    assert_eq!(mouse_lost(&history, 64, Some(history[63])), None, "the move written was in it");
    assert_eq!(mouse_lost(&history[..12], 12, Some((0, 0, 190))), None, "one older than it was");
    assert_eq!(mouse_lost(&[OWN], 1, Some(OWN)), None, "the move written, found once more");
    assert_eq!(mouse_lost(&[], 0, Some(OWN)), None, "none found");
}

#[test]
fn a_history_unread_lost_what_came_before_the_message() {
    assert_eq!(mouse_lost(&[], -1, Some((0, 0, 1))), Some(Lost::Unread));
}

#[test]
fn the_first_move_of_all_loses_nothing() {
    assert_eq!(mouse_lost(&found_back(200, 64), 64, None), None);
    assert_eq!(mouse_lost(&[], -1, None), None);
}

#[test]
fn the_message_clock_wraps() {
    let near_the_end = u32::MAX - 1;
    let history = [(70, 0, 2), (60, 0, 0), (50, 0, near_the_end - 4)];
    assert_eq!(
        moves_since((70, 0, 2), &history, Some((55, 0, near_the_end))),
        [(70, 0, 2), (60, 0, 0)],
    );
}

#[test]
fn the_move_written_is_met_a_pixel_from_where_it_was_written() {
    // H61: the history tells the move written at (31, 1), rounded its own
    // way; the move before it of the same millisecond went on already.
    let history = [OWN, (40, 0, 104), (31, 1, 104), (20, 0, 104)];
    assert_eq!(moves_since(OWN, &history, Some((30, 0, 104))), [OWN, (40, 0, 104)]);
}

#[test]
fn a_move_two_pixels_from_the_written_one_is_another() {
    let history = [OWN, (32, 0, 104), (30, 0, 104)];
    assert_eq!(moves_since(OWN, &history, Some((30, 0, 104))), [OWN, (32, 0, 104)]);
    assert!(!told_alike((30, 0, 104), (30, 2, 104)));
    assert!(!told_alike((30, 0, 104), (31, 1, 105)), "another millisecond");
    assert!(told_alike((30, 0, 104), (29, 1, 104)));
}

#[test]
fn a_history_is_asked_at_its_own_point_first_then_a_pixel_round() {
    let mut asked = Vec::new();
    let found = history_near((50, 0, 105), |place| {
        asked.push(place);
        if place == (49, 1, 105) { 7 } else { -1 }
    });
    assert_eq!(found, 7);
    assert_eq!(asked.first(), Some(&(50, 0, 105)), "its own point first");
    assert_eq!(asked.last(), Some(&(49, 1, 105)), "and no more once found");
    assert!(asked.iter().all(|&place| told_alike(place, (50, 0, 105))));
}

#[test]
fn a_history_found_nowhere_round_its_point_is_refused() {
    let mut asks = 0;
    assert_eq!(history_near((50, 0, 105), |_| { asks += 1; -1 }), -1);
    assert_eq!(asks, 18, "its point and the eight a pixel round it, at its millisecond and at none");
}

// 🐞검증/서피스 12-03: a move told at another millisecond than the history
// keeps it is found where the cursor was, at no millisecond — the newest
// move kept there.
#[test]
fn a_history_refused_at_its_millisecond_is_asked_at_none_at_the_same_places() {
    let mut asked = Vec::new();
    let found = history_near((50, 0, 105), |place| {
        asked.push(place);
        if place == (50, 0, 0) { 9 } else { -1 }
    });
    assert_eq!(found, 9);
    assert!(asked[..9].iter().all(|&(_, _, time)| time == 105), "its millisecond first: {asked:?}");
    assert_eq!(asked.len(), 10, "then its own point at none");
}

/// What a row of messages hands on, oldest first, each `(own, history,
/// found)` written past the one before it ([`hand_on`]) from `written`.
fn drawn(messages: &[(Move, Vec<Move>, i32)], mut written: Option<Move>) -> Vec<Move> {
    let mut drawn = Vec::new();
    for (own, history, found) in messages {
        let (_, moves) = hand_on(*own, history, Some(*found), &mut written);
        drawn.extend(moves.into_iter().rev());
    }
    drawn
}

/// The moves along a row from `from` to `to`, the newest first, each a
/// millisecond after the one before, at 100 + where it is.
fn along(to: i32, from: i32) -> Vec<Move> {
    (from..=to).rev().map(|x| (x, 0, 100 + x as u32)).collect()
}

// 🐞검증/서피스 12-03 (card every-path-takes-every-point-the-os-saw): the
// message tells its move at 30 at millisecond 100, the history keeps it at
// 130; found where the cursor was, the next message goes on from the
// history's own move, and draws none of it again.
#[test]
fn a_message_told_at_another_millisecond_and_the_next_draw_no_move_twice() {
    let late = (30, 0, 100);
    let messages = [(late, along(30, 21), 10), (along(50, 50)[0], along(50, 21), 30)];
    assert_eq!(drawn(&messages, Some((20, 0, 120))), along(50, 21).into_iter().rev().collect::<Vec<_>>());
}

#[test]
fn the_move_written_is_the_newest_handed_on() {
    let mut written = Some((20, 0, 120));
    let (_, moves) = hand_on((30, 0, 100), &along(30, 21), Some(10), &mut written);
    assert_eq!((moves.len(), written), (10, Some((30, 0, 130))));
    let (_, moves) = hand_on((30, 0, 100), &[], Some(-1), &mut written);
    assert_eq!((moves, written), (vec![(30, 0, 100)], Some((30, 0, 100))), "its own, where none was read");
}
