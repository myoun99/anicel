//! The law that reads each pixel from another place — fx Twirl, Spherize,
//! Bulge, Ripple, Wave Warp and Optics Compensation — on a real GPU, checked
//! against where its shader's head says a pixel is read from.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{MOVED_NAMED, MOVED_WORDS, Moved, moved_words};
use crate::testing::assert_pinned;

/// The table's steps, and those of what a move is let go of by.
const STEPS: usize = 2048;
const EASE: usize = MOVED_WORDS + 2 * (STEPS + 1);

/// A move as the app names it: the pixels nearer `centre` than `reach`,
/// across and down, each read from what `read` says of how far out it lies,
/// 0…1 — how many times its own way from the centre, and how many times that
/// way a quarter turned —, no farther than `past` pixels past them.
fn named(centre: [f64; 2], reach: [f64; 2], past: i32, read: impl Fn(f64) -> [f64; 2]) -> [u32; MOVED_NAMED] {
    said(centre, reach, past, |out| read(out).map(|times| times * f64::from(1 << 24)))
}

/// [`named`], the table's numbers `read` as they lie there.
fn said(centre: [f64; 2], reach: [f64; 2], past: i32, read: impl Fn(f64) -> [f64; 2]) -> [u32; MOVED_NAMED] {
    let [centre_x, centre_y] = centre.map(|at| (at * 1024.0).round() as i32);
    let [across, down] = reach.map(|reach| (STEPS as f64 * 65536.0 / reach).round() as i32);
    let [left, top] = [0, 1].map(|way| (centre[way] - reach[way]).ceil() as i32);
    let [right, bottom] = [0, 1].map(|way| (centre[way] + reach[way]).floor() as i32 + 1);
    let mut words = vec![centre_x, centre_y, across, down, left, top, right, bottom, past, FAR];
    words.resize(MOVED_WORDS, 0);
    for step in 0..=STEPS {
        words.extend(read(step as f64 / STEPS as f64).map(|said| said.round() as i32));
    }
    words.resize(MOVED_NAMED, 65536);
    let words: Vec<u32> = words.into_iter().map(|word| word as u32).collect();
    words.try_into().expect("a move's words")
}

/// As far from itself as the words let a pixel be read.
const FAR: i32 = (1 << 20) - 1;

/// `named` with each word `other` names in its place.
fn but(mut named: [u32; MOVED_NAMED], other: &[(usize, i32)]) -> [u32; MOVED_NAMED] {
    for &(at, word) in other {
        named[at] = word as u32;
    }
    named
}

/// The tenth word's bits (moved.wgsl), and that word.
const HOW: usize = 10;
const LINE: i32 = 1;
const PIXELS: i32 = 2;
const OUTWARD: i32 = 4;
const NOTHING: i32 = 8;
const LEFT: i32 = 16;
const TOP: i32 = 32;
const RIGHT: i32 = 64;
const BOTTOM: i32 = 128;
const LESSER: i32 = 256;
const MIDDLE: i32 = 512;

/// A push of what `read` says of each step out from (30, 30), 40 pixels and
/// a bit to the last, in pixels.
fn pushed(how: i32, read: impl Fn(f64) -> [f64; 2]) -> [u32; MOVED_NAMED] {
    let pixels = |out| read(out).map(|pixels| pixels * 16384.0);
    but(said([30.0, 30.0], [40.01, 40.01], 9, pixels), &[(HOW, how)])
}

/// And of each step of a line that begins at the picture's corner: `across`
/// and `down` steps a pixel, everywhere.
fn along([across, down]: [i32; 2], read: impl Fn(f64) -> [f64; 2]) -> [u32; MOVED_NAMED] {
    let everywhere = [(4, -500), (5, -500), (6, 500), (7, 500)];
    let line = [(0, 0), (1, 0), (2, across * 65536), (3, down * 65536)];
    but(but(pushed(LINE | PIXELS, read), &line), &everywhere)
}

