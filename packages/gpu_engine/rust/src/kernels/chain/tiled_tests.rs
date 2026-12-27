//! The law that lays the picture over and over, smaller — fx Motion Tile —
//! on a real GPU, checked against its shader's head worked in doubles.

use super::moved_tests::ink;
use super::placed_tests::laid;
use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::blur::placed::{TILED_WORDS, tiled_words};
use crate::testing::assert_pinned;

const MIRRORS: u32 = 1;
const ROWS: u32 = 2;

/// All the pixels the tiles hold.
const ALL: [f64; 4] = [-128.0, 0.0, 256.0, 256.0];

/// A wall as the app names it: how many pixels one covers, across and down,
/// where on the wall the canvas' pixel 0 begins, how far each column is
/// pushed past the one before, and what of it is laid, in pixels.
#[derive(Clone, Copy)]
struct Wall {
    paper: [i32; 4],
    how: u32,
    covers: [f64; 2],
    begins: [f64; 2],
    pushed: f64,
    laid: [f64; 4],
}

const STILL: Wall =
    Wall { paper: [-128, 0, 256, 256], how: 0, covers: [1.0; 2], begins: [128.0, 0.0], pushed: 0.0, laid: ALL };

impl Wall {
    fn words(&self) -> [u32; TILED_WORDS] {
        let mut words = self.paper.map(|side| side as u32).to_vec();
        words.push(self.how);
        for pixels in [self.covers, self.begins, [self.pushed, 0.0]].concat().into_iter().take(5) {
            let held = (pixels * f64::from(1 << 24)).round() as i64 as u64;
            words.extend([held as u32, (held >> 32) as u32]);
        }
        words.extend(self.laid.map(|side| (side * 1024.0).round() as i32 as u32));
        words.try_into().expect("nineteen words")
    }

    /// What a pixel that begins at `place` of the wall and covers `wide`
    /// takes: pixels of it and how much of each.
    fn taps(place: f64, wide: f64) -> Vec<(i32, f64)> {
        if wide > 7.0 {
            return (0..8).map(|tap| ((place + (f64::from(tap) + 0.5) * wide / 8.0).floor() as i32, 0.125)).collect();
        }
        let first = place.floor() as i32;
        let share = |at: i32| (place + wide).min(f64::from(at) + 1.0) - place.max(f64::from(at));
        (first..first + 8).map(|at| (at, share(at) / wide)).filter(|&(_, share)| share > 0.0).collect()
    }

    /// Which of `size` pixels the wall's at `at` is, and which tile it lies
    /// in.
    fn own(&self, at: i32, size: i32) -> (i32, i32) {
        let (own, tile) = (at.rem_euclid(size), at.div_euclid(size));
        let turned = tile.rem_euclid(2) == 1 && self.how & MIRRORS != 0;
        (if turned { size - 1 - own } else { own }, tile)
    }

    /// The pixel (x, y) of the wall over `ink`, premultiplied.
    fn told(&self, x: i32, y: i32) -> [f64; 4] {
        let rows = usize::from(self.how & ROWS != 0);
        let [left, top, right, bottom] = self.paper;
        let size = [right - left, bottom - top];
        let place = [0, 1].map(|way| self.begins[way] + f64::from([x, y][way]) * self.covers[way]);
        let mut sum = [0.0; 4];
        for (at, share) in Self::taps(place[rows], self.covers[rows]) {
            let (own, tile) = self.own(at, size[rows]);
            let begins = place[1 - rows] - f64::from(tile) * self.pushed;
            for (next, part) in Self::taps(begins, self.covers[1 - rows]) {
                let along = self.own(next, size[1 - rows]).0;
                let there = if rows == 1 { (along, own) } else { (own, along) };
                let pixel = laid(ink(left + there.0, top + there.1));
                sum = std::array::from_fn(|c| sum[c] + pixel[c] * share * part);
            }
        }
        let side = |at: i32, from: f64, end: f64| (end.min(f64::from(at) + 1.0) - from.max(f64::from(at))).max(0.0);
        let shown = side(x, self.laid[0], self.laid[2]) * side(y, self.laid[1], self.laid[3]);
        sum.map(|channel| channel * shown)
    }
}

/// A wall each pixel of which covers `covers` of its picture's, each way.
pub(super) fn covering(covers: f64) -> Colour {
    Colour::Tiled(tiled_words(Wall { covers: [covers; 2], ..STILL }.words()).expect("a wall"))
}

fn made(wall: &Wall, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    let law = tiled_words(wall.words()).expect("a wall");
    held(&chained(tiles(&picture), &[Op::Colour(Colour::Tiled(law))]).expect("chain"))
}

