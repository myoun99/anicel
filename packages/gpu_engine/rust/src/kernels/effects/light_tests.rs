//! The laws that work in light — a glass, and a vibrance — on a real GPU,
//! checked against what is worked out by hand from glass.wgsl's and
//! vibrance.wgsl's heads and against the ledger — never against a CPU copy
//! of a formula (`kernels/mod.rs` has why; those the app's eyedropper keeps
//! are held against these kernels on the app's side). The light is the
//! app's to make; this one is a square, whose root a hand can take.

use std::sync::OnceLock;

use super::tests::{Pixel, hashed, law, pinned, through_table};
use super::{
    GLASS_WGSL, GLASS_WORDS, HEXCONE_WGSL, LIGHT_WORDS, LINEAR_WGSL, VIBRANCE_WGSL, VIBRANCE_WORDS, glass_words,
    vibrance_words,
};

use crate::testing::assert_pinned;

const ONE: i32 = 1 << 16;
const FULL: u32 = 65535;

/// Each place's light its square: a value `at` 256ths of the way, `at` ·
/// 256 of 65536, is `at`² · 256 of 2^24.
fn squares() -> [u32; LIGHT_WORDS] {
    std::array::from_fn(|at| (at * at * 256) as u32)
}

/// The value `at` 256ths of the way, under the half — past it, one more
/// than it, for white is the last place.
const fn at(place: u32) -> u32 {
    place * 256
}

/// `own` words, then the light's.
fn named<const NAMED: usize>(own: &[u32]) -> [u32; NAMED] {
    [own, &squares()[..]].concat().try_into().expect("as many as the law takes")
}

