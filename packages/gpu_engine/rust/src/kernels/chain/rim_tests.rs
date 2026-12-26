//! The paper's rim lit — fx Bevel Edges — on a real GPU, by what rim.wgsl's
//! head says of it, worked out by hand.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{RIM_WORDS, rim_words};
use crate::testing::assert_pinned;

/// A paper wider than tall, well inside the tiles: 50 by 30.
const PAPER: [i32; 4] = [10, 20, 60, 50];

/// 40 and 20 of 255.
const ACROSS: i32 = 40 * 257;
const DOWN: i32 = 20 * 257;

/// [`PAPER`]'s rim, `deep` pixels in, lit by `across` on the right and `down`
/// at the bottom.
fn rim(deep: f64, across: [i32; 3], down: [i32; 3]) -> Op<'static> {
    let mut words = PAPER.to_vec();
    words.push((deep * 1024.0) as i32);
    words.extend(across.iter().chain(&down));
    let words: Vec<u32> = words.into_iter().map(|word| word as u32).collect();
    Op::Colour(Colour::Rim(rim_words(words.try_into().expect("a rim's words")).expect("a rim")))
}

/// What `op` makes of `picture` at each of `asked`.
fn made<const ASKED: usize>(op: Op<'static>, picture: impl Fn(i32, i32) -> u32, asked: [(i32, i32); ASKED]) -> [u32; ASKED] {
    let out = held(&chained(tiles(picture), &[op]).expect("chain"));
    asked.map(|asked| pixels().position(|pixel| pixel == asked).map(|at| out[at]).expect("a pixel"))
}

fn grey(value: u32) -> u32 {
    rgba(value, value, value, 255)
}

/// Three pixels and a half in from each edge: whole, whole, whole, half and
/// none.
#[test]
fn each_side_is_lit_by_how_it_faces_the_light() {
    let lit = || rim(3.5, [ACROSS; 3], [DOWN; 3]);
    let grey_there = |_, _| grey(100);
    let middle = 35;
    let from_the_left = [(9, middle), (10, middle), (12, middle), (13, middle), (14, middle)];
    assert_eq!(made(lit(), grey_there, from_the_left), [100, 60, 60, 80, 100].map(grey));
    let from_the_right = [(60, middle), (59, middle), (57, middle), (56, middle), (55, middle)];
    assert_eq!(made(lit(), grey_there, from_the_right), [100, 140, 140, 120, 100].map(grey));
    let from_the_top = [(35, 19), (35, 20), (35, 22), (35, 23), (35, 24)];
    assert_eq!(made(lit(), grey_there, from_the_top), [100, 80, 80, 90, 100].map(grey));
    let from_the_bottom = [(35, 50), (35, 49), (35, 47), (35, 46), (35, 45)];
    assert_eq!(made(lit(), grey_there, from_the_bottom), [100, 120, 120, 110, 100].map(grey));
}

/// On a corner's diagonal each of the two slopes has half of the pixel, and
/// beside it the nearer side's all of it. In the middle, as deep from either
/// side, the two meet on a line between two rows.
#[test]
fn two_slopes_meet_along_a_diagonal() {
    let whole = || rim(15.0, [ACROSS; 3], [DOWN; 3]);
    let grey_there = |_, _| grey(100);
    let [left, right, top, bottom] = [60, 140, 80, 120];
    let half = |one: u32, other: u32| grey((one + other) / 2);
    let corners = [(12, 22), (57, 22), (57, 47), (12, 47)];
    let halves = [half(left, top), half(right, top), half(right, bottom), half(left, bottom)];
    assert_eq!(made(whole(), grey_there, corners), halves);
    let beside = [(13, 22), (12, 23), (56, 22), (57, 23), (56, 47), (57, 46), (13, 47), (12, 46)];
    let has = [top, left, top, right, bottom, right, bottom, left];
    assert_eq!(made(whole(), grey_there, beside), has.map(grey));
    assert_eq!(made(whole(), grey_there, [(34, 33), (34, 34), (34, 35), (34, 36)]), [top, top, bottom, bottom].map(grey));
}

/// Three and a half in, the slopes of a corner cover three quarters of the
/// fourth pixel on its diagonal, an ell: of the 20 and the 40 darker each
/// three eighths.
#[test]
fn an_edge_that_ends_within_a_pixel_covers_an_ell_of_a_corners() {
    let lit = rim(3.5, [ACROSS; 3], [DOWN; 3]);
    assert_eq!(made(lit, |_, _| grey(200), [(13, 23), (14, 24)]), [200 - 22, 200].map(grey));
}

/// A paper of an odd width as deep as its middle: the two slopes halve the
/// column there, and lit as much as darkened it is as it was.
#[test]
fn two_slopes_that_meet_in_a_pixel_halve_it() {
    let mut words: Vec<u32> = [10, 20, 15, 60, 5 * 512].map(|word: i32| word as u32).to_vec();
    words.extend([ACROSS as u32; 3]);
    words.extend([0; 3]);
    let lit = Op::Colour(Colour::Rim(rim_words(words.try_into().expect("a rim's words")).expect("a rim")));
    let row = [(10, 40), (11, 40), (12, 40), (13, 40), (14, 40)];
    assert_eq!(made(lit, |_, _| grey(100), row), [60, 60, 100, 140, 140].map(grey));
}

/// Each colour by its own light, no farther than there is way to go, and the
/// alpha as it was.
#[test]
fn a_rim_lights_each_colour_and_keeps_the_alpha() {
    let lit = || rim(5.0, [65535, -30 * 257, 0], [0; 3]);
    let picture = |_, y: i32| if y < 30 { rgba(50, 200, 70, 102) } else { 0 };
    let at = [(10, 25), (59, 25), (59, 40)];
    assert_eq!(made(lit(), picture, at), [rgba(0, 230, 70, 102), rgba(255, 170, 70, 102), 0]);
}

#[test]
fn every_device_lights_the_pinned_rim() {
    let ink = |x: i32, y: i32| rgba((x * 7 & 255) as u32, (x * y & 255) as u32, (y * 5 & 255) as u32, 40 + (y & 127) as u32);
    let lit = rim(7.3, [30011, -20021, 65535], [-45007, 9001, 101]);
    let out = held(&chained(tiles(ink), &[lit]).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/a-rim", &bytes);
}

#[test]
fn a_rim_past_what_its_sums_hold_is_refused() {
    let far = (1 << 20) - 1;
    let most: [i32; RIM_WORDS] = [-far, far, far, -far, (1 << 30) - 1, 65535, -65535, 0, -65535, 65535, 1];
    let words = most.map(|word| word as u32);
    assert_eq!(rim_words(words), Some(words));
    for (at, past) in [(0, -far - 1), (3, far + 1), (4, 1 << 30), (4, -1), (5, 65536), (10, -65536)] {
        let mut words = words;
        words[at] = past as u32;
        assert_eq!(rim_words(words), None, "word {at} of {past}");
    }
}
