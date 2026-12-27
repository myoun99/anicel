//! The law that lays a whole picture elsewhere by one map — fx Offset,
//! Mirror, Corner Pin and Magnify — on a real GPU, checked against its
//! shader's head worked in doubles.

use super::moved_tests::ink;
use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::blur::placed::{PLACED_NAMED, Placed, placed_words};
use crate::kernels::effects::tests::rgba;
use crate::kernels::shared::sixteen_bit;
use crate::testing::assert_pinned;

/// All the pixels the tiles hold.
const ALL: [i32; 4] = [-128, 0, 256, 256];

const WRAPS: u32 = 1;
const PAPER: u32 = 2;
const PAST: u32 = 4;
const LENS: u32 = 8;

/// Laid by itself, the picture gone.
const ALONE: u32 = 32;

/// How wide a pixel may be for one place, 2 a side and 4 to stand for it.
const STEPS: [f64; 3] = [1.5, 3.0, 6.0];

const STILL: [f64; 9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];

/// A picture laid elsewhere as the app names it, in pixels; its map in the
/// canvas', which [`Laid::named`] tells from what it lays.
#[derive(Clone, Copy)]
struct Laid {
    paper: [i32; 4],
    how: u32,
    lays: [i32; 4],
    point: [f64; 2],
    way: [f64; 2],
    /// How far from its middle a lens is all there, over how many pixels it
    /// goes, and whether it is a square.
    whole: f64,
    wide: f64,
    square: bool,
    share: u32,
    blend: u32,
    map: [f64; 9],
}

impl Laid {
    fn of(how: u32, map: [f64; 9]) -> Self {
        Self {
            paper: ALL,
            how,
            lays: ALL,
            point: [0.0; 2],
            way: [1.0, 0.0],
            whole: 0.0,
            wide: 1.0,
            square: false,
            share: 65535,
            blend: mode::NORMAL,
            map,
        }
    }

    fn named(&self) -> [u32; PLACED_NAMED] {
        let mut words = self.paper.map(|side| side as u32).to_vec();
        words.push(self.how);
        words.extend(self.lays.map(|side| side as u32));
        let parts = |pixels: f64| (pixels * 1024.0).round() as i32 as u32;
        words.extend(self.point.map(parts));
        words.extend(self.way.map(|way| (way * 65536.0).round() as i32 as u32));
        words.push(parts(self.whole));
        words.push((64.0 * f64::from(1 << 24) / self.wide).round() as u32);
        words.extend([u32::from(self.square), self.share, self.blend]);
        let [a, b, c, d, e, f, g, h, i] = self.map;
        let [x, y] = [self.lays[0], self.lays[1]].map(f64::from);
        let own = [a, b, a * x + b * y + c, d, e, d * x + e * y + f, g, h, g * x + h * y + i];
        for entry in own.map(f64::to_bits) {
            words.extend([entry as u32, (entry >> 32) as u32]);
        }
        words.extend((0..=64).map(|at| sixteen_bit(1.0 - f64::from(at) / 64.0)));
        words.try_into().expect("its words")
    }

    fn law(&self) -> Placed {
        placed_words(self.named()).expect("a law")
    }

    /// Where the point (x, y) is read from, corners at whole pixels, and how
    /// many times its last row leaves of it.
    fn back(&self, x: f64, y: f64) -> ([f64; 2], f64) {
        let [a, b, c, d, e, f, g, h, i] = self.map;
        let w = g * x + h * y + i;
        ([(a * x + b * y + c) / w, (d * x + e * y + f) / w], w)
    }

    /// What `picture`'s pixel (x, y) is, premultiplied, wherever this has it.
    fn read(&self, picture: &impl Fn(i32, i32) -> u32, x: i32, y: i32) -> [f64; 4] {
        let [left, top, right, bottom] = self.paper;
        let inside = |x: i32, y: i32, [left, top, right, bottom]: [i32; 4]| {
            (left..right).contains(&x) && (top..bottom).contains(&y)
        };
        let (x, y) = if self.how & WRAPS != 0 {
            (left + (x - left).rem_euclid(right - left), top + (y - top).rem_euclid(bottom - top))
        } else {
            (x, y)
        };
        let kept = inside(x, y, ALL) && (self.how & PAPER == 0 || inside(x, y, self.paper));
        if kept { laid(picture(x, y)) } else { [0.0; 4] }
    }

