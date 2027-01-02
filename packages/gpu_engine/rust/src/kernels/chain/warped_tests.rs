//! The law that draws the picture bent as bicubic patches — fx Warp's one, fx
//! Mesh Warp's many — on a real GPU, and the search for where its pixels are
//! drawn from, both checked against the patches themselves worked in doubles.

use super::moved_tests::ink;
use super::placed_tests::laid;
use super::tests::{chained, held, pixels, tiles};
use super::{Colour, Op};
use crate::kernels::effects::blur::warped::warped_words;
use crate::testing::assert_pinned;

/// Bicubic patches where `ends` say each ends and the next begins, across and
/// down, 0 to 1, and the places they are drawn by from the paper's corner, row
/// after row: four a patch each way, the last of one the first of the next.
#[derive(Clone)]
struct Patch {
    paper: [i32; 4],
    ends: [Vec<f64>; 2],
    places: Vec<[f64; 2]>,
}

/// `cells` patches of one width.
fn evenly(cells: usize) -> Vec<f64> {
    (0..=cells).map(|at| at as f64 / cells as f64).collect()
}

/// Bernstein's four at `t`.
fn bernstein(t: f64) -> [f64; 4] {
    let s = 1.0 - t;
    [s * s * s, 3.0 * s * s * t, 3.0 * s * t * t, t * t * t]
}

impl Patch {
    /// `paper` as one patch, each of its sixteen moved as `moves` says, in
    /// shares of its size.
    fn of(paper: [i32; 4], moves: impl Fn(usize, usize) -> [f64; 2]) -> Self {
        let size = [0, 1].map(|way| f64::from(paper[2 + way] - paper[way]));
        let places = (0..16).map(|at| {
            let (across, down) = (at % 4, at / 4);
            let by = moves(across, down);
            [(across as f64 / 3.0 + by[0]) * size[0], (down as f64 / 3.0 + by[1]) * size[1]]
        });
        Self { paper, ends: [evenly(1), evenly(1)], places: places.collect() }
    }

    /// `paper` held by a handle at each corner of `cells`, each moved as
    /// `moves` says in shares of its size, and between them as Catmull and
    /// Rom's spline goes, across and then down.
    fn through(paper: [i32; 4], cells: [usize; 2], moves: impl Fn(usize, usize) -> [f64; 2]) -> Self {
        let size = [0, 1].map(|way| f64::from(paper[2 + way] - paper[way]));
        let handle = |i: usize, j: usize| {
            let (by, rest) = (moves(i, j), [i as f64 / cells[0] as f64, j as f64 / cells[1] as f64]);
            [0, 1].map(|way| (rest[way] + by[way]) * size[way])
        };
        let drawn = |points: Vec<[f64; 2]>| -> Vec<[f64; 2]> {
            let last = points.len() - 1;
            let steep = |at: usize| {
                let (before, after) = (at.saturating_sub(1), (at + 1).min(last));
                [0, 1].map(|way| (points[after][way] - points[before][way]) / (after - before) as f64)
            };
            let cell = |at: usize| {
                let (from, to) = (steep(at), steep(at + 1));
                [points[at], [0, 1].map(|way| points[at][way] + from[way] / 3.0), [0, 1].map(|way| points[at + 1][way] - to[way] / 3.0)]
            };
            (0..last).flat_map(cell).chain([points[last]]).collect()
        };
        let rows: Vec<_> = (0..=cells[1]).map(|j| drawn((0..=cells[0]).map(|i| handle(i, j)).collect())).collect();
        let columns: Vec<_> = (0..=3 * cells[0]).map(|i| drawn(rows.iter().map(|row| row[i]).collect())).collect();
        let places = (0..=3 * cells[1]).flat_map(|j| columns.iter().map(move |column| column[j]));
        Self { paper, ends: cells.map(evenly), places: places.collect() }
    }

    /// This one patch, cut in parts at `ends`: each place of a part is the
    /// polynomial's own at its three (its blossom).
    fn cut(&self, ends: [Vec<f64>; 2]) -> Self {
        let cells = [0, 1].map(|way| ends[way].len() - 1);
        let three = |at: usize, way: usize| {
            let cell = (at / 3).min(cells[way] - 1);
            std::array::from_fn(|one| ends[way][cell + usize::from(one < at - 3 * cell)])
        };
        let blossom = |four: [[f64; 2]; 4], [a, b, c]: [f64; 3]| {
            let on = |from: [f64; 2], to: [f64; 2], t: f64| [0, 1].map(|way| from[way] + (to[way] - from[way]) * t);
            let two = [0, 1, 2].map(|at| on(four[at], four[at + 1], a));
            on(on(two[0], two[1], b), on(two[1], two[2], b), c)
        };
        let row = 3 * cells[0] + 1;
        let places = (0..row * (3 * cells[1] + 1)).map(|at| {
            let across = [0, 1, 2, 3].map(|j| blossom(std::array::from_fn(|i| self.places[4 * j + i]), three(at % row, 0)));
            blossom(across, three(at / row, 1))
        });
        let places = places.collect();
        Self { paper: self.paper, ends, places }
    }

    fn size(&self) -> [f64; 2] {
        [0, 1].map(|way| f64::from(self.paper[2 + way] - self.paper[way]))
    }

    /// The box it lays, some pixels past any of its places.
    fn lays(&self) -> [i32; 4] {
        let sides = |way: usize| self.places.iter().map(move |place| place[way]);
        let [left, top] = [0, 1].map(|way| self.paper[way] + sides(way).fold(f64::INFINITY, f64::min).floor() as i32 - 1);
        let [right, bottom] = [0, 1].map(|way| self.paper[way] + sides(way).fold(f64::NEG_INFINITY, f64::max).ceil() as i32 + 1);
        [left, top, right, bottom]
    }

    fn named(&self) -> Vec<u32> {
        let mut words: Vec<u32> = self.paper.iter().chain(&self.lays()).map(|&side| side as u32).collect();
        words.extend(self.ends.iter().map(|ends| ends.len() as u32 - 1));
        let between = self.ends.iter().flat_map(|ends| &ends[1..ends.len() - 1]);
        words.extend(between.chain(self.places.iter().flatten()).flat_map(|told| [told.to_bits() as u32, (told.to_bits() >> 32) as u32]));
        words
    }

    fn colour(&self) -> Colour {
        Colour::Warped(warped_words(&self.named()).expect("a warp"))
    }

    /// Where (u, v) of the paper is drawn, on the canvas.
    fn goes(&self, place: [f64; 2]) -> [f64; 2] {
        let cell = [0, 1].map(|way| {
            let between = &self.ends[way][1..self.ends[way].len() - 1];
            between.iter().filter(|&&end| end <= place[way]).count()
        });
        let [by_u, by_v] = [0, 1].map(|way| {
            let (from, to) = (self.ends[way][cell[way]], self.ends[way][cell[way] + 1]);
            bernstein((place[way] - from) / (to - from))
        });
        let row = 3 * self.ends[0].len() - 2;
        let at = |i: usize, j: usize| self.places[(3 * cell[1] + j) * row + 3 * cell[0] + i];
        let sum = |way: usize| (0..16).map(|on| at(on % 4, on / 4)[way] * by_u[on % 4] * by_v[on / 4]).sum::<f64>();
        [0, 1].map(|way| f64::from(self.paper[way]) + sum(way))
    }