/// Each pixel through its glass on the GPU: what goes of each light into
/// the red's, the green's and the blue's, and whether it stays as bright.
fn glassed(cases: &[([u32; GLASS_WORDS], Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law = LAW.get_or_init(|| law("glass_16(pixel)", GLASS_WORDS, &[LINEAR_WGSL, GLASS_WGSL]));
    for (words, _) in cases {
        assert!(glass_words(named(words)).is_some(), "a glass in range");
    }
    through_table(law, &squares(), cases)
}

const fn glass(shares: [i32; 9], keeps: bool) -> [u32; GLASS_WORDS] {
    let [a, b, c, d, e, f, g, h, i] = shares;
    [
        a as u32, b as u32, c as u32, d as u32, e as u32, f as u32, g as u32, h as u32, i as u32, keeps as u32,
    ]
}

/// Between two places a light lies on the line from the one to the other,
/// to the nearest: of cubes, three quarters of the way from 100's to 101's,
/// 30301 further — and that light is shown by the value it came of.
#[test]
fn a_light_between_two_places_is_the_nearest_on_their_line() {
    let cubes: [u32; LIGHT_WORDS] = std::array::from_fn(|at| (at * at * at) as u32);
    let both = "vec4<u32>(vec2<u32>(light_of(pixel.x)) >> vec2<u32>(0u, 16u), light_value(light_of(pixel.x)), 0u)";
    let law = law(both, 1, &[LINEAR_WGSL]);
    let [low, high, back, _] = through_table(&law, &cubes, &[([0], [at(100) + 192, 0, 0, 0])])[0];
    assert_eq!((low | high << 16, back), (1_000_000 + 22_726, at(100) + 192));
}

/// Three parts in one sum are as much by shares written into the shader as
/// by the same ones told it: a compiler that knows a share works it out
/// another way.
#[test]
fn a_part_is_as_much_by_a_share_the_shader_knows() {
    let sums = "
        fn known(light: vec3<u32>) -> u32 {
          return light_part(light.x, 27015u) + light_part(light.y, 35149u) + light_part(light.z, 3372u);
        }
        fn told(light: vec3<u32>) -> u32 {
          return light_part(light.x, law_word(0u)) + light_part(light.y, law_word(1u)) + light_part(light.z, law_word(2u));
        }
        fn halves(sum: u32) -> vec2<u32> { return vec2<u32>(sum & 0xffffu, sum >> 16u); }
        fn both(light: vec3<u32>) -> vec4<u32> { return vec4<u32>(halves(known(light)), halves(told(light))); }";
    let law = law("both(pixel.xyz * 257u)", 3, &[LINEAR_WGSL, sums]);
    let cases: Vec<_> = hashed(1 << 14).map(|pixel| ([27015, 35149, 3372], pixel)).collect();
    for ((_, light), [low, high, told, told_high]) in cases.iter().zip(through_table(&law, &squares(), &cases)) {
        assert_eq!((low, high), (told, told_high), "{light:?}");
    }
}

const CLEAR: [i32; 9] = [ONE, 0, 0, 0, ONE, 0, 0, 0, ONE];

#[test]
fn a_clear_glass_gives_every_pixel_back() {
    let cases: Vec<_> = hashed(1 << 14).map(|pixel| (glass(CLEAR, false), pixel)).collect();
    for ((_, was), is) in cases.iter().zip(glassed(&cases)) {
        assert_eq!(is, *was);
    }
}

/// A quarter of a light is half its value, four of it twice that; the light
/// of 100 without that of 60 is 80's.
#[test]
fn what_goes_of_each_light_into_each_channel_is_its_words() {
    let one = |shares, pixel| glassed(&[(glass(shares, false), pixel)])[0];
    let pixel = [at(100), at(60), at(40), 300];
    assert_eq!(
        one([ONE / 4, 0, 0, 0, ONE / 4, 0, 0, 0, ONE / 4], pixel),
        [at(50), at(30), at(20), 300]
    );
    assert_eq!(one([0, ONE, 0, 0, 0, ONE, ONE, 0, 0], pixel), [at(60), at(40), at(100), 300]);
    assert_eq!(one([ONE, -ONE, 0, -ONE, ONE, 0, 4 * ONE, 0, 0], pixel), [at(80), 0, at(200) - 1, 300]);
    assert_eq!(one([7 * ONE, 0, 0, 0, 0, 0, 0, 0, 0], pixel)[0], FULL, "past white is white");
}

/// Red is as bright as 0.3 of white, 19661 of 65536.
#[test]
fn a_glass_that_keeps_it_leaves_a_colour_as_bright_as_it_was() {
    let dark = glass([0; 9], true);
    assert_eq!(glassed(&[(dark, [FULL, 0, 0, 300])]), [[19661, 19661, 19661, 300]]);
    assert_eq!(glassed(&[(glass(CLEAR, true), [at(100), at(60), at(40), 300])]), [[at(100), at(60), at(40), 300]]);
}

#[test]
fn a_glass_is_of_light_that_rises() {
    let good = named(&glass(CLEAR, true));
    assert!(glass_words(good).is_some());
    let past = |word: usize, is: u32| {
        let mut words = good;
        words[word] = is;
        glass_words(words).is_none()
    };
    assert!(past(0, 8 << 16) && past(8, -(8 << 16) as u32), "eight times a light");
    assert!(past(9, 2), "neither yes nor no");
    assert!(past(GLASS_WORDS + 7, 6 * 6 * 256), "no more than the place before");
    assert!(past(GLASS_WORDS + 256, (1 << 24) + 1), "past one");
}

/// Each pixel through its vibrance and its saturation on the GPU.
fn livened(cases: &[([u32; VIBRANCE_WORDS], Pixel)]) -> Vec<Pixel> {
    static LAW: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    let law =
        LAW.get_or_init(|| law("vibrance_16(pixel)", VIBRANCE_WORDS, &[HEXCONE_WGSL, LINEAR_WGSL, VIBRANCE_WGSL]));
    for (words, _) in cases {
        assert!(vibrance_words(named(words)).is_some(), "a vibrance in range");
    }
    through_table(law, &squares(), cases)
}

const fn moved(vibrance: i32, saturation: i32) -> [u32; VIBRANCE_WORDS] {
    [vibrance as u32, saturation as u32]
}

fn live(words: [u32; VIBRANCE_WORDS], colour: [u32; 3]) -> [u32; 3] {
    let [r, g, b] = colour;
    let [r, g, b, a] = livened(&[(words, [r, g, b, 300])])[0];
    assert_eq!(a, 300);
    [r, g, b]
}

#[test]
fn a_colour_nothing_moves_is_itself() {
    let cases: Vec<_> = hashed(1 << 14).map(|pixel| (moved(0, 0), pixel)).collect();
    for ((_, was), is) in cases.iter().zip(livened(&cases)) {
        assert_eq!(is, *was);
    }
}

/// A saturation's grey is .288 of the red light and .712 of the green, and
/// none of the blue: 141.42 places are of twice the light of 100.
#[test]
fn a_saturation_moves_a_colour_from_its_grey() {
    assert_eq!(live(moved(0, -ONE), [at(100), at(100), 0]), [at(100); 3]);
    assert_eq!(live(moved(0, -ONE), [0, 0, at(100)]), [0; 3]);
    assert_eq!(live(moved(0, ONE), [0, 0, at(100)]), [0, 0, at(141) + 108 - 1]);
    // From a grey's light of 2^24 · .288: past white, and past black.
    assert_eq!(live(moved(0, ONE), [FULL, 0, 0]), [FULL, 0, 0]);
}

/// A colour as strong as it goes is made no stronger, and by the whole of a
/// vibrance the other way it loses a quarter of its strength: a red's green
/// and blue then have a quarter of its light, half its value.
#[test]
fn a_vibrance_moves_the_weak_and_leaves_the_strong() {
    let red = [at(100), 0, 0];
    assert_eq!(live(moved(ONE, 0), red), red);
    assert_eq!(live(moved(-ONE, 0), red), [at(100), at(50), at(50)]);
    let grey = [at(100); 3];
    for way in [ONE, -ONE] {
        assert_eq!(live(moved(way, 0), grey), grey);
        assert_eq!(live(moved(way, 0), [0; 3]), [0; 3]);
    }
}

/// How much farther apart a vibrance leaves the channels of a weak colour,
/// its highest 100 places up and the two others at 90, `turned` so many
/// channels round from red.
fn apart(by: i32, turned: usize, high: u32, low: u32) -> i32 {
    let mut colour = [at(low); 3];
    colour[turned] = at(high);
    let made = live(moved(by, 0), colour);
    let least = made[(turned + 1) % 3];
    (made[turned] as i32 - least as i32) - (high - low) as i32 * 256
}

#[test]
fn a_skin_and_the_dark_are_moved_less() {
    let (red, green, blue) = (apart(ONE / 2, 0, 100, 90), apart(ONE / 2, 1, 100, 90), apart(ONE / 2, 2, 100, 90));
    assert!(green == blue && red > 0 && red * 3 < green * 2, "{red} {green} {blue}");
    let (dark, light) = (apart(ONE, 2, 10, 9), apart(ONE, 2, 100, 90));
    assert!(dark > 0 && dark * 10 < light, "{dark} {light}");
    assert!(apart(-ONE, 0, 100, 90) < 0 && apart(-ONE, 0, 100, 90) == apart(-ONE, 1, 100, 90));
}

#[test]
fn a_vibrance_goes_no_farther_than_the_whole_way() {
    let good = named(&moved(ONE, -ONE));
    assert!(vibrance_words(good).is_some());
    for (word, is) in [(0, ONE as u32 + 1), (1, (-ONE - 1) as u32), (VIBRANCE_WORDS + 1, 0)] {
        let mut words = good;
        words[word] = is;
        assert!(vibrance_words(words).is_none(), "word {word}");
    }
}

/// Glasses and vibrances over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_laws_in_light() {
    let warm = [60000, 9000, -2000, 3000, 40000, 1000, -500, 2500, 20000];
    let glasses = [glass(warm, false), glass(warm, true)];
    assert_pinned("effects/glass", &pinned(&glasses, glassed));
    let ways = [moved(40000, 0), moved(-50000, 0), moved(30000, 20000), moved(0, -25000)];
    assert_pinned("effects/vibrance", &pinned(&ways, livened));
}
