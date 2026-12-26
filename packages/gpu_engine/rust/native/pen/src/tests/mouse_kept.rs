//! The mouse's history kept off the UI's thread (mouse_kept.rs): what a
//! read keeps and loses, when each move it keeps was made, and what a
//! message takes of it — on histories made up here as Windows hands them,
//! the newest first.

use windows::Win32::Foundation::WPARAM;
use windows::Win32::UI::WindowsAndMessaging::{
    WM_CAPTURECHANGED, WM_LBUTTONDOWN, WM_LBUTTONUP, WM_MOUSEMOVE, WM_NCDESTROY, WM_POINTERDOWN,
    WM_POINTERUP, WM_POINTERUPDATE, WM_RBUTTONDBLCLK, WM_RBUTTONDOWN, WM_XBUTTONDOWN,
};

use crate::mouse_kept::{Kept, Told, Turn, WM_MOUSELEAVE, held, history_for, told_by, turned};
use crate::points::Lost;
use crate::points_win::{Move, hand_on};

/// The mouse's `n`-th move along a row, a millisecond after the one before.
fn moved(n: i32) -> Move {
    (n, 0, 1000 + n as u32)
}

/// What Windows keeps once the mouse made its `newest` move: the 64 newest,
/// the newest first.
fn history_at(newest: i32) -> Vec<Move> {
    (0..=newest).rev().take(64).map(moved).collect()
}

/// The moves `from..=to`, the oldest first.
fn moves(from: i32, to: i32) -> Vec<Move> {
    (from..=to).map(moved).collect()
}

/// What `kept` keeps, without when.
fn kept_moves(kept: &Kept) -> Vec<Move> {
    kept.moves.iter().map(|&(at, _)| at).collect()
}

#[test]
fn a_read_keeps_the_moves_past_the_newest_kept_the_oldest_first() {
    let mut kept = Kept::from(moved(0), 0);
    assert_eq!(kept.hear(&history_at(3), 4, 30), None);
    assert_eq!((kept_moves(&kept), kept.newest), (moves(1, 3), moved(3)));
    assert_eq!(kept.hear(&history_at(5), 6, 50), None);
    assert_eq!((kept_moves(&kept), kept.newest), (moves(1, 5), moved(5)));
    assert_eq!(kept.hear(&history_at(5), 6, 60), None);
    assert_eq!(kept_moves(&kept), moves(1, 5), "nothing past the newest kept");
}

// 🚨The history's clock steps 15.6 ms: a move kept is at a time of its own —
// among those heard with it, evenly, since the read before, the newest at
// the read — never on its millisecond (the steadied line stands still on a
// time that does not go on).
#[test]
fn a_move_kept_is_timed_evenly_since_the_read_before_the_newest_at_the_read() {
    let mut kept = Kept::from(moved(0), 1_000);
    kept.hear(&history_at(4), 5, 5_000);
    kept.hear(&history_at(4), 5, 6_000);
    kept.hear(&history_at(6), 7, 8_000);
    let times: Vec<i64> = kept.moves.iter().map(|&(_, at)| at).collect();
    assert_eq!(times, [2_000, 3_000, 4_000, 5_000, 7_000, 8_000], "none heard at 6 000: made after it");
}

// 🚨A read is sent as it is made — the receiver's and a message's own — and
// one made first may be sent second (pen-receive-threads-are-one): heard
// after the newer, its newest is not the newest kept, and its 64 would all
// be taken for new.
#[test]
fn a_read_made_before_the_one_heard_last_keeps_nothing_and_loses_nothing() {
    let mut kept = Kept::from(moved(0), 1_000);
    assert_eq!(kept.hear(&history_at(70), 71, 9_000), Some(Lost::Full), "the newer, heard first");
    let before = kept_moves(&kept);
    assert_eq!(kept.hear(&history_at(66), 67, 8_000), None, "made before it");
    assert_eq!((kept_moves(&kept), kept.newest, kept.read_at), (before, moved(70), 9_000));
    assert_eq!(kept.hear(&history_at(72), 73, 10_000), None, "and the next goes on from the newer");
    assert_eq!(kept_moves(&kept).last(), Some(&moved(72)));
}

#[test]
fn a_read_refused_keeps_nothing_loses_nothing_and_says_nothing_of_when() {
    let mut kept = Kept::from(moved(0), 1_000);
    assert_eq!(kept.hear(&[], -1, 5_000), None, "the next read is a moment away");
    assert_eq!(kept, Kept::from(moved(0), 1_000));
    kept.hear(&history_at(2), 3, 9_000);
    assert_eq!(kept.moves.iter().map(|&(_, at)| at).collect::<Vec<_>>(), [5_000, 9_000]);
}

