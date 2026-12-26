//! The shift of channels on a real GPU, checked against what is worked out
//! by hand from shift.wgsl's head — never against a CPU copy of the formula
//! (`kernels/mod.rs` has why; the one the app's eyedropper keeps is held
//! against this kernel on the app's side).

use std::sync::OnceLock;

use super::tests::{Pixel, law, pinned, through_law};
use super::{CHANNEL_WGSL, HEXCONE_WGSL, SHIFT_WGSL, shift_words};
use crate::kernels::shared::LUMA_WGSL;
use crate::testing::assert_pinned;

/// Where the alpha, the red, the green and the blue are each taken from,
/// then whether a clear pixel shows.
type Shift = [u32; 5];

const FULL: u32 = 65535;

const ALPHA: u32 = 0;
const RED: u32 = 1;
const GREEN: u32 = 2;
const BLUE: u32 = 3;
const LUMINANCE: u32 = 4;
const HUE: u32 = 5;
const LIGHTNESS: u32 = 6;
const SATURATION: u32 = 7;
const FULL_ON: u32 = 8;
const FULL_OFF: u32 = 9;

/// Each pixel through its shift on the GPU, and the pixels that came out.
fn through(cases: &[(Shift, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let kernels = [LUMA_WGSL, HEXCONE_WGSL, CHANNEL_WGSL, SHIFT_WGSL];
    let law = LAW.get_or_init(|| law("shift_16(pixel, law_word(4u) == 1u)", 5, &kernels));
    through_law(law, cases)
}

fn one([alpha, red, green, blue]: [u32; 4], pixel: Pixel) -> Pixel {
    through(&[([alpha, red, green, blue, 0], pixel)])[0]
}

#[test]
fn each_channel_is_the_one_it_is_taken_from() {
    let pixel = [40000, 10000, 20000, 300];
    assert_eq!(one([ALPHA, RED, GREEN, BLUE], pixel), pixel);
    assert_eq!(one([GREEN, BLUE, ALPHA, RED], pixel), [20000, 300, 40000, 10000]);
    assert_eq!(one([ALPHA, FULL_ON, FULL_OFF, BLUE], pixel), [FULL, 0, 20000, 300]);
}

/// 40000, 10000 and 10000 are as bright as 16378, as light as 25000, and
/// 30000 apart of the 50000 they could be: 39321 of 65535. A green's hue
/// is a third of the way round, and red's from the blue side all but all.
/// Black and white lie apart by none of none, and red by all it can.
#[test]
fn a_channel_may_be_what_the_colour_is_as_a_whole() {
    let brick = [40000, 10000, 10000, 300];
    assert_eq!(one([ALPHA, LUMINANCE, LIGHTNESS, SATURATION], brick), [16378, 25000, 39321, 300]);
    let strong = |r, g, b| one([ALPHA, SATURATION, GREEN, BLUE], [r, g, b, 300])[0];
    assert_eq!([strong(0, 0, 0), strong(FULL, FULL, FULL), strong(FULL, 0, 0)], [0, 0, FULL]);
    assert_eq!(one([HUE, RED, GREEN, BLUE], brick)[3], 0);
    assert_eq!(one([HUE, RED, GREEN, BLUE], [10000, 40000, 10000, 300])[3], 21845);
    assert_eq!(one([HUE, RED, GREEN, BLUE], [FULL, 0, 1, 300])[3], FULL);
}

#[test]
fn a_clear_pixel_is_black_and_shows_where_it_may() {
    let on = [FULL_ON, FULL_ON, GREEN, LUMINANCE];
    let clear = [500, 600, 700, 0];
    let shown = |shows| [on[0], on[1], on[2], on[3], shows];
    let got = through(&[(shown(1), clear), (shown(0), clear), (shown(0), [500, 600, 700, 1])]);
    assert_eq!(got, [[FULL, 0, 0, FULL], [0; 4], [FULL, 600, 586, FULL]]);
}

#[test]
fn a_shift_takes_each_from_one_there_is() {
    let good = [9, 0, 8, 3, u32::MAX, 7, 100, 200];
    assert_eq!(shift_words(good), Some(good));
    for at in 0..4 {
        let mut past = good;
        past[at] = 10;
        assert_eq!(shift_words(past), None, "word {at}");
    }
}

/// Shifts over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_shifts() {
    let shifts: [Shift; 2] = [[ALPHA, LUMINANCE, HUE, LIGHTNESS, 1], [SATURATION, BLUE, ALPHA, RED, 1]];
    assert_pinned("effects/channel-shift", &pinned(&shifts, through));
}
