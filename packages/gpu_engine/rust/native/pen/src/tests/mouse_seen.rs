//! What the receiver sees of the mouse (mouse_seen.rs): when its history is
//! read, when it came over the view, what is sent of it, and how often it is
//! looked at — on looks made up here.

use std::time::Duration;

use crate::mouse_kept::Read;
use crate::mouse_seen::{AWAY_EVERY, KEEP_EVERY, Look, REST_EVERY, RESTS_AFTER, Seen, Stands};
use crate::points_win::Move;

/// Nothing kept by the UI's thread, and something: two keepings.
const NONE: u32 = 2;
const HELD: u32 = 3;

/// Standing at `x`, the last input made at `tick` — looked at then.
fn at(x: i32, tick: u32) -> (Stands, i64) {
    (((x, 0), tick), i64::from(tick) * 1_000)
}

/// A read that found the mouse at each of `moves`, the newest first.
fn read_of(moves: &[Move]) -> Read {
    Read { history: moves.to_vec(), found: moves.len() as i32, since: None, at: 0 }
}

/// A look over the view, in it all along.
const OVER: fn(bool) -> bool = |_| true;
const ELSEWHERE: fn(bool) -> bool = |_| false;

/// What a look that reads finds, the mouse over the view before it.
const READ: Look = Look::Read { came_from: None };

// 🚨card a-press-inside-a-stall-loses-its-first-moves, 관제 12-25: a pen
// brought in from another window and put down while the app stood — no
// message of it was handled before its press.
#[test]
fn a_mouse_that_comes_over_the_view_is_seen_to_with_nothing_kept() {
    let mut seen = Seen::default();
    assert_eq!(seen.look(NONE, at(0, 10), ELSEWHERE), Look::Away);
    assert_eq!(seen.look(NONE, at(5, 20), ELSEWHERE), Look::Away, "what it does elsewhere is not read");
    let came = seen.look(NONE, at(9, 30), OVER);
    assert_eq!(came, Look::Read { came_from: Some(at(5, 20)) }, "from where it stood the look before");
    assert!(seen.news(read_of(&[(9, 0, 30), (7, 0, 25)])).is_some());
    assert_eq!(seen.look(NONE, at(12, 40), OVER), READ, "over it yet");
    assert_eq!(seen.look(NONE, at(90, 50), ELSEWHERE), Look::Away);
    let again = seen.look(NONE, at(20, 60), OVER);
    assert_eq!(again, Look::Read { came_from: Some(at(90, 50)) });
}

#[test]
fn whether_it_was_over_the_view_is_told_to_who_answers() {
    let mut seen = Seen::default();
    let mut told = Vec::new();
    for (x, over) in [(0, false), (1, true), (2, true), (3, false), (4, true)] {
        seen.look(NONE, at(x, 10), |was| {
            told.push(was);
            over
        });
    }
    assert_eq!(told, [false, false, true, true, false]);
}

// A line drawn out past the view's edge is read there: the UI's thread holds
// what is kept till it is told the mouse left.
#[test]
fn what_is_kept_goes_on_wherever_the_mouse_goes_till_it_is_let_go_of() {
    let mut seen = Seen::default();
    seen.look(HELD, at(0, 10), OVER);
    seen.news(read_of(&[(0, 0, 10)]));
    assert_eq!(seen.look(HELD, at(5, 20), ELSEWHERE), READ);
    seen.news(read_of(&[(5, 0, 20)]));
    assert_eq!(seen.look(HELD + 1, at(5, 20), ELSEWHERE), Look::Away, "let go of");
    assert_eq!(seen.look(HELD + 1, at(9, 30), ELSEWHERE), Look::Away);
}

#[test]
fn a_mouse_over_the_view_as_what_was_kept_is_let_go_of_comes_over_it_anew() {
    let mut seen = Seen::default();
    seen.look(HELD, at(0, 10), OVER);
    seen.news(read_of(&[(0, 0, 10)]));
    // At rest, and asked again: what was sent went.
    let mut was_told = true;
    let look = seen.look(HELD + 1, at(0, 10), |was| {
        was_told = was;
        true
    });
    assert_eq!((look, was_told), (Look::Read { came_from: Some(at(0, 10)) }, false));
    assert!(seen.news(read_of(&[(0, 0, 10)])).is_some(), "where it is, sent again");
    // Gone on meanwhile, it came from where the look before had it: what it
    // did since is timed from then.
    seen.look(HELD + 2, at(4, 20), OVER);
    seen.news(read_of(&[(4, 0, 20)]));
    assert_eq!(seen.look(HELD + 3, at(9, 30), OVER), Look::Read { came_from: Some(at(4, 20)) });
}

