//! The law that lays a picture a row at a time — fx Corner Pin where no one
//! map lays it — on a real GPU, checked against its shader's head worked in
//! doubles.

use super::moved_tests::ink;
use super::placed_tests::laid;
use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::blur::placed::{ROW_RUNS, ROWS_WORDS, RUN_HEAD, rows_words, run_words};
use crate::testing::assert_pinned;

/// A run of a row: where it begins and ends, and where those are read from,
/// from the paper's corner.
#[derive(Clone, Copy, Default)]
struct Run {
    ends: [f64; 2],
    from: [f64; 2],
    to: [f64; 2],
}

/// A picture between four corners, round from its upper left: a row's runs
/// from side to side of the shape, each in 2 to the `spans` told ends — and
/// what is read between a run's two bent out of the way there, as the app's
/// own formula has it (`PictureByRows`), by any curve but an even one.
#[derive(Clone, Copy)]
struct Pinned {
    paper: [i32; 4],
    lays: [i32; 4],
    halved: u32,
    spans: u32,
    corners: [[f64; 2]; 4],
}

impl Pinned {
    fn size(&self) -> [i32; 2] {
        [0, 1].map(|way| self.paper[2 + way] - self.paper[way])
    }

    /// The runs of the row at `y`.
    fn runs(&self, y: f64) -> [Run; 2] {
        let [wide, high] = self.size().map(f64::from);
        let read = [[0.0, 0.0], [wide, 0.0], [wide, high], [0.0, high]];
        let mut meets: Vec<[f64; 3]> = (0..4)
            .filter_map(|at| {
                let (from, to) = (self.corners[at], self.corners[(at + 1) % 4]);
                let (first, last) = (read[at], read[(at + 1) % 4]);
                let part = (y - from[1]) / (to[1] - from[1]);
                let on = |a: f64, b: f64| a + (b - a) * part;
                ((from[1] <= y) != (to[1] <= y))
                    .then(|| [on(from[0], to[0]), on(first[0], last[0]), on(first[1], last[1])])
            })
            .collect();
        meets.sort_by(|one, other| one[0].total_cmp(&other[0]));
        let mut runs = [Run::default(); 2];
        for (run, ends) in runs.iter_mut().zip(meets.chunks_exact(2)) {
            let (from, to) = (ends[0], ends[1]);
            *run = Run { ends: [from[0], to[0]], from: [from[1], from[2]], to: [to[1], to[2]] };
        }
        runs
    }

    /// Where the end `at` of a run's spans is read from: a pixel by its top
    /// left corner.
    fn end(&self, run: &Run, at: u32) -> [f64; 2] {
        let part = f64::from(at) / f64::from(1 << self.spans);
        let bent = part + 0.6 * part * (1.0 - part);
        [0, 1].map(|way| run.from[way] + (run.to[way] - run.from[way]) * bent - 0.5)
    }

    /// The runs of each part of its rows, top to bottom.
    fn rows(&self) -> impl Iterator<Item = [Run; 2]> {
        let taps = 1 << self.halved;
        (0..(self.lays[3] - self.lays[1]) * taps)
            .map(move |row| self.runs(f64::from(self.lays[1]) + (f64::from(row) + 0.5) / f64::from(taps) - 0.5))
    }

    /// The most of the picture's pixels a run of the row of pixels at `y`
    /// goes by in one of its own, as if evenly.
    fn steepest(&self, y: i32) -> f64 {
        let taps = 1usize << self.halved;
        let from = (y - self.lays[1]).max(0) as usize * taps;
        let of = |run: Run| {
            let wide = run.ends[1] - run.ends[0];
            let goes = [0, 1].map(|way| (run.to[way] - run.from[way]).abs());
            if wide > 0.0 { goes[0].max(goes[1]) / wide } else { 0.0 }
        };
        self.rows().skip(from).take(taps).flatten().map(of).fold(0.0, f64::max)
    }

    fn named(&self) -> Vec<u32> {
        let sides = |sides: [i32; 4]| sides.map(|side| side as u32);
        let mut words = [&sides(self.paper)[..], &[self.halved, self.spans], &sides(self.lays)].concat();
        let told = |number: f64| (number * 1024.0).round() as i32 as u32;
        for run in self.rows().flatten() {
            let wide = (run.ends[1] - run.ends[0]) * 1024.0;
            let each = if wide > 0.0 { (f64::from(1 << self.spans) * 2f64.powi(35) / wide).round() } else { 0.0 };
            words.extend(run.ends.map(told));
            words.push(each as u32);
            words.extend((0..=1 << self.spans).flat_map(|at| self.end(&run, at)).map(told));
        }
        words
    }

