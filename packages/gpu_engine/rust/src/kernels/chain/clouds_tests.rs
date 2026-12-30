//! Clouds over a picture — fx Fractal Noise —, on a real GPU, by what the
//! papers they are from say, worked out here in reals: Perlin's noise as his
//! reference has it ("Improving Noise", 2002) but for its slopes, and the
//! sums over it.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{CLOUDS_NAMED, CLOUDS_WORDS, LATTICE_WORDS, clouds_words};
use crate::testing::assert_pinned;

/// Laid by themselves, the picture's colour gone.
pub(super) const ALONE: u32 = 32;
/// A moment that comes round by itself.
pub(super) const ENDLESS: u32 = 1 << 16;

/// The kinds of clouds.
const SUMMED: u32 = 0;
const TURBULENT: u32 = 1;
const RIDGED: u32 = 2;

/// What becomes of what is past black and white.
pub(super) const CLIP: u32 = 0;
pub(super) const PRESSED: u32 = 1;
pub(super) const BACK: u32 = 2;
pub(super) const TURNED: u32 = 4;

/// One lattice in cells: a pixel across, a pixel down and the first one, both
/// ways; how far on in time it is; and how much of it goes in.
pub(super) type Lattice = ([f64; 6], f64, f64);

/// Clouds as the app names them, told in plain numbers.
#[derive(Clone)]
pub(super) struct Clouds {
    /// In cells of time.
    moment: f64,
    round: u32,
    kind: u32,
    noises: Vec<Lattice>,
    pub(super) strong: f64,
    pub(super) bright: f64,
    past: u32,
    blend: u32,
    laid: f64,
}

impl Clouds {
    /// Of one noise, a cell twenty pixels wide.
    fn plain(kind: u32) -> Self {
        Self {
            moment: 0.4,
            round: ENDLESS,
            kind,
            noises: vec![([0.05, 0.0, 0.3, 0.0, 0.05, -0.2], 0.0, 1.0)],
            strong: 1.0,
            bright: 0.0,
            past: CLIP,
            blend: ALONE,
            laid: 1.0,
        }
    }

    /// Of three, each finer than the one before, turned and moved.
    pub(super) fn deep(kind: u32) -> Self {
        let noises = vec![
            ([0.031, 0.007, -4.2537, -0.007, 0.031, 1.5071], 0.0, 0.8),
            ([0.06, 0.02, 9.1253, -0.02, 0.06, -70.7531], 0.618, 0.5),
            ([0.17, -0.03, 3.5033, 0.03, 0.17, 12.0047], 0.236, 0.3),
        ];
        Self { noises, ..Self::plain(kind) }
    }

