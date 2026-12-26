//! The colour change on a real GPU, checked against what is worked out
//! beside it — by hand from change.wgsl's head, and in doubles off
//! Ottosson's own figures — and against the ledger, never against a CPU copy
//! of the kernel (`kernels/mod.rs` has why; the one the app's eyedropper
//! keeps is held against it on the app's side). The changes are the app's to
//! make; these are made to put one question each.

use std::sync::OnceLock;

use super::tests::{Pixel, hashed, law, through_table};
use super::{
    CHANGE_NAMED, CHANGE_WGSL, CHANGE_WORDS, HEXCONE_WGSL, LIGHT_WORDS, LINEAR_WGSL, OKLAB_WGSL, OKLAB_WORDS, Tabled,
    change_words,
};
use crate::testing::assert_pinned;

type Change = [u32; CHANGE_WORDS];

const ONE: i32 = 0x10000;
const FULL: u32 = 65535;

const BY_RGB: u32 = 0;
const BY_HUE: u32 = 1;
const BY_CHROMA: u32 = 2;
const BY_THREE: u32 = 3;
const INVERTED: u32 = 1 << 2;
const SHOWS_THE_CHOICE: u32 = 1 << 3;

const RED: Pixel = [FULL, 0, 0, 300];
const BLACK: Pixel = [0, 0, 0, 1];
const GREY: Pixel = [128 * 257, 128 * 257, 128 * 257, 2];
const WHITE: Pixel = [FULL, FULL, FULL, 3];

/// Red's hue, its strength and how light it is: 0.22486 and 0.12585, which
/// lie 0.25768 from a grey, and 0.62796.
const RED_LIES: [i32; 4] = [14297, 8001, 16887, 41154];

/// As light as white, what a colour is made: OKLab's own scale.
const LIGHT: i32 = 1 << 18;

/// OKLab's table as the app makes it: sRGB's light at each 256th of the way
/// from black to white, then each its cube.
pub(crate) fn oklab_table() -> [u32; OKLAB_WORDS] {
    std::array::from_fn(|word| {
        let value = (word % LIGHT_WORDS) as f64 / 256.0;
        let light = match word < LIGHT_WORDS {
            true if value <= 0.04045 => value / 12.92,
            true => libm::pow((value + 0.055) / 1.055, 2.4),
            false => value * value * value,
        };
        (light * f64::from(1 << 24)).round() as u32
    })
}

/// Its first: sRGB's light, as a law that works in it is named by.
pub(crate) fn srgb_light() -> [u32; LIGHT_WORDS] {
    std::array::from_fn(|word| oklab_table()[word])
}

/// `change` as the app names it: its own words, then OKLab's.
pub(crate) fn named(change: Change) -> [u32; CHANGE_NAMED] {
    [&change[..], &oklab_table()[..]].concat().try_into().expect("as many as the law takes")
}

/// It as the kernel takes it.
pub(crate) fn told(change: Change) -> Tabled<CHANGE_WORDS, OKLAB_WORDS> {
    change_words(named(change)).expect("a change in range")
}

/// A change by its words: how, the colour named as its choice has it, how
/// far and over how much it is chosen and the three tolerances, and what
/// becomes of it.
pub(crate) fn change(how: u32, lies: [i32; 4], reach: [i32; 5], made: [i32; 8]) -> Change {
    let words = lies.into_iter().chain(reach).chain(made).map(|word| word as u32);
    [how].into_iter().chain(words).collect::<Vec<_>>().try_into().expect("all its words")
}

