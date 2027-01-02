//! A picture bent as a net of bicubic patches — fx Warp's one, fx Mesh
//! Warp's as many as its mesh has cells (warped.wgsl) —: the places the app
//! names them by, and where on the paper the pixels a few apart are drawn
//! from. A patch says where a place of the paper goes; a kernel asks the
//! other way about, which only a search answers — the same in every place
//! asked together and to the last bit on every device: sums, products and
//! quotients of doubles alone. Where the net lies over itself more than one
//! place goes to a pixel: `lapped.rs` says which of them shows.

mod lapped;

use lapped::{Lapped, Lies};

use super::placed::{holds, paper_of, rect};
use crate::device::by_every_core;

pub(super) const WARPED_WGSL: &str = include_str!("warped.wgsl");

/// The words before the places the app names one by: the paper's four sides
/// and those of what it lays, then how many patches lie across and down. The
/// rest are doubles, each its low word first: where one patch ends and the
/// next begins, across and then down, as shares of the paper; and the places
/// they are drawn by, across and down from its corner in pixels, row after
/// row — four a patch each way, the last of one the first of the next.
const NAMED: usize = 10;
/// How many patches a side at the most.
const CELLS: u32 = 64;
/// The words of its kernel.
pub(crate) const WARPED_WORDS: usize = 11;

/// The picture is known a block of 2^6 pixels a side at a time, from the
/// canvas's own corner, whoever asks.
const BLOCK_BITS: u32 = 6;
const BLOCK: i32 = 1 << BLOCK_BITS;
/// How many of them a core finds before it asks for the next ones: about
/// what a thread's making costs.
const AT_ONCE: usize = 8;
/// What the kernel finds of a block: where its places begin in the table,
/// and how far apart they lie, as a power of two — or [`NOTHING`] is drawn
/// there.
const HEAD: usize = 2;
const NOTHING: u32 = u32::MAX;
/// The words of a place known: where on the paper it is drawn from, across
/// and down, and how that way turns there, by the pixel across and down — the
/// first of that [`FOLDED`] where nothing is drawn between it and the next
/// ones: the patch turns over there, or lies nowhere near.
const KNOWN: usize = 6;
const FOLDED: u32 = 1 << 31;
/// In the same word: every pixel before the next ones is told by itself, as
/// far on from the block's first place as the word after this says.
const BY_PIXEL: u32 = FOLDED + 1;
/// The words of a pixel told by itself: its place, the ways from there to the
/// ones beside it, how much of it is drawn from there, of [`WHOLE`], and where
/// what the rest of it is drawn from is told, from the block's first place on
/// — 0 where nothing is.
const ALONE: usize = 8;
const WHOLE: u32 = 65536;
/// How much finer than a place the kernel counts between them, and the most
/// a turn is told: what its product still holds.
const FINER: f64 = 8.0;
const MOST: f64 = 1_048_575.0;
/// How far off a pixel may be read from, in pixels, at the very most — where
/// the patch does not turn faster than places two apart can tell.
const CLOSE: f64 = 1.0 / 16.0;
/// How far apart the places known along the paper's edge are drawn, in
/// pixels, at the most.
const ALONG: f64 = 16.0;
/// How many places, a side, a search may begin at, at the least.
const SEEDS: usize = 17;

type Point = [f64; 2];

/// A place, which way the patches lie there ([`Warped::face`]), and how far
/// off any of the paper lies on the canvas.
type Found = (Point, i32, f64);

/// One polynomial of the two: `[j][i]` times u^i · v^j.
type Cubic = [[f64; 4]; 4];

/// A place of the paper: where it goes, and how fast by u and by v.
struct Spot {
    at: Point,
    by_u: Point,
    by_v: Point,
}

/// `words` as warped.wgsl runs them, and what finds its table.
#[derive(Clone)]
pub(crate) struct Warped {
    paper: [i32; 4],
    lays: [i32; 4],
    size: Point,
    /// Where the patches begin and end, across and down, 0 to 1, and each, a
    /// row after another.
    ends: [Vec<f64>; 2],
    patches: Vec<[Cubic; 2]>,
    /// Some places a side: each its u and v, and where that goes.
    seeds: Vec<(Point, Point)>,
    /// The net in squares, where it may lie over itself.
    lapped: Option<Lapped>,
}

