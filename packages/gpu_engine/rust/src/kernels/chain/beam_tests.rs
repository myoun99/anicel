//! A soft line of two colours over a picture — fx Beam — and an ellipse's
//! outline — fx Ellipse — on a real GPU, by what the head of beam.wgsl says,
//! worked out in doubles the long way: the disc a pixel goes by looked for
//! all along the line, the nearest place of an outline all round it.

use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::blend::mode;
use crate::kernels::effects::tests::rgba;
use crate::kernels::effects::{BEAM_NAMED, beam_words};
use crate::kernels::shared::sixteen_bit;
use crate::testing::assert_pinned;

/// Laid by itself, the picture gone.
const ALONE: u32 = 32;
/// Its lines are the quarter of an ellipse right of its middle and under it.
const MIRRORED: u32 = 256;
const LINES: usize = 64;

/// A paper inside the tiles, some of each side past it.
const PAPER: [i32; 4] = [-100, 10, 240, 250];

const INSIDE: [f64; 3] = [190.0, 250.0, 185.0];
const OUTSIDE: [f64; 3] = [25.0, 25.0, 150.0];

type Place = [f64; 2];

#[derive(Clone, Copy)]
enum Goes {
    /// From its place to one so far from it.
    To(Place),
    /// About its place, so far from it across and down.
    Round(Place),
}

/// A beam as the app means it, in pixels: half how thick it is where it
/// begins and where it ends, and how much of that its softness goes.
#[derive(Clone, Copy)]
struct Beam {
    blend: u32,
    place: Place,
    goes: Goes,
    half: Place,
    soft: f64,
}

impl Beam {
    /// One by itself.
    fn of(place: Place, goes: Goes, half: Place, soft: f64) -> Self {
        Self { blend: ALONE, place, goes, half, soft }
    }

    /// How wide an edge is there: a pixel's own and the softness's.
    fn edge(&self, half: f64) -> f64 {
        (1.0 / 12.0 + (self.soft * half / 3.0).powi(2)).sqrt()
    }

    /// And of one between its two ends, as much wider as it is thicker.
    fn edge_between(&self, half: f64) -> f64 {
        let [from, to] = self.half;
        let on = if from == to { 0.0 } else { (half - from) / (to - from) };
        self.edge(from) + (self.edge(to) - self.edge(from)) * on
    }

    fn thickest(&self) -> f64 {
        self.half[0].max(self.half[1])
    }

    /// How much of a pixel lies in, `far` in from an edge where it is the
    /// thickest: of a Gaussian over it, a pixel's mean.
    fn past(&self, far: f64) -> f64 {
        let sigma = self.soft * self.thickest() / 3.0;
        if sigma < 0.01 {
            return (far + 0.5).clamp(0.0, 1.0);
        }
        let up_to = |x: f64| {
            let z = x / sigma;
            let below = 0.5 * libm::erfc(-z / std::f64::consts::SQRT_2);
            sigma * (z * below + (-z * z / 2.0).exp() / std::f64::consts::TAU.sqrt())
        };
        up_to(far + 0.5) - up_to(far - 0.5)
    }

    /// The table's numbers: from `reach` before an edge to as far past it.
    fn told(&self, reach: f64) -> Vec<u32> {
        (0..=64).map(|at| sixteen_bit(self.past(reach * (f64::from(at) / 32.0 - 1.0)))).collect()
    }

    /// Where its lines begin and end.
    fn outline(&self) -> Vec<Place> {
        match self.goes {
            Goes::To(end) => vec![[0.0; 2], end],
            Goes::Round([across, down]) => (0..=LINES)
                .map(|at| {
                    let turn = std::f64::consts::FRAC_PI_2 * at as f64 / LINES as f64;
                    [across * turn.cos(), down * turn.sin()]
                })
                .collect(),
        }
    }

