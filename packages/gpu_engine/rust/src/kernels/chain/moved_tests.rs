//! The law that reads each pixel from another place round a centre — fx
//! Twirl, Spherize and Bulge — on a real GPU, checked against where its
//! shader's head says a pixel is read from.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{MOVED_NAMED, Moved, moved_words};
use crate::testing::assert_pinned;

/// A move as the app names it: the pixels nearer `centre` than `reach`,
/// across and down, each read from what `read` says of how far out it lies,
/// 0…1 — how many times its own way from the centre, and how many times that
/// way a quarter turned —, no farther than `past` pixels past them.
fn named(centre: [f64; 2], reach: [f64; 2], past: i32, read: impl Fn(f64) -> [f64; 2]) -> [u32; MOVED_NAMED] {
    let steps = (MOVED_NAMED - 9) / 2 - 1;
    let [centre_x, centre_y] = centre.map(|at| (at * 1024.0).round() as i32);
    let [across, down] = reach.map(|reach| (steps as f64 * 65536.0 / reach).round() as i32);
    let [left, top] = [0, 1].map(|way| (centre[way] - reach[way]).ceil() as i32);
    let [right, bottom] = [0, 1].map(|way| (centre[way] + reach[way]).floor() as i32 + 1);
    let mut words = vec![centre_x, centre_y, across, down, left, top, right, bottom, past];
    for step in 0..=steps {
        words.extend(read(step as f64 / steps as f64).map(|times| (times * f64::from(1 << 24)).round() as i32));
    }
    let words: Vec<u32> = words.into_iter().map(|word| word as u32).collect();
    words.try_into().expect("a move's words")
}

fn moved(centre: [f64; 2], reach: [f64; 2], read: impl Fn(f64) -> [f64; 2]) -> Moved {
    moved_words(named(centre, reach, 1, read)).expect("a move")
}

/// What `law` makes of `picture`, handed it from tiles.
fn made(law: Moved, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    held(&chained(tiles(&picture), &[Op::Colour(Colour::Moved(law))]).expect("chain"))
}

/// [`made`] at each of `asked`.
fn made_at(law: Moved, picture: impl Fn(i32, i32) -> u32, asked: &[(i32, i32)]) -> Vec<u32> {
    let out = made(law, picture);
    let at = |asked: &(i32, i32)| pixels().position(|pixel| pixel == *asked).expect("a pixel of the tiles");
    asked.iter().map(|asked| out[at(asked)]).collect()
}

/// A colour of its own for each pixel, and one alpha in seven: none is one
/// of them.
fn ink(x: i32, y: i32) -> u32 {
    let alpha = [255, 255, 128, 0, 200, 255, 17][((x / 5 + y / 3).rem_euclid(7)) as usize];
    if alpha == 0 { 0 } else { rgba((x * 7 & 255) as u32, (x * y & 255) as u32, (y * 5 & 255) as u32, alpha) }
}

fn grey(value: i32) -> u32 {
    rgba(value as u32, value as u32, value as u32, 255)
}

/// Read from where it lies, every pixel is what it was: wherever the centre
/// is among them, and whatever alpha it has.
#[test]
fn what_is_moved_nowhere_is_as_it_was() {
    let still = moved([30.25, 31.5], [20.5, 12.25], |_| [1.0, 0.0]);
    let put = made(still, ink);
    for ((x, y), put) in pixels().zip(put) {
        assert_eq!(put, ink(x, y), "({x}, {y})");
    }
}

/// A quarter turned each, those nearer than 20.5 pixels — which none lies
/// at —: a pixel to the right of the centre is read from under it, and one
/// farther from where it lies.
#[test]
fn a_pixel_nearer_than_its_reach_is_read_a_quarter_round() {
    let put = made(moved([30.0, 31.0], [20.5, 20.5], |_| [0.0, 1.0]), ink);
    for ((x, y), put) in pixels().zip(put) {
        let (across, down) = (x - 30, y - 31);
        let inside = across * across + down * down <= 420;
        let from = if inside { (30 - down, 31 + across) } else { (x, y) };
        assert_eq!(put, ink(from.0, from.1), "({x}, {y})");
    }
}

/// Half as far as it lies: between two pixels half of each, between four a
/// quarter — premultiplied, and nothing where nothing lies.
#[test]
fn a_pixel_read_between_others_is_what_lies_between_them() {
    let half = || moved([30.0, 30.0], [20.0, 20.0], |_| [0.5, 0.0]);
    let slope = |x: i32, y: i32| grey((x - 20) * 8 + (y - 20) * 4);
    assert_eq!(slope(30, 30), grey(120), "⛔premise");
    let asked = [(30, 30), (34, 30), (33, 30), (30, 33), (31, 31), (27, 29)];
    let got = made_at(half(), slope, &asked);
    assert_eq!(got, [120, 136, 132, 126, 126, 106].map(grey));

    let lone = |x: i32, y: i32| if (x, y) == (31, 30) { rgba(200, 100, 50, 200) } else { 0 };
    let got = made_at(half(), lone, &[(32, 30), (33, 30), (33, 31), (34, 30)]);
    assert_eq!(got, [rgba(200, 100, 50, 200), rgba(200, 100, 50, 100), rgba(200, 100, 50, 50), 0]);
}

