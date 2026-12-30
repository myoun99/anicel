//! The laws another row's picture tells — fx Displacement Map, Set Matte,
//! Gradient Wipe and Texturize — on a real GPU, by what their shaders' heads
//! say of them, worked out by hand.

use super::moved_tests::ink;
use super::tests::{chained, held, pixels, tiles};
use super::{MapTiles, Op};
use crate::kernels::composite::Lent;
use crate::kernels::effects::blur::TileRect;
use crate::kernels::effects::blur::told::Told;
use crate::kernels::effects::change_tests::srgb_light;
use crate::kernels::effects::tests::rgba;
use crate::testing::{first_engine, last_error};

/// What tells: the row's alpha, and so on down the menu.
const ALPHA: u32 = 0;
const RED: u32 = 1;
const GREEN: u32 = 2;
const LUMA: u32 = 4;
const HUE: u32 = 5;
const LIGHTNESS: u32 = 6;
const SATURATION: u32 = 7;
const FULL: u32 = 8;
const OFF: u32 = 9;

/// On none of the tiles' edges.
const PAPER: [i32; 4] = [-60, 21, 190, 230];

/// What `told` makes of `picture` by the picture of the row, `row`.
fn made(told: Told, picture: impl Fn(i32, i32) -> u32, row: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    let row = Lent::alone(tiles(row));
    let ops = [Op::Told { told, row: Some(MapTiles::Laid(&row)) }];
    held(&chained(tiles(picture), &ops).expect("chain"))
}

/// One that moves a pixel at most so many pixels, across and down by a number
/// of the row's each, as the app names it.
fn displaced([x, across]: [(u32, f64); 2], wraps: bool) -> Told {
    let of = |(source, most): (u32, f64)| [source, (most * 2f64.powi(32) / 65535.0).round() as i32 as u32];
    let reach = [x, across].map(|(_, most)| most.abs().ceil() as u32 + 1);
    let words = [&PAPER.map(|side| side as u32)[..], &of(x), &of(across), &[u32::from(wraps)], &reach].concat();
    Told::named(0, &words).expect("a displacement")
}

/// As opaque as the row's `source`, premultiplied, lies between `low` and
/// `way` over it.
fn matted(source: u32, inverts: bool, [low, way]: [i32; 2], cuts: bool) -> Told {
    matted_by([source, 1, u32::from(inverts), low as u32, way as u32, u32::from(cuts), 0])
}

fn matted_by(own: [u32; 7]) -> Told {
    Told::named(1, &[PAPER.map(|side| side as u32).as_slice(), &own].concat()).expect("a matte")
}

fn on_the_paper(x: i32, y: i32) -> bool {
    let [left, top, right, bottom] = PAPER;
    (left..right).contains(&x) && (top..bottom).contains(&y)
}

/// `colour`, `alpha` of 255 opaque: nothing where it is none.
fn shown(colour: u32, alpha: u32) -> u32 {
    if alpha == 0 { 0 } else { colour & 0xffffff | alpha << 24 }
}

/// A byte `b` of a number is 2b − 255 of 255 of the most away: with 255 the
/// most, whole pixels, each way by its own number.
#[test]
fn a_displacement_reads_as_far_off_as_the_row_says() {
    let row = |x: i32, y: i32| rgba(128 + (x & 7) as u32, 127 - (y & 3) as u32, 9, 255);
    let told = displaced([(RED, 255.0), (GREEN, 255.0)], false);
    let out = made(told, ink, row);
    // The other way round, and backwards.
    let turned = made(displaced([(GREEN, -255.0), (RED, -255.0)], false), ink, row);
    let grid = |x: i32, y: i32| (-128..256).contains(&x) && (0..256).contains(&y);
    let at = |x: i32, y: i32| if grid(x, y) { shown(ink(x, y), ink(x, y) >> 24) } else { 0 };
    for (i, (x, y)) in pixels().enumerate() {
        let (red, green) = (1 + 2 * (x & 7), -1 - 2 * (y & 3));
        assert_eq!(out[i], at(x + red, y + green), "({x}, {y})");
        assert_eq!(turned[i], at(x - green, y - red), "({x}, {y}) turned");
    }
}