    fn words(&self) -> [u32; BEAM_NAMED] {
        let parts = |pixels: f64| (pixels * 1024.0).round() as i32 as u32;
        let colour = |of: [f64; 3]| of[0] as u32 | (of[1] as u32) << 8 | (of[2] as u32) << 16;
        let outline = self.outline();
        let long = |from: Place, to: Place| (to[0] - from[0]).hypot(to[1] - from[1]);
        // One line alone thickens as it goes.
        let whole = if outline.len() == 2 { long(outline[0], outline[1]).max(1.0) } else { 1.0 };
        let thickens = (self.half[1] - self.half[0]) / whole;
        let edges = self.half.map(|half| self.edge(half) * 4096.0);
        let widens = (edges[1] - edges[0]) / (whole * 1024.0);
        let by = |more: f64| (more * f64::from(1 << 20)) as i32 as u32;
        let reach = 0.5 + self.soft * self.thickest() * 1.2;
        let mirrored = if matches!(self.goes, Goes::Round(_)) { MIRRORED } else { 0 };
        let mut words = vec![self.blend, colour(INSIDE), colour(OUTSIDE), (outline.len() - 1) as u32 | mirrored];
        words.extend(PAPER.map(|side| side as u32));
        words.extend(self.place.map(parts));
        words.extend([parts(self.half[0]), by(thickens), by(thickens / (1.0 - thickens * thickens).sqrt())]);
        words.extend([edges[0] as u32, by(widens), edges[0].max(edges[1]).ceil() as u32]);
        words.extend([parts(-reach), (32.0 / reach * f64::from(1 << 24)).round() as u32]);
        words.extend(self.told(reach));
        for pair in outline.windows(2) {
            let far = long(pair[0], pair[1]);
            words.extend(pair[0].map(parts));
            let way = [0, 1].map(|at| if far == 0.0 { f64::from(1 - at) } else { (pair[1][at as usize] - pair[0][at as usize]) / far });
            words.extend(way.map(|way| (way * f64::from(1 << 30)).round() as i32 as u32));
            words.push(parts(far));
        }
        words.resize(BEAM_NAMED, 0);
        words.try_into().expect("a beam's words")
    }

    fn op(&self) -> Op<'static> {
        Op::Colour(Colour::Beam(beam_words(self.words()).expect("a beam")))
    }

    /// How far the middle of the disc `at` goes by lies, and half how thick
    /// it is there: of all there are along it the one it lies the deepest in.
    fn nearest(&self, at: Place) -> (f64, f64) {
        let disc = |on: f64| {
            let (place, half) = match self.goes {
                Goes::To(end) => ([end[0] * on, end[1] * on], self.half[0] + (self.half[1] - self.half[0]) * on),
                Goes::Round([across, down]) => {
                    let turn = std::f64::consts::FRAC_PI_2 * on;
                    ([across * turn.cos(), down * turn.sin()], self.half[0])
                }
            };
            ((at[0] - place[0]).hypot(at[1] - place[1]), half)
        };
        let deep = |on: f64| disc(on).1 - disc(on).0;
        let (mut from, mut to) = (0.0, 1.0);
        // It gets deeper up to one place and no more after it.
        while to - from > 1e-9 {
            let (a, b) = (from + (to - from) / 3.0, to - (to - from) / 3.0);
            if deep(a) < deep(b) { from = a } else { to = b }
        }
        disc(from)
    }

    /// The straight pixel of it at (`x`, `y`), of 255 each.
    fn shown(&self, x: i32, y: i32) -> [f64; 4] {
        let at = [f64::from(x) + 0.5 - self.place[0], f64::from(y) + 0.5 - self.place[1]];
        let (far, half) = self.nearest(if let Goes::Round(_) = self.goes { at.map(f64::abs) } else { at });
        let wider = self.edge(self.thickest()) / self.edge_between(half);
        let taken = self.past((half - far) * wider) - self.past((-half - far) * wider);
        // What it covers of the line, a hundredth at a time.
        let (from, to) = ((far - 0.5).clamp(-half, half), (far + 0.5).min(half));
        let out = (0..100).map(|part| (from + (to - from) * (f64::from(part) + 0.5) / 100.0).abs()).sum::<f64>() / 100.0;
        let colour = |at: usize| INSIDE[at] + (OUTSIDE[at] - INSIDE[at]) * out / half;
        [colour(0), colour(1), colour(2), 255.0 * taken]
    }
}

/// Every pixel of `pixel` through `op`.
fn through(pixel: fn(i32, i32) -> u32, op: Op<'static>) -> impl Iterator<Item = ((i32, i32), u32)> {
    pixels().zip(held(&chained(tiles(pixel), &[op]).expect("chain")))
}

fn on_the_paper(x: i32, y: i32) -> bool {
    (PAPER[0]..PAPER[2]).contains(&x) && (PAPER[1]..PAPER[3]).contains(&y)
}

fn channel(pixel: u32, at: usize) -> f64 {
    f64::from(pixel >> (8 * at) & 255)
}

fn grey(_: i32, _: i32) -> u32 {
    rgba(100, 100, 100, 255)
}