#[test]
fn the_press_told_a_pixel_off_is_the_move_kept_from() {
    let mut kept = Kept::from((0, 1, 1000), 0);
    assert_eq!(kept.hear(&history_at(3), 4, 30), None);
    assert_eq!(kept_moves(&kept), moves(1, 3));
}

#[test]
fn a_full_history_with_none_of_it_kept_lost_the_moves_before_it() {
    let mut kept = Kept::from(moved(0), 0);
    assert_eq!(kept.hear(&history_at(100), 64, 1_000), Some(Lost::Full));
    assert_eq!(kept_moves(&kept), moves(37, 100), "what there was, kept");
}

// 🔬Surface Pro 11, 11-19: a read 218 ms after the one before, at the
// cursor while moves came, found 63 — every one newer than the newest
// kept, and none counted lost.
#[test]
fn a_read_that_found_fewer_than_64_every_one_newer_lost_the_moves_before_it() {
    let mut kept = Kept::from(moved(0), 0);
    let behind_the_newest = &history_at(100)[1..];
    assert_eq!(kept.hear(behind_the_newest, 63, 1_000), Some(Lost::Full));
    assert_eq!(kept_moves(&kept), moves(37, 99), "what there was, kept");
}

#[test]
fn a_message_takes_the_moves_through_its_own_and_leaves_the_rest() {
    let mut kept = Kept::from(moved(0), 0);
    kept.hear(&history_at(5), 6, 50);
    let taken = |taken: Option<Vec<(Move, i64)>>| {
        taken.map(|moves| moves.into_iter().map(|(at, _)| at).collect::<Vec<_>>())
    };
    assert_eq!(taken(kept.take_through(moved(3))), Some(vec![moved(3), moved(2), moved(1)]));
    assert_eq!(kept_moves(&kept), moves(4, 5), "the next messages'");
    assert_eq!(taken(kept.take_through((5, 1, 1005))), Some(vec![moved(5), moved(4)]), "a pixel off");
    assert_eq!(kept.take_through(moved(9)), None, "not kept");
}

// 🚨The UI's thread stood for 200 moves, three times the 64 Windows keeps:
// read every 50 off it, the message hands every one of them on — each at a
// time of its own, going on.
#[test]
fn a_ui_that_stood_for_200_moves_hands_all_200_each_at_its_own_time() {
    let mut kept = Kept::from(moved(0), 0);
    for newest in [50, 100, 150, 200] {
        let history = history_at(newest);
        let found = history.len() as i32;
        assert_eq!(kept.hear(&history, found, i64::from(newest) * 1_000), None, "read at {newest}");
    }
    let Told::Kept(taken) = history_for(moved(200), Some(&mut kept), |_| panic!("the OS asked")) else {
        panic!("not what was kept");
    };
    let (history, times): (Vec<Move>, Vec<i64>) = taken.into_iter().rev().unzip();
    assert_eq!(history, moves(1, 200));
    assert!(times.windows(2).all(|two| two[0] < two[1]), "each later than the one before: {times:?}");
    assert_eq!((times[0], times[199]), (1_000, 200_000));
}

// 🐞검증/서피스 12-03 (card every-path-takes-every-point-the-os-saw): the
// message tells its move at 3 a millisecond the history does not keep it
// at; what was kept up to its place is its, and the next message takes
// none of it again.
#[test]
fn a_message_told_at_another_millisecond_takes_through_the_move_kept_at_its_place() {
    let mut kept = Kept::from(moved(0), 0);
    kept.hear(&history_at(5), 6, 50);
    let taken = |taken: Option<Vec<(Move, i64)>>| {
        taken.map(|moves| moves.into_iter().map(|(at, _)| at).collect::<Vec<_>>())
    };
    assert_eq!(taken(kept.take_through((3, 0, 988))), Some(vec![moved(3), moved(2), moved(1)]));
    assert_eq!(kept_moves(&kept), moves(4, 5), "the next messages'");
    assert_eq!(taken(kept.take_through((5, 1, 988))), Some(vec![moved(5), moved(4)]), "a pixel off");
}

