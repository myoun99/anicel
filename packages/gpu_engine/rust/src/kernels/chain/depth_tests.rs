//! How deep within its picture each pixel lies — what fx Roughen Edges eats
//! by — on a real GPU, against how far it lies from the nearest that is
//! clear, a pixel at a time.

use super::moved_tests::ink;
use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::depth_words;
use crate::kernels::effects::tests::rgba;
use crate::testing::assert_pinned;

/// All a channel holds.
const ALL: f64 = 65535.0;

/// What tells how much of each pixel is covered: what is of two of 255, or
/// less, is clear.
const COVERED: Op = Op::Colour(Colour::Covered([643]));

fn step(words: [u32; 4]) -> Op<'static> {
    Op::Colour(Colour::Depth(depth_words(words).expect("a depth")))
}

/// The three that tell a depth up to `reach` pixels, `pixel` each.
pub(super) fn depths(reach: u32, pixel: u32) -> Vec<Op<'static>> {
    vec![COVERED, step([pixel, reach, 1, 0]), step([pixel, reach, 1, 3])]
}

/// The five that tell it by fewer pixels: `beside` one down its column and
/// then `apart`, and along the rows by stretches of `half` either way.
fn in_fewer(reach: u32, pixel: u32, [beside, apart, half]: [u32; 3]) -> Vec<Op<'static>> {
    let across = [step([pixel, half, 1, 2]), step([pixel, reach, 2 * half + 1, 3])];
    [vec![COVERED, step([pixel, beside, 1, 0]), step([pixel, apart, beside + 1, 1])], across.to_vec()].concat()
}

