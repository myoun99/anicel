//! fx Noise's op on a real GPU, by what noise.wgsl's head says of its
//! throws — how far, how often how far, each channel's own, another each
//! frame —, never against a CPU copy of it (`kernels/mod.rs` has why).

use super::tests::{AS_IT_IS, blur, chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{NOISE_WORDS, noise_words};

/// From black to white.
const WHOLE: u32 = 65535;
/// Each channel by a number of its own.
const EACH: u32 = 1;
/// The pixels thrown.
const COUNT: usize = 384 * 256;
/// How far apart the sum of four bytes' throws lie, of the farthest: the
/// root of a third of the square of a half, and a byte's 256 steps being 255
/// apart a hair more.
const SPREAD: f64 = 0.289_8;

pub(super) fn noise(frame: u32, far: u32, does: u32) -> Colour {
    Colour::Noise(noise_words([frame, far, does]).expect("a grain"))
}

/// `ink` under `noise`, each pixel's channels.
fn thrown(ink: u32, noise: Colour) -> Vec<[u32; 4]> {
    let out = held(&chained(tiles(|_, _| ink), &[Op::Colour(noise)]).expect("chain"));
    assert_eq!(out.len(), COUNT, "⛔premise: every pixel of the grid");
    out.iter().map(|&pixel| [pixel & 255, pixel >> 8 & 255, pixel >> 16 & 255, pixel >> 24]).collect()
}

/// How far `ink` was thrown at each pixel, red, green and blue, of 255.
fn throws(ink: [u32; 3], noise: Colour) -> Vec<[f64; 3]> {
    let of = |pixel: [u32; 4]| {
        assert_eq!(pixel[3], 255);
        [0, 1, 2].map(|c| f64::from(pixel[c]) - f64::from(ink[c]))
    };
    thrown(rgba(ink[0], ink[1], ink[2], 255), noise).into_iter().map(of).collect()
}

/// The mean of `of` over the throws.
fn mean<T: Copy>(all: impl ExactSizeIterator<Item = T>, of: impl Fn(T) -> f64) -> f64 {
    let count = all.len() as f64;
    all.map(of).sum::<f64>() / count
}

/// Up as far and as often as down, no farther than it is told, and near far
/// oftener than far: five of six in the nearest two fifths. Every channel is
/// thrown alike, wherever it lies between black and white, and so a colour is
/// what it was in the mean.
#[test]
fn a_grain_throws_a_channel_up_and_down_alike_by_a_bell() {
    let far = 51.0;
    for ink in [[60, 60, 60], [200, 128, 52], [90, 60, 150]] {
        let all = throws(ink, noise(7, WHOLE / 5, EACH));
        for c in 0..3 {
            let by = || all.iter().map(|by| by[c] / far);
            // A sum's mean, one part in the root of how many are summed.
            assert!(mean(by(), |by| by).abs() < 0.004, "{ink:?} {c}: {}", mean(by(), |by| by));
            let spread = mean(by(), |by| by * by).sqrt();
            assert!((spread - SPREAD).abs() < 0.004, "{ink:?} {c}: {spread}");
            let most = by().fold(0.0f64, |most, by| most.max(by.abs()));
            assert!(most > 0.85 && most <= 1.0, "{ink:?} {c}: {most}");
            let near = mean(by(), |by| f64::from(by.abs() < 0.4));
            assert!((0.81..0.85).contains(&near), "{ink:?} {c}: {near}");
        }
    }
}

/// Each channel by a number of its own, or all three by one — red's, which
/// is the same either way.
#[test]
fn a_grain_throws_each_channel_by_its_own_number_or_all_by_red_s() {
    let ink = [128, 120, 130];
    let (each, one) = (throws(ink, noise(3, WHOLE / 4, EACH)), throws(ink, noise(3, WHOLE / 4, 0)));
    assert!(one.iter().all(|by| by[0] == by[1] && by[0] == by[2]));
    assert!(each.iter().zip(&one).all(|(each, one)| each[0] == one[0]));
    // No channel says anything of another, nor a pixel of the one beside or
    // under it: their throws' product comes to nothing.
    let spread = (63.75 * SPREAD).powi(2);
    for (first, second) in [(0, 1), (0, 2), (1, 2)] {
        let alike = mean(each.iter(), |by| by[first] * by[second]) / spread;
        assert!(alike.abs() < 0.02, "channels {first} and {second}: {alike}");
    }
    for away in [1, 2, 384, 768] {
        let alike = mean(each.iter().zip(&each[away..]).collect::<Vec<_>>().into_iter(), |(a, b)| a[0] * b[0]) / spread;
        assert!(alike.abs() < 0.02, "a pixel and the one {away} on: {alike}");
    }
}

/// Told all the way, a throw may go from black to white and from white to
/// black, and hardly any does.
#[test]
fn the_farthest_a_grain_throws_is_from_black_to_white() {
    for (ink, end) in [(0, 255u32), (255, 0)] {
        let of = thrown(rgba(ink, ink, ink, 255), noise(2, WHOLE, EACH));
        let nearest = of.iter().flat_map(|pixel| &pixel[..3]).map(|&at| at.abs_diff(end)).min();
        assert!(nearest < Some(20), "{nearest:?} short of {end}");
        let near = of.iter().filter(|pixel| pixel[0].abs_diff(end) < 64).count();
        assert!(near < COUNT / 100, "{near} pixels near {end}");
    }
}

/// The same numbers whenever the same frame is drawn, and others at
/// another.
#[test]
fn a_grain_is_its_frame_s() {
    let ink = rgba(100, 100, 100, 255);
    let first = thrown(ink, noise(0, WHOLE / 2, EACH));
    assert_eq!(first, thrown(ink, noise(0, WHOLE / 2, EACH)));
    for frame in [1, 2, 1000] {
        let of = thrown(ink, noise(frame, WHOLE / 2, EACH));
        let alike = of.iter().zip(&first).filter(|(a, b)| a[0] == b[0]).count();
        assert!(alike < COUNT / 20, "{alike} pixels of frame {frame} as frame 0's");
    }
}

/// Black and white hold what is thrown past them, half of all there is over
/// either: none comes round from the other.
#[test]
fn a_grain_is_held_at_black_and_white() {
    for (ink, near) in [(0u32, 0..=51u32), (255, 204..=255)] {
        let of = thrown(rgba(ink, ink, ink, 255), noise(5, WHOLE / 5, 0));
        let held = of.iter().filter(|pixel| pixel[0] == ink).count();
        assert!((COUNT * 49 / 100..COUNT * 53 / 100).contains(&held), "{held} pixels at {ink}");
        assert!(of.iter().all(|pixel| near.contains(&pixel[0])), "one far from {ink}");
        assert!(of.iter().all(|pixel| pixel[0] == pixel[1] && pixel[0] == pixel[2]), "one no grey");
    }
}

/// What is clear stays clear, what is half there half; no way at all throws
/// nothing.
#[test]
fn a_grain_keeps_the_alpha() {
    assert!(thrown(0, noise(1, WHOLE, EACH)).iter().all(|pixel| *pixel == [0; 4]));
    let half = thrown(rgba(100, 100, 100, 128), noise(1, WHOLE / 5, EACH));
    assert!(half.iter().all(|pixel| pixel[3] == 128));
    assert!(half.iter().any(|pixel| pixel[0] != 100));
    let none = thrown(rgba(1, 200, 3, 255), noise(1, 0, EACH));
    assert!(none.iter().all(|pixel| *pixel == [1, 200, 3, 255]));
}

/// A grain goes to the blur after it unrounded, and reads the plane it is
/// handed so (I-226-Q1 「fx 사이 16bit 이상」): run apart, a byte rounded
/// between them shows.
#[test]
fn a_grain_hands_its_pixels_on_unrounded() {
    let ink = |x: i32, y: i32| rgba((x & 255) as u32, (y & 255) as u32, 77, 255);
    let grain = Op::Colour(noise(9, WHOLE / 20, EACH));
    let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let whole = held(&chained(tiles(ink), &[grain.clone(), blurred.clone()]).expect("chain"));
    let rounded = chained(tiles(ink), &[grain.clone()]).expect("chain");
    let apart = held(&chained(rounded.buffer().clone(), &[blurred]).expect("chain"));
    assert_ne!(whole, apart);
    let of_a_plane = held(&chained(tiles(ink), &[AS_IT_IS, grain]).expect("chain"));
    assert_eq!(of_a_plane, held(&rounded));
    assert_eq!(pixels().count(), COUNT, "⛔premise: the grid");
}

#[test]
fn a_grain_past_what_it_holds_is_refused() {
    let held: [u32; NOISE_WORDS] = [u32::MAX, WHOLE, EACH];
    assert_eq!(noise_words(held), Some(held));
    assert!(noise_words([0, WHOLE + 1, 0]).is_none());
    assert!(noise_words([0, 0, 2]).is_none());
}