/// A quarter of that is quarters of a pixel: what lies between the four it
/// falls between, a half up.
#[test]
fn a_displacement_reads_between_pixels() {
    let grey = |x: i32, y: i32| ((x * 37 + y * 91) & 255) as u32;
    let white = |x: i32, y: i32| rgba(grey(x, y), grey(x, y), grey(x, y), 255);
    let row = |x: i32, y: i32| rgba((120 + (x & 15)) as u32, (130 - (y & 7)) as u32, 0, 255);
    let out = made(displaced([(RED, 63.75), (GREEN, 63.75)], false), white, row);
    for (i, (x, y)) in pixels().enumerate() {
        if !(-120..248).contains(&x) || !(8..248).contains(&y) {
            continue;
        }
        let quarters = [2 * (120 + (x & 15)) - 255, 2 * (130 - (y & 7)) - 255];
        let (first, part) = (quarters.map(|far| far.div_euclid(4)), quarters.map(|far| far.rem_euclid(4) as u32));
        let of = |right: i32, down: i32| grey(x + first[0] + right, y + first[1] + down);
        let above = of(0, 0) * (4 - part[0]) + of(1, 0) * part[0];
        let below = of(0, 1) * (4 - part[0]) + of(1, 1) * part[0];
        let want = (above * (4 - part[1]) + below * part[1] + 8) / 16;
        assert_eq!(out[i], rgba(want, want, want, 255), "({x}, {y})");
    }
}

/// Past the paper lies what the picture has there, or what lies as far in
/// from the paper's other side — and then nothing is laid off it.
#[test]
fn a_displacement_wraps_on_the_paper_where_it_is_told_to() {
    let out = made(displaced([(FULL, 255.0), (OFF, 255.0)], true), ink, |_, _| 0);
    let [left, top, right, bottom] = PAPER;
    for (i, (x, y)) in pixels().enumerate() {
        let from = [(x + 255 - left).rem_euclid(right - left) + left, (y - 255 - top).rem_euclid(bottom - top) + top];
        let pixel = if on_the_paper(x, y) { ink(from[0], from[1]) } else { 0 };
        assert_eq!(out[i], shown(pixel, pixel >> 24), "({x}, {y}) from {from:?}");
    }
}

/// Each number by its place in the menu: red 200, green 50, blue 100 is
/// 85.5 bright, five sixths and a ninth round, 125 light, and 150 apart of
/// the 250 it could be: 153. On a ramp of two levels a pixel, a quarter of
/// 255 the most is half a level less than all of it to either side.
#[test]
fn a_row_tells_by_the_number_the_menu_names() {
    let ramp = |along: i32| (2 * along).clamp(0, 255) as u32;
    let row = |_: i32, _: i32| rgba(200, 50, 100, 255);
    let still = (LUMA, 0.0);
    for (source, want) in [
        (ALPHA, 255),
        (RED, 200),
        (GREEN, 50),
        (3, 100),
        (LUMA, 86),
        (HUE, 241),
        (LIGHTNESS, 125),
        (SATURATION, 153),
        (FULL, 255),
        (OFF, 0),
    ] {
        // What lies half a level on, rounded up: the level itself, and one
        // more where it is whole.
        let whole = !matches!(source, LUMA | HUE);
        let want = (want + u32::from(whole)).min(255);
        let across = made(displaced([(source, 63.75), still], false), |x, _| rgba(ramp(x), 0, 0, 255), row);
        let down = made(displaced([still, (source, 63.75)], false), |_, y| rgba(ramp(y), 0, 0, 255), row);
        let at = pixels().position(|pixel| pixel == (64, 64)).expect("in the grid");
        assert_eq!((across[at], down[at]), (rgba(want, 0, 0, 255), rgba(want, 0, 0, 255)), "number {source}");
    }
}