    /// Between the four pixels round the point (u, v).
    fn between(&self, picture: &impl Fn(i32, i32) -> u32, [u, v]: [f64; 2]) -> [f64; 4] {
        let (u, v) = (u - 0.5, v - 0.5);
        let (x, y) = (u.floor(), v.floor());
        let four = [(0, 0), (1, 0), (0, 1), (1, 1)].map(|(i, j)| self.read(picture, x as i32 + i, y as i32 + j));
        let (part, down) = (u - x, v - y);
        std::array::from_fn(|c| {
            (four[0][c] * (1.0 - part) + four[1][c] * part) * (1.0 - down)
                + (four[2][c] * (1.0 - part) + four[3][c] * part) * down
        })
    }

    /// How far a step across and one down from (x, y) go in the picture,
    /// each across and down it, and how many of its pixels wide that is.
    fn slopes(&self, x: i32, y: i32) -> ([[f64; 2]; 2], f64) {
        let ([u, v], w) = self.back(f64::from(x) + 0.5, f64::from(y) + 0.5);
        let [a, b, _, d, e, _, g, h, _] = self.map;
        let slopes = [[(a - u * g) / w, (b - u * h) / w], [(d - v * g) / w, (e - v * h) / w]];
        (slopes, slopes.map(|[across, down]| across.abs() + down.abs()).into_iter().fold(0.0, f64::max))
    }

    /// What the map lands on (x, y): so many places a side as that is wide.
    fn landed(&self, picture: &impl Fn(i32, i32) -> u32, x: i32, y: i32) -> [f64; 4] {
        let ([u, v], w) = self.back(f64::from(x) + 0.5, f64::from(y) + 0.5);
        if w <= 0.0 {
            return [0.0; 4];
        }
        let (slopes, wide) = self.slopes(x, y);
        let taps = STEPS.iter().fold(1, |taps, &most| if wide > most { taps * 2 } else { taps });
        let mut sum = [0.0; 4];
        for j in 0..taps {
            for i in 0..taps {
                let [ox, oy] = [i, j].map(|tap| (f64::from(tap) + 0.5) / f64::from(taps) - 0.5);
                let there = [u + slopes[0][0] * ox + slopes[0][1] * oy, v + slopes[1][0] * ox + slopes[1][1] * oy];
                let one = self.between(picture, there);
                sum = std::array::from_fn(|c| sum[c] + one[c] / f64::from(taps * taps));
            }
        }
        sum
    }

    /// How much of the pixel (x, y) the lens takes, 0…1.
    fn in_lens(&self, x: i32, y: i32) -> f64 {
        let way = [f64::from(x) + 0.5 - self.point[0], f64::from(y) + 0.5 - self.point[1]];
        let taken = |far: f64| (1.0 - (far - self.whole) / self.wide).clamp(0.0, 1.0);
        if self.square { taken(way[0].abs()) * taken(way[1].abs()) } else { taken(way[0].hypot(way[1])) }
    }
}

/// `pixel` premultiplied, of 255.
pub(super) fn laid(pixel: u32) -> [f64; 4] {
    let alpha = f64::from(pixel >> 24);
    let colour = |shift: u32| f64::from(pixel >> shift & 255) * alpha / 255.0;
    [colour(0), colour(8), colour(16), alpha]
}


/// A picture an `times`th as large, each way.
pub(super) fn smaller(times: f64) -> Colour {
    let map = [times, 0.0, 0.0, 0.0, times, 0.0, 0.0, 0.0, 1.0];
    Colour::Placed(Laid::of(0, map).law())
}

/// What `law` makes of `picture`, handed it from tiles.
fn made(law: Placed, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    held(&chained(tiles(&picture), &[Op::Colour(Colour::Placed(law))]).expect("chain"))
}

fn inked() -> Vec<u32> {
    pixels().map(|(x, y)| ink(x, y)).collect()
}

