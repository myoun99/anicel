//! A net that lies over itself: which of its places a pixel shows, and how
//! the kernel is told that where more than one is drawn on it.
//!
//! 📐THE LAW: a pixel shows the place of the paper that lies FIRST from its
//! upper left ([`Warped::order`]) — so a net folded over by rows or by columns
//! shows what the app's mesh that carries a selection does, the first triangle
//! row by row (kernels/mesh, gpu-int-spec-canvas R3). ⛔Not by whole rows, as
//! that one's few cells are: two sides of a fold that goes across lie on one
//! row all but for a slant of it, and row by row would show now the one and
//! now the other. How far from the upper left a side lies changes slowly all
//! over it, so where one side gives way to another is a line.
//!
//! The net is cut into squares so small that a triangle of one lies under a
//! pixel off its patch ([`squares`]): those say which places go to a pixel
//! and in what order, and where each lies is then searched for on its patch
//! ([`Warped::searched`]). They are the net's own and no block's, so what
//! shows on a pixel is one answer, whichever part of the picture is asked for.
//!
//! ↩️Every block was searched from the seed nearest to its middle alone: by a
//! fold that search may find nothing, and a block none was found for was told
//! as one nothing is drawn on — a hole 64 pixels a side as soon as one handle
//! was carried next to another —, and blocks the net lay over twice showed
//! each a side of its own (12-31, in the app).

use super::{BLOCK, BLOCK_BITS, BY_PIXEL, Blocks, FINER, FOLDED, KNOWN, Point, Warped, apart};
use crate::device::by_every_core;

/// How many squares a patch is cut into a side at the least, and all of the
/// net at the most — or those.
const LEAST: usize = 2;
const MOST: usize = 512;
/// How far apart the places of a block lie the net may lie over itself on, as
/// a power of two: 8 pixels — and how many cells of them it is a side.
const LAPPED_BITS: u32 = 3;
const CELLS: usize = (BLOCK >> LAPPED_BITS) as usize;
/// How far off the middle of four such places is read from, in pixels, at the
/// most; a cell that is farther off is told pixel by pixel.
const CLOSE: f64 = 1.0 / 8.0;
/// Near more squares than those a cell is told pixel by pixel, unasked.
const FEW: usize = 64;
/// How many squares a core works before it asks for the next ones, or a row
/// of them where that is more.
const AT_ONCE: usize = 2048;

/// The net in squares, two triangles each.
#[derive(Clone)]
pub(super) struct Lapped {
    /// Where the squares begin and end, across and down, 0 to 1.
    lines: [Vec<f64>; 2],
    /// Where their corners go, a row after another.
    at: Vec<Point>,
    /// Whether it lies over itself as they are drawn: one of them is turned
    /// over against another, or its edge crosses itself.
    over: bool,
}

/// What the squares near a block say of it.
pub(super) struct Lies {
    /// Those drawn on it, row by row.
    squares: Vec<usize>,
    /// Whether more than one place may be drawn on one of its pixels.
    pub(super) twice: bool,
}

/// A triangle of a square as it is drawn: from the corner that lies square to
/// the other two, by how much of the way to each of them.
struct Half {
    corner: Point,
    /// What a way from there is, times those, of the way to either.
    shares: [Point; 2],
    /// The corner's place on the paper, and how far off the others are, one
    /// across and one down.
    from: Point,
    wide: Point,
}

/// A square near a block.
struct Drawn {
    square: usize,
    /// How far across the net's squares and down it lies.
    lies: [usize; 2],
    /// Which way up both of its triangles lie, 0 where not one way.
    face: i32,
    /// Its place in order: its upper left corner's ([`Warped::order`]).
    order: f64,
    halves: [Option<Half>; 2],
}

