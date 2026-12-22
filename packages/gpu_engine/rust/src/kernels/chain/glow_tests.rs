//! fx Glow's two ops on a real GPU — the bright part of a picture, and the
//! light laid with it — checked against After Effects' own pixels and what
//! is worked out by hand from the two shaders' heads, never against a CPU
//! copy of them (`kernels/mod.rs` has why).

use super::{Against, Op};
use super::tests::{blur, chained, held, pixels, tiles};
use crate::kernels::blend::mode::{ADD, HARD_LIGHT, MULTIPLY, NORMAL, OVERLAY, SCREEN, SOFT_LIGHT};
use crate::kernels::composite::tests::texel;
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{BRIGHT_WORDS, GLOW_WORDS, bright_words, glow_words, matrix_words};
use crate::testing::assert_pinned;

type Bright = [u32; BRIGHT_WORDS];

/// What of a pixel its brightness is asked of.
const EACH_CHANNEL: u32 = 0;
const LIGHT: u32 = 1;
const ALPHA_IN_COLOUR: u32 = 2;
const ALPHA: u32 = 3;

/// The light laid by itself, no blend.
const ALONE: u32 = 32;

/// Where the picture lies once more.
const OVER: u32 = 0;
const UNDER: u32 = 1;
const NOT: u32 = 2;

/// Bright as it is: nothing at 0, whole at white.
const AS_IT_IS: [u32; 2] = [0, 65535];

/// A glow in the picture's own colours at an intensity of `times` and
/// `part` 65535ths.
fn own(operation: u32, picture: u32, times: u32, part: u32) -> [u32; GLOW_WORDS] {
    [operation, picture, times, part, 0, 0, 0, 0, 0, 0x8000]
}

/// The light alone, whole, from red to blue the way `cycle` goes.
fn red_to_blue(cycle: u32, loops: u32, phase: u32, middle: u32) -> [u32; GLOW_WORDS] {
    [ALONE, NOT, 1, 0, cycle, 0x0000ff, 0xff0000, loops, phase, middle]
}

fn ops(bright: Bright, glow: [u32; GLOW_WORDS]) -> [Op<'static>; 2] {
    let (bright, glow) = (bright_words(bright).expect("a threshold"), glow_words(glow).expect("a glow"));
    [Op::Bright(bright), Op::Glow { glow, against: Against::Back(1) }]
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
    let two = |cycle, loops, phase, middle| [ADD, NOT, 1, 0, cycle, 0x334dcc, 0xe66633, loops, phase, middle];
    let [bright, quarter] = [[LIGHT, 0, 4112], [LIGHT, 35209, 8224]];
    let first = [[255, 143, 117], [255, 176, 150], [255, 225, 199], even(255), [203, 162, 255], [255, 247, 255], [255, 77, 255]];
    is(bright, two(1, 256, 0, 0x8000), first);
    is(bright, two(4, 256, 0, 0x8000), first);
    is(bright, two(1, 256, 0, 0x4000), first);
    let second = [[117, 167, 255], [150, 200, 255], [199, 249, 255], even(255), [51, 186, 255], [136, 255, 255], [255, 101, 255]];
    is(bright, two(2, 256, 0, 0x8000), second);
    is(bright, two(3, 256, 0, 0x8000), second);
    // Two loops of a quarter's turn each: half a turn on, where it reads
    // the cycle off a table, two of 128 past the middle.
    let half_on = [[191, 155, 207], [224, 188, 240], [255, 237, 255], even(255), [125, 174, 255], [210, 255, 255], [255, 89, 255]];
    near(3, bright, two(1, 512, 0x8000, 0x8000), half_on);
    let faint = [even(66), even(99), [183, 180, 206], even(255), [0, 85, 255], [157, 218, 255], [255, 0, 255]];
    is(quarter, two(1, 256, 0, 0x8000), faint);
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
    // A blend mixes by the two alphas: multiplied where both are, and each
    // itself where the other is not. 0.392157 · 0.607843 · 2 · 0.4 +
    // 0.153787 · 0.16 = 0.215303 of 0.630527.
    assert_eq!(laid(own(MULTIPLY, NOT, 1, 0)), rgba(87, 20, 0, 161));
}

/// How bright a pixel is, each way it is asked.
#[test]
fn a_bright_part_is_of_each_channel_or_of_one_brightness() {
    // 51 of 255 is the first bright, 102 more of it all there is.
    let past = |asked| {
        let ops = [Op::Bright(bright_words([asked, 51 * 257, 102 * 257]).expect("a threshold"))];
        let picture = |x: i32, y: i32| match (x, y) {
            (0, 0) => rgba(51, 102, 204, 102),
            (1, 0) => rgba(255, 0, 0, 255),
            _ => 0,
        };
        let out = held(&chained(tiles(picture), &ops).expect("chain"));
        let at = |at| pixels().position(|pixel| pixel == at).map(|at| out[at]).expect("a pixel");
        [at((0, 0)), at((1, 0)), at((2, 0))]
    };
    assert_eq!(past(EACH_CHANNEL), [rgba(0, 128, 255, 102), rgba(255, 0, 0, 255), 0]);
    // 0.299 of 51, 0.587 of 102 and 0.114 of 204 is 98.379: 0.464500 past;
    // red's own is 76.245, 0.247500.
    assert_eq!(past(LIGHT), [rgba(255, 255, 255, 118), rgba(255, 255, 255, 63), 0]);
    assert_eq!(past(ALPHA_IN_COLOUR), [rgba(51, 102, 204, 128), rgba(255, 0, 0, 255), 0]);
    assert_eq!(past(ALPHA), [rgba(255, 255, 255, 128), rgba(255, 255, 255, 255), 0]);
}