    /// Which (u, v) is drawn at `to`: the nearest of many, and from there by
    /// how the patch goes between it and two beside it.
    fn drawn_from(&self, to: [f64; 2]) -> Option<[f64; 2]> {
        let far = |place| {
            let at = self.goes(place);
            (at[0] - to[0]).hypot(at[1] - to[1])
        };
        let coarse = (0..21 * 21).map(|at| [(at % 21) as f64 / 20.0, (at / 21) as f64 / 20.0]);
        let mut place = coarse.min_by(|&a, &b| far(a).total_cmp(&far(b)))?;
        for _ in 0..40 {
            let (at, little) = (self.goes(place), 1e-6);
            let [by_u, by_v] = [[little, 0.0], [0.0, little]].map(|by| {
                let there = self.goes([place[0] + by[0], place[1] + by[1]]);
                [(there[0] - at[0]) / little, (there[1] - at[1]) / little]
            });
            let whole = by_u[0] * by_v[1] - by_v[0] * by_u[1];
            let [x, y] = [to[0] - at[0], to[1] - at[1]];
            place[0] += (x * by_v[1] - y * by_v[0]) / whole * 0.7;
            place[1] += (y * by_u[0] - x * by_u[1]) / whole * 0.7;
        }
        let on = |at: f64| (0.0..=1.0).contains(&at);
        (far(place) < 1e-6 && on(place[0]) && on(place[1])).then_some(place)
    }

    /// Which (u, v) by `place`, on its own side of a fold, is drawn at `to`,
    /// a pixel off where that goes at the most: none where the side ends
    /// before it.
    fn beside(&self, place: [f64; 2], to: [f64; 2]) -> Option<[f64; 2]> {
        let mut by = place;
        for _ in 0..30 {
            let (at, little) = (self.goes(by), 1e-6);
            let [by_u, by_v] = [[little, 0.0], [0.0, little]].map(|step| {
                let there = self.goes([by[0] + step[0], by[1] + step[1]]);
                [(there[0] - at[0]) / little, (there[1] - at[1]) / little]
            });
            let whole = by_u[0] * by_v[1] - by_v[0] * by_u[1];
            let [x, y] = [to[0] - at[0], to[1] - at[1]];
            let step = [(x * by_v[1] - y * by_v[0]) / whole, (y * by_u[0] - x * by_u[1]) / whole];
            by = [0, 1].map(|way| (by[way] + step[way].clamp(-0.002, 0.002)).clamp(0.0, 1.0));
        }
        let at = self.goes(by);
        ((at[0] - to[0]).hypot(at[1] - to[1]) < 1e-6).then_some(by)
    }
}

/// The tiles' own pixels, and a paper off every eighth of them.
const WHOLE: [i32; 4] = [-128, 0, 256, 256];
const ODD: [i32; 4] = [-61, 13, 170, 201];

fn still() -> Patch {
    Patch::of(ODD, |_, _| [0.0; 2])
}

/// Drawn on in a wave and pulled in; turned about its middle; its corners
/// drawn apart; and its right half turned over its left.
fn bent() -> [Patch; 4] {
    let wave = |across: usize, _| [0.0, [0.0, 0.7, -0.7, 0.0][across]];
    let turned = |across: usize, down: usize| match (across, down) {
        (1, 1) => [0.6, 0.0],
        (2, 1) => [0.0, 0.6],
        (2, 2) => [-0.6, 0.0],
        (1, 2) => [0.0, -0.6],
        _ => [0.0; 2],
    };
    let apart = |across: usize, down: usize| {
        [[-0.1, 0.0, 0.04, 0.15][across] * [1.0, 0.4, -0.2, -0.8][down], [0.12, 0.2, 0.1, -0.1][across] * [-0.5, 0.0, 0.3, 1.0][down]]
    };
    let folded = |across: usize, _| [[0.0, 0.9, 0.2, -0.6][across], 0.0];
    [Patch::of(WHOLE, wave), Patch::of(ODD, turned), Patch::of(ODD, apart), Patch::of(ODD, folded)]
}

/// One patch cut in parts of unlike widths, the first of `bent`; one handle
/// of a mesh carried; and a finer mesh drawn on in waves both ways.
fn meshes() -> [Patch; 3] {
    let carried = |i: usize, j: usize| if (i, j) == (1, 2) { [0.12, -0.09] } else { [0.0; 2] };
    let waves = |i: usize, j: usize| [0.05 * (j as f64 * 1.9).sin(), 0.06 * (i as f64 * 1.3).cos()];
    let parts = [vec![0.0, 0.2, 0.25, 1.0], vec![0.0, 0.7, 1.0]];
    [bent()[0].cut(parts), Patch::through(ODD, [3, 3], carried), Patch::through(WHOLE, [6, 4], waves)]
}

/// What the kernel is told of `patch` to put `put`: the first block, how many
/// lie in a row, and each — how far apart its places lie and those, or none
/// where nothing is drawn.
struct Known {
    first: [i32; 2],
    row: usize,
    blocks: Vec<Option<Block>>,
}

#[derive(PartialEq)]
struct Block {
    apart: i32,
    /// From the paper's corner in pixels, a pixel by its corner; and how that
    /// way leaves the straight one, across and down.
    places: Vec<[f64; 6]>,
    /// Of a cell told pixel by pixel, by its first place: what each of them is
    /// made of — of nothing where nothing is drawn on it.
    alone: Vec<Option<Vec<Vec<Side>>>>,
}

/// What a pixel told by itself is made of, or one of the two parts of it.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Side {
    /// Where it is drawn from, and how far, in pixels, the one beside it and
    /// the one under it are from there at the most.
    place: [f64; 2],
    wide: f64,
    /// How much of the pixel it is, of 1.
    part: f64,
}

fn known(patch: &Patch, put: [i32; 4]) -> Known {
    let (words, table) = warped_words(&patch.named()).expect("a warp").known(put);
    let part = |at: usize| f64::from(table[at] as i32) / 1024.0;
    // Of a cell told pixel by pixel its words but the first two are no turns.
    let own = |at: usize| table[at + 2] == (1 << 31) + 1;
    let place = |at: usize| {
        std::array::from_fn(|way| match way {
            0 | 1 => part(at + way),
            _ if own(at) => 0.0,
            _ => part(at + way) / 8.0,
        })
    };
    let block = |head: &[u32]| {
        (head[1] != u32::MAX).then(|| {
            let side = (64 >> head[1]) + 1;
            let places = || (0..side * side).map(|at| (head[0] + 6 * at) as usize);
            let one = |at: usize| Side {
                place: [part(at), part(at + 1)],
                wide: (2..6).map(|way| (part(at + way) / 8.0).abs()).fold(0.0, f64::max),
                part: f64::from(table[at + 6]) / 65536.0,
            };
            let told = |at: usize| -> Vec<Side> {
                let rest = (table[at + 7] != 0).then(|| one((head[0] + table[at + 7]) as usize));
                let drawn = table[at + 2] != 1 << 31;
                drawn.then(|| one(at)).into_iter().chain(rest).collect()
            };
            // Of a cell told by its turns the word is one of them, and no way.
            let alone = |at: usize| {
                own(at).then(|| {
                    let first = (head[0] + table[at + 3]) as usize;
                    (0..1 << (2 * head[1])).map(|pixel| told(first + 8 * pixel)).collect()
                })
            };
            Block { apart: 1 << head[1], places: places().map(place).collect(), alone: places().map(alone).collect() }
        })
    };
    // The first of the places lie right behind the last block's head.
    let first = table.iter().step_by(2).find(|&&at| at != u32::MAX).expect("a block") / 2;
    Known {
        first: [words[8] as i32, words[9] as i32],
        row: words[10] as usize,
        blocks: table[..2 * first as usize].chunks_exact(2).map(block).collect(),
    }
}