fn law(named: [u32; MOVED_NAMED]) -> Moved {
    moved_words(named).expect("a move")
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
pub(super) fn ink(x: i32, y: i32) -> u32 {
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

/// Pushed by pixels, a pixel nearer than the reach is read from as many away,
/// whichever way it lies from the centre.
#[test]
fn a_push_is_as_many_pixels_wherever_a_pixel_lies() {
    let put = made(law(pushed(PIXELS, |_| [3.0, -2.0])), ink);
    for ((x, y), put) in pixels().zip(put).filter(|((_, y), _)| *y >= 2) {
        let inside = (x - 30).pow(2) + (y - 30).pow(2) <= 1600;
        let from = if inside { (x + 3, y - 2) } else { (x, y) };
        assert_eq!(put, ink(from.0, from.1), "({x}, {y})");
    }
}

/// Outward, a pixel is read from as much farther from the centre than it
/// lies, and one at the centre from where it is; between two steps of the
/// table a push is a line.
#[test]
fn a_push_outward_goes_the_way_a_pixel_lies() {
    let asked = [(30, 30), (37, 30), (30, 24), (22, 30), (33, 34), (24, 22), (18, 35), (42, 25)];
    let got = made_at(law(pushed(OUTWARD, |_| [5.0, 0.0])), ink, &asked);
    // Three across and four down is five out, and so on.
    let from = [(30, 30), (42, 30), (30, 19), (17, 30), (36, 38), (21, 18)];
    assert_eq!(got[..6], from.map(|(x, y)| ink(x, y)));

    // Twelve across and five down is thirteen: inward by thirteen halves.
    let slope = |x: i32, y: i32| grey(3 * (x - 10) + 2 * (y - 10));
    let got = made_at(law(pushed(OUTWARD, |_| [-6.5, 7.0])), slope, &asked[6..]);
    let halfway = |x: i32, y: i32| (3 * (x + 10) + 2 * (y + 10) + 1) / 2;
    assert_eq!(got, [halfway(18, 35), halfway(42, 25)].map(grey));

    // As far out as twice its own way in, and half that at half a step.
    let step = |out: f64| (out * 2048.0).round();
    let near = |out: f64| [if step(out) == 0.0 { 0.0 } else { 8.0 }, 0.0];
    let wide = but(pushed(OUTWARD, near), &[(2, 32768), (3, 32768), (4, 28), (6, 33)]);
    assert_eq!(made_at(law(wide), slope, &[(31, 30), (32, 30)]), [slope(35, 30), slope(40, 30)]);
}

/// Along a line the table begins again where it ends, before the line's
/// beginning as after it, as far on as its words say.
#[test]
fn along_a_line_the_table_goes_over_and_over() {
    // Sixteen pixels to the table: each reads as many down as it is on.
    let steps = |out: f64| [0.0, (out * 16.0).floor()];
    let put = made(law(along([128, 0], steps)), ink);
    let on = made(law(but(along([128, 0], steps), &[(11, 3 * 128 * 65536)])), ink);
    for (((x, y), put), on) in pixels().zip(put).zip(on) {
        if y < 240 {
            assert_eq!(put, ink(x, y + x.rem_euclid(16)), "({x}, {y})");
            assert_eq!(on, ink(x, y + (x + 3).rem_euclid(16)), "({x}, {y}) three on");
        }
    }
    // Aslant, each pixel across and each two down are one on.
    let put = made(law(along([128, -64], steps)), ink);
    for ((x, y), put) in pixels().zip(put).filter(|((_, y), _)| y % 2 == 0 && *y < 240) {
        assert_eq!(put, ink(x, y + (x - y / 2).rem_euclid(16)), "({x}, {y})");
    }
}

/// Where the table ends there may be nothing, and past what moves the
/// picture is as it was still.
#[test]
fn past_the_tables_end_there_is_nothing_where_it_says_so() {
    let put = made(law(pushed(PIXELS | NOTHING, |_| [0.0, 0.0])), ink);
    for ((x, y), put) in pixels().zip(put) {
        let (across, down) = (x - 30, y - 30);
        let boxed = across.abs() <= 40 && down.abs() <= 40;
        let round = across.pow(2) + down.pow(2) <= 1600;
        assert_eq!(put, if round || !boxed { ink(x, y) } else { 0 }, "({x}, {y})");
    }
}

/// However far past it a pixel lies: one a table a pixel wide would take
/// round to its start again is past it still, across and down.
#[test]
fn a_pixel_far_past_the_table_is_past_it() {
    let small = [(2, 2048 * 65536), (3, 2048 * 65536), (4, -128), (5, 0), (6, 256), (7, 256)];
    let put = made(law(but(pushed(PIXELS | NOTHING, |_| [1.0, 0.0]), &small)), |_, _| grey(200));
    for (at, put) in pixels().zip(put) {
        assert_eq!(put, if at == (30, 30) { grey(200) } else { 0 }, "{at:?}");
    }
    // And one whose way down alone is short of it.
    let flat = [(2, 1 << 30), (3, 1), (4, -128), (5, 0), (6, 256), (7, 256)];
    let put = made(law(but(pushed(PIXELS | NOTHING, |_| [1.0, 0.0]), &flat)), |_, _| grey(200));
    for (at, put) in pixels().zip(put) {
        assert_eq!(put, if at.0 == 30 { grey(200) } else { 0 }, "{at:?}");
    }
}

/// A move is let go of towards the sides its words name, over as much of the
/// paper as they say: across and down each of what the other leaves.
#[test]
fn a_move_is_let_go_of_towards_the_papers_sides() {
    let slope = |x: i32, y: i32| grey(100 + (x - 30) + 2 * (y - 30));
    // From 10 to 60 across and 14 to 54 down, whole 16 and 8 pixels in; a
    // push of sixteen across.
    let paper = [(12, 10 << 10), (13, 14 << 10), (14, 60 << 10), (15, 54 << 10), (16, 1 << 20), (17, 1 << 21)];
    let kept = |sides: i32| {
        let law = law(but(pushed(PIXELS | sides, |_| [16.0, 0.0]), &paper));
        let asked = [(14, 34), (52, 34), (34, 16), (34, 53), (26, 34), (18, 18), (10, 34), (8, 34)];
        let got = made_at(law, slope, &asked);
        let by = |at: usize| (got[at] & 255) as i32 - (slope(asked[at].0, asked[at].1) & 255) as i32;
        std::array::from_fn::<i32, 8, _>(by)
    };
    assert_eq!(kept(0), [16; 8]);
    assert_eq!(kept(LEFT), [4, 16, 16, 16, 16, 8, 0, 0]);
    assert_eq!(kept(RIGHT), [16, 8, 16, 16, 16, 16, 16, 16]);
    assert_eq!(kept(TOP), [16, 16, 4, 16, 16, 8, 16, 16]);
    assert_eq!(kept(BOTTOM), [16, 16, 16, 2, 16, 16, 16, 16]);
    assert_eq!(kept(LEFT | TOP | RIGHT | BOTTOM), [4, 8, 4, 2, 16, 4, 0, 0]);
}

/// Or the lesser of the two alone, as its ease says it: here the whole of it
/// till halfway, and less and less to a quarter.
#[test]
fn the_lesser_of_two_sides_is_eased() {
    let slope = |x: i32, y: i32| grey(100 + (x - 30) + 2 * (y - 30));
    let paper = [(12, 10 << 10), (13, 14 << 10), (14, 60 << 10), (15, 54 << 10), (16, 1 << 20), (17, 1 << 21)];
    let mut words = but(pushed(PIXELS | LEFT | TOP | LESSER, |_| [16.0, 0.0]), &paper);
    for (at, word) in words[EASE..].iter_mut().enumerate() {
        *word = if at < 64 { at as u32 * 1024 } else { 65536 - (at as u32 - 64) * 768 };
    }
    let asked = [(14, 34), (18, 18), (18, 34), (22, 34), (40, 34), (10, 34)];
    let got = made_at(law(words), slope, &asked);
    let by: Vec<i32> =
        asked.iter().zip(got).map(|(&(x, y), put)| (put & 255) as i32 - (slope(x, y) & 255) as i32).collect();
    // A quarter, a half, a half, three, the whole and none.
    assert_eq!(by, [8, 16, 16, 10, 4, 0]);
}

/// Towards the middle by how far from it a pixel lies, twice over.
#[test]
fn a_move_is_let_go_of_towards_the_middle() {
    let slope = |x: i32, y: i32| grey(100 + (x - 30) + 2 * (y - 30));
    let middle = [(12, 30 << 10), (13, 30 << 10), (16, 1 << 20), (17, 1 << 20)];
    let law = law(but(pushed(PIXELS | MIDDLE, |_| [16.0, 0.0]), &middle));
    let asked = [(30, 30), (38, 30), (30, 18), (22, 22), (46, 30), (42, 42)];
    let got = made_at(law, slope, &asked);
    let by: Vec<i32> =
        asked.iter().zip(got).map(|(&(x, y), put)| (put & 255) as i32 - (slope(x, y) & 255) as i32).collect();
    assert_eq!(by, [0, 4, 9, 8, 16, 16]);
}

/// None that moves is read from farther than its words say it is from
/// itself, however far those that move reach.
#[test]
fn it_reads_no_farther_round_what_it_puts_than_a_pixel_is_read_from() {
    let law = law(but(named([30.5, 40.0], [10.0, 5.0], 3, |_| [1.0, 0.0]), &[(9, 4)]));
    // Those that move: 21 to 40, and 35 to 45.
    assert_eq!(law.reads([30, 39, 32, 41]), [26, 35, 36, 45]);
    assert_eq!(law.reads([22, 36, 39, 44]), [18, 32, 43, 48]);
    assert_eq!(law.reads([0, 0, 22, 36]), [0, 0, 26, 40]);
    assert_eq!(law.reads([39, 44, 60, 60]), [35, 40, 60, 60]);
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
    for (at, word) in [(0, far * 1024), (1, -far * 1024), (2, 0), (3, -5)] {
        assert!(refused(at, word), "word {at} at {word}");
    }
    // None that move, one farther than a place is counted, and past those.
    for (at, word) in [(4, 131), (5, 131), (6, -70), (7, -70), (8, -1), (8, 1 << 20), (9, -1), (9, 1 << 20)] {
        assert!(refused(at, word), "word {at} at {word}");
    }
    for at in [MOVED_WORDS, MOVED_WORDS + 1, EASE - 1] {
        assert!(refused(at, 8 << 24) && refused(at, -(8 << 24)), "word {at}");
    }
    assert!(!refused(EASE, 65536) && refused(EASE, 65537) && refused(MOVED_NAMED - 1, -1));
    // Far off the tiles, and all about them alike.
    let off = |by: i32| moved_words(named([f64::from(by), 30.0], [100.0, 100.0], 1, |_| [1.0, 0.0]));
    assert!(off((1 << 20) - 102).is_some() && off((1 << 20) - 100).is_none());
    assert!(off(101 - (1 << 20)).is_some() && off(100 - (1 << 20)).is_none());
}

#[test]
fn a_way_it_does_not_go_is_refused() {
    let goes = |how: i32| {
        let paper = [(12, 0), (13, 0), (14, 1 << 20), (15, 1 << 20), (16, 1), (17, 1)];
        moved_words(but(pushed(how, |_| [1.0, 0.0]), &paper)).is_some()
    };
    let every = [0, PIXELS, OUTWARD, LINE | PIXELS, NOTHING, OUTWARD | NOTHING, MIDDLE, LEFT, BOTTOM | LESSER];
    assert!(every.into_iter().all(goes));
    let none = [
        1024,
        PIXELS | OUTWARD,
        LINE,
        LINE | OUTWARD,
        LINE | PIXELS | NOTHING,
        LESSER,
        MIDDLE | LESSER,
        MIDDLE | TOP,
    ];
    for how in none {
        assert!(!goes(how), "{how}");
    }
}

/// A push takes more in its table than a turn, and a line goes on past where
/// a centre holds; what a move is let go of by has to be there.
#[test]
fn what_a_push_holds_is_its_own() {
    let holds = |how: i32, other: &[(usize, i32)]| {
        let paper = [(12, 0), (13, 0), (14, 1 << 20), (15, 1 << 20), (16, 1), (17, 1)];
        moved_words(but(but(pushed(how, |_| [1.0, 0.0]), &paper), other)).is_some()
    };
    let most = (1 << 29) - 1;
    assert!(holds(PIXELS, &[(MOVED_WORDS, most), (EASE - 1, -most)]));
    assert!(!holds(PIXELS, &[(MOVED_WORDS, most + 1)]) && !holds(OUTWARD, &[(EASE - 1, -most - 1)]));
    // Far from where it begins, a line still goes; back along it too.
    let far = [(0, -(1 << 30) + 1), (3, -(1 << 30))];
    assert!(holds(LINE | PIXELS, &far) && !holds(PIXELS, &far[..1]) && !holds(PIXELS, &far[1..]));
    assert!(!holds(LINE | PIXELS, &[(0, -(1 << 30))]) && !holds(LINE | PIXELS, &[(6, 1 << 20)]));
    for (at, word) in [(12, 1 << 30), (13, -(1 << 30)), (14, 1 << 30), (15, 1 << 30), (16, 0), (17, -1)] {
        for how in [LEFT, MIDDLE, BOTTOM] {
            assert!(!holds(PIXELS | how, &[(at, word)]), "word {at} at {word} by {how}");
        }
        assert!(holds(PIXELS, &[(at, word)]), "word {at} at {word} of none let go");
    }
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

/// And pushed: rings that run outward from between pixels, let go of towards
/// two sides, eased, and a slanted wave let go of towards the middle.
#[test]
fn every_device_runs_the_pinned_push() {
    let rings = |out: f64| [6.5 * (1.0 - out) * (out * 40.0).cos(), 0.0];
    let paper = [(12, -40 << 10), (13, 3 << 10), (14, 100 << 10), (15, 120 << 10), (16, 400_000), (17, 600_000)];
    let mut ringed = but(pushed(OUTWARD | RIGHT | TOP | LESSER, rings), &paper);
    for (at, word) in ringed[EASE..].iter_mut().enumerate() {
        *word = (at * at * 4) as u32;
    }
    let centre = [(0, 31_233), (1, 29_441), (2, 2_097_152), (3, 1_398_101), (4, -30), (6, 90), (7, 120)];
    let wave = along([37, -21], |on| [2.5, 9.25].map(|high| high * (on * std::f64::consts::TAU).sin()));
    let middle = [(HOW, LINE | PIXELS | MIDDLE), (11, 12_345_678), (12, 20 << 10), (13, 70 << 10), (16, 300_000), (17, 300_000)];
    let laws = [but(ringed, &centre), but(wave, &middle)].map(|named| Op::Colour(Colour::Moved(law(named))));
    let words = held(&chained(tiles(ink), &laws).expect("chain"));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/pushed", &bytes);
}
