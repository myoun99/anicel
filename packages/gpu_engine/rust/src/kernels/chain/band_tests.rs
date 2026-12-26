//! What stays of a picture by its light — fx Luma Key — on a real GPU, by
//! what band.wgsl's head says.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::band_words;
use crate::kernels::effects::tests::rgba;

const ALL: [i32; 4] = [-128, 0, 256, 256];

/// What lies from `from` up to `to` of a byte's light, or `outside` it, of
/// the picture on `paper` — or that alone.
fn band(paper: [i32; 4], alone: bool, [from, to]: [u32; 2], outside: bool) -> Op<'static> {
    let [left, top, right, bottom] = paper.map(|side| side as u32);
    let [from, to] = [from, to].map(|level| level * 257 * 10000);
    let words = [left, top, right, bottom, u32::from(alone), from, to, u32::from(outside)];
    Op::Colour(Colour::Band(band_words(words).expect("a band")))
}

/// Every light there is, a colour of its own for each, some of it clear.
fn ink(x: i32, y: i32) -> u32 {
    let alpha = [255, 0, 128, 40][(x + 3 * y).rem_euclid(4) as usize];
    if alpha == 0 { 0 } else { rgba((x & 255) as u32, (y & 255) as u32, ((x * 7 + y) & 255) as u32, alpha) }
}

fn light(x: i32, y: i32) -> u32 {
    let [r, g, b, _] = ink(x, y).to_le_bytes().map(u32::from);
    brightness(r, g, b)
}

/// Ten thousand times over, of 255.
fn brightness(r: u32, g: u32, b: u32) -> u32 {
    2126 * r + 7152 * g + 722 * b
}

#[test]
fn what_lies_in_the_band_stays_as_it_is_and_the_rest_is_gone() {
    for outside in [false, true] {
        let out = held(&chained(tiles(ink), &[band(ALL, false, [70, 131], outside)]).expect("chain"));
        for ((x, y), out) in pixels().zip(out) {
            let stays = (700_000..1_310_000).contains(&light(x, y)) != outside;
            assert_eq!(out, if stays { ink(x, y) } else { 0 }, "({x}, {y}), {outside}");
        }
    }
}

/// A light at the level is told from the least under it.
#[test]
fn a_level_is_as_fine_as_the_light() {
    // 99.9998, 100 and 100.0002: from 100 on.
    let colours = [(229, 56, 156), (216, 53, 224), (186, 60, 243)];
    let told = colours.map(|(r, g, b)| {
        let from_100 = [band(ALL, false, [100, 256], false)];
        let out = held(&chained(tiles(|_, _| rgba(r, g, b, 255)), &from_100).expect("chain"));
        (brightness(r, g, b), out[0] != 0)
    });
    assert_eq!(told, [(999_998, false), (1_000_000, true), (1_000_002, true)]);
}

/// Alone, all that stays is opaque and black, the clear as black is — and
/// past the paper as the paper's nearest, but where something is drawn.
#[test]
fn alone_it_is_a_matte_that_holds_past_the_paper() {
    let paper = [-20, 30, 100, 90];
    let drawn = |x: i32, y: i32| match (x, y) {
        // Light at the paper's right, dark at its left, its first column
        // and its last the other way; past it nothing but a light line and
        // a dark one.
        (_, 30..90) if (-20..100).contains(&x) => {
            if (x < 40) == (x != -20 && x != 99) { rgba(10, 10, 10, 255) } else { rgba(220, 220, 220, 255) }
        }
        (120, _) => rgba(250, 250, 250, 30),
        (-60, _) => rgba(9, 9, 9, 255),
        _ => 0,
    };
    let matte = |outside| {
        let out = held(&chained(tiles(drawn), &[band(paper, true, [100, 256], outside)]).expect("chain"));
        move |x: i32, y: i32| out[(y * 384 + x + 128) as usize]
    };
    let (light, dark) = (matte(false), matte(true));
    const STAYS: u32 = 0xff00_0000;
    for (x, y, stays) in [
        (39, 60, 0), (40, 60, STAYS), (45, 0, STAYS), (98, 60, STAYS), (99, 60, 0), (100, 60, 0), (255, 200, 0),
        (120, 60, STAYS), (121, 60, 0), (-60, 60, 0), (-19, 60, 0), (-20, 60, STAYS), (-21, 60, STAYS),
        (-128, 255, STAYS),
    ] {
        assert_eq!(light(x, y), stays, "({x}, {y})");
        assert_eq!(dark(x, y), STAYS - stays, "({x}, {y}) out of it");
    }
    // On the paper what is clear is as dark as black, whatever its tile
    // holds there.
    for clear in [0, 0x00ff_ffff] {
        let out = held(&chained(tiles(|_, _| clear), &[band(ALL, true, [1, 256], false)]).expect("chain"));
        assert!(out.iter().all(|&pixel| pixel == 0), "{clear:x}");
    }
}

/// Alone, what lies past the paper is read off it.
#[test]
fn alone_it_reads_on_to_the_papers_nearest() {
    let reads = |alone, put| {
        let Op::Colour(law) = band([-20, 30, 100, 90], alone, [1, 256], false) else { unreachable!() };
        law.reads(put)
    };
    assert_eq!(reads(true, [-60, 0, -50, 10]), [-60, 0, -19, 31]);
    assert_eq!(reads(true, [120, 95, 130, 99]), [99, 89, 130, 99]);
    assert_eq!(reads(true, [0, 40, 10, 50]), [0, 40, 10, 50]);
    assert_eq!(reads(false, [-60, 0, -50, 10]), [-60, 0, -50, 10]);
}

#[test]
fn a_band_that_neither_puts_nor_keeps_is_refused() {
    let words = |alone, outside| band_words([0, 0, 1, 1, alone, 0, 1, outside]).is_some();
    assert!(words(1, 1) && !words(2, 0) && !words(0, 2));
}