impl Known {
    fn block(&self, [across, down]: [i32; 2]) -> &Option<Block> {
        &self.blocks[(down - self.first[1]) as usize * self.row + (across - self.first[0]) as usize]
    }

    /// Every pixel a place is known of, and that.
    fn each(&self) -> impl Iterator<Item = ([i32; 2], [f64; 2])> + '_ {
        self.blocks.iter().enumerate().flat_map(|(at, block)| {
            let first = [self.first[0] + (at % self.row) as i32, self.first[1] + (at / self.row) as i32];
            block.iter().flat_map(move |block| {
                let side = (64 / block.apart + 1) as usize;
                block.places.iter().enumerate().map(move |(at, place)| {
                    ([64 * first[0] + (at % side) as i32 * block.apart, 64 * first[1] + (at / side) as i32 * block.apart], [place[0], place[1]])
                })
            })
        })
    }

    /// What it is told of a pixel by itself: none where its cell is told by
    /// its four places.
    fn alone(&self, pixel: [i32; 2]) -> Option<&[Side]> {
        let Block { apart, alone, .. } = self.block(pixel.map(|at| at >> 6)).as_ref()?;
        let [across, down] = pixel.map(|at| at & 63);
        let cell = down / apart * (64 / apart + 1) + across / apart;
        Some(&alone[cell as usize].as_ref()?[(down % apart * apart + across % apart) as usize])
    }

    /// Where the kernel reads a pixel from, worked in doubles: what shows at
    /// its middle, where it is made of two.
    fn read(&self, pixel: [i32; 2]) -> Option<[f64; 2]> {
        if let Some(alone) = self.alone(pixel) {
            return alone.first().map(|side| side.place);
        }
        let Block { apart, places, .. } = self.block(pixel.map(|at| at >> 6)).as_ref()?;
        let own = pixel.map(|at| at & 63);
        let [across, down] = own.map(|at| (at / apart) as usize);
        let [i, j] = own.map(|at| f64::from(at % apart) / f64::from(*apart));
        let row = (64 / apart + 1) as usize;
        let place = |right: usize, under: usize| places[(down + under) * row + across + right];
        let [a, b, c, d] = [place(0, 0), place(1, 0), place(0, 1), place(1, 1)];
        Some([0, 1].map(|way| {
            let [above, below] = [a[way] + (b[way] - a[way]) * i, c[way] + (d[way] - c[way]) * i];
            above + (below - above) * j - a[2 + way] * i * (1.0 - i) - a[4 + way] * j * (1.0 - j)
        }))
    }
}

/// A pixel's place on the paper as a share of that.
fn share(patch: &Patch, place: [f64; 2]) -> [f64; 2] {
    let size = patch.size();
    [0, 1].map(|way| (place[way] + 0.5) / size[way])
}

#[test]
fn every_place_known_is_drawn_where_it_was_asked_for() {
    for (which, patch) in bent()[..3].iter().chain(&meshes()).enumerate() {
        let [left, top, right, bottom] = patch.lays();
        let mut on = 0;
        for (pixel, place) in known(patch, patch.lays()).each().step_by(3) {
            // One no pixel is read with is not looked for.
            if !(left..right).contains(&pixel[0]) || !(top..bottom).contains(&pixel[1]) {
                continue;
            }
            let asked = pixel.map(|at| f64::from(at) + 0.5);
            let place = share(patch, place);
            if patch.drawn_from(asked).is_some() {
                on += 1;
                let there = patch.goes(place);
                assert!((there[0] - asked[0]).hypot(there[1] - asked[1]) < 0.01, "{which} at {asked:?}: {there:?}");
            } else {
                assert!(!place.iter().all(|at| (0.001..0.999).contains(at)), "{which} at {asked:?}: {place:?}");
            }
        }
        assert!(on > 200, "{which}: {on} on the paper");
    }
}

/// What is asked for a part of what it lays is what is asked for all of it —
/// where it lies over itself, too: which of its sides shows is the net's own
/// answer and no block's.
#[test]
fn a_part_knows_what_the_whole_does() {
    let over_themselves = lapped(WHOLE).into_iter().chain(lapped_by_an_edge(WHOLE)).chain([round_over_itself(WHOLE)]);
    for patch in bent().into_iter().chain(meshes()).chain(over_themselves) {
        let (all, part) = (known(&patch, patch.lays()), known(&patch, [3, 21, 91, 118]));
        assert_eq!((part.first, part.row, part.blocks.len()), ([0, 0], 2, 4));
        for block in [[0, 0], [1, 0], [0, 1], [1, 1]] {
            assert!(part.block(block) == all.block(block), "{block:?}");
        }
    }
}

/// The slower a patch turns the farther apart, as on a larger paper — and no
/// farther than a thirty-second of that.
#[test]
fn a_patch_is_known_by_places_as_far_apart_as_it_turns() {
    // Where a wave turns back, the middle of the paper's height.
    let of = |wide: i32, high: i32, by: f64| {
        let wave = |across: usize, _| [0.0, [0.0, by, -by, 0.0][across]];
        let patch = Patch::of([0, 0, wide, high], wave);
        let at = patch.goes([0.2113, 0.5]).map(|at| at as i32);
        let known = known(&patch, [at[0], at[1], at[0] + 1, at[1] + 1]);
        known.block(at.map(|at| at >> 6)).as_ref().expect("a block").apart
    };
    assert_eq!([of(20, 900, 0.0), of(64, 100, 0.0), of(1920, 1080, 0.0)], [1, 2, 32]);
    assert_eq!([of(1920, 1080, 1.0), of(1920, 1080, 9.0)], [32, 16]);
    // And closer yet by its edge, past which it goes straight on.
    assert_eq!([of(256, 256, 1.0), of(256, 256, 9.0)], [4, 2]);
}

/// Every edge drawn out, the corners a tenth as large; an arc whose ends
/// stand nearly up; and a turn about the middle.
fn far_bent(paper: [i32; 4]) -> [Patch; 3] {
    let blown = |across: usize, down: usize| {
        let out = |at: usize, along: usize| if along % 3 == 0 { 0.0 } else { [-0.3, 0.0, 0.0, 0.3][at] };
        [out(across, down), out(down, across)]
    };
    let arch = |across: usize, _| [[0.0, -0.27, 0.27, 0.0][across], [0.0, -0.53, -0.53, 0.0][across]];
    let turned = |across: usize, down: usize| match (across, down) {
        (1, 1) => [1.0, 0.0],
        (2, 1) => [0.0, 1.0],
        (2, 2) => [-1.0, 0.0],
        (1, 2) => [0.0, -1.0],
        _ => [0.0; 2],
    };
    [Patch::of(paper, blown), Patch::of(paper, arch), Patch::of(paper, turned)]
}