/// Twice the area from `a` to `b` to `c`, more than nothing face up.
fn area(a: Point, b: Point, c: Point) -> f64 {
    (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
}

/// How many squares a patch is cut into across and down for its triangles to
/// lie under a pixel off it, by the places it is drawn by, `[j][i]`: off it by
/// an eighth of how it bends either way over one of them and a quarter of how
/// it twists — and it bends by no more than six of the second differences of
/// its places and twists by nine of the mixed ones.
fn squares(places: [[Point; 4]; 4]) -> Point {
    let sum = |of: &[(f64, Point)]| {
        let [x, y] = [0, 1].map(|way| of.iter().map(|&(times, at)| times * at[way]).sum::<f64>());
        apart([x, y], [0.0; 2]).sqrt()
    };
    let most = |each: &dyn Fn(usize, usize) -> f64, wide: usize, high: usize| {
        (0..wide * high).map(|at| each(at % wide, at / wide)).fold(0.0, f64::max)
    };
    let across = most(&|i, j| sum(&[(1.0, places[j][i]), (-2.0, places[j][i + 1]), (1.0, places[j][i + 2])]), 2, 4);
    let down = most(&|i, j| sum(&[(1.0, places[j][i]), (-2.0, places[j + 1][i]), (1.0, places[j + 2][i])]), 4, 2);
    let mixed = |i: usize, j: usize| {
        let ([a, b], [c, d]) = ([places[j][i], places[j][i + 1]], [places[j + 1][i], places[j + 1][i + 1]]);
        sum(&[(1.0, a), (-1.0, b), (-1.0, c), (1.0, d)])
    };
    let twist = most(&mixed, 3, 3);
    [across, down].map(|bends| (4.0 * (0.75 * bends + 1.125 * twist)).sqrt())
}

/// Which way up a patch lies all over, by the places it is drawn by, `[j][i]`:
/// 1 or −1, or 0 where it may turn over — by Bernstein's thirty-six of how
/// large it is drawn there, which all lie on one side of nothing if any of it
/// does no turn (a polynomial lies within its own).
fn facing(places: [[Point; 4]; 4]) -> i32 {
    const TWO: [f64; 3] = [1.0, 2.0, 1.0];
    const THREE: [f64; 4] = [1.0, 3.0, 3.0, 1.0];
    let to = |from: Point, to: Point| [to[0] - from[0], to[1] - from[1]];
    let mut large = [[0.0; 6]; 6];
    for (i, two) in TWO.iter().enumerate() {
        for (j, three) in THREE.iter().enumerate() {
            // How it goes across there, and how down on the other's side.
            let by_u = to(places[j][i], places[j][i + 1]);
            for (k, across) in THREE.iter().enumerate() {
                for (l, down) in TWO.iter().enumerate() {
                    let by_v = to(places[l][k], places[l + 1][k]);
                    large[j + l][i + k] += two * three * across * down * area([0.0; 2], by_u, by_v);
                }
            }
        }
    }
    let on = |side: f64| large.iter().flatten().all(|&large| large * side > 0.0);
    i32::from(on(1.0)) - i32::from(on(-1.0))
}

/// Whether the way through `round` and back to its first comes over itself.
fn crosses(round: &[Point]) -> bool {
    let line = |at: usize| (round[at], round[(at + 1) % round.len()]);
    let parted = |(a, b): (Point, Point), (c, d): (Point, Point)| area(a, b, c) * area(a, b, d) < 0.0;
    // Two beside each other share an end, and are not parted by each other.
    (0..round.len()).any(|one| (0..one).any(|other| parted(line(one), line(other)) && parted(line(other), line(one))))
}

/// How many rows of `row` squares a core works at once.
fn rows(row: usize) -> usize {
    AT_ONCE.div_ceil(row)
}

/// Whether two squares are one, or lie next to each other on the paper.
fn beside(a: [usize; 2], b: [usize; 2]) -> bool {
    a[0].abs_diff(b[0]) <= 1 && a[1].abs_diff(b[1]) <= 1
}

impl Half {
    /// The triangle whose corners go to `corner`, `across` and `down`; none
    /// where it is drawn as a line.
    fn of([corner, across, down]: [Point; 3], from: Point, wide: Point) -> Option<Self> {
        let whole = area(corner, across, down);
        let [x, y] = [across, down].map(|at| [at[0] - corner[0], at[1] - corner[1]]);
        let shares = [[y[1] / whole, -y[0] / whole], [-x[1] / whole, x[0] / whole]];
        (whole != 0.0).then_some(Self { corner, shares, from, wide })
    }

    /// About where on the paper `to` is drawn from, where this holds it.
    fn near(&self, to: Point) -> Option<Point> {
        let far = [to[0] - self.corner[0], to[1] - self.corner[1]];
        let [across, down] = self.shares.map(|by| far[0] * by[0] + far[1] * by[1]);
        let holds = across >= 0.0 && down >= 0.0 && across + down <= 1.0;
        holds.then(|| [self.from[0] + self.wide[0] * across, self.from[1] + self.wide[1] * down])
    }
}

impl Lapped {
    /// `warped`, its patches drawn by `drawn_by`, in squares where it may lie
    /// over itself; none where it nowhere does: it turns over nowhere and its
    /// edge comes nowhere over itself.
    pub(super) fn of(warped: &Warped, drawn_by: &[[[Point; 4]; 4]]) -> Option<Self> {
        let face = facing(drawn_by[0]);
        let turns = face == 0 || drawn_by.iter().any(|&places| facing(places) != face);
        let round = |steps: usize| {
            let side = |by: fn(f64) -> Point| (0..steps).map(move |at| by(at as f64 / steps as f64));
            let level = side(|t| [t, 0.0]).chain(side(|t| [1.0, t]));
            let sides = level.chain(side(|t| [1.0 - t, 1.0])).chain(side(|t| [0.0, 1.0 - t]));
            sides.map(|place| warped.spot(place).at).collect::<Vec<_>>()
        };
        let [across, down] = warped.cells();
        let crosses = crosses(&round(2 * across.max(down).max(8)));
        if !turns && !crosses {
            return None;
        }
        // Each column and each row of patches as fine as one of them asks.
        let mut most = [across, down].map(|cells| vec![0.0f64; cells]);
        for (at, &places) in drawn_by.iter().enumerate() {
            let own = [at % across, at / across];
            for (way, squares) in squares(places).into_iter().enumerate() {
                most[way][own[way]] = most[way][own[way]].max(squares);
            }
        }
        let lines = [0, 1].map(|way| {
            let room = MOST / most[way].len();
            let within = move |(two, most): (&[f64], &f64)| {
                let ([from, to], squares) = ([two[0], two[1]], (most.ceil() as usize).min(room).max(LEAST));
                (0..squares).map(move |at| from + (to - from) * at as f64 / squares as f64)
            };
            warped.ends[way].windows(2).zip(&most[way]).flat_map(within).chain([1.0]).collect::<Vec<_>>()
        });
        let at = by_every_core(lines[1].len().div_ceil(rows(lines[0].len())), |part| {
            let own = lines[1].chunks(rows(lines[0].len())).nth(part).expect("a part");
            let places = own.iter().flat_map(|&v| lines[0].iter().map(move |&u| [u, v]));
            places.map(|place| warped.spot(place).at).collect::<Vec<_>>()
        });
        let mut lapped = Self { lines, at: at.concat(), over: crosses };
        let face = lapped.face(0);
        lapped.over |= face == 0 || (0..lapped.count()).any(|square| lapped.face(square) != face);
        Some(lapped)
    }

    /// How many squares there are.
    fn count(&self) -> usize {
        self.row() * (self.lines[1].len() - 1)
    }

    /// How many squares lie in a row.
    fn row(&self) -> usize {
        self.lines[0].len() - 1
    }

    /// Where a square's corners go: its upper left, upper right, lower left
    /// and lower right.
    fn corners(&self, square: usize) -> [Point; 4] {
        let first = square + square / self.row();
        [first, first + 1, first + self.row() + 1, first + self.row() + 2].map(|corner| self.at[corner])
    }

    /// Which of the lengths of `side` the square drawn between `corners` lies
    /// on across and down, the first and the last, from `from` on — with a
    /// pixel round it: one that is drawn there by a part of itself.
    fn on_which(corners: [Point; 4], from: Point, side: f64) -> [[i32; 2]; 2] {
        [0, 1].map(|way| {
            let at = corners.map(|corner| corner[way] - from[way]);
            let first = at.into_iter().fold(f64::INFINITY, f64::min) - 1.0;
            let last = at.into_iter().fold(f64::NEG_INFINITY, f64::max) + 1.0;
            [first, last].map(|at| (at / side).floor() as i32)
        })
    }

    /// Which way up both of a square's triangles lie, 0 where they do not
    /// lie one way.
    fn face(&self, square: usize) -> i32 {
        let [a, b, c, d] = self.corners(square);
        let sides = [area(a, b, c), area(b, d, c)];
        i32::from(sides.iter().all(|&side| side > 0.0)) - i32::from(sides.iter().all(|&side| side < 0.0))
    }

    /// What it says of each of `blocks`, the paper's corner at `paper`.
    pub(super) fn on(&self, blocks: &Blocks, paper: [i32; 4]) -> Vec<Lies> {
        let corner = [0, 1].map(|way| f64::from((blocks.first[way] << BLOCK_BITS) - paper[way]));
        let some = rows(self.row()) * self.row();
        let lie = by_every_core(self.count().div_ceil(some), |part| {
            let own = part * some..self.count().min((part + 1) * some);
            let on = |square: usize| {
                let [across, down] = Self::on_which(self.corners(square), corner, f64::from(BLOCK));
                let across = across[0].max(0)..=across[1].min(blocks.count[0] - 1);
                let down = down[0].max(0)..=down[1].min(blocks.count[1] - 1);
                down.flat_map(move |y| across.clone().map(move |x| (y * blocks.count[0] + x, square)))
            };
            own.flat_map(on).collect::<Vec<_>>()
        });
        let mut on: Vec<Vec<usize>> = vec![Vec::new(); blocks.count()];
        for (block, square) in lie.into_iter().flatten() {
            on[block as usize].push(square);
        }
        on.into_iter().map(|squares| Lies { twice: self.over && self.twice(&squares), squares }).collect()
    }

    /// Whether `squares`, all that are drawn near a block, row by row, may lie
    /// over each other: one of them is turned over against another, or they are
    /// not one run a row, each by the one before it — as those a side of the
    /// net has there all but always are.
    fn twice(&self, squares: &[usize]) -> bool {
        let Some(&first) = squares.first() else { return false };
        let face = self.face(first);
        if face == 0 || squares.iter().any(|&square| self.face(square) != face) {
            return true;
        }
        let row = self.row();
        let runs: Vec<&[usize]> = squares.chunk_by(|&a, &b| b == a + 1 && b % row != 0).collect();
        let ends = |run: &[usize]| [run[0], run[run.len() - 1]];
        // One under the other, or its corner by the other's.
        !runs.windows(2).all(|two| {
            let ([from, to], [left, right]) = (ends(two[0]), ends(two[1]));
            left / row == from / row + 1 && left <= to + row + 1 && right + 1 >= from + row
        })
    }

    fn drawn(&self, warped: &Warped, square: usize) -> Drawn {
        let lies = [square % self.row(), square / self.row()];
        let [a, b, c, d] = self.corners(square);
        let [from, to] = [0, 1].map(|on| [0, 1].map(|way| self.lines[way][lies[way] + on]));
        let wide = [0, 1].map(|way| to[way] - from[way]);
        let halves = [Half::of([a, b, c], from, wide), Half::of([d, c, b], to, wide.map(|wide| -wide))];
        Drawn { square, lies, face: self.face(square), order: warped.order(from), halves }
    }

    /// A place of a block that the net does not lie over itself on, from
    /// which its others are found.
    pub(super) fn begun(&self, warped: &Warped, middle: Point, lies: &Lies) -> Option<Point> {
        let drawn: Vec<Drawn> = lies.squares.iter().map(|&square| self.drawn(warped, square)).collect();
        drawn_at(warped, middle, &drawn.iter().collect::<Vec<_>>()).next().map(|(place, _)| place)
    }

    /// The table of a block the net may lie over itself on, whose first pixel
    /// has its middle at `corner`, and how far apart those lie: its
    /// places 2^[`LAPPED_BITS`] pixels apart as any block's
    /// ([`Warped::places`]) — and of a cell of them that is not drawn from
    /// between its four, [`BY_PIXEL`] and where its pixels' own begin.
    pub(super) fn table(
        &self,
        warped: &Warped,
        (corner, lies): (Point, &Lies),
        edge: &[Point],
    ) -> (u32, Vec<u32>) {
        let far = f64::from(1 << LAPPED_BITS);
        let edge: Vec<(Point, Point)> = edge.iter().map(|&place| (place, warped.spot(place).at)).collect();
        let drawn: Vec<Drawn> = lies.squares.iter().map(|&square| self.drawn(warped, square)).collect();
        // Those near each of its cells.
        let mut near: Vec<Vec<&Drawn>> = vec![Vec::new(); CELLS * CELLS];
        for one in &drawn {
            let within = |[first, last]: [i32; 2]| [first, last].map(|cell| cell.clamp(0, CELLS as i32 - 1) as usize);
            let [across, down] = Self::on_which(self.corners(one.square), corner, far).map(within);
            for cell in (down[0]..=down[1]).flat_map(|y| (across[0]..=across[1]).map(move |x| y * CELLS + x)) {
                near[cell].push(one);
            }
        }
        let side = CELLS + 1;
        let place = |at: usize| [corner[0] + (at % side) as f64 * far, corner[1] + (at / side) as f64 * far];
        let cell = |at: usize| (at / side).min(CELLS - 1) * CELLS + (at % side).min(CELLS - 1);
        let known: Vec<_> = (0..side * side).map(|at| drawn_at(warped, place(at), &near[cell(at)]).next()).collect();
        let told = |known: &Option<(Point, &Drawn)>| {
            let place = known.map(|(place, _)| place);
            warped.told(place.unwrap_or_default(), LAPPED_BITS, place.is_some())
        };
        let mut table: Vec<u32> = known.iter().flat_map(told).collect();
        for at in (0..side * side).filter(|at| at % side < CELLS && at / side < CELLS) {
            let near = &near[cell(at)];
            if let [Some(a), Some(b), Some(c), Some(d)] = [at, at + 1, at + side, at + side + 1].map(|at| known[at]) {
                let four = [a, b, c, d].map(|(place, _)| place);
                let last = four.iter().map(|&place| warped.order(place)).fold(f64::NEG_INFINITY, f64::max);
                // Of another side that comes after it nothing shows through its
                // edge ([`pixels`]).
                let alone = |others: Vec<&Drawn>| {
                    let after = || others.iter().all(|one| one.order > last);
                    others.is_empty() || after() && four.iter().all(|&place| warped.whole(place) == place)
                };
                if warped.reads_between(four, place(at), far) && others(a.1, near).is_some_and(alone) {
                    continue;
                }
            }
            table[KNOWN * at + 2] = if near.is_empty() { FOLDED } else { BY_PIXEL };
            if !near.is_empty() {
                table[KNOWN * at + 3] = table.len() as u32;
                table.extend(pixels(warped, place(at), near, &edge));
            }
        }
        (LAPPED_BITS, table)
    }
}

/// The places drawn at `to` in their order ([`Warped::order`]), the first the
/// one that shows, and which of `near` each lies in.
fn drawn_at<'a>(warped: &Warped, to: Point, near: &[&'a Drawn]) -> impl Iterator<Item = (Point, &'a Drawn)> {
    let mut after = f64::NEG_INFINITY;
    std::iter::from_fn(move || loop {
        // The first of those that come after the ones looked at.
        let mut first: Option<(f64, Point, &Half, &Drawn)> = None;
        for one in near {
            for half in one.halves.iter().flatten() {
                let Some(place) = half.near(to) else { continue };
                let order = warped.order(place);
                if order > after && first.is_none_or(|first| order < first.0) {
                    first = Some((order, place, half, one));
                }
            }
        }
        let (order, about, half, one) = first?;
        after = order;
        if let Some(place) = warped.searched(to, about, half.wide.map(f64::abs)) {
            return Some((place, one));
        }
    })
}

