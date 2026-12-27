//! fx Glow's two ops on a real GPU — the bright part of a picture, and the
//! light laid with it — checked against what is worked out by hand and in
//! doubles from the two shaders' heads, never against a CPU copy of them
//! (`kernels/mod.rs` has why).

use super::pattern_tests::{bytes_of, lab_of};
use super::placed_tests::laid;
use super::tests::{blur, chained, held, pixels, tiles};
use super::{Against, Colour, Op};
use crate::kernels::blend::mode::{ADD, HARD_LIGHT, LUMINOSITY, MULTIPLY, NORMAL, SATURATION, SCREEN, SOFT_LIGHT};
use crate::kernels::composite::tests::texel;
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::change_tests::{oklab_table, srgb_light};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{
    BRIGHT_NAMED, BRIGHT_WORDS, GLOW_NAMED, GLOW_WORDS, bright_words, cast_words, glow_words, matrix_words,
};
use crate::testing::assert_pinned;

type Bright = [u32; BRIGHT_WORDS];
type Glow = [u32; GLOW_WORDS];

/// What of a pixel its brightness is asked of.
const COLOUR: u32 = 0;
const ALPHA: u32 = 1;

/// The light laid by itself, no blend.
const ALONE: u32 = 32;

/// Where the picture lies once more.
const OVER: u32 = 0;
const UNDER: u32 = 1;
const NOT: u32 = 2;

/// The colours over and over, or there and back.
const ROUND: u32 = 1;
const BACK: u32 = 2;

/// Shining from black on, all of it at white.
const FROM_BLACK: Bright = [COLOUR, 0, 65535];

/// A glow in the picture's own colours at an intensity of `times` and
/// `part` 65535ths.
fn own(operation: u32, picture: u32, times: u32, part: u32) -> Glow {
    let mut words = [0; GLOW_WORDS];
    words[..4].copy_from_slice(&[operation, picture, times, part]);
    words[7] = 0x8000;
    words
}

/// The light alone, whole, from the colour `first` to `second` the way
/// `cycle` goes, `loops` 256ths of a time from `phase` on.
fn from_to([first, second]: [[u32; 3]; 2], cycle: u32, loops: u32, phase: u32, middle: u32) -> Glow {
    let mut words = own(ALONE, NOT, 1, 0);
    words[4..8].copy_from_slice(&[cycle, loops, phase, middle]);
    let places = [first, second].into_iter().flat_map(lab_of);
    for (word, at) in words[8..].iter_mut().zip(places) {
        *word = (at * 262144.0).round() as i32 as u32;
    }
    words
}

const RED: [u32; 3] = [255, 0, 0];

/// The two colours After Effects' Glow begins with, and the app's.
const TWO: [[u32; 3]; 2] = [[204, 77, 51], [51, 102, 230]];

pub(super) fn bright(words: Bright) -> Op<'static> {
    let named: [u32; BRIGHT_NAMED] = [&words[..], &srgb_light()[..]].concat().try_into().expect("its words");
    Op::Colour(Colour::Bright(bright_words(named).expect("a threshold")))
}

pub(super) fn glow(words: Glow, back: usize) -> Op<'static> {
    let lays = Lays::Glow(glow_words(named(words)).expect("a glow"));
    Op::Laid { lays, against: Against::Back(back) }
}

/// A light whole over the picture it is of, in screen.
pub(super) fn screened(back: usize) -> Op<'static> {
    glow(own(SCREEN, OVER, 1, 0), back)
}

fn named(words: Glow) -> [u32; GLOW_NAMED] {
    [&words[..], &oklab_table()[..]].concat().try_into().expect("its words")
}

/// Each of `picture`'s pixels as `ops` make it, an even field a pixel wide:
/// nothing here blurs.
fn made<const N: usize>(picture: [u32; N], ops: &[Op]) -> [u32; N] {
    let at = |x: i32, y: i32| if y == 0 { picture.get(x as usize).copied().unwrap_or(0) } else { 0 };
    let out = held(&chained(tiles(at), ops).expect("chain"));
    let mut put = [0; N];
    for ((x, y), pixel) in pixels().zip(out) {
        if y == 0 && (0..N as i32).contains(&x) {
            put[x as usize] = pixel;
        }
    }
    put
}

/// sRGB's light of a value, both 1 at white, and the way back.
fn light(value: f64) -> f64 {
    if value <= 0.04045 { value / 12.92 } else { libm::pow((value + 0.055) / 1.055, 2.4) }
}