fn beams() -> Vec<Beam> {
    use Goes::{Round, To};
    vec![
        Beam::of([-60.0, 100.0], To([204.8, 0.0]), [4.0, 4.0], 0.5),
        Beam::of([-40.25, 60.5], To([190.0, 122.75]), [15.0, 5.0], 1.0),
        Beam::of([200.0, 230.0], To([-90.5, -200.0]), [3.0, 40.0], 0.0),
        Beam::of([-90.0, 30.0], To([300.0, 11.0]), [0.2, 0.2], 0.5),
        Beam::of([-90.0, 40.0], To([310.0, 190.0]), [12.0, 0.1], 0.6),
        Beam::of([50.0, 128.0], To([0.0, 0.0]), [20.0, 20.0], 0.3),
        // As steep as may be.
        Beam::of([20.0, 200.0], To([60.0, -80.0]), [2.0, 98.0], 0.1),
        Beam::of([70.0, 128.5], Round([90.0, 60.0]), [4.0, 4.0], 0.5),
        Beam::of([30.0, 130.0], Round([25.0, 140.0]), [0.4, 0.4], 1.0),
        Beam::of([100.0, 100.0], Round([0.0, 0.0]), [30.0, 30.0], 0.8),
        Beam::of([60.0, 120.0], Round([150.0, 8.0]), [30.0, 30.0], 0.0),
        Beam::of([60.0, 120.0], Round([0.0, 70.0]), [6.0, 6.0], 0.2),
    ]
}

/// By itself a beam is its two colours, as opaque as it is there, on the
/// paper alone.
#[test]
fn a_beam_by_itself_is_as_its_head_says() {
    for (which, beam) in beams().into_iter().enumerate() {
        let [mut soft, mut whole] = [0; 2];
        for ((x, y), out) in through(grey, beam.op()) {
            let says = beam.shown(x, y);
            let alpha = if on_the_paper(x, y) { says[3] } else { 0.0 };
            let there = channel(out, 3);
            // Up to a hundredth of a pixel are an outline's lines inside it.
            assert!((there - alpha).abs() < 2.5, "beam {which} at {x},{y}: {there} for {alpha}");
            soft += i32::from(there > 0.0 && there < 255.0);
            // Three sigmas in is all but a hundredth of it.
            whole += i32::from(there >= 254.0);
            if there < 128.0 {
                continue;
            }
            for (at, says) in says[..3].iter().enumerate() {
                let there = channel(out, at);
                assert!((there - says).abs() < 1.5, "beam {which} at {x},{y}, {at}: {there} for {says}");
            }
        }
        assert!(soft > 10, "beam {which} has {soft} soft pixels");
        // One under a pixel thick is nowhere whole.
        assert_eq!(whole > 0, beam.thickest() > 0.5, "beam {which}");
    }
}

/// Over the picture it hides as much of that as it is opaque, and off the
/// paper the picture stands.
#[test]
fn a_beam_over_a_picture_hides_as_much_as_it_is_opaque() {
    let beam = Beam { blend: mode::NORMAL, ..beams()[1] };
    for ((x, y), out) in through(grey, beam.op()) {
        let says = beam.shown(x, y);
        let share = if on_the_paper(x, y) { says[3] / 255.0 } else { 0.0 };
        assert!((channel(out, 3) - 255.0).abs() < 0.5);
        for (at, colour) in says[..3].iter().enumerate() {
            let says = 100.0 + (colour - 100.0) * share;
            let there = channel(out, at);
            assert!((there - says).abs() < 1.2, "at {x},{y}, {at}: {there} for {says}");
        }
    }
}

/// A line four pixels thick along the edge between two rows of pixels is
/// four of them, and along the middle of one three and half of either next;
/// one a fifth of a pixel thick is a fifth of one.
#[test]
fn a_beam_covers_as_much_of_a_pixel_as_of_it_lies_there() {
    let column = |y: f64, half: f64| -> Vec<u32> {
        let beam = Beam::of([0.0, y], Goes::To([100.0, 0.0]), [half; 2], 0.0);
        through(grey, beam.op()).filter(|&((x, y), _)| x == 50 && (97..=103).contains(&y)).map(|(_, out)| out >> 24).collect()
    };
    assert_eq!(column(100.0, 2.0), [0, 255, 255, 255, 255, 0, 0]);
    assert_eq!(column(100.5, 2.0), [0, 128, 255, 255, 255, 128, 0]);
    assert_eq!(column(100.5, 0.1), [0, 0, 0, 51, 0, 0, 0]);
    assert_eq!(column(101.0, 0.1), [0, 0, 0, 25, 25, 0, 0]);
}

