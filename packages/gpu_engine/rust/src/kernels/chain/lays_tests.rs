//! What lays a picture with that picture blurred — fx Unsharp Mask's away
//! from it (apart.wgsl), fx Channel Blur's a colour of it at a time
//! (taken.wgsl) — on a real GPU, by what the files' heads say of them,
//! worked out by hand — never against a CPU copy of them (`kernels/mod.rs`
//! has why). What stands for the picture blurred is, here, what a cast
//! puts: one colour, as opaque as the pixel to the left.

use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{apart_words, cast_words, taken_words};

const ALPHAS: [u32; 4] = [255, 0, 128, 40];

fn alpha(x: i32, y: i32) -> u32 {
    ALPHAS[(x * 3 + y).rem_euclid(4) as usize]
}

/// Ink of every colour in four alphas, one of them none.
fn ink(x: i32, y: i32) -> u32 {
    rgba((x & 255) as u32, (y & 255) as u32, 77, alpha(x, y))
}

/// A colour whose red, green and blue are told apart.
const CASTS: u32 = 200 | 90 << 8 | 30 << 16;

/// `colour` one pixel to the right of what is drawn.
fn cast(colour: u32) -> Op<'static> {
    Op::Colour(Colour::Cast(cast_words([colour, 65535, 1024, 0, 0]).expect("a cast")))
}

/// What `lays` makes of the ink and what it casts of `colour` — the ink
/// handed as tiles; as a plane, whose faint pixels hold their colour less
/// finely, a byte off at most, and as opaque.
fn laid(colour: u32, lays: Lays) -> Vec<u32> {
    let laid = Op::Laid { lays, against: Against::Back(1) };
    let of_tiles = held(&chained(tiles(ink), &[cast(colour), laid.clone()]).expect("chain"));
    let of_a_plane = held(&chained(tiles(ink), &[AS_IT_IS, cast(colour), laid]).expect("chain"));
    for (&a, &b) in of_tiles.iter().zip(&of_a_plane) {
        let off = [0, 8, 16, 24].map(|shift| (a >> shift & 255).abs_diff(b >> shift & 255));
        assert!(off[..3].iter().all(|&off| off <= 1) && off[3] == 0, "{a:08x} of tiles, {b:08x} of a plane");
    }
    of_tiles
}

/// Each colour goes on away from the blurred one's by what they are apart
/// times over, less the threshold, and no further than none or whole; its
/// alpha stays. Over the blurred one's own alpha, however faint — and where
/// that has none, nowhere.
#[test]
fn a_colour_goes_on_away_from_the_blurred_one() {
    // Times, its 65535ths, the threshold of 255; and where a red of 60 and
    // one of 200 go from the 100 of the cast, and a green of 60 from its 90.
    for (times, part, least, wants) in [
        (1, 0, 0, (20, 255, 30)),
        (0, 65535, 0, (20, 255, 30)),
        (0, 32768, 0, (40, 250, 45)),
        (0, 32768, 20, (50, 240, 55)),
        (3, 0, 30, (30, 255, 60)),
        (2, 0, 40, (60, 255, 60)),
        (0, 0, 0, (60, 200, 60)),
    ] {
        let words = apart_words([times, part, least * 257]).expect("times and a threshold");
        let out = laid(100 | 90 << 8 | 77 << 16, Lays::Apart(words));
        for (at, (x, y)) in pixels().enumerate() {
            let own = alpha(x, y);
            let from = if x == -128 { 0 } else { alpha(x - 1, y) };
            if own == 0 {
                assert_eq!(out[at], 0, "({x}, {y})");
                continue;
            }
            assert_eq!(out[at] >> 24, own, "({x}, {y})");
            if from == 0 {
                assert_eq!(out[at], ink(x, y), "({x}, {y}): nothing to go away from");
                continue;
            }
            assert_eq!(out[at] >> 16 & 255, 77, "({x}, {y}): its blue is the cast's");
            if y & 255 == 60 {
                assert_eq!(out[at] >> 8 & 255, wants.2, "({x}, {y})'s green, {times} {part} {least}");
            }
            match x & 255 {
                60 => assert_eq!(out[at] & 255, wants.0, "({x}, {y}) under it, {times} {part} {least}"),
                200 => assert_eq!(out[at] & 255, wants.1, "({x}, {y}) over it, {times} {part} {least}"),
                _ => {}
            }
        }
    }
}

/// The colours named are the other picture's, however faint that is there —
/// the pixel's own where it is clear —, the rest and the alpha the pixel's
/// own; and past the rectangle nothing is left.
#[test]
fn colours_are_taken_as_they_are_and_not_as_opaque_as_they_lie() {
    let paper = [-100, 10, 200, 240];
    let [left, top, right, bottom] = paper;
    for colours in 1..8u32 {
        let words = [colours, left as u32, top as u32, right as u32, bottom as u32];
        let out = laid(CASTS, Lays::Taken(taken_words(words).expect("a colour")));
        for (at, (x, y)) in pixels().enumerate() {
            let own = alpha(x, y);
            let inside = x >= left && x < right && y >= top && y < bottom;
            if own == 0 || !inside {
                assert_eq!(out[at], 0, "({x}, {y}) of {colours}");
                continue;
            }
            // The cast's, as opaque as the pixel to the left.
            let there = x > -128 && alpha(x - 1, y) > 0;
            let mut want = own << 24;
            for (nth, shift) in [0, 8, 16].into_iter().enumerate() {
                let of_it = there && colours >> nth & 1 == 1;
                want |= (if of_it { CASTS } else { ink(x, y) } >> shift & 255) << shift;
            }
            assert_eq!(out[at], want, "({x}, {y}) of {colours}: {:08x}, not {want:08x}", out[at]);
        }
    }
}

#[test]
fn words_past_what_the_two_hold_are_refused() {
    assert!(apart_words([255, 65535, 65535]).is_some());
    for words in [[256, 0, 0], [0, 65536, 0], [0, 0, 65536]] {
        assert!(apart_words(words).is_none(), "{words:?}");
    }
    assert!(taken_words([7, 0, 0, 0, 0]).is_some());
    for colours in [0, 8] {
        assert!(taken_words([colours, 0, 0, 1, 1]).is_none(), "{colours}");
    }
}