/// Of the squares `near` a cell those that lie on another side of the net than
/// `from` does — unasked where it lies on none, or they are many.
fn others<'a>(from: &'a Drawn, near: &[&'a Drawn]) -> Option<Vec<&'a Drawn>> {
    if from.face == 0 || near.len() > FEW {
        return None;
    }
    let mut side = vec![from];
    let mut others: Vec<&Drawn> = near.iter().copied().filter(|one| one.square != from.square).collect();
    let mut at = 0;
    while let Some(&next) = side.get(at) {
        at += 1;
        others.retain(|one| {
            let hangs = one.face == from.face && beside(one.lies, next.lies);
            if hangs {
                side.push(one);
            }
            !hangs
        });
    }
    Some(others)
}

/// Of each pixel of the cell at `corner` its own place and ways
/// ([`Warped::told_alone`]) — or [`FOLDED`] where nothing is drawn. `edge` is
/// what of the paper's edge is by it, each place and where that goes.
///
/// ⛔By the paper's edge a pixel is clear by what of it lies past that, and
/// what lies under it is read by no one: over another side it is read from as
/// far in as it is all there. ↩️Such an edge had a dotted line of its own, of
/// what lay under the whole effect.
fn pixels(warped: &Warped, corner: Point, near: &[&Drawn], edge: &[(Point, Point)]) -> Vec<u32> {
    let side = 1usize << LAPPED_BITS;
    let mut before = None;
    (0..side * side).flat_map(|at| {
        let to = [corner[0] + (at % side) as f64, corner[1] + (at / side) as f64];
        let by_edge = || {
            let (near, _) = edge.iter().min_by(|a, b| apart(a.1, to).total_cmp(&apart(b.1, to)))?;
            let edge = warped.edge_by(to, *near);
            let (place, _, far) = warped.beyond(to, edge);
            (far <= std::f64::consts::FRAC_1_SQRT_2).then_some((place, edge))
        };
        let mut drawn = drawn_at(warped, to, near).map(|(place, _)| place);
        // From the pixel before it, where the squares lie too far off.
        let shown = drawn.next().or_else(|| warped.found(to, before?));
        before = shown.or(before);
        let mut read = |place: Point| {
            let whole = warped.whole(place);
            let over_another = whole != place && drawn.any(|under| warped.far(under, place) > 1.0);
            if over_another { whole } else { place }
        };
        let shown = shown.map(|place| (read(place), place)).or_else(by_edge);
        shown.map_or([0, 0, FOLDED, 0, 0, 0], |(place, on)| warped.told_alone(place, on))
    }).collect()
}

impl Warped {
    /// How far from the paper's upper left a place lies: a pixel down as far
    /// as two across. ⛔Not one as the other: a side of the net would give way
    /// to the next along every diagonal a handle is carried by.
    fn order(&self, place: Point) -> f64 {
        place[0] * self.size[0] + 2.0 * place[1] * self.size[1]
    }

    /// How far two places lie from each other, in the paper's pixels.
    fn far(&self, a: Point, b: Point) -> f64 {
        apart([a[0] * self.size[0], a[1] * self.size[1]], [b[0] * self.size[0], b[1] * self.size[1]]).sqrt()
    }

    /// The ways from the pixel drawn at `place` to the one beside it and to the
    /// one under it, neither longer than what of the paper that pixel takes in.
    ///
    /// ↩️By a fold the way is as long as you like, the net standing still on
    /// it: a pixel a thousandth of one from the line read some hundred of the
    /// paper's each way, and whatever lay there (a dotted line along it, in the
    /// app 12-31).
    ///
    /// 📐There the net goes from the line as the square of how far the paper
    /// does: d pixels off it at a place √(d / k) on, the way is that by d,
    /// 1 / (2√(kd)), and turns shorter by all of itself in 2d. From the line to
    /// its other side the pixel takes in √((d + ½) / k): the way, 2√(d(d + ½))
    /// times.
    fn taken_in(&self, place: Point) -> [Point; 2] {
        let ways = self.ways(&self.spot(place)).unwrap_or_default();
        let turns = self.turns(place).unwrap_or_default();
        [0, 1].map(|on| {
            let along = |by: Point| (0..2).map(|way| ways[on][way] * by[way] * self.size[way] * self.size[way]).sum::<f64>();
            let off = along(ways[on]) / (2.0 * along(turns[on]).abs());
            // As it is where it turns no way: `min` lets go of what is no number.
            let part = (2.0 * (off * (off + 0.5)).sqrt()).min(1.0);
            ways[on].map(|way| way * part)
        })
    }

    /// `place`, or the nearest to it from which a pixel as wide as there reads
    /// nothing past the paper's edge.
    fn whole(&self, place: Point) -> Point {
        let [across, down] = self.taken_in(place);
        [0, 1].map(|way| {
            let reach = 0.5 / self.size[way] + (across[way].abs() + down[way].abs()) / 2.0;
            place[way].clamp(reach.min(0.5), 1.0 - reach.min(0.5))
        })
    }

    /// Whether the middle of a cell, `far` pixels a side from `corner` on, is
    /// drawn where the kernel reads it from between its four places — which
    /// it is not where those are not of one side of the net.
    fn reads_between(&self, four: [Point; 4], corner: Point, far: f64) -> bool {
        let turns = self.turns(four[0]).unwrap_or_default();
        let read = [0, 1].map(|way| {
            four.iter().map(|place| place[way]).sum::<f64>() / 4.0 - (turns[0][way] + turns[1][way]) * far * far / 8.0
        });
        let face = self.face(&self.spot(four[0]));
        let there = self.spot(read);
        let middle = corner.map(|at| at + far / 2.0);
        face != 0 && self.face(&there) == face && apart(there.at, middle) <= CLOSE * CLOSE
    }

    /// A pixel's own place as the kernel reads it, and from there the ways to
    /// the pixel beside it and the one under it, as the net goes `on` it.
    fn told_alone(&self, place: Point, on: Point) -> [u32; KNOWN] {
        // The longest the kernel takes.
        const LONGEST: f64 = 134_217_728.0;
        let ways = self.taken_in(on).map(|way| {
            [0, 1].map(|side| (way[side] * self.size[side] * 1024.0 * FINER).round().clamp(-LONGEST, LONGEST))
        });
        let at = [0, 1].map(|way| ((place[way] * self.size[way] - 0.5) * 1024.0).round());
        [at[0], at[1], ways[0][0], ways[0][1], ways[1][0], ways[1][1]].map(|part| part as i32 as u32)
    }
}