    /// The pixel (x, y): the mean of its parts, each as much of a run as it
    /// covers of `picture`, between the four pixels it falls between.
    fn told(&self, picture: impl Fn(i32, i32) -> u32, x: i32, y: i32) -> [f64; 4] {
        let mut sum = [0.0; 4];
        let [left, top, right, bottom] = self.lays;
        if !(left..right).contains(&x) || !(top..bottom).contains(&y) {
            return sum;
        }
        let taps = 1usize << self.halved;
        let wide = 1.0 / taps as f64;
        let size = self.size();
        for row in self.rows().skip((y - top) as usize * taps).take(taps) {
            for from in (0..taps).map(|tap| f64::from(x) + tap as f64 * wide) {
                for run in row {
                    let covers = (from + wide).min(run.ends[1]) - from.max(run.ends[0]);
                    if covers <= 0.0 {
                        continue;
                    }
                    let along = (from + wide / 2.0).clamp(run.ends[0], run.ends[1]) - run.ends[0];
                    let spans = f64::from(1 << self.spans);
                    let place = along / (run.ends[1] - run.ends[0]) * spans;
                    let span = place.floor().min(spans - 1.0);
                    let [first, last] = [0, 1].map(|at| self.end(&run, span as u32 + at));
                    let [u, v] = std::array::from_fn(|way| {
                        let there = first[way] + (last[way] - first[way]) * (place - span);
                        there.clamp(0.0, f64::from(size[way] - 1))
                    });
                    let [part, under] = [u.fract(), v.fract()];
                    for (i, j, share) in [
                        (0, 0, (1.0 - part) * (1.0 - under)),
                        (1, 0, part * (1.0 - under)),
                        (0, 1, (1.0 - part) * under),
                        (1, 1, part * under),
                    ] {
                        if share > 0.0 {
                            let read = laid(picture(self.paper[0] + u as i32 + i, self.paper[1] + v as i32 + j));
                            for c in 0..4 {
                                sum[c] += read[c] * share * covers * wide;
                            }
                        }
                    }
                }
            }
        }
        sum
    }
}

fn law(pinned: &Pinned) -> Colour {
    Colour::Rows(rows_words(&pinned.named()).expect("a picture by its rows"))
}

fn made(pinned: &Pinned, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    held(&chained(tiles(&picture), &[Op::Colour(law(pinned))]).expect("chain"))
}

/// The first of [`pins`] over all the pixels the tiles hold, a pixel
/// halved `halved` times.
pub(super) fn crossed(halved: u32) -> Colour {
    law(&Pinned { lays: [-128, 0, 256, 256], halved, ..pins()[0] })
}

/// Corners that cross, one in among the others, and the first of them small
/// enough to halve a pixel for, once and more — and corners that cross side
/// by side, two runs to a row, of which no more is laid than a part.
fn pins() -> [Pinned; 6] {
    let whole = [-128, 0, 256, 256];
    let crossed = [[-90.5, 30.0], [230.0, 10.2], [-120.0, 240.0], [240.0, 200.0]];
    let within = [[-100.0, 10.0], [236.0, 20.0], [0.3, 80.7], [-80.0, 246.0]];
    let small = crossed.map(|[x, y]: [f64; 2]| [x / 3.0 + 40.0, y / 3.0 + 60.0]);
    let odd = [-61, 13, 200, 240];
    let apart = [[-100.5, 20.0], [-60.0, 230.3], [230.0, 15.0], [200.7, 235.0]];
    [
        Pinned { paper: whole, lays: [-120, 10, 240, 240], halved: 0, spans: 5, corners: crossed },
        Pinned { paper: whole, lays: [-100, 10, 236, 246], halved: 0, spans: 6, corners: within },
        Pinned { paper: whole, lays: [0, 63, 120, 140], halved: 1, spans: 3, corners: small },
        Pinned { paper: odd, lays: [0, 63, 120, 140], halved: 2, spans: 0, corners: small },
        Pinned { paper: odd, lays: [0, 70, 120, 100], halved: 3, spans: 1, corners: small },
        Pinned { paper: whole, lays: [-70, 40, 190, 200], halved: 0, spans: 2, corners: apart },
    ]
}

/// A picture that goes slowly, so a place a hundredth of a pixel off shows
/// as less than a level.
fn slow(x: i32, y: i32) -> u32 {
    let (x, y) = ((x + 128) as u32, y as u32);
    0xff00_0000 | (x / 2) | (y / 2) << 8 | ((x + y) / 4) << 16
}

