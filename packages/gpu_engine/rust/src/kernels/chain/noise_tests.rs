//! fx Noise's op on a real GPU, by what noise.wgsl's head says of its
//! throws — how far, how even, each channel's own, another each frame —,
//! never against a CPU copy of it (`kernels/mod.rs` has why).

use super::Op;
use super::tests::{blur, chained, held, pixels, tiles};
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{CHANGE_WORDS, NOISE_WORDS, noise_words};

const WHOLE: u32 = 65535;
/// Each channel by a number of its own; round past an end.
const EACH: u32 = 1;
const ROUND: u32 = 2;
/// The pixels thrown.
const COUNT: usize = 384 * 256;

fn noise(frame: u32, wide: u32, does: u32) -> Op<'static> {
    Op::Noise(noise_words([frame, wide, does]).expect("a grain"))
}

/// `ink` under `noise`, each pixel's channels.
fn thrown(ink: u32, noise: Op) -> Vec<[u32; 4]> {
    let out = held(&chained(tiles(|_, _| ink), &[noise]).expect("chain"));
    assert_eq!(out.len(), COUNT, "⛔premise: every pixel of the grid");
    out.iter().map(|&pixel| [pixel & 255, pixel >> 8 & 255, pixel >> 16 & 255, pixel >> 24]).collect()
}

/// Up and down alike by half its width at the most, any throw as likely as
/// another, and the alpha as it was.
#[test]
fn a_grain_throws_a_colour_up_and_down_alike() {
    // A fifth of the way across: 25.5 each way from 128.
    let of = thrown(rgba(128, 128, 128, 255), noise(7, WHOLE / 5, EACH));
    for channel in 0..3 {
        let mut count = [0usize; 256];
        for pixel in &of {
            count[pixel[channel] as usize] += 1;
        }
        let (first, last) = (count.iter().position(|&n| n > 0), count.iter().rposition(|&n| n > 0));
        assert!(first == Some(102) || first == Some(103), "channel {channel} from {first:?}");
        assert!(last == Some(153) || last == Some(154), "channel {channel} to {last:?}");
        // 51 values a byte wide each: 1927 pixels, give or take 44 one time
        // in three.
        for (value, &n) in count.iter().enumerate().take(153).skip(104) {
            assert!((1700..2150).contains(&n), "{n} pixels of {value} in channel {channel}");
        }
    }
    assert!(of.iter().all(|pixel| pixel[3] == 255));
}

/// Each channel by a number of its own, or all three by one — red's, which
/// is the same either way.
#[test]
fn a_grain_throws_each_channel_by_its_own_number_or_all_by_red_s() {
    let ink = rgba(100, 100, 100, 255);
    let (each, one) = (thrown(ink, noise(3, WHOLE / 2, EACH)), thrown(ink, noise(3, WHOLE / 2, 0)));
    assert!(one.iter().all(|pixel| pixel[0] == pixel[1] && pixel[0] == pixel[2]));
    assert!(each.iter().zip(&one).all(|(each, one)| each[0] == one[0]));
    // No channel says anything of another, nor a pixel of the one beside or
    // under it: their throws' product comes to nothing.
    let throw = |pixel: &[u32; 4], channel: usize| f64::from(pixel[channel]) - 100.0;
    let variance = 127.5f64.powi(2) / 12.0;
    let apart = |pairs: &mut dyn Iterator<Item = (f64, f64)>| {
        let (sum, n) = pairs.fold((0.0, 0.0), |(sum, n), (a, b)| (sum + a * b, n + 1.0));
        sum / n / variance
    };
    for (first, second) in [(0, 1), (0, 2), (1, 2)] {
        let alike = apart(&mut each.iter().map(|pixel| (throw(pixel, first), throw(pixel, second))));
        assert!(alike.abs() < 0.02, "channels {first} and {second}: {alike}");
    }
    for away in [1, 2, 384, 768] {
        let beside = each.iter().zip(&each[away..]).map(|(a, b)| (throw(a, 0), throw(b, 0)));
        let alike = apart(&mut { beside });
        assert!(alike.abs() < 0.02, "a pixel and the one {away} on: {alike}");
    }
}