/// In the middle of a line its colour is the one inside, and at its edge the
/// one outside; one under a pixel thick is as much of either.
#[test]
fn a_thin_beam_is_as_much_of_either_colour() {
    let at = |half: f64, x: i32, y: i32| {
        let beam = Beam::of([0.0, 100.5], Goes::To([100.0, 0.0]), [half; 2], 0.0);
        through(grey, beam.op()).find(|&(at, _)| at == (x, y)).map(|(_, out)| [0, 1, 2].map(|c| channel(out, c))).expect("a pixel")
    };
    let near = |is: [f64; 3], share: f64| {
        (0..3).all(|c| (is[c] - INSIDE[c] - (OUTSIDE[c] - INSIDE[c]) * share).abs() < 2.0)
    };
    // A quarter of a pixel out on the mean, of forty.
    assert!(near(at(40.0, 50, 100), 0.25 / 40.0));
    assert!(near(at(40.0, 50, 120), 0.5));
    assert!(near(at(40.0, 50, 139), 39.0 / 40.0));
    assert!(near(at(1.0, 50, 100), 0.25));
    // As faint as it is a byte holds its colour no closer.
    let thin = at(0.4, 50, 100);
    assert!(near(thin, 0.5), "{thin:?}");
}

/// Where a beam is far softer at its other end an edge is told of many times
/// as far as it lies: thousands of pixels off it is past what a word holds,
/// and still nothing is there.
#[test]
fn a_beam_far_off_is_nowhere_however_thin_its_end() {
    for far in [4097.0, 3000.0] {
        let mut words = Beam::of([60.5 - far, 60.5], Goes::To([0.0, 0.0]), [1.0; 2], 0.0).words();
        // A sixteenth of a pixel wide here, and 64 where it is the widest.
        words[13] = 256;
        words[15] = 1 << 18;
        let op = Op::Colour(Colour::Beam(beam_words(words).expect("a beam")));
        assert!(through(grey, op).all(|(_, out)| out == 0), "{far}");
    }
}

#[test]
fn a_beam_past_what_its_sums_hold_is_refused() {
    let (near, far) = ((1u32 << 26) - 1, 1u32 << 26);
    let mut most = [0; BEAM_NAMED];
    most[..18].copy_from_slice(&[
        ALONE, 0x00ff_ffff, 0x00ff_ffff, MIRRORED + 64, 0, 0, 65535, 65535, near, near.wrapping_neg(), (1 << 21) - 1, 0,
        5 << 20, (1 << 22) - 1, 0, (1 << 22) - 1, near.wrapping_neg(), 64 << 24,
    ]);
    let line = 18 + 65;
    most[line..line + 5].copy_from_slice(&[near, near.wrapping_neg(), 1 << 30, (1u32 << 30).wrapping_neg(), (1 << 27) - 1]);
    assert!(beam_words(most).is_some());
    let refused = [
        (0, mode::NORMAL - 1),
        (1, 1 << 24),
        (2, 1 << 24),
        (3, MIRRORED),
        (3, 3),
        (3, 128),
        (3, 1 << 9 | 1),
        (4, 65535),
        (5, 65535),
        (6, 65536),
        (8, far),
        (9, far),
        (10, 1 << 21),
        (11, 1),
        (12, (5 << 20) + 1),
        (12, (5u32 << 20).wrapping_neg() - 1),
        (13, 0),
        (13, 1 << 22),
        (14, 1),
        (15, 1 << 22),
        (15, (1 << 22) - 2),
        (16, 0),
        (16, far),
        (17, 0),
        (18, 65536),
        (line, far),
        (line + 1, far),
        (line + 2, (1 << 30) + 1),
        (line + 3, (1 << 30) + 1),
        (line + 4, 1 << 27),
        (line + 5 * 63 + 4, 1 << 27),
    ];
    for (at, past) in refused {
        let mut words = most;
        words[at] = past;
        assert!(beam_words(words).is_none(), "word {at} of {past}");
    }
    // One that thins to under nothing, and one whose edge does.
    for (from, more) in [(10, 11), (13, 14)] {
        let mut thins = most;
        thins[from] = 1000;
        thins[more] = (1u32 << 20).wrapping_neg();
        assert!(beam_words(thins).is_none(), "word {more}");
    }
}

#[test]
fn every_device_draws_the_pinned_beams() {
    let ink = |x: i32, y: i32| {
        rgba((x * 7 & 255) as u32, (x * y & 255) as u32, (y * 5 & 255) as u32, 40 + (y & 127) as u32)
    };
    let ops: Vec<_> = [1, 4, 6, 7, 10].map(|which| Beam { blend: mode::NORMAL, ..beams()[which] }.op()).into();
    let out = held(&chained(tiles(ink), &ops).expect("chain"));
    let bytes: Vec<u8> = out.iter().flat_map(|word| word.to_le_bytes()).collect();
    assert_pinned("effects/a-beam", &bytes);
}