/// Holds what `of` makes of `ink` to `told` at every pixel — but one as wide
/// as a step to the map's own last bits, which may take either.
fn holds(of: &Laid, told: impl Fn(i32, i32) -> [f64; 4]) {
    for ((x, y), out) in pixels().zip(made(of.law(), ink)) {
        let (_, wide) = of.slopes(x, y);
        if STEPS.iter().any(|step| (wide - step).abs() < 5e-5) {
            continue;
        }
        let (out, told) = (laid(out), told(x, y));
        for c in 0..4 {
            assert!((out[c] - told[c]).abs() < 1.2, "({x}, {y}): {out:?} for {told:?}");
        }
    }
}

fn moved(by: [f64; 2]) -> [f64; 9] {
    [1.0, 0.0, -by[0], 0.0, 1.0, -by[1], 0.0, 0.0, 1.0]
}

/// A map from four places back to the corners of `ALL`, as it turns, narrows
/// and leans: some of it larger, some smaller.
fn leaning() -> [f64; 9] {
    [1.1, 0.35, -40.0, -0.2, 1.4, 12.0, 0.0011, -0.0007, 1.0]
}

#[test]
fn what_is_laid_where_it_lies_is_as_it_was() {
    for how in [0, WRAPS, PAPER] {
        let out = made(Laid::of(how, STILL).law(), ink);
        assert!(out == inked(), "{how}");
    }
}

/// By whole pixels it is the very pixels; by parts of them what lies
/// between, and past what there is nothing — or what comes from the other
/// side of a paper.
#[test]
fn a_picture_is_laid_so_far_away_and_wraps() {
    let small = [-30, 20, 91, 107];
    let whole = Laid { paper: small, lays: small, ..Laid::of(WRAPS, moved([50.0, -33.0])) };
    for ((x, y), out) in pixels().zip(made(whole.law(), ink)) {
        let inside = (-30..91).contains(&x) && (20..107).contains(&y);
        let from = (-30 + (x - 50 + 30).rem_euclid(121), 20 + (y + 33 - 20).rem_euclid(87));
        assert_eq!(out, if inside { ink(from.0, from.1) } else { 0 }, "({x}, {y})");
    }
    for how in [0, WRAPS, PAPER] {
        let part = Laid { paper: small, ..Laid::of(how, moved([50.25, -33.5])) };
        holds(&part, |x, y| part.landed(&ink, x, y));
    }
}

/// Only past the line: a pixel on it, and one before it, is as it was.
#[test]
fn a_mirror_lays_the_picture_past_its_line_alone() {
    let half = std::f64::consts::FRAC_1_SQRT_2;
    let line = [40.0, 100.0];
    let over = line[0] + line[1] + 1.0;
    let mirror = Laid {
        point: line,
        way: [half, half],
        ..Laid::of(PAST, [0.0, -1.0, over, -1.0, 0.0, over, 0.0, 0.0, 1.0])
    };
    for ((x, y), out) in pixels().zip(made(mirror.law(), ink)) {
        let past = (x - 40) + (y - 100);
        let from = if past > 0 { (140 - y, 140 - x) } else { (x, y) };
        let told = if (-128..256).contains(&from.0) && (0..256).contains(&from.1) { ink(from.0, from.1) } else { 0 };
        assert_eq!(out, told, "({x}, {y})");
    }
}

#[test]
fn a_leaning_picture_is_read_between_pixels_and_over_as_many_as_one_takes_in() {
    let smaller = [2.0, 0.1, -30.0, -0.1, 2.2, -90.0, 0.0, 0.0, 1.0];
    let turned = [2.0, 2.0, -200.0, -2.0, 2.0, 100.0, 0.0, 0.0, 1.0];
    let far_smaller = [7.0, 0.0, -300.0, 0.0, 7.5, -500.0, 0.0, 0.0, 1.0];
    for (which, map) in [leaning(), smaller, turned, far_smaller].into_iter().enumerate() {
        let of = Laid::of(PAPER, map);
        holds(&of, |x, y| of.landed(&ink, x, y));
        assert!(made(of.law(), ink).iter().filter(|&&out| out != 0).count() > 1000, "{which}");
    }
}