/// The same numbers whenever the same frame is drawn, and others at
/// another.
#[test]
fn a_grain_is_its_frame_s() {
    let ink = rgba(100, 100, 100, 255);
    let first = thrown(ink, noise(0, WHOLE, EACH));
    assert_eq!(first, thrown(ink, noise(0, WHOLE, EACH)));
    for frame in [1, 2, 1000] {
        let of = thrown(ink, noise(frame, WHOLE, EACH));
        let alike = of.iter().zip(&first).filter(|(a, b)| a[0] == b[0]).count();
        assert!(alike < COUNT / 20, "{alike} pixels of frame {frame} as frame 0's");
    }
}

/// Past black or white it stays there, or comes round from the other.
#[test]
fn a_grain_stays_at_an_end_or_comes_round() {
    for (ink, end, past) in [(0u32, 0u32, 255 - 26..=255u32), (255, 255, 0..=26)] {
        let of_ink = rgba(ink, ink, ink, 255);
        let stays = thrown(of_ink, noise(5, WHOLE / 5, EACH));
        let round = thrown(of_ink, noise(5, WHOLE / 5, EACH | ROUND));
        let held = stays.iter().filter(|pixel| pixel[0] == end).count();
        assert!((COUNT * 48 / 100..COUNT * 53 / 100).contains(&held), "{held} pixels at {end}");
        for (stays, round) in stays.iter().zip(&round) {
            let is_past = stays[0] == end && round[0] != end;
            assert!(!is_past || past.contains(&round[0]), "{} of an ink of {ink}", round[0]);
            assert!(stays[0] == round[0] || stays[0] == end);
        }
        let came = round.iter().filter(|pixel| past.contains(&pixel[0])).count();
        assert!(came > COUNT * 45 / 100, "{came} came round from {ink}");
    }
}

/// What is clear stays clear, what is half there half; no width throws
/// nothing.
#[test]
fn a_grain_keeps_the_alpha() {
    assert!(thrown(0, noise(1, WHOLE, EACH)).iter().all(|pixel| *pixel == [0; 4]));
    let half = thrown(rgba(100, 100, 100, 128), noise(1, WHOLE / 5, EACH));
    assert!(half.iter().all(|pixel| pixel[3] == 128));
    assert!(half.iter().any(|pixel| pixel[0] != 100));
    let none = thrown(rgba(1, 2, 3, 255), noise(1, 0, EACH | ROUND));
    assert!(none.iter().all(|pixel| *pixel == [1, 2, 3, 255]));
}

/// A grain goes to the blur after it unrounded, and reads the plane it is
/// handed so (I-226-Q1 「fx 사이 16bit 이상」): run apart, a byte rounded
/// between them shows.
#[test]
fn a_grain_hands_its_pixels_on_unrounded() {
    let ink = |x: i32, y: i32| rgba((x & 255) as u32, (y & 255) as u32, 77, 255);
    let grain = noise(9, 3000, EACH);
    let blurred = Op::Gaussian(blur(1.0, 0.7, Edge::Nothing));
    let whole = held(&chained(tiles(ink), &[grain.clone(), blurred.clone()]).expect("chain"));
    let rounded = chained(tiles(ink), &[grain.clone()]).expect("chain");
    let apart = held(&chained(rounded.buffer().clone(), &[blurred]).expect("chain"));
    assert_ne!(whole, apart);
    let as_it_is = Op::Change([0; CHANGE_WORDS]);
    let of_a_plane = held(&chained(tiles(ink), &[as_it_is, grain]).expect("chain"));
    assert_eq!(of_a_plane, held(&rounded));
    assert_eq!(pixels().count(), COUNT, "⛔premise: the grid");
}

#[test]
fn a_grain_past_what_it_holds_is_refused() {
    let held: [u32; NOISE_WORDS] = [u32::MAX, WHOLE, EACH | ROUND];
    assert_eq!(noise_words(held), Some(held));
    assert!(noise_words([0, 65536, 0]).is_none());
    assert!(noise_words([0, 0, 4]).is_none());
}
