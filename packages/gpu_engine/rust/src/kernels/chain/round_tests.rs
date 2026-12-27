//! The laws that make a pixel of the ones round it — fx Sharpen, Find Edges,
//! Emboss and Color Emboss — on a real GPU, checked against what is worked
//! out by hand from their shaders' heads, never against a CPU copy of them
//! (`kernels/mod.rs` has why).

use super::tests::{AS_IT_IS, chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{edges_words, emboss_words, sharpen_words};
use crate::testing::assert_pinned;

/// A colour change that chooses no colour: the picture as it is, handed on
/// as a plane.


/// A paper well inside the tiles, on none of their edges.
const PAPER: [i32; 4] = [10, 20, 60, 50];

const ONCE: u32 = 1 << 12;
const ALL: u32 = 1 << 16;

fn sharpened(times: u32) -> Op<'static> {
    Op::Colour(Colour::Sharpen(sharpen_words([times]).expect("a sharpening")))
}

fn edges(light: bool, laid: u32) -> Op<'static> {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let words = [left, top, right, bottom, u32::from(light), laid];
    Op::Colour(Colour::Edges(edges_words(words).expect("an edge finder")))
}

/// A light `by` away, in pixels; its `times` of 4096.
fn embossed(by: [f64; 2], times: u32, own: bool, laid: u32) -> Op<'static> {
    let [left, top, right, bottom] = PAPER.map(|side| side as u32);
    let [across, down] = by.map(|by| (by * 1024.0) as i32 as u32);
    let words = [left, top, right, bottom, across, down, times, u32::from(own), laid];
    Op::Colour(Colour::Emboss(emboss_words(words).expect("an emboss")))
}

fn grey(value: i32, alpha: u32) -> u32 {
    let value = value as u32;
    if alpha == 0 { 0 } else { rgba(value, value, value, alpha) }
}

/// What `op` makes of `picture` at each of `asked`, handed it from tiles and
/// from a plane alike.
fn made(op: &Op<'static>, picture: impl Fn(i32, i32) -> u32, asked: &[(i32, i32)]) -> Vec<u32> {
    let of_tiles = held(&chained(tiles(&picture), std::slice::from_ref(op)).expect("chain"));
    let of_a_plane = held(&chained(tiles(&picture), &[AS_IT_IS, op.clone()]).expect("chain"));
    let at = |asked: &(i32, i32)| pixels().position(|pixel| pixel == *asked).expect("a pixel of the tiles");
    let of = |out: &[u32]| asked.iter().map(|asked| out[at(asked)]).collect::<Vec<_>>();
    assert_eq!(of(&of_tiles), of(&of_a_plane), "from tiles and from a plane");
    of(&of_tiles)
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
    assert_eq!(made(&sharpened(ONCE), cross(100), &centre), [grey(120, 255)]);
    assert_eq!(made(&sharpened(ONCE / 4), cross(100), &centre), [grey(105, 255)]);
    assert_eq!(made(&sharpened(64 * ONCE), cross(100), &centre), [grey(255, 255)]);
    assert_eq!(made(&sharpened(ONCE), cross(60), &centre), [grey(0, 255)]);
    assert_eq!(made(&sharpened(0), cross(77), &centre), [grey(77, 255)]);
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
    assert_eq!(made(&sharpened(ONCE), beside, &[(30, 30)]), [grey(132, 255)]);
    let spot = |x: i32, y: i32| match (x, y) {
        (30, 30) => rgba(10, 20, 40, 60),
        (-128, 0) => rgba(10, 20, 40, 60),
        // Clear, and holding a colour.
        _ => 0x00ff_ffff,
    };
    let sharp = rgba(10, 20, 40, 180);
    let half = made(&sharpened(ONCE / 2), spot, &[(30, 30), (31, 30), (-128, 0), (255, 0)]);
    assert_eq!(half, [sharp, 0, sharp, 0]);
}

/// 15 a pixel across and 20 down is 8 · 15 = 120 and 8 · 20 = 160 by Sobel's
/// eight: 200, light on black or dark on white. What is flat has none, a
/// step of 64 or more is all there is, and half of it lies halfway.
#[test]
fn an_edge_is_as_steep_as_the_eight_round_it_say() {
    let slope = |x: i32, y: i32| grey(((x - 30) * 15 + (y - 30) * 20).clamp(0, 255), 255);
    let on = [(33, 33)];
    assert_eq!(slope(33, 33), grey(105, 255), "⛔premise");
    assert_eq!(made(&edges(true, ALL), slope, &on), [grey(200, 255)]);
    assert_eq!(made(&edges(false, ALL), slope, &on), [grey(55, 255)]);
    assert_eq!(made(&edges(false, ALL / 5), slope, &on), [grey(95, 255)]);
    assert_eq!(made(&edges(true, 0), slope, &on), [grey(105, 255)]);

    let steps = |x: i32, _: i32| rgba(50, if x < 30 { 100 } else { 164 }, if x < 30 { 7 } else { 17 }, 255);
    let beside = [(28, 30), (29, 30), (30, 30), (31, 30)];
    let (flat, step) = (rgba(0, 0, 0, 255), rgba(0, 255, 40, 255));
    assert_eq!(made(&edges(true, ALL), steps, &beside), [flat, step, step, flat]);
}