/// How far from its middle the paper's place each pixel is read from is
/// drawn, of as many places all over it, the nearest first — but where it is
/// read from nowhere: by a fold and by an edge its middle may lie past all
/// that is drawn on it, of no more than one in a hundred.
fn off_by(patch: &Patch) -> Vec<f64> {
    let (known, lays) = (known(patch, patch.lays()), patch.lays());
    let read: Vec<Option<f64>> = (0..120 * 120)
        .map(|at| [at % 120, at / 120].map(|at| (f64::from(at) + 0.5) / 120.0))
        .map(|place| patch.goes(place).map(|at| at.floor() as i32))
        .filter(|&[x, y]| (lays[0]..lays[2]).contains(&x) && (lays[1]..lays[3]).contains(&y))
        .map(|pixel| {
            let there = patch.goes(share(patch, known.read(pixel)?));
            Some((there[0] - f64::from(pixel[0]) - 0.5).hypot(there[1] - f64::from(pixel[1]) - 0.5))
        })
        .collect();
    let mut off: Vec<f64> = read.iter().copied().flatten().collect();
    assert!(off.len() * 100 >= read.len() * 99, "{} of {} are read from nowhere", read.len() - off.len(), read.len());
    off.sort_by(f64::total_cmp);
    off
}

#[test]
fn a_pixel_between_the_places_is_read_from_where_it_is_drawn() {
    // A small paper has more of its pixels where the arc stands up.
    for (paper, worst) in [(ODD, 980), ([0, 0, 1920, 1080], 1000)] {
        for (which, patch) in far_bent(paper).iter().enumerate() {
            let off = off_by(patch);
            let of = |share: usize| off[(off.len() - 1) * share / 1000];
            let [half, most, worst] = [500, 950, worst].map(of);
            assert!(half < 0.01 && most < 0.0625 && worst < 0.2, "{which} of {paper:?}: {half} · {most} · {worst}");
        }
    }
}

/// Where two patches meet the turns of one are not the next one's: a pixel
/// between the places is off by no more for that than shows.
#[test]
fn a_pixel_where_two_patches_meet_is_read_from_where_it_is_drawn() {
    // By a third of a cell at the most: none is turned over.
    let pulled = |i: usize, j: usize| match (i, j) {
        (2, 1) => [0.28, 0.2],
        (1, 3) => [-0.24, 0.32],
        (3, 2) => [0.0, -0.33],
        _ => [0.0; 2],
    };
    for paper in [ODD, [0, 0, 1920, 1080]] {
        for (which, cells) in [[4, 4], [16, 9]].into_iter().enumerate() {
            let of_a_cell = |i: usize, j: usize| [0, 1].map(|way| pulled(i, j)[way] / cells[way] as f64);
            let off = off_by(&Patch::through(paper, cells, of_a_cell));
            let of = |share: usize| off[(off.len() - 1) * share / 1000];
            let [half, most, worst] = [500, 950, 1000].map(of);
            assert!(half < 0.01 && most < 0.0625 && worst < 0.25, "{which} of {paper:?}: {half} · {most} · {worst}");
        }
    }
}

/// Many patches, each bent its own way, are read from where they are drawn:
/// a few in one block, wide ones that turn by a jump where they meet, and as
/// many as there may be — where those lie over each other, too, from one of
/// the places drawn there and not from beside them.
#[test]
fn a_pixel_of_many_patches_is_read_from_where_it_is_drawn() {
    const WIDE: [i32; 4] = [0, 0, 1920, 1080];
    // By so much of a patch at the most.
    let thrown = |cells: [usize; 2], far: f64, seed: usize| {
        move |i: usize, j: usize| {
            let chance = |way: usize| ((i * 7919 + j * 104_729 + (way + seed) * 1_299_709) % 1000) as f64 / 500.0 - 1.0;
            [0, 1].map(|way| far * chance(way + 1) / cells[way] as f64)
        }
    };
    // Every other column up, those between them down.
    let zigzag = |i: usize, j: usize| [0.0, if (1..3).contains(&j) { [0.3, -0.3][i % 2] } else { 0.0 }];
    for (which, patch, most) in [
        ("few in a block", Patch::through(ODD, [16, 16], thrown([16, 16], 0.45, 0)), 0.0625),
        ("wide", Patch::through(WIDE, [12, 12], thrown([12, 12], 0.45, 0)), 0.125),
        ("many", Patch::through(WIDE, [64, 64], thrown([64, 64], 0.45, 0)), 0.25),
        ("over each other", Patch::through(WIDE, [64, 3], thrown([64, 3], 0.6, 3)), 2.0),
        ("up and down", Patch::through(WIDE, [64, 3], zigzag), 2.0),
    ] {
        let worst = *off_by(&patch).last().expect("a pixel");
        assert!(worst < most, "{which}: {worst}");
    }
}

/// Nets that lie over themselves, their edges as they were: a handle carried
/// next to another, as in the app (12-31), and two past each other.
fn lapped(paper: [i32; 4]) -> [Patch; 2] {
    let of_a_cell = |by: [f64; 2]| by.map(|by| by / 7.0);
    let near = move |i: usize, j: usize| if (i, j) == (3, 3) { of_a_cell([0.78, 0.82]) } else { [0.0; 2] };
    let past = move |i: usize, j: usize| if (i, j) == (4, 4) { of_a_cell([-0.63, -1.07]) } else { near(i, j) };
    [Patch::through(paper, [7, 7], near), Patch::through(paper, [7, 7], past)]
}

/// Nets with an edge that lies over the rest: one of its handles drawn in
/// over two others, and a corner over three.
fn lapped_by_an_edge(paper: [i32; 4]) -> [Patch; 2] {
    let drawn = |at: (usize, usize), by: [f64; 2]| {
        Patch::through(paper, [7, 7], move |i, j| if (i, j) == at { by.map(|by| by / 7.0) } else { [0.0; 2] })
    };
    [drawn((0, 3), [2.6, 0.3]), drawn((0, 0), [3.2, 3.1])]
}

/// A net bent round until its end lies over its beginning, a little further
/// in: it turns over nowhere.
fn round_over_itself(paper: [i32; 4]) -> Patch {
    let cells = [12, 2];
    Patch::through(paper, cells, |i, j| {
        let (round, down) = (i as f64 / cells[0] as f64, j as f64 / cells[1] as f64);
        let (turn, far) = (std::f64::consts::TAU * (1.13 * round - 0.25), (0.48 - 0.08 * round) * (1.0 - 0.45 * down));
        [0.5 + far * turn.cos() - round, 0.5 + far * turn.sin() - down]
    })
}

/// A mesh whose every handle is carried far over others: many of its parts
/// lie over each other all over it.
fn crumpled(paper: [i32; 4]) -> Patch {
    let far = |i: usize, j: usize| [0.3 * (j as f64 * 1.9).sin(), 0.3 * (i as f64 * 1.3).cos()];
    Patch::through(paper, [16, 16], far)
}

/// Places all over a net, `side` a side.
fn places_all_over(side: usize) -> impl Iterator<Item = [f64; 2]> {
    (0..side * side).map(move |at| [at % side, at / side].map(|at| (at as f64 + 0.5) / side as f64))
}