/// Where the map itself is in front, not on the side of the farthest corner:
/// the horizon stands at 200 across, and what is seen is the narrower part.
#[test]
fn behind_the_horizon_there_is_nothing() {
    let seen = Laid::of(PAPER, [1.0, 0.0, -230.0, 0.0, 1.0, -120.0, 0.02, 0.0, -4.0]);
    let mut there = 0;
    for ((x, y), out) in pixels().zip(made(seen.law(), ink)) {
        if x < 200 {
            assert_eq!(out, 0, "({x}, {y})");
        }
        there += u32::from(out != 0);
    }
    assert!(there > 1000, "{there}");
    holds(&seen, |x, y| if x < 201 { [0.0; 4] } else { seen.landed(&ink, x, y) });
}

fn lenses() -> [Laid; 4] {
    let twice = [0.5, 0.0, 30.0, 0.0, 0.4, 72.0, 0.0, 0.0, 1.0];
    let disc = Laid { point: [60.0, 120.0], whole: 49.5, wide: 1.0, ..Laid::of(LENS, twice) };
    [
        disc,
        Laid { whole: 29.75, wide: 41.5, share: 40000, point: [60.3, 119.7], ..disc },
        Laid { whole: 39.25, wide: 21.5, square: true, ..disc },
        // Softer than it is large: not all there in its very middle.
        Laid { whole: -40.75, wide: 141.5, square: true, ..disc },
    ]
}

/// Over what lies there, as much of it as the lens takes; past it every
/// pixel is as it was.
#[test]
fn a_lens_lays_what_it_takes_over_the_picture() {
    for (which, lens) in lenses().into_iter().enumerate() {
        let mut kept = 0;
        holds(&lens, |x, y| {
            let taken = lens.in_lens(x, y) * f64::from(lens.share) / 65535.0;
            let (over, under) = (lens.landed(&ink, x, y), laid(ink(x, y)));
            std::array::from_fn(|c| over[c] * taken + under[c] * (1.0 - over[3] / 255.0 * taken))
        });
        for ((x, y), out) in pixels().zip(made(lens.law(), ink)) {
            if lens.in_lens(x, y) == 0.0 {
                assert_eq!(out, ink(x, y), "{which} at ({x}, {y})");
                kept += 1;
            }
        }
        assert!(kept > 1000, "{which}: {kept}");
    }
}

#[test]
fn a_lens_is_laid_by_its_blend_or_alone() {
    let grey = |_: i32, _: i32| rgba(100, 60, 20, 255);
    let [lens, ..] = lenses();
    let at = |of: Laid, x: i32, y: i32| {
        let out = made(of.law(), grey);
        out[pixels().position(|pixel| pixel == (x, y)).expect("a pixel")]
    };
    let add = Laid { blend: mode::ADD, ..lens };
    assert_eq!(at(add, 60, 120), rgba(200, 120, 40, 255));
    assert_eq!(at(add, 0, 120), grey(0, 0));
    // As a row at 60 % is laid: 100 dodged by itself is 100 of what 155
    // leaves, 165, and that six tenths of the way from 100.
    let dodge = Laid { blend: mode::COLOR_DODGE, share: 39321, ..lens };
    assert_eq!(at(dodge, 60, 120), rgba(139, 71, 21, 255));
    let alone = Laid { blend: ALONE, share: 32768, ..lens };
    assert_eq!(at(alone, 60, 120), rgba(100, 60, 20, 128));
    assert_eq!(at(alone, 0, 120), 0);
}

/// Past what it lays there is nothing, or the picture as it was.
#[test]
fn it_lays_the_pixels_it_says_alone() {
    let some = [10, 30, 70, 90];
    let [lens, ..] = lenses();
    let inside = |x: i32, y: i32| (10..70).contains(&x) && (30..90).contains(&y);
    let mirror = Laid { point: [-500.0, 0.0], ..Laid::of(PAST, moved([3.0, 0.0])) };
    for (of, stays) in [(Laid::of(PAPER, moved([3.0, 0.0])), false), (mirror, true), (lens, true)] {
        let all = made(of.law(), ink);
        let part = made(Laid { lays: some, ..of }.law(), ink);
        for (((x, y), all), part) in pixels().zip(all).zip(part) {
            let told = if inside(x, y) { all } else if stays { ink(x, y) } else { 0 };
            assert_eq!(part, told, "({x}, {y})");
        }
    }
}

