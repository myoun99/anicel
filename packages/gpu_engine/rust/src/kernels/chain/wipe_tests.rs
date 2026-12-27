//! What a wipe leaves of a picture — fx Linear Wipe, Radial Wipe, Venetian
//! Blinds and Iris Wipe — on a real GPU, by what wipe.wgsl's head says is
//! hidden.

use super::matte_tests::a_level_whole;
use super::tests::{chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{WIPE_NAMED, WIPE_WORDS, matte_words, wipe_words};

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

/// A pixel a slanted line crosses is hidden by as much of its square as lies
/// past it.
#[test]
fn a_slanted_line_hides_as_much_of_a_pixel_as_lies_past_it() {
    let left = Named::line([40.5, 60.5], [0.6, 0.8]).left();
    // Its middle 0.2, 0, -0.2 and -0.4 past it; 0.6, and -0.4 again. A
    // triangle is left of the first: 0.5 of its corner lies before the line,
    // squared over twice 0.6 of 0.8.
    let asked = [(39, 61), (40, 60), (41, 59), (42, 58), (41, 60), (38, 61)];
    assert_eq!(asked.map(|(x, y)| left(x, y)), [66, 128, 189, 231, 3, 231]);
    assert_eq!([left(40, 61), left(40, 59)], [0, 255]);
}

/// Of any line, by cutting the square a thousand times a side.
#[test]
fn a_pixel_is_hidden_by_the_area_past_a_line_whichever_way_that_runs() {
    for degrees in [0.0f64, 3.0, 20.0, 45.0, 71.3, 90.0, 200.0, 311.0] {
        let turn = degrees.to_radians();
        let way = [turn.cos(), turn.sin()];
        let place = [40.31, 60.77];
        let left = Named::line(place, way).left();
        for (x, y) in (38..43).flat_map(|x| (58..63).map(move |y| (x, y))) {
            let cuts = 1000;
            let before = (0..cuts)
                .flat_map(|i| (0..cuts).map(move |j| [i, j]))
                .filter(|cut| {
                    let [across, down] = cut.map(|at| (f64::from(at) + 0.5) / f64::from(cuts));
                    (f64::from(x) + across - place[0]) * way[0] + (f64::from(y) + down - place[1]) * way[1] < 0.0
                })
                .count();
            let told = before as f64 / f64::from(cuts * cuts) * 255.0;
            assert!((f64::from(left(x, y)) - told).abs() < 0.8, "({x}, {y}) at {degrees}: {} for {told}", left(x, y));
        }
    }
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
    // Two that all but run together, a fifth of a pixel apart 20 out: a fifth
    // hidden there, though each leaves half; and half where they face alike.
    let thin = Named::sector(middle, [[-0.005, 0.99999], [-0.005, -0.99999]], false).left();
    assert_eq!([thin(30, 60), thin(70, 60)], [204, 255]);
    let half = Named::sector(middle, [[0.0, 1.0], [0.0, 1.0]], false).left();
    assert_eq!([half(30, 60), half(70, 60), half(30, 61)], [127, 127, 0]);
    // Each edge by its own slant: well past the first, as the line that is
    // the second (`a_slanted_line_hides_as_much_of_a_pixel_as_lies_past_it`).
    let slants = Named::sector(middle, [[1.0, 0.0], [0.6, 0.8]], false).left();
    assert_eq!([(65, 49), (66, 48), (67, 47), (68, 46)].map(|(x, y)| slants(x, y)), [66, 128, 189, 231]);
}

/// Stripes begin at their place, and go on both ways alike — as fine as a
/// pixel too, and slanted, where a pixel reaches farther along them than
/// one is wide.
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
    let slanted = Named::stripes([64.0, 9.0], [0.6, 0.8], 1.5, 0.5).left();
    for (x, y) in [(3, 0), (64, 9), (65, 9), (66, 9), (-50, 200)] {
        let cuts = 1000;
        let kept = (0..cuts * cuts)
            .filter(|cut| {
                let [across, down] = [cut % cuts, cut / cuts].map(|at| (f64::from(at) + 0.5) / f64::from(cuts));
                let along = (f64::from(x) + across - 64.0) * 0.6 + (f64::from(y) + down - 9.0) * 0.8;
                along.rem_euclid(1.5) >= 0.5
            })
            .count();
        let told = kept as f64 / f64::from(cuts * cuts) * 255.0;
        assert!((f64::from(slanted(x, y)) - told).abs() < 1.0, "({x}, {y}): {} for {told}", slanted(x, y));
    }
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
        if out < 38.5 || out > 40.75 {
            assert_eq!(disc(x, y), if out < 39.0 { 0 } else { 255 }, "({x}, {y}), {out} out");
        }
    }
}

/// Each of its edges by its own slant: a pixel half way along one is hidden
/// by as much of its square as lies within, by cutting that.
#[test]
fn a_star_s_edge_hides_as_much_of_a_pixel_as_lies_within_it() {
    let star = Named::star([60.0, 70.0], 5, 60.0, 25.0);
    let left = star.left();
    for half in 0..10 {
        let corner = |half: i32| {
            let (turn, out) = (std::f64::consts::PI * f64::from(half) / 5.0, if half % 2 == 0 { 60.0 } else { 25.0 });
            [60.0 + turn.sin() * out, 70.0 - turn.cos() * out]
        };
        let (from, to) = (corner(half), corner(half + 1));
        let way = [to[1] - from[1], from[0] - to[0]];
        let [x, y] = [0, 1].map(|c| f64::midpoint(from[c], to[c]).floor());
        let cuts = 500;
        let past = (0..cuts * cuts)
            .filter(|cut| {
                let [across, down] = [cut % cuts, cut / cuts].map(|at| (f64::from(at) + 0.5) / f64::from(cuts));
                (x + across - from[0]) * way[0] + (y + down - from[1]) * way[1] > 0.0
            })
            .count();
        let told = past as f64 / f64::from(cuts * cuts) * 255.0;
        let made = left(x as i32, y as i32);
        assert!((f64::from(made) - told).abs() < 1.0, "half {half}, ({x}, {y}): {made} for {told}");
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
    let cuts = matte_words([1]).expect("a matte");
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
/// 255 times as large.
#[test]
fn a_share_is_rounded_to_the_nearest() {
    let between = |wipe: Named, low: u32| {
        let alone = Named { alone: true, ..wipe };
        let [fifteen, whole] = a_level_whole(low);
        let ops = [alone.op(), fifteen, whole];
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
    // Its own thirteen, and two shares of each way.
    assert_eq!(WIPE_WORDS, 17);
}