/// `named` as it may be run; `None` where a paper or what it lays is of no
/// pixel or 2^16 away or farther, or a place 2^20 pixels off or farther, or
/// none at all — or it names no patch, one that ends before it begins, or
/// more or fewer places than they are drawn by.
pub(crate) fn warped_words(named: &[u32]) -> Option<Warped> {
    let &[across, down] = named.get(8..NAMED)? else { return None };
    if !(1..=CELLS).contains(&across) || !(1..=CELLS).contains(&down) {
        return None;
    }
    let cells = [across, down].map(|cells| cells as usize);
    let row = 3 * cells[0] + 1;
    if named.len() != NAMED + 2 * (cells[0] + cells[1] - 2) + 4 * row * (3 * cells[1] + 1) {
        return None;
    }
    let (paper, lays) = (paper_of(named), rect(named, 4));
    let told: Vec<f64> = named[NAMED..]
        .chunks_exact(2)
        .map(|pair| f64::from_bits(u64::from(pair[0]) | u64::from(pair[1]) << 32))
        .collect();
    let (between, places) = told.split_at(cells[0] + cells[1] - 2);
    let (across, down) = between.split_at(cells[0] - 1);
    let ends = [across, down].map(|between| [&[0.0], between, &[1.0]].concat());
    if !ends.iter().all(|ends| ends.windows(2).all(|two| two[0] < two[1])) {
        return None;
    }
    let near = |sides: [i32; 4]| holds(sides) && sides.iter().all(|side| side.unsigned_abs() < 1 << 16);
    if !near(paper) || !near(lays) || !places.iter().all(|place| place.abs() < f64::from(1 << 20)) {
        return None;
    }
    let drawn_by = |cell: usize| -> [[Point; 4]; 4] {
        let (first, under) = (3 * (cell % cells[0]), 3 * (cell / cells[0]));
        std::array::from_fn(|j| std::array::from_fn(|i| [0, 1].map(|way| places[2 * ((under + j) * row + first + i) + way])))
    };
    let drawn_by: Vec<_> = (0..cells[0] * cells[1]).map(drawn_by).collect();
    let patch = |places: &[[Point; 4]; 4]| [0, 1].map(|way| cubic(places.map(|row| row.map(|place| place[way]))));
    let patches = drawn_by.iter().map(patch).collect();
    let size = [0, 1].map(|way| f64::from(paper[2 + way] - paper[way]));
    let mut warped = Warped { paper, lays, size, ends, patches, seeds: Vec::new(), lapped: None };
    // A little way in from the paper's edges: along one of those a patch may
    // stand still, and nothing is found from there.
    let [wide, high] = cells.map(|cells| SEEDS.max(2 * cells + 1));
    let share = |at: usize, side: usize| (1.0 + 126.0 * at as f64 / (side - 1) as f64) / 128.0;
    warped.seeds = (0..wide * high)
        .map(|at| [share(at % wide, wide), share(at / wide, high)])
        .map(|place| (place, warped.spot(place).at))
        .collect();
    warped.lapped = Lapped::of(&warped, &drawn_by);
    Some(warped)
}

/// Bernstein's sixteen as the powers' own.
fn cubic(places: Cubic) -> Cubic {
    let powers = |[a, b, c, d]: [f64; 4]| [a, 3.0 * (b - a), 3.0 * (a - 2.0 * b + c), d - a + 3.0 * (b - c)];
    let rows = places.map(powers);
    let columns: [[f64; 4]; 4] = std::array::from_fn(|i| powers(std::array::from_fn(|j| rows[j][i])));
    std::array::from_fn(|j| std::array::from_fn(|i| columns[i][j]))
}

/// A cubic's value, how fast it goes, and how fast that turns.
fn along([a, b, c, d]: [f64; 4], t: f64) -> [f64; 3] {
    [a + t * (b + t * (c + t * d)), b + t * (2.0 * c + t * 3.0 * d), 2.0 * (c + t * 3.0 * d)]
}