/// A light of 64 of 255 — a quarter and a 1024th — in red to blue: 191 of
/// 255 of the way along, and the light's strength is its alpha.
#[test]
fn a_light_in_two_colours_goes_along_the_cycle_as_it_fades() {
    let light = |glow| glowing([grey(64)], [LIGHT, AS_IT_IS[0], AS_IT_IS[1]], glow)[0];
    assert_eq!(light(red_to_blue(1, 256, 0, 0x8000)), rgba(64, 0, 191, 64));
    assert_eq!(light(red_to_blue(2, 256, 0, 0x8000)), rgba(191, 0, 64, 64));
    // Out and back: half as far again from either end.
    assert_eq!(light(red_to_blue(3, 256, 0, 0x8000)), rgba(128, 0, 127, 64));
    assert_eq!(light(red_to_blue(4, 256, 0, 0x8000)), rgba(127, 0, 128, 64));
    // Twice round, 1.498 of it, and a quarter on from there.
    assert_eq!(light(red_to_blue(1, 512, 0, 0x8000)), rgba(128, 0, 127, 64));
    assert_eq!(light(red_to_blue(1, 512, 0x4000, 0x8000)), rgba(64, 0, 191, 64));
    // The two are even at a quarter: 0.749 stands two thirds from there to
    // the end; at three quarters, a third of the way to it.
    assert_eq!(light(red_to_blue(1, 256, 0, 0x4000)), rgba(43, 0, 212, 64));
    assert_eq!(light(red_to_blue(2, 256, 0, 0xc000)), rgba(212, 0, 43, 64));
    // Half as strong stands further along, and covers half as much.
    let half = [ALONE, NOT, 0, 32768, 1, 0x0000ff, 0xff0000, 256, 0, 0x8000];
    assert_eq!(light(half), rgba(32, 0, 223, 32));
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
    let turned = Op::Matrix(matrix_words(&[
        0.0, 0.0, 1.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0, 0.0,
        1.0, 0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 1.0, 0.0,
    ]).expect("held"));
    let run = |back| {
        let [bright, _] = ops([EACH_CHANNEL, 35209, 8224], own(ADD, UNDER, 1, 0));
        let glow = Op::Glow { glow: own(ADD, UNDER, 1, 0), against: Against::Back(back) };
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
    assert!(chained(tiles(picture), &[Op::Glow { glow: own(ADD, UNDER, 1, 0), against: Against::Back(1) }]).is_none());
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
    for words in [[4, 0, 1], [0, 65536, 1], [0, 0, 0], [0, 0, 65536]] {
        assert!(bright_words(words).is_none(), "{words:?}");
    }
    let held = own(SCREEN, NOT, 255, 65535);
    assert!(glow_words(held).is_some());
    let past = [(0, 0), (0, 29), (0, 33), (1, 3), (2, 256), (3, 65536), (4, 5), (5, 1 << 24), (6, 1 << 24), (7, 32513), (8, 1 << 16), (9, 0), (9, 1 << 16)];
    for (at, word) in past {
        let mut words = held;
        words[at] = word;
        assert!(glow_words(words).is_none(), "word {at} of {word}");
    }
}

/// Six glows over a hashed picture, a blur between their ops, to the byte
/// on every device.
#[test]
fn every_device_runs_the_pinned_glows() {
    let glows = [
        ([EACH_CHANNEL, 15549, 8224], own(ADD, UNDER, 1, 0)),
        ([EACH_CHANNEL, 0, 4112], own(SOFT_LIGHT, OVER, 3, 12345)),
        ([LIGHT, 9000, 40000], [HARD_LIGHT, NOT, 2, 777, 3, 0x334dcc, 0xe66633, 700, 0x2345, 0x3000]),
        ([ALPHA, 1234, 51234], [NORMAL, UNDER, 1, 0, 2, 0x112233, 0xffeedd, 256, 0, 0x8000]),
        ([ALPHA_IN_COLOUR, 100, 60000], own(ALONE, NOT, 0, 54321)),
        ([LIGHT, 35209, 8224], [ADD, OVER, 1, 0, 4, 0x00ff80, 0x2000a0, 32512, 0xffff, 0xffff]),
    ];
    let mut bytes = Vec::new();
    for (bright, glow) in glows {
        let [bright, glow] = ops(bright, glow);
        let Op::Glow { glow, .. } = glow else { unreachable!("the glow it made") };
        let picture = |x, y| texel(77, x, y);
        let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
        let out = held(&chained(tiles(picture), &[bright, blurred, Op::Glow { glow, against: Against::Back(2) }]).expect("chain"));
        let touched = pixels().zip(&out).filter(|&((x, y), &pixel)| pixel != picture(x, y)).count();
        assert!(touched > 2000, "LIVENESS — {glow:?} touches {touched} pixels");
        bytes.extend(out.into_iter().flat_map(u32::to_le_bytes));
    }
    assert_pinned("effects/glow", &bytes);
}
