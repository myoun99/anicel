//! A dab swept along the stretch it stands for (dab.wgsl `dab_source`),
//! against its stamps laid one by one as dabs of their own.

use super::{ONE, Table, piled, radial, round, table, tried};
use super::super::{Dab, RoundProfile, Shape, Sweep, Texture, Turn};

/// The tables of a round tip of radius 12.5 whose edge is `ramp` px wide.
fn ramp_of(ramp: f64) -> (Table, Table) {
    let coverage: Vec<f64> =
        (0..16 * 14 + 2).map(|entry| ((13.0 - f64::from(entry) / 16.0) / ramp).clamp(0.0, 1.0)).collect();
    (table(&coverage), table(&vec![1.0; coverage.len()]))
}

/// The table of a stamp's `share`, as the app makes it (`eveningTableFor`).
fn evening(share: f64) -> Table {
    table(&(0..1026).map(|at| 1.0 - (1.0 - f64::from(at.min(1024)) / 1024.0).powf(share)).collect::<Vec<_>>())
}

const CENTRE: [f64; 2] = [70.5, 60.25];
const BACK: [f64; 2] = [-12.0, 5.0];

/// `dab` at `CENTRE` sweeping `BACK` in `stamps`, from `start_size` of its
/// size — over the region all of them reach.
fn swept<'a>(dab: Dab<'a>, stamps: u32, start_size: f64) -> Dab<'a> {
    Dab { region: [20, 20, 110, 110], sweep: Some(Sweep { back: BACK, start_size, stamps }), ..dab }
}

/// The stamps of [`swept`] as dabs of their own, all one size.
fn one_by_one<'a>(dab: Dab<'a>, stamps: u32) -> Vec<Dab<'a>> {
    (1..=stamps)
        .map(|stamp| {
            let back = 1.0 - f64::from(stamp) / f64::from(stamps);
            let centre = [CENTRE[0] + BACK[0] * back, CENTRE[1] + BACK[1] * back];
            Dab { centre, region: [20, 20, 110, 110], ..dab }
        })
        .collect()
}

/// The most two piles' alphas part by, and that their colours are one.
fn apart(one: &[Dab], other: &[Dab]) -> u32 {
    let (one, other) = (piled(&[(0, 0)], [0; 4], one), piled(&[(0, 0)], [0; 4], other));
    let mut most = 0;
    for (at, (a, b)) in one.planes.iter().zip(&other.planes).enumerate() {
        assert!(a[3] == 0 || b[3] == 0 || a[..3] == b[..3], "the colour at {at}");
        most = most.max(a[3].abs_diff(b[3]));
    }
    assert!(one.planes.iter().any(|pixel| pixel[3] > ONE / 4), "premise: it lays");
    most
}

/// The tips a stroke lays: round ones with an edge that does not pile and
/// without, and a picture turned.
fn each_tip(mut with: impl FnMut(&str, Dab)) {
    let picture: Vec<u8> = (0..32 * 32u32).map(|at| (at.wrapping_mul(2_654_435_761) >> 24) as u8).collect();
    let picture = Texture::of_alphas(&picture, [32; 2]).expect("a picture");
    let share = evening(0.2);
    for ramp in [1.0, 11.0] {
        let (coverage, pile) = ramp_of(ramp);
        let profile: RoundProfile = radial(&coverage, &pile, 13.0, 13.0 - ramp);
        let dab = Dab { evening: Some(&share), ..round(&profile, CENTRE) };
        with(&format!("round, an edge of {ramp}"), Dab { edge_held: true, flow: 0.6, ..dab });
        with(&format!("round, piling whole, {ramp}"), Dab { opacity: 0.7, flow: 0.4, ..dab });
        with(&format!("round, erasing, {ramp}"), Dab { erase: true, flow: 0.4, ..dab });
        let shape = Shape::Tip { texture: &picture, radius: 12.5, across: 0.0, down: 0.0 };
        let turn = Turn { cos: 0.8, sin: 0.6, roundness: 0.5 };
        with("a picture", Dab { shape, turn, ..dab });
    }
}

