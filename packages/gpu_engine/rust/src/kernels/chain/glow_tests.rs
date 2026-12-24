//! fx Glow's two ops on a real GPU — the bright part of a picture, and the
//! light laid with it — checked against After Effects' own pixels and what
//! is worked out by hand from the two shaders' heads, never against a CPU
//! copy of them (`kernels/mod.rs` has why).

use super::{Against, Colour, Op};
use super::tests::{blur, chained, held, pixels, tiles};
use crate::kernels::blend::mode::{
    ADD, HARD_LIGHT, LUMINOSITY, MULTIPLY, NORMAL, OVERLAY, SATURATION, SCREEN, SOFT_LIGHT,
};
use crate::kernels::composite::tests::texel;
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::lays::Lays;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{BRIGHT_WORDS, GLOW_WORDS, bright_words, glow_words, matrix_words};
use crate::testing::assert_pinned;

type Bright = [u32; BRIGHT_WORDS];

/// What of a pixel its brightness is asked of.
const EACH_CHANNEL: u32 = 0;
const LIGHT: u32 = 1;
const ALPHA: u32 = 2;

/// The light laid by itself, no blend.
const ALONE: u32 = 32;

/// Where the picture lies once more.
const OVER: u32 = 0;
const UNDER: u32 = 1;
const NOT: u32 = 2;

/// The colours over and over, or there and back.
const ROUND: u32 = 1;
const BACK: u32 = 2;

/// Bright as it is: nothing at 0, whole at white.
const AS_IT_IS: [u32; 2] = [0, 65535];

/// A glow in the picture's own colours at an intensity of `times` and
/// `part` 65535ths.
fn own(operation: u32, picture: u32, times: u32, part: u32) -> [u32; GLOW_WORDS] {
    [operation, picture, times, part, 0, 0, 0, 0, 0, 0x8000]
}

const RED: u32 = 0x0000ff;
const BLUE: u32 = 0xff0000;

/// The light alone, whole, from `first` to `second` the way `cycle` goes.
fn from_to(first: u32, second: u32, cycle: u32, loops: u32, phase: u32, middle: u32) -> [u32; GLOW_WORDS] {
    [ALONE, NOT, 1, 0, cycle, first, second, loops, phase, middle]
}

fn ops(bright: Bright, glow: [u32; GLOW_WORDS]) -> [Op<'static>; 2] {
    let (bright, glow) = (bright_words(bright).expect("a threshold"), glow_words(glow).expect("a glow"));
    [Op::Colour(Colour::Bright(bright)), Op::Laid { lays: Lays::Glow(glow), against: Against::Back(1) }]
}

/// Each of `picture`'s pixels as `bright` and `glow` make it with nothing
/// blurred between them: an even field, which a blur leaves as it is.
fn glowing<const N: usize>(picture: [u32; N], bright: Bright, glow: [u32; GLOW_WORDS]) -> [u32; N] {
    let at = |x: i32, y: i32| if y == 0 { picture.get(x as usize).copied().unwrap_or(0) } else { 0 };
    let out = held(&chained(tiles(at), &ops(bright, glow)).expect("chain"));
    let mut put = [0; N];
    for ((x, y), pixel) in pixels().zip(out) {
        if y == 0 && (0..N as i32).contains(&x) {
            put[x as usize] = pixel;
        }
    }
    put
}

const fn grey(value: u32) -> u32 {
    rgba(value, value, value, 255)
}