/// Each pixel through its change on the GPU, and the pixels that came out.
fn through(cases: &[(Change, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let sources = [HEXCONE_WGSL, LINEAR_WGSL, OKLAB_WGSL, CHANGE_WGSL];
    let law = LAW.get_or_init(|| law("change_16(pixel)", CHANGE_WORDS, &sources));
    for &(change, _) in cases {
        assert!(change_words(named(change)).is_some(), "{change:?} is in range");
    }
    through_table(law, &oklab_table(), cases)
}

fn one(change: Change, pixel: Pixel) -> Pixel {
    through(&[(change, pixel)])[0]
}

/// How much of each pixel is chosen, of 65535 — the choice shown.
fn chosen(change: Change, pixels: &[Pixel]) -> Vec<u32> {
    let mut shows = change;
    shows[0] |= SHOWS_THE_CHOICE;
    let cases: Vec<_> = pixels.iter().map(|&pixel| (shows, pixel)).collect();
    through(&cases)
        .into_iter()
        .zip(pixels)
        .map(|([r, g, b, a], pixel)| {
            assert!(r == g && g == b && a == pixel[3], "a choice is a grey, the alpha as it was");
            r
        })
        .collect()
}

/// Every colour chosen whole, and `made`.
fn all(made: [i32; 8]) -> Change {
    change(BY_RGB, [0; 4], [ONE, 0, 0, 0, 0], made)
}

const AS_IT_IS: [i32; 8] = [ONE, 0, 0, 0, 0, 0, ONE, 0];

/// Those `how` chooses within `reach`, and past it over `fade`.
fn choice(how: u32, lies: [i32; 4], reach: i32, fade: i32) -> Change {
    change(how, lies, [reach, fade, 0, 0, 0], AS_IT_IS)
}

fn bytes(r: u32, g: u32, b: u32) -> Pixel {
    [r * 257, g * 257, b * 257, FULL]
}

/// That `made` is `wanted`, in bytes, to a half of one: as near as the
/// strongest a screen has is met.
fn assert_is(made: Pixel, wanted: [f64; 3], said: &str) {
    let near = made.iter().zip(wanted).all(|(&is, wanted)| (f64::from(is) / 257.0 - wanted).abs() < 0.5);
    assert!(near, "{said}: {made:?} is not {wanted:?}");
}

/// Where the primaries, white and a grey lie, as CSS Color 4 and Ottosson
/// have them: 0.62796, 0.22486, 0.12585 for red, 0.86644, −0.23389, 0.17950
/// for green, 0.45201, −0.03246, −0.31153 for blue, 0.59987 for #808080.
#[test]
fn a_colour_lies_where_ottosson_has_it() {
    let law = law(
        "vec4<u32>(vec3<u32>((oklab_of(pixel.xyz) >> vec3<u32>(3u)) + vec3<i32>(0, 32768, 32768)), law_word(0u))",
        1,
        &[HEXCONE_WGSL, LINEAR_WGSL, OKLAB_WGSL],
    );
    let lies = [
        (bytes(255, 0, 0), [0.62796, 0.22486, 0.12585]),
        (bytes(0, 255, 0), [0.86644, -0.23389, 0.17950]),
        (bytes(0, 0, 255), [0.45201, -0.03246, -0.31153]),
        (bytes(204, 77, 51), [0.58728, 0.13919, 0.09168]),
        (WHITE, [1.0, 0.0, 0.0]),
        (GREY, [0.59987, 0.0, 0.0]),
        (BLACK, [0.0; 3]),
    ];
    let cases = lies.map(|(pixel, _)| ([0u32], pixel));
    for ((pixel, wanted), is) in lies.into_iter().zip(through_table(&law, &oklab_table(), &cases)) {
        let is = [is[0] as i32, is[1] as i32 - 32768, is[2] as i32 - 32768].map(|is| f64::from(is) / 32768.0);
        let near = is.iter().zip(wanted).all(|(is, wanted)| (is - wanted).abs() < 6e-5);
        assert!(near, "{pixel:?}: {is:?}, not {wanted:?}");
    }
}

/// Every colour, the edges of what a screen shows among them, comes back
/// from OKLab as it was, to two fifths of a byte.
#[test]
fn moved_by_nothing_every_colour_is_as_it_was() {
    let edges = [RED, bytes(0, 255, 0), bytes(0, 0, 255), bytes(255, 255, 0), bytes(0, 255, 255), bytes(255, 0, 255)];
    let greys = (0..256).map(|at| bytes(at, at, at));
    let cases: Vec<_> = edges.into_iter().chain(greys).chain(hashed(8192)).map(|pixel| (all(AS_IT_IS), pixel)).collect();
    for ((_, was), is) in cases.iter().zip(through(&cases)) {
        assert!(was.iter().zip(is).all(|(&was, is)| was.abs_diff(is) <= 100), "{was:?} came out {is:?}");
    }
}

/// (204, 77, 51) at 0.58728, 0.13919, 0.09168, worked in doubles off
/// Ottosson's figures: turned it is as light and as strong, where a screen
/// has such a one — half a turn on it has none, and the strongest it has.
#[test]
fn a_turned_colour_is_as_light_and_as_strong() {
    let brick = bytes(204, 77, 51);
    let turned = |cos: i32, sin: i32| one(all([cos, sin, 0, 0, 0, 0, ONE, 0]), brick);
    assert_is(turned(32768, -56756), [180.07, 79.52, 165.51], "a sixth back");
    assert_is(turned(0, ONE), [108.02, 137.44, 0.0], "a quarter");
    assert_is(turned(-ONE, 0), [0.0, 139.69, 161.05], "a half");
}

/// Its strength taken away it is a grey as light, 124.28 — and twice as
/// strong the strongest a screen has of its hue. Toward white and black it
/// goes straight, its strength with it.
#[test]
fn a_colour_goes_straight_to_its_grey_to_white_and_to_black() {
    let brick = bytes(204, 77, 51);
    let by = |strong: i32, light: i32, lighter: i32| one(all([strong, 0, 0, 0, 0, 0, light, lighter]), brick);
    assert_is(by(0, ONE, 0), [124.28; 3], "its grey");
    assert_is(by(32768, ONE, 0), [167.99, 105.79, 91.79], "half as strong");
    assert_is(by(2 * ONE, ONE, 0), [222.86, 48.15, 0.0], "twice");
    assert_is(by(45875, 45875, 78643), [224.76, 133.58, 113.35], "0.3 of the way to white");
    assert_is(by(32768, 32768, 0), [77.64, 24.25, 13.31], "half the way to black");
    assert_eq!(by(0, 0, LIGHT), [FULL; 4], "white");
    assert_eq!(by(0, 0, 0), [0, 0, 0, FULL], "black");
}

/// Set to blue it is blue whatever it was, and to the hue of (51, 102, 230)
/// as strong and as light as it was — a grey, a grey.
#[test]
fn what_is_set_is_set_and_the_rest_kept() {
    let blue = all([0, 0, -8509, -81665, 0, 0, 0, 118491]);
    for pixel in [RED, WHITE, bytes(204, 77, 51)] {
        assert_is(one(blue, pixel), [0.0, 0.0, 255.0], "blue");
    }
    // Its way is −0.02011 and −0.20113 over 0.20213.
    let hued = all([0, 0, 0, 0, -6521, -65211, ONE, 0]);
    assert_is(one(hued, bytes(120, 60, 40)), [54.11, 77.53, 128.46], "its hue");
    assert_is(one(hued, GREY), [128.0; 3], "a grey");
}

/// Ten bytes off in green are 1285 of the halved scale, and the farthest two
/// lie apart 32767 · √3; chosen whole to the reach, then less by 3t² − 2t³:
/// a half half way over the fade, and 27/32 a quarter.
#[test]
fn a_choice_by_channels_is_whole_within_its_reach_and_fades_past_it() {
    let red = [FULL as i32, 0, 0, 0];
    let off = |g: u32| [FULL, g * 257, 0, 40];
    assert_eq!(chosen(choice(BY_RGB, red, 1285, 0), &[RED, off(10), off(11)]), [FULL, FULL, 0]);
    assert_eq!(chosen(choice(BY_RGB, red, 1284, 0), &[off(10)]), [0]);
    // Three and four bytes, halved 385 and 514: 642 together, a half down.
    let apart = [FULL - 3 * 257, 4 * 257, 0, 40];
    assert_eq!(chosen(choice(BY_RGB, red, 642, 0), &[apart]), [FULL]);
    assert_eq!(chosen(choice(BY_RGB, red, 641, 0), &[apart]), [0]);
    let fades = choice(BY_RGB, red, 257, 2056);
    let pixels = [off(2), off(10), off(6), off(18)];
    assert_eq!(chosen(fades, &pixels), [FULL, 32768, 55296, 0]);
    let mut turned = fades;
    turned[0] |= INVERTED;
    assert_eq!(chosen(turned, &pixels), [0, 32768, 10240, FULL]);
    // Black and white, the whole way through the cube.
    let black = [0; 4];
    assert_eq!(chosen(choice(BY_RGB, black, 56754, 0), &[WHITE]), [FULL]);
    assert_eq!(chosen(choice(BY_RGB, black, 56753, 0), &[WHITE]), [0]);
    assert_eq!(chosen(choice(BY_RGB, red, 0, 0), &[RED, off(1)]), [FULL, 0], "no reach: itself alone");
}

/// Red named. A dark red is of its hue; its hue a quarter and a half of the
/// way round are √2 and 2 of 16384 across, a grey 1, in the middle.
#[test]
fn a_choice_by_hue_goes_across_and_a_grey_lies_in_the_middle() {
    let lies = [RED_LIES[0], RED_LIES[1], 0, 0];
    let quarter = [32675, 38057, 0, 1];
    let half = [0, 39547, 44147, 1];
    let within = |reach| chosen(choice(BY_HUE, lies, reach, 0), &[RED, [20000, 0, 0, 1], quarter, half, BLACK, GREY, WHITE]);
    assert_eq!(within(6), [FULL, FULL, 0, 0, 0, 0, 0]);
    assert_eq!(within(16380), [FULL, FULL, 0, 0, 0, 0, 0]);
    assert_eq!(within(16388), [FULL, FULL, 0, 0, FULL, FULL, FULL]);
    assert_eq!(within(23150), [FULL, FULL, 0, 0, FULL, FULL, FULL]);
    assert_eq!(within(23190), [FULL, FULL, FULL, 0, FULL, FULL, FULL]);
    assert_eq!(within(32740), [FULL, FULL, FULL, 0, FULL, FULL, FULL]);
    assert_eq!(within(32768), [FULL; 7]);
}

/// Red named: every grey is as far from it, 0.25768, however light.
#[test]
fn a_choice_by_chroma_asks_no_lightness() {
    let greys = [BLACK, GREY, WHITE];
    let red = [14736, 8247, 0, 0];
    assert_eq!(chosen(choice(BY_CHROMA, red, 16880, 0), &greys), [0; 3]);
    assert_eq!(chosen(choice(BY_CHROMA, red, 16895, 0), &greys), [FULL; 3]);
}

/// Red named, and a grey half of the way round its hue may be off by, half
/// of what its strength may and a 36th of its lightness: √(½² + ½² + 0.028²)
/// of the way to the edge, 23188 of 32768.
#[test]
fn a_choice_by_three_is_the_way_across_its_shares() {
    let by_three = |reach: [i32; 5]| change(BY_THREE, RED_LIES, reach, AS_IT_IS);
    let half = [32768, 33774, 65535];
    let within = |far: i32| chosen(by_three([far, 0, half[0], half[1], half[2]]), &[RED, GREY]);
    assert_eq!(within(23150), [FULL, 0]);
    assert_eq!(within(23230), [FULL, FULL]);
    for axis in 0..3 {
        let mut short = [32768, 0, half[0], half[1], half[2]];
        short[2 + axis] = [16000, 16000, 1000][axis];
        assert_eq!(chosen(by_three(short), &[RED, GREY]), [FULL, 0], "past one tolerance, {axis}");
    }
    let itself = chosen(by_three([32768, 0, 6, 6, 6]), &[RED, [FULL, 0, 4000, 1]]);
    assert_eq!(itself, [FULL, 0], "no tolerance to speak of: itself alone");
    // Black lies at none of all three, to the bit.
    let none = change(BY_THREE, [0; 4], [32768, 0, 0, 0, 0], AS_IT_IS);
    assert_eq!(chosen(none, &[BLACK, [257, 257, 257, FULL]]), [FULL, 0], "no tolerance: itself still");
}

/// Half chosen, a colour made black is half as light a red.
#[test]
fn a_part_chosen_is_mixed_by_as_much() {
    let red = [FULL as i32, 2570, 0, 0];
    let half = change(BY_RGB, red, [257, 2056, 0, 0, 0], [0; 8]);
    assert_eq!(one(half, RED), [32767, 0, 0, 300]);
    assert_eq!(one(change(BY_RGB, red, [256, 0, 0, 0, 0], [0; 8]), RED), RED, "none of it");
}

#[test]
fn a_change_is_its_words_in_range_and_nothing_past_it() {
    let made = [-2 * ONE, 2 * ONE, -LIGHT, LIGHT, 2 * ONE, -ONE, ONE, -LIGHT];
    let good = change(BY_THREE, RED_LIES, [32768, 0, 1, 1, 1], made);
    assert!(change_words(named(good)).is_some());
    let past = [(0, 1 << 4), (1, ONE + 1), (4, -ONE - 1), (5, ONE + 1), (9, ONE + 1), (10, 2 * ONE + 1),
        (11, -2 * ONE - 1), (13, LIGHT + 1), (15, 2 * ONE + 1), (16, ONE + 1), (17, -LIGHT - 1)];
    for (at, word) in past {
        let mut words = named(good);
        words[at] = word as u32;
        assert!(change_words(words).is_none(), "word {at} of {word}");
    }
    // A light, and a cube, no value comes back by: one like the one before.
    for at in [CHANGE_WORDS + 9, CHANGE_WORDS + LIGHT_WORDS + 9] {
        let mut words = named(good);
        words[at] = words[at - 1];
        assert!(change_words(words).is_none(), "word {at} like the one before");
    }
}

/// Changes with no exact sums — a turn chosen by channels, by hue and by
/// chroma, each fading, one turned over; a colour set and a colour moved
/// toward another by three; a choice shown; all but one hue taken toward its
/// grey — over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_changes() {
    // (204, 77, 51), and what makes (51, 102, 230) of it.
    let (lies, across) = ([13683, 9012, 10923, 38487], [9122, 6008, 0, 0]);
    let changes = [
        change(BY_RGB, [52428, 19789, 13107, 0], [8513, 14188, 0, 0, 0], [20252, 54321, 0, 0, 0, 0, 50000, 62140]),
        change(BY_HUE, [lies[0], lies[1], 0, 0], [7650, 9000, 0, 0, 0], [-41000, 23456, 0, 0, 0, 0, 51234, 0]),
        change(BY_CHROMA | INVERTED, across, [3932, 13107, 0, 0, 0], [70000, 71000, 0, 0, 0, 0, ONE, 0]),
        change(BY_THREE, lies, [16384, 16384, 14000, 13107, 32768], [0, 0, 0, 0, -6521, -65211, ONE, 0]),
        change(BY_THREE, lies, [8192, 24576, 32768, 26214, 65535], [ONE, 0, -41760, -76756, 0, 0, ONE, -9196]),
        change(BY_CHROMA | SHOWS_THE_CHOICE, across, [3932, 20000, 0, 0, 0], AS_IT_IS),
        change(BY_HUE | INVERTED, [lies[0], lies[1], 0, 0], [7650, 9000, 0, 0, 0], [15425, 0, 0, 0, 0, 0, ONE, 0]),
    ];
    let cases: Vec<(Change, Pixel)> =
        changes.iter().flat_map(|&change| hashed(64 * 64).map(move |pixel| (change, pixel))).collect();
    let out = through(&cases);
    for (change, out) in out.chunks_exact(64 * 64).enumerate() {
        let of = &cases[change * 64 * 64..][..64 * 64];
        let touched = of.iter().zip(out).filter(|((_, was), is)| was != *is).count();
        assert!(touched > 200, "LIVENESS — change {change} touches {touched} pixels");
    }
    let bytes: Vec<u8> = out.iter().flatten().flat_map(|&channel| (channel as u16).to_le_bytes()).collect();
    assert_pinned("effects/colour-change", &bytes);
}
