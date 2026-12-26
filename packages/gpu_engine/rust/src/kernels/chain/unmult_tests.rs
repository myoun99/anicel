//! A picture lifted off the background it is laid on — fx Unmult — on a
//! real GPU, by what unmult.wgsl's head says.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::unmult_words;

/// A level of a byte's on the engine's scale.
const LEVEL: u32 = 257;

fn lifted(words: [u32; 4]) -> Op<'static> {
    Op::Colour(Colour::Unmult(unmult_words(words).expect("a lift")))
}

/// Every pixel of `pixel` through `op`.
fn through(pixel: fn(i32, i32) -> u32, op: Op<'static>) -> impl Iterator<Item = ((i32, i32), u32)> {
    pixels().zip(held(&chained(tiles(pixel), &[op]).expect("chain")))
}

/// Every grey, and every second line a green as bright.
fn greys(x: i32, y: i32) -> u32 {
    let grey = (x & 255) as u32;
    if y & 1 == 0 { rgba(grey, grey, grey, 255) } else { rgba(0, grey, 0, 255) }
}

/// Off black a grey is white, as opaque as it was bright, and a green all
/// green; off white a grey is black, as opaque as it was dark, and a green
/// what it was — there is no white in it.
#[test]
fn what_lay_over_a_background_is_what_shows_it_there() {
    for ((x, y), out) in through(greys, lifted([0, 0, 255 * LEVEL, 1])) {
        let grey = (x & 255) as u32;
        let whole = if y & 1 == 0 { rgba(255, 255, 255, grey) } else { rgba(0, 255, 0, grey) };
        assert_eq!(out, if grey == 0 { 0 } else { whole }, "({x}, {y})");
    }
    for ((x, y), out) in through(greys, lifted([1, 255 * LEVEL, 255 * LEVEL, 1])) {
        let ink = rgba(0, 0, 0, 255 - (x & 255) as u32);
        assert_eq!(out, if y & 1 == 0 { ink } else { greys(x, y) }, "({x}, {y})");
    }
}

/// Up to its level a background is there and nothing else; past it a pixel
/// is there by how far, and all there as far off as the softness.
#[test]
fn a_level_is_where_a_background_ends_and_a_softness_how_soon() {
    let alpha = |words| through(greys, lifted(words)).map(|((x, _), out)| (x & 255, out >> 24)).collect::<Vec<_>>();
    // One of its hundred, 2.55 of a byte: no half of one, which two
    // roundings part.
    for (x, alpha) in alpha([0, 50 * LEVEL, 100 * LEVEL, 1]) {
        let told = f64::from((x - 50).clamp(0, 100)) * 2.55;
        assert!((f64::from(alpha) - told).abs() < 0.51, "{x}: {alpha} for {told}");
    }
    // A single step of the scale, and four times all of it.
    assert!(alpha([0, 50 * LEVEL, 1, 1]).iter().all(|&(x, alpha)| alpha == if x > 50 { 255 } else { 0 }));
    for (x, alpha) in alpha([0, 0, 4 * 65535, 1]) {
        assert!((f64::from(alpha) - f64::from(x) / 4.0).abs() < 0.51, "{x}: {alpha}");
    }
}

/// Not lifted, a colour is what it was, as much of it as stays; and what was
/// half there is half of what is left.
#[test]
fn a_colour_not_lifted_keeps_its_background() {
    for ((x, y), out) in through(|_, _| rgba(200, 100, 50, 255), lifted([0, 100 * LEVEL, 125 * LEVEL, 0])) {
        assert_eq!(out, rgba(200, 100, 50, 204), "({x}, {y})");
    }
    for ((x, y), out) in through(|_, _| rgba(102, 34, 0, 100), lifted([0, 0, 255 * LEVEL, 1])) {
        assert_eq!(out, rgba(255, 85, 0, 40), "({x}, {y})");
    }
}

#[test]
fn a_lift_past_what_the_sums_hold_is_refused() {
    for past in [
        [2, 0, 65535, 1],
        [0, 65536, 65535, 1],
        [0, 0, 0, 1],
        [0, 0, 4 * 65535 + 1, 1],
        [0, 0, 65535, 2],
    ] {
        assert!(unmult_words(past).is_none(), "{past:?}");
    }
    assert!(unmult_words([1, 65535, 4 * 65535, 0]).is_some());
}