#[test]
fn a_row_is_read_from_side_to_side_of_the_shape_by_the_ends_of_its_spans() {
    for (which, pinned) in pins().into_iter().enumerate() {
        // Where a run is told to a 1024th of a pixel, that is a hundredth of
        // the picture's and more in one that goes by ten and more of them in
        // each: over a level of one that leaps from pixel to pixel, which is
        // read where none does.
        for (off, all, picture) in [(1.1, true, slow as fn(i32, i32) -> u32), (4.0, false, ink)] {
            let (mut most, mut read) = (0.0f64, 0);
            for ((x, y), out) in pixels().zip(made(&pinned, picture)) {
                if !all && pinned.steepest(y) > 8.0 {
                    continue;
                }
                let (out, told) = (laid(out), pinned.told(picture, x, y));
                read += u32::from(told[3] > 0.0);
                for c in 0..4 {
                    most = most.max((out[c] - told[c]).abs());
                    assert!((out[c] - told[c]).abs() < off, "{which} at ({x}, {y}): {out:?} for {told:?}");
                }
            }
            assert!(read > 500, "⛔premise: {which} read at {read} pixels");
            println!("{which}: {most}");
        }
    }
}

#[test]
fn it_reads_the_paper_and_no_more() {
    let pinned = pins()[3];
    let on = |x: i32, y: i32| (-61..200).contains(&x) && (13..240).contains(&y);
    assert!(made(&pinned, ink) == made(&pinned, |x, y| if on(x, y) { ink(x, y) } else { 0 }));
    assert_eq!(law(&pinned).reads([240, 0, 241, 1]), pinned.paper);
}

#[test]
fn what_its_sums_do_not_hold_is_refused() {
    let named = pins()[0].named();
    let holds = |change: &dyn Fn(&mut Vec<u32>)| {
        let mut named = named.clone();
        change(&mut named);
        rows_words(&named).is_some()
    };
    let but = |at: usize, word: i64| holds(&|named| named[at] = word as u32);
    // The first run of a row.
    let each = run_words(pins()[0].spans);
    let run = ROWS_WORDS + ROW_RUNS * each * 30;
    let [begins, ends] = [0, 1].map(|at| i64::from(named[run + at] as i32));
    assert!(ends - begins > 1 << 15, "⛔premise");
    assert!(holds(&|_| {}), "⛔premise");

    assert!(!holds(&|named| named.truncate(ROWS_WORDS - 1)));
    assert!(!holds(&|named| drop(named.pop())));
    assert!(!holds(&|named| named.truncate(named.len() - each)));
    assert!(!holds(&|named| named.extend(vec![0; each])));
    // As many runs as its rows halved so often are.
    assert_eq!(named[4], 0, "⛔premise");
    let halved = |by: u32| {
        holds(&|named| {
            named[4] = by;
            let runs = named[ROWS_WORDS..].repeat(1 << by);
            named.truncate(ROWS_WORDS);
            named.extend(runs);
        })
    };
    assert!((0..4).all(halved) && !halved(4));
    // And of as many spans.
    let runs = (named.len() - ROWS_WORDS) / each;
    let spanned = |by: u32| {
        holds(&|named| {
            named[5] = by;
            named.truncate(ROWS_WORDS);
            named.resize(ROWS_WORDS + runs * run_words(by), 0);
        })
    };
    assert!((0..9).all(spanned) && !spanned(9));
    let (most, last) = (((1i64 << (36 + pins()[0].spans)) - 1) / (ends - begins), run + each - 1);
    for (at, word) in [
        (0, -(1 << 19)), (2, -128), (3, 1 << 19), (4, 1), (4, 4), (5, 4), (6, 240), (8, 1 << 19),
        (run, ends + 1), (run, -(1 << 28)), (run + 1, begins - 1), (run + 1, 1 << 28),
        (run + 2, most + 1), (run + RUN_HEAD, 1 << 29), (last, -(1 << 29)),
    ] {
        assert!(!but(at, word), "{at}: {word}");
    }
    for (at, word) in [
        (run, ends), (run + 1, begins), (run + 2, most), (run + RUN_HEAD, (1 << 29) - 1), (last, 1 - (1 << 29)),
    ] {
        assert!(but(at, word), "{at}: {word}");
    }
}

#[test]
fn every_device_runs_the_pinned_rows() {
    let bytes: Vec<u8> = pins()[..4].iter().flat_map(|pinned| made(pinned, ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/rows", &bytes);
}