/// ↩️A block of 64 pixels a side whose middle the search did not come to was
/// told as one nothing is drawn on: a square hole by a fold (12-31, in the
/// app).
#[test]
fn a_net_that_lies_over_itself_leaves_no_hole() {
    for paper in [[0, 0, 2340, 1654], WHOLE] {
        for (which, patch) in lapped(paper).iter().enumerate() {
            let known = known(patch, patch.lays());
            for pixel in places_all_over(300).map(|place| patch.goes(place).map(|at| at.floor() as i32)) {
                let place = share(patch, known.read(pixel).unwrap_or_else(|| panic!("{which} of {paper:?}: nothing at {pixel:?}")));
                let there = patch.goes(place);
                let off = (there[0] - f64::from(pixel[0]) - 0.5).hypot(there[1] - f64::from(pixel[1]) - 0.5);
                assert!(off < 0.75, "{which} of {paper:?} at {pixel:?}: {off}");
            }
        }
    }
}

/// 📐Of the places drawn at a pixel's middle the first from the paper's upper
/// left shows, a pixel down as far as two across — but on a fold's very line,
/// where the first ends less than a pixel on, what lies under that or nothing.
#[test]
fn of_what_lies_over_itself_the_first_shows() {
    let paper = [0, 0, 2340, 1654];
    let more = [round_over_itself(paper), crumpled(paper)];
    let patches = lapped(paper).into_iter().chain(lapped_by_an_edge(paper)).chain(more);
    for (which, patch) in patches.enumerate() {
        let known = known(&patch, patch.lays());
        let order = |place: [f64; 2]| place[0] * 2340.0 + 2.0 * place[1] * 1654.0;
        let mut over = 0;
        for place in places_all_over(300) {
            let pixel = patch.goes(place).map(|at| at.floor() as i32);
            let beside = |by: [f64; 2]| patch.beside(place, [0, 1].map(|way| f64::from(pixel[way]) + 0.5 + by[way]));
            let Some(place) = beside([0.0; 2]) else { continue };
            let shown = known.read(pixel).map(|shown| share(&patch, shown));
            let by = shown.map_or(f64::INFINITY, |shown| order(shown) - order(place));
            let ends = || [[1.0, 0.0], [-1.0, 0.0], [0.0, 1.0], [0.0, -1.0]].iter().any(|&by| beside(by).is_none());
            assert!(by < 8.0 || ends(), "{which} at {pixel:?}: {shown:?} for {place:?}");
            over += usize::from(by < -40.0);
        }
        assert!(over > 200, "{which}: {over} lie under others");
    }
}

/// The kernel reads a cell told pixel by pixel as it is told, and what is
/// drawn on a pixel is there whole.
#[test]
fn what_lies_over_itself_is_drawn_as_it_is_told() {
    let mut two = 0;
    for (which, patch) in lapped(WHOLE).iter().chain(&lapped_by_an_edge(WHOLE)).enumerate() {
        let known = known(patch, patch.lays());
        let (mut one, mut none) = (0, 0);
        for ((x, y), out) in pixels().zip(made(patch, slow)) {
            let Some(alone) = known.alone([x, y]) else { continue };
            if alone.is_empty() {
                assert_eq!(out, 0, "{which} at ({x}, {y})");
                none += 1;
                continue;
            }
            // No edge of the paper in what it takes in, of a picture that
            // goes evenly: the mean of that is what its place shows.
            let within = |Side { place, wide, .. }: &Side| {
                let far = 1.0 + 2.0 * wide;
                (0..2).all(|way| (far..[383.0, 255.0][way] - far).contains(&place[way]))
            };
            if !alone.iter().all(within) {
                continue;
            }
            one += 1;
            two += usize::from(alone.len() > 1);
            let of = |Side { place: [x, y], .. }: &Side, c: usize| [x / 2.0, y / 2.0, (x + y) / 4.0, 255.0][c];
            let told = [0, 1, 2, 3].map(|c| alone.iter().map(|side| side.part * of(side, c)).sum::<f64>());
            let out = laid(out);
            let far = (0..4).map(|c| (out[c] - told[c]).abs()).fold(0.0, f64::max);
            assert!(far < 1.6, "{which} at ({x}, {y}): {out:?} for {told:?}");
        }
        assert!(one > 100, "{which}: {one}");
        assert_eq!(none > 0, which > 1, "{which}: {none} of nothing");
    }
    assert!(two > 50, "{two} of two sides");
}

/// ↩️A pixel by the edge of what lies over the rest was clear by what of it
/// lay past that edge, and nothing under it showed there: a dotted line along
/// a corner drawn in (12-31).
#[test]
fn what_lies_over_the_rest_is_whole_to_its_edge() {
    let more = [round_over_itself(WHOLE), crumpled(WHOLE)];
    let patches = lapped(WHOLE).into_iter().chain(lapped_by_an_edge(WHOLE)).chain(more);
    let mut by_an_edge = 0;
    for (which, patch) in patches.enumerate() {
        let known = known(&patch, patch.lays());
        // What of the net is drawn at each pixel's middle, by its places.
        let mut drawn: std::collections::HashMap<[i32; 2], Vec<[f64; 2]>> = Default::default();
        for place in places_all_over(400) {
            let pixel = patch.goes(place).map(|at| at.floor() as i32);
            if let Some(place) = patch.beside(place, pixel.map(|at| f64::from(at) + 0.5)) {
                drawn.entry(pixel).or_default().push(place);
            }
        }
        let far = |a: [f64; 2], b: [f64; 2]| ((a[0] - b[0]) * 384.0).hypot((a[1] - b[1]) * 256.0);
        for ((x, y), out) in pixels().zip(made(&patch, slow)) {
            let Some(places) = drawn.get(&[x, y]) else { continue };
            let Some(shown) = known.read([x, y]).map(|shown| share(&patch, shown)) else { continue };
            if !places.iter().any(|&place| far(place, shown) > 4.0) {
                continue;
            }
            // Of a fold over nothing a part, by a pixel nothing is drawn on.
            let is_there = |by: [i32; 2]| drawn.contains_key(&[x + by[0], y + by[1]]);
            let over_nothing = (0..9).any(|by| !is_there([by % 3 - 1, by / 3 - 1]));
            let whole = laid(out)[3] == 255.0;
            assert!(whole || over_nothing, "{which} at ({x}, {y}): of {shown:?} over {places:?}");
            let near = |way: usize, size: f64| shown[way].min(1.0 - shown[way]) * size < 1.0;
            by_an_edge += usize::from(near(0, 384.0) || near(1, 256.0));
        }
    }
    assert!(by_an_edge > 50, "{by_an_edge} by an edge");
}

/// ↩️A pixel all but on a fold's line read hundreds of the paper's pixels
/// round its place, though a few are drawn on it: a dotted line of whatever
/// lay so far off (12-31, in the app).
#[test]
fn a_pixel_by_a_fold_reads_no_farther_than_what_is_drawn_on_it() {
    let (side, far_in) = (1200, 12.0);
    let [_, corner] = lapped_by_an_edge(WHOLE);
    let mut by_a_fold = 0;
    for (which, patch) in lapped(WHOLE).into_iter().chain([corner, crumpled(WHOLE)]).enumerate() {
        let known = known(&patch, patch.lays());
        // The places of the net drawn on each pixel, a third of one apart.
        let mut drawn: std::collections::HashMap<[i32; 2], Vec<[f64; 2]>> = Default::default();
        for place in places_all_over(side) {
            let at = [place[0] * 384.0 - 0.5, place[1] * 256.0 - 0.5];
            drawn.entry(patch.goes(place).map(|at| at.floor() as i32)).or_default().push(at);
        }
        for (&pixel, places) in &drawn {
            let Some(&[Side { place: shown, wide, part }, ..]) = known.alone(pixel) else { continue };
            // Most of it drawn from there, and no edge of the paper by it,
            // which ends what is drawn there.
            if part < 0.5 || (0..2).any(|way| shown[way].min([384.0, 256.0][way] - shown[way]) < far_in) {
                continue;
            }
            // Those that hang together with the one it shows.
            let mut off: Vec<f64> = places.iter().map(|at| (at[0] - shown[0]).hypot(at[1] - shown[1])).collect();
            off.sort_by(f64::total_cmp);
            let last = off.windows(2).find(|two| two[1] - two[0] > 2.0).map_or(off[off.len() - 1], |two| two[0]);
            assert!(wide / 2.0 < last + 2.0, "{which} at {pixel:?}: {wide} wide, though {last} is the farthest of {shown:?}");
            by_a_fold += usize::from(wide > 6.0);
        }
    }
    assert!(by_a_fold > 20, "{by_a_fold} by a fold");
}