/// The places beside `at` of a square of them, `side` a side.
fn beside(at: usize, side: usize) -> impl Iterator<Item = usize> {
    let (across, down) = (at % side, at / side);
    let near = [
        (across > 0).then(|| at - 1),
        (across + 1 < side).then_some(at + 1),
        (down > 0).then(|| at - side),
        (down + 1 < side).then_some(at + side),
    ];
    near.into_iter().flatten()
}

fn apart(a: Point, b: Point) -> f64 {
    let [x, y] = [a[0] - b[0], a[1] - b[1]];
    x * x + y * y
}

/// Whether that is on the paper.
fn on_it([u, v]: Point) -> bool {
    (0.0..=1.0).contains(&u) && (0.0..=1.0).contains(&v)
}

impl Warped {
    /// What it reads: from anywhere on the paper.
    pub(super) fn paper(&self) -> [i32; 4] {
        self.paper
    }

    /// How many patches lie across and down.
    fn cells(&self) -> [usize; 2] {
        [0, 1].map(|way| self.ends[way].len() - 1)
    }

    /// The patch a place lies in — past the paper's edge the one by it —, how
    /// far in that, and how many like it the paper is across and down.
    fn within(&self, place: Point) -> (usize, Point, Point) {
        let own = [0, 1].map(|way| {
            let ends = &self.ends[way];
            let cell = ends[1..ends.len() - 1].partition_point(|&end| end <= place[way]);
            (cell, ends[cell], ends[cell + 1] - ends[cell])
        });
        let [(i, left, wide), (j, top, high)] = own;
        (j * self.cells()[0] + i, [(place[0] - left) / wide, (place[1] - top) / high], [1.0 / wide, 1.0 / high])
    }

    fn spot(&self, place: Point) -> Spot {
        let (cell, [u, v], [wide, high]) = self.within(place);
        let [x, y] = [0, 1].map(|way| {
            let rows = self.patches[cell][way].map(|row| along(row, u));
            let [value, by_v, _] = along(rows.map(|row| row[0]), v);
            let [by_u, ..] = along(rows.map(|row| row[1]), v);
            [value, by_u * wide, by_v * high]
        });
        Spot { at: [x[0], y[0]], by_u: [x[1], y[1]], by_v: [x[2], y[2]] }
    }

    /// Which way over the paper the pixel drawn at a place goes to the one
    /// beside it, and to the one under it; none where its patch stands still.
    fn ways(&self, Spot { by_u, by_v, .. }: &Spot) -> Option<[Point; 2]> {
        let whole = by_u[0] * by_v[1] - by_v[0] * by_u[1];
        let least = f64::EPSILON * self.size[0] * self.size[1];
        (whole.abs() > least).then(|| [[by_v[1] / whole, -by_u[1] / whole], [-by_v[0] / whole, by_u[0] / whole]])
    }

    /// How each of those ways turns from one pixel to the next along it.
    fn turns(&self, place: Point) -> Option<[Point; 2]> {
        let [across, down] = self.ways(&self.spot(place))?;
        let (cell, [u, v], [wide, high]) = self.within(place);
        let bent = [0, 1].map(|way| {
            let rows = self.patches[cell][way].map(|row| along(row, u));
            let of = |power: usize| along(rows.map(|row| row[power]), v);
            [of(2)[0] * wide * wide, of(1)[1] * wide * high, of(0)[2] * high * high]
        });
        // As far as the patch bends that way, the way back.
        Some([across, down].map(|[along_u, along_v]| {
            let [x, y] = bent.map(|[uu, uv, vv]| along_u * (along_u * uu + 2.0 * along_v * uv) + along_v * along_v * vv);
            [0, 1].map(|way| -(x * across[way] + y * down[way]))
        }))
    }

    /// How far from `from` the way to `to` goes as the patch goes there; none
    /// where it stands still.
    fn step(&self, from: &Spot, to: Point) -> Option<Point> {
        let [x, y] = [to[0] - from.at[0], to[1] - from.at[1]];
        let [across, down] = self.ways(from)?;
        Some([0, 1].map(|way| x * across[way] + y * down[way]))
    }