// A line that went over the message's place before: the move of it is the one
// made nearest to it — a pixel off and in its own two ticks before the place
// itself half a second earlier, and the later of two passes over the place.
#[test]
fn a_message_takes_through_the_pass_over_its_place_nearest_to_it_in_time() {
    let gone_over = |passes: &[Move]| {
        let mut kept = Kept::from((0, 0, 900), 0);
        kept.moves.extend(passes.iter().map(|&at| (at, 0)));
        kept
    };
    let left = |mut kept: Kept, own: Move| {
        kept.take_through(own).expect("kept");
        kept_moves(&kept)
    };
    let a_pixel_off = [(10, 0, 1000), (90, 0, 1200), (11, 0, 1500), (30, 0, 1520)];
    assert_eq!(left(gone_over(&a_pixel_off), (10, 0, 1510)), [(30, 0, 1520)]);
    let twice = [(10, 0, 1000), (90, 0, 1050), (10, 0, 1100), (90, 0, 1150)];
    assert_eq!(left(gone_over(&twice), (10, 0, 1200)), [(90, 0, 1150)]);
}

#[test]
fn a_message_told_late_and_the_next_hand_on_every_move_kept_once() {
    let mut kept = Kept::from(moved(0), 0);
    kept.hear(&history_at(5), 6, 50);
    let mut written = Some(moved(0));
    let mut drawn = Vec::new();
    for own in [(3, 0, 988), moved(5)] {
        let Told::Kept(taken) = history_for(own, Some(&mut kept), |_| (Vec::new(), -1)) else {
            panic!("{own:?} took nothing kept");
        };
        let history: Vec<Move> = taken.into_iter().map(|(at, _)| at).collect();
        let (_, moves) = hand_on(own, &history, None, &mut written);
        drawn.extend(moves.into_iter().rev());
    }
    assert_eq!(drawn, moves(1, 5));
}

#[test]
fn a_message_whose_move_was_not_kept_reads_the_os_s_own() {
    let os = |own: Move| (history_at(own.0), 6);
    let mut kept = Kept::from(moved(0), 0);
    assert_eq!(history_for(moved(5), Some(&mut kept), os), Told::Read(history_at(5), 6));
    assert_eq!(history_for(moved(5), None, os), Told::Read(history_at(5), 6), "nothing kept");
}

#[test]
fn a_press_starts_a_line_and_the_mouse_gone_from_the_view_ends_the_keeping() {
    let (left, both) = (WPARAM(0x0001), WPARAM(0x0003));
    assert_eq!(told_by(WM_LBUTTONDOWN, left, false), Some(Turn::Pressed));
    assert_eq!(told_by(WM_RBUTTONDBLCLK, WPARAM(0x0002), false), Some(Turn::Pressed));
    assert_eq!(told_by(WM_XBUTTONDOWN, WPARAM(0x0001_0020), false), Some(Turn::Pressed), "which button is no button");
    assert_eq!(told_by(WM_RBUTTONDOWN, both, false), None, "the left's line is under way");
    assert_eq!(told_by(WM_MOUSELEAVE, WPARAM(0), false), Some(Turn::Left));
    assert_eq!(told_by(WM_NCDESTROY, WPARAM(0), false), Some(Turn::Gone));
    for message in [WM_LBUTTONUP, WM_CAPTURECHANGED, WM_MOUSEMOVE] {
        assert_eq!(told_by(message, WPARAM(0), false), None, "{message:#x}: the mouse is over the view yet");
    }
    for message in [WM_LBUTTONDOWN, WM_MOUSEMOVE] {
        assert_eq!(told_by(message, left, true), Some(Turn::Followed), "{message:#x} of a pen's or a finger's");
    }
    for message in [WM_POINTERDOWN, WM_POINTERUPDATE, WM_POINTERUP] {
        assert_eq!(told_by(message, WPARAM(0), true), Some(Turn::Followed), "{message:#x}");
        assert_eq!(told_by(message, WPARAM(0), false), None, "{message:#x} of the mouse's own");
    }
}

/// What `kept` hands the message at `own`, the oldest first.
fn taken_by(kept: &mut Kept, own: Move) -> Vec<Move> {
    let Told::Kept(taken) = history_for(own, Some(kept), |_| panic!("the OS asked")) else {
        panic!("{own:?} took nothing kept");
    };
    taken.into_iter().rev().map(|(at, _)| at).collect()
}

/// `kept` once the receiver read every 40 moves of `way`, a millisecond a
/// move from `time` on, as far as it goes — what a UI that stands leaves.
/// Before them the history has the move `kept` was kept from.
fn stood_for(kept: &mut Kept, way: &[(i32, i32)], time: u32) {
    let went = way.iter().zip(time..).map(|(&(x, y), time)| (x, y, time));
    let made: Vec<Move> = std::iter::once(kept.newest).chain(went).collect();
    for read in (40..made.len()).step_by(40).chain([made.len()]) {
        let history: Vec<Move> = made[..read].iter().rev().take(64).copied().collect();
        assert_eq!(kept.hear(&history, history.len() as i32, read as i64 * 1_000), None, "read at {read}");
    }
}

