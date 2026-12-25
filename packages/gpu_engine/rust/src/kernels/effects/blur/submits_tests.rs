//! What of a chain's passes one submit holds ([`submits`]) — counted, no
//! GPU: a pass that would keep a device long goes in several.

use super::{Piece, Spends, submits};
use crate::kernels::plugin::{CHUNK_BUDGET, Pace};

/// A device that spends `charges` of a workgroup in a hundredth of a
/// submit's budget.
fn pace(charges: u64) -> Pace {
    Pace::new(0.0, CHUNK_BUDGET.as_secs_f64() / (100.5 * charges as f64))
}

/// What a workgroup of a law of one pixel spends.
const A_LAW: u64 = 64 * (4500 + 40);

fn groups(pieces: &[Piece]) -> Vec<(usize, u64)> {
    pieces.iter().map(|&(at, _, [wide, high])| (at, u64::from(wide) * u64::from(high))).collect()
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
    assert!(cut(Spends { puts: 8, ..Spends::square(1) }) > 7 * law);
    assert!(cut(Spends { threads: 256, ..Spends::square(1) }) > 3 * law);
}