fn shown(light: f64) -> f64 {
    let light = light.min(1.0);
    if light <= 0.0031308 { light * 12.92 } else { 1.055 * libm::pow(light, 1.0 / 2.4) - 0.055 }
}

/// A pixel shines from the threshold on, eased, by its strongest channel:
/// what it shines with is its light, as opaque as it shines.
#[test]
fn a_pixel_shines_by_its_brightest_channel_past_the_threshold() {
    // From 51 of 255 on, all of it 204 more.
    let past = |asked| [asked, 51 * 257, 204 * 257];
    let picture = [
        rgba(51, 102, 204, 255), rgba(204, 51, 102, 128), rgba(51, 51, 51, 255), rgba(9, 255, 0, 255), 0,
        rgba(10, 20, 30, 102),
    ];
    // Three quarters of the way past is 27/32: 215 of 255, and 108 of 128.
    // The light of 51, 102 and 204 is 0.0331, 0.1329 and 0.6038 of white's;
    // of 9, 0.0027.
    let shines = [rgba(8, 34, 154, 215), rgba(154, 8, 34, 108), 0, rgba(1, 255, 0, 255), 0, 0];
    assert_eq!(made(picture, &[bright(past(COLOUR))]), shines);
    // A quarter of the way past is 5/32: 40 of 255. 128 is 0.3775 of it,
    // which is 0.3199 of all.
    let by_alpha = made(picture, &[bright(past(ALPHA))]).map(|pixel| pixel >> 24);
    assert_eq!(by_alpha, [255, 82, 255, 255, 0, 40]);
    // Past where the scale ends all of it does, and no more: 102 is half the
    // way, 204 three times as far.
    let ends_at_153 = bright([COLOUR, 51 * 257, 102 * 257]);
    assert_eq!(made(picture, &[ends_at_153]).map(|pixel| pixel >> 24), [255, 128, 0, 255, 0, 0]);
}

/// Half a picture's own light more, or all of it, each channel by itself:
/// past white is white, and black has none.
#[test]
fn a_light_is_added_to_a_picture_as_light_is() {
    // All of it shines: 255 of 255 past a threshold it is far above.
    let whole = [ALPHA, 0, 65535];
    let picture = [rgba(100, 100, 100, 255), rgba(230, 100, 0, 255)];
    // 100 is 0.1274 of white's light: 0.2549 shows as 138, 0.1912 as 121.
    assert_eq!(made(picture, &[bright(whole), glow(own(ADD, NOT, 1, 0), 1)]), [
        rgba(138, 138, 138, 255), rgba(255, 138, 0, 255),
    ]);
    assert_eq!(made(picture, &[bright(whole), glow(own(ADD, UNDER, 0, 32768), 1)]), [
        rgba(121, 121, 121, 255), rgba(255, 121, 0, 255),
    ]);
}

/// Every kind of pixel under a glow from black on, by the head's formulas in
/// doubles: the light by itself, added, and laid by a blend; the picture
/// over that, under it or not.
#[test]
fn a_glow_is_its_formula() {
    let picture: Vec<u32> = (0..256).map(|at| texel(33, at, 7)).collect();
    let picture: [u32; 256] = picture.try_into().expect("a row");
    let blended = |operation: u32, p: f64, l: f64| match operation {
        MULTIPLY => p * l,
        SCREEN => p + l - p * l,
        _ => p,
    };
    for (times, part) in [(1, 0), (0, 32768), (3, 13107)] {
        let intensity = f64::from(times) + f64::from(part) / 65535.0;
        for operation in [ALONE, ADD, MULTIPLY, SCREEN, NORMAL] {
            for lies in [OVER, UNDER, NOT] {
                let out = made(picture, &[bright(FROM_BLACK), glow(own(operation, lies, times, part), 1)]);
                for (&was, got) in picture.iter().zip(out) {
                    let [r, g, b, a] = [0, 8, 16, 24].map(|at| f64::from(was >> at & 255) / 255.0);
                    let most = r.max(g).max(b);
                    let strength = (a * most * most * (3.0 - 2.0 * most) * intensity).min(1.0);
                    let covers = |one: f64, other: f64| one + other - one * other;
                    let (alpha, both) = if operation == ALONE { (strength, 0.0) } else { (covers(a, strength), a * strength) };
                    let mut told = [r, g, b].map(|c| match operation {
                        ALONE => c * strength,
                        ADD if alpha > 0.0 => shown(light(c) * (a + strength) / alpha) * alpha,
                        ADD => 0.0,
                        _ => c * (a - both) + c * (strength - both) + both * blended(operation, c, c),
                    });
                    let mut all = alpha;
                    if lies == OVER {
                        told = std::array::from_fn(|at| [r, g, b][at] * a + told[at] * (1.0 - a));
                        all = covers(a, alpha);
                    } else if lies == UNDER {
                        told = std::array::from_fn(|at| told[at] + [r, g, b][at] * a * (1.0 - alpha));
                        all = covers(alpha, a);
                    }
                    let want = [told[0], told[1], told[2], all].map(|of| of * 255.0);
                    let got = laid(got);
                    assert!(
                        got.iter().zip(want).all(|(got, want)| (got - want).abs() < 1.2),
                        "{was:#010x} by {operation}, {lies}, {intensity}: {got:?} for {want:?}"
                    );
                }
            }
        }
    }
}

