//! The laws that make a pixel of the ones round it — fx Sharpen and Find
//! Edges — on a real GPU, checked against what is worked out from their
//! shaders' heads, by hand or in doubles, never against a CPU copy of them
//! (`kernels/mod.rs` has why).

use super::pattern_tests::lab_of;
use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::change_tests::oklab_table;
use crate::kernels::effects::{edges_words, in_lab_words, sharpen_words};
use crate::testing::assert_pinned;

/// A paper well inside the tiles, on none of their edges.
const PAPER: [i32; 4] = [10, 20, 60, 50];

const ONCE: u32 = 1 << 12;

fn sharpened(times: u32) -> Op<'static> {
    Op::Colour(Colour::Sharpen(sharpen_words([times]).expect("a sharpening")))
}

/// Lines `times` as dark as what lies on their two sides is unlike — or as
/// light, on black.
fn edges(light: bool, times: u32) -> [Op<'static>; 2] {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let words = [left, top, right, bottom, u32::from(light), times];
    [
        Op::Colour(Colour::Lab(in_lab_words(oklab_table()).expect("OKLab's table"))),
        Op::Colour(Colour::Edges(edges_words(words).expect("an edge finder"))),
    ]
}

fn grey(value: i32, alpha: u32) -> u32 {
    let value = value as u32;
    if alpha == 0 { 0 } else { rgba(value, value, value, alpha) }
}