/// 🔬After Effects 2027's own glows (2026-12-23, card
/// a-glow-joins-the-fx-list), read in the middle of even fields 32 pixels
/// wide at a radius of 4: by the threshold, the intensity, the operation,
/// and in two colours each way along the cycle, a middle, two loops and a
/// phase of a quarter. Its sheet is in 16 bits, its values here in bytes,
/// rounded.
#[test]
fn an_even_field_glows_as_after_effects_has_it() {
    let picture = [grey(66), grey(99), grey(148), grey(206), rgba(0, 85, 255, 255), rgba(85, 170, 255, 255), rgba(255, 0, 255, 255)];
    let near = |by: u32, bright: Bright, glow: [u32; GLOW_WORDS], ae: [[u32; 3]; 7]| {
        for (at, (got, want)) in glowing(picture, bright, glow).into_iter().zip(ae).enumerate() {
            let got = [got & 255, got >> 8 & 255, got >> 16 & 255, got >> 24];
            let far = got.iter().zip([want[0], want[1], want[2], 255]).any(|(got, want)| got.abs_diff(want) > by);
            assert!(!far, "field {at} of {bright:?} {glow:?} is {got:?}, not {want:?}");
        }
    };
    let is = |bright, glow, ae| near(1, bright, glow, ae);
    let even = |value: u32| [value; 3];
    // Sixteen of 255 either side of the threshold: 60, 90 and 100 per cent.
    let past = |from: u32, way: u32| [EACH_CHANNEL, from, way];
    let thirty = past(15549, 8224);
    let added = |times, part| own(ADD, NOT, times, part);
    is(past(0, 4112), added(1, 0), [even(255), even(255), even(255), even(255), [0, 255, 255], [255; 3], [255, 0, 255]]);
    is(thirty, added(1, 0), [even(110), even(255), even(255), even(255), [0, 255, 255], [255; 3], [255, 0, 255]]);
    is(past(35209, 8224), added(1, 0), [even(66), even(99), even(236), even(255), [0, 85, 255], [85, 255, 255], [255, 0, 255]]);
    is(past(54870, 8224), added(1, 0), [even(66), even(99), even(148), even(206), [0, 85, 255], [85, 170, 255], [255, 0, 255]]);
    // An intensity of a quarter, a half and four.
    is(thirty, added(0, 16384), [even(77), even(163), even(212), even(255), [0, 134, 255], [134, 234, 255], [255, 0, 255]]);
    is(thirty, added(0, 32768), [even(88), even(227), even(255), even(255), [0, 183, 255], [183, 255, 255], [255, 0, 255]]);
    is(thirty, added(4, 0), [even(241), even(255), even(255), even(255), [0, 255, 255], [255; 3], [255, 0, 255]]);
    // The operations, the picture behind what they make: whole, it is
    // under none of it.
    let laid = |operation| own(operation, UNDER, 1, 0);
    is(thirty, laid(ALONE), [even(44), even(255), even(255), even(255), [0, 195, 255], [195, 255, 255], [255, 0, 255]]);
    is(thirty, laid(NORMAL), [even(66), even(99), even(148), even(206), [0, 85, 255], [85, 170, 255], [255, 0, 255]]);
    is(thirty, laid(MULTIPLY), [even(11), even(99), even(148), even(206), [0, 65, 255], [65, 170, 255], [255, 0, 255]]);
    is(thirty, laid(SCREEN), [even(99), even(255), even(255), even(255), [0, 215, 255], [215, 255, 255], [255, 0, 255]]);
    is(thirty, laid(OVERLAY), [even(23), even(255), even(255), even(255), [0, 175, 255], [175, 255, 255], [255, 0, 255]]);
    is(thirty, laid(SOFT_LIGHT), [even(26), even(255), even(255), even(255), [0, 180, 255], [180, 255, 255], [255, 0, 255]]);
    // (204, 77, 51) and (51, 102, 230), over all of the light there is: on
    // these fields the first colour's end, or the second's.
    const A: u32 = 0x334dcc;
    const B: u32 = 0xe66633;
    let two = |first, second, cycle, loops, phase, middle| {
        [ADD, NOT, 1, 0, cycle, first, second, loops, phase, middle]
    };
    let [bright, quarter] = [[LIGHT, 0, 4112], [LIGHT, 35209, 8224]];
    let first = [[255, 143, 117], [255, 176, 150], [255, 225, 199], even(255), [203, 162, 255], [255, 247, 255], [255, 77, 255]];
    is(bright, two(A, B, ROUND, 256, 0, 0x8000), first);
    is(bright, two(B, A, BACK, 256, 0, 0x8000), first);
    is(bright, two(A, B, ROUND, 256, 0, 0x4000), first);
    let second = [[117, 167, 255], [150, 200, 255], [199, 249, 255], even(255), [51, 186, 255], [136, 255, 255], [255, 101, 255]];
    is(bright, two(B, A, ROUND, 256, 0, 0x8000), second);
    is(bright, two(A, B, BACK, 256, 0, 0x8000), second);
    // Twice round and a quarter of a turn on: half way between the two.
    let half_on = [[191, 155, 207], [224, 188, 240], [255, 237, 255], even(255), [125, 174, 255], [210, 255, 255], [255, 89, 255]];
    near(2, bright, two(A, B, ROUND, 512, 0x4000, 0x8000), half_on);
    // The sixth is as bright as 158.06 by Rec. 709 — 0.658 of the way past
    // that threshold, a colour that much the first's laid that strong.
    let faint = [even(66), even(99), [183, 180, 206], even(255), [0, 85, 255], [185, 226, 255], [255, 0, 255]];
    is(quarter, two(A, B, ROUND, 256, 0, 0x8000), faint);
}