/// Premultiplied, and no steeper than the pixel is opaque: beside nothing a
/// colour's edge is its own.
#[test]
fn an_edge_of_what_is_half_clear_is_no_more_than_that() {
    // Alone, its eight are clear; beside one, twice 25 across.
    let lone = |x: i32, y: i32| match (x, y) {
        (30, 30) => grey(255, 102),
        (40, 40) => grey(255, 200),
        (41, 40) => grey(255, 25),
        _ => 0,
    };
    let asked = [(30, 30), (40, 40), (31, 30)];
    assert_eq!(made(&edges(true, ALL), lone, &asked), [grey(0, 102), grey(64, 200), 0]);
    assert_eq!(made(&edges(false, ALL), lone, &asked), [grey(255, 102), grey(191, 200), 0]);
}

/// The paper's edge stands in for what lies past it: a colour that fills it
/// ends in no edge, whatever is past it; and what is past it is as it lies.
#[test]
fn an_edge_and_an_emboss_hold_the_papers_edge() {
    let [left, top, right, bottom] = PAPER;
    let filled = |x: i32, y: i32| match (left..right).contains(&x) && (top..bottom).contains(&y) {
        true => grey(180, 255),
        false => grey(20, 255),
    };
    let corners = [(left, top), (right - 1, top), (left, bottom - 1), (right - 1, bottom - 1), (30, 30)];
    assert_eq!(made(&edges(true, ALL), filled, &corners), [grey(0, 255); 5]);
    let lit = embossed([1.0, -1.0], ONCE, true, ALL);
    assert_eq!(made(&lit, filled, &corners), [grey(180, 255); 5]);

    let past = [(left - 1, 30), (30, top - 1), (right, 30), (30, bottom), (left - 2, 30)];
    let edge = grey(255, 255);
    assert_eq!(made(&edges(true, ALL), filled, &past), [edge, edge, edge, edge, grey(0, 255)]);
    // From the left the paper is towards the light, from under it too.
    let [dark, light] = [grey(0, 255), grey(180, 255)];
    assert_eq!(made(&lit, filled, &past), [light, dark, dark, light, grey(20, 255)]);
}

/// 20 a pixel across: a light a pixel to the right finds 40 between its two
/// sides, one a pixel and a half away 60, and one to the left as much less.
/// Lit is a middle grey, or the pixel's own colour.
#[test]
fn an_emboss_lights_what_rises_towards_the_light() {
    let slope = |x: i32, y: i32| grey(((x - 28) * 20 + (y - 28) * 4).clamp(0, 255), 255);
    let on = [(32, 32)];
    assert_eq!(slope(32, 32), grey(96, 255), "⛔premise");
    let made = |by, times, own, laid| made(&embossed(by, times, own, laid), slope, &on)[0];
    assert_eq!(made([1.0, 0.0], ONCE, true, ALL), grey(136, 255));
    assert_eq!(made([1.5, 0.0], ONCE, true, ALL), grey(156, 255));
    assert_eq!(made([-1.5, 0.0], ONCE, true, ALL), grey(36, 255));
    assert_eq!(made([0.0, 1.5], ONCE, true, ALL), grey(108, 255));
    assert_eq!(made([1.5, -1.5], 2 * ONCE, true, ALL), grey(192, 255));
    assert_eq!(made([1.0, 0.0], ONCE, false, ALL), grey(168, 255), "127.5 and 40");
    assert_eq!(made([1.0, 0.0], ONCE * 99 / 100, false, ALL), grey(167, 255), "and 39.6");
    assert_eq!(made([1.0, 0.0], 512 * ONCE, false, ALL), grey(255, 255));
    assert_eq!(made([-1.0, 0.0], 512 * ONCE, false, ALL), grey(0, 255));
    assert_eq!(made([1.0, 0.0], ONCE, true, ALL / 4), grey(106, 255));
}

/// What it reads is premultiplied, its alpha kept, and nothing is where
/// there was nothing.
#[test]
fn an_emboss_keeps_the_alpha() {
    let beside = |x: i32, y: i32| match (x, y) {
        (30, 30) => grey(100, 51),
        (31, 30) => grey(200, 51),
        _ => 0,
    };
    let lit = embossed([1.0, 0.0], ONCE, true, ALL);
    // A fifth of 200 towards it; nothing towards the light, and a fifth of
    // 100 away from it.
    let got = made(&lit, beside, &[(30, 30), (31, 30), (29, 30)]);
    assert_eq!(got, [grey(140, 51), grey(180, 51), 0]);
}

#[test]
fn what_their_sums_do_not_hold_is_refused() {
    assert!(sharpen_words([64 * ONCE]).is_some() && sharpen_words([64 * ONCE + 1]).is_none());
    let any = u32::MAX;
    assert!(edges_words([any, any, any, any, 1, ALL]).is_some());
    for past in [[0, 0, 0, 0, 2, 0], [0, 0, 0, 0, 0, ALL + 1]] {
        assert_eq!(edges_words(past), None);
    }
    let most = [any, any, any, any, (1 << 20) - 1, (1 - (1 << 20)) as u32, 512 * ONCE, 1, ALL];
    assert_eq!(emboss_words(most), Some(most));
    for at in 4..9 {
        let mut past = most;
        past[at] = if at == 5 { -(1 << 20) as u32 } else { most[at] + 1 };
        assert_eq!(emboss_words(past), None, "word {at}");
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
    let laws = [
        sharpened(ONCE * 3 / 4),
        edges(false, ALL * 3 / 4),
        embossed([2.3, -1.9], ONCE * 3 / 2, true, ALL * 9 / 10),
    ];
    let words = held(&chained(tiles(ink), &laws).expect("chain"));
    let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/round-a-pixel", &bytes);
}