/// What `ops` make of `picture` at each of `asked`, handed it from tiles —
/// and from a plane the same but for a byte's step, which holds a half-clear
/// colour as finely as what covers it.
fn made(ops: &[Op<'static>], picture: impl Fn(i32, i32) -> u32, asked: &[(i32, i32)]) -> Vec<u32> {
    let of_tiles = held(&chained(tiles(&picture), ops).expect("chain"));
    let of_a_plane = held(&chained(tiles(&picture), &[&[AS_IT_IS], ops].concat()).expect("chain"));
    let at = |asked: &(i32, i32)| pixels().position(|pixel| pixel == *asked).expect("a pixel of the tiles");
    let of = |out: &[u32]| asked.iter().map(|asked| out[at(asked)]).collect::<Vec<_>>();
    let (of_tiles, of_a_plane) = (of(&of_tiles), of(&of_a_plane));
    for (one, other) in of_tiles.iter().zip(&of_a_plane) {
        let near = [0, 8, 16, 24].iter().all(|shift| (one >> shift & 255).abs_diff(other >> shift & 255) <= 1);
        assert!(near, "{one:08x} from tiles and {other:08x} from a plane");
    }
    of_tiles
}

/// 100 among 90, 110, 100 and 80 is 20 past them all: once that is 120,
/// a quarter of it 105. Past white is white, and under black is black.
#[test]
fn a_pixel_is_taken_from_the_four_beside_it() {
    let cross = |centre: i32| {
        move |x: i32, y: i32| match (x - 30, y - 30) {
            (0, 0) => grey(centre, 255),
            (-1, 0) => grey(90, 255),
            (1, 0) => grey(110, 255),
            (0, -1) => grey(80, 255),
            _ => grey(100, 255),
        }
    };
    let centre = [(30, 30)];
    assert_eq!(made(&[sharpened(ONCE)], cross(100), &centre), [grey(120, 255)]);
    assert_eq!(made(&[sharpened(ONCE / 4)], cross(100), &centre), [grey(105, 255)]);
    assert_eq!(made(&[sharpened(64 * ONCE)], cross(100), &centre), [grey(255, 255)]);
    assert_eq!(made(&[sharpened(ONCE)], cross(60), &centre), [grey(0, 255)]);
    assert_eq!(made(&[sharpened(0)], cross(77), &centre), [grey(77, 255)]);
}

/// A colour is apart from one beside it by as much as that covers: 100 is 80
/// past a 20 two fifths there, 32 of it, and what is clear — or past the
/// tiles — takes nothing from it, whatever colour a stored one holds. How
/// opaque a pixel is, is sharpened by itself, and nothing comes where there
/// was nothing.
#[test]
fn a_colour_is_sharpened_against_what_covers_and_no_more() {
    let beside = |x: i32, y: i32| match (x, y) {
        (29, 30) => grey(20, 102),
        _ => grey(100, 255),
    };
    assert_eq!(made(&[sharpened(ONCE)], beside, &[(30, 30)]), [grey(132, 255)]);
    let spot = |x: i32, y: i32| match (x, y) {
        (30, 30) => rgba(10, 20, 40, 60),
        (-128, 0) => rgba(10, 20, 40, 60),
        // Clear, and holding a colour.
        _ => 0x00ff_ffff,
    };
    let sharp = rgba(10, 20, 40, 180);
    let half = made(&[sharpened(ONCE / 2)], spot, &[(30, 30), (31, 30), (-128, 0), (255, 0)]);
    assert_eq!(half, [sharp, 0, sharp, 0]);
}

/// How dark a line `picture` has at (x, y), of 1: how unlike what lies on
/// its two sides is, by all four of its parts at once along the way they
/// change most — the head's own words, in doubles.
fn unlike(picture: &impl Fn(i32, i32) -> u32, x: i32, y: i32) -> f64 {
    let part = |x: i32, y: i32| {
        let ink = picture(x, y);
        let alpha = f64::from(ink >> 24) / 255.0;
        let [light, red, yellow] = lab_of([ink & 255, ink >> 8 & 255, ink >> 16 & 255]);
        [light * alpha, red * alpha, yellow * alpha, alpha]
    };
    let mut change = [[0.0; 4]; 2];
    for (nth, weight) in [(-1, 3.0), (0, 10.0), (1, 3.0)] {
        let sides = [[part(x + 1, y + nth), part(x - 1, y + nth)], [part(x + nth, y + 1), part(x + nth, y - 1)]];
        for (way, [on, before]) in sides.into_iter().enumerate() {
            for c in 0..4 {
                change[way][c] += weight / 16.0 * (on[c] - before[c]);
            }
        }
    }
    let of = |a: usize, b: usize| (0..4).map(|c| change[a][c] * change[b][c]).sum::<f64>();
    let (across, down, both) = (of(0, 0), of(1, 1), of(0, 1));
    ((across + down + (across - down).hypot(2.0 * both)) / 2.0).sqrt()
}

/// Colours that turn into one another, steeply and gently, what is half
/// clear and what is all of it: each pixel's line as dark as its two sides
/// are unlike, light on black or dark on white, and one shade all of it.
#[test]
fn a_line_is_as_dark_as_its_two_sides_are_unlike() {
    let ink = |x: i32, y: i32| {
        let alpha = [255, 255, 128, 0, 200][((x.div_euclid(9) + y.div_euclid(7)).rem_euclid(5)) as usize];
        let colour = [(x * 3 & 255) as u32, 128 + (y & 63) as u32, if (x + y) & 32 == 0 { 40 } else { 90 }];
        if alpha == 0 { 0 } else { rgba(colour[0], colour[1], colour[2], alpha) }
    };
    // On the paper, off its edge.
    let asked: Vec<(i32, i32)> = (22..48).flat_map(|y| (12..58).map(move |x| (x, y))).collect();
    let mut dark = 0;
    for (times, light) in [(1, true), (3, true), (2, false)] {
        for (&(x, y), got) in asked.iter().zip(made(&edges(light, times), ink, &asked)) {
            assert_eq!(got >> 24, ink(x, y) >> 24, "({x}, {y})");
            if got >> 24 == 0 {
                assert_eq!(got, 0, "({x}, {y})");
                continue;
            }
            let told = (255.0 * f64::from(times) * unlike(&ink, x, y)).min(255.0);
            let told = if light { told } else { 255.0 - told };
            let of = [got & 255, got >> 8 & 255, got >> 16 & 255];
            assert!(of[0] == of[1] && of[0] == of[2], "({x}, {y}): {of:?}");
            // A part of its sums is a 16384th, each colour a byte's half.
            assert!((f64::from(of[0]) - told).abs() < 0.7 + 0.1 * f64::from(times), "({x}, {y}): {of:?} for {told}");
            dark += u32::from(told > 60.0 && told < 200.0);
        }
    }
    assert!(dark > 300, "⛔premise: {dark} in between");
}

/// Two colours as bright by the luma part in a line all the same, a flat one
/// has none, and black and white lie as far apart as there is.
#[test]
fn a_line_parts_colours_as_bright_as_each_other() {
    let halves = |left: u32, right: u32| move |x: i32, _: i32| if x < 30 { left } else { right };
    let beside = [(28, 30), (29, 30), (30, 30), (31, 30)];
    let white = grey(255, 255);
    let black = grey(0, 255);
    assert_eq!(made(&edges(true, 1), halves(black, white), &beside), [black, white, white, black]);
    let (red, blue) = (rgba(200, 40, 40, 255), rgba(20, 72, 255, 255));
    let bright = |ink: u32| 0.2126 * f64::from(ink & 255) + 0.7152 * f64::from(ink >> 8 & 255) + 0.0722 * f64::from(ink >> 16 & 255);
    assert!((bright(red) - bright(blue)).abs() < 4.0, "⛔premise");
    let [flat, line, other, _] = made(&edges(true, 2), halves(red, blue), &beside)[..] else { panic!("four") };
    assert_eq!((flat, line), (black, other));
    assert!(line & 255 > 150, "{line:08x}");
}

/// Where a drawing ends there is a line, black ink's as any other's — on its
/// own last pixel, for nothing is put where nothing is.
#[test]
fn a_line_runs_round_what_is_drawn() {
    let ink = |x: i32, y: i32| if (25..35).contains(&x) && (30..40).contains(&y) { grey(0, 255) } else { 0 };
    let asked = [(24, 35), (25, 35), (26, 35), (33, 35), (34, 35), (35, 35), (30, 30), (30, 39)];
    let (white, line) = (grey(255, 255), grey(0, 255));
    assert_eq!(made(&edges(false, 1), ink, &asked), [0, line, white, white, line, 0, line, line]);
}

/// The paper's edge stands in for what lies past it: a colour that fills it
/// ends in no line, whatever is past it; and what is past it is as it lies.
#[test]
fn a_line_holds_the_papers_edge() {
    let [left, top, right, bottom] = PAPER;
    let filled = |x: i32, y: i32| match (left..right).contains(&x) && (top..bottom).contains(&y) {
        true => grey(255, 255),
        false => grey(0, 255),
    };
    let corners = [(left, top), (right - 1, top), (left, bottom - 1), (right - 1, bottom - 1), (30, 30)];
    assert_eq!(made(&edges(true, 1), filled, &corners), [grey(0, 255); 5]);
    let past = [(left - 1, 30), (30, top - 1), (right, 30), (30, bottom), (left - 2, 30)];
    let line = grey(255, 255);
    assert_eq!(made(&edges(true, 1), filled, &past), [line, line, line, line, grey(0, 255)]);
}

#[test]
fn what_their_sums_do_not_hold_is_refused() {
    assert!(sharpen_words([64 * ONCE]).is_some() && sharpen_words([64 * ONCE + 1]).is_none());
    let any = u32::MAX;
    assert!(edges_words([any, any, any, any, 1, 64]).is_some());
    for past in [[0, 0, 0, 0, 2, 0], [0, 0, 0, 0, 0, 65]] {
        assert_eq!(edges_words(past), None);
    }
}

/// Every one of them over ink of every alpha, handed on as a plane: the
/// ledger's.
#[test]
fn every_device_runs_the_pinned_laws_round_a_pixel() {
    let ink = |x: i32, y: i32| {
        let alpha = [255, 255, 128, 0, 200, 255, 17][((x / 5 + y / 3).rem_euclid(7)) as usize];
        if alpha == 0 { 0 } else { rgba((x * 7 & 255) as u32, (x * y & 255) as u32, (y * 5 & 255) as u32, alpha) }
    };
    let laws = [&[sharpened(ONCE * 3 / 4)], &edges(false, 2)[..]].concat();
    let words = held(&chained(tiles(ink), &laws).expect("chain"));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/round-a-pixel", &bytes);
}