/// How bright a row is, is 0.0722 of its blue to a displacement — 18.41, and
/// half a level on — as to a matte.
#[test]
fn a_row_is_as_bright_to_one_law_as_to_the_other() {
    let blue = |_: i32, _: i32| rgba(0, 0, 255, 255);
    let ramp = |x: i32, _: i32| rgba((2 * x).clamp(0, 255) as u32, 0, 0, 255);
    let moved = made(displaced([(LUMA, 63.75), (LUMA, 0.0)], false), ramp, blue);
    let at = pixels().position(|pixel| pixel == (64, 64)).expect("in the grid");
    assert_eq!(moved[at], rgba(19, 0, 0, 255));
    let whole = |_: i32, _: i32| rgba(9, 9, 9, 255);
    assert_eq!(made(matted(LUMA, false, [0, 65535], true), whole, blue)[at], rgba(9, 9, 9, 18));
}

/// A colour moves a pixel by as much as it is opaque, 128 of 255 here: 51 102
/// 230 is 0.6 of the most back by its red, 0.213 by how bright it is, and by
/// its hue and its saturation 0.238 and 0.563 on — of the 64 levels of the
/// ramp that is then the most. By its alpha it is moved whole, half a level.
#[test]
fn a_half_clear_row_moves_a_pixel_by_half_of_what_its_colour_would() {
    let row = |_: i32, _: i32| rgba(51, 102, 230, 128);
    let ramp = |x: i32, _: i32| rgba((2 * x).clamp(0, 255) as u32, 0, 0, 255);
    let at = pixels().position(|pixel| pixel == (64, 64)).expect("in the grid");
    for (source, want) in [(RED, 90), (LUMA, 114), (HUE, 143), (SATURATION, 164), (ALPHA, 129)] {
        let out = made(displaced([(source, 63.75), (LUMA, 0.0)], false), ramp, row);
        assert_eq!(out[at], rgba(want, 0, 0, 255), "number {source}");
    }
}

/// By the colours of a row nothing moves where it is clear, whatever its
/// bytes hold; by its alpha and by nothing all of it does, as far back as the
/// most is, and by all there is as far on.
#[test]
fn a_clear_row_moves_a_pixel_by_no_colour() {
    let clear = |_: i32, _: i32| rgba(200, 50, 100, 0);
    let still = (RED, 0.0);
    let at = |x: i32, y: i32| if (-128..256).contains(&x) { shown(ink(x, y), ink(x, y) >> 24) } else { 0 };
    for source in 0..10 {
        let far = match source {
            ALPHA | OFF => -255,
            FULL => 255,
            _ => 0,
        };
        let out = made(displaced([(source, 255.0), still], false), ink, clear);
        for (i, (x, y)) in pixels().enumerate() {
            assert_eq!(out[i], at(x + far, y), "({x}, {y}) by number {source}");
        }
    }
}

/// How opaque a pixel of 128 is, matted by a row of 60, 160 or 255 opaque —
/// by its own alpha cut, and by the row's alone, which shows what is clear on
/// the paper.
#[test]
fn a_matte_is_as_opaque_as_the_row_says() {
    let row = |x: i32, _: i32| rgba(7, 7, 7, [60, 160, 255][x.rem_euclid(3) as usize]);
    let own = |x: i32, y: i32| rgba((x & 255) as u32, (y & 255) as u32, 77, [128, 0][(y & 1) as usize]);
    let (whole, some) = ([0, 65535], [100 * 257, 100 * 257]);
    // Of 128: 60 is 30.1 of 255, 195 is 97.9, 95 is 47.7, 153 is 76.8.
    for (inverts, levels, stands, cuts) in [
        (false, whole, [60, 160, 255], [30, 80, 128]),
        (true, whole, [195, 95, 0], [98, 48, 0]),
        (false, some, [0, 153, 255], [0, 77, 128]),
        (true, some, [242, 0, 0], [122, 0, 0]),
    ] {
        let alone = made(matted(ALPHA, inverts, levels, false), own, row);
        let cut = made(matted(ALPHA, inverts, levels, true), own, row);
        for (i, (x, y)) in pixels().enumerate() {
            let (at, clear) = (x.rem_euclid(3) as usize, y & 1 == 1);
            // What is clear is black, whatever its bytes hold.
            let colour = if clear { 0 } else { own(x, y) };
            let shows = !clear || on_the_paper(x, y);
            let stands = if shows { stands[at] } else { 0 };
            assert_eq!(alone[i], shown(colour, stands), "({x}, {y}) alone, {inverts}, {levels:?}");
            let left = if clear { 0 } else { cuts[at] };
            assert_eq!(cut[i], shown(colour, left), "({x}, {y}) cut, {inverts}, {levels:?}");
        }
    }
}