// 🚨The mouse lies on the canvas for as long as an app is open: its history
// is not read again while it stands, and no message comes to hear what is
// sent.
#[test]
fn a_mouse_at_rest_is_not_read_again_and_sends_nothing() {
    let mut seen = Seen::default();
    seen.look(HELD, at(3, 10), OVER);
    assert_eq!(seen.look(HELD, at(3, 10), OVER), READ, "not read yet");
    let here = read_of(&[(3, 0, 10)]);
    assert_eq!(seen.news(here.clone()), Some(here.clone()), "where it is");
    assert_eq!(seen.look(HELD, at(3, 10), OVER), Look::Still);
    // A key: something was input, and no move is new.
    assert_eq!(seen.look(HELD, at(3, 90), OVER), READ);
    assert_eq!(seen.news(here.clone()), None);
    assert_eq!(seen.look(HELD, at(3, 90), OVER), Look::Still);
    assert_eq!(seen.look(HELD, at(4, 90), OVER), READ, "moved in the last input's own tick");
    assert_eq!(seen.news(read_of(&[])), None, "refused");
    assert_eq!(seen.look(HELD, at(4, 90), OVER), READ, "so it is read again");
    let went = read_of(&[(4, 0, 95), (3, 0, 10)]);
    assert_eq!(seen.news(went.clone()), Some(went.clone()));
    // The keeping after it hears where the mouse is, though it stood.
    assert_eq!(seen.look(HELD + 2, at(4, 90), OVER), READ);
    assert_eq!(seen.news(went.clone()), Some(went));
}

#[test]
fn a_key_is_none_of_a_mouse_s_elsewhere() {
    let mut seen = Seen::default();
    seen.look(NONE, at(3, 10), ELSEWHERE);
    assert_eq!(seen.look(NONE, at(3, 90), |_| panic!("asked")), Look::Still);
}

/// How many looks of `seen` at a mouse standing `now` come round as soon as
/// the first does, and how soon the one after them.
fn looks_till_it_rests(seen: &mut Seen, keeping: u32, now: (Stands, i64), over: fn(bool) -> bool) -> (u32, Duration) {
    let first = seen.next();
    let mut looks = 0;
    while seen.next() == first && looks < 1_000 {
        seen.look(keeping, now, over);
        looks += 1;
    }
    (looks, seen.next())
}

#[test]
fn a_mouse_at_rest_is_looked_at_less_often_till_it_goes_on() {
    let mut seen = Seen::default();
    seen.look(HELD, at(3, 10), OVER);
    seen.news(read_of(&[(3, 0, 10)]));
    assert_eq!(seen.next(), KEEP_EVERY);
    assert_eq!(looks_till_it_rests(&mut seen, HELD, at(3, 10), OVER), (RESTS_AFTER, REST_EVERY));
    seen.look(HELD, at(4, 20), OVER);
    assert_eq!(seen.next(), KEEP_EVERY);
    // A keeping of its own is no rest, though the mouse is still.
    looks_till_it_rests(&mut seen, HELD, at(4, 20), OVER);
    seen.look(HELD + 2, at(4, 20), OVER);
    assert_eq!(seen.next(), KEEP_EVERY);
    // Elsewhere, less often yet; and over the view with nothing kept, as
    // often as with it.
    let mut seen = Seen::default();
    seen.look(NONE, at(3, 10), ELSEWHERE);
    assert_eq!(seen.next(), REST_EVERY);
    assert_eq!(looks_till_it_rests(&mut seen, NONE, at(3, 10), ELSEWHERE), (RESTS_AFTER, AWAY_EVERY));
    seen.look(NONE, at(4, 20), OVER);
    assert_eq!(seen.next(), KEEP_EVERY);
    // Read by nobody else, a 1 kHz mouse's moves are in the history yet.
    assert!(REST_EVERY.as_millis() < 64);
}