#[test]
fn a_sweep_the_kernel_cannot_lay_is_refused() {
    let (coverage, pile) = ramp_of(1.0);
    let profile = radial(&coverage, &pile, 13.0, 12.0);
    let dab = round(&profile, CENTRE);
    let tried = |dab: Dab| tried(&[(0, 0)], [0; 4], &[dab]).is_some();
    assert!(tried(swept(dab, 1, 1.0)), "premise: a sweep of one stamp is laid");
    assert!(tried(swept(dab, 5, 2.0)), "premise: and one from twice its size");
    assert!(!tried(swept(dab, 0, 1.0)), "no stamps");
    assert!(!tried(swept(dab, 5, 0.0)), "from no size");
    assert!(!tried(swept(dab, 5, 2.1)), "from more than twice its size");
    assert!(!tried(swept(dab, 5, f64::NAN)), "from a size that is none");
    assert!(!tried(swept(Dab { shape: Shape::Square, ..dab }, 5, 1.0)), "a square's");
}

#[test]
fn a_sweep_grows_from_the_size_it_starts_at_to_its_dabs() {
    let (coverage, pile) = ramp_of(1.0);
    let profile = radial(&coverage, &pile, 13.0, 12.0);
    let share = evening(0.5);
    let dab = Dab { evening: Some(&share), edge_held: true, ..round(&profile, CENTRE) };
    let laid = piled(&[(0, 0)], [0; 4], &[swept(dab, 64, 0.25)]);
    // Across the stretch at its start and at its end: as wide as the tip is
    // there, the second line of it through the dab's centre.
    let wide = |at: [f64; 2]| {
        let across = [BACK[1] / 13.0, -BACK[0] / 13.0];
        (-200..200)
            .filter(|step| {
                let step = f64::from(*step) / 10.0;
                let (x, y) = (at[0] + across[0] * step, at[1] + across[1] * step);
                laid.at(0, x as usize, y as usize).0[3] > ONE / 2
            })
            .count()
    };
    let start = wide([CENTRE[0] + BACK[0], CENTRE[1] + BACK[1]]);
    let end = wide(CENTRE);
    assert!((240..=262).contains(&end), "{end} tenths of a pixel at its centre");
    assert!((60..=110).contains(&start), "{start} tenths of a pixel where it starts");
}

/// The stamps of a round [`swept`] from `start_size`, each on a profile of
/// its own size.
fn sizes<'a>(profile: &RoundProfile<'a>, stamps: u32, start_size: f64) -> Vec<RoundProfile<'a>> {
    (1..=stamps)
        .map(|stamp| {
            let size = 1.0 - (1.0 - start_size) * (1.0 - f64::from(stamp) / f64::from(stamps));
            let (reach, inner) = (profile.reach * size, profile.inner * size);
            RoundProfile { scale: profile.scale / size, reach, inner, ..*profile }
        })
        .collect()
}

// 🚨★★★THE STAMPS A PIXEL MEETS ALIKE ARE LAID AT ONCE, and no others: over
// many stamps of a tip far wider than its edge, squeezed and turned, and
// growing or shrinking along the way, what is laid is what each lays in
// its turn. 🔬Walked one by one the growing ones part from these by as
// much to the unit (2026-12-19): that is a size in 1/32768 of the dab's
// against a profile of its own, and the rest is one lay for many.
#[test]
fn stamps_laid_at_once_lay_what_each_does() {
    let share = evening(0.1);
    for (radius, ramp) in [(40.0, 1.0), (40.0, 6.0), (12.0, 1.0)] {
        let coverage: Vec<f64> = (0..16 * 43 + 2)
            .map(|entry| ((radius + 0.5 - f64::from(entry) / 16.0) / ramp).clamp(0.0, 1.0))
            .collect();
        let (coverage, pile) = (table(&coverage), table(&vec![1.0; coverage.len()]));
        let profile = radial(&coverage, &pile, radius + 0.5, radius + 0.5 - ramp);
        for turn in [Turn::STRAIGHT, Turn { cos: 0.8, sin: 0.6, roundness: 0.3 }] {
            for (start_size, stamps) in [(1.0, 52), (0.2, 64), (1.6, 40)] {
                let dab = Dab { evening: Some(&share), edge_held: true, opacity: 0.8, flow: 0.5, turn, ..round(&profile, CENTRE) };
                let sizes = sizes(&profile, stamps, start_size);
                let each: Vec<Dab> = one_by_one(dab, stamps)
                    .into_iter()
                    .zip(&sizes)
                    .map(|(dab, profile)| Dab { shape: Shape::Round(profile), ..dab })
                    .collect();
                let parted = apart(&[swept(dab, stamps, start_size)], &each);
                let most = if start_size == 1.0 { 4 } else { 128 };
                assert!(parted <= most, "{radius} px, an edge of {ramp}, {} round, from {start_size}: {parted} of {ONE}", turn.roundness);
            }
        }
    }
}