fn walls() -> Vec<Wall> {
    let half = Wall { covers: [2.0, 2.0], begins: [-20.0, 31.0], ..STILL };
    let third = Wall { covers: [3.3, 2.7], begins: [-100.3, -41.77], ..STILL };
    vec![
        STILL,
        half,
        Wall { how: MIRRORS, ..half },
        Wall { how: MIRRORS, pushed: 60.4, ..third },
        Wall { how: ROWS, pushed: -90.25, ..third },
        Wall { how: ROWS | MIRRORS, pushed: 128.0, paper: [-31, 40, 70, 171], ..third },
        Wall { covers: [1.01, 1.03], begins: [130.4, 7.7], laid: [-60.25, 30.5, 200.75, 199.125], ..STILL },
        Wall { covers: [7.0, 20.0], begins: [3.5, 1.25], ..STILL },
        Wall { covers: [1.0, 7.001], begins: [128.0, -9.0], ..STILL },
        // Of so many pixels that it is past 32 bits of the wall's scale.
        Wall { covers: [256.0, 300.5], begins: [40.3, -9.0], ..STILL },
    ]
}

#[test]
fn a_wall_is_the_mean_of_what_a_pixel_covers_of_it() {
    for (which, wall) in walls().into_iter().enumerate() {
        for ((x, y), out) in pixels().zip(made(&wall, ink)) {
            let (out, told) = (laid(out), wall.told(x, y));
            for c in 0..4 {
                assert!((out[c] - told[c]).abs() < 1.2, "{which} at ({x}, {y}): {out:?} for {told:?}");
            }
        }
    }
}

/// Pushed by half a tile a wall is one of bricks, the third column as the
/// first; by a third of one, it takes three to come round.
#[test]
fn a_wall_pushed_runs_in_even_steps() {
    let paper = [0, 0, 30, 30];
    let of = |pushed: f64| {
        let out = made(&Wall { paper, begins: [0.0; 2], pushed, ..STILL }, ink);
        let at = |x: i32, y: i32| pixels().position(|pixel| pixel == (x, y)).map(|at| out[at]).expect("a pixel");
        let first: Vec<u32> = (0..90).map(|y| at(7, y)).collect();
        (0..7).map(move |tile| {
            let column: Vec<u32> = (0..90).map(|y| at(7 + 30 * tile, y)).collect();
            (0..30).find(|&down| (0..60).all(|y| column[y + down] == first[y])).expect("the first, pushed")
        }).collect::<Vec<_>>()
    };
    assert_eq!(of(15.0), [0, 15, 0, 15, 0, 15, 0]);
    assert_eq!(of(10.0), [0, 10, 20, 0, 10, 20, 0]);
    assert_eq!(of(-10.0), [0, 20, 10, 0, 20, 10, 0]);
}

/// One tile where the paper lies, laid whole, is the very pixels; and past
/// the paper there is nothing to lay.
#[test]
fn a_wall_of_one_tile_is_the_picture() {
    let out = made(&STILL, ink);
    assert!(out == pixels().map(|(x, y)| ink(x, y)).collect::<Vec<_>>());
    let small = [-30, 20, 91, 107];
    let wall = Wall { paper: small, begins: [30.0, -20.0], ..STILL };
    let inside = |x: i32, y: i32| (-30..91).contains(&x) && (20..107).contains(&y);
    let gone = made(&wall, |x, y| if inside(x, y) { ink(x, y) } else { 0 });
    assert!(made(&wall, ink) == gone);
    let law = Colour::Tiled(tiled_words(wall.words()).expect("a wall"));
    assert_eq!(law.reads([200, 200, 201, 201]), small);
}

#[test]
fn what_its_sums_do_not_hold_is_refused() {
    let words = STILL.words();
    let but = |at: usize, word: i64| {
        let mut words = words;
        words[at] = word as u32;
        tiled_words(words).is_some()
    };
    assert!(but(4, 3), "⛔premise");
    let refused: &[(usize, i64)] = &[
        (0, -(1 << 19)), (2, -128), (4, 4), (5, (1 << 24) - 1), (6, 1 << 22), (7, (1 << 24) - 1), (8, 1 << 22),
        (10, 1 << 21), (10, -(1 << 21) - 1), (12, 1 << 21), (15, -(1 << 28)), (18, 1 << 28),
        // Three tiles are read at the most, the last pushed so three times.
        (14, 699_051), (14, -699_051),
    ];
    for &(at, word) in refused {
        assert!(!but(at, word), "{at}: {word}");
    }
    for &(at, word) in &[(6, 1 << 12), (8, 1 << 12), (10, (1 << 21) - 1), (12, -(1 << 21) + 1), (14, 699_050)] {
        assert!(but(at, word), "{at}: {word}");
    }
}

#[test]
fn every_device_lays_the_pinned_walls() {
    let walls = walls();
    let bytes: Vec<u8> = [3, 5, 6, 7].into_iter().flat_map(|which| made(&walls[which], ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/tiled", &bytes);
}