/// ↩️What lay over the rest ended in steps, a pixel being of the one side or
/// the other (12-31, in the app).
#[test]
fn what_lies_over_the_rest_ends_by_how_much_of_a_pixel_it_covers() {
    // Red up to its middle and blue from there on.
    let picture = |x: i32, _| if x < 64 { 0xff00_00ff } else { 0xffff_0000 };
    // Laid in an S, its first part over its last; and turned back over nothing.
    for (across, under) in [([0.0, 1.4, -0.4, 1.0], 1.0), ([0.0, 1.0, 0.6, 0.1], 0.0)] {
        // Its folds go a little aslant.
        let slant = 0.1;
        let patch = Patch::of(WHOLE, |i, j| [across[i] - i as f64 / 3.0 + slant * j as f64 / 3.0, 0.0]);
        let goes = |t: f64| (0..4).map(|i| bernstein(t)[i] * across[i]).sum::<f64>();
        let fold = (0..60_000).map(|at| goes(at as f64 / 1e5)).fold(0.0, f64::max);
        let ends = |y: f64| (fold + slant * y / 256.0) * 384.0 - 128.0;
        let mut parts = 0;
        for ((x, y), out) in pixels().zip(made(&patch, picture)) {
            if (ends(f64::from(y)) - f64::from(x)).abs() > 3.0 {
                continue;
            }
            let covers = |at: i32| (ends(f64::from(y) + (f64::from(at) + 0.5) / 64.0) - f64::from(x)).clamp(0.0, 1.0);
            let over = (0..64).map(covers).sum::<f64>() / 64.0;
            let told = [over, 0.0, (1.0 - over) * under, over + (1.0 - over) * under];
            let out = laid(out).map(|channel| channel / 255.0);
            let far = (0..4).map(|c| (out[c] - told[c]).abs()).fold(0.0, f64::max);
            assert!(far < 0.1, "({x}, {y}) of {across:?}: {out:?} for {told:?}");
            parts += usize::from((0.2..0.8).contains(&over));
        }
        assert!(parts > 100, "{parts} in part");
    }
}

/// A patch and its parts are one surface: they draw one picture.
#[test]
fn a_patch_cut_in_parts_draws_what_it_draws_whole() {
    for (which, patch) in bent()[..3].iter().enumerate() {
        for parts in [[evenly(2), evenly(1)], [vec![0.0, 0.1, 0.9, 1.0], evenly(4)]] {
            let pairs = pixels().zip(made(patch, slow)).zip(made(&patch.cut(parts.clone()), slow));
            for (((x, y), whole), parts) in pairs {
                let (whole, parts) = (laid(whole), laid(parts));
                // By its edge a pixel is there by a part of itself.
                let slack = if whole[3] == 255.0 && parts[3] == 255.0 { 1.5 } else { 12.0 };
                for c in 0..4 {
                    assert!((whole[c] - parts[c]).abs() < slack, "{which} at ({x}, {y}): {parts:?} for {whole:?}");
                }
            }
        }
    }
}

fn made(patch: &Patch, picture: impl Fn(i32, i32) -> u32) -> Vec<u32> {
    held(&chained(tiles(&picture), &[Op::Colour(patch.colour())]).expect("chain"))
}

/// Of the paper alone, whatever lies past it.
#[test]
fn a_patch_at_rest_leaves_the_paper_as_it_was() {
    let on = |x: i32, y: i32| (ODD[0]..ODD[2]).contains(&x) && (ODD[1]..ODD[3]).contains(&y);
    let paper: Vec<u32> = pixels().map(|(x, y)| if on(x, y) { ink(x, y) } else { 0 }).collect();
    assert!(made(&still(), ink) == paper);
    assert!(made(&Patch::through(ODD, [5, 3], |_, _| [0.0; 2]), ink) == paper);
    let moved = Patch::of(ODD, |_, _| [21.0 / 231.0, -9.0 / 188.0]);
    let there: Vec<u32> = pixels().map(|(x, y)| if on(x - 21, y + 9) { ink(x - 21, y + 9) } else { 0 }).collect();
    assert!(made(&moved, ink) == there);
}

/// A picture that goes slowly, so a place a tenth of a pixel off shows as
/// less than a level.
fn slow(x: i32, y: i32) -> u32 {
    let (x, y) = ((x + 128) as u32, y as u32);
    0xff00_0000 | (x / 2) | (y / 2) << 8 | ((x + y) / 4) << 16
}

#[test]
fn a_picture_is_drawn_as_the_patch_bends_it() {
    for (which, patch) in bent()[..3].iter().chain(&meshes()).enumerate() {
        let [left, top, right, bottom] = patch.paper;
        let mut seen = 0;
        for ((x, y), out) in pixels().zip(made(patch, slow)).step_by(31) {
            let told = patch.drawn_from([f64::from(x) + 0.5, f64::from(y) + 0.5]);
            let out = laid(out);
            let Some(place) = told else { continue };
            let size = patch.size();
            let at = [0, 1].map(|way| f64::from([left, top][way]) + place[way] * size[way] - 0.5);
            // Half a pixel in from its edge it begins to be clear, and more
            // where a pixel takes in more.
            let inside = |at: f64, from: i32, end: i32| (f64::from(from) + 0.6..f64::from(end) - 1.6).contains(&at);
            if !inside(at[0], left, right) || !inside(at[1], top, bottom) {
                continue;
            }
            seen += 1;
            let told = [(at[0] + 128.0) / 2.0, at[1] / 2.0, (at[0] + 128.0 + at[1]) / 4.0, 255.0];
            for c in 0..4 {
                assert!((out[c] - told[c]).abs() < 1.6, "{which} at ({x}, {y}): {out:?} for {told:?}");
            }
        }
        assert!(seen > 800, "{which}: {seen}");
    }
}