// 🚨card a-press-inside-a-stall-loses-its-first-moves (🗣️유저 2026-12-25:
// 「점은 최대한 모든걸 다 받도록 하고있는거 맞나?」): the press was made 10
// moves into a stand of 300. The reads made before it was handled were let
// go of, and the OS's last 64 were all its line had till then.
#[test]
fn a_press_made_while_the_ui_stood_keeps_every_move_after_it() {
    let mut kept = Kept::from(moved(0), 0);
    let way: Vec<(i32, i32)> = (1..=300).map(|x| (x, 0)).collect();
    stood_for(&mut kept, &way, 1001);
    kept.press(moved(10));
    assert_eq!(kept_moves(&kept), moves(11, 300));
    assert_eq!(taken_by(&mut kept, moved(300)), moves(11, 300), "its line's");
}

#[test]
fn a_press_where_the_mouse_stood_keeps_every_move_after_it() {
    // At 0 since before anything was kept, pressed at 1200 ms, and gone on
    // from there: no move kept is the press's own.
    let mut kept = Kept::from((0, 0, 1000), 0);
    let away: Vec<(i32, i32)> = (1..=100).map(|n| (n * 5, 0)).collect();
    stood_for(&mut kept, &away, 1201);
    kept.press((0, 0, 1200));
    assert_eq!(kept.moves.len(), 100);
    // The way to it is none of its line's, though it was never at the
    // press's place as the history tells it.
    let mut kept = Kept::from((0, 0, 1000), 0);
    stood_for(&mut kept, &away, 1101);
    kept.press((250, 40, 1150));
    assert_eq!(kept_moves(&kept).first(), Some(&(250, 0, 1150)));
}

// A line that comes back over the place it was pressed at is not cut there.
#[test]
fn a_press_is_not_the_move_that_came_back_to_its_place() {
    let mut kept = Kept::from((0, 0, 1000), 0);
    // Out and back over 200 ms, and 100 ms on.
    let way: Vec<(i32, i32)> = (1..=300).map(|n: i32| ((100 - (n - 100).abs()) * 3, n / 250)).collect();
    stood_for(&mut kept, &way, 1201);
    kept.press((0, 0, 1200));
    assert_eq!(kept.moves.len(), 300);
}

#[test]
fn a_press_told_a_tick_off_the_move_that_took_it_there_is_that_move_s() {
    let way: Vec<(i32, i32)> = (1..=100).map(|x| (x * 5, 0)).collect();
    for off in [0, 15, u32::MAX - 14] {
        let mut kept = Kept::from((0, 0, 1000), 0);
        stood_for(&mut kept, &way, 1001);
        kept.press((251, 0, 1050_u32.wrapping_add(off)));
        assert_eq!(kept_moves(&kept).first(), Some(&(255, 0, 1051)), "told {} ms off", off as i32);
    }
}

// A quick hatching: two lines made in one stand, the second over the first.
// Each message takes its own line's moves, and no move is another's.
#[test]
fn two_lines_made_in_one_stand_are_each_handed_their_own() {
    // Here to 60, up and back over the row below, and here again to 60.
    let line = |y: i32| (0..=60).map(move |x: i32| (x * 4, y));
    let back = (1..60).rev().map(|x: i32| (x * 4, 30));
    let way: Vec<(i32, i32)> = line(0).chain(back).chain(line(0)).collect();
    let time = |nth: usize| 1000 + nth as u32;
    let (first_up, second) = (60, 120);
    let mut kept = Kept::from((0, 0, 999), 0);
    stood_for(&mut kept, &way, 1000);
    // The messages of a stand: the mouse where each button went, the last
    // told a tick off.
    kept.press((0, 0, time(0)));
    let first = taken_by(&mut kept, (240, 0, time(first_up) + 7));
    assert_eq!(first.len(), 60, "60 moves past its press: {first:?}");
    let between = taken_by(&mut kept, (0, 0, time(second)));
    assert_eq!(between.len(), 60, "over it, no button down");
    kept.press((0, 0, time(second)));
    let last = taken_by(&mut kept, (240, 0, time(second + 60)));
    assert_eq!((last.len(), last[0], kept.moves.len()), (60, (4, 0, time(second + 1)), 0));
}

