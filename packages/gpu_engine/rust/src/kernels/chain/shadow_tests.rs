//! fx Drop Shadow's ops on a real GPU — what a picture casts, and the
//! picture laid over it — checked against what is worked out by hand from
//! the two shaders' heads, never against a CPU copy of them
//! (`kernels/mod.rs` has why).

use super::{Against, Colour, Op};
use super::tests::{AS_IT_IS, blur, chained, held, pixels, tiles};
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{CAST_WORDS, cast_words};

const WHOLE: u32 = 65535;
const TWO_FIFTHS: u32 = 26214;

/// The picture over what the op before put.
const PICTURE_OVER: Op<'static> = Op::Laid { lays: Lays::Over([]), against: Against::Back(1) };

/// A shadow fallen so many pixels to the right and down.
fn cast(share: u32, right: f64, down: f64) -> Op<'static> {
    let [right, down] = [right, down].map(|by| (by * 1024.0) as i32 as u32);
    Op::Colour(Colour::Cast(cast_words([0xf01e3c, share, right, down, 0]).expect("a cast")))
}

/// Ink of every colour in four alphas, to the last pixel of the grid.
fn ink(x: i32, y: i32) -> u32 {
    let alpha = [255, 0, 128, 40][(x * 3 + y).rem_euclid(4) as usize];
    rgba((x & 255) as u32, (y & 255) as u32, 77, alpha)
}

/// One colour as opaque as the pixel it falls from, however far that is
/// and whichever way, a share of it where one is named — and none where
/// that pixel lies past the grid, read from tiles or from a plane, whose
/// row before or after holds one.
#[test]
fn a_cast_is_one_colour_as_opaque_as_what_casts_it() {
    let grid: Vec<_> = pixels().collect();
    let holds = |x, y| (-128..256).contains(&x) && (0..256).contains(&y);
    let is_in = grid.iter().all(|&(x, y)| holds(x, y));
    assert!(is_in && grid.len() == 384 * 256, "⛔premise: the grid's pixels");
    for (right, down) in [(3, -2), (-200, 0), (0, 130), (0, 0), (-1, 255), (384, 0)] {
        for (share, shown) in [(WHOLE, [255, 0, 128, 40]), (TWO_FIFTHS, [102, 0, 51, 16])] {
            let one = cast(share, f64::from(right), f64::from(down));
            let of_tiles = held(&chained(tiles(ink), &[one.clone()]).expect("chain"));
            let of_a_plane = held(&chained(tiles(ink), &[AS_IT_IS, one]).expect("chain"));
            for (at, &(x, y)) in grid.iter().enumerate() {
                let (of_x, of_y) = (x - right, y - down);
                let alpha = if holds(of_x, of_y) { shown[(of_x * 3 + of_y).rem_euclid(4) as usize] } else { 0 };
                let want = if alpha == 0 { 0 } else { rgba(0x3c, 0x1e, 0xf0, alpha) };
                let got = (of_tiles[at], of_a_plane[at]);
                assert_eq!(got, (want, want), "({x}, {y}) of a cast {right}, {down} away");
            }
        }
    }
}

/// A shadow that falls between pixels lies on each by how much of it does.
#[test]
fn a_cast_falls_between_pixels_too() {
    let dot = |x: i32, y: i32| if (x, y) == (10, 10) { rgba(9, 9, 9, 255) } else { 0 };
    let fallen = |right, down| {
        let out = held(&chained(tiles(dot), &[cast(WHOLE, right, down)]).expect("chain"));
        pixels().zip(out).filter(|&(_, pixel)| pixel != 0).map(|(at, pixel)| (at, pixel >> 24)).collect::<Vec<_>>()
    };
    assert_eq!(fallen(3.25, 0.0), [((13, 10), 191), ((14, 10), 64)]);
    assert_eq!(fallen(0.0, -1.5), [((10, 8), 128), ((10, 9), 128)]);
    // Three quarters and a quarter across, of a half and a half down.
    assert_eq!(fallen(-0.75, 0.5), [((9, 10), 96), ((10, 10), 32), ((9, 11), 96), ((10, 11), 32)]);
}

