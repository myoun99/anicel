//! A picture under a matte — fx Simple Choker's, a feathered wipe's — on a
//! real GPU, by what matte.wgsl's head says of it, worked out by hand — never
//! against a CPU copy of it (`kernels/mod.rs` has why). What it is made of
//! is, here, what a cast puts: an alpha known at every pixel.

use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{cast_words, matrix_words, matte_words};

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
    Op::Colour(Colour::Cast(cast_words([CASTS, share, (right * 1024) as u32, 0, 0]).expect("a cast")))
}

fn matte(cuts: u32) -> Op<'static> {
    Op::Laid { lays: Lays::Matte(matte_words([cuts]).expect("a matte")), against: Against::Back(1) }
}

const STANDS: u32 = 0;
const CUTS: u32 = 1;

/// Every pixel as opaque as it lies between the levels `low` and the next,
/// of 255: what an op put past a byte, to be seen. 15 times over and 17.
pub(super) fn a_level_whole(low: u32) -> [Op<'static>; 2] {
    let more = |times: f64, less: f64| {
        let mut values = [0.0; 20];
        (values[0], values[6], values[12]) = (1.0, 1.0, 1.0);
        (values[18], values[19]) = (times, -less);
        Op::Colour(Colour::Matrix(matrix_words(&values).expect("held")))
    };
    [more(15.0, f64::from(15 * low)), more(17.0, 0.0)]
}

/// As opaque as what was put; the colour the pixel's own.
#[test]
fn a_matte_is_as_opaque_as_what_was_put() {
    // Half of 128 is 64, and of 40 20.
    for (share, wants) in [(WHOLE, [255, 0, 128, 40]), (32768, [128, 0, 64, 20])] {
        let of_tiles = held(&chained(tiles(ink), &[cast(share, 0), matte(STANDS)]).expect("chain"));
        let ops = [AS_IT_IS, cast(share, 0), matte(STANDS)];
        let of_a_plane = held(&chained(tiles(ink), &ops).expect("chain"));
        for (at, (x, y)) in pixels().enumerate() {
            let alpha = wants[(x * 3 + y).rem_euclid(4) as usize];
            let want = if alpha == 0 { 0 } else { ink(x, y) & 0xffffff | alpha << 24 };
            assert_eq!((of_tiles[at], of_a_plane[at]), (want, want), "({x}, {y}) of {share}");
        }
    }
}

/// Past what is drawn the matte has the colour that falls there, whatever
/// lies under a clear pixel; and how much shows is what was put alone: what
/// the pixel shows of itself says nothing.
#[test]
fn a_matte_past_what_is_drawn_has_the_colour_that_falls_there() {
    let ops = [cast(WHOLE, 1), matte(STANDS)];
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

/// It reads what was put unrounded (I-226-Q1 「fx 사이 16bit 이상」): 64 of
/// the 257 steps between one level and the next is a quarter of the way.
#[test]
fn a_matte_reads_what_was_put_unrounded() {
    let white = |_: i32, _: i32| rgba(255, 255, 255, 255);
    for (step, alpha) in [(0, 0), (64, 64), (193, 191), (257, 255)] {
        let [fifteen, whole] = a_level_whole(127);
        let ops = [cast(127 * 257 + step, 0), matte(STANDS), fifteen, whole];
        let out = held(&chained(tiles(white), &ops).expect("chain"));
        let want = if alpha == 0 { 0 } else { rgba(255, 255, 255, alpha) };
        assert!(out.iter().all(|&pixel| pixel == want), "{step} steps: {:08x}, not {want:08x}", out[0]);
    }
}

/// One that cuts leaves of a pixel's own alpha as much as itself is: what
/// falls beside the pixel there, and nothing where the pixel shows nothing.
#[test]
fn a_matte_that_cuts_leaves_that_much_of_the_pixel() {
    let ops = [cast(WHOLE, 1), matte(CUTS)];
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
fn a_matte_that_neither_stands_nor_cuts_is_refused() {
    assert_eq!([STANDS, CUTS, 2].map(|cuts| matte_words([cuts])), [Some([STANDS]), Some([CUTS]), None]);
}
