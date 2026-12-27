//! A picture lifted off the background it is laid on — fx Unmult — on a
//! real GPU, by what unmult.wgsl's head says.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::unmult_words;

/// A level of a byte's on the engine's scale.
const LEVEL: u32 = 257;

/// A softness of one: as opaque as a pixel must be, no more and no less.
const ONCE: u32 = 4096;

fn lifted(words: [u32; 4]) -> Op<'static> {
    Op::Colour(Colour::Unmult(unmult_words(words).expect("a lift")))
}

/// Every pixel of `pixel` through `op`.
fn through(pixel: impl Fn(i32, i32) -> u32, op: Op<'static>) -> impl Iterator<Item = ((i32, i32), u32)> {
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
    for ((x, y), out) in through(greys, lifted([0, 0, ONCE, 1])) {
        let grey = (x & 255) as u32;
        let whole = if y & 1 == 0 { rgba(255, 255, 255, grey) } else { rgba(0, 255, 0, grey) };
        assert_eq!(out, if grey == 0 { 0 } else { whole }, "({x}, {y})");
    }
    for ((x, y), out) in through(greys, lifted([1, 255 * LEVEL, ONCE, 1])) {
        let ink = rgba(0, 0, 0, 255 - (x & 255) as u32);
        assert_eq!(out, if y & 1 == 0 { ink } else { greys(x, y) }, "({x}, {y})");
    }
}

/// Up to its level a background is there and nothing else, and what is as far
/// off it as it can be is all there, at any softness; between them a pixel
/// comes in by Schlick's bias of how far it has come, off black and off
/// white alike.
#[test]
fn a_level_is_where_a_background_ends_and_a_softness_how_gently() {
    let alpha = |words| through(greys, lifted(words)).filter(|((_, y), _)| y & 1 == 0);
    for (level, times) in [(0, 1.0), (50, 1.0), (50, 0.25), (120, 4.0), (90, 0.0), (255, 1.0)] {
        for white in [0, 1] {
            let bright = if white == 1 { 255 - level } else { level };
            for ((x, _), out) in alpha([white, bright * LEVEL, (times * 4096.0) as u32, 1]) {
                let x = if white == 1 { 255 - (x & 255) } else { x & 255 };
                let (off, to_go) = (f64::from((x - level as i32).max(0)), f64::from(255 - level));
                let told = if off == 0.0 { 0.0 } else { 255.0 * off / (off + times * (to_go - off)) };
                let got = f64::from(out >> 24);
                assert!((got - told).abs() < 0.51, "{x} off {level}, {times} times, {white}: {got} for {told}");
            }
        }
    }
}

/// Laid back over the background it was lifted off, at a softness of one a
/// picture is itself again: that is what a lift is. What is darker than its
/// black in one channel and brighter in another comes as near as black over
/// it does, and what is brighter than its white as white.
#[test]
fn what_is_lifted_and_laid_back_is_the_picture() {
    let ink = |x: i32, y: i32| rgba((x & 255) as u32, (y & 255) as u32, ((x + 2 * y) & 255) as u32, 255);
    for (white, level) in [(0, 0), (0, 70), (1, 255), (1, 180)] {
        for ((x, y), out) in through(ink, lifted([white, level * LEVEL, ONCE, 1])) {
            let alpha = f64::from(out >> 24) / 255.0;
            let shows = f64::from(level) * (1.0 - alpha);
            for shift in [0, 8, 16] {
                let was = f64::from(ink(x, y) >> shift & 255).clamp(shows, shows + 255.0 * alpha);
                let back = f64::from(out >> shift & 255) * alpha + shows;
                // A colour's half a byte, and the alpha's of how far it goes.
                assert!((back - was).abs() < 1.02, "({x}, {y}) off {level}: {back} for {was}");
            }
            // As opaque as it takes for the channel farthest off it, no less.
            let of = [0, 8, 16].map(|shift| ink(x, y) >> shift & 255);
            let far = if white == 1 { level.saturating_sub(of[0].min(of[1]).min(of[2])) } else { of[0].max(of[1]).max(of[2]).saturating_sub(level) };
            let to_go = if white == 1 { level } else { 255 - level };
            assert!((alpha - f64::from(far) / f64::from(to_go)).abs() < 0.002, "({x}, {y}) off {level}: {alpha}");
        }
    }
}

/// Not lifted, a colour is what it was, as much of it as stays; and what was
/// half there is half of what is left.
#[test]
fn a_colour_not_lifted_keeps_its_background() {
    // 124 off a black of 100, of 155 there are to go: four fifths.
    for ((x, y), out) in through(|_, _| rgba(224, 100, 50, 255), lifted([0, 100 * LEVEL, ONCE, 0])) {
        assert_eq!(out, rgba(224, 100, 50, 204), "({x}, {y})");
    }
    for ((x, y), out) in through(|_, _| rgba(102, 34, 0, 100), lifted([0, 0, ONCE, 1])) {
        assert_eq!(out, rgba(255, 85, 0, 40), "({x}, {y})");
    }
}

#[test]
fn a_lift_past_what_the_sums_hold_is_refused() {
    for past in [[2, 0, ONCE, 1], [0, 65536, ONCE, 1], [0, 0, 4 * ONCE + 1, 1], [0, 0, ONCE, 2]] {
        assert!(unmult_words(past).is_none(), "{past:?}");
    }
    assert!(unmult_words([1, 65535, 4 * ONCE, 0]).is_some());
    assert!(unmult_words([0, 0, 0, 1]).is_some());
}