/// A row of 200 100 50, 102 of 255 opaque, tells of 80 40 20 where its
/// colours are premultiplied, and of itself where they are not — its hue and
/// its alpha the same either way.
#[test]
fn a_matte_reads_a_half_clear_row_premultiplied_or_as_it_is() {
    let row = |_: i32, _: i32| rgba(200, 100, 50, 102);
    let whole = |_: i32, _: i32| rgba(9, 9, 9, 255);
    let at = pixels().position(|pixel| pixel == (64, 64)).expect("in the grid");
    // 80 40 20 is 47.06 bright, and 200 100 50 is 117.65; and 20 to 80 are 60
    // apart, of the 100 they could be.
    for (source, premultiplied, straight) in
        [(ALPHA, 102, 102), (RED, 80, 200), (LUMA, 47, 118), (HUE, 14, 14), (LIGHTNESS, 50, 125), (SATURATION, 153, 153)]
    {
        for (reads, want) in [(1, premultiplied), (0, straight)] {
            let out = made(matted_by([source, reads, 0, 0, 65535, 1, 0]), whole, row);
            assert_eq!(out[at], rgba(9, 9, 9, want), "number {source}, {reads}");
        }
    }
}

/// How far between its levels a row lies is rounded: 51 of a byte's levels
/// into 26214 is 32768 of 65535, whose byte is 128, and one less cut short.
#[test]
fn a_matte_s_way_between_its_levels_is_rounded() {
    let row = |_: i32, _: i32| rgba(0, 0, 0, 51);
    let whole = |_: i32, _: i32| rgba(9, 9, 9, 255);
    let out = made(matted(ALPHA, false, [0, 26214], true), whole, row);
    let at = pixels().position(|pixel| pixel == (64, 64)).expect("in the grid");
    assert_eq!(out[at], rgba(9, 9, 9, 128));
}

/// Between its levels a wipe goes as 3x² − 2x³, x how far: a quarter of the
/// way 0.156 of it is left, half of it a half, and three quarters 0.844.
#[test]
fn a_wipe_is_eased_between_its_levels() {
    let row = |x: i32, _: i32| rgba(0, 0, 0, [51, 85, 119, 153, 187, 221][x.rem_euclid(6) as usize]);
    let whole = |_: i32, _: i32| rgba(9, 9, 9, 255);
    let (low, way) = (51 * 257, 136 * 257);
    let out = made(matted_by([ALPHA, 1, 0, low, way, 1, 1]), whole, row);
    for (i, (x, y)) in pixels().enumerate() {
        let want = [0, 40, 128, 215, 255, 255][x.rem_euclid(6) as usize];
        assert_eq!(out[i] >> 24, want, "({x}, {y})");
    }
}

/// A wipe's levels move past both ends: one that begins shows all of the
/// picture, and one that is through none of it.
#[test]
fn a_matte_s_levels_lie_past_what_there_is() {
    let row = |x: i32, _: i32| rgba((x & 255) as u32, (x & 255) as u32, (x & 255) as u32, 255);
    let soft = 65535 / 4;
    for (low, all) in [(-soft, true), (65535, false)] {
        let out = made(matted(LUMA, false, [low, soft], true), ink, row);
        for (i, (x, y)) in pixels().enumerate() {
            let alpha = if all { ink(x, y) >> 24 } else { 0 };
            assert_eq!(out[i], shown(ink(x, y), alpha), "({x}, {y}) from {low}");
        }
    }
}