// 🐞검증/서피스 2026-12-26 (card a-press-inside-a-stall-loses-its-first-moves):
// two strokes of 80 moves 5 ms apart in one stand of a second, the message of
// each at its last place and at the time of a move before it — the 28th's and
// the second's 13th. The first went straight on from there to its end, and of
// the second only 13 moves were left, or the last 64.
#[test]
fn a_message_at_its_last_move_s_place_and_an_earlier_one_s_time_takes_its_whole_line() {
    // Down and up again, twice, the second 40 to the right.
    let line = |from: i32| (0..=80).map(move |n: i32| (from + n, 100 + 3 * (40 - (n - 40).abs())));
    let between = (81..93).map(|x: i32| (x, 100));
    let way: Vec<(i32, i32)> = line(0).chain(between).chain(line(93)).collect();
    let mut kept = Kept::from((0, 100, 995), 0);
    let made: Vec<Move> = way.iter().zip(0..).map(|(&(x, y), nth)| (x, y, 1000 + 5 * nth)).collect();
    for read in (1..=made.len()).step_by(8).chain([made.len()]) {
        let history: Vec<Move> = made[..read].iter().rev().take(64).copied().collect();
        kept.hear(&history, history.len() as i32, read as i64 * 5_000);
    }
    kept.press(made[0]);
    let mut written = Some(made[0]);
    let mut drawn = |kept: &mut Kept, own: Move| {
        let taken = taken_by(kept, own);
        let history: Vec<Move> = taken.into_iter().rev().collect();
        hand_on(own, &history, None, &mut written).1.into_iter().rev().collect::<Vec<Move>>()
    };
    // Heard live till the UI stood.
    assert_eq!(drawn(&mut kept, made[20]), made[1..=20]);
    let at = |place: usize, time: usize| (made[place].0, made[place].1, made[time].2);
    assert_eq!(drawn(&mut kept, at(80, 28)), made[21..=80]);
    kept.press(made[93]);
    assert_eq!(drawn(&mut kept, at(173, 93 + 13)), made[94..=173]);
}

// …and where it goes over its place more than once after that, no further
// than the first: a line drawn short of a move or two is not another's.
#[test]
fn a_message_at_an_earlier_time_takes_through_the_first_pass_over_its_place_alone() {
    let mut kept = Kept::from((0, 0, 900), 0);
    let passes = [(50, 0, 1000), (10, 0, 1200), (90, 0, 1300), (10, 0, 1400)];
    kept.moves.extend(passes.iter().map(|&at| (at, 0)));
    assert_eq!(taken_by(&mut kept, (10, 1, 1010)), passes[..2]);
}

// What a mouse does first after a rest was made since it was last seen
// there, not spread over the rest.
#[test]
fn the_moves_after_a_rest_are_timed_since_the_mouse_was_last_seen_at_rest() {
    let mut kept = Kept::from(moved(0), 1_000);
    kept.stood_till(900_000);
    kept.hear(&history_at(4), 5, 904_000);
    let times: Vec<i64> = kept.moves.iter().map(|&(_, at)| at).collect();
    assert_eq!(times, [901_000, 902_000, 903_000, 904_000]);
    kept.stood_till(500);
    assert_eq!(kept.read_at, 904_000, "never back");
}

// It came back over the view while the UI stood: what it did elsewhere was
// not read, and is no loss of the line's.
#[test]
fn a_mouse_that_came_again_lost_nothing_of_what_it_did_elsewhere() {
    let mut kept = Kept::from(moved(0), 0);
    kept.hear(&history_at(5), 6, 5_000);
    kept.came_again(moved(200), 200_000);
    assert_eq!(kept.hear(&history_at(203), 64, 203_000), None);
    assert_eq!(kept_moves(&kept), [moves(1, 5), moves(201, 203)].concat());
    let times: Vec<i64> = kept.moves.iter().skip(5).map(|&(_, at)| at).collect();
    assert_eq!(times, [201_000, 202_000, 203_000]);
    // Told of a place it was at before the newest kept: nothing of it.
    kept.came_again(moved(100), 900_000);
    assert_eq!((kept.newest, kept.read_at), (moved(203), 203_000));
}

#[test]
fn a_leave_told_late_lets_go_of_what_was_made_by_then_alone() {
    let mut kept = Kept::from(moved(0), 0);
    kept.hear(&history_at(9), 10, 9_000);
    kept.left_at(moved(4).2);
    assert_eq!(kept_moves(&kept), moves(5, 9));
}

// Each keeping, and each time nothing is kept, is a number of its own: the
// receiver sees that what it sent before went, however soon the next came.
#[test]
fn a_keeping_is_never_the_one_before_it() {
    for keeping in [0, 1, 6, 7, u32::MAX - 1, u32::MAX] {
        for kept in [true, false] {
            let next = turned(keeping, kept);
            assert_eq!(held(next), kept, "after {keeping}");
            assert_ne!(next, keeping);
        }
    }
}