    /// The place on the paper that goes to `to`, searched for from `from`.
    fn found(&self, to: Point, from: Point) -> Option<Point> {
        // No farther at once than a patch may be told by where it is.
        self.searched(to, from, self.cells().map(|cells| 0.25f64.min(1.0 / cells as f64)))
    }

    /// The same, `most` as far across and down at once as it goes.
    fn searched(&self, to: Point, from: Point, most: Point) -> Option<Point> {
        const STEPS: usize = 12;
        // What is left after a step is a few times its square: of the widest
        // paper a hundredth of a pixel.
        const NEAR: f64 = 1.0 / 8192.0;
        let mut place = from;
        for _ in 0..STEPS {
            let step = self.step(&self.spot(place), to)?;
            place = [0, 1].map(|way| (place[way] + step[way].clamp(-most[way], most[way])).clamp(-1.0, 2.0));
            if step[0].abs().max(step[1].abs()) < NEAR {
                return on_it(place).then_some(place);
            }
        }
        None
    }

    /// The seed that goes the nearest to `to`.
    fn seed(&self, to: Point) -> Point {
        let nearer = |least: (Point, f64), &(place, at): &(Point, Point)| {
            let far = apart(at, to);
            if far < least.1 { (place, far) } else { least }
        };
        self.seeds.iter().fold(([0.0; 2], f64::INFINITY), nearer).0
    }

    /// The place of the paper's edge that goes the nearest to `to`, from
    /// `from`, one that lies near it.
    fn edge_by(&self, to: Point, from: Point) -> Point {
        let ends = |at: f64| at == 0.0 || at == 1.0;
        let mut place = from;
        let slide = |place: &mut Point, way: usize| {
            let spot = self.spot(*place);
            let goes = if way == 0 { spot.by_u } else { spot.by_v };
            let along = (to[0] - spot.at[0]) * goes[0] + (to[1] - spot.at[1]) * goes[1];
            let whole = goes[0] * goes[0] + goes[1] * goes[1];
            if whole > 0.0 {
                place[way] = (place[way] + along / whole).clamp(0.0, 1.0);
            }
        };
        for _ in 0..3 {
            if ends(place[1]) {
                slide(&mut place, 0);
            }
            if ends(place[0]) {
                slide(&mut place, 1);
            }
        }
        place
    }

    /// Where past the paper `to` would be drawn from, were the patch to go
    /// straight on from its `edge` there — as it goes on itself it may come
    /// back at once —, or as far past that as what is drawn as far on its
    /// other side lies before it, where that is nearer.
    ///
    /// ⛔Not straight on alone: where it all but stands still at its edge half
    /// a pixel on is a whole paper off, and the last pixels of a bulge bent
    /// all the way took theirs from what is drawn sixty pixels in.
    fn beyond(&self, to: Point, edge: Point) -> Found {
        let spot = self.spot(edge);
        // Where it stands still there, a whole paper off.
        let off = [0, 1].map(|way| if edge[way] == 0.0 { -1.0 } else { f64::from(edge[way] == 1.0) });
        let straight = self.step(&spot, to).unwrap_or(off);
        let other = [0, 1].map(|way| 2.0 * spot.at[way] - to[way]);
        // From a little way in: from where it stands still none is found.
        let inside = edge.map(|at| at + (0.5 - at) / 8.0);
        let mirrored = self.found(other, inside).map(|place| [0, 1].map(|way| edge[way] - place[way]));
        let long = |step: Point| apart([step[0] * self.size[0], step[1] * self.size[1]], [0.0; 2]);
        let step = mirrored.filter(|&step| long(step) < long(straight)).unwrap_or(straight);
        // Some of it shows as far as a pixel of the paper is large there.
        let shows = |way: usize| 1.0 + (spot.by_u[way] / self.size[0]).abs().max((spot.by_v[way] / self.size[1]).abs());
        let far = apart(spot.at, to).sqrt() - apart([shows(0), shows(1)], [0.0; 2]).sqrt();
        ([0, 1].map(|way| (edge[way] + step[way]).clamp(-1.0, 2.0)), self.face(&spot), far)
    }

