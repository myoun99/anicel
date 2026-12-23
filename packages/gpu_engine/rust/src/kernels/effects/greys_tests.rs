//! A grey by what colour it is on a real GPU, checked against what is
//! worked out by hand from greys.wgsl's head and against the ledger — never
//! against a CPU copy of the formula (`kernels/mod.rs` has why; the one the
//! app's eyedropper keeps is held against this kernel on the app's side).

use std::sync::OnceLock;

use super::tests::{Pixel, law, pinned, through_law};
use super::{GREYS_WGSL, GREYS_WORDS, HEXCONE_WGSL, greys_words};

use crate::testing::assert_pinned;

type Greys = [u32; GREYS_WORDS];

const ONE: i32 = 1 << 16;
const FULL: u32 = 65535;
const TINTED: u32 = 1 << 24;

/// Each pixel through its greys on the GPU, and the pixels that came out.
fn through(cases: &[(Greys, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law = LAW.get_or_init(|| law("greys_16(pixel)", GREYS_WORDS, &[HEXCONE_WGSL, GREYS_WGSL]));
    let held = |&(greys, pixel): &(Greys, Pixel)| (greys_words(greys).expect("greys in range"), pixel);
    through_law(law, &cases.iter().map(held).collect::<Vec<_>>())
}

/// What `shares` of reds, yellows, greens, cyans, blues and magentas make
/// of `colour`, laid in no hue.
fn grey([r, y, g, c, b, m]: [i32; 6], [red, green, blue]: [u32; 3]) -> u32 {
    let words = [r as u32, y as u32, g as u32, c as u32, b as u32, m as u32, 0];
    let [r, g, b, a] = through(&[(words, [red, green, blue, 300])])[0];
    assert!(r == g && g == b && a == 300, "a grey, its alpha as it was");
    r
}

/// Six shares, no two alike: a half, a quarter, half of it taken away, one
/// and a half, three and a quarter taken away.
const EACH: [i32; 6] = [ONE / 2, ONE / 4, -ONE / 2, ONE * 3 / 2, 3 * ONE, -ONE / 4];

/// Over its lowest channel's 20000 lie 20000 its two highest share — an
/// orange's a yellow — and 20000 its highest has alone — a red.
#[test]
fn a_grey_is_the_lowest_channel_and_so_much_of_the_two_colours_it_is_of() {
    assert_eq!(grey(EACH, [60000, 40000, 20000]), 20000 + 5000 + 10000);
    assert_eq!(grey(EACH, [40000, 60000, 20000]), 20000 + 5000 - 10000);
    assert_eq!(grey(EACH, [20000, 60000, 40000]), 20000 + 30000 - 10000);
    assert_eq!(grey(EACH, [60000, 20000, 40000]), 20000 - 5000 + 10000);
    assert_eq!(grey(EACH, [21000, 20000, 22000]), 20000 - 250 + 3000);
    assert_eq!(grey(EACH, [20000, 21000, 22000]), 20000 + 1500 + 3000);
    assert_eq!(grey(EACH, [30000, 30000, 30000]), 30000, "a grey itself");
}

#[test]
fn a_grey_past_an_end_is_cut_there() {
    assert_eq!(grey(EACH, [0, 0, 30000]), FULL);
    assert_eq!(grey([-2 * ONE, 0, 0, 0, 0, 0], [60000, 20000, 20000]), 0);
}

/// Red is as bright as 0.3 of white, 19661 of 65536: so bright it is whole,
/// darker its green and blue have none to lose, brighter they rise.
#[test]
fn a_tint_is_its_hue_as_bright_as_the_grey() {
    let red = |level| through(&[([0, 0, 0, 0, 0, 0, TINTED | 0xff], [level, level, level, 300])])[0];
    assert_eq!(red(19661), [FULL, 0, 0, 300]);
    assert_eq!(red(0), [0, 0, 0, 300]);
    assert_eq!(red(FULL), [FULL, FULL, FULL, 300]);
    let [r, g, b, _] = red(10000);
    assert!(r > 30000 && g == 0 && b == 0, "{r} {g} {b}");
    let [r, g, b, _] = red(40000);
    assert!(r == FULL && g > 20000 && g == b, "{r} {g} {b}");
}

#[test]
fn a_grey_is_of_no_more_than_three_times_a_colour() {
    let good: Greys = [3 << 16, (-3 * ONE) as u32, 0, 0, 0, 0, TINTED | 0xff_ffff];
    assert_eq!(greys_words(good), Some(good));
    for (at, past) in [(0, (3 << 16) + 1), (5, (-3 * ONE - 1) as u32), (6, 1), (6, 2 * TINTED)] {
        let mut words = good;
        words[at] = past;
        assert_eq!(greys_words(words), None, "word {at}");
    }
}

/// Greys over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_greys() {
    let [r, y, g, c, b, m] = EACH.map(|share| share as u32);
    let greys: [Greys; 2] = [[r, y, g, c, b, m, 0], [m, b, c, g, y, r, TINTED | 0xb3_d3e1]];
    assert_pinned("effects/greys", &pinned(&greys, through));
}