/// What shines past the ink's edge has the ink's own colour however faint it
/// is, and no dark rim.
#[test]
fn a_light_keeps_its_colour_as_it_fades() {
    let lit = |x: i32, y: i32| (100..120).contains(&x) && (100..120).contains(&y);
    let picture = |x: i32, y: i32| if lit(x, y) { rgba(250, 100, 50, 255) } else { 0 };
    let blurred = Op::Gaussian(blur(3.0, 3.0, Edge::Nothing));
    let ops = [bright([COLOUR, 0, 60000]), blurred, glow(own(ADD, UNDER, 1, 0), 2)];
    let out = held(&chained(tiles(picture), &ops).expect("chain"));
    let mut faint = 0;
    for ((x, y), pixel) in pixels().zip(out) {
        let [r, g, b, a] = [0, 8, 16, 24].map(|at| pixel >> at & 255);
        if !lit(x, y) && a > 4 {
            let near = r.abs_diff(250) <= 1 && g.abs_diff(100) <= 1 && b.abs_diff(50) <= 1;
            assert!(near, "({x}, {y}): {r} {g} {b} {a}");
            faint += u32::from(a < 60);
        }
    }
    assert!(faint > 100, "⛔premise: {faint} faint pixels");
}

/// The light of a cast as opaque as a pixel is, `opaque` of 255, in the two
/// colours a glow names: straight, of 255.
fn in_two_colours(opaque: u32, words: Glow) -> [f64; 4] {
    let cast = Op::Colour(Colour::Cast(cast_words([0, 65535, 0, 0, 0]).expect("a cast")));
    let [out] = made([rgba(0, 0, 0, opaque)], &[cast, glow(words, 1)]);
    [0, 8, 16, 24].map(|at| f64::from(out >> at & 255))
}

/// The colour `part` of the way from the one of [`TWO`] to the other, as
/// OKLab has them mixed.
fn between(part: f64) -> [f64; 3] {
    let [first, second] = TWO.map(lab_of);
    bytes_of(std::array::from_fn(|at| first[at] * (1.0 - part) + second[at] * part))
}

/// As the light fades it goes from the first colour to the second: once, or
/// there and back, or more often, from any way along, the two even where the
/// middle says.
#[test]
fn a_light_in_two_colours_goes_along_the_cycle_as_it_fades() {
    // As opaque, the way it goes, the times in 256ths, where along it
    // begins, the middle; and how far along from the first that is.
    #[rustfmt::skip]
    let told: [(u32, u32, u32, u32, u32, f64); 17] = [
        (255, ROUND, 256, 0, 0x8000, 0.0),
        (204, ROUND, 256, 0, 0x8000, 0.2),
        (51, ROUND, 256, 0, 0x8000, 0.8),
        (1, ROUND, 256, 0, 0x8000, 254.0 / 255.0),
        // There by half of it and back.
        (255, BACK, 256, 0, 0x8000, 0.0),
        (204, BACK, 256, 0, 0x8000, 0.4),
        (51, BACK, 256, 0, 0x8000, 0.4),
        // Two and a half times: the strongest begins the first, and 0.4
        // faded of that ends it.
        (255, ROUND, 640, 0, 0x8000, 0.0),
        (204, ROUND, 640, 0, 0x8000, 0.5),
        (153, ROUND, 640, 0, 0x8000, 1.0),
        (51, ROUND, 640, 0, 0x8000, 1.0),
        (102, ROUND, 640, 0, 0x8000, 0.5),
        // Begun a quarter of a turn before it.
        (204, ROUND, 256, 0x4000, 0x8000, 0.95),
        (102, ROUND, 256, 0x4000, 0x8000, 0.35),
        // Even a quarter of the way along, and three quarters.
        (204, ROUND, 256, 0, 0x4000, 0.4),
        (102, ROUND, 256, 0, 0x4000, 0.733_333),
        (102, ROUND, 256, 0, 0xc000, 0.4),
    ];
    for (opaque, cycle, loops, phase, middle, along) in told {
        let is = in_two_colours(opaque, from_to(TWO, cycle, loops, phase, middle));
        let want = between(along);
        // A straight colour off tiles is as fine as its alpha.
        let off = 1.5 + 255.0 / (2.0 * f64::from(opaque));
        let near = opaque == 1 || (0..3).all(|c| (is[c] - want[c]).abs() < off);
        assert!(near && is[3] == f64::from(opaque), "{opaque} {cycle} {loops} {phase} {middle}: {is:?} for {want:?}");
    }
    // At half its intensity it is the same colour, and covers half as much.
    let mut half = from_to(TWO, ROUND, 256, 0, 0x8000);
    half[2..4].copy_from_slice(&[0, 32768]);
    let (whole, less) = (in_two_colours(204, from_to(TWO, ROUND, 256, 0, 0x8000)), in_two_colours(204, half));
    assert!((0..3).all(|c| (whole[c] - less[c]).abs() <= 1.0) && less[3] == 102.0, "{whole:?} {less:?}");
    // And it is added as the light its colour is: a quarter of red's to the
    // 0.1274 of a grey's.
    let mut added = from_to([RED, RED], ROUND, 256, 0, 0x8000);
    added[0] = ADD;
    added[2..4].copy_from_slice(&[0, 16384]);
    let [out] = made([rgba(100, 100, 100, 255)], &[bright([ALPHA, 0, 65535]), glow(added, 1)]);
    assert_eq!(out, rgba(165, 100, 100, 255));
}