/// A map past its integers, or one whose last row is nothing, lands nothing:
/// a pin with no pixel in it.
#[test]
fn a_map_that_lands_nothing_leaves_nothing() {
    for map in [[4096.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0], [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]] {
        assert!(made(Laid::of(PAPER, map).law(), ink).iter().all(|&out| out == 0));
        assert!(made(Laid::of(PAST, map).law(), ink) == inked());
    }
}

/// 🚨What it says it reads is all it reads: the rest of the picture gone, a
/// part of what it puts is the same.
#[test]
fn it_reads_no_more_than_it_says() {
    let half = std::f64::consts::FRAC_1_SQRT_2;
    let small = [-30, 20, 131, 207];
    let mirror = [0.0, -1.0, 141.0, -1.0, 0.0, 141.0, 0.0, 0.0, 1.0];
    let far_smaller = [5.0, 1.0, -300.0, 0.5, 4.5, -300.0, 0.004, -0.002, 1.0];
    let laws = [
        Laid { paper: small, ..Laid::of(WRAPS, moved([50.25, -33.5])) },
        Laid { point: [40.0, 100.0], way: [half, half], ..Laid::of(PAST, mirror) },
        Laid::of(PAPER, leaning()),
        Laid::of(PAPER, far_smaller),
        lenses()[1],
    ];
    let mut narrower = 0;
    for (which, of) in laws.into_iter().enumerate() {
        let whole = made(of.law(), ink);
        for put in [[30, 100, 50, 130], [90, 60, 91, 61], [-128, 200, 0, 256], ALL] {
            let [left, top, right, bottom] = Colour::Placed(of.law()).reads(put);
            let read = |x: i32, y: i32| (left..right).contains(&x) && (top..bottom).contains(&y);
            let part = made(of.law(), |x, y| if read(x, y) { ink(x, y) } else { 0 });
            for (((x, y), part), whole) in pixels().zip(part).zip(&whole) {
                if (put[0]..put[2]).contains(&x) && (put[1]..put[3]).contains(&y) {
                    assert_eq!(part, *whole, "{which}: ({x}, {y}) of {put:?}");
                }
            }
            narrower += u32::from(i64::from(right - left) * i64::from(bottom - top) < 10000);
        }
    }
    assert!(narrower >= 7, "{narrower}");
}

#[test]
fn what_its_sums_do_not_hold_is_refused() {
    let named = Laid::of(LENS, STILL).named();
    assert!(placed_words(named).is_some(), "⛔premise");
    let far = 1 << 19;
    let refused: &[(usize, i64)] = &[
        (0, -far), (1, -far), (2, far), (3, far), (0, 256), (1, 256), (4, 16), (4, i64::from(PAST | LENS)),
        (4, i64::from(WRAPS | PAPER)),
        (5, -far), (6, -far), (7, far), (8, far), (7, -128), (8, 0), (9, 1 << 28), (10, -(1 << 28)),
        (11, 65537), (12, -65537), (13, 1 << 26), (13, -(1 << 26)), (14, 0), (14, (64 << 24) + 1), (15, 2),
        (16, 65536), (17, 33), (17, 31), (36, 65536), (100, 65536),
    ];
    for &(at, word) in refused {
        let mut named = named;
        named[at] = word as u32;
        assert!(placed_words(named).is_none(), "{at}: {word}");
    }
    let held: &[(usize, i64)] = &[
        (0, 1 - far), (3, far - 1), (4, i64::from(LENS | PAPER)), (9, (1 << 28) - 1), (11, -65536), (12, 65536), (13, 1 - (1 << 26)),
        (14, 1), (14, 64 << 24), (15, 1), (36, 0), (100, 65535), (17, i64::from(ALONE)),
    ];
    for &(at, word) in held {
        let mut named = named;
        named[at] = word as u32;
        assert!(placed_words(named).is_some(), "{at}: {word}");
    }
}

#[test]
fn every_device_lays_the_pinned_pictures() {
    let pictures = [
        Laid { paper: [-30, 20, 131, 207], ..Laid::of(WRAPS, moved([50.3, -33.6])) },
        Laid::of(PAPER, leaning()),
        lenses()[1],
    ];
    let bytes: Vec<u8> = pictures.into_iter().flat_map(|of| made(of.law(), ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/placed", &bytes);
}