    /// Which way the patch lies: 1 face up, −1 turned over, 0 where it stands
    /// still.
    fn face(&self, spot: &Spot) -> i32 {
        let whole = spot.by_u[0] * spot.by_v[1] - spot.by_v[0] * spot.by_u[1];
        if self.ways(spot).is_none() { 0 } else { whole.signum() as i32 }
    }

    /// Where a pixel of the canvas has its middle, from the paper's corner.
    fn middle(&self, pixel: [i32; 2]) -> Point {
        [0, 1].map(|way| f64::from(pixel[way] - self.paper[way]) + 0.5)
    }

    /// The places along the paper's edge that are drawn in each of `blocks`,
    /// or by it.
    fn edge(&self, blocks: &Blocks) -> Vec<Vec<Point>> {
        let mut by = vec![Vec::new(); blocks.count()];
        let [wide, high] = self.cells();
        // The patches along each side, one after another.
        let sides = [(true, 0.0), (true, 1.0), (false, 0.0), (false, 1.0)].into_iter().flat_map(|(level, on)| {
            (0..if level { wide } else { high }).map(move |cell| (level, on, cell))
        });
        for (level, on, cell) in sides {
            let last = |cells: usize| if on == 0.0 { 0 } else { cells - 1 };
            let patch = &self.patches[if level { last(high) * wide + cell } else { cell * wide + last(wide) }];
            let ends = &self.ends[usize::from(!level)];
            let side: [[f64; 4]; 2] = if level {
                [0, 1].map(|way| std::array::from_fn(|i| along(patch[way].map(|row| row[i]), on)[0]))
            } else {
                [0, 1].map(|way| patch[way].map(|row| along(row, on)[0]))
            };
            // No faster anywhere than that.
            let fastest = |[_, b, c, d]: [f64; 4]| b.abs() + 2.0 * c.abs() + 3.0 * d.abs();
            let steps = (fastest(side[0]).max(fastest(side[1])) / ALONG).ceil().max(1.0);
            for step in 0..=steps as usize {
                let share = step as f64 / steps;
                let far = ends[cell] + share * (ends[cell + 1] - ends[cell]);
                let place = if level { [far, on] } else { [on, far] };
                let at = side.map(|way| along(way, share)[0]);
                for (x, y) in [(-ALONG, -ALONG), (ALONG, -ALONG), (-ALONG, ALONG), (ALONG, ALONG)] {
                    let pixel = [at[0] + x + f64::from(self.paper[0]), at[1] + y + f64::from(self.paper[1])];
                    let Some(block) = blocks.at(pixel.map(|at| (at.floor() as i32) >> BLOCK_BITS)) else { continue };
                    if by[block].last() != Some(&place) {
                        by[block].push(place);
                    }
                }
            }
        }
        by
    }

