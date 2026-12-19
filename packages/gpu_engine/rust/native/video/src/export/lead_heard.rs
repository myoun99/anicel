//! The sound an encoder's front is measured with, and how late it is heard
//! (`aac_lead`) — arithmetic, apart from the codecs so that every platform's
//! tests ask it.

/// The sound's length, and where in it the sweep is: room on both sides for
/// a front of up to [`MOST`].
pub(super) const FRAMES: usize = 12 * 1024;
const FROM: usize = 2048;
const SWEEP: usize = 4096;
/// The longest front looked for: four units of AAC, twice the longest known
/// (2,112, Apple's).
const MOST: usize = 4096;

/// Silence, and in it a tone climbing from a hundredth of the rate to a
/// tenth of it — 480 Hz to 4.8 kHz at 48 kHz, which an AAC encoder keeps at
/// any rate — swelling in and out: no two places in it look alike.
pub(super) fn sweep() -> Vec<i16> {
    use std::f64::consts::TAU;
    (0..FRAMES)
        .map(|at| {
            let Some(at) = at.checked_sub(FROM).filter(|&at| at < SWEEP) else {
                return 0;
            };
            let (at, whole) = (at as f64, SWEEP as f64);
            let turns = 0.01 * at + (0.1 - 0.01) * at * at / (2.0 * whole);
            let swell = (1.0 - libm::cos(TAU * at / whole)) / 2.0;
            (12_000.0 * swell * libm::sin(TAU * turns)) as i16
        })
        .collect()
}

/// How many samples late `heard` plays the sweep, or None where it is not
/// in there.
pub(super) fn heard_late(heard: &[f32]) -> Option<i64> {
    let sound = sweep();
    let sweep: Vec<f64> = sound[FROM..FROM + SWEEP].iter().map(|&sample| f64::from(sample)).collect();
    let loud = |samples: &mut dyn Iterator<Item = f64>| samples.map(|sample| sample * sample).sum::<f64>().sqrt();
    let given = loud(&mut sweep.iter().copied());
    let alike = |late: usize| {
        let window = heard.get(FROM + late..FROM + late + SWEEP)?;
        let here = loud(&mut window.iter().map(|&sample| f64::from(sample)));
        let both: f64 = window.iter().zip(&sweep).map(|(&heard, given)| f64::from(heard) * given).sum();
        (here > 0.0).then(|| both / (here * given))
    };
    let (late, likeness) = (0..=MOST)
        .filter_map(|late| Some((late, alike(late)?)))
        .max_by(|(_, a), (_, b)| a.total_cmp(b))?;
    // The sweep itself comes back all but whole; what is half like it is
    // something else.
    (likeness > 0.9).then_some(late as i64)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn heard(late: usize, gain: f32) -> Vec<f32> {
        let mut heard = vec![0.0; late];
        heard.extend(sweep().iter().map(|&sample| f32::from(sample) * gain));
        heard
    }

    #[test]
    fn the_front_is_heard_to_the_sample() {
        for late in [0, 1, 1024, 1600, 2048, 2112, MOST] {
            assert_eq!(heard_late(&heard(late, 1.0)), Some(late as i64));
            assert_eq!(heard_late(&heard(late, 0.3)), Some(late as i64), "a quieter one at {late}");
        }
    }

    #[test]
    fn what_is_not_the_sweep_is_no_answer() {
        assert_eq!(heard_late(&[]), None, "nothing came back");
        assert_eq!(heard_late(&vec![0.0; FRAMES]), None, "silence");
        let tone: Vec<f32> = (0..FRAMES).map(|at| libm::sinf(at as f32 * 0.2) * 9000.0).collect();
        assert_eq!(heard_late(&tone), None, "a tone that stands still");
        assert_eq!(heard_late(&heard(MOST + 600, 1.0)), None, "later than any front");
    }
}
