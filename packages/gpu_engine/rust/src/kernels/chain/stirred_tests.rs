//! The law that reads each pixel from where a noise pushes it — fx Turbulent
//! Displace — on a real GPU, by what the papers it is from say, worked out
//! here in reals: the noise `clouds_tests` has, and how steep that is by how
//! much more there is a little farther.

use super::clouds_tests::{Lattice, noise_at, place_on, table_of};
use super::moved_tests::ink;
use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::blur::stirred::{STIRRED_NAMED, STIRRED_WORDS, stirred_words};
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::LATTICE_WORDS;
use crate::testing::assert_pinned;

/// A moment that comes round by itself.
const ENDLESS: u32 = 1 << 16;

/// What a noise says: how far across and down, how steep it is, or that a
/// quarter turned.
const EACH: u32 = 0;
const SLOPE: u32 = 1;
const TURNED: u32 = 2;

/// What holds the picture still, of a paper of 200 x 180 (kept.wgsl).
const LEFT: u32 = 16;
const TOP: u32 = 32;
const RIGHT: u32 = 64;
const BOTTOM: u32 = 128;
const MIDDLE: u32 = 256;

/// A stir as the app names it, told in plain numbers.
#[derive(Clone)]
struct Stir {
    /// In cells of time.
    moment: f64,
    round: u32,
    what: u32,
    /// How far one noise pushes a pixel, in pixels.
    far: [f64; 2],
    sides: u32,
    /// How far from there a move is whole again.
    over: f64,
    noises: Vec<Lattice>,
}

impl Stir {
    /// Of two noises, cells of forty pixels and of twenty.
    fn plain(what: u32) -> Self {
        Self {
            moment: 0.7,
            round: ENDLESS,
            what,
            far: if what == EACH { [30.0, 30.0] } else { [10.0, 10.0] },
            sides: 0,
            over: 40.0,
            noises: vec![
                ([0.025, 0.0, 0.3, 0.0, 0.025, -0.2], 0.0, 1.0),
                ([0.05, 0.0, 7.7, 0.0, 0.05, -70.4], 0.618, 0.5),
            ],
        }
    }

