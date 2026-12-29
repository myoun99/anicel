//! What of a chain's passes one submit holds ([`submits`]) — counted, no
//! GPU: a pass that would keep a device long goes in several.

use super::boxed::Slid;
use super::extreme::Picked;
use super::gaussian::Weighed;
use super::ways::{Passes, Reads};
use super::{Piece, SUBMIT_BUDGET, Spends};
use crate::kernels::plugin::Pace;

/// [`super::submits`] held to a submit's budget, each without its share.
fn submits(dispatches: &[((u32, u32), Spends)], pace: Pace) -> Vec<Vec<Piece>> {
    super::submits(dispatches, SUBMIT_BUDGET, pace).into_iter().map(|(_, pieces)| pieces).collect()
}

/// A device that spends `charges` of a workgroup in a hundredth of a
/// submit's budget.
fn pace(charges: u64) -> Pace {
    Pace::new(0.0, SUBMIT_BUDGET.as_secs_f64() / (100.5 * charges as f64))
}

/// What a workgroup of a law of one pixel spends.
const A_LAW: u64 = 64 * (4500 + 40);

fn groups(pieces: &[Piece]) -> Vec<(usize, u64)> {
    pieces.iter().map(|&(at, _, [wide, high])| (at, u64::from(wide) * u64::from(high))).collect()
}

/// A pass is said to cost no less than it took the dearer of the devices
/// measured, the Surface Pro 11 (`what_a_pixel_of_a_pass_charges`,
/// 2026-12-25, its pace taken as its GPU's clock was up) — one said to cost
/// less would keep a device past the budget — and not twice as much: that
/// one goes in more submits than it need. By the pixels either side of a
/// pixel, what one took.
#[test]
fn a_pass_is_said_to_cost_what_it_was_measured_to_and_a_little_over() {
    fn said<By: Passes>(each_side: u32) -> f64 {
        By::spends(&Reads { down: false, each_side, stride: 1, own: 0, anew: false }).charges as f64
    }
    let near = |name: &str, reads: u32, said: f64, took: f64| {
        assert!((took..2.0 * took).contains(&said), "{name} of {reads}: said {said}, took {took}");
    };
    for (each_side, took) in [(2, 587.0), (30, 1602.0), (49, 2480.0), (127, 7800.0), (1023, 88000.0)] {
        near("a Gaussian", each_side, said::<Weighed>(each_side), took);
    }
    for (each_side, took) in [(1, 490.0), (8, 2460.0)] {
        near("the most", each_side, said::<Picked>(each_side), took);
    }
    // A pixel of its run.
    for (each_side, took) in [(2, 1408.0), (100, 1933.0), (500, 3247.0)] {
        near("a box", each_side, said::<Slid>(each_side) / 64.0, took);
    }
    // A line's taps read four pixels each; a law of one pixel, a Wave Warp.
    for (reads, took) in [(4 * 8, 3965.0), (4 * 32, 8441.0), (16, 3744.0)] {
        near("a line or a law", reads, Spends::square(reads).charges as f64, took);
    }
}

#[test]
fn passes_one_submit_holds_go_in_one() {
    let law = Spends::square(1);
    let passes = [((5, 8), law), ((6, 10), law)];
    assert_eq!(submits(&passes, pace(A_LAW)), [[(0, [0, 0], [5, 8]), (1, [0, 0], [6, 10])]]);
    let past = [((5, 8), law), ((6, 11), law), ((1, 1), law)];
    let got: Vec<_> = submits(&past, pace(A_LAW)).iter().map(|pieces| groups(pieces)).collect();
    assert_eq!(got, [vec![(0, 40)], vec![(1, 66), (2, 1)]]);
    assert_eq!(submits(&[((0, 8), law)], pace(A_LAW)), Vec::<Vec<Piece>>::new());
}

/// Every workgroup of a page of tiles goes, once, in submits none of which
/// holds more than the budget — the longer the pass's reads, the more of
/// them.
#[test]
fn a_pass_past_a_submit_goes_in_several() {
    let page = (4096, 2048);
    let cut = |spends: Spends| {
        let submits = submits(&[(page, spends)], pace(A_LAW));
        assert!(submits.iter().all(|pieces| groups(pieces).iter().map(|&(_, count)| count).sum::<u64>() <= 100));
        let mut seen = vec![false; page.0 as usize * page.1 as usize];
        for (_, [left, top], [wide, high]) in submits.iter().flatten().copied() {
            for at in (top..top + high).flat_map(|row| (left..left + wide).map(move |column| (row, column))) {
                let seen = &mut seen[(at.0 * page.0 + at.1) as usize];
                assert!(!std::mem::replace(seen, true), "{at:?} goes twice");
            }
        }
        assert!(seen.iter().all(|&seen| seen), "every workgroup goes");
        submits.len()
    };
    let law = cut(Spends::square(1));
    assert!(cut(Spends::square(400)) > 4 * law);
    assert!(cut(Spends { charges: 8 * (4500 + 40), ..Spends::square(1) }) > 7 * law);
    assert!(cut(Spends { threads: 256, ..Spends::square(1) }) > 3 * law);
}