// Rounding alone parts them: one lay of what the stamps laid together for
// a lay each.
#[test]
fn a_swept_dab_lays_what_its_stamps_lay_one_by_one() {
    each_tip(|name, dab| {
        if dab.erase {
            return;
        }
        let parted = apart(&[swept(dab, 13, 1.0)], &one_by_one(dab, 13));
        assert!(parted <= 13, "{name}: {parted} of {ONE}");
    });
}

// Clip Studio's 「ブラシ先端同士を比較暗で合成」: of dabs of several flows
// and opacities lying over one another, and laid over again, the stroke is
// as high as the highest stands there alone, a whole stamp as any brush
// lays one — whatever share of a stamp each is said to be. Each lay rounds
// by a unit.
#[test]
fn a_stroke_of_dabs_that_keep_the_darkest_stands_as_high_as_the_highest() {
    each_tip(|name, dab| {
        if dab.erase {
            return;
        }
        let at = |x: f64, y: f64, flow: f64, opacity: f64| Dab {
            centre: [x, y],
            region: [20, 20, 110, 110],
            flow,
            opacity,
            darkest: true,
            ..dab
        };
        let dabs = [at(62.5, 60.5, 0.5, 1.0), at(68.0, 63.25, 0.8, 0.6), at(74.5, 58.0, 0.3, 1.0)];
        let alone = dabs.map(|dab| piled(&[(0, 0)], [0; 4], &[Dab { evening: None, darkest: false, ..dab }]));
        let together = [dabs, dabs].concat();
        let together = piled(&[(0, 0)], [0; 4], &together);
        let mut met = 0;
        for (at, pixel) in together.planes.iter().enumerate() {
            let heights = alone.each_ref().map(|one| one.planes[at][3]);
            let highest = heights.into_iter().max().expect("three");
            let off = pixel[3].abs_diff(highest);
            assert!(off <= 6, "{name}: {} of {heights:?} at {at}", pixel[3]);
            met += usize::from(heights.iter().filter(|height| **height > 0).count() > 1);
        }
        assert!(met > 100, "{name}, premise: they lie over one another at {met} pixels");
    });
}

// And swept, it is as high as the highest of its stamps is.
#[test]
fn a_swept_dab_that_keeps_the_darkest_stands_as_high_as_one_stamp() {
    each_tip(|name, dab| {
        if dab.erase {
            return;
        }
        let dab = Dab { darkest: true, ..dab };
        let parted = apart(&[swept(dab, 13, 1.0)], &one_by_one(dab, 13));
        assert!(parted <= 13, "{name}: {parted} of {ONE}");
        let highest = |dabs: &[Dab]| {
            piled(&[(0, 0)], [0; 4], dabs).planes.iter().map(|pixel| pixel[3]).max().expect("pixels")
        };
        let one = highest(&[Dab { region: [20, 20, 110, 110], evening: None, ..dab }]);
        let many = highest(&[swept(dab, 13, 1.0), swept(dab, 13, 1.0)]);
        // A picture's highest texel is not read alike at every place.
        if name != "a picture" {
            assert!(many.abs_diff(one) <= 13, "{name}: {many} against one stamp's {one}");
        }
    });
}