    /// How far apart the places of the block at `first` lie, as a power of
    /// two, `begun` on the paper and drawn in it and `edge` what of the
    /// paper's edge is: a pixel between them is off by what the turns there
    /// change on the way, an eighth of that distance cubed times how fast
    /// they do — and by the edge, past which the patch goes straight on, by
    /// all they are, an eighth of it squared times that. Where two patches
    /// meet they start anew, by twice as much at the most: held to a quarter
    /// of a pixel, which is one way over all of a place and shows nowhere.
    /// None lies farther from the next than a thirty-second of the paper or
    /// an eighth of a patch; nor, few as those would be found while a film
    /// plays, closer than the root of that but where a pixel would be off by
    /// a whole one.
    fn apart_by(&self, first: [i32; 2], begun: Option<Point>, edge: &[Point]) -> u32 {
        let spots = [[0, 0], [BLOCK, 0], [0, BLOCK], [BLOCK, BLOCK]].map(|by| self.middle([0, 1].map(|way| first[way] + by[way])));
        let corners = begun.into_iter().flat_map(|begun| spots.into_iter().filter_map(move |to| self.found(to, begun)));
        let places: Vec<Point> = corners.chain(begun).chain(edge.iter().copied()).collect();
        let most_of = |least: f64, one: f64| least.max(one);
        let change = places.iter().filter_map(|&place| self.change(place)).fold(0.0, most_of);
        let turn = |places: &[Point]| places.iter().filter_map(|&place| self.turn(place)).fold(0.0, most_of);
        let cell = |place: &Point| self.within(*place).0;
        let meet = places.iter().any(|place| cell(place) != cell(&places[0]));
        let turn = turn(edge).max(if meet { turn(&places) / 2.0 } else { 0.0 });
        let shorter = self.size[0].min(self.size[1]);
        let [wide, high] = self.cells().map(|cells| cells as f64);
        let patch = (self.size[0] / wide).min(self.size[1] / high);
        let fits = |bits: u32| f64::from(32 << bits) <= shorter && f64::from(8 << bits) <= patch;
        let most = (0..BLOCK_BITS).rev().find(|&bits| fits(bits)).unwrap_or(0);
        let off = |bits: u32| {
            let far = f64::from(1 << bits);
            (change * far).max(turn) * far * far / 8.0
        };
        let least = if off(most / 2) > 1.0 { 1.min(most / 2) } else { most / 2 };
        (least..=most).rev().find(|&bits| off(bits) <= CLOSE).unwrap_or(least)
    }

    /// The longest of `ways`, by the pixel: of the paper's, or of the
    /// canvas's where more than one of those is drawn in one of these.
    fn long(&self, ways: [Point; 2]) -> f64 {
        ways.iter().flat_map(|way| [0, 1].map(|side| way[side].abs() * self.size[side])).fold(1.0, f64::max)
    }

    /// How much the ways turn at a place by the pixel, across and down in
    /// one, by that ([`Self::long`]).
    fn turn(&self, place: Point) -> Option<f64> {
        let ways = self.ways(&self.spot(place))?;
        let turns = self.turns(place)?.map(|turn| (turn[0].abs() * self.size[0]).max(turn[1].abs() * self.size[1]));
        Some((turns[0] + turns[1]) / self.long(ways))
    }

    /// How much those turns change by the pixel, across and down in one, by
    /// that.
    fn change(&self, place: Point) -> Option<f64> {
        let ways = self.ways(&self.spot(place))?;
        let here = self.turns(place)?;
        let mut change = 0.0;
        for way in ways {
            let there = self.turns([place[0] + way[0], place[1] + way[1]])?;
            for (from, to) in here.iter().zip(there) {
                let by = [0, 1].map(|side| (to[side] - from[side]).abs() * self.size[side]);
                change += by[0].max(by[1]);
            }
        }
        Some(change / self.long(ways))
    }