/// (102, 26, 0) at an alpha of 100, all of it the light: 0.4 and 0.10196
/// of 0.392157 — premultiplied 0.156863 and 0.039985. The two together are
/// twice that at an alpha of 0.630527, the picture over them once more
/// 0.156863 + 0.607843 · 0.313725 = 0.347559 at 0.775419, and under them
/// 0.313725 + 0.369473 · 0.156863 = 0.371682 at the same.
#[test]
fn a_picture_half_clear_is_laid_with_its_light_as_the_two_cover() {
    let picture = [rgba(102, 26, 0, 100)];
    let bright = [EACH_CHANNEL, AS_IT_IS[0], AS_IT_IS[1]];
    let laid = |glow| glowing(picture, bright, glow)[0];
    assert_eq!(laid(own(ADD, NOT, 1, 0)), rgba(127, 32, 0, 161));
    assert_eq!(laid(own(ADD, OVER, 1, 0)), rgba(114, 29, 0, 198));
    assert_eq!(laid(own(ADD, UNDER, 1, 0)), rgba(122, 31, 0, 198));
    // The light alone is no further than its alpha, however strong, and its
    // alpha no more for it.
    assert_eq!(laid(own(ALONE, NOT, 4, 0)), rgba(255, 104, 0, 100));
    // So it is before it is laid: four times this one is all of its alpha
    // in red and 0.15994 in green. With the picture that is 0.549019 of red
    // and 0.199925 of green, at 0.630527.
    assert_eq!(laid(own(ADD, NOT, 4, 0)), rgba(222, 81, 0, 161));
    // The sum is held to its alpha once, with the picture under it: a red
    // of 0.392157 + 0.275279 is past the 0.630527 the two cover, and
    // 0.369473 of the picture's 0.275279 more is 0.769144 of 0.775419.
    let bright_red = glowing([rgba(179, 26, 0, 100)], bright, own(ADD, UNDER, 4, 0))[0];
    assert_eq!(bright_red, rgba(253, 71, 0, 198));
    // A blend mixes by the two alphas: multiplied where both are, and each
    // itself where the other is not. 0.392157 · 0.607843 · 2 · 0.4 +
    // 0.153787 · 0.16 = 0.215303 of 0.630527.
    assert_eq!(laid(own(MULTIPLY, NOT, 1, 0)), rgba(87, 20, 0, 161));
}

/// After Effects' Hue, Saturation, Color and Luminosity find the light
/// whole wherever the picture lies (🔬2026-12-23, 32,768 colours each).
/// Red of the luminosity of a grey of a fifth is two thirds of red, however
/// little of the light there is — even none — and as much of it as the
/// picture covers; past the picture the light is as faint as it is: at two
/// fifths of either, (0.4 · 2/3 + 0.6 · 0.4) / 0.64.
#[test]
fn an_operation_of_three_channels_finds_the_light_whole_where_the_picture_lies() {
    let laid = |picture, way| {
        let glow = [LUMINOSITY, NOT, 1, 0, ROUND, RED, RED, 256, 0, 0x8000];
        glowing([picture], [LIGHT, way, 13107], glow)[0]
    };
    let [grey, none_of_it] = [51, 30000];
    assert_eq!(laid(rgba(grey, grey, grey, 255), none_of_it), rgba(170, 0, 0, 255));
    assert_eq!(laid(rgba(grey, grey, grey, 102), none_of_it), rgba(170, 0, 0, 102));
    assert_eq!(laid(rgba(grey, grey, grey, 102), 0), rgba(202, 0, 0, 163));
}