/// How opaque `ops` leave each pixel of `picture`, handed it from tiles and
/// from a plane alike.
fn made(ops: &[Op<'static>], picture: impl Fn(i32, i32) -> u32) -> Vec<f64> {
    let of_tiles = held(&chained(tiles(&picture), ops).expect("chain"));
    let of_a_plane = held(&chained(tiles(&picture), &[&[AS_IT_IS], ops].concat()).expect("chain"));
    assert_eq!(of_tiles, of_a_plane, "from tiles and from a plane");
    of_tiles.iter().map(|pixel| f64::from(pixel >> 24)).collect()
}

/// By each side of a box as far as it lies in, a side half drawn half a pixel
/// further out; clear where it is clear; and past what is told, all there is.
#[test]
fn a_pixel_is_as_deep_as_the_nearest_edge_lies() {
    let of = |x: i32, y: i32| (10..50).contains(&x) && (20..90).contains(&y);
    let picture = move |x: i32, y: i32| match (of(x, y), x == 10) {
        (false, _) => 0,
        // A quarter of a pixel of it.
        (true, true) => rgba(90, 20, 30, 64),
        (true, false) => rgba(90, 20, 30, 255),
    };
    // Nine pixels, and its edge half a one.
    let pixel = 6553;
    let out = made(&depths(10, pixel), picture);
    for (at, (x, y)) in pixels().enumerate() {
        let sides = [
            f64::from(x - 11) + 64.0 / 255.0 + 0.5,
            f64::from(49 - x) + 0.5,
            f64::from(y - 20) + 0.5,
            f64::from(89 - y) + 0.5,
        ];
        // A pixel half drawn is as deep as it is drawn.
        let deep = match (of(x, y), x == 10) {
            (false, _) => -0.5,
            (true, true) => 64.0 / 255.0 - 0.5,
            _ => sides.into_iter().fold(f64::INFINITY, f64::min),
        };
        let want = ((deep + 0.5) * f64::from(pixel) / ALL).min(1.0) * 255.0;
        assert!((out[at] - want).abs() < 1.0, "({x}, {y}): {}, not {want:.2}", out[at]);
    }
}

/// From dots cut out of it, whichever way they lie.
#[test]
fn it_is_as_deep_as_the_nearest_lies_far_whichever_way() {
    let holes: Vec<[i32; 2]> = (0..70).map(|at| [(at * 83) % 380 - 126, (at * 47 + at * at) % 254]).collect();
    let cut = holes.clone();
    let picture = move |x: i32, y: i32| if cut.contains(&[x, y]) { 0 } else { rgba(9, 80, 200, 255) };
    let far = 31.0;
    let pixel = 2047;
    let out = made(&depths(32, pixel), picture);
    let mut slanted = 0;
    for (at, (x, y)) in pixels().enumerate() {
        // Past the tiles there is nothing: as near as a side lies.
        let side = [x + 129, 256 - x, y + 1, 256 - y].into_iter().min().map_or(0.0, f64::from);
        let ways = holes.iter().map(|hole| [x - hole[0], y - hole[1]].map(f64::from));
        let nearest = ways.map(|way| (way[0].hypot(way[1]), way)).filter(|way| way.0 < side);
        let nearest = nearest.min_by(|one, other| one.0.total_cmp(&other.0)).unwrap_or((side, [0.0; 2]));
        if nearest.0 > far {
            continue;
        }
        let got = out[at] / 255.0 * ALL / f64::from(pixel);
        // Half a byte, and what a 256th of a pixel is rounded by.
        let room = 0.5 * ALL / 255.0 / f64::from(pixel) + 0.005;
        assert!((got - nearest.0).abs() < room, "({x}, {y}): {got:.3}, not {:.3}", nearest.0);
        slanted += usize::from(nearest.1.iter().all(|way| way.abs() > 1.0));
    }
    assert!(slanted > 30_000, "⛔premise: {slanted} by a slanted way");
}

/// Paint that shows through is as whole as opaque paint, and as much of a
/// pixel at its edge; what lies by another paint is no edge, however faint
/// the two are; nor is what fades, but where it ends.
#[test]
fn what_shows_through_is_as_deep_as_what_does_not() {
    let shape = |x: i32, y: i32| f64::from(x + 40).hypot(f64::from(y - 100)) + f64::from((x * 7 + y * 3) & 3) / 8.0;
    let of = |opaque: f64| {
        move |x: i32, y: i32| {
            let covers = (60.0 - shape(x, y)).clamp(0.0, 1.0);
            rgba(30, 60, 90, (covers * opaque).round() as u32)
        }
    };
    let whole = made(&depths(16, 4095), of(255.0));
    let faint = made(&depths(16, 4095), of(120.0));
    for ((at, pixel), (whole, faint)) in pixels().enumerate().zip(whole.iter().zip(&faint)) {
        // A sixteenth of a pixel to a byte's step, and half a 120th of one.
        assert!((whole - faint).abs() <= 1.0, "{pixel:?} ({at}): {whole} and {faint}");
    }
    assert!(whole.iter().filter(|&&deep| deep == 255.0).count() > 500, "⛔premise: some of it is as deep as any");

    // Bands across: opaque to 40, a fifth to 90, and then as far as 110 less
    // and less.
    let bands = |x: i32, _: i32| {
        rgba(200, 10, 10, match x {
            ..40 => 255,
            40..90 => 51,
            90..110 => (51 * (110 - x) as u32) / 21,
            _ => 0,
        })
    };
    let made = made(&depths(16, 4095), bands);
    let deep = |x: i32| made[pixels().position(|pixel| pixel == (x, 100)).expect("a pixel")] / 255.0 * 65535.0 / 4095.0;
    assert_eq!([deep(39), deep(40), deep(60), deep(89)], [deep(39); 4]);
    // The last that shows, a 21st of 51, is of two of 255 and so clear; the
    // two before it are of four and seven.
    assert_eq!([deep(109), deep(110)], [0.0; 2]);
    for (x, want) in [(108, 4.0 / 7.0), (107, 7.0 / 9.0), (106, 1.78), (100, 7.78)] {
        assert!((deep(x) - want).abs() < 0.04, "{x}: {}, not {want}", deep(x));
    }
}

/// However it is told, to the bit: of dots cut out of it, near each other
/// and far apart, of an edge that slants, and of paint of many alphas.
#[test]
fn a_depth_told_by_fewer_pixels_is_the_same() {
    let dots = |x: i32, y: i32| {
        let cut = (x > 20 && (x * 7 + y * 13).rem_euclid(211) == 0) || (x > 90 && (x * y).rem_euclid(37) == 0);
        if cut { 0 } else { rgba(9, 80, 200, 255) }
    };
    // From (10, 16) the clear one is the nearest, though the one beside it,
    // all but whole, lies fewer rows away.
    let part_dots = |x: i32, y: i32| {
        let alpha = match (x.rem_euclid(40), y.rem_euclid(40)) {
            (10, 10) => 153,
            (15, 20) => 0,
            (16, 19) => 240,
            _ => 255,
        };
        rgba(9, 80, 200, alpha)
    };
    let slant = |x: i32, y: i32| rgba(9, 80, 200, (900 - 9 * x - 4 * y).clamp(0, 255) as u32);
    let pictures: [(&str, fn(i32, i32) -> u32); 4] = [
        ("dots", dots),
        ("part dots", part_dots),
        ("a slant", slant),
        ("ink", |x, y| ink(x / 23, y / 31)),
    ];
    for (said, picture) in pictures {
        // The last by pixels that come to half of what is as deep as any.
        for (reach, most, fewer) in [
            (31, 31, [7, 3, 4]),
            (31, 31, [3, 7, 1]),
            (62, 62, [6, 8, 5]),
            (120, 120, [10, 10, 7]),
            (31, 62, [7, 3, 5]),
        ] {
            let pixel = 65535 / most;
            let whole = held(&chained(tiles(picture), &depths(reach, pixel)).expect("chain"));
            let made = held(&chained(tiles(picture), &in_fewer(reach, pixel, fewer)).expect("chain"));
            assert_eq!(whole, made, "{said} by {fewer:?} of {reach}");
            let deepest = whole.iter().map(|&depth| depth >> 24).filter(|&depth| depth < 255).max();
            let deepest = deepest.map(|depth| depth * most / 255);
            assert!(deepest > Some(9), "⛔premise: {said} lies {deepest:?} of {most} deep");
        }
    }
}

#[test]
fn a_depth_past_what_its_sums_hold_is_refused() {
    for whole in [[6553, 10, 1, 0], [65535, 1, 1, 3], [64, 1023, 1, 1], [64, 33, 31, 1], [64, 1008, 31, 3]] {
        assert!(depth_words(whole).is_some(), "{whole:?}");
    }
    for past in [
        [0, 10, 1, 0],
        [65536, 1, 1, 0],
        [6553, 0, 1, 0],
        [6553, 10, 0, 1],
        [1, 1024, 1, 0],
        [64, 32, 32, 1],
        [64, 1009, 31, 3],
        [64, 100, 30, 3],
        [6553, 10, 1, 4],
        [64, u32::MAX, 3, 3],
        [64, 1 << 16, 1 << 16, 1],
    ] {
        assert!(depth_words(past).is_none(), "{past:?}");
    }
}

#[test]
fn every_device_tells_the_pinned_depths() {
    let words = held(&chained(tiles(|x, y| ink(x / 9, y / 9)), &depths(15, 4095)).expect("chain"));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/depth", &bytes);
}
