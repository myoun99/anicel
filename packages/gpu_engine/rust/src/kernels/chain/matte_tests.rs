//! A picture under a matte — fx Simple Choker's, a feathered wipe's — on a
//! real GPU, by what matte.wgsl's head says of it, worked out by hand — never
//! against a CPU copy of it (`kernels/mod.rs` has why). What it is made of
//! is, here, what a cast puts: an alpha known at every pixel.

use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{MATTE_WORDS, cast_words, matte_words};

const WHOLE: u32 = 65535;

const ALPHAS: [u32; 4] = [255, 0, 128, 40];

/// Ink of every colour in four alphas, one of them none: its colour lies
/// under it still.
fn ink(x: i32, y: i32) -> u32 {
    rgba((x & 255) as u32, (y & 255) as u32, 77, ALPHAS[(x * 3 + y).rem_euclid(4) as usize])
}

/// What a cast here is of: red, green and blue all told apart.
const CASTS: u32 = 200 | 90 << 8 | 30 << 16;

/// Casts `right` of what it reads, `share` of its alpha.
fn cast(share: u32, right: i32) -> Op<'static> {
    Op::Colour(Colour::Cast(cast_words([CASTS, share, (right * 1024) as u32, 0]).expect("a cast")))
}

fn matte(low: u32, high: u32, cuts: u32) -> Op<'static> {
    Op::Laid { lays: Lays::Matte(matte_words([low, high, cuts]).expect("two levels")), against: Against::Back(1) }
}

fn choke(low: u32, high: u32) -> Op<'static> {
    matte(low, high, 0)
}

/// Clear at the lower level and under it, opaque at the higher and over it,
/// as far along between; the colour the pixel's own.
#[test]
fn a_matte_is_as_opaque_as_its_blur_lies_between_two_levels() {
    // 40 of 128 is 79.7 of 255; 108 of 210, 131.1; 20 of 210, 24.3.
    for (low, high, wants) in [
        (0, 255, [255, 0, 128, 40]),
        (0, 128, [255, 0, 255, 80]),
        (20, 230, [255, 0, 131, 24]),
        (40, 128, [255, 0, 255, 0]),
        (127, 128, [255, 0, 255, 0]),
        // Half the way is 32767.5 of 65535: to the nearest, half up.
        (127, 129, [255, 0, 128, 0]),
    ] {
        let of_tiles = held(&chained(tiles(ink), &[cast(WHOLE, 0), choke(low, high)]).expect("chain"));
        let ops = [AS_IT_IS, cast(WHOLE, 0), choke(low, high)];
        let of_a_plane = held(&chained(tiles(ink), &ops).expect("chain"));
        for (at, (x, y)) in pixels().enumerate() {
            let alpha = wants[(x * 3 + y).rem_euclid(4) as usize];
            let want = if alpha == 0 { 0 } else { ink(x, y) & 0xffffff | alpha << 24 };
            assert_eq!((of_tiles[at], of_a_plane[at]), (want, want), "({x}, {y}) between {low} and {high}");
        }
    }
}

/// Past what is drawn the matte has the colour that falls there, whatever
/// lies under a clear pixel; and how much shows is the blurred picture's
/// alone: what the pixel shows of itself says nothing.
#[test]
fn a_matte_past_what_is_drawn_has_the_colour_that_falls_there() {
    let ops = [cast(WHOLE, 1), choke(0, 255)];
    let out = held(&chained(tiles(ink), &ops).expect("chain"));
    let mut fallen = 0;
    for (at, (x, y)) in pixels().enumerate() {
        // What falls here is the pixel's to the left; none does past the grid.
        let alpha = if x == -128 { 0 } else { ALPHAS[((x - 1) * 3 + y).rem_euclid(4) as usize] };
        let shows = ink(x, y) >> 24 > 0;
        let colour = if shows { ink(x, y) & 0xffffff } else { CASTS };
        let want = if alpha == 0 { 0 } else { colour | alpha << 24 };
        assert_eq!(out[at], want, "({x}, {y})");
        fallen += usize::from(!shows && alpha > 0);
    }
    assert!(fallen > 384 * 256 / 5, "⛔premise: {fallen} clear pixels it falls on");
}

/// It reads the blur unrounded (I-226-Q1 「fx 사이 16bit 이상」): 64 of the
/// 257 steps between one level and the next is a quarter of the way.
#[test]
fn a_matte_reads_its_blur_unrounded() {
    let white = |_: i32, _: i32| rgba(255, 255, 255, 255);
    for (step, alpha) in [(0, 0), (64, 64), (193, 191), (257, 255)] {
        let ops = [cast(127 * 257 + step, 0), choke(127, 128)];
        let out = held(&chained(tiles(white), &ops).expect("chain"));
        let want = if alpha == 0 { 0 } else { rgba(255, 255, 255, alpha) };
        assert!(out.iter().all(|&pixel| pixel == want), "{step} steps: {:08x}, not {want:08x}", out[0]);
    }
}

/// One that cuts leaves of a pixel's own alpha as much as itself is: what
/// falls beside the pixel there, and nothing where the pixel shows nothing.
#[test]
fn a_matte_that_cuts_leaves_that_much_of_the_pixel() {
    let ops = [cast(WHOLE, 1), matte(0, 255, 1)];
    let out = held(&chained(tiles(ink), &ops).expect("chain"));
    for (at, (x, y)) in pixels().enumerate() {
        let cut = if x == -128 { 0 } else { ALPHAS[((x - 1) * 3 + y).rem_euclid(4) as usize] };
        let own = ink(x, y) >> 24;
        // 128 of 40, of 255: 20.08; 40 of 255, 40.
        let alpha = (own * cut + 127) / 255;
        let want = if alpha == 0 { 0 } else { ink(x, y) & 0xffffff | alpha << 24 };
        assert_eq!(out[at], want, "({x}, {y}) of {own} under {cut}");
    }
}

#[test]
fn a_matte_of_no_level_over_another_is_refused() {
    let held: [u32; MATTE_WORDS] = [254, 255, 1];
    assert_eq!(matte_words(held), Some(held));
    for words in [[0, 0, 0], [9, 8, 0], [3, 256, 0], [3, 4, 2]] {
        assert!(matte_words(words).is_none(), "{words:?}");
    }
}