/// An operation of three channels finds the light as it is, as a row over
/// another is laid: a grey of a fifth over red a quarter there, by its
/// luminosity, is a quarter of what the two make.
#[test]
fn an_operation_lays_the_picture_as_a_row_is_laid() {
    let mut words = from_to([RED, RED], ROUND, 256, 0, 0x8000);
    words[0] = LUMINOSITY;
    words[2..4].copy_from_slice(&[0, 16384]);
    let [out] = made([rgba(51, 51, 51, 255)], &[bright([ALPHA, 0, 65535]), glow(words, 1)]);
    // Red of the luminosity of a fifth is two thirds of red.
    assert_eq!(out, rgba(81, 38, 38, 255));
}

/// A glow of three ops lays its light with what its FIRST was handed, two
/// before it — not the chain's own picture, nor what the op right before it
/// was handed — and an op after it reads what it made. Far from the light
/// the picture is as it was.
#[test]
fn a_glow_lays_its_light_with_what_its_first_op_was_handed() {
    let lit = |x: i32, y: i32| (40..44).contains(&x) && (40..44).contains(&y);
    let picture = move |x: i32, y: i32| if lit(x, y) { rgba(250, 250, 250, 255) } else { rgba(100, 40, 20, 255) };
    // Red and blue changed about, so what a chain was handed is told from
    // what the glow was.
    #[rustfmt::skip]
    let turned = Op::Colour(Colour::Matrix(matrix_words(&[
        0.0, 0.0, 1.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0, 0.0,
        1.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 1.0, 0.0,
    ]).expect("held")));
    let run = |back| {
        let blurred = Op::Gaussian(blur(1.0, 1.0, Edge::Nothing));
        let ops = [turned.clone(), bright([COLOUR, 35209, 30326]), blurred, glow(own(ADD, UNDER, 1, 0), back)];
        let out = held(&chained(tiles(picture), &ops).expect("chain"));
        let at = |at| pixels().position(|pixel| pixel == at).map(|at| out[at]).expect("a pixel");
        [at((80, 80)), at((39, 41))]
    };
    let [far, beside] = run(2);
    assert_eq!(far, rgba(20, 40, 100, 255), "the picture its effect was handed");
    let brighter = |pixel: u32| pixel & 255 > 20 && pixel >> 8 & 255 > 40 && pixel >> 16 & 255 > 100;
    assert!(brighter(beside), "{beside:#010x}: the light past what is bright");
    assert_eq!(run(3)[0], rgba(100, 40, 20, 255), "⛔premise: three back is the chain's own");
    assert_eq!(run(1)[0], 0, "⛔premise: one back is the bright part");
    assert!(chained(tiles(picture), &[glow(own(ADD, UNDER, 1, 0), 1)]).is_none());
}