/// Light through a pixel half clear takes half of its colour, and of one a
/// quarter clear a quarter of it — twice as much where it is stained twice,
/// and never more than all; a pixel that lets none through gives none.
#[test]
fn a_cast_takes_the_colour_of_what_light_goes_through() {
    const INK: [u32; 3] = [200, 100, 0];
    let stained = |stain: u32, alpha: u32| {
        let picture = move |_: i32, _: i32| rgba(INK[0], INK[1], INK[2], alpha);
        let words = cast_words([0xf01e3c, WHOLE, 0, 0, stain]).expect("a cast");
        held(&chained(tiles(picture), &[Op::Colour(Colour::Cast(words))]).expect("chain"))[0]
    };
    // As much of the ink's as `own` of 255, of the shadow's what is left.
    let mixed = |own: u32, alpha: u32| {
        let [r, g, b] = [0, 1, 2].map(|at| ([0x3c, 0x1e, 0xf0][at] * (255 - own) + INK[at] * own + 127) / 255);
        rgba(r, g, b, alpha)
    };
    for alpha in [255, 191, 127, 63] {
        assert_eq!(stained(0, alpha), mixed(0, alpha), "none, {alpha}");
        assert_eq!(stained(4096, alpha), mixed(255 - alpha, alpha), "once, {alpha}");
        assert_eq!(stained(2048, alpha), mixed((255 - alpha) / 2, alpha), "half, {alpha}");
        assert_eq!(stained(8192, alpha), mixed((2 * (255 - alpha)).min(255), alpha), "twice, {alpha}");
    }
    assert_eq!(stained(8192, 0), 0);
}

/// The picture lies over what it casts: whole where it is opaque, and the
/// shadow through it as far as it is clear.
#[test]
fn a_picture_lies_over_what_it_casts() {
    let picture = |x: i32, y: i32| match (x, y) {
        (10, 10) => rgba(200, 100, 0, 255),
        (12, 10) => rgba(200, 100, 0, 128),
        (13, 10) => rgba(9, 9, 9, 255),
        _ => 0,
    };
    let out = held(&chained(tiles(picture), &[cast(WHOLE, 1.0, 0.0), PICTURE_OVER]).expect("chain"));
    let at = |at| pixels().position(|pixel| pixel == at).map(|at| out[at]).expect("a pixel");
    assert_eq!(at((10, 10)), rgba(200, 100, 0, 255), "nothing casts on it");
    assert_eq!(at((11, 10)), rgba(0x3c, 0x1e, 0xf0, 255), "the shadow of the one beside it");
    assert_eq!(at((12, 10)), rgba(200, 100, 0, 128), "a clear pixel casts none");
    assert_eq!(at((13, 10)), rgba(9, 9, 9, 255), "over the shadow");
    assert_eq!(at((14, 10)), rgba(0x3c, 0x1e, 0xf0, 255));
    assert_eq!(at((15, 10)), 0);

    // The half-clear pixel over its own shadow: 128 of 255, and half of
    // what that leaves of 128 more.
    let out = held(&chained(tiles(picture), &[cast(WHOLE, 0.0, 0.0), PICTURE_OVER]).expect("chain"));
    let at = pixels().position(|pixel| pixel == (12, 10)).map(|at| out[at]);
    assert_eq!(at, Some(rgba(153, 77, 80, 192)));
}

/// A cast goes to the blur after it unrounded (I-226-Q1 「fx 사이 16bit
/// 이상」): run apart, a byte rounded between them shows.
#[test]
fn a_cast_hands_its_pixels_on_unrounded() {
    let faint = cast(TWO_FIFTHS / 7, 5.0, 3.0);
    let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let whole = held(&chained(tiles(ink), &[faint.clone(), blurred.clone()]).expect("chain"));
    let rounded = chained(tiles(ink), &[faint]).expect("chain");
    let apart = held(&chained(rounded.buffer().clone(), &[blurred]).expect("chain"));
    assert_ne!(whole, apart);
}

#[test]
fn a_cast_past_what_it_holds_is_refused() {
    const FAR: u32 = (1 << 26) - 1;
    let held: [u32; CAST_WORDS] = [0xffffff, WHOLE, FAR, FAR.wrapping_neg(), 8192];
    assert_eq!(cast_words(held), Some(held));
    for (at, word) in [
        (0, 1 << 24),
        (1, 65536),
        (2, FAR + 1),
        (3, (FAR + 1).wrapping_neg()),
        (2, i32::MIN as u32),
        (4, 8193),
    ] {
        let mut words = held;
        words[at] = word;
        assert!(cast_words(words).is_none(), "word {at} of {word}");
    }
}