    fn words(&self) -> [u32; STIRRED_NAMED] {
        let parts = |of: f64, whole: f64| (of * whole).round() as i64 as u32;
        let steep = if self.what == EACH { 1.3 } else { 4.03 };
        let most = steep * self.noises.iter().map(|noise| noise.2).sum::<f64>();
        let reach = self.far.map(|far| (far.abs() * most).ceil() as u32 + 2);
        let mut words = vec![parts(self.moment, 65536.0), self.round, self.what, self.noises.len() as u32];
        words.extend(self.far.map(|far| parts(far, 1024.0)));
        let at = if self.sides == MIDDLE { [100.0, 90.0, 0.5, 0.5] } else { [0.0, 0.0, 200.0, 180.0] };
        words.push(self.sides);
        words.extend(at.map(|at| parts(at - 0.5, 1024.0)));
        words.extend([parts(1.0 / self.over, 16_777_216.0); 2]);
        words.extend(reach);
        words.extend(self.noises.iter().flat_map(table_of));
        words.resize(STIRRED_NAMED, 0);
        words.try_into().expect("a stir's words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Stirred(stirred_words(self.words()).expect("a stir")))
    }

    /// How far from itself the pixel (`x`, `y`) is read.
    fn by(&self, x: i32, y: i32) -> [f64; 2] {
        let mut told = [0.0, 0.0];
        for noise in &self.noises {
            let place = place_on(noise, x, y, self.moment);
            let a_step = |way: usize| {
                let on = |by: f64| {
                    let mut place = place;
                    place[way] += by;
                    noise_at(place, self.round)[0]
                };
                (on(1e-5) - on(-1e-5)) / 2e-5
            };
            let one = match self.what {
                EACH => noise_at(place, self.round),
                SLOPE => [a_step(0), a_step(1)],
                _ => [-a_step(1), a_step(0)],
            };
            told = [0, 1].map(|way| told[way] + one[way] * noise.2);
        }
        let kept = self.kept(f64::from(x) + 0.5, f64::from(y) + 0.5);
        [0, 1].map(|way| told[way] * self.far[way] * kept)
    }

    /// How much of its move is left there, a pixel told by its middle.
    fn kept(&self, x: f64, y: f64) -> f64 {
        let mut off = f64::INFINITY;
        for (side, away) in [(LEFT, x), (TOP, y), (RIGHT, 200.0 - x), (BOTTOM, 180.0 - y)] {
            if self.sides & side != 0 {
                off = off.min(away);
            }
        }
        if self.sides == MIDDLE {
            off = (x - 100.0).hypot(y - 90.0);
        }
        let part = (off / self.over).clamp(0.0, 1.0);
        part * part * (3.0 - 2.0 * part)
    }
}

/// `stir` over a slope that says where each of its pixels lies: each is read
/// from where the papers push it to, and some so far as `most` at the least.
fn stand(said: &str, stir: &Stir, most: f64) {
    // The tiles run from -128 to 256 across, and to 256 down.
    let slope = |x: i32, y: i32| rgba((x + 64).clamp(0, 255) as u32, y.clamp(0, 255) as u32, 0, 255);
    let out = held(&chained(tiles(slope), &[stir.op()]).expect("chain"));
    let (mut farthest, mut seen) = (0.0f64, 0);
    for ((x, y), out) in pixels().zip(out) {
        let [across, down] = stir.by(x, y);
        let place = [f64::from(x) + across, f64::from(y) + down];
        if !(-64.0..=191.0).contains(&place[0]) || !(0.0..=255.0).contains(&place[1]) {
            continue;
        }
        let [red, green, _, alpha] = out.to_le_bytes();
        assert_eq!(alpha, 255, "{said} at {x},{y}");
        for (there, says) in [(red, place[0] + 64.0), (green, place[1])] {
            assert!((f64::from(there) - says).abs() < 0.6, "{said} at {x},{y}: {there} for {says}");
        }
        farthest = farthest.max(across.hypot(down));
        seen += 1;
    }
    assert!(seen > 40_000 && farthest > most, "{said}: {seen} seen, {farthest} the farthest");
}

/// By each of what a noise says, across and down as far as is told.
#[test]
fn a_pixel_is_read_from_where_the_noise_pushes_it() {
    for what in [EACH, SLOPE, TURNED] {
        stand(&format!("by {what}"), &Stir::plain(what), 20.0);
        stand(&format!("back by {what}"), &Stir { far: [-12.0, 5.0], ..Stir::plain(what) }, 8.0);
        stand(&format!("coming round by {what}"), &Stir { moment: 2.75, round: 3, ..Stir::plain(what) }, 20.0);
    }
    stand("down alone", &Stir { far: [0.0, 30.0], ..Stir::plain(EACH) }, 15.0);
}

/// None of its move at what holds it, and all of it so far from there.
#[test]
fn a_stir_is_let_go_of_where_it_is_held() {
    for sides in [LEFT | TOP | RIGHT | BOTTOM, LEFT, TOP, RIGHT, BOTTOM, TOP | BOTTOM, MIDDLE] {
        stand(&format!("held by {sides}"), &Stir { sides, ..Stir::plain(EACH) }, 15.0);
    }
}

/// What lies between four pixels is so, premultiplied, and nothing past them;
/// pushed nowhere each is as it was.
#[test]
fn a_stir_of_nothing_leaves_a_picture_as_it_was() {
    let still = Stir { far: [0.0, 0.0], ..Stir::plain(EACH) };
    let out = held(&chained(tiles(ink), &[still.op()]).expect("chain"));
    for ((x, y), out) in pixels().zip(out) {
        assert_eq!(out, ink(x, y), "({x}, {y})");
    }
}

#[test]
fn a_stir_past_what_its_sums_hold_is_refused() {
    let share = |at: usize| STIRRED_WORDS + at * (LATTICE_WORDS + 1) + LATTICE_WORDS;
    let whole = Stir { sides: MIDDLE, ..Stir::plain(TURNED) }.words();
    assert!(stirred_words(whole).is_some());
    // One and a half times that is 2^28: five times as much is still a word.
    let most: u32 = 178_956_970;
    let farthest = [most, most.wrapping_neg(), (1 << 20) - 1];
    let mut far = whole;
    for (at, word) in [4, 5, 13].into_iter().zip(farthest) {
        far[at] = word;
    }
    assert!(stirred_words(far).is_some(), "as its words say");
    let refused = [
        (1, 0),
        (2, 3),
        (3, 0),
        (3, 11),
        (6, LEFT | MIDDLE),
        (6, 1),
        (6, 512),
        (7, 1 << 30),
        (10, (1u32 << 30).wrapping_neg()),
        (11, 0),
        (12, u32::MAX),
        (14, 1 << 20),
        (13, 1 << 20),
        (4, most + 1),
        (5, (most + 1).wrapping_neg()),
        (share(0) - 1, 65536),
        (share(0), 65537),
    ];
    for (at, past) in refused {
        let mut words = whole;
        words[at] = past;
        assert!(stirred_words(words).is_none(), "word {at} of {past}");
    }
}

/// 📌: a stir the same on any device, whoever draws it.
#[test]
fn every_device_runs_the_pinned_stirs() {
    let all = [
        Stir { sides: LEFT | TOP | RIGHT | BOTTOM, ..Stir::plain(EACH) },
        Stir { moment: 1.2, round: 3, sides: MIDDLE, ..Stir::plain(SLOPE) },
        Stir { far: [6.0, -9.0], ..Stir::plain(TURNED) },
    ];
    let ops: Vec<_> = all.iter().map(Stir::op).collect();
    let out = held(&chained(tiles(ink), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/stirred", &bytes);
}