    pub(super) fn words(&self) -> [u32; CLOUDS_NAMED] {
        let parts = |of: f64, whole: f64| (of * whole).round() as i64 as u32;
        let mut words = vec![
            parts(self.moment, 65536.0),
            self.round,
            self.kind,
            self.noises.len() as u32,
            parts(self.strong, 65536.0),
            parts(self.bright, 65535.0),
            self.past,
            self.blend,
            parts(self.laid, 65535.0),
        ];
        words.extend(self.noises.iter().flat_map(table_of));
        words.resize(CLOUDS_NAMED, 0);
        words.try_into().expect("the clouds' words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Clouds(clouds_words(self.words()).expect("clouds")))
    }

    /// The grey they make at (`x`, `y`), 0 … 1.
    pub(super) fn grey(&self, x: i32, y: i32) -> f64 {
        let at = |noise: &Lattice| noise_at(place_on(noise, x, y, self.moment), self.round)[0];
        let noises = self.noises.iter().map(|noise| (at(noise), noise.2));
        let far = match self.kind {
            SUMMED => noises.map(|(far, share)| far * share).sum::<f64>(),
            TURBULENT => noises.map(|(far, share)| (2.0 * far.abs()).min(1.0) * share).sum::<f64>() - 0.5,
            _ => {
                let (mut sum, mut bright) = (0.0, 1.0);
                for (far, share) in noises {
                    let ridge = (1.0 - (2.0 * far.abs()).min(1.0)).powi(2) * bright;
                    bright = f64::min(2.0 * ridge, 1.0);
                    sum += ridge * share;
                }
                sum - 0.5
            }
        };
        toned(far, self.strong, self.bright, self.past)
    }
}

/// The grey, 0 … 1, of what lies `far` from the middle, `strong` times that
/// and so much `bright`er, and `past` black and white as is told.
pub(super) fn toned(far: f64, strong: f64, bright: f64, past: u32) -> f64 {
    let far = far * strong + bright;
    let held = match past & 3 {
        CLIP => (0.5 + far).clamp(0.0, 1.0),
        PRESSED => 0.5 + 0.5 * (2.0 * far) / (1.0 + (2.0 * far).abs()),
        _ => {
            let there = (0.5 + far).abs() % 2.0;
            there.min(2.0 - there)
        }
    };
    if past & TURNED == 0 { held } else { 1.0 - held }
}

/// The words of one `Lattice`, and of how much of it goes in.
pub(super) fn table_of((cells, ahead, share): &Lattice) -> [u32; LATTICE_WORDS + 1] {
    let mut words = [0; LATTICE_WORDS + 1];
    for (at, entry) in cells.iter().enumerate() {
        let entry = (entry * 2f64.powi(32)).round() as i64;
        [words[2 * at], words[2 * at + 1]] = [entry as u32, (entry >> 32) as u32];
    }
    [words[LATTICE_WORDS - 1], words[LATTICE_WORDS]] = [ahead, share].map(|part| (part * 65536.0).round() as u32);
    words
}

/// Where the pixel (`x`, `y`) lies on a lattice at a `moment`, in cells.
pub(super) fn place_on((cells, ahead, _): &Lattice, x: i32, y: i32, moment: f64) -> [f64; 3] {
    let side = |at: usize| cells[at] * f64::from(x) + cells[at + 1] * f64::from(y) + cells[at + 2];
    [side(0), side(3), moment + ahead]
}

/// The two noises at a `place` of a lattice whose time comes `round`, as
/// Perlin's reference works one out.
pub(super) fn noise_at(place: [f64; 3], round: u32) -> [f64; 2] {
    let [x, y, z] = place.map(|side| side - side.floor());
    let [u, v, w] = [x, y, z].map(|t| t * t * t * (t * (t * 6.0 - 15.0) + 10.0));
    let node = place.map(|side| side.floor() as i64);
    [0, 1].map(|which| {
        let corner = |i: i64, j: i64, k: i64| {
            let time = (node[2] + k).rem_euclid(i64::from(round)) as u32;
            let slope = slope(drawn([(node[0] + i) as u32, (node[1] + j) as u32, time])[which]);
            slope[0] * (x - i as f64) + slope[1] * (y - j as f64) + slope[2] * (z - k as f64)
        };
        let lerp = |t: f64, a: f64, b: f64| a + t * (b - a);
        let face = |k: i64| {
            lerp(v, lerp(u, corner(0, 0, k), corner(1, 0, k)), lerp(u, corner(0, 1, k), corner(1, 1, k)))
        };
        lerp(w, face(0), face(1))
    })
}

/// The slope a `number` says: five quarters of one across the plane, any way
/// round it, and of 9/16 into time.
fn slope(number: u32) -> [f64; 3] {
    let part = f64::from(number >> 19) / 8192.0;
    let way = |by: u32| if number >> by & 1 == 0 { 1.25 } else { -1.25 };
    [way(16) * (1.0 - part * part), way(17) * (2.0 * part - part * part), way(18) * 9.0 / 16.0]
}

/// drawn.wgsl's `drawn_numbers`, for one key.
pub(super) fn drawn(from: [u32; 3]) -> [u32; 3] {
    let mut v = from.map(|v| v.wrapping_mul(1_664_525).wrapping_add(1_013_904_223));
    let stir = |v: &mut [u32; 3]| {
        for at in 0..3 {
            v[at] = v[at].wrapping_add(v[(at + 1) % 3].wrapping_mul(v[(at + 2) % 3]));
        }
    };
    stir(&mut v);
    v = v.map(|v| v ^ v >> 16);
    stir(&mut v);
    v
}

pub(super) fn through(pixel: fn(i32, i32) -> u32, op: Op<'static>) -> impl Iterator<Item = ((i32, i32), u32)> {
    pixels().zip(held(&chained(tiles(pixel), &[op]).expect("chain")))
}

pub(super) fn white(_: i32, _: i32) -> u32 {
    rgba(255, 255, 255, 255)
}

/// `clouds` as they are worked out, to a byte's own rounding and a tenth of
/// one more as often as they are strong — twice that folded, and twice again
/// squared —, whose greys run over `runs` of 255 at the least.
fn stand(said: &str, clouds: &Clouds, runs: u32) {
    let close = 0.5 + 0.1 * clouds.strong.max(1.0) * f64::from(1 << clouds.kind);
    let [mut least, mut most] = [255, 0];
    for ((x, y), out) in through(white, clouds.op()) {
        let [red, green, blue, alpha] = out.to_le_bytes();
        assert_eq!([green, blue, alpha], [red, red, 255], "{said} at {x},{y}");
        let says = clouds.grey(x, y) * 255.0;
        assert!((f64::from(red) - says).abs() < close, "{said} at {x},{y}: {red} for {says}");
        [least, most] = [least.min(u32::from(red)), most.max(u32::from(red))];
    }
    assert!(most - least >= runs, "{said}: from {least} to {most}");
}

/// Each kind of clouds, of one noise and of three.
#[test]
fn clouds_are_as_their_papers_say_by_every_kind() {
    for kind in [SUMMED, TURBULENT, RIDGED] {
        stand(&format!("one noise by {kind}"), &Clouds::plain(kind), 100);
        stand(&format!("three by {kind}"), &Clouds::deep(kind), 100);
    }
}

/// On and on as their moment does, and round again where they are told to.
#[test]
fn clouds_go_on_by_their_moment() {
    let mut seen = Vec::new();
    for (moment, round) in
        [(0.25, ENDLESS), (0.75, ENDLESS), (3.4, ENDLESS), (65535.5, ENDLESS), (2.75, 3), (4.5, 5), (0.5, 1)]
    {
        let clouds = Clouds { moment, round, ..Clouds::deep(SUMMED) };
        stand(&format!("at {moment} of {round}"), &clouds, 100);
        seen.push(held(&chained(tiles(white), &[clouds.op()]).expect("chain")));
    }
    for (one, other) in seen.iter().enumerate().flat_map(|(at, one)| seen[..at].iter().map(move |other| (one, other))) {
        assert_ne!(one, other);
    }
}

/// Past black and white they are cut off, pressed or turned back, and white
/// for black where they are turned.
#[test]
fn clouds_end_at_black_and_white_as_they_are_told() {
    for past in [CLIP, PRESSED, BACK, CLIP | TURNED, PRESSED | TURNED, BACK | TURNED] {
        for (strong, bright) in [(3.0, 0.0), (0.5, 0.2), (0.5, -0.3), (12.0, 1.5)] {
            let clouds = Clouds { past, strong, bright, ..Clouds::plain(SUMMED) };
            stand(&format!("{strong} strong and {bright} bright by {past}"), &clouds, 30);
        }
    }
}

/// As clear as the picture is and leaving it so, as much of them as is said.
#[test]
fn clouds_lie_on_the_picture_alone() {
    let picture = |x: i32, y: i32| if y < 40 { 0 } else { rgba(200, 100, 20, if x < 60 { 255 } else { 102 }) };
    let clouds = Clouds { laid: 0.6, blend: mode::NORMAL, ..Clouds::deep(TURBULENT) };
    for ((x, y), out) in through(picture, clouds.op()) {
        let [red, green, blue, alpha] = out.to_le_bytes().map(f64::from);
        let was = picture(x, y).to_le_bytes().map(f64::from);
        assert_eq!(alpha, was[3], "at {x},{y}");
        if alpha == 0.0 {
            continue;
        }
        for (there, was) in [red, green, blue].into_iter().zip(was) {
            let says = clouds.grey(x, y) * 255.0 * 0.6 + was * 0.4;
            assert!((there - says).abs() < 1.5, "at {x},{y}: {there} for {says}");
        }
    }
    // By themselves they are as clear as that and as much of them.
    let alone = Clouds { blend: ALONE, ..clouds };
    for ((x, y), out) in through(picture, alone.op()) {
        let says = f64::from(picture(x, y) >> 24) * 0.6;
        assert!((f64::from(out >> 24) - says).abs() <= 0.5, "at {x},{y}");
    }
}

/// A place comes round past 2^32 cells, where a pixel is many cells wide and
/// far off, as it does nearer: the noise lies about its middle, a quarter of
/// all there is off it.
#[test]
fn clouds_of_cells_past_counting_are_drawn_still() {
    let mut clouds = Clouds::plain(SUMMED);
    clouds.noises[0].0 = [1e6 + 0.375, 3.5, 1e9 + 0.25, -7.25, 2e6 + 0.125, -2e9];
    let out = held(&chained(tiles(white), &[clouds.op()]).expect("chain"));
    let greys: Vec<f64> = out.iter().map(|out| f64::from(out & 255)).collect();
    let mean = greys.iter().sum::<f64>() / greys.len() as f64;
    let off = (greys.iter().map(|grey| (grey - mean).powi(2)).sum::<f64>() / greys.len() as f64).sqrt();
    assert!((mean - 127.5).abs() < 2.0 && (50.0..80.0).contains(&off), "{mean} and {off} off it");
}

#[test]
fn clouds_past_what_their_sums_hold_are_refused() {
    let share = |at: usize| CLOUDS_WORDS + at * (LATTICE_WORDS + 1) + LATTICE_WORDS;
    let mut most = Clouds::plain(SUMMED).words();
    let whole = [u32::MAX, ENDLESS, RIDGED, 20, (1 << 23) - 1, (1 << 23) - 1, BACK | TURNED, ALONE, 65535];
    most[..CLOUDS_WORDS].copy_from_slice(&whole);
    for at in 0..20 {
        [most[share(at) - 1], most[share(at)]] = [65535, 65536];
    }
    assert!(clouds_words(most).is_some());
    let refused = [
        (1, 0),
        (1, ENDLESS - 1),
        (1, ENDLESS + 1),
        (2, RIDGED + 1),
        (3, 0),
        (3, 21),
        (4, 1 << 23),
        (5, 1 << 23),
        (5, (1u32 << 23).wrapping_neg()),
        (6, 3),
        (6, 8),
        (7, 0),
        (8, 65536),
        (share(0) - 1, 65536),
        (share(19) - 1, 65536),
        (share(0), 65537),
        (share(19), 65537),
    ];
    for (at, past) in refused {
        let mut words = most;
        words[at] = past;
        assert!(clouds_words(words).is_none(), "word {at} of {past}");
    }
}

/// 📌: clouds the same on any device, whoever draws them.
#[test]
fn every_device_lays_the_pinned_clouds() {
    let picture = |x: i32, y: i32| {
        let ramp = |v: i32| (v & 255) as u32;
        rgba(ramp(x * 3), ramp(y * 2), ramp(x + y), ramp(255 - x / 2))
    };
    let all = [
        Clouds { moment: 1.3, blend: mode::NORMAL, laid: 0.9, ..Clouds::deep(SUMMED) },
        Clouds { moment: 2.6, round: 3, past: PRESSED, strong: 1.7, blend: mode::NORMAL, laid: 0.7, ..Clouds::deep(RIDGED) },
        Clouds { past: BACK | TURNED, strong: 2.5, blend: mode::MULTIPLY, laid: 0.5, ..Clouds::deep(TURBULENT) },
        Clouds { strong: 1.2, bright: 0.1, blend: mode::NORMAL, laid: 0.4, ..Clouds::plain(SUMMED) },
    ];
    let ops: Vec<_> = all.iter().map(Clouds::op).collect();
    let out = held(&chained(tiles(picture), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/clouds", &bytes);
}
