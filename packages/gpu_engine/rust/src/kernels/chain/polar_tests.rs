//! The law that bends the picture round its middle, or back — fx Polar
//! Coordinates — on a real GPU, checked against its shader's head worked in
//! doubles.

use std::f64::consts::TAU;

use super::moved_tests::ink;
use super::placed_tests::laid;
use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::blur::placed::{POLAR_NAMED, POLAR_TABLE, POLAR_WORDS, polar_words};
use crate::testing::assert_pinned;

/// The first number of the table's sines.
const SINES: usize = POLAR_WORDS + POLAR_TABLE / 2;

/// A turn as the app names it: `unrolls` is by how far out and which way a
/// pixel lies, else by across and down; how much of the way there it goes.
#[derive(Clone, Copy)]
struct Turn {
    paper: [i32; 4],
    unrolls: bool,
    goes: f64,
}

impl Turn {
    fn size(&self) -> [f64; 2] {
        [0, 1].map(|way| f64::from(self.paper[2 + way] - self.paper[way]))
    }

    /// How far out a pixel down the picture's whole height is: half its
    /// diagonal.
    fn far(&self) -> f64 {
        let [wide, high] = self.size();
        wide.hypot(high) / 2.0
    }

    fn named(&self) -> [u32; POLAR_NAMED] {
        let [wide, high] = self.size();
        let mut words = self.paper.map(|side| side as u32).to_vec();
        words.extend([u32::from(self.unrolls), (self.goes * 65536.0).round() as u32]);
        words.extend([wide, high].map(|side| (side * 512.0) as u32));
        words.extend(if self.unrolls {
            [((wide - 1.0) * TAU / 6.28 * 1024.0).round() as u32, 2 << 16]
        } else {
            [(4294967296.0 / wide).round() as u32, (self.far() / high * 65536.0).round() as u32]
        });
        let table = |of: fn(f64) -> f64| (0..=1024).map(move |step| of(f64::from(step) / 1024.0).round() as u32);
        words.extend(table(|part| part.atan() / TAU * 4294967296.0));
        words.extend(table(|part| (part * TAU / 4.0).sin() * f64::from(1 << 30)));
        words.try_into().expect("its words")
    }

    /// Where the pixel (x, y) from the paper's corner is read from.
    fn back(&self, x: f64, y: f64) -> [f64; 2] {
        let [wide, high] = self.size();
        let [across, down] = [x - wide / 2.0, y - high / 2.0];
        let there = if self.unrolls {
            // Against the clock from straight up, that once round and not
            // none.
            let turned = (-across).atan2(-down).rem_euclid(TAU);
            let turned = if turned == 0.0 { TAU } else { turned };
            [(wide - 1.0) * turned / 6.28, 2.0 * across.hypot(down)]
        } else {
            let (turn, out) = (TAU * x / wide, y * self.far() / high);
            [wide / 2.0 - out * turn.cos(), high / 2.0 - out * turn.sin()]
        };
        [x + (there[0] - x) * self.goes, y + (there[1] - y) * self.goes]
    }

    /// The pixel (x, y), between the four of `picture` it falls between.
    fn told(&self, picture: impl Fn(i32, i32) -> u32, x: i32, y: i32) -> [f64; 4] {
        let [left, top, right, bottom] = self.paper;
        let on = |x: i32, y: i32| (left..right).contains(&x) && (top..bottom).contains(&y);
        if !on(x, y) {
            return [0.0; 4];
        }
        let [u, v] = self.back(f64::from(x - left), f64::from(y - top));
        let (first, down) = (u.floor(), v.floor());
        let read = |i: i32, j: i32| {
            let (x, y) = (left + first as i32 + i, top + down as i32 + j);
            if on(x, y) { laid(picture(x, y)) } else { [0.0; 4] }
        };
        let four = [read(0, 0), read(1, 0), read(0, 1), read(1, 1)];
        let (part, under) = (u - first, v - down);
        std::array::from_fn(|c| {
            (four[0][c] * (1.0 - part) + four[1][c] * part) * (1.0 - under)
                + (four[2][c] * (1.0 - part) + four[3][c] * part) * under
        })
    }
}

