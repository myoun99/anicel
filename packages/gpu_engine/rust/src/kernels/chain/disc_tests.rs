//! The most and the least of a picture within so far of a pixel — what fx
//! Simple Choker lets a matte grow and shrink by — on a real GPU, checked
//! against what disc.wgsl's head says, worked out by hand or a pixel at a
//! time, never against a copy of the shader (`kernels/mod.rs` has why).

use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::composite::tests::texel;
use crate::kernels::effects::blur::disc::disc_words;
use crate::kernels::effects::tests::rgba;
use crate::testing::assert_pinned;

const LEAST: u32 = 0;
const MOST: u32 = 1;
const ALL: u32 = 1 << 16;

/// The pixels about one, the nearest first, each with its part of 65536.
type Places = Vec<([i32; 2], u32)>;

fn named(grows: u32, places: &[([i32; 2], u32)]) -> Vec<u32> {
    let words = places.iter().flat_map(|&([across, down], part)| [(across & 0xffff) as u32 | (down as u32) << 16, part]);
    [grows].into_iter().chain(words).collect()
}

pub(super) fn disc(grows: u32, places: &[([i32; 2], u32)]) -> Op<'static> {
    Op::Colour(Colour::Disc(disc_words(&named(grows, places)).expect("a disc")))
}

/// The pixel and the four beside it.
fn plus() -> Places {
    vec![([0, 0], 0), ([0, -1], 0), ([-1, 0], 0), ([1, 0], 0), ([0, 1], ALL)]
}

/// What `op` makes of `picture`, handed it from tiles and from a plane alike.
fn made(op: Op<'static>, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    let of_a_plane = held(&chained(tiles(&picture), &[AS_IT_IS, op.clone()]).expect("chain"));
    let of_tiles = held(&chained(tiles(&picture), &[op]).expect("chain"));
    assert_eq!(of_tiles, of_a_plane, "from tiles and from a plane");
    of_tiles
}

/// Two dots of ink and a field of a clearer one: each dot a plus in its own
/// colour, and between two as opaque the nearest's, or the one before in the
/// table; what is half clear a pixel wider, and as clear.
#[test]
fn what_is_drawn_grows_in_its_own_colour_and_as_clear_as_it_is() {
    let (red, blue, wash) = (rgba(200, 10, 20, 255), rgba(10, 20, 200, 255), rgba(40, 90, 60, 128));
    let picture = move |x: i32, y: i32| match (x, y) {
        (20, 20) => red,
        (22, 20) => blue,
        (40..50, 40..50) => wash,
        _ => 0,
    };
    let out = made(disc(MOST, &plus()), picture);
    for (at, (x, y)) in pixels().enumerate() {
        let near = |[px, py]: [i32; 2]| (x - px).abs() + (y - py).abs() <= 1;
        let sides = i32::from((40..50).contains(&x)) + i32::from((40..50).contains(&y));
        let beside = (39..=50).contains(&x) && (39..=50).contains(&y) && sides > 0;
        let want = match (near([20, 20]), near([22, 20])) {
            // Of the two beside (21, 20), the left is the first told.
            (true, _) => red,
            (false, true) => blue,
            _ if beside => wash,
            _ => 0,
        };
        assert_eq!(out[at], want, "({x}, {y})");
    }
}

/// The least the same way: a hole a plus wide, a side a pixel in — the
/// tiles' own edge as well, past which there is nothing —, and what is half
/// clear as clear.
#[test]
fn what_is_drawn_shrinks_from_all_that_is_clear() {
    let (ink, wash) = (rgba(200, 10, 20, 255), rgba(40, 90, 60, 128));
    let picture = move |x: i32, y: i32| if (x, y) == (20, 20) { 0 } else if x < 60 { ink } else { wash };
    let out = made(disc(LEAST, &plus()), picture);
    for (at, (x, y)) in pixels().enumerate() {
        let edge = x == -128 || x == 255 || y == 0 || y == 255;
        let hole = (x - 20).abs() + (y - 20).abs() <= 1;
        // The clearer one is the least there is beside the ink.
        let want = if edge || hole { 0 } else if x < 59 { ink } else { wash };
        assert_eq!(out[at], want, "({x}, {y})");
    }
}