/// Lit from `towards`, across and down, by a row that is `high` pixels higher
/// where it is white than where it is black.
fn textured(towards: [f64; 2], high: f64) -> Told {
    let [x, y] = towards.map(|way| (way * f64::from(1 << 14)).round() as i32 as u32);
    let steep = (high / 8.0 / 65535.0 * 2f64.powi(41)).round() as u32;
    Told::named(2, &textured_by([x, y, steep])).expect("a texture")
}

fn textured_by(own: [u32; 3]) -> Vec<u32> {
    [PAPER.map(|side| side as u32).as_slice(), &own, &srgb_light()].concat()
}

/// A pixel's light is Lambert's of a surface as high as the row is bright and
/// opaque, over a flat one's, under a light at 45 degrees; the paper's edge
/// stands in for what lies past it: its alpha kept, and what is off the paper
/// or clear as it was.
#[test]
fn a_picture_is_lit_as_a_surface_as_high_as_the_row_is_bright() {
    let row = |x: i32, y: i32| rgba((x * 5 & 63) as u32, (y * 3 & 127) as u32, 200, if (x ^ y) & 4 == 0 { 255 } else { 51 });
    let own = |x: i32, y: i32| rgba(100, 250, 5, [255, 128, 0][(x + 2 * y).rem_euclid(3) as usize]);
    let [left, top, right, bottom] = PAPER;
    let height = |x: i32, y: i32| {
        let word = row(x.clamp(left, right - 1), y.clamp(top, bottom - 1));
        let [r, g, b, a] = [0, 8, 16, 24].map(|at| f64::from(word >> at & 255) / 255.0);
        (0.2126 * r + 0.7152 * g + 0.0722 * b) * a
    };
    let light = |value: f64| if value <= 0.04045 { value / 12.92 } else { libm::pow((value + 0.055) / 1.055, 2.4) };
    let shows = |light: f64| if light <= 0.0031308 { light * 12.92 } else { 1.055 * libm::pow(light, 1.0 / 2.4) - 0.055 };
    let half = 0.5f64.sqrt();
    for (towards, high) in [([1.0, 0.0], 3.0), ([0.0, -1.0], 6.0), ([-1.0, 0.0], 0.9), ([half, -half], 3.0)] {
        let out = made(textured(towards, high), own, row);
        for (i, (x, y)) in pixels().enumerate() {
            let own = own(x, y);
            if own >> 24 == 0 || !on_the_paper(x, y) {
                assert_eq!(out[i], shown(own, own >> 24), "({x}, {y}) as it was");
                continue;
            }
            let of = |right: i32, down: i32| height(x + right, y + down);
            let across = of(1, -1) + 2.0 * of(1, 0) + of(1, 1) - of(-1, -1) - 2.0 * of(-1, 0) - of(-1, 1);
            let down = of(-1, 1) + 2.0 * of(0, 1) + of(1, 1) - of(-1, -1) - 2.0 * of(0, -1) - of(1, -1);
            let slope = [across, down].map(|rise| rise * high / 8.0);
            let faces = 1.0 - slope[0] * towards[0] - slope[1] * towards[1];
            let share = faces.max(0.0) / (1.0 + slope[0] * slope[0] + slope[1] * slope[1]).sqrt();
            assert_eq!(out[i] >> 24, own >> 24, "({x}, {y})");
            for at in 0..3 {
                let value = f64::from(own >> (8 * at) & 255) / 255.0;
                let want = 255.0 * shows((light(value) * share).min(1.0));
                let got = f64::from(out[i] >> (8 * at) & 255);
                let within = if own >> 24 == 255 { 0.55 } else { 1.06 };
                assert!((got - want).abs() < within, "({x}, {y}) by {towards:?}, {high}: {got}, {want}");
            }
        }
    }
}