/// How bright a pixel is, each way it is asked.
#[test]
fn a_bright_part_is_of_each_channel_or_of_one_brightness() {
    // 51 of 255 is the first bright, 102 more of it all there is.
    let past = |asked| {
        let ops = [Op::Colour(Colour::Bright(bright_words([asked, 51 * 257, 102 * 257]).expect("a threshold")))];
        let picture = |x: i32, y: i32| match (x, y) {
            (0, 0) => rgba(51, 102, 204, 102),
            (1, 0) => rgba(255, 0, 0, 255),
            (2, 0) => rgba(255, 255, 255, 102),
            _ => 0,
        };
        let out = held(&chained(tiles(picture), &ops).expect("chain"));
        let at = |at| pixels().position(|pixel| pixel == at).map(|at| out[at]).expect("a pixel");
        [at((0, 0)), at((1, 0)), at((2, 0)), at((3, 0))]
    };
    let white = |alpha| rgba(255, 255, 255, alpha);
    assert_eq!(past(EACH_CHANNEL), [rgba(0, 128, 255, 102), rgba(255, 0, 0, 255), white(102), 0]);
    // 0.2126 of 51, 0.7152 of 102 and 0.0722 of 204 is 98.5, and two fifths
    // of that, as opaque as it lies, no light; red's own is 54.213, 0.0315
    // past, and white's two fifths are 102, half way.
    assert_eq!(past(LIGHT), [0, white(8), white(128), 0]);
    assert_eq!(past(ALPHA), [white(128), white(255), white(128), 0]);
}

/// A light of 64 of 255 — the 64th of 256 colours, a quarter of the cycle
/// from its end: three quarters of the way from the one to the other, and
/// the light's strength is its alpha.
#[test]
fn a_light_in_two_colours_goes_along_the_cycle_as_it_fades() {
    let light = |glow| glowing([grey(64)], [LIGHT, AS_IT_IS[0], AS_IT_IS[1]], glow)[0];
    let red_to_blue = |cycle, loops, phase, middle| light(from_to(RED, BLUE, cycle, loops, phase, middle));
    let blue_to_red = |cycle, loops, phase, middle| light(from_to(BLUE, RED, cycle, loops, phase, middle));
    assert_eq!(red_to_blue(ROUND, 256, 0, 0x8000), rgba(64, 0, 191, 64));
    assert_eq!(blue_to_red(ROUND, 256, 0, 0x8000), rgba(191, 0, 64, 64));
    // Taken for an eighth less than it is, back from the end there: a
    // quarter of the way to the second. For an eighth more, as far from it
    // the other way.
    assert_eq!(red_to_blue(BACK, 256, 0xe000, 0x8000), rgba(64, 0, 191, 64));
    assert_eq!(red_to_blue(BACK, 256, 0x2000, 0x8000), rgba(191, 0, 64, 64));
    assert_eq!(blue_to_red(BACK, 256, 0x2000, 0x8000), rgba(64, 0, 191, 64));
    // Taken for three quarters more, it is whole: round to no light at all,
    // the second colour's end.
    assert_eq!(red_to_blue(ROUND, 256, 0xc000, 0x8000), rgba(0, 0, 255, 64));
    // Twice round, at an eighth more: the phase goes round with the light.
    assert_eq!(red_to_blue(ROUND, 512, 0x2000, 0x8000), rgba(191, 0, 64, 64));
    // The two are even at a quarter: three quarters stand two thirds from
    // there to the end. Even at three quarters, five eighths stand short
    // of there by a sixth.
    assert_eq!(red_to_blue(ROUND, 256, 0, 0x4000), rgba(42, 0, 213, 64));
    assert_eq!(red_to_blue(ROUND, 256, 0x2000, 0xc000), rgba(149, 0, 106, 64));
    // At half its intensity it is the same colour, and covers half as much.
    let half = [ALONE, NOT, 0, 32768, ROUND, RED, BLUE, 256, 0, 0x8000];
    assert_eq!(light(half), rgba(64, 0, 191, 32));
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
        let [bright, _] = ops([EACH_CHANNEL, 35209, 8224], own(ADD, UNDER, 1, 0));
        let glow = Op::Laid { lays: Lays::Glow(own(ADD, UNDER, 1, 0)), against: Against::Back(back) };
        let blurred = Op::Gaussian(blur(1.0, 1.0, Edge::Nothing));
        let out = held(&chained(tiles(picture), &[turned.clone(), bright, blurred, glow]).expect("chain"));
        let at = |at| pixels().position(|pixel| pixel == at).map(|at| out[at]).expect("a pixel");
        [at((80, 80)), at((39, 41))]
    };
    let [far, beside] = run(2);
    assert_eq!(far, rgba(20, 40, 100, 255), "the picture its effect was handed");
    let brighter = |pixel: u32| pixel & 255 > 20 && pixel >> 8 & 255 > 40 && pixel >> 16 & 255 > 100;
    assert!(brighter(beside), "{beside:#010x}: the light past what is bright");
    assert_eq!(run(3)[0], rgba(100, 40, 20, 255), "⛔premise: three back is the chain's own");
    assert_eq!(run(1)[0], rgba(0, 0, 0, 255), "⛔premise: one back is the bright part");
    assert!(chained(tiles(picture), &[Op::Laid { lays: Lays::Glow(own(ADD, UNDER, 1, 0)), against: Against::Back(1) }]).is_none());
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
    let [bright, glow] = ops([EACH_CHANNEL, 9000, 30000], own(SCREEN, UNDER, 1, 20000));
    let one = std::slice::from_ref;
    assert_ne!(whole(&[bright.clone(), blurred.clone()]), apart(one(&bright), one(&blurred)));
    let glowed = [bright.clone(), glow.clone()];
    assert_ne!(whole(&[bright, glow, blurred.clone()]), apart(&glowed, one(&blurred)));
}

