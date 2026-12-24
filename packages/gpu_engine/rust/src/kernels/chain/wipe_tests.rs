//! What a wipe leaves of a picture — fx Linear Wipe, Radial Wipe, Venetian
//! Blinds and Iris Wipe — on a real GPU, by what wipe.wgsl's head says is
//! hidden.

use super::tests::{chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{MATTE_WORDS, WIPE_NAMED, WIPE_WORDS, matte_words, wipe_words};

const LINE: u32 = 0;
const SECTOR: u32 = 1;
const STRIPES: u32 = 2;
const STAR: u32 = 3;

/// All the pixels the tiles hold.
const ALL: [i32; 4] = [-128, 0, 256, 256];

/// A wipe as the app names it: what it `hides` of `paper`, from `place`, by
/// two pairs of numbers as they lie in its words.
struct Named {
    hides: u32,
    alone: bool,
    paper: [i32; 4],
    place: [f64; 2],
    first: [i32; 2],
    other: [i32; 2],
    either: bool,
    table: Vec<i32>,
}

impl Named {
    fn of(hides: u32, place: [f64; 2]) -> Self {
        Self { hides, alone: false, paper: ALL, place, first: [0; 2], other: [0; 2], either: false, table: vec![] }
    }

    /// Past a line through `place`, the way `way`.
    fn line(place: [f64; 2], way: [f64; 2]) -> Self {
        Self { first: whole(way), ..Self::of(LINE, place) }
    }

    /// Past both of two edges through `place`, or past either.
    fn sector(place: [f64; 2], [first, other]: [[f64; 2]; 2], either: bool) -> Self {
        Self { first: whole(first), other: whole(other), either, ..Self::of(SECTOR, place) }
    }

    /// `hidden` of every `each` pixels along `way`.
    fn stripes(place: [f64; 2], way: [f64; 2], each: f64, hidden: f64) -> Self {
        let parts = |pixels: f64| (pixels * 1024.0) as i32;
        Self { first: whole(way), other: [parts(each), parts(hidden)], ..Self::of(STRIPES, place) }
    }

    /// A star of so many corners, the first straight up: `outer` out, and
    /// `inner` between two.
    fn star(place: [f64; 2], corners: i32, outer: f64, inner: f64) -> Self {
        let mut table = vec![];
        for half in 0..2 * corners {
            let at = |half: i32| {
                let turn = std::f64::consts::PI * f64::from(half) / f64::from(corners);
                let out = if half % 2 == 0 { outer } else { inner };
                [turn.sin() * out, -turn.cos() * out]
            };
            let (from, to) = (at(half), at(half + 1));
            let edge = [to[0] - from[0], to[1] - from[1]];
            let long = edge[0].hypot(edge[1]);
            let past = [edge[1] / long, -edge[0] / long];
            let ray = std::f64::consts::PI * f64::from(half) / f64::from(corners);
            table.extend(whole([ray.sin(), -ray.cos()]));
            table.extend(whole(past));
            table.push(((from[0] * past[0] + from[1] * past[1]) * 1024.0).round() as i32);
        }
        Self { other: [corners, 0], table, ..Self::of(STAR, place) }
    }

    fn words(&self) -> [u32; WIPE_NAMED] {
        let place = self.place.map(|at| (at * 1024.0).round() as i32);
        let mut words = vec![self.hides as i32, i32::from(self.alone)];
        words.extend(self.paper);
        words.extend(place);
        words.extend(self.first);
        words.extend(self.other);
        words.push(i32::from(self.either));
        words.extend(&self.table);
        words.resize(WIPE_NAMED, 0);
        let words: Vec<u32> = words.into_iter().map(|word| word as u32).collect();
        words.try_into().expect("a wipe's words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Wipe(wipe_words(self.words()).expect("a wipe")))
    }

    /// How opaque it leaves white, pixel by pixel.
    fn left(&self) -> impl Fn(i32, i32) -> u32 + use<> {
        let white = tiles(|_, _| rgba(255, 255, 255, 255));
        let out = held(&chained(white, &[self.op()]).expect("chain"));
        move |x, y| out[(y * 384 + x + 128) as usize] >> 24
    }
}

fn whole(way: [f64; 2]) -> [i32; 2] {
    way.map(|by| (by * 65536.0).round() as i32)
}


/// A colour of its own for each pixel, and one alpha in four: none is one of
/// them.
fn ink(x: i32, y: i32) -> u32 {
    let alpha = [255, 0, 128, 40][(x * 3 + y).rem_euclid(4) as usize];
    if alpha == 0 { 0 } else { rgba((x & 255) as u32, (y & 255) as u32, 77, alpha) }
}

/// A pixel is left whole before the line and not at all past it, its colour
/// its own; one the line crosses, as much as lies before it.
#[test]
fn a_line_hides_what_lies_past_it() {
    let out = held(&chained(tiles(ink), &[Named::line([30.25, 9.0], [1.0, 0.0]).op()]).expect("chain"));
    for ((x, y), out) in pixels().zip(out) {
        let own = ink(x, y) >> 24;
        let alpha = if x < 30 { own } else if x == 30 { (own + 2) / 4 } else { 0 };
        let left = if alpha == 0 { 0 } else { ink(x, y) & 0xff_ffff | alpha << 24 };
        assert_eq!(out, left, "({x}, {y}) of {own}");
    }
    let up = Named::line([0.0, 30.25], [0.0, -1.0]).left();
    assert_eq!([31, 30, 29].map(|y| up(7, y)), [255, 191, 0]);
}

/// How far its middle lies past the line is all that says how much of a
/// pixel it crosses is hidden.
#[test]
fn a_slanted_line_hides_a_pixel_by_its_middle() {
    let left = Named::line([40.5, 60.5], [0.6, 0.8]).left();
    // 0.2, 0, -0.2 and -0.4 past it; 0.6, and -0.4 again.
    let asked = [(39, 61), (40, 60), (41, 59), (42, 58), (41, 60), (38, 61)];
    assert_eq!(asked.map(|(x, y)| left(x, y)), [76, 127, 179, 230, 0, 230]);
    assert_eq!([left(40, 61), left(40, 59)], [0, 255]);
}

/// A sector under half a turn is what lies past both its edges, one over it
/// what lies past either; where the two cross a pixel, as much as both take.
#[test]
fn a_sector_hides_what_lies_past_both_its_edges_or_either() {
    let edges = [[1.0, 0.0], [0.0, 1.0]];
    let both = Named::sector([50.0, 60.0], edges, false).left();
    let asked = [(50, 60), (49, 60), (50, 59), (90, 200), (-90, 200), (90, 3)];
    assert_eq!(asked.map(|(x, y)| both(x, y)), [0, 255, 255, 0, 255, 255]);
    let either = Named::sector([50.0, 60.0], edges, true).left();
    assert_eq!(asked.map(|(x, y)| either(x, y)), [0, 0, 0, 0, 0, 0]);
    assert_eq!([either(49, 59), either(-128, 0)], [255, 255]);

    // Half past each: a quarter hidden, or three.
    let middle = [50.5, 60.5];
    let shares = [false, true].map(|either| Named::sector(middle, edges, either).left()(50, 60));
    assert_eq!(shares, [191, 64]);
}

/// Stripes begin at their place, and go on both ways alike — finer than a
/// pixel too.
#[test]
fn stripes_hide_so_much_of_every_so_much() {
    let left = Named::stripes([64.25, 9.0], [1.0, 0.0], 5.0, 2.0).left();
    // Hidden from 64.25 to 66.25: a quarter of pixel 64 is left, and three of
    // 66.
    let row = [64, 0, 191, 255, 255];
    for x in -128..256 {
        assert_eq!(left(x, 11), row[(x - 64_i32).rem_euclid(5) as usize], "{x}");
    }
    let fine = Named::stripes([64.0, 9.0], [0.0, 1.0], 1.0, 0.25).left();
    assert_eq!([fine(3, 0), fine(-50, 200)], [191, 191]);
    let all = Named::stripes([64.0, 9.0], [0.6, 0.8], 7.0, 7.0).left();
    assert_eq!([all(3, 0), all(-50, 200)], [0, 0]);
}

/// A star hides all nearer than its edges, whichever corner lies that way:
/// on its corners and between them, by hand.
#[test]
fn a_star_hides_what_lies_within_its_edges() {
    // Four corners 40 out, 10 between two: along a corner, up, right, down
    // and left alike; along a slant, 10 out, which is 7.07 each way.
    let left = Named::star([60.0, 70.0], 4, 40.0, 10.0).left();
    let near = [(60, 32), (97, 70), (59, 107), (22, 69), (66, 63), (53, 76)];
    assert!(near.iter().all(|&(x, y)| left(x, y) < 128), "{:?}", near.map(|(x, y)| left(x, y)));
    let far = [(60, 28), (101, 70), (59, 111), (18, 69), (68, 61), (51, 78), (70, 50), (-128, 255)];
    assert!(far.iter().all(|&(x, y)| left(x, y) == 255), "{:?}", far.map(|(x, y)| left(x, y)));
    // Sixteen corners straight between them, a disc but for a pixel.
    let round = (std::f64::consts::PI / 16.0).cos();
    let disc = Named::star([60.0, 70.0], 16, 40.0, 40.0 * round).left();
    for (x, y) in pixels() {
        let out = (f64::from(x) - 59.5).hypot(f64::from(y) - 69.5);
        if out < 38.7 || out > 40.6 {
            assert_eq!(disc(x, y), if out < 39.0 { 0 } else { 255 }, "({x}, {y}), {out} out");
        }
    }
}

/// Past the paper a pixel goes as the paper's nearest does.
#[test]
fn past_the_paper_a_pixel_goes_as_its_edge_does() {
    let on = [-20, 30, 100, 90];
    let left = Named { paper: on, ..Named::line([99.5, 60.5], [0.6, 0.8]) }.left();
    let every = Named::line([99.5, 60.5], [0.6, 0.8]).left();
    for (x, y) in pixels() {
        let near = (x.clamp(-20, 99), y.clamp(30, 89));
        assert_eq!(left(x, y), every(near.0, near.1), "({x}, {y})");
    }
    assert_ne!(left(150, 40), every(150, 40), "⛔premise: past the paper the line goes on");
}

/// How much is left, put alone and the picture laid under it, is what the
/// wipe leaves of the picture: what a blur between the two softens.
#[test]
fn what_is_left_alone_cuts_the_picture_as_the_wipe_does() {
    let cuts: [u32; MATTE_WORDS] = matte_words([0, 255, 1]).expect("a matte");
    let line = || Named::line([30.25, 60.0], [0.6, 0.8]);
    let alone = Named { alone: true, ..line() };
    let matte = held(&chained(tiles(ink), &[alone.op()]).expect("chain"));
    let shown = line().left();
    let ops = [alone.op(), Op::Laid { lays: Lays::Matte(cuts), against: Against::Back(1) }];
    let cut = held(&chained(tiles(ink), &ops).expect("chain"));
    let whole = held(&chained(tiles(ink), &[line().op()]).expect("chain"));
    for (at, (x, y)) in pixels().enumerate().filter(|(_, (_, y))| y % 16 == 3) {
        assert_eq!(matte[at], shown(x, y) << 24, "({x}, {y}) alone");
        assert_eq!(cut[at] >> 24, whole[at] >> 24, "({x}, {y}) of {:08x}", ink(x, y));
    }
}

/// A share of a pixel is rounded to the nearest of its 65535, not down: seen
/// between two levels next to each other.
#[test]
fn a_share_is_rounded_to_the_nearest() {
    let between = |wipe: Named, low: u32| {
        let levels = matte_words([low, low + 1, 0]).expect("a matte");
        let alone = Named { alone: true, ..wipe };
        let ops = [alone.op(), Op::Laid { lays: Lays::Matte(levels), against: Against::Back(1) }];
        held(&chained(tiles(|_, _| rgba(255, 255, 255, 255)), &ops).expect("chain"))[60 * 384 + 50 + 128] >> 24
    };
    // A quarter past one edge and nine sixteenths past the other: 9215.9.
    let sector = Named::sector([50.75, 60.4375], [[1.0, 0.0], [0.0, 1.0]], false);
    assert_eq!(between(sector, 219), 36);
    // 300 of 1024 hidden: 19199.7.
    let stripes = Named::stripes([64.0, 9.0], [0.0, 1.0], 1.0, 300.0 / 1024.0);
    assert_eq!(between(stripes, 180), 74);
}

#[test]
fn a_wipe_past_what_its_sums_hold_is_refused() {
    let held = |wipe: Named| wipe_words(wipe.words()).is_some();
    let but = |at: usize, word: i32| {
        let mut words = Named::line([1.0, 1.0], [1.0, 0.0]).words();
        words[at] = word as u32;
        wipe_words(words).is_some()
    };
    assert!(but(0, 0) && but(6, (1 << 26) - 1) && but(8, -65536) && but(12, 1));
    // No wipe, neither alone nor not, a paper of nothing, a place and a way
    // too far, and neither of a sector's two.
    for (at, word) in [(0, 4), (0, -1), (1, 2), (2, 256), (5, 0), (2, -65536), (4, 65536), (6, 1 << 26), (7, 1 << 26)] {
        assert!(!but(at, word), "word {at} as {word}");
    }
    for (at, word) in [(8, 65537), (9, -65537), (10, 65537), (11, 65537), (12, 2)] {
        assert!(!but(at, word), "word {at} as {word}");
    }
    let stripes = |each, hidden| held(Named::stripes([0.0; 2], [1.0, 0.0], each, hidden));
    assert!(stripes(1.0, 0.0) && stripes(1.0, 1.0));
    assert!(!stripes(0.5, 0.0) && !stripes(65536.0, 0.0) && !stripes(3.0, 3.5));
    let star = |corners, outer| held(Named::star([0.0; 2], corners, outer, 1.0));
    assert!(star(3, 5.0) && star(16, 5.0) && star(4, 60000.0));
    assert!(!star(2, 5.0));
    let many = Named { other: [17, 0], ..Named::star([0.0; 2], 16, 5.0, 1.0) };
    assert!(!held(many));
    for (word, past) in [(0, 65537), (3, -65537), (4, 1 << 26)] {
        let mut wipe = Named::star([0.0; 2], 16, 5.0, 1.0);
        wipe.table[5 * 31 + word] = past;
        assert!(!held(wipe), "a half's word {word} as {past}");
    }
    assert_eq!(WIPE_WORDS, 13);
}