/// Drawn smaller, a pixel is the mean of what lies all over it: of one place
/// up to a pixel and a half wide, and of two, four or eight a side past that,
/// by the way it is the wider.
#[test]
fn a_patch_drawn_smaller_takes_the_mean_of_what_a_pixel_takes_in() {
    let paper = [-61, 14, 170, 201];
    let once = |x: i32, y: i32| {
        let on = (paper[0]..paper[2]).contains(&x) && (paper[1]..paper[3]).contains(&y);
        if on { laid(ink(x, y)) } else { [0.0; 4] }
    };
    let between = |[x, y]: [f64; 2]| -> [f64; 4] {
        let (i, j) = ((x - 0.5).floor(), (y - 0.5).floor());
        let (part, down) = (x - 0.5 - i, y - 0.5 - j);
        let at = |right: i32, under: i32| once(paper[0] + i as i32 + right, paper[1] + j as i32 + under);
        let [a, b, c, d] = [at(0, 0), at(1, 0), at(0, 1), at(1, 1)];
        std::array::from_fn(|q| (a[q] * (1.0 - part) + b[q] * part) * (1.0 - down) + (c[q] * (1.0 - part) + d[q] * part) * down)
    };
    for ([across, down], side) in [([0.9, 0.67], 1), ([0.66, 1.0], 2), ([0.9, 0.34], 2), ([0.3, 0.5], 4), ([0.1, 0.2], 8)] {
        let smaller = |i: usize, j: usize| [i as f64 / 3.0 * (across - 1.0), j as f64 / 3.0 * (down - 1.0)];
        let mut seen = 0;
        for ((x, y), out) in pixels().zip(made(&Patch::of(paper, smaller), ink)) {
            let mut told = [0.0; 4];
            for at in 0..side * side {
                let [i, j] = [at % side, at / side].map(|at| (f64::from(at) + 0.5) / f64::from(side));
                let one = between([(f64::from(x - paper[0]) + i) / across, (f64::from(y - paper[1]) + j) / down]);
                told = std::array::from_fn(|c| told[c] + one[c] / f64::from(side * side));
            }
            let out = laid(out);
            for c in 0..4 {
                assert!((out[c] - told[c]).abs() < 1.2, "{across} by {down} at ({x}, {y}): {out:?} for {told:?}");
            }
            seen += usize::from(out[3] > 0.0);
        }
        assert!(seen as f64 > 231.0 * 187.0 * across * down * 0.8, "{seen}");
    }
}

/// Where the patch turns over there is nothing of it: between the last place
/// on one side of that and the first on the other lies none.
#[test]
fn nothing_is_drawn_where_the_patch_turns_over() {
    let crossed = |across: usize, down: usize| [0.0, [0.0, -2.0, 2.0, 0.0][across] * (1.0 - 2.0 * down as f64 / 3.0)];
    let out = made(&Patch::of([0, 0, 256, 256], crossed), |_, _| 0xff80_8080);
    let drawn = |x: i32| pixels().zip(&out).filter(|&((at, _), &out)| at == x && out >> 24 != 0).count();
    assert_eq!([drawn(40) > 100, drawn(200) > 20, drawn(240) > 60], [true; 3]);
    let least = (150..240).map(drawn).fold(256, usize::min);
    assert!(least < 6, "{least}");
}

/// Edges that stay, and within them a wave, a turn about the middle and that
/// drawn as large as the edges let it; every edge drawn out, as an oval
/// through its corners; and the paper as half a ring's edges have it, which
/// stand up at their ends.
fn within_its_edges(paper: [i32; 4]) -> [Patch; 5] {
    let inner = |of: [[f64; 2]; 4]| {
        move |across: usize, down: usize| match (across, down) {
            (1 | 2, 1 | 2) => of[2 * (down - 1) + across - 1],
            _ => [0.0; 2],
        }
    };
    let waved = inner([[0.0, 1.0], [0.0, -1.0], [0.0, 1.0], [0.0, -1.0]]);
    let turned = inner([[1.8, 0.0], [0.0, 1.8], [0.0, -1.8], [-1.8, 0.0]]);
    let most = 4.0 / 9.0;
    let larger = inner([[-most, -most], [most, -most], [-most, most], [most, most]]);
    let out = |at: usize, along: usize| match (at, along) {
        (0, 1 | 2) => -0.276,
        (3, 1 | 2) => 0.276,
        (1, 0 | 3) => -0.057,
        (2, 0 | 3) => 0.057,
        (1, _) => -0.15,
        (2, _) => 0.15,
        _ => 0.0,
    };
    let oval = |across: usize, down: usize| [out(across, down), out(down, across)];
    let arch = |across: usize, _| [[0.0, -1.0 / 3.0, 1.0 / 3.0, 0.0][across], [0.0, -2.0 / 3.0, -2.0 / 3.0, 0.0][across]];
    [Patch::of(paper, waved), Patch::of(paper, turned), Patch::of(paper, larger), Patch::of(paper, oval), Patch::of(paper, arch)]
}

/// However it goes on past its edges, where none of the paper is drawn there
/// is none of it.
#[test]
fn nothing_is_drawn_off_the_patch() {
    const SMALL: [i32; 4] = [-20, 70, 130, 160];
    let patches = [ODD, SMALL].map(|paper| [within_its_edges(paper).to_vec(), far_bent(paper).to_vec()].concat()).concat();
    for (which, patch) in patches.iter().chain(&bent()[..3]).chain(&meshes()).enumerate() {
        // Every pixel one of so many places all over it is drawn on, and
        // those three round it.
        let mut on = vec![false; 384 * 256];
        for at in 0..700 * 700 {
            let [x, y] = patch.goes([at % 700, at / 700].map(|at| f64::from(at) / 699.0)).map(|at| at.floor() as i32);
            for (x, y) in (-3..=3).flat_map(|i| (-3..=3).map(move |j| (x + i, y + j))) {
                if (-128..256).contains(&x) && (0..256).contains(&y) {
                    on[(y * 384 + x + 128) as usize] = true;
                }
            }
        }
        let out = made(patch, |_, _| 0xff80_8080);
        let off = pixels().zip(out).filter(|&((x, y), out)| out != 0 && !on[(y * 384 + x + 128) as usize]);
        assert_eq!(off.map(|(at, _)| at).collect::<Vec<_>>(), [], "{which}");
    }
}

/// By an edge that all but stands still as it is drawn, or one that stands
/// up, a pixel takes in what lies there and nothing of what is drawn farther
/// in — of a picture that says of each pixel which one it is. An arch's feet
/// are tips, their few pixels a mix of what comes to them.
#[test]
fn a_pixel_by_an_edge_takes_in_what_is_drawn_there() {
    let paper = [0, 0, 256, 256];
    let of_itself = |x: i32, y: i32| if (0..256).contains(&x) { 0xff00_0000 | (y as u32) << 8 | x as u32 } else { 0 };
    let [waved, turned, larger, _, arch] = within_its_edges(paper);
    for (which, patch, tips) in [("waved", waved, 0), ("turned", turned, 0), ("larger", larger, 0), ("an arch", arch, 8)] {
        // Between which places of the paper lies what is drawn on a pixel or
        // on one beside it.
        let mut from = vec![[[f64::INFINITY, f64::NEG_INFINITY]; 2]; 256 * 256];
        for at in 0..1200 * 1200 {
            let place = [at % 1200, at / 1200].map(|at| f64::from(at) / 1199.0);
            let [x, y] = patch.goes(place).map(|at| at.floor() as i32);
            for (x, y) in (-1..=1).flat_map(|i| (-1..=1).map(move |j| (x + i, y + j))) {
                if (0..256).contains(&x) && (0..256).contains(&y) {
                    let ways = from[(y * 256 + x) as usize].iter_mut().zip(place);
                    ways.for_each(|(way, at)| *way = [way[0].min(at * 256.0), way[1].max(at * 256.0)]);
                }
            }
        }
        let farther = pixels().zip(made(&patch, of_itself)).filter(|&((x, y), out)| {
            // What a straight byte says of a place, by how much there is of it.
            let slack = 1.5 + 300.0 / f64::from((out >> 24).max(1));
            x >= 0 && out >> 24 != 0 && from[(y * 256 + x) as usize].iter().zip([out & 0xff, out >> 8 & 0xff]).any(|(&[least, most], read)| {
                let read = f64::from(read) + 0.5;
                read < least - slack || read > most + slack
            })
        });
        let farther: Vec<_> = farther.map(|(at, _)| at).collect();
        assert!(farther.len() <= tips, "{which}: {} at {farther:?}", farther.len());
    }
}

