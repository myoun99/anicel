//! The colour change on a real GPU, checked against what is worked out by
//! hand from change.wgsl's head and against the ledger — never against a
//! CPU copy of the formula (`kernels/mod.rs` has why; the one the app's
//! eyedropper keeps is held against this kernel on the app's side). The
//! changes are the app's to make; these are made to put one question each.

use std::sync::OnceLock;

use super::tests::run_cases;
use super::{CHANGE_WGSL, CHANGE_WORDS, change_words};
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::tests::mix;
use crate::kernels::shared::{ISQRT_WGSL, LUMA_WGSL, pipeline};
use crate::testing::{assert_pinned, first_engine};

type Change = [u32; CHANGE_WORDS];
type Pixel = [u32; 4];

const ONE: u32 = 0x10000;
const SEXTANT: u32 = 0x10000;
const FULL: u32 = 65535;

const BY_RGB: u32 = 0;
const BY_HUE: u32 = 1;
const BY_CHROMA: u32 = 2;
const BY_THREE: u32 = 3;
const INVERTED: u32 = 1 << 2;
const SHOWS_THE_CHOICE: u32 = 1 << 3;
const SETS: [u32; 3] = [1 << 4, 1 << 5, 1 << 6];
const MOVES_AS_CHOSEN: u32 = 1 << 7;
const TO_ITS_GREY: u32 = 1 << 8;

const RED: Pixel = [FULL, 0, 0, 300];

/// The change's cases, compiled once for the whole test process.
fn compiled() -> &'static wgpu::ComputePipeline {
    static PIPELINE: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    PIPELINE.get_or_init(|| {
        let sources = [ISQRT_WGSL, BLEND_WGSL, LUMA_WGSL, CHANGE_WGSL, include_str!("change_cases.wgsl")];
        pipeline(first_engine(), &sources, "run_changes")
    })
}