/// A radius between two is a mean of what each makes: a quarter of a pixel's
/// own, a quarter of the four's beside it, and half of all nine's.
#[test]
fn a_radius_between_two_is_a_mean() {
    let mut nine = plus();
    (nine[0].1, nine[4].1) = (ALL / 4, ALL / 4);
    nine.extend([([-1, -1], 0), ([1, -1], 0), ([-1, 1], 0), ([1, 1], ALL / 2)]);
    let dot = |x: i32, y: i32| if (x, y) == (30, 30) { rgba(255, 255, 255, 255) } else { 0 };
    let out = made(disc(MOST, &nine), dot);
    let alpha = |x: i32, y: i32| out[pixels().position(|at| at == (x, y)).expect("a pixel")] >> 24;
    // 191.25 beside it, and 127.5 at a corner.
    assert_eq!([alpha(30, 30), alpha(31, 30), alpha(30, 29), alpha(29, 29), alpha(32, 30)], [255, 191, 191, 128, 0]);
}

/// Every kind of pixel, by far places too, a pixel at a time in doubles.
#[test]
fn a_disc_is_its_formula_over_every_kind_of_pixel() {
    let places: Places = vec![([0, 0], 9000), ([-3, 1], 0), ([2, -4], 20000), ([31, 7], 1536), ([-12, -40], 35000)];
    let picture = |x: i32, y: i32| if (-128..256).contains(&x) && (0..256).contains(&y) { texel(41, x, y) } else { 0 };
    for grows in [LEAST, MOST] {
        let out = made(disc(grows, &places), picture);
        for (at, (x, y)) in pixels().enumerate().filter(|(at, _)| at % 7 == 0) {
            let mut found = picture(x, y);
            let mut sums = [0.0; 4];
            for &([across, down], part) in &places {
                let pixel = picture(x + across, y + down);
                let (is, was) = (pixel >> 24, found >> 24);
                if if grows == MOST { is > was } else { is < was } {
                    found = pixel;
                }
                let alpha = f64::from(found >> 24);
                for (channel, sum) in sums.iter_mut().enumerate() {
                    let straight = f64::from(found >> (8 * channel) & 255);
                    let laid = if channel == 3 { alpha } else { straight * alpha / 255.0 };
                    *sum += laid * f64::from(part) / f64::from(ALL);
                }
            }
            let alpha = f64::from(out[at] >> 24);
            assert!((alpha - sums[3]).abs() < 0.51, "({x}, {y}): {alpha}, not {:.3} opaque", sums[3]);
            for (channel, sum) in sums.into_iter().take(3).enumerate().filter(|_| alpha > 0.0) {
                let want = sum * 255.0 / sums[3];
                let got = f64::from(out[at] >> (8 * channel) & 255);
                // A premultiplied half of 65535 is as many of the straight.
                assert!((got - want).abs() < 0.51 + 1.0 / alpha, "({x}, {y}) channel {channel}: {got}, not {want:.3}");
            }
        }
    }
}

/// Both of them over every kind of pixel, handed on as a plane: the
/// ledger's.
#[test]
fn every_device_runs_the_pinned_discs() {
    let picture = |x: i32, y: i32| texel(17, x, y);
    let grown = disc(MOST, &[([0, 0], 9000), ([-3, 1], 0), ([2, -4], 21536), ([5, 0], 35000)]);
    let shrunk = disc(LEAST, &[([0, 0], 40000), ([0, 1], 25536)]);
    let words = held(&chained(tiles(picture), &[grown, shrunk]).expect("chain"));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/disc", &bytes);
}

#[test]
fn a_disc_of_no_whole_or_of_too_many_pixels_is_refused() {
    assert!(disc_words(&named(MOST, &plus())).is_some());
    assert!(disc_words(&named(2, &plus())).is_none(), "neither the most nor the least");
    assert!(disc_words(&named(MOST, &[([0, 0], ALL - 1)])).is_none(), "parts of less than all");
    assert!(disc_words(&[MOST, 0, ALL, 0]).is_none(), "half a place");
    assert!(disc_words(&[MOST]).is_none(), "no place");
    let mut many = vec![([0, 0], 0); 127];
    many.push(([0, 0], ALL));
    assert!(disc_words(&named(MOST, &many)).is_some());
    many.insert(0, ([0, 0], 0));
    assert!(disc_words(&named(MOST, &many)).is_none(), "129 of them");
}