/// How far out a pixel lies says how far in it is read from, every way — as
/// far across as twice as far down, where its reach is; past that it is as
/// it was, the corners of what moves too.
#[test]
fn how_far_out_a_pixel_lies_says_where_it_is_read_from() {
    let slope = |x: i32, y: i32| grey((x - 14) * 4 + (y - 14) * 3);
    let out = || moved([30.0, 30.0], [16.0, 8.0], |out| [out, 0.0]);
    // Of 8, a half; of 6 three eighths, 2.25; of 4 down a half; and past it.
    let asked = [(38, 30), (36, 30), (22, 30), (30, 34), (30, 26), (45, 37), (46, 30), (30, 38)];
    let got = made_at(out(), slope, &asked);
    let from = [(34, 30), (32, 30), (26, 30), (30, 32), (30, 28), (45, 37), (46, 30), (30, 38)];
    let mut want = from.map(|(x, y)| slope(x, y));
    want[1] = grey(112 + 9);
    assert_eq!(slope(30, 30), grey(112), "⛔premise");
    assert_eq!(got, want);
}

/// Between two of the table's steps it is a line: four pixels a step, none
/// of its way at the centre and four times it at the first.
#[test]
fn between_two_steps_the_table_is_a_line() {
    let step = |out: f64| (out * 2048.0).round();
    let law = moved([30.0, 30.0], [8192.0, 8192.0], |out| [if step(out) == 0.0 { 0.0 } else { 4.0 }, 0.0]);
    let slope = |x: i32, _: i32| grey((x - 30) * 5 + 100);
    let got = made_at(law, slope, &[(30, 30), (31, 30), (32, 30), (33, 30), (34, 30), (26, 30)]);
    assert_eq!(got, [100, 105, 120, 145, 180, 20].map(grey));
}

#[test]
fn it_reads_all_that_those_that_move_are_read_from() {
    let law = moved_words(named([30.5, 40.0], [10.0, 5.0], 3, |_| [1.0, 0.0])).expect("a move");
    // Those that move: 21 to 40, and 35 to 45.
    assert_eq!(law.reads([0, 0, 21, 100]), [0, 0, 21, 100]);
    assert_eq!(law.reads([0, 0, 22, 36]), [0, 0, 44, 49]);
    assert_eq!(law.reads([40, 45, 60, 46]), [18, 32, 60, 49]);
    assert_eq!(law.reads([41, 40, 60, 41]), [41, 40, 60, 41]);
    assert_eq!(law.reads([30, 46, 31, 50]), [30, 46, 31, 50]);
    assert_eq!(law.reads([30, 0, 31, 35]), [30, 0, 31, 35]);
}

#[test]
fn what_its_sums_do_not_hold_is_refused() {
    let good = named([30.0, 30.0], [100.0, 100.0], 1, |_| [7.9, -7.9]);
    assert!(moved_words(good).is_some());
    let refused = |at: usize, word: i32| {
        let mut words = good;
        words[at] = word as u32;
        moved_words(words).is_none()
    };
    let far = (1 << 16) + 100;
    for (at, word) in [(0, far * 1024), (1, -far * 1024), (2, 0), (3, -5), (2, 1 << 23), (3, 1 << 23)] {
        assert!(refused(at, word), "word {at} at {word}");
    }
    // None that move, one farther than a place is counted, and past those.
    for (at, word) in [(4, 131), (5, 131), (6, -70), (7, -70), (8, -1), (8, 1 << 15)] {
        assert!(refused(at, word), "word {at} at {word}");
    }
    for at in [9, 10, MOVED_NAMED - 1] {
        assert!(refused(at, 8 << 24) && refused(at, -(8 << 24)), "word {at}");
    }
    // Far off the tiles, and all about them alike.
    let off = |by: i32| moved_words(named([f64::from(by), 30.0], [100.0, 100.0], 1, |_| [1.0, 0.0]));
    assert!(off((1 << 20) - 102).is_some() && off((1 << 20) - 100).is_none());
    assert!(off(101 - (1 << 20)).is_some() && off(100 - (1 << 20)).is_none());
}

/// Turned and drawn in and out at once, the centre between pixels, over ink
/// of every alpha: the ledger's.
#[test]
fn every_device_runs_the_pinned_move() {
    let read = |out: f64| {
        let [near, turn] = [1.0 - 1.4 * (1.0 - out) * out, 3.0 * (1.0 - out)];
        [near * turn.cos(), near * turn.sin()]
    };
    let laws = [
        Op::Colour(Colour::Moved(moved([41.3, 28.8], [70.2, 38.6], read))),
        Op::Colour(Colour::Moved(moved([-20.0, 90.5], [33.0, 33.0], |out| [1.9 - 0.9 * out, 0.0]))),
    ];
    let words = held(&chained(tiles(ink), &laws).expect("chain"));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/moved", &bytes);
}