fn made(turn: &Turn, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    let law = polar_words(turn.named()).expect("a turn");
    held(&chained(tiles(&picture), &[Op::Colour(Colour::Polar(law))]).expect("chain"))
}

/// A picture that goes slowly, so a place a hundredth of a pixel off shows
/// as less than a level.
fn slow(x: i32, y: i32) -> u32 {
    let (x, y) = ((x + 128) as u32, y as u32);
    0xff00_0000 | (x / 2) | (y / 2) << 8 | ((x + y) / 4) << 16
}

fn turns() -> [Turn; 6] {
    let whole = [-128, 0, 256, 256];
    let odd = [-61, 13, 200, 240];
    [
        Turn { paper: whole, unrolls: true, goes: 1.0 },
        Turn { paper: whole, unrolls: false, goes: 1.0 },
        Turn { paper: odd, unrolls: true, goes: 0.5 },
        Turn { paper: odd, unrolls: false, goes: 0.3 },
        Turn { paper: [10, 20, 90, 250], unrolls: true, goes: 1.0 },
        Turn { paper: [10, 20, 90, 250], unrolls: false, goes: 1.0 },
    ]
}

#[test]
fn a_picture_is_bent_round_its_middle_and_back() {
    for (which, turn) in turns().into_iter().enumerate() {
        for (off, picture) in [(1.1, slow as fn(i32, i32) -> u32), (3.0, ink)] {
            for ((x, y), out) in pixels().zip(made(&turn, picture)) {
                let (out, told) = (laid(out), turn.told(picture, x, y));
                for c in 0..4 {
                    assert!((out[c] - told[c]).abs() < off, "{which} at ({x}, {y}): {out:?} for {told:?}");
                }
            }
        }
    }
}

/// None of the way there, every pixel of the paper is as it was.
#[test]
fn a_picture_not_bent_at_all_is_as_it_was() {
    let [whole, back, ..] = turns();
    for turn in [whole, back] {
        let still = made(&Turn { goes: 0.0, ..turn }, ink);
        assert!(still == pixels().map(|(x, y)| ink(x, y)).collect::<Vec<_>>());
    }
}

#[test]
fn it_reads_the_paper_and_no_more() {
    let turn = turns()[2];
    let on = |x: i32, y: i32| (-61..200).contains(&x) && (13..240).contains(&y);
    assert!(made(&turn, ink) == made(&turn, |x, y| if on(x, y) { ink(x, y) } else { 0 }));
    let law = Colour::Polar(polar_words(turn.named()).expect("a turn"));
    assert_eq!(law.reads([240, 0, 241, 1]), turn.paper);
}

#[test]
fn what_its_sums_do_not_hold_is_refused() {
    let named = turns().map(|turn| turn.named());
    let but = |which: usize, at: usize, word: i64| {
        let mut named = named[which];
        named[at] = word as u32;
        polar_words(named).is_some()
    };
    assert!(but(0, 5, 65536), "⛔premise");
    let refused: &[(usize, usize, i64)] = &[
        (0, 0, -(1 << 16)), (0, 2, -128), (0, 3, 1 << 16), (0, 4, 2), (0, 5, 65537), (0, 6, 1 << 26), (0, 7, -(1 << 26)),
        (0, 8, 1 << 30), (0, 9, 1 << 27), (1, 9, 1 << 28), (0, SINES - 1, (1 << 29) + 1), (0, POLAR_NAMED - 1, (1 << 30) + 1),
        (0, POLAR_WORDS + 3, 0), (0, SINES + 3, 0),
    ];
    for &(which, at, word) in refused {
        assert!(!but(which, at, word), "{which}, {at}: {word}");
    }
    for &(which, at, word) in &[(0, 8, (1 << 30) - 1), (0, 9, (1 << 26) - 1), (1, 8, i64::from(u32::MAX)), (1, 9, (1 << 28) - 1)] {
        assert!(but(which, at, word), "{which}, {at}: {word}");
    }
}

#[test]
fn every_device_runs_the_pinned_turns() {
    let bytes: Vec<u8> = turns()[..4].iter().flat_map(|turn| made(turn, ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/polar", &bytes);
}