    /// The places of the block at `first`, 2^`bits` apart, its last ones the
    /// next blocks' first: those on the paper found each from one beside it,
    /// from `begun` and the `edge` on, and every other past the edge that is
    /// the nearest to it.
    fn places(&self, first: [i32; 2], bits: u32, begun: Option<Point>, edge: &[Point]) -> Vec<u32> {
        let cells = Cells { corner: self.middle(first), bits, side: (BLOCK >> bits) as usize + 1 };
        let mut on: Vec<Option<Point>> = vec![None; cells.count()];
        let edge: Vec<(Point, Point)> = edge.iter().map(|&place| (place, self.spot(place).at)).collect();
        let mut next = Vec::new();
        let drawn = begun.map(|place| (place, self.spot(place).at));
        for (begin, at) in drawn.into_iter().chain(edge.iter().copied()) {
            for start in cells.round(at) {
                if on[start].is_none() {
                    on[start] = self.found(cells.place(start), begin);
                    next.extend(on[start].map(|_| start));
                }
            }
        }
        let mut at = 0;
        while let Some((from, place)) = next.get(at).and_then(|&from| Some((from, on[from]?))) {
            at += 1;
            for to in beside(from, cells.side) {
                if on[to].is_none() {
                    on[to] = self.found(cells.place(to), place);
                    next.extend(on[to].map(|_| to));
                }
            }
        }
        let places: Vec<Found> = on.iter().enumerate().map(|(at, on)| {
            let to = cells.place(at);
            let nearer = |least: &(Point, Point), one: &(Point, Point)| apart(least.1, to).total_cmp(&apart(one.1, to));
            match (*on, edge.iter().min_by(|least, one| nearer(least, one))) {
                (Some(place), _) => (place, self.face(&self.spot(place)), 0.0),
                (None, Some(&(near, _))) => self.beyond(to, self.edge_by(to, near)),
                // A hair past it.
                (None, None) => self.beyond(to, begun.unwrap_or_default()),
            }
        }).collect();
        // Of a cell, by its first place: whether any of the paper is drawn in
        // it, or so near that some of it shows — none that is lies farther
        // from the nearest of its four than half across it —, and all of it
        // one way up.
        let drawn = |at: usize| {
            let four = [0, 1, cells.side, cells.side + 1].map(|next| places[at + next]);
            let nearest = four.iter().map(|&(.., far)| far).fold(f64::INFINITY, f64::min);
            nearest <= f64::from(1 << bits) / std::f64::consts::SQRT_2 && four.iter().all(|&(_, face, _)| face * four[0].1 >= 0)
        };
        places.iter().enumerate().flat_map(|(at, &(place, ..))| {
            let mut told = self.told(place, bits, on[at].is_some());
            // The last of a row and of a column begin no cell, and no one
            // asks it of them.
            if !cells.ends(at) && !drawn(at) {
                told[2] = FOLDED;
            }
            told
        }).collect()
    }

    /// A place as the kernel reads it, the next one 2^`bits` pixels on: past
    /// the paper, not `on` it, the way there is straight.
    fn told(&self, place: Point, bits: u32, on: bool) -> [u32; KNOWN] {
        // A pixel's middle to its corner.
        let [x, y] = [0, 1].map(|way| ((place[way] * self.size[way] - 0.5) * 1024.0).round());
        let far = f64::from(1 << bits);
        let turns = if on { self.turns(place).unwrap_or_default() } else { [[0.0; 2]; 2] }.map(|turn| {
            [0, 1].map(|way| (turn[way] * self.size[way] * far * far * 512.0 * FINER).round().clamp(-MOST, MOST))
        });
        [x, y, turns[0][0], turns[0][1], turns[1][0], turns[1][1]].map(|part| part as i32 as u32)
    }

    /// What the block at `first` is told by: how far apart its places lie, as
    /// a power of two, and they — or nothing, where nothing is drawn in it.
    /// `lies` is what the net's squares say of it, `edge` what of the paper's
    /// edge is by it.
    fn block(&self, first: [i32; 2], lies: Option<(&Lapped, &Lies)>, edge: &[Point]) -> Option<(u32, Vec<u32>)> {
        if let Some((lapped, lies)) = lies.filter(|(_, lies)| lies.twice) {
            return Some(lapped.table(self, (self.middle(first), lies), edge));
        }
        let middle = self.middle([first[0] + BLOCK / 2, first[1] + BLOCK / 2]);
        let by_squares = || lies.and_then(|(lapped, lies)| lapped.begun(self, middle, lies));
        let begun = self.found(middle, self.seed(middle)).or_else(by_squares);
        // One the edge does not cross is all drawn or none of it.
        if begun.is_none() && edge.is_empty() {
            return None;
        }
        let bits = self.apart_by(first, begun, edge);
        Some((bits, self.places(first, bits, begun, edge)))
    }