/// Half a pixel past its edge there is half of it, and past that none.
#[test]
fn past_its_edge_there_is_nothing() {
    let patch = Patch::of([0, 40, 100, 140], |_, down| [0.0, if down == 0 { 0.105 } else { 0.0 }]);
    let grey = |_, _| 0xff80_8080;
    let out = made(&patch, grey);
    let column: Vec<u32> = pixels().zip(out).filter(|&((x, y), _)| x == 50 && (48..53).contains(&y)).map(|(_, out)| out >> 24).collect();
    // Its upper edge lies at 50.5.
    assert_eq!([column[0], column[1], column[4]], [0, 0, 255]);
    assert!((124..132).contains(&column[2]), "{column:?}");
}

#[test]
fn it_reads_the_paper_and_no_more() {
    let [_, patch, ..] = bent();
    let on = |x: i32, y: i32| (ODD[0]..ODD[2]).contains(&x) && (ODD[1]..ODD[3]).contains(&y);
    assert!(made(&patch, ink) == made(&patch, |x, y| if on(x, y) { ink(x, y) } else { 0 }));
    assert_eq!(patch.colour().reads([240, 0, 241, 1]), ODD);
}

#[test]
fn a_patch_past_what_its_sums_hold_is_refused() {
    let named = still().named();
    let but = |at: usize, word: u32| {
        let mut named = named.clone();
        named[at] = word;
        warped_words(&named).is_some()
    };
    assert!(but(0, -100i32 as u32), "⛔premise");
    for (at, word) in [(0, (-(1i32 << 16)) as u32), (2, ODD[0] as u32), (3, 1 << 16), (4, (-(1i32 << 16)) as u32), (7, 0), (6, 1 << 16)] {
        assert!(!but(at, word), "{at}: {word}");
    }
    for far in [1_048_576.0f64, -1_048_576.0, f64::NAN, f64::INFINITY] {
        assert!(!but(11, (far.to_bits() >> 32) as u32), "{far}");
    }
}

#[test]
fn as_many_places_are_named_as_so_many_patches_are_drawn_by() {
    let mesh = |cells: [usize; 2]| Patch::through(ODD, cells, |_, _| [0.0; 2]).named();
    for cells in [[1, 1], [2, 5], [64, 1], [1, 64]] {
        let named = mesh(cells);
        assert!(warped_words(&named).is_some(), "{cells:?}");
        assert!(warped_words(&named[..named.len() - 4]).is_none(), "{cells:?}, one place fewer");
        assert!(warped_words(&[&named[..], &[0; 4]].concat()).is_none(), "{cells:?}, one place more");
        assert!(warped_words(&named[..9]).is_none(), "{cells:?}, no word of how many down");
    }
    for cells in [[65, 1], [1, 65]] {
        assert!(warped_words(&mesh(cells)).is_none(), "{cells:?}");
    }
    let mut none = still().named();
    for at in [8, 9] {
        none.truncate(10 + 4 * 4);
        none[at] = 0;
        assert!(warped_words(&none).is_none(), "none {at}");
        none[at] = 1;
    }
    // One of no width, one that ends before it begins, and one past the paper.
    for ends in [vec![0.0, 0.5, 0.5, 1.0], vec![0.0, 0.6, 0.4, 1.0], vec![0.0, 0.5, 1.5, 1.0], vec![0.0, 0.5, f64::NAN, 1.0]] {
        for way in [0, 1] {
            let mut mesh = Patch::through(ODD, [3, 3], |_, _| [0.0; 2]);
            mesh.ends[way] = ends.clone();
            assert!(warped_words(&mesh.named()).is_none(), "{ends:?} {way}");
        }
    }
}

/// `paper`'s picture turned about its middle, and `large` as large.
pub(super) fn turned_over(paper: [i32; 4], large: f64) -> Colour {
    let [_, _, turned] = far_bent(paper);
    let places = turned.places.iter().map(|place| place.map(|at| at * large));
    Patch { places: places.collect(), ..turned }.colour()
}

/// 🔬What finding where a patch is drawn from costs the CPU over 2048 pixels
/// square, the quickest of nine — run by hand: `cargo test --release -p
/// gpu_engine --lib -- --ignored --nocapture what_finding_a_patch_costs`.
#[test]
#[ignore = "measures the device: run by hand"]
fn what_finding_a_patch_costs() {
    let paper = [0, 0, 2048, 2048];
    let still = Patch::of(paper, |_, _| [0.0; 2]);
    let [blown, arch, turned] = far_bent(paper);
    let waves = |i: usize, j: usize| [0.02 * (j as f64 * 1.9).sin(), 0.02 * (i as f64 * 1.3).cos()];
    let [mesh, finest] = [[4, 4], [16, 16]].map(|cells| Patch::through(paper, cells, waves));
    let ([near, past], [edge, corner]) = (lapped(paper), lapped_by_an_edge(paper));
    let cases = [
        ("still", still),
        ("blown", blown),
        ("an arch", arch),
        ("turned", turned),
        ("a mesh of 4", mesh),
        ("of 16", finest),
        ("a handle by another", near),
        ("two past each other", past),
        ("an edge drawn in", edge),
        ("a corner", corner),
        ("all of it crumpled", crumpled(paper)),
    ];
    for (name, patch) in cases {
        let timed = || {
            let begun = std::time::Instant::now();
            let warped = warped_words(&patch.named()).expect("a warp");
            let (_, table) = std::hint::black_box(warped.known(paper));
            (begun.elapsed().as_secs_f64() * 1e3, table.len())
        };
        let took = (0..9).map(|_| timed()).fold((f64::MAX, 0), |least, one| if one.0 < least.0 { one } else { least });
        println!("{name}: {:.2} ms, {} words", took.0, took.1);
    }
}

/// Bent four ways, and drawn smaller.
#[test]
fn every_device_draws_the_pinned_patches() {
    let smaller = Patch::of(ODD, |across, down| [across as f64 / 3.0 * -0.7, down as f64 / 3.0 * -0.4]);
    let [wave, turned, apart, _] = bent();
    let patches = [wave, turned, apart, smaller].into_iter();
    let bytes: Vec<u8> = patches.flat_map(|patch| made(&patch, ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/a-warp", &bytes);
}

#[test]
fn every_device_draws_the_pinned_meshes() {
    let bytes: Vec<u8> = meshes().iter().flat_map(|patch| made(patch, ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/a-mesh-warp", &bytes);
}

#[test]
fn every_device_draws_the_pinned_laps() {
    let [.., folded] = bent();
    let patches = [folded, round_over_itself(WHOLE)].into_iter().chain(lapped(WHOLE)).chain(lapped_by_an_edge(WHOLE));
    let bytes: Vec<u8> = patches.flat_map(|patch| made(&patch, ink)).flat_map(u32::to_le_bytes).collect();
    assert_pinned("effects/a-lapped-warp", &bytes);
}

