//! A grey by what colour it is on a real GPU, checked against what is
//! worked out by hand from greys.wgsl's head and against the ledger — never
//! against a CPU copy of the kernel (`kernels/mod.rs` has why; the one the
//! app's eyedropper keeps is held against this kernel on the app's side).

use std::sync::OnceLock;

use super::change_tests::oklab_table;
use super::tests::{Pixel, law, pinned, through_table};
use super::{GREYS_WGSL, GREYS_WORDS, LINEAR_WGSL, OKLAB_WGSL, SIXTHS_WGSL, greys_words};

use crate::testing::assert_pinned;

type Greys = [u32; GREYS_WORDS];

const FULL: u32 = 65535;

/// The six as a screen has them, and how light each lies, 2^16 at one.
const SIX: [([u32; 3], f64); 6] = [
    ([FULL, 0, 0], 0.62796),
    ([FULL, FULL, 0], 0.96798),
    ([0, FULL, 0], 0.86644),
    ([0, FULL, FULL], 0.90540),
    ([0, 0, FULL], 0.45201),
    ([FULL, 0, FULL], 0.70167),
];

/// Where they lie, how red and how yellow.
const LIES: [[f64; 2]; 6] = [
    [0.22486, 0.12585], [-0.07137, 0.19857], [-0.23389, 0.17950], [-0.14944, -0.03940], [-0.03246, -0.31153],
    [0.27457, -0.16916],
];

/// The words that make each of the six as many times as light as it is as
/// `times` says, the grey laid in `tint`.
fn greys(times: [f64; 6], tint: [f64; 2]) -> Greys {
    let mut words = [0; GREYS_WORDS];
    for at in 0..6 {
        let next = (at + 1) % 6;
        let [more, then] = [at, next].map(|of| SIX[of].1 * (times[of] - 1.0));
        let ([x, y], [to_x, to_y]) = (LIES[at], LIES[next]);
        let turned = x * to_y - y * to_x;
        let own = [(more * to_y - then * y) / turned, (then * x - more * to_x) / turned];
        for (word, by) in words[2 * at..].iter_mut().zip(own) {
            *word = (by * 16384.0).round() as i32 as u32;
        }
    }
    for (word, by) in words[12..].iter_mut().zip(tint) {
        *word = (by * 65536.0).round() as i32 as u32;
    }
    words
}

/// Each pixel through its greys on the GPU, and the pixels that came out.
fn through(cases: &[(Greys, Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law =
        LAW.get_or_init(|| law("greys_16(pixel)", GREYS_WORDS, &[LINEAR_WGSL, OKLAB_WGSL, SIXTHS_WGSL, GREYS_WGSL]));
    for (greys, _) in cases {
        assert!(greys_words(named(greys)).is_some(), "greys in range");
    }
    through_table(law, &oklab_table(), cases)
}

fn named(greys: &Greys) -> [u32; super::GREYS_NAMED] {
    [&greys[..], &oklab_table()[..]].concat().try_into().expect("as many as the law takes")
}

/// What `greys` make of `colour`: a grey, its alpha as it was.
fn grey(greys: Greys, [red, green, blue]: [u32; 3]) -> u32 {
    let [r, g, b, a] = through(&[(greys, [red, green, blue, 300])])[0];
    assert!(r.abs_diff(g) <= 1 && g.abs_diff(b) <= 1 && a == 300, "{r} {g} {b} {a}");
    g
}

/// Six times, no two alike.
const EACH: [f64; 6] = [0.5, 0.25, 0.75, 0.9, 1.5, 0.4];

/// What shows a grey as light as this, 65535 at one: sRGB's of its cube.
fn shown(light: f64) -> f64 {
    let light = light * light * light;
    65535.0 * if light <= 0.0031308 { light * 12.92 } else { 1.055 * libm::pow(light, 1.0 / 2.4) - 0.055 }
}

/// Each of the six is made as light as it is asked, a shade of one as many
/// times as light as itself, and a grey what it is.
#[test]
fn each_of_the_six_is_as_light_as_it_is_asked_and_a_shade_of_it_too() {
    for (((colour, light), times), at) in SIX.into_iter().zip(EACH).zip(0..) {
        let is = f64::from(grey(greys(EACH, [0.0; 2]), colour));
        assert!((is - shown(light * times)).abs() < 25.0, "{at}: {is}, not {}", shown(light * times));
        // 32896 is 0.21586 of the light, and 0.59986 as light.
        let is = f64::from(grey(greys(EACH, [0.0; 2]), colour.map(|channel| channel.min(32896))));
        let dark = shown(light * times * 0.59986);
        assert!((is - dark).abs() < 25.0, "{at}, darker: {is}, not {dark}");
    }
    for level in [0, 777, 30000, FULL] {
        assert!(grey(greys(EACH, [0.0; 2]), [level; 3]).abs_diff(level) <= 1, "{level} itself");
    }
}

/// Round the six by 255 colours from each to the next, no two beside each
/// other come out farther apart than 1200 of 65535.
#[test]
fn nothing_jumps_on_the_way_round() {
    let round: Vec<[u32; 3]> = (0..6)
        .flat_map(|at| {
            let (from, to) = (SIX[at].0, SIX[(at + 1) % 6].0);
            (0..255).map(move |on| std::array::from_fn(|c| (from[c] * (255 - on) + to[c] * on) / 255))
        })
        .collect();
    let cases: Vec<_> = round.iter().map(|&[r, g, b]| (greys(EACH, [0.0; 2]), [r, g, b, 1])).collect();
    let out = through(&cases);
    for (at, pair) in out.windows(2).enumerate() {
        assert!(pair[0][1].abs_diff(pair[1][1]) < 1200, "{at}: {pair:?}");
    }
}

#[test]
fn a_grey_past_an_end_is_cut_there() {
    let far = greys([3.0, -1.0, 1.0, 1.0, 1.0, 1.0], [0.0; 2]);
    assert_eq!([grey(far, SIX[0].0), grey(far, SIX[1].0)], [FULL, 0]);
}

/// A grey laid in a hue has as much red and yellow for how light it is as
/// it says: of a grey half as light, (0.5, 0.05, 0.03) in OKLab, whose
/// light is (0.22042, 0.09491, 0.07795) by Ottosson's figures.
#[test]
fn a_tint_is_a_hue_as_light_as_the_grey() {
    let half = shown(0.5).round() as u32;
    let [r, g, b, _] = through(&[(greys([1.0; 6], [0.1, 0.06]), [half, half, half, 300])])[0];
    for (is, light) in [r, g, b].into_iter().zip([0.22042, 0.09491, 0.07795]) {
        let wants = 65535.0 * (1.055 * libm::pow(light, 1.0 / 2.4) - 0.055);
        assert!((f64::from(is) - wants).abs() < 60.0, "{is}, not {wants}");
    }
}

#[test]
fn a_grey_is_its_words_in_range_and_nothing_past_it() {
    let good = named(&[(-(1 << 19)) as u32, 1 << 19, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 << 16, (-(1 << 16)) as u32]);
    assert!(greys_words(good).is_some());
    let table = GREYS_WORDS + 7;
    let past = [(0, (1 << 19) + 1), (11, (-(1 << 19) - 1) as u32), (12, (1 << 16) + 1), (13, (1 << 16) + 1), (table, 0)];
    for (at, word) in past {
        let mut words = good;
        words[at] = word;
        assert!(greys_words(words).is_none(), "word {at} of {word}");
    }
}

/// Greys over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_greys() {
    assert_pinned("effects/greys", &pinned(&[greys(EACH, [0.0; 2]), greys([1.0; 6], [0.02, 0.05])], through));
}