    /// The kernel's words and its table, to put `put`.
    ///
    /// ⚡Each block by itself, and so by every core at once. 🔬Over 2048
    /// pixels square, eight cores of a Core Ultra 7 268V (12-31,
    /// `what_finding_a_patch_costs`): an arch 5.5 ms where one took 22, a mesh
    /// of 16 a side 17 for 76, a handle carried over another 8 for 28.
    pub(crate) fn known(&self, put: [i32; 4]) -> ([u32; WARPED_WORDS], Vec<u32>) {
        let [left, top, right, bottom] = self.lays;
        let asked = [put[0].max(left), put[1].max(top), put[2].min(right), put[3].min(bottom)];
        let asked = if asked[0] < asked[2] && asked[1] < asked[3] { asked } else { [left, top, left + 1, top + 1] };
        let blocks = Blocks::over(asked);
        let edge = self.edge(&blocks);
        let lies = self.lapped.as_ref().map(|lapped| (lapped, lapped.on(&blocks, self.paper)));
        let each: Vec<([i32; 2], &Vec<Point>)> = blocks.each().zip(&edge).collect();
        let known = by_every_core(each.len().div_ceil(AT_ONCE), |part| {
            let own = each.iter().enumerate().skip(part * AT_ONCE).take(AT_ONCE);
            let lies = |at: usize| lies.as_ref().map(|(lapped, lies)| (*lapped, &lies[at]));
            own.map(|(at, &(first, edge))| self.block(first, lies(at), edge)).collect::<Vec<_>>()
        });
        let mut table = vec![NOTHING; HEAD * each.len()];
        for (at, block) in known.into_iter().flatten().enumerate() {
            let Some((bits, places)) = block else { continue };
            table[HEAD * at] = table.len() as u32;
            table[HEAD * at + 1] = bits;
            table.extend(places);
        }
        let mut words = [0; WARPED_WORDS];
        for (at, word) in self.paper.iter().chain(&self.lays).chain(&blocks.first).enumerate() {
            words[at] = *word as u32;
        }
        words[10] = blocks.count[0] as u32;
        (words, table)
    }
}

/// The places of a block, 2^`bits` pixels apart from `corner` on, `side` a
/// side: the first ones of its cells, and the last of those' ends.
struct Cells {
    corner: Point,
    bits: u32,
    side: usize,
}

impl Cells {
    fn count(&self) -> usize {
        self.side * self.side
    }

    fn place(&self, at: usize) -> Point {
        let [across, down] = [at % self.side, at / self.side].map(|at| (at << self.bits) as f64);
        [self.corner[0] + across, self.corner[1] + down]
    }

    /// Whether that is the first of no cell of its own.
    fn ends(&self, at: usize) -> bool {
        at % self.side == self.side - 1 || at / self.side == self.side - 1
    }

    /// Which cell across, or down, `at` lies in, or by.
    fn holding(&self, way: usize, at: f64) -> usize {
        ((at - self.corner[way]) / f64::from(1 << self.bits)).floor().clamp(0.0, (self.side - 2) as f64) as usize
    }

    /// The four places round `at`.
    fn round(&self, at: Point) -> [usize; 4] {
        let first = self.holding(1, at[1]) * self.side + self.holding(0, at[0]);
        [first, first + 1, first + self.side, first + self.side + 1]
    }
}

/// The blocks asked for.
struct Blocks {
    first: [i32; 2],
    count: [i32; 2],
}

impl Blocks {
    /// Those that `pixels` lie in.
    fn over([left, top, right, bottom]: [i32; 4]) -> Self {
        let first = [left >> BLOCK_BITS, top >> BLOCK_BITS];
        let last = [(right - 1) >> BLOCK_BITS, (bottom - 1) >> BLOCK_BITS];
        Self { first, count: [last[0] - first[0] + 1, last[1] - first[1] + 1] }
    }

    fn count(&self) -> usize {
        (self.count[0] * self.count[1]) as usize
    }

    fn at(&self, block: [i32; 2]) -> Option<usize> {
        let [x, y] = [block[0] - self.first[0], block[1] - self.first[1]];
        let on = (0..self.count[0]).contains(&x) && (0..self.count[1]).contains(&y);
        on.then(|| (y * self.count[0] + x) as usize)
    }

    /// The first pixel of each.
    fn each(&self) -> impl Iterator<Item = [i32; 2]> + use<> {
        let ([left, top], [across, down]) = (self.first, self.count);
        (0..down).flat_map(move |j| (0..across).map(move |i| [(left + i) << BLOCK_BITS, (top + j) << BLOCK_BITS]))
    }
}