/// Each pixel through its change on the GPU, and the pixels that came out.
fn through(cases: &[(Change, Pixel)]) -> Vec<Pixel> {
    let words: Vec<u32> = cases
        .iter()
        .flat_map(|&(change, [r, g, b, a])| {
            let change = change_words(change).expect("a change in range");
            change.into_iter().chain([r | (g << 16), b | (a << 16)])
        })
        .collect();
    run_cases(compiled(), &[0], &words, cases.len() * 2)
        .chunks_exact(2)
        .map(|pair| [pair[0] & 0xffff, pair[0] >> 16, pair[1] & 0xffff, pair[1] >> 16])
        .collect()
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

/// Red named — hue 0, half as light as white, all the saturation there is
/// — with the choice `how`, its reaches, and what is made.
fn from_red(how: u32, reach: [u32; 4], made: [i32; 3]) -> Change {
    let [a, b, c, d] = reach;
    let [hue, light, saturation] = made.map(|word| word as u32);
    [how, 0x0000ff, 0, FULL, ONE, a, b, c, d, hue, light, saturation]
}

/// Every colour chosen whole, moved by `made`.
fn moved(made: [i32; 3]) -> Change {
    from_red(BY_RGB, [u32::MAX, 0, 0, 0], made)
}

#[test]
fn a_hue_turns_by_sextants_and_a_grey_has_reds() {
    let turn = |sextants: i32| moved([sextants * SEXTANT as i32, 0, 0]);
    assert_eq!(one(turn(2), RED), [0, FULL, 0, 300]);
    assert_eq!(one(turn(-2), RED), [0, 0, FULL, 300]);
    assert_eq!(one(turn(1), RED), [FULL, FULL, 0, 300]);
    let grey = [30000, 30000, 30000, 9];
    assert_eq!(one(turn(2), grey), grey, "a grey has no hue to turn");
    // Saturated, it is red at its lightness: 60000 of 131070, all of the
    // 60000 there is room for to one side of it.
    assert_eq!(one(moved([0, 0, ONE as i32]), grey), [60000, 0, 0, 9]);
}

/// (51, 102, 153): 210° at a lightness of 52428, half as strong as there
/// is room for. Half of white lighter leaves room for 13107, half of it
/// 6554 — its red 55705 up to its blue 62259, green half way.
#[test]
fn a_lightness_moved_keeps_the_hue_and_the_share_of_strength() {
    let slate = [51 * 257, 102 * 257, 153 * 257, FULL];
    assert_eq!(one(moved([0, 0, 0]), slate), slate);
    assert_eq!(one(moved([0, 65535, 0]), slate), [55705, 58982, 62259, FULL]);
    assert_eq!(one(moved([0, 131070, 0]), slate), [FULL; 4], "no further than white");
    assert_eq!(one(moved([0, -131070, 0]), slate), [0, 0, 0, FULL], "nor than black");
    assert_eq!(one(moved([0, 0, -(ONE as i32)]), slate), [26214, 26214, 26214, FULL]);
}

/// Every hue a sixth apart and half way between comes back as it was, and
/// so does a hashed picture, moved by nothing.
#[test]
fn moved_by_nothing_every_colour_is_as_it_was() {
    let around = [
        [FULL, 0, 0, 1], [FULL, 32768, 0, 2], [FULL, FULL, 0, 3], [32768, FULL, 0, 4],
        [0, FULL, 0, 5], [0, FULL, 32768, 6], [0, FULL, FULL, 7], [0, 32768, FULL, 8],
        [0, 0, FULL, 9], [32768, 0, FULL, 10], [FULL, 0, FULL, 11], [FULL, 0, 32768, 12],
        [0, 0, 0, 0], [FULL; 4],
    ];
    let bytes = (0..4096).map(|at| mix(at ^ 0x3c6e_f372)).map(|word| {
        [word & 0xff, (word >> 8) & 0xff, (word >> 16) & 0xff, word >> 24].map(|byte| byte * 257)
    });
    let cases: Vec<(Change, Pixel)> = around.into_iter().chain(bytes).map(|pixel| (moved([0; 3]), pixel)).collect();
    for ((_, pixel), out) in cases.iter().zip(through(&cases)) {
        // A channel worked back from its hue is within one of 65535.
        assert!(pixel.iter().zip(out).all(|(&was, is)| was.abs_diff(is) <= 1), "{pixel:?} came out {out:?}");
    }
}

/// Named red, and pixels ten bytes and nine off it in green: 25600 of
/// 1/256 of a byte squared, and 20736.
#[test]
fn a_choice_by_channels_is_all_within_its_tolerance_and_fades_by_squares() {
    let off = |g: u32, b: u32| [FULL, g * 257, b * 257, 40];
    let cut = from_red(BY_RGB, [25600, 0, 0, 0], [0; 3]);
    let pixels = [RED, off(9, 0), off(10, 0), off(9, 5)];
    assert_eq!(chosen(cut, &pixels), [FULL, FULL, 0, 0]);
    // 10² + 5² + 5² is half way through a fade as wide as the tolerance,
    // and 20² + 0² past its end.
    let fades = from_red(BY_RGB, [25600, 25600, 0, 0], [0; 3]);
    let pixels = [off(10, 0), [FULL - 5 * 257, 10 * 257, 5 * 257, 40], off(20, 0), off(14, 0)];
    assert_eq!(chosen(fades, &pixels), [FULL, 32768, 0, 65536 - 62915]);
    let mut turned = fades;
    turned[0] |= INVERTED;
    assert_eq!(chosen(turned, &pixels), [0, 32768, FULL, 62915]);
    assert_eq!(chosen(from_red(BY_RGB, [0; 4], [0; 3]), &[RED]), [0], "no tolerance, no fade: nothing");
}

/// A quarter of a sextant either way of red, over the turn's seam: 4096²
/// at the scale a hue's square is held at.
#[test]
fn a_choice_by_hue_goes_the_shorter_way_round() {
    let quarters = [[FULL, 16384, 0, 1], [FULL, 0, 16384, 2], [FULL, 32768, 32768, 3], [0, FULL, FULL, 4]];
    let within = from_red(BY_HUE, [4096 * 4096 + 1, 0, 0, 0], [0; 3]);
    assert_eq!(chosen(within, &quarters), [FULL, FULL, FULL, 0]);
    let short = from_red(BY_HUE, [4096 * 4096, 0, 0, 0], [0; 3]);
    assert_eq!(chosen(short, &quarters), [0, 0, FULL, 0]);
    // Cyan is half a turn off, 49152² there, the furthest a hue may be.
    let past_all = from_red(BY_HUE, [49152 * 49152 + 1, 0, 0, 0], [0; 3]);
    assert_eq!(chosen(past_all, &quarters), [FULL; 4]);
}

/// Red's I and Q are 127 and 51, a grey's 0 and 0, whatever its lightness:
/// 18730 apart, squared (🔬After Effects' own number, 2026-12-22).
#[test]
fn a_choice_by_chroma_asks_no_lightness() {
    let greys = [[0, 0, 0, 1], [128 * 257, 128 * 257, 128 * 257, 2], [FULL, FULL, FULL, 3]];
    let to = |reach| from_red(BY_CHROMA, [reach, 0, 0, 0], [0; 3]);
    assert_eq!(chosen(to(18730), &greys), [0; 3]);
    assert_eq!(chosen(to(18731), &greys), [FULL; 3]);
    assert_eq!(chosen(to(1), &[RED, [FULL, 257, 0, 1], [FULL, 4 * 257, 0, 1]]), [FULL, FULL, 0]);
}

/// A hue, a lightness and a saturation off by a share each of what they
/// may be: the shares add up, and past one nothing is chosen.
#[test]
fn a_choice_by_three_adds_up_its_shares() {
    let reach = [SEXTANT, 4 * SEXTANT, 4 * SEXTANT, ONE];
    // Hue a quarter of a sextant; and a half as dark: 32767 of 262144, both
    // taken down by eight — 4095 of 32768.
    let orange = [FULL, 16384, 0, 1];
    let dark = [32768, 0, 0, 2];
    let pixels = [RED, orange, dark, [FULL, FULL, 0, 3], [FULL, FULL - 257, 0, 3]];
    let by_three = from_red(BY_THREE, reach, [0; 3]);
    assert_eq!(chosen(by_three, &pixels), [FULL, 49152, 65536 - 8190, 0, 258]);
    // Fading over the last half, a quarter off is whole and three quarters
    // are half.
    let half = from_red(BY_THREE, [SEXTANT, reach[1], reach[2], ONE / 2], [0; 3]);
    assert_eq!(chosen(half, &[orange, [FULL, 49152, 0, 1]]), [FULL, 32768]);
    for axis in 0..3 {
        let mut none = by_three;
        none[5 + axis] = 0;
        assert_eq!(chosen(none, &[RED]), [0], "a tolerance of nothing chooses nothing");
    }
}

#[test]
fn what_is_set_is_set_and_the_rest_kept() {
    let dark = [32768, 0, 0, 7];
    // Blue's hue, white's lightness halved again, half its strength.
    let made = [4 * SEXTANT as i32, 98302, 32768];
    let set = |sets: u32| from_red(BY_RGB | sets, [u32::MAX, 0, 0, 0], if sets & SETS[1] == 0 { [made[0], 0, 0] } else { made });
    assert_eq!(one(set(SETS[0]), dark), [0, 0, 32768, 7]);
    // 98302 leaves room for 32768; half of it is 16384.
    assert_eq!(one(set(SETS[0] | SETS[1] | SETS[2]), dark), [40959, 40959, 57343, 7]);
}

/// Half chosen, a turn of two sextants is laid half over red; moved as far
/// as chosen it is one sextant, half laid.
#[test]
fn a_part_chosen_mixes_and_may_move_as_far_as_chosen() {
    let half = |how| {
        let mut change = from_red(BY_RGB | how, [25600, 25600, 0, 0], [2 * SEXTANT as i32, 0, 0]);
        // Named so that red is half way through the fade.
        change[1] = (255 - 10) | (5 << 8) | (5 << 16);
        change
    };
    assert_eq!(one(half(0), RED), [32767, 32768, 0, 300]);
    assert_eq!(one(half(MOVES_AS_CHOSEN), RED), [FULL, 32768, 0, 300]);
}

/// (204, 102, 51) is as bright as 32558: 0.299 of 52428, 0.587 of 26214
/// and 0.114 of 13107. Half the way there each channel goes half of what
/// it is off, 19870, 6344 and 19451; half chosen, half of that again.
#[test]
fn toward_its_grey_a_colour_keeps_how_bright_it_is() {
    let brown = [204 * 257, 102 * 257, 51 * 257, 300];
    let greyed = |share: u32| from_red(BY_RGB | TO_ITS_GREY, [u32::MAX, 0, 0, 0], [share as i32, 0, 0]);
    assert_eq!(one(greyed(ONE), brown), [32558, 32558, 32558, 300]);
    assert_eq!(one(greyed(ONE / 2), brown), [42493, 29386, 22833, 300]);
    assert_eq!(one(greyed(0), brown), brown);
    // Named ten bytes less red and five more of the others: half way
    // through a fade as wide as the tolerance.
    let mut half = from_red(BY_RGB | TO_ITS_GREY, [25600, 25600, 0, 0], [ONE as i32 / 2, 0, 0]);
    half[1] = (204 - 10) | (107 << 8) | (56 << 16);
    assert_eq!(one(half, brown), [47460, 27800, 17970, 300]);
}

#[test]
fn a_change_is_its_words_in_range_and_nothing_past_it() {
    let good = moved([-(3 * SEXTANT as i32), -131070, -(ONE as i32)]);
    assert_eq!(change_words(good), Some(good));
    let past = [
        (0, 1 << 9), (1, 1 << 24), (2, 6 * SEXTANT), (3, 131071), (4, ONE + 1),
        (9, 3 * SEXTANT + 1), (10, 131071), (11, ONE + 1),
        (9, (-(3 * SEXTANT as i32) - 1) as u32), (10, -131071i32 as u32), (11, (-(ONE as i32) - 1) as u32),
    ];
    for (at, word) in past {
        let mut change = good;
        change[at] = word;
        assert_eq!(change_words(change), None, "word {at} of {word}");
    }
    for (axis, most) in [(0, 6 * SEXTANT - 1), (1, 131070), (2, ONE)] {
        let mut set = good;
        set[0] = SETS[axis];
        set[9 + axis] = most;
        assert_eq!(change_words(set), Some(set), "set to the most there is");
        set[9 + axis] = most + 1;
        assert_eq!(change_words(set), None, "and past it");
    }
    let mut greyed = moved([ONE as i32, 0, 0]);
    greyed[0] = TO_ITS_GREY;
    assert_eq!(change_words(greyed), Some(greyed), "all the way to its grey");
    for past in [ONE + 1, -1i32 as u32] {
        greyed[9] = past;
        assert_eq!(change_words(greyed), None, "and no share of a way");
    }
}

/// Changes with no exact sums — a turn by channels, by hue and by chroma,
/// each fading, one turned over; a colour set and a colour moved toward
/// another; last, all but one hue taken toward its grey — over a hashed
/// picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_changes() {
    // (204, 77, 51): 10°, 65535 light, 0.6 strong.
    let named = [0x33_4dcc, 11139, 65535, 39322];
    let change = |how: u32, reach: [u32; 4], made: [i32; 3]| -> Change {
        let mut words = [0; CHANGE_WORDS];
        words[0] = how;
        words[1..5].copy_from_slice(&named);
        words[5..9].copy_from_slice(&reach);
        words[9..].copy_from_slice(&made.map(|word| word as u32));
        words
    };
    let changes = [
        change(BY_RGB, [1132462, 16777216, 0, 0], [98304, -31234, 9111]),
        change(BY_HUE, [217432719, 1407440000, 0, 0], [-77777, 23456, -20011]),
        change(BY_CHROMA | INVERTED, [2917, 26542, 0, 0], [140001, 1, 39999]),
        change(BY_THREE | SETS[0] | SETS[2], [58982, 1048560, 524288, 32768], [240299, 0, 51234]),
        change(BY_THREE | MOVES_AS_CHOSEN, [98304, 2097120, 1048576, 65536], [-164056, 12345, 5555]),
        change(BY_CHROMA | SHOWS_THE_CHOICE, [8101, 53083, 0, 0], [0, 0, 0]),
        change(BY_HUE | INVERTED | TO_ITS_GREY, [217432719, 1407440000, 0, 0], [50111, 0, 0]),
    ];
    let cases: Vec<(Change, Pixel)> = changes
        .iter()
        .flat_map(|&change| (0..64 * 64).map(move |at| {
            let (low, high) = (mix(at ^ 0x510e_527f), mix(at ^ 0x9b05_688c));
            (change, [low & 0xffff, low >> 16, high & 0xffff, high >> 16])
        }))
        .collect();
    let out = through(&cases);
    for (change, out) in out.chunks_exact(64 * 64).enumerate() {
        let of = &cases[change * 64 * 64..][..64 * 64];
        let touched = of.iter().zip(out).filter(|((_, was), is)| was != *is).count();
        assert!(touched > 200, "LIVENESS — change {change} touches {touched} pixels");
    }
    let bytes: Vec<u8> = out.iter().flatten().flat_map(|&channel| (channel as u16).to_le_bytes()).collect();
    let (changed, left) = bytes.split_at(6 * 64 * 64 * 8);
    assert_pinned("effects/colour-change", changed);
    assert_pinned("effects/colour-left", left);
}