#[test]
fn a_law_told_by_words_it_cannot_run_is_refused() {
    let paper = PAPER.map(|side| side as u32);
    let displaced = |of: [u32; 7]| [&paper[..], &of].concat();
    assert!(Told::named(0, &displaced([9, 5, 0, 5, 1, (1 << 20) - 1, 0])).is_some());
    let far = 1 << 20;
    for of in [[10, 5, 0, 5, 1, 9, 9], [9, 5, 10, 5, 1, 9, 9], [9, 5, 0, 5, 2, 9, 9], [9, 5, 0, 5, 1, far, 9], [9, 5, 0, 5, 1, 9, far]] {
        assert!(Told::named(0, &displaced(of)).is_none(), "{of:?}");
    }
    assert!(Told::named(0, &[3, 3, 3, 9, 0, 5, 0, 5, 0, 9, 9]).is_none(), "a paper of no width");
    assert!(Told::named(0, &[3, 9, 5, 9, 0, 5, 0, 5, 0, 9, 9]).is_none(), "a paper of no height");
    assert!(Told::named(0, &paper).is_none() && last_error().contains("a displacement of 4 words"));
    assert!(Told::named(0, &[&displaced([9, 5, 0, 5, 1, 9, 9])[..], &[1]].concat()).is_none(), "a word more");
    let levels = |low: i32, way| [9, 1, 1, low as u32, way, 1, 1];
    let matted = |of: [u32; 7]| [&paper[..], &of].concat();
    assert!(Told::named(1, &matted(levels(-(1 << 17), 65535))).is_some());
    let past = [
        [10, 1, 1, 0, 1, 1, 1],
        [9, 2, 1, 0, 1, 1, 1],
        [9, 1, 2, 0, 1, 1, 1],
        [9, 1, 1, 0, 1, 2, 1],
        [9, 1, 1, 0, 1, 1, 2],
    ];
    for of in [levels(0, 0), levels(0, 65536), levels(1 + (1 << 17), 1)].into_iter().chain(past) {
        assert!(Told::named(1, &matted(of)).is_none(), "{of:?}");
    }
    // Six pixels up from black to white, in 2^-38ths of a 65535th.
    let highest = 25_166_209;
    let textured = |of: [i32; 3]| textured_by(of.map(|word| word as u32));
    assert!(Told::named(2, &textured([-(1 << 14), 1 << 14, highest])).is_some());
    for of in [[(1 << 14) + 1, 0, 1], [0, -(1 << 14) - 1, 1], [0, 0, highest + 1]] {
        assert!(Told::named(2, &textured(of)).is_none(), "{of:?}");
    }
    let mut falls = textured([0, 0, 1]);
    falls[7 + 9] = 0;
    assert!(Told::named(2, &falls).is_none(), "a light that falls");
    assert!(Told::named(3, &[&paper[..], &[1, 0, 9]].concat()).is_some());
    assert!(Told::named(3, &[&paper[..], &[0, 0, 9]].concat()).is_none() && last_error().contains("a compound blur"));
    assert!(Told::named(4, &[]).is_none() && last_error().contains("no law 4"));
}

/// An op whose row no plan named, or laid over fewer tiles than it runs over,
/// is not run.
#[test]
fn an_op_told_by_no_row_is_refused() {
    let told = matted(ALPHA, false, [0, 65535], true);
    assert!(chained(tiles(ink), &[Op::Told { told: told.clone(), row: None }]).is_none());
    assert!(last_error().contains("told by none"), "{}", last_error());
    let drawn = Some(MapTiles::Drawn(&[]));
    assert!(chained(tiles(ink), &[Op::Told { told: told.clone(), row: drawn }]).is_none());
    assert!(last_error().contains("the executor's to draw first"), "{}", last_error());
    let short = super::part_tests::tiles_on(first_engine(), TileRect { x0: 0, y0: 0, columns: 1, rows: 1 }, ink);
    let short = Lent::alone(short);
    let laid = Some(MapTiles::Laid(&short));
    assert!(chained(tiles(ink), &[Op::Told { told: told.clone(), row: laid }]).is_none());
    assert!(last_error().contains("the row that tells it holds less"), "{}", last_error());
}