/// The bright part goes to the blur after it unrounded, and the glow takes
/// the blur's so and hands its own on so (I-226-Q1 「fx 사이 16bit 이상」):
/// run apart, a byte rounded between them shows.
#[test]
fn a_glow_s_ops_hand_their_pixels_on_unrounded() {
    let picture = |x, y| texel(61, x, y);
    let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let apart = |first: &[Op], rest: &[Op]| {
        let rounded = chained(tiles(picture), first).expect("chain");
        let bytes = held(&rounded);
        let at: std::collections::HashMap<_, _> = pixels().zip(bytes).collect();
        held(&chained(tiles(move |x, y| at.get(&(x, y)).copied().unwrap_or(0)), rest).expect("chain"))
    };
    let whole = |ops: &[Op]| held(&chained(tiles(picture), ops).expect("chain"));
    let (shines, glows) = (bright([COLOUR, 9000, 56535]), glow(own(SCREEN, UNDER, 1, 20000), 1));
    let one = std::slice::from_ref;
    assert_ne!(whole(&[shines.clone(), blurred.clone()]), apart(one(&shines), one(&blurred)));
    let glowed = [shines.clone(), glows.clone()];
    assert_ne!(whole(&[shines, glows, blurred.clone()]), apart(&glowed, one(&blurred)));
}

#[test]
fn a_word_past_what_its_sums_hold_is_refused() {
    let refused = |words: Bright| {
        let named = [&words[..], &srgb_light()[..]].concat().try_into().expect("its words");
        bright_words(named).is_none()
    };
    assert!(!refused([ALPHA, 65535, 1]), "⛔premise");
    for words in [[2, 0, 1], [0, 65536, 1], [0, 0, 0], [0, 0, 65536]] {
        assert!(refused(words), "{words:?}");
    }
    let mut held = own(SCREEN, NOT, 255, 65535);
    held[8] = 1 << 18;
    held[9] = -(1 << 18) as u32;
    assert!(glow_words(named(held)).is_some(), "⛔premise");
    let past = [
        (0, 0), (0, 29), (0, 33), (1, 3), (2, 256), (3, 65536), (4, 3), (5, 32513), (6, 1 << 16), (7, 0), (7, 1 << 16),
        (8, (1 << 18) + 1), (13, -(1 << 18) as u32 - 1),
    ];
    for (at, word) in past {
        let mut words = held;
        words[at] = word;
        assert!(glow_words(named(words)).is_none(), "word {at} of {word}");
    }
    let mut unlit = named(held);
    unlit[GLOW_WORDS + 9] = 0;
    assert!(glow_words(unlit).is_none(), "a light that does not rise");
}

/// Eight glows over a hashed picture, a blur between their ops, to the byte
/// on every device.
#[test]
fn every_device_runs_the_pinned_glows() {
    let laid_as = |words: Glow, operation, picture, times, part| {
        let mut words = words;
        words[..4].copy_from_slice(&[operation, picture, times, part]);
        words
    };
    let glows = [
        ([COLOUR, 15549, 49986], own(ADD, UNDER, 1, 0)),
        (FROM_BLACK, own(SOFT_LIGHT, OVER, 3, 12345)),
        ([COLOUR, 9000, 56535], laid_as(from_to(TWO, BACK, 700, 0x2345, 0x3000), HARD_LIGHT, NOT, 2, 777)),
        ([ALPHA, 1234, 64301], laid_as(from_to([[51, 34, 17], [221, 238, 255]], ROUND, 256, 0, 0x8000), NORMAL, UNDER, 1, 0)),
        ([COLOUR, 100, 65435], own(ALONE, NOT, 0, 54321)),
        ([COLOUR, 15000, 50535], laid_as(from_to(TWO, ROUND, 640, 0xaaab, 0xa000), SATURATION, NOT, 0, 60000)),
        ([COLOUR, 15000, 50535], own(LUMINOSITY, UNDER, 1, 0)),
        ([ALPHA, 35209, 30326], laid_as(from_to([[128, 255, 0], [160, 0, 32]], BACK, 32512, 0xffff, 0xffff), ADD, OVER, 1, 0)),
    ];
    let mut bytes = Vec::new();
    for (at, (shines, glows)) in glows.into_iter().enumerate() {
        let picture = |x, y| texel(77, x, y);
        let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
        let out = held(&chained(tiles(picture), &[bright(shines), blurred, glow(glows, 2)]).expect("chain"));
        let touched = pixels().zip(&out).filter(|&((x, y), &pixel)| pixel != picture(x, y)).count();
        assert!(touched > 2000, "LIVENESS — glow {at} touches {touched} pixels");
        bytes.extend(out.into_iter().flat_map(u32::to_le_bytes));
    }
    assert_pinned("effects/glow", &bytes);
}