#[test]
fn a_word_past_what_its_sums_hold_is_refused() {
    for words in [[3, 0, 1], [0, 65536, 1], [0, 0, 0], [0, 0, 65536]] {
        assert!(bright_words(words).is_none(), "{words:?}");
    }
    let held = own(SCREEN, NOT, 255, 65535);
    assert!(glow_words(held).is_some());
    let past = [(0, 0), (0, 29), (0, 33), (1, 3), (2, 256), (3, 65536), (4, 3), (5, 1 << 24), (6, 1 << 24), (7, 32513), (8, 1 << 16), (9, 0), (9, 1 << 16)];
    for (at, word) in past {
        let mut words = held;
        words[at] = word;
        assert!(glow_words(words).is_none(), "word {at} of {word}");
    }
}

/// Eight glows over a hashed picture, a blur between their ops, to the byte
/// on every device.
#[test]
fn every_device_runs_the_pinned_glows() {
    let glows = [
        ([EACH_CHANNEL, 15549, 8224], own(ADD, UNDER, 1, 0)),
        ([EACH_CHANNEL, 0, 4112], own(SOFT_LIGHT, OVER, 3, 12345)),
        ([LIGHT, 9000, 40000], [HARD_LIGHT, NOT, 2, 777, BACK, 0x334dcc, 0xe66633, 700, 0x2345, 0x3000]),
        ([ALPHA, 1234, 51234], [NORMAL, UNDER, 1, 0, ROUND, 0x112233, 0xffeedd, 256, 0, 0x8000]),
        ([EACH_CHANNEL, 100, 60000], own(ALONE, NOT, 0, 54321)),
        ([LIGHT, 15000, 8224], [SATURATION, NOT, 0, 60000, ROUND, 0x334dcc, 0xe66633, 640, 0xaaab, 0xa000]),
        ([EACH_CHANNEL, 15000, 8224], own(LUMINOSITY, UNDER, 1, 0)),
        ([LIGHT, 35209, 8224], [ADD, OVER, 1, 0, BACK, 0x00ff80, 0x2000a0, 32512, 0xffff, 0xffff]),
    ];
    let mut bytes = Vec::new();
    for (bright, glow) in glows {
        let [bright, glow] = ops(bright, glow);
        let Op::Laid { lays, .. } = glow else { unreachable!("the glow it made") };
        let picture = |x, y| texel(77, x, y);
        let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
        let out = held(&chained(tiles(picture), &[bright, blurred, Op::Laid { lays, against: Against::Back(2) }]).expect("chain"));
        let touched = pixels().zip(&out).filter(|&((x, y), &pixel)| pixel != picture(x, y)).count();
        assert!(touched > 2000, "LIVENESS — {lays:?} touches {touched} pixels");
        bytes.extend(out.into_iter().flat_map(u32::to_le_bytes));
    }
    assert_pinned("effects/glow", &bytes);
}
