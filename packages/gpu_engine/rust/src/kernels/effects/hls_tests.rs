//! The change in HLS on a real GPU, checked against what is worked out by
//! hand from hls.wgsl's head and against the ledger — never against a CPU
//! copy of the formula (`kernels/mod.rs` has why; the one the app's
//! eyedropper keeps is held against this kernel on the app's side). The
//! changes are the app's to make; these are made to put one question each.

use std::sync::OnceLock;

use super::tests::{Pixel, hashed, law, pinned, through_law};
use super::{HEXCONE_WGSL, HLS_WGSL, HLS_WORDS, hls_words};

use crate::testing::assert_pinned;

type Change = [u32; HLS_WORDS];

const ONE: i32 = 1 << 16;
const SEXTANT: i32 = 1 << 16;
const FULL: u32 = 65535;

const HUE_OVER: u32 = 1;
const LIGHT_OVER: u32 = 2;
const CHROMA_OVER: u32 = 4;

/// Red's, as light as 50000 of 131070, its channels 30000 apart.
const BRICK: Pixel = [40000, 10000, 10000, 300];

/// Each pixel through its change on the GPU, and the pixels that came out.
fn through(cases: &[(Change, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law = LAW.get_or_init(|| law("hls_16(pixel)", HLS_WORDS, &[HEXCONE_WGSL, HLS_WGSL]));
    let held = |&(change, pixel): &(Change, Pixel)| (hls_words(change).expect("a change in range"), pixel);
    through_law(law, &cases.iter().map(held).collect::<Vec<_>>())
}

fn one(change: Change, pixel: Pixel) -> Pixel {
    through(&[(change, pixel)])[0]
}

fn over(does: u32) -> Change {
    [does, 0, 0, 0, ONE as u32]
}

fn moved([turn, light, chroma]: [i32; 3]) -> Change {
    [0, turn as u32, light as u32, chroma as u32, ONE as u32]
}


#[test]
fn a_colour_nothing_is_done_to_is_itself() {
    let cases: Vec<_> = hashed(1 << 14).map(|pixel| (moved([0, 0, 0]), pixel)).collect();
    for ((_, was), is) in cases.iter().zip(through(&cases)) {
        assert_eq!(is, *was);
    }
}

/// An orange, half a sextant past red, lies as far before cyan's green side
/// — 150° for 30° —, and a red as light as it is dark is a cyan: what lies
/// the other way round from red. A grey, red's hue, has none to turn.
#[test]
fn a_hue_turned_over_lies_as_far_the_other_way_round_from_red() {
    assert_eq!(one(over(HUE_OVER), [60000, 40000, 20000, 300]), [20000, 60000, 40000, 300]);
    assert_eq!(one(over(HUE_OVER), BRICK), [10000, 40000, 40000, 300]);
    assert_eq!(one(over(HUE_OVER), [20000, 40000, 60000, 7]), [60000, 20000, 40000, 7], "210 degrees for 330");
    assert_eq!(one(over(HUE_OVER), [777, 777, 777, 7]), [777, 777, 777, 7]);
}

/// 131070 less 50000 is 81070, the channels as far apart as they were.
#[test]
fn a_lightness_turned_over_is_what_was_left_to_white() {
    assert_eq!(one(over(LIGHT_OVER), BRICK), [55535, 25535, 25535, 300]);
    assert_eq!(one(over(LIGHT_OVER), [777, 777, 777, 7]), [64758, 64758, 64758, 7]);
}

/// 65535 less 30000 is 35535, half of it to either side of 25000 — but no
/// more than a lightness has room for: a dark grey is red, its darkest
/// channel black, and white has none.
#[test]
fn channels_turned_over_lie_as_far_apart_as_they_lay_together() {
    assert_eq!(one(over(CHROMA_OVER), BRICK), [42768, 7233, 7233, 300]);
    assert_eq!(one(over(CHROMA_OVER), [10000, 10000, 10000, 7]), [20000, 0, 0, 7]);
    assert_eq!(one(over(CHROMA_OVER), [FULL, FULL, FULL, 7]), [FULL, FULL, FULL, 7]);
    assert_eq!(one(over(LIGHT_OVER | CHROMA_OVER), [45535, 45535, 45535, 7]), [40000, 0, 0, 7]);
}

#[test]
fn a_hue_is_turned_either_way() {
    assert_eq!(one(moved([2 * SEXTANT, 0, 0]), BRICK), [10000, 40000, 10000, 300]);
    assert_eq!(one(moved([-2 * SEXTANT, 0, 0]), BRICK), [10000, 10000, 40000, 300]);
}

/// Half of 25535 and of 55535 on to white, half of 40000 and of 10000 off
/// to black, a half up each.
#[test]
fn a_colour_goes_a_part_of_its_way_to_white_or_to_black() {
    assert_eq!(one(moved([0, ONE / 2, 0]), BRICK), [52768, 37768, 37768, 300]);
    assert_eq!(one(moved([0, -ONE / 2, 0]), BRICK), [20000, 5000, 5000, 300]);
    assert_eq!(one(moved([0, ONE, 0]), BRICK), [FULL, FULL, FULL, 300]);
    assert_eq!(one(moved([0, -ONE, 0]), BRICK), [0, 0, 0, 300]);
}

/// 30000 apart, there is room for 50000 at this lightness: half of the
/// 20000 left makes 40000, and half of the way together 15000.
#[test]
fn channels_go_a_part_of_their_way_apart_or_together_and_a_grey_s_stay() {
    assert_eq!(one(moved([0, 0, ONE / 2]), BRICK), [45000, 5000, 5000, 300]);
    assert_eq!(one(moved([0, 0, -ONE / 2]), BRICK), [32500, 17500, 17500, 300]);
    assert_eq!(one(moved([0, 0, -ONE]), BRICK), [25000, 25000, 25000, 300]);
    assert_eq!(one(moved([0, 0, ONE]), [10000, 10000, 10000, 7]), [10000, 10000, 10000, 7]);
    // Lightened first: at 90536 there is room for 40534, and 15000 is there.
    assert_eq!(one(moved([0, ONE / 2, ONE]), BRICK), [FULL, 25001, 25001, 300]);
}

#[test]
fn a_part_of_it_is_laid_over_what_was() {
    let mut half = over(LIGHT_OVER);
    half[4] = ONE as u32 / 2;
    assert_eq!(one(half, BRICK), [47768, 17768, 17768, 300]);
    half[4] = 0;
    assert_eq!(one(half, BRICK), BRICK);
}

#[test]
fn a_change_is_its_words_in_range_and_nothing_past_it() {
    let good = [7, (-3 * SEXTANT) as u32, (-ONE) as u32, (-ONE) as u32, ONE as u32];
    assert_eq!(hls_words(good), Some(good));
    let past = [
        (0, 8), (1, (3 * SEXTANT + 1) as u32), (1, (-3 * SEXTANT - 1) as u32), (2, (ONE + 1) as u32),
        (2, (-ONE - 1) as u32), (3, (ONE + 1) as u32), (3, (-ONE - 1) as u32), (4, (ONE + 1) as u32),
    ];
    for (at, word) in past {
        let mut change = good;
        change[at] = word;
        assert_eq!(hls_words(change), None, "word {at} of {word}");
    }
}

/// Changes with no exact sums over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_changes_in_hls() {
    let changes: [Change; 5] = [
        [7, 0, 0, 0, 50001],
        [5, 0, 0, 0, 65536],
        [0, 77777, 12345, 23456, 65536],
        [0, -164056i32 as u32, -20011i32 as u32, -31234i32 as u32, 65536],
        [0, 9111, -4321i32 as u32, 50111, 40000],
    ];
    assert_pinned("effects/hls-change", &pinned(&changes, through));
}
